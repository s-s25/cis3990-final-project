"""Rep counting on real sets against hand counts: reps matched, missed, and counted that weren't there.

The hand counts come from `review_sets.py` sheets: each set's movement trace, checked against the frames. A truth
file row gives the set ID prefix, the true number of reps, and either `app` (the app's reps were each checked to be
a real rep) or the times of the real reps in seconds from the set's first frame. A counted rep matches a real one
when the real rep's time falls inside it, give or take half a second; each real rep matches at most once.

Usage: .venv/bin/python real_counts.py <replayed-sets> <truth.csv> [--out counts.json]
"""

import argparse
import csv
import json
from collections import defaultdict
from pathlib import Path

SLACK_S = 0.5


def match(reps: list[dict], start_ms: int, truth: list[float]) -> tuple[int, int, int]:
    """(matched, missed, extra) for one set."""
    spans = [((r["startPtsMs"] - start_ms) / 1000 - SLACK_S, (r["endPtsMs"] - start_ms) / 1000 + SLACK_S) for r in reps]
    used = set()
    matched = 0
    for t in truth:
        hit = next((i for i, (a, b) in enumerate(spans) if i not in used and a <= t <= b), None)
        if hit is not None:
            used.add(hit)
            matched += 1
    return matched, len(truth) - matched, len(reps) - len(used)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("sets", type=Path)
    parser.add_argument("truth", type=Path)
    parser.add_argument("--out", type=Path)
    arguments = parser.parse_args()

    records = {p.parent.name: json.loads(p.read_text()) for p in arguments.sets.glob("*/*.json")}
    rows = []
    for row in csv.DictReader(arguments.truth.open()):
        set_id = next(k for k in records if k.startswith(row["setId"]))
        record = records[set_id]
        start = record["frames"][0]["ptsMs"]
        if row["repTimes"] == "app":
            assert len(record["reps"]) == int(row["trueReps"]), set_id
            matched, missed, extra = len(record["reps"]), 0, 0
        else:
            truth = [float(t) for t in row["repTimes"].split(";")]
            assert len(truth) == int(row["trueReps"]), set_id
            matched, missed, extra = match(record["reps"], start, truth)
        rows.append({"setId": set_id, "exercise": record["exercise"], "view": record["view"],
                     "intent": record["intent"], "trueReps": int(row["trueReps"]), "counted": len(record["reps"]),
                     "matched": matched, "missed": missed, "extra": extra})

    groups = defaultdict(lambda: defaultdict(int))
    for r in rows:
        g = groups[(r["exercise"], r["view"])]
        g["sets"] += 1
        g["exact"] += r["counted"] == r["trueReps"]
        for key in ("trueReps", "counted", "matched", "missed", "extra"):
            g[key] += r[key]
    print(f"{'exercise':8} {'view':5} {'sets':>4} {'exact':>5} {'true':>5} {'counted':>7} {'matched':>7} {'missed':>6} {'extra':>5}")
    for (exercise, view), g in sorted(groups.items()):
        print(f"{exercise:8} {view:5} {g['sets']:4} {g['exact']:5} {g['trueReps']:5} {g['counted']:7} {g['matched']:7} "
              f"{g['missed']:6} {g['extra']:5}")
    if arguments.out:
        arguments.out.write_text(json.dumps({"sets": rows, "groups": {f"{e}/{v}": g for (e, v), g in groups.items()}},
                                            indent=1))


if __name__ == "__main__":
    main()
