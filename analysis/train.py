"""Train the form classifiers and compare them with the app's rules, testing only on unseen people.

For each exercise, each participant is held out in turn: the models train on everyone else and predict the
held-out person's reps. Three methods are compared on the same reps:

- rules: the verdicts the app's rules saved during the set ("can't tell" counts as not flagged);
- mlp: a small network on summary features of each rep (min, max, mean, and value at the bottom);
- cnn: a small 1D convolutional network on each rep's sequence of per-frame features.

An error counts only on reps whose label is present or absent. "Can't tell" labels are left out of the
scores and reported per view, since they measure what a camera view can't show.

Writes `report.md`, `metrics.json`, and `predictions.csv` to the output directory. With `--save-models`,
also trains each exercise's models on everyone and saves them for export to the phone.

Usage: .venv/bin/python train.py <sets-directory> <labels-directory> [--labeler final] [--out DIR]
                                 [--epochs 300] [--seed 0] [--save-models DIR]
"""

import argparse
import csv
import json
from collections import defaultdict
from datetime import date
from pathlib import Path

import runtime  # noqa: I001  configure() runs before any training

import numpy as np
import torch
from torch import nn

from dataset import ERRORS, FEATURE_VERSION, FRAME_FEATURES, SUMMARY_FEATURES, Rep, load_examples

METHODS = ["rules", "mlp", "cnn"]
VIEWS = ["front", "side"]


class SummaryNet(nn.Module):
    def __init__(self, inputs: int, outputs: int, hidden: int = 64):
        super().__init__()
        self.layers = nn.Sequential(
            nn.Linear(inputs, hidden), nn.ReLU(), nn.Dropout(0.3), nn.Linear(hidden, outputs),
        )

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return self.layers(x)


class SequenceNet(nn.Module):
    """Input is batch x features x frames."""

    def __init__(self, channels: int, outputs: int, width: int = 48):
        super().__init__()
        self.convolutions = nn.Sequential(
            nn.Conv1d(channels, width, 5, padding=2), nn.ReLU(),
            nn.Conv1d(width, width, 5, padding=2), nn.ReLU(),
        )
        self.head = nn.Sequential(nn.Dropout(0.3), nn.Linear(2 * width, outputs))

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        h = self.convolutions(x)
        return self.head(torch.cat([h.mean(dim=2), h.amax(dim=2)], dim=1))


def view_flag(reps: list[Rep]) -> np.ndarray:
    return np.array([[1.0 if rep.view == "front" else 0.0] for rep in reps], dtype=np.float32)


def summary_inputs(reps: list[Rep]) -> np.ndarray:
    return np.hstack([np.stack([rep.summary for rep in reps]), view_flag(reps)])


def sequence_inputs(reps: list[Rep]) -> np.ndarray:
    sequences = np.stack([rep.sequence for rep in reps])  # reps x frames x features
    flags = np.repeat(view_flag(reps)[:, None, :], sequences.shape[1], axis=1)
    return np.concatenate([sequences, flags], axis=2).transpose(0, 2, 1)  # reps x features x frames


def targets(reps: list[Rep], errors: list[str]) -> tuple[np.ndarray, np.ndarray]:
    """1 for present, 0 for absent, and a mask that hides "can't tell" and missing labels."""
    y = np.zeros((len(reps), len(errors)), dtype=np.float32)
    mask = np.zeros_like(y)
    for i, rep in enumerate(reps):
        for j, error in enumerate(errors):
            verdict = rep.labels.get(error)
            if verdict in ("present", "absent"):
                y[i, j], mask[i, j] = verdict == "present", 1.0
    return y, mask


class Normalizer:
    """Per-feature mean and spread from the training reps. Sequences share statistics across frames."""

    def __init__(self, x: np.ndarray, axes: tuple[int, ...]):
        self.mean = x.mean(axis=axes, keepdims=True)
        self.std = x.std(axis=axes, keepdims=True) + 1e-6

    def __call__(self, x: np.ndarray) -> np.ndarray:
        return ((x - self.mean) / self.std).astype(np.float32)


def fit(model: nn.Module, x: np.ndarray, y: np.ndarray, mask: np.ndarray, epochs: int,
        device: torch.device) -> nn.Module:
    """Full-batch training with a masked, class-weighted loss. The datasets here are a few hundred reps."""
    positives = (y * mask).sum(0)
    negatives = ((1 - y) * mask).sum(0)
    pos_weight = torch.tensor(np.clip(negatives / np.maximum(positives, 1), 1, 10), device=device)
    xt, yt, mt = (torch.tensor(a, device=device) for a in (x, y, mask))
    model = model.to(device)
    optimizer = torch.optim.Adam(model.parameters(), lr=1e-3, weight_decay=1e-3)
    loss_function = nn.BCEWithLogitsLoss(pos_weight=pos_weight, reduction="none")
    model.train()
    for _ in range(epochs):
        optimizer.zero_grad()
        loss = (loss_function(model(xt), yt) * mt).sum() / mt.sum().clamp(min=1)
        loss.backward()
        optimizer.step()
    return model.eval()


