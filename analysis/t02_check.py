"""Every error's flags on a held-out person's real reps, for the rules and each model candidate.

sim_results.py's real check keeps only the rows its error taxonomy rates for a view; this one lists every error from
every view, which is what docs/t02-results.md and the report's T02 table use. It also scores sit-ups, which
sim_results leaves out, against each deliberate set's intended error. Only reps matched to a hand count are scored.

Usage: .venv/bin/python t02_check.py ../data/replay/t02 ../data/rep_truth_2026-12-12-T02.csv \
           A=../data/sim-v3/models B=../data/simreal-v4/models [--out ../data/results/t02/all_errors.json]
"""
import runtime  # noqa: I001  configure() runs first

import argparse
import json
from collections import defaultdict
from pathlib import Path

import sim_results as sr
from dataset import load_examples


def tally(rows: list[dict], keep=lambda row: True) -> dict:
    counts = defaultdict(lambda: defaultdict(int))
    for row in rows:
        if keep(row):
            cell = counts[f"{row['error']}|{row['view']}|{row['label']}"]
            cell["reps"] += 1
            for method in ("rules", "rules_cant_tell", "mlp", "cnn"):
                cell[method] += int(row[method])
    return {key: dict(value) for key, value in sorted(counts.items())}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("real", type=Path)
    parser.add_argument("truth", type=Path)
    parser.add_argument("candidates", nargs="+", help="NAME=models-directory")
    parser.add_argument("--out", type=Path, default=Path("../data/results/t02/all_errors.json"))
    arguments = parser.parse_args()
    runtime.configure()

    records = {p.parent.name: json.loads(p.read_text()) for p in arguments.real.glob("*/*.json")}
    for set_id, record in records.items():
        sr.INTENDED[set_id] = record.get("intendedErrors", [])
    examples = load_examples(arguments.real)
    squats_pushups = sr.matched_reps(sr.real_labels([r for r in examples if r.exercise != "situp"]), records, arguments.truth)
    situps = [r for r in examples if r.exercise == "situp"]
    for rep in situps:  # deliberate sets only: each rep has its set's intended error
        rep.labels = {error: "present" for error in records[rep.set_id].get("intendedErrors", [])}
    situps = sr.matched_reps(situps, records, arguments.truth)

    results = {}
    for candidate in arguments.candidates:
        name, directory = candidate.split("=", 1)
        models = sr.load_models(Path(directory))
        results[name] = {
            "squat_pushup": tally(sr.rows_for(squats_pushups, models)),
            "situp_deliberate": tally(sr.rows_for(situps, models), lambda row: row["label"] == "present"),
        }
        print(f"=== candidate {name}  (reps: rules flagged (can't tell), MLP, CNN)")
        for section in results[name].values():
            for key, cell in section.items():
                print(f"  {key:42} n={cell['reps']:2d}  rules {cell['rules']} ({cell['rules_cant_tell']})  "
                      f"MLP {cell['mlp']}  CNN {cell['cnn']}")
    arguments.out.parent.mkdir(parents=True, exist_ok=True)
    arguments.out.write_text(json.dumps(results, indent=1))
    print(arguments.out)


if __name__ == "__main__":
    main()
