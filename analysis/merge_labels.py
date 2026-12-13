"""Combine two labelers' files into the final labels used for training and evaluation.

Run it after `agreement.py`, so the kappa is recorded from before any discussion. For each rep:

- labeled by one person: their labels are used;
- labeled by both: errors they agree on are kept, and errors they disagree on are left blank.

The output is `<setId>.final.json` in the labels directory, in the labeling tool's format. Reps with a blank
error are unfinished, so settle them together in the tool:

    .venv/bin/python label_sets.py <sets-directory> --labeler final

Running this again keeps every rep already finished in the final files, so settled disagreements aren't lost.

Usage: .venv/bin/python merge_labels.py <labels-directory> <labeler-a> <labeler-b>
"""

import json
import sys
from datetime import datetime, timezone
from pathlib import Path


def by_set(directory: Path, labeler: str) -> dict[str, dict[int, dict]]:
    sets = {}
    for path in sorted(directory.glob(f"*.{labeler}.json")):
        record = json.loads(path.read_text())
        sets[record["setId"]] = {rep["repIndex"]: rep for rep in record["reps"] if rep["done"]}
    return sets


def merge_rep(a: dict | None, b: dict | None) -> tuple[dict, list[str]]:
    """The merged rep, and what the two labelers disagreed on."""
    if a is None or b is None:
        return dict(a or b), []
    if a["unusable"] and b["unusable"]:
        return {**a, "unusableReason": "; ".join(filter(None, {a["unusableReason"], b["unusableReason"]}))}, []
    if a["unusable"] != b["unusable"]:
        return {"repIndex": a["repIndex"], "unusable": False, "unusableReason": "", "labels": {}}, ["unusable"]
    agreed = {error: verdict for error, verdict in a["labels"].items() if b["labels"].get(error) == verdict}
    disputed = sorted(set(a["labels"]) - set(agreed))
    return {"repIndex": a["repIndex"], "unusable": False, "unusableReason": "", "labels": agreed}, disputed


def main(directory: Path, name_a: str, name_b: str) -> None:
    first, second = by_set(directory, name_a), by_set(directory, name_b)
    final = by_set(directory, "final")
    conflicts, written = [], 0
    for set_id in sorted(set(first) | set(second)):
        a, b = first.get(set_id, {}), second.get(set_id, {})
        reps = []
        for index in sorted(set(a) | set(b)):
            if index in final.get(set_id, {}):
                reps.append(final[set_id][index])
                continue
            merged, disputed = merge_rep(a.get(index), b.get(index))
            if disputed:
                conflicts.append((set_id, index, disputed))
            reps.append(merged)
        for rep in reps:
            rep["done"] = rep["unusable"] or not any(c[0] == set_id and c[1] == rep["repIndex"] for c in conflicts)
        output = {
            "schemaVersion": 1,
            "setId": set_id,
            "labeler": "final",
            "updatedAt": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "boundaryProblem": "",
            "mergedFrom": [name_a, name_b],
            "reps": reps,
        }
        (directory / f"{set_id}.final.json").write_text(json.dumps(output, indent=1))
        written += 1

    print(f"wrote {written} final label files to {directory}")
    if conflicts:
        print(f"\n{len(conflicts)} reps to settle together (label_sets.py ... --labeler final):")
        for set_id, index, disputed in conflicts:
            print(f"  set {set_id[:8]} rep {index + 1}: {', '.join(disputed)}")
    else:
        print("no disagreements left")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(Path(sys.argv[1]), sys.argv[2], sys.argv[3])