def predict(model: nn.Module, x: np.ndarray, device: torch.device) -> np.ndarray:
    with torch.no_grad():
        return torch.sigmoid(model(torch.tensor(x, device=device))).cpu().numpy()


def train_models(train: list[Rep], errors: list[str], epochs: int, device: torch.device) -> dict:
    y, mask = targets(train, errors)
    summary, sequence = summary_inputs(train), sequence_inputs(train)
    summary_norm, sequence_norm = Normalizer(summary, (0,)), Normalizer(sequence, (0, 2))
    mlp = fit(SummaryNet(summary.shape[1], len(errors)), summary_norm(summary), y, mask, epochs, device)
    cnn = fit(SequenceNet(sequence.shape[1], len(errors)), sequence_norm(sequence), y, mask, epochs, device)
    return {"mlp": mlp, "cnn": cnn, "summary_norm": summary_norm, "sequence_norm": sequence_norm}


def model_predictions(models: dict, reps: list[Rep], device: torch.device) -> dict[str, np.ndarray]:
    return {
        "mlp": predict(models["mlp"], models["summary_norm"](summary_inputs(reps)), device),
        "cnn": predict(models["cnn"], models["sequence_norm"](sequence_inputs(reps)), device),
    }


def scores(rows: list[dict]) -> dict:
    """Precision, recall, and F1 with "present" as the positive class."""
    tp = sum(r["label"] == "present" and r["flagged"] for r in rows)
    fp = sum(r["label"] == "absent" and r["flagged"] for r in rows)
    fn = sum(r["label"] == "present" and not r["flagged"] for r in rows)
    precision = tp / (tp + fp) if tp + fp else None
    recall = tp / (tp + fn) if tp + fn else None
    f1 = 2 * tp / (2 * tp + fp + fn) if tp + fn else None
    return {"tp": tp, "fp": fp, "fn": fn, "tn": len(rows) - tp - fp - fn,
            "precision": precision, "recall": recall, "f1": f1}


def fmt(value: float | None, percent: bool = False) -> str:
    if value is None:
        return "–"
    return f"{value:.0%}" if percent else f"{value:.2f}"


