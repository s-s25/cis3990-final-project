"""Labels each counted rep from its set's instruction, in `label_sets.py`'s file format.

A correct set's reps get every error absent. A deliberate set's reps get the intended errors present; the
others are left unlabeled, which training masks out. Natural sets are skipped. A counted rep that matches no
hand-counted rep (within 0.5 s of its bottom), such as getting into position, is marked unusable.

These are the labels `december-12-results.md` scored the rules and models against, written out so `train.py`
can learn from real reps.

Usage: .venv/bin/python instruction_labels.py <replayed-sets> <truth.csv> <labels-directory>
"""

import argparse
import csv
import json
from pathlib import Path

from dataset import load_sets

MATCH_SECONDS = 0.5
LABELER = "instructions"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("sets", type=Path)
    parser.add_argument("truth", type=Path)
    parser.add_argument("labels", type=Path)
    arguments = parser.parse_args()

    with arguments.truth.open() as f:
        truth = {row["setId"]: [float(t) for t in row["repTimes"].split(";")] for row in csv.DictReader(f)}
    arguments.labels.mkdir(parents=True, exist_ok=True)
    written = usable = unusable = 0
    for record in load_sets(arguments.sets):
        times = next((v for k, v in truth.items() if record["setId"].startswith(k)), None)
        if times is None or record["intent"] not in ("correct", "deliberate"):
            continue
        errors = _errors(record)
        intended = set(record.get("intendedErrors") or [])
        reps = []
        for rep in record["reps"]:
            bottom = rep["bottomPtsMs"] / 1000
            matched = any(abs(bottom - t) <= MATCH_SECONDS for t in times)
            if record["intent"] == "correct":
                labels = {e: "absent" for e in errors}
            else:
                labels = {e: "present" for e in errors if e in intended}
            reps.append({"repIndex": rep["index"], "unusable": not matched,
                         "unusableReason": "" if matched else "no hand-counted rep here", "labels": labels, "done": True})
            usable += matched
            unusable += not matched
        out = {"setId": record["setId"], "labeler": LABELER, "reps": reps}
        (arguments.labels / f"{record['setId']}.{LABELER}.json").write_text(json.dumps(out, indent=1))
        written += 1
    print(f"{written} sets: {usable} labeled reps, {unusable} unusable")


def _errors(record: dict) -> list[str]:
    prefix = record["exercise"] + "_"
    return sorted({e for a in record.get("assessments", []) for e in a["verdicts"] if e.startswith(prefix)})


if __name__ == "__main__":
    main()
