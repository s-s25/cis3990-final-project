"""Train the form classifiers and compare them with the app's rules, testing only on unseen people.

For each exercise, each real participant is held out in turn, and only their real reps are tested. These
are compared on the same reps:

- rules: the verdicts the app's rules saved during the set. "Can't tell" counts as not flagged in "Rules F1";
  "Rules F1 judged" scores only the reps the rule gave a verdict on, and "Rules can't tell" says how many it
  didn't;
- mlp: a small network on summary features of each rep (min, max, mean, and value at the bottom);
- cnn: a small 1D convolutional network on each rep's sequence of per-frame features.

The networks train on one or more recipes, each without the held-out person:

- real: everyone else's real reps;
- sim (with `--sim`): simulated people built from everyone else's motion. A simulated person's code starts
  with the real person it's based on (`T02-S04`), so none built from the held-out person are used;
- sim+real: both, with the real reps repeated so they make up about a third of the training reps.

An error counts only on reps whose label is present or absent. "Can't tell" labels are left out of the
scores and reported per view, since they measure what a camera view can't show.

Writes `report.md`, `metrics.json`, and `predictions.csv` to the output directory. With `--save-models`,
also trains each exercise's models on everyone (sim+real with `--sim`) and saves them for export.

Usage: .venv/bin/python train.py <sets-directory> <labels-directory> [--labeler final] [--out DIR]
                                 [--sim SIM-DIR] [--sim-labeler sim] [--epochs 300] [--seed 0]
                                 [--save-models DIR]
`SIM-DIR` is a `simulate.py` output, with `sets/` (replayed) and `labels/`.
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

ARCHITECTURES = ["mlp", "cnn"]
VIEWS = ["front", "side"]
# Share of the sim+real training reps that are real.
REAL_SHARE = 1 / 3


def base_person(participant: str) -> str:
    """The real person a participant's motion comes from: themselves, or a simulated person's base."""
    return participant.split("-")[0]


def recipes(person: str, real: list[Rep], simulated: list[Rep]) -> dict[str, list[Rep]]:
    """Training reps for each recipe, leaving out everything from `person`."""
    others = [rep for rep in real if rep.participant != person]
    out = {"real": others}
    sim = [rep for rep in simulated if base_person(rep.participant) != person]
    if sim:
        out["sim"] = sim
        if others:
            repeat = max(1, round(REAL_SHARE / (1 - REAL_SHARE) * len(sim) / len(others)))
            out["sim+real"] = sim + others * repeat
    return {name: reps for name, reps in out.items() if reps}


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


def evaluate(predictions: list[dict], subset: str, models: list[str]) -> tuple[dict, list[str]]:
    """Metrics per exercise, error, view, and method, and the markdown that shows them."""
    methods = ["rules", "rules_judged"] + models
    metrics: dict = defaultdict(dict)
    lines = []
    by_exercise = defaultdict(list)
    for row in predictions:
        by_exercise[row["exercise"]].append(row)
    for exercise, rows in by_exercise.items():
        lines += [f"### {exercise.capitalize()} ({subset})", "",
                  "| Error | View | Present | Absent | Can't tell (labels) | Rules F1 | Rules F1 judged | Rules can't tell | "
                  + " | ".join(f"{m} F1" for m in models) + " |",
                  "|---|---|---|---|---|---|---|---|" + "---|" * len(models)]
        macro = {method: defaultdict(list) for method in methods}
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
                for method in methods:
                    if method == "rules_judged":
                        flagged = [{"label": r["label"], "flagged": r["rules_flagged"]}
                                   for r in labeled if r["rules_verdict"] != "cant_tell"]
                    else:
                        # A recipe can be missing for a held-out person (no simulated people from anyone else).
                        flagged = [{"label": r["label"], "flagged": r[f"{method}_flagged"]}
                                   for r in labeled if f"{method}_flagged" in r]
                    entry[method] = scores(flagged)
                    if entry[method]["f1"] is not None:
                        macro[method][view].append(entry[method]["f1"])
                rules_unsure = sum(r["rules_verdict"] == "cant_tell" for r in labeled) / len(labeled) if labeled else None
                entry["rules_cant_tell"] = rules_unsure
                metrics[exercise][f"{error}/{view}"] = entry
                lines.append(
                    f"| `{error}` | {view} | {entry['present']} | {entry['absent']} | "
                    f"{fmt(cant_tell / len(scoped), True)} | {fmt(entry['rules']['f1'])} | "
                    f"{fmt(entry['rules_judged']['f1'])} | {fmt(rules_unsure, True)} | "
                    + " | ".join(fmt(entry[m]["f1"]) for m in models) + " |"
                )
        lines.append("")
        lines.append("Macro-F1 over errors with at least one present rep: " + "; ".join(
            f"{view}: " + ", ".join(
                f"{method} {fmt(float(np.mean(macro[method][view])) if macro[method][view] else None)}" for method in methods
            ) for view in VIEWS + ["both"]
        ))
        lines.append("")
        metrics[exercise]["macro_f1"] = {
            method: {view: float(np.mean(v)) if v else None for view, v in macro[method].items()} for method in methods
        }
    return dict(metrics), lines


def save_final_models(labeled: list[Rep], simulated: list[Rep], out: Path, epochs: int, device) -> None:
    """Train each exercise's models on everyone, with no one held out, and save them for export."""
    out.mkdir(parents=True, exist_ok=True)
    for exercise, errors in ERRORS.items():
        reps = [rep for rep in labeled if rep.exercise == exercise]
        sim_reps = [rep for rep in simulated if rep.exercise == exercise]
        # Everyone, so no one is held out: "-" matches no participant.
        available = recipes("-", reps, sim_reps)
        recipe = "sim+real" if "sim+real" in available else next(iter(available), None)
        if recipe is None:
            continue
        train = available[recipe]
        models = train_models(train, errors, epochs, device)
        torch.save({
            "exercise": exercise, "errors": errors, "featureVersion": FEATURE_VERSION,
            "frameFeatures": FRAME_FEATURES + ["view_front"], "summaryFeatures": SUMMARY_FEATURES + ["view_front"],
            "mlp": models["mlp"].cpu().state_dict(), "cnn": models["cnn"].cpu().state_dict(),
            "summaryMean": models["summary_norm"].mean, "summaryStd": models["summary_norm"].std,
            "sequenceMean": models["sequence_norm"].mean, "sequenceStd": models["sequence_norm"].std,
            "people": sorted({rep.participant for rep in reps}), "reps": len(train), "recipe": recipe,
            "simulatedPeople": len({rep.participant for rep in sim_reps}),
        }, out / f"{exercise}.pt")
        print(f"saved {out / f'{exercise}.pt'} ({recipe}, {len(train)} reps)")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("sets", type=Path)
    parser.add_argument("labels", type=Path)
    parser.add_argument("--labeler", default="final")
    parser.add_argument("--sim", type=Path, help="simulate.py output with sets/ and labels/")
    parser.add_argument("--sim-labeler", default="sim")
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
    simulated = []
    if arguments.sim:
        simulated = [rep for rep in load_examples(arguments.sim / "sets", arguments.sim / "labels", arguments.sim_labeler)
                     if rep.labels and not rep.unusable]
        bases = sorted({base_person(rep.participant) for rep in simulated})
        print(f"{len(simulated)} simulated reps from {len({rep.participant for rep in simulated})} people, based on {', '.join(bases)}")
    if len(people) < 2:
        if not arguments.save_models:
            raise SystemExit("Need labeled reps from at least two people to test on someone unseen.")
        # Nobody real to hold out, so there's nothing to evaluate here; the models are tested on a new person later.
        print("Only one real person: skipping the held-out evaluation and saving models trained on everyone.")
        save_final_models(labeled, simulated, arguments.save_models, arguments.epochs, device)
        return

    predictions, models_used, sizes = [], [], defaultdict(dict)
    for exercise, errors in ERRORS.items():
        reps = [rep for rep in labeled if rep.exercise == exercise]
        sim_reps = [rep for rep in simulated if rep.exercise == exercise]
        for person in sorted({rep.participant for rep in reps}):
            test = [rep for rep in reps if rep.participant == person]
            probabilities = {}
            for recipe, train in recipes(person, reps, sim_reps).items():
                models = train_models(train, errors, arguments.epochs, device)
                for architecture, values in model_predictions(models, test, device).items():
                    probabilities[f"{architecture}/{recipe}"] = values
                sizes[exercise][f"{person}/{recipe}"] = len(train)
                print(f"  {exercise:7} held out {person}: {recipe} trains on {len(train)} reps, test {len(test)}", flush=True)
            if not probabilities:
                continue
            for name in probabilities:
                if name not in models_used:
                    models_used.append(name)
            for i, rep in enumerate(test):
                for j, error in enumerate(errors):
                    rules_verdict = rep.rules.get(error, "cant_tell")
                    row = {
                        "setId": rep.set_id, "repIndex": rep.rep_index, "participant": rep.participant,
                        "exercise": exercise, "view": rep.view, "intent": rep.intent, "error": error,
                        "label": rep.labels.get(error, "missing"), "rules_verdict": rules_verdict,
                        "rules_flagged": rules_verdict == "present",
                    }
                    for name, values in probabilities.items():
                        row[f"{name}_probability"] = float(values[i, j])
                        row[f"{name}_flagged"] = bool(values[i, j] >= 0.5)
                    predictions.append(row)

    if not predictions:
        raise SystemExit("No exercise has labeled reps from two or more people, so nothing could be tested.")
    models_used.sort(key=lambda name: (["real", "sim", "sim+real"].index(name.split("/")[1]), name))
    arguments.out.mkdir(parents=True, exist_ok=True)
    columns = list(dict.fromkeys(key for row in predictions for key in row))
    with open(arguments.out / "predictions.csv", "w", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=columns)
        writer.writeheader()
        writer.writerows(predictions)

    all_metrics, all_lines = evaluate(predictions, "all sets", models_used)
    natural = [row for row in predictions if row["intent"] == "natural"]
    natural_metrics, natural_lines = evaluate(natural, "natural sets only", models_used) if natural else ({}, [])
    person_lines = []
    for person in people:
        mine = [row for row in predictions if row["participant"] == person]
        if mine:
            person_metrics, _ = evaluate(mine, person, models_used)
            for exercise, values in person_metrics.items():
                person_lines.append(f"- {person}, {exercise}: " + ", ".join(
                    f"{method} {fmt(values['macro_f1'][method].get('both'))}" for method in ["rules", "rules_judged"] + models_used))
    report = [
        "# Rules vs. trained models, tested on unseen people", "",
        f"Run on {date.today().isoformat()}. Sets: `{arguments.sets}`. Labels: `{arguments.labels}` ({arguments.labeler}).",
        f"People: {', '.join(people)}. Each person's real reps are tested by models trained without them."
        + (f" Simulated people: `{arguments.sim}` ({len(simulated)} reps)." if arguments.sim else ""),
        f"{len(labeled)} labeled, usable real reps; {unusable} unusable reps left out. "
        f"Seed {arguments.seed}, {arguments.epochs} epochs, device {device.type}, feature version {FEATURE_VERSION}.", "",
        "F1 treats \"present\" as positive and uses only reps labeled present or absent. \"Can't tell (labels)\" is",
        "the share of reps the labelers said the view doesn't show. \"Rules F1\" counts the rule's \"can't tell\" as not",
        "flagged; \"Rules F1 judged\" scores only reps it gave a verdict on, and \"Rules can't tell\" is how many it didn't.",
        "Model columns are architecture/recipe: real, sim, or sim+real training reps.", "",
        "Macro-F1 per held-out person (both views):", "", *person_lines, "",
    ] + all_lines + natural_lines
    (arguments.out / "report.md").write_text("\n".join(report) + "\n")
    (arguments.out / "metrics.json").write_text(json.dumps(
        {"all": all_metrics, "natural": natural_metrics, "people": people, "seed": arguments.seed,
         "epochs": arguments.epochs, "featureVersion": FEATURE_VERSION, "models": models_used,
         "trainingReps": sizes, "sim": str(arguments.sim) if arguments.sim else None}, indent=1))
    print(f"\nwrote {arguments.out / 'report.md'}")

    if arguments.save_models:
        save_final_models(labeled, simulated, arguments.save_models, arguments.epochs, device)

if __name__ == "__main__":
    main()
