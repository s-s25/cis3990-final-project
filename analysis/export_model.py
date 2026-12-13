"""Export the trained form classifiers to Core ML for the phone, at three precisions, and measure the cost.

Each exported model takes a rep's raw features and returns one probability per error: normalization and the
sigmoid are built in, so the app only computes features. Precisions:

- fp32: full precision;
- fp16: weights and math in 16-bit floats (Core ML's default for ML programs);
- int8: weights quantized to 8-bit integers, math in fp16.

`export` converts the models `train.py --save-models` saved. `evaluate` repeats train.py's held-out-person
test with each precision, so the accuracy lost to quantization is measured on unseen people. Core ML
prediction only runs on macOS, so run this on the Mac.

Usage: .venv/bin/python export_model.py export <models-directory> <output-directory> [--model cnn]
       .venv/bin/python export_model.py evaluate <sets-directory> <labels-directory> [--labeler final] [--model cnn]
"""

import argparse
import json
import shutil
from pathlib import Path

import runtime  # noqa: I001  configure() runs before any training

import coremltools as ct
import numpy as np
import torch
from coremltools.optimize.coreml import OpLinearQuantizerConfig, OptimizationConfig, linear_quantize_weights
from torch import nn

from dataset import ERRORS, FEATURE_VERSION, FRAMES_PER_REP, load_examples
from train import (SequenceNet, SummaryNet, scores, sequence_inputs, summary_inputs, targets,
                   train_models)

PRECISIONS = ["fp32", "fp16", "int8"]


class Deployable(nn.Module):
    """Normalization, the network, and the sigmoid in one module, so the phone passes raw features."""

    def __init__(self, network: nn.Module, mean: np.ndarray, std: np.ndarray):
        super().__init__()
        self.network = network
        self.register_buffer("mean", torch.tensor(mean, dtype=torch.float32))
        self.register_buffer("std", torch.tensor(std, dtype=torch.float32))

    def forward(self, features: torch.Tensor) -> torch.Tensor:
        return torch.sigmoid(self.network((features - self.mean) / self.std))


def deployable(models: dict, kind: str) -> Deployable:
    if kind == "cnn":
        return Deployable(models["cnn"].cpu(), models["sequence_norm"].mean, models["sequence_norm"].std).eval()
    return Deployable(models["mlp"].cpu(), models["summary_norm"].mean, models["summary_norm"].std).eval()


def convert(module: Deployable, channels: int, kind: str, precision: str) -> ct.models.MLModel:
    shape = (1, channels, FRAMES_PER_REP) if kind == "cnn" else (1, channels)
    traced = torch.jit.trace(module, torch.zeros(shape))
    model = ct.convert(
        traced,
        inputs=[ct.TensorType(name="features", shape=shape)],
        outputs=[ct.TensorType(name="probabilities")],
        convert_to="mlprogram",
        minimum_deployment_target=ct.target.iOS17,
        compute_precision=ct.precision.FLOAT32 if precision == "fp32" else ct.precision.FLOAT16,
    )
    if precision == "int8":
        config = OptimizationConfig(global_config=OpLinearQuantizerConfig(mode="linear_symmetric", dtype="int8"))
        model = linear_quantize_weights(model, config)
    return model


def coreml_predict(model: ct.models.MLModel, inputs: np.ndarray) -> np.ndarray:
    return np.concatenate([model.predict({"features": row[None]})["probabilities"] for row in inputs])


def size_kb(path: Path) -> float:
    return sum(f.stat().st_size for f in path.rglob("*") if f.is_file()) / 1024


