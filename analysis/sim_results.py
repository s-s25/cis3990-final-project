"""Results from the simulated data: rep counting, camera placement, quantization, and a check on real reps.

Needs `simulate.py` sets that `formcoach-replay` and `simulate.py label` have run on, and the models
`train.py --save-models` trained on the main simulated people. The placement people (S21 and up) are never in
training, so every model number here is on unseen people.

Usage: .venv/bin/python sim_results.py ../data/sim ../data/sim-placement ../data/replay/sets ../data/sim/models
                                       [--coreml ../data/coreml] [--out ../data/results/sim-results]
"""

import argparse
import csv
import json
import time
from collections import defaultdict
from datetime import date
from pathlib import Path

import runtime  # noqa: I001  configure() runs first

import numpy as np
import torch

from dataset import ERRORS, Rep, load_examples
from train import SequenceNet, SummaryNet, scores, sequence_inputs, summary_inputs

# The November 10 set with a second person walking through and two minutes of setup; see
# docs/m1-rep-segmentation-results.md. Left out of the real-rep check like it was there.
REAL_EXCLUDED = {"86EF8EBE-847E-4FBB-A470-C679F00E1172"}
TAXONOMY_VIEWS = {  # views the taxonomy rates Good or Moderate for each error
    "squat_knee_valgus": {"front"}, "squat_forward_lean": {"side"}, "squat_heels_lift": {"side"},
    "squat_insufficient_depth": {"side"}, "pushup_hips_sag": {"side"}, "pushup_hips_pike": {"side"},
    "pushup_elbow_flare": {"front"}, "pushup_partial_rom": {"front", "side"},
}


def load_models(directory: Path) -> dict:
    models = {}
    for path in sorted(directory.glob("*.pt")):
        saved = torch.load(path, weights_only=False)
        mlp = SummaryNet(len(saved["summaryFeatures"]), len(saved["errors"]))
        mlp.load_state_dict(saved["mlp"])
        cnn = SequenceNet(len(saved["frameFeatures"]), len(saved["errors"]))
        cnn.load_state_dict(saved["cnn"])
        models[saved["exercise"]] = {"saved": saved, "mlp": mlp.eval(), "cnn": cnn.eval()}
    return models


def probabilities(model: dict, reps: list[Rep]) -> dict[str, np.ndarray]:
    saved = model["saved"]
    summary = (summary_inputs(reps) - saved["summaryMean"]) / saved["summaryStd"]
    sequence = (sequence_inputs(reps) - saved["sequenceMean"]) / saved["sequenceStd"]
    with torch.no_grad():
        return {
            "mlp": torch.sigmoid(model["mlp"](torch.tensor(summary, dtype=torch.float32))).numpy(),
            "cnn": torch.sigmoid(model["cnn"](torch.tensor(sequence, dtype=torch.float32))).numpy(),
        }


def rows_for(reps: list[Rep], models: dict, extra: dict[str, dict] | None = None) -> list[dict]:
    """One row per rep and error, with the label, the rules' verdict, and each model's flag."""
    rows = []
    for exercise, errors in ERRORS.items():
        subset = [r for r in reps if r.exercise == exercise]
        if not subset or exercise not in models:
            continue
        p = probabilities(models[exercise], subset)
        for i, rep in enumerate(subset):
            for j, error in enumerate(errors):
                label = rep.labels.get(error)
                if label not in ("present", "absent"):
                    continue
                verdict = rep.rules.get(error, "cant_tell")
                row = {"set": rep.set_id, "rep": rep.rep_index, "participant": rep.participant,
                       "exercise": exercise, "view": rep.view, "error": error, "label": label,
                       "rules": verdict == "present", "rules_cant_tell": verdict == "cant_tell",
                       "mlp": bool(p["mlp"][i, j] >= 0.5), "cnn": bool(p["cnn"][i, j] >= 0.5),
                       "cnn_p": float(p["cnn"][i, j])}
                row.update((extra or {}).get(rep.set_id, {}))
                rows.append(row)
    return rows


def f1(rows: list[dict], method: str) -> float | None:
    return scores([{"label": r["label"], "flagged": r[method]} for r in rows])["f1"]


def per_error(rows: list[dict]) -> dict:
    """F1 per error and view, for the rules and both models."""
    table = {}
    for error in sorted({r["error"] for r in rows}):
        for view in ("front", "side"):
            scoped = [r for r in rows if r["error"] == error and r["view"] == view]
            if not scoped:
                continue
            table[f"{error}/{view}"] = {
                "present": sum(r["label"] == "present" for r in scoped),
                "absent": sum(r["label"] == "absent" for r in scoped),
                "rules_cant_tell": sum(r["rules_cant_tell"] for r in scoped) / len(scoped),
                **{m: f1(scoped, m) for m in ("rules", "mlp", "cnn")},
            }
    return table


