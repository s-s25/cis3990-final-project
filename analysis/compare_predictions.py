"""Compare the app's model predictions with Python's, on sets that `formcoach-replay --model` wrote.

The app computes each rep's features in Swift and runs the Core ML model. This computes them with `dataset.py`
and runs the same model with coremltools, then reports how far the probabilities differ and how many
present-or-absent calls change. Core ML prediction in coremltools only runs on macOS, so run this on the Mac.

Usage: .venv/bin/python compare_predictions.py <replayed-sets-directory> <models-directory> [--variant cnn_int8]
"""

import argparse
import json
from collections import defaultdict
from pathlib import Path

import coremltools as ct
import numpy as np

from dataset import ERRORS, load_sets, rep_examples
from train import sequence_inputs, summary_inputs


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("sets", type=Path)
    parser.add_argument("models", type=Path)
    parser.add_argument("--variant", default="cnn_int8")
    arguments = parser.parse_args()
    kind = arguments.variant.split("_")[0]

    models = {}
    for exercise in ERRORS:
        path = arguments.models / f"FormCoach_{exercise}_{arguments.variant}.mlpackage"
        if path.exists():
            metadata = json.loads((arguments.models / f"FormCoach_{exercise}_{kind}.json").read_text())
            models[exercise] = (ct.models.MLModel(str(path)), metadata)

    differences = defaultdict(list)
    flips = defaultdict(int)
    unmatched = 0
    for record in load_sets(arguments.sets):
        saved = {a["repIndex"]: a for a in record.get("modelAssessments") or []}
        if record["exercise"] not in models:
            continue
        model, metadata = models[record["exercise"]]
        reps = rep_examples(record)
        unmatched += len(set(saved) ^ {rep.rep_index for rep in reps})
        if not reps:
            continue
        inputs = (sequence_inputs if metadata["model"] == "cnn" else summary_inputs)(reps).astype(np.float32)
        for rep, row in zip(reps, inputs):
            app = saved.get(rep.rep_index)
            if app is None:
                continue
            python = model.predict({"features": row[None]})["probabilities"][0]
            for j, error in enumerate(metadata["errors"]):
                ours, theirs = app["probabilities"][error], float(python[j])
                differences[error].append(abs(ours - theirs))
                flips[error] += (ours >= metadata["threshold"]) != (theirs >= metadata["threshold"])

    if not differences:
        raise SystemExit("No model results to compare. Run formcoach-replay with --model first.")
    print(f"{'error':26} {'reps':>5} {'largest difference':>19} {'mean':>9} {'calls that differ':>18}")
    for error, values in differences.items():
        print(f"{error:26} {len(values):5d} {max(values):19.2e} {np.mean(values):9.2e} {flips[error]:18d}")
    every = [value for values in differences.values() for value in values]
    print(f"\n{len(every)} probabilities, largest difference {max(every):.2e}, "
          f"{sum(flips.values())} present-or-absent calls differ, {unmatched} reps only one side scored")


if __name__ == "__main__":
    main()