def export(models_directory: Path, output: Path, kind: str) -> None:
    output.mkdir(parents=True, exist_ok=True)
    for checkpoint_path in sorted(models_directory.glob("*.pt")):
        saved = torch.load(checkpoint_path, weights_only=False)
        exercise, errors = saved["exercise"], saved["errors"]
        if kind == "cnn":
            network = SequenceNet(len(saved["frameFeatures"]), len(errors))
            network.load_state_dict(saved["cnn"])
            module = Deployable(network, saved["sequenceMean"], saved["sequenceStd"]).eval()
            channels, names = len(saved["frameFeatures"]), saved["frameFeatures"]
        else:
            network = SummaryNet(len(saved["summaryFeatures"]), len(errors))
            network.load_state_dict(saved["mlp"])
            module = Deployable(network, saved["summaryMean"], saved["summaryStd"]).eval()
            channels, names = len(saved["summaryFeatures"]), saved["summaryFeatures"]
        probe = np.random.default_rng(0).normal(size=(16, channels, FRAMES_PER_REP) if kind == "cnn" else (16, channels))
        probe = (probe * np.squeeze(module.std.numpy(), 0) + np.squeeze(module.mean.numpy(), 0)).astype(np.float32)
        with torch.no_grad():
            reference = module(torch.tensor(probe)).numpy()
        for precision in PRECISIONS:
            model = convert(module, channels, kind, precision)
            model.short_description = f"FormCoach {exercise} form errors ({kind}, {precision}): {', '.join(errors)}"
            path = output / f"FormCoach_{exercise}_{kind}_{precision}.mlpackage"
            if path.exists():
                shutil.rmtree(path)
            model.save(str(path))
            difference = float(np.abs(coreml_predict(model, probe) - reference).max())
            print(f"{path.name:44} {size_kb(path):8.1f} KB   largest probability difference from PyTorch {difference:.4f}")
        (output / f"FormCoach_{exercise}_{kind}.json").write_text(json.dumps({
            "exercise": exercise, "errors": errors, "model": kind, "featureVersion": FEATURE_VERSION,
            "framesPerRep": FRAMES_PER_REP, "features": names, "threshold": 0.5,
            "trainedOn": saved["people"], "reps": saved["reps"],
            # Older saved models have neither: they were trained on one recipe, named by their people.
            "recipe": saved.get("recipe"), "simulatedPeople": saved.get("simulatedPeople"),
        }, indent=1))


def evaluate(sets: Path, labels: Path, labeler: str, kind: str, epochs: int) -> None:
    device = runtime.configure()
    labeled = [r for r in load_examples(sets, labels, labeler) if r.labels and not r.unusable]
    flagged = {method: [] for method in ["pytorch"] + PRECISIONS}
    for exercise, errors in ERRORS.items():
        reps = [r for r in labeled if r.exercise == exercise]
        for person in sorted({r.participant for r in reps}):
            train = [r for r in reps if r.participant != person]
            test = [r for r in reps if r.participant == person]
            if not train:
                continue
            models = train_models(train, errors, epochs, device)
            module = deployable(models, kind)
            inputs = (sequence_inputs if kind == "cnn" else summary_inputs)(test).astype(np.float32)
            with torch.no_grad():
                probabilities = {"pytorch": module(torch.tensor(inputs)).numpy()}
            for precision in PRECISIONS:
                probabilities[precision] = coreml_predict(convert(module, inputs.shape[1], kind, precision), inputs)
            y, mask = targets(test, errors)
            for method, p in probabilities.items():
                for i in range(len(test)):
                    for j, error in enumerate(errors):
                        if mask[i, j]:
                            flagged[method].append({"error": f"{exercise}/{error}", "label": "present" if y[i, j] else "absent",
                                                    "flagged": bool(p[i, j] >= 0.5)})
            print(f"  {exercise:7} held out {person}: {len(test)} reps")
    print(f"\n{'precision':10} {'macro-F1':>9} {'flags that differ from PyTorch':>32}")
    baseline = flagged["pytorch"]
    for method, rows in flagged.items():
        per_error = [scores([r for r in rows if r["error"] == e])["f1"] for e in sorted({r["error"] for r in rows})]
        per_error = [f for f in per_error if f is not None]
        macro = float(np.mean(per_error)) if per_error else float("nan")
        changed = sum(a["flagged"] != b["flagged"] for a, b in zip(rows, baseline))
        print(f"{method:10} {macro:9.3f} {changed:20d} of {len(rows)}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    commands = parser.add_subparsers(dest="command", required=True)
    export_command = commands.add_parser("export")
    export_command.add_argument("models", type=Path)
    export_command.add_argument("output", type=Path)
    evaluate_command = commands.add_parser("evaluate")
    evaluate_command.add_argument("sets", type=Path)
    evaluate_command.add_argument("labels", type=Path)
    evaluate_command.add_argument("--labeler", default="final")
    evaluate_command.add_argument("--epochs", type=int, default=300)
    for command in (export_command, evaluate_command):
        command.add_argument("--model", choices=["cnn", "mlp"], default="cnn")
    arguments = parser.parse_args()
    if arguments.command == "export":
        runtime.configure()
        export(arguments.models, arguments.output, arguments.model)
    else:
        evaluate(arguments.sets, arguments.labels, arguments.labeler, arguments.model, arguments.epochs)


if __name__ == "__main__":
    main()