def macro(rows: list[dict], method: str, views_rated_only: bool = False) -> float | None:
    values = []
    for error in {r["error"] for r in rows}:
        for view in ("front", "side"):
            if views_rated_only and view not in TAXONOMY_VIEWS.get(error, set()):
                continue
            scoped = [r for r in rows if r["error"] == error and r["view"] == view]
            if any(r["label"] == "present" for r in scoped):
                value = f1(scoped, method)
                values.append(value if value is not None else 0.0)
    return float(np.mean(values)) if values else None


def rep_counts(directory: Path, key: tuple[str, ...]) -> list[dict]:
    groups = defaultdict(lambda: {"sets": 0, "true": 0, "counted": 0, "abs_error": 0})
    for row in csv.DictReader(open(directory / "rep_counts.csv")):
        g = groups[tuple(row[k] for k in key)]
        true, counted = int(row["trueReps"]), int(row["countedReps"])
        g["sets"] += 1
        g["true"] += true
        g["counted"] += counted
        g["abs_error"] += abs(counted - true)
    return [{**dict(zip(key, k)), **v, "accuracy": 1 - v["abs_error"] / v["true"]} for k, v in sorted(groups.items())]


def real_labels(reps: list[Rep]) -> list[Rep]:
    """Labels from each real set's intent: a correct set has no errors; a deliberate set has its intended error,
    and its other errors are unknown. Not checked rep by rep against the video."""
    kept = []
    for rep in reps:
        if rep.set_id in REAL_EXCLUDED or rep.exercise not in ("squat", "pushup"):
            continue
        record_errors = ERRORS[rep.exercise]
        if rep.intent == "correct":
            rep.labels = {e: "absent" for e in record_errors}
        else:
            rep.labels = {e: "present" for e in INTENDED.get(rep.set_id, [])}
        kept.append(rep)
    return kept


INTENDED: dict[str, list[str]] = {}


def matched_reps(reps: list[Rep], records: dict[str, dict], truth_csv: Path) -> list[Rep]:
    """Only reps whose deepest point is within 0.5 s of a hand-counted true rep, so extra reps (getting into
    position, walking to the phone) aren't scored as clean reps. Sets without a hand count are dropped."""
    with open(truth_csv) as f:
        truth = {row["setId"]: [float(t) for t in row["repTimes"].split(";") if t] for row in csv.DictReader(f)}
    kept = []
    for rep in reps:
        times = next((v for k, v in truth.items() if rep.set_id.startswith(k)), None)
        if times is None:
            continue
        first = records[rep.set_id]["frames"][0]["ptsMs"] if records[rep.set_id]["frames"] else 0
        bottom = (records[rep.set_id]["reps"][rep.rep_index]["bottomPtsMs"] - first) / 1000
        if any(abs(bottom - t) <= 0.5 for t in times):
            kept.append(rep)
    print(f"real reps matched to a hand count: {len(kept)} of {len(reps)}")
    return kept