def evaluate(predictions: list[dict], subset: str) -> tuple[dict, list[str]]:
    """Metrics per exercise, error, view, and method, and the markdown that shows them."""
    metrics: dict = defaultdict(dict)
    lines = []
    by_exercise = defaultdict(list)
    for row in predictions:
        by_exercise[row["exercise"]].append(row)
    for exercise, rows in by_exercise.items():
        lines += [f"### {exercise.capitalize()} ({subset})", "",
                  "| Error | View | Present | Absent | Can't tell (labels) | Rules F1 | Rules can't tell | MLP F1 | CNN F1 |",
                  "|---|---|---|---|---|---|---|---|---|"]
        macro = {method: defaultdict(list) for method in METHODS}
        for error in ERRORS[exercise]:
            for view in VIEWS + ["both"]:
                scoped = [r for r in rows if r["error"] == error and (view == "both" or r["view"] == view)]
                if not scoped:
                    continue
                labeled = [r for r in scoped if r["label"] in ("present", "absent")]
                cant_tell = sum(r["label"] == "cant_tell" for r in scoped)
                entry = {"present": sum(r["label"] == "present" for r in labeled),
                         "absent": sum(r["label"] == "absent" for r in labeled),
                         "label_cant_tell": cant_tell, "reps": len(scoped)}
                for method in METHODS:
                    flagged = [{"label": r["label"], "flagged": r[f"{method}_flagged"]} for r in labeled]
                    entry[method] = scores(flagged)
                    if entry[method]["f1"] is not None:
                        macro[method][view].append(entry[method]["f1"])
                rules_unsure = sum(r["rules_verdict"] == "cant_tell" for r in labeled) / len(labeled) if labeled else None
                entry["rules_cant_tell"] = rules_unsure
                metrics[exercise][f"{error}/{view}"] = entry
                lines.append(
                    f"| `{error}` | {view} | {entry['present']} | {entry['absent']} | "
                    f"{fmt(cant_tell / len(scoped), True)} | {fmt(entry['rules']['f1'])} | {fmt(rules_unsure, True)} | "
                    f"{fmt(entry['mlp']['f1'])} | {fmt(entry['cnn']['f1'])} |"
                )
        lines.append("")
        lines.append("Macro-F1 over errors with at least one present rep: " + "; ".join(
            f"{view}: " + ", ".join(
                f"{method} {fmt(float(np.mean(macro[method][view])) if macro[method][view] else None)}" for method in METHODS
            ) for view in VIEWS + ["both"]
        ))
        lines.append("")
        metrics[exercise]["macro_f1"] = {
            method: {view: float(np.mean(v)) if v else None for view, v in macro[method].items()} for method in METHODS
        }
    return dict(metrics), lines


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("sets", type=Path)
    parser.add_argument("labels", type=Path)
    parser.add_argument("--labeler", default="final")
    parser.add_argument("--out", type=Path, default=Path("../data/results") / f"train-{date.today().isoformat()}")
    parser.add_argument("--epochs", type=int, default=300)
    parser.add_argument("--seed", type=int, default=0)
    parser.add_argument("--save-models", type=Path)
    arguments = parser.parse_args()

    device = runtime.configure(arguments.seed)
    examples = load_examples(arguments.sets, arguments.labels, arguments.labeler)
    labeled = [rep for rep in examples if rep.labels and not rep.unusable]
    unusable = sum(rep.unusable for rep in examples)
    people = sorted({rep.participant for rep in labeled})
    print(f"{len(examples)} reps, {len(labeled)} labeled and usable, {unusable} unusable, people: {', '.join(people)}")
    if len(people) < 2:
        raise SystemExit("Need labeled reps from at least two people to test on someone unseen.")

    predictions = []
    for exercise, errors in ERRORS.items():
        reps = [rep for rep in labeled if rep.exercise == exercise]
        for person in sorted({rep.participant for rep in reps}):
            train = [rep for rep in reps if rep.participant != person]
            test = [rep for rep in reps if rep.participant == person]
            if not train:
                continue
            models = train_models(train, errors, arguments.epochs, device)
            probabilities = model_predictions(models, test, device)
            print(f"  {exercise:7} held out {person}: train {len(train)} reps, test {len(test)}")
            for i, rep in enumerate(test):
                for j, error in enumerate(errors):
                    rules_verdict = rep.rules.get(error, "cant_tell")
                    predictions.append({
                        "setId": rep.set_id, "repIndex": rep.rep_index, "participant": rep.participant,
                        "exercise": exercise, "view": rep.view, "intent": rep.intent, "error": error,
                        "label": rep.labels.get(error, "missing"), "rules_verdict": rules_verdict,
                        "rules_flagged": rules_verdict == "present",
                        "mlp_probability": float(probabilities["mlp"][i, j]),
                        "cnn_probability": float(probabilities["cnn"][i, j]),
                        "mlp_flagged": bool(probabilities["mlp"][i, j] >= 0.5),
                        "cnn_flagged": bool(probabilities["cnn"][i, j] >= 0.5),
                    })

    if not predictions:
        raise SystemExit("No exercise has labeled reps from two or more people, so nothing could be tested.")
    arguments.out.mkdir(parents=True, exist_ok=True)
    with open(arguments.out / "predictions.csv", "w", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=list(predictions[0]))
        writer.writeheader()
        writer.writerows(predictions)

    all_metrics, all_lines = evaluate(predictions, "all sets")
    natural = [row for row in predictions if row["intent"] == "natural"]
    natural_metrics, natural_lines = evaluate(natural, "natural sets only") if natural else ({}, [])
    report = [
        "# Rules vs. trained models, tested on unseen people", "",
        f"Run on {date.today().isoformat()}. Sets: `{arguments.sets}`. Labels: `{arguments.labels}` ({arguments.labeler}).",
        f"People: {', '.join(people)}. Each person is tested by models trained on everyone else.",
        f"{len(labeled)} labeled, usable reps; {unusable} unusable reps left out. "
        f"Seed {arguments.seed}, {arguments.epochs} epochs, device {device.type}, feature version {FEATURE_VERSION}.", "",
        "F1 treats \"present\" as positive and uses only reps labeled present or absent. \"Can't tell (labels)\" is",
        "the share of reps the labelers said the view doesn't show. \"Rules can't tell\" is the share of labeled reps",
        "where the rule abstained; those count as not flagged.", "",
    ] + all_lines + natural_lines
    (arguments.out / "report.md").write_text("\n".join(report) + "\n")
    (arguments.out / "metrics.json").write_text(json.dumps(
        {"all": all_metrics, "natural": natural_metrics, "people": people, "seed": arguments.seed,
         "epochs": arguments.epochs, "featureVersion": FEATURE_VERSION}, indent=1))
    print(f"\nwrote {arguments.out / 'report.md'}")

    if arguments.save_models:
        arguments.save_models.mkdir(parents=True, exist_ok=True)
        for exercise, errors in ERRORS.items():
            reps = [rep for rep in labeled if rep.exercise == exercise]
            if len({rep.participant for rep in reps}) < 1:
                continue
            models = train_models(reps, errors, arguments.epochs, device)
            torch.save({
                "exercise": exercise, "errors": errors, "featureVersion": FEATURE_VERSION,
                "frameFeatures": FRAME_FEATURES + ["view_front"], "summaryFeatures": SUMMARY_FEATURES + ["view_front"],
                "mlp": models["mlp"].cpu().state_dict(), "cnn": models["cnn"].cpu().state_dict(),
                "summaryMean": models["summary_norm"].mean, "summaryStd": models["summary_norm"].std,
                "sequenceMean": models["sequence_norm"].mean, "sequenceStd": models["sequence_norm"].std,
                "people": sorted({rep.participant for rep in reps}), "reps": len(reps),
            }, arguments.save_models / f"{exercise}.pt")
            print(f"saved {arguments.save_models / f'{exercise}.pt'} ({len(reps)} reps)")


if __name__ == "__main__":
    main()