def coreml_section(coreml: Path, reps: list[Rep], models: dict) -> dict:
    """Accuracy and cost of the exported Core ML models on unseen people, against PyTorch."""
    import coremltools as ct

    from export_model import PRECISIONS
    section = {}
    for exercise, errors in ERRORS.items():
        subset = [r for r in reps if r.exercise == exercise]
        if not subset or exercise not in models:
            continue
        saved = models[exercise]["saved"]
        inputs = sequence_inputs(subset).astype(np.float32)
        reference = probabilities(models[exercise], subset)["cnn"]
        y = np.array([[r.labels.get(e) == "present" for e in errors] for r in subset])
        known = np.array([[r.labels.get(e) in ("present", "absent") for e in errors] for r in subset])
        entry = {}
        for precision in ["pytorch"] + PRECISIONS:
            if precision == "pytorch":
                p, size, ms = reference, None, None
            else:
                path = coreml / f"FormCoach_{exercise}_cnn_{precision}.mlpackage"
                model = ct.models.MLModel(str(path))
                started = time.perf_counter()
                p = np.concatenate([model.predict({"features": row[None]})["probabilities"] for row in inputs])
                ms = (time.perf_counter() - started) * 1000 / len(inputs)
                size = sum(f.stat().st_size for f in path.rglob("*") if f.is_file()) / 1024
            f1s = []
            for j in range(len(errors)):
                rows = [{"label": "present" if y[i, j] else "absent", "flagged": bool(p[i, j] >= 0.5)}
                        for i in range(len(subset)) if known[i, j]]
                value = scores(rows)["f1"]
                if value is not None:
                    f1s.append(value)
            changed = int(((p >= 0.5) != (reference >= 0.5))[known].sum())
            entry[precision] = {"macro_f1": float(np.mean(f1s)), "size_kb": size, "mac_ms_per_rep": ms,
                                "flags_changed": changed, "decisions": int(known.sum())}
        entry["parameters"] = int(sum(v.numel() for v in saved["cnn"].values()))
        section[exercise] = entry
    return section


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("sim", type=Path)
    parser.add_argument("placement", type=Path)
    parser.add_argument("real", type=Path)
    parser.add_argument("models", type=Path)
    parser.add_argument("--coreml", type=Path)
    parser.add_argument("--real-truth", type=Path,
                        help="hand counts (rep_truth CSV): keep only real reps within 0.5 s of a true rep")
    parser.add_argument("--out", type=Path, default=Path("../data/results/sim-results"))
    arguments = parser.parse_args()
    runtime.configure()
    models = load_models(arguments.models)
    results: dict = {"date": date.today().isoformat()}

    results["rep_counts_sim"] = rep_counts(arguments.sim, ("exercise", "view"))
    results["rep_counts_placement"] = rep_counts(arguments.placement, ("exercise", "view", "yawOffset"))

    manifest = {row["setId"]: row for row in csv.DictReader(open(arguments.placement / "manifest.csv"))}
    placement = [r for r in load_examples(arguments.placement / "sets", arguments.placement / "labels", "sim")
                 if r.labels and not r.unusable]
    extra = {s: {"offset": int(m["yawOffset"])} for s, m in manifest.items()}
    rows = rows_for(placement, models, extra)
    results["placement"] = {}
    for exercise in ("squat", "pushup"):
        for view in ("front", "side"):
            for offset in (0, 15, 30, 45):
                scoped = [r for r in rows if r["exercise"] == exercise and r["view"] == view and r["offset"] == offset]
                results["placement"][f"{exercise}/{view}/{offset}"] = {
                    m: macro(scoped, m) for m in ("rules", "mlp", "cnn")
                } | {f"{m}_rated": macro(scoped, m, True) for m in ("rules", "mlp", "cnn")}
    nominal = [r for r in rows if r["offset"] == 0]
    results["unseen_nominal_per_error"] = per_error(nominal)
    results["unseen_nominal_macro"] = {
        exercise: {m: macro([r for r in nominal if r["exercise"] == exercise], m) for m in ("rules", "mlp", "cnn")}
        | {f"{m}_rated": macro([r for r in nominal if r["exercise"] == exercise], m, True) for m in ("rules", "mlp", "cnn")}
        for exercise in ("squat", "pushup")
    }

    real_records = {p.parent.name: json.loads(p.read_text()) for p in arguments.real.glob("*/*.json")}
    for set_id, record in real_records.items():
        INTENDED[set_id] = record.get("intendedErrors", [])
    real = real_labels(load_examples(arguments.real))
    if arguments.real_truth:
        real = matched_reps(real, real_records, arguments.real_truth)
    real_rows = rows_for(real, models)
    # Reps the simulator built its people from: the models saw simulated versions of them in training, so they
    # are reported apart and don't count as a test.
    from simulate import BASE_REPS
    base = {(prefix, index) for reps_by_set in BASE_REPS.values() for prefix, indexes in reps_by_set for index in indexes}
    for row in real_rows:
        row["base"] = (row["set"][:8], row["rep"]) in base
    results["real_check_base_reps"] = [
        {"error": e, "view": v, "label": "absent", "reps": len(s), **{m: sum(r[m] for r in s) for m in ("rules", "mlp", "cnn")},
         "rules_cant_tell": sum(r["rules_cant_tell"] for r in s)}
        for e in sorted({r["error"] for r in real_rows}) for v in ("front", "side")
        if (s := [r for r in real_rows if r["base"] and r["error"] == e and r["view"] == v and r["label"] == "absent"])
    ]
    real_rows = [r for r in real_rows if not r["base"]]
    check = []
    for error in sorted({r["error"] for r in real_rows}):
        for view in ("front", "side"):
            for label in ("present", "absent"):
                scoped = [r for r in real_rows if r["error"] == error and r["view"] == view and r["label"] == label]
                if not scoped or (label == "absent" and not any(
                        r["error"] == error and r["view"] == view and r["label"] == "present" for r in real_rows)
                        and view not in TAXONOMY_VIEWS.get(error, set())):
                    continue
                check.append({"error": error, "view": view, "label": label, "reps": len(scoped),
                              **{m: sum(r[m] for r in scoped) for m in ("rules", "mlp", "cnn")},
                              "rules_cant_tell": sum(r["rules_cant_tell"] for r in scoped)})
    results["real_check"] = check

    if arguments.coreml:
        results["coreml"] = coreml_section(arguments.coreml, [r for r in placement if manifest[r.set_id]["yawOffset"] == "0"], models)

    arguments.out.mkdir(parents=True, exist_ok=True)
    (arguments.out / "results.json").write_text(json.dumps(results, indent=1))
    with open(arguments.out / "placement_rows.csv", "w", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    print(json.dumps({k: v for k, v in results.items() if k not in ("unseen_nominal_per_error",)}, indent=1))


if __name__ == "__main__":
    main()
