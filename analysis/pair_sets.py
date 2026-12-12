"""Pair sets that two phones recorded at the same time, one from the front and one from the side.

On recording day each set is filmed by phone A from the front and phone B from the side (see
`docs/recording-day.md`). This finds each front set's side partner, lines up the two phones' clocks, and
matches their reps, so one label per rep can cover both views.

- **Pairing:** same participant, exercise, instruction, and intended errors, opposite views, and start times
  within 30 seconds. Closest start times are paired first.
- **Clock offset:** each set's start time gives a first guess. It's refined by sliding the side set's vertical
  body motion (hips for squats, shoulders for push-ups and sit-ups, which rise and fall in both views) against
  the front set's, within 2 seconds of the guess, and keeping the best correlation.
- **Reps:** a front rep and a side rep match when their bottoms are within 0.6 s of each other once the
  clocks are lined up. Each rep matches at most once.

`pair` writes `pairs.csv` next to the sets directory and lists sets without a partner, pairs whose rep counts
differ, and pairs whose motion lines up poorly, so they can be re-recorded while the room is still set up.

`propagate` copies one labeler's labels from each pair's side set (the one labeled in the tool) to the matched
reps of its front set, and runs after the final labels are settled. A front rep with no side match stays
unlabeled.

Usage: .venv/bin/python pair_sets.py pair <sets-directory> [--out pairs.csv]
       .venv/bin/python pair_sets.py propagate <pairs.csv> <labels-directory> [--labeler final]
"""

import argparse
import csv
import json
from datetime import datetime
from pathlib import Path

import numpy as np

MAX_START_GAP_S = 30
SEARCH_S = 2.0
STEP_MS = 20
MATCH_S = 0.6
WARN_CORRELATION = 0.6
# The body part whose height rises and falls through each rep in both views.
TRACKED = {"squat": (23, 24), "pushup": (11, 12), "situp": (11, 12)}


def load(directory: Path) -> list[dict]:
    records = []
    for path in sorted(directory.glob("*/*.json")):
        record = json.loads(path.read_text())
        record["_started"] = datetime.fromisoformat(record["startedAt"].replace("Z", "+00:00")).timestamp()
        records.append(record)
    return records


def key(record: dict) -> tuple:
    return (record["participantId"], record["exercise"], record["intent"], tuple(sorted(record["intendedErrors"])))


def height_signal(record: dict) -> tuple[np.ndarray, np.ndarray]:
    """Times (ms) and a standardized height of the tracked body part, larger when higher in the image.

    Not divided by a body length: the phone doesn't move during a set, so standardizing is enough, and from the
    front the torso points at the camera, so its length in the image is small and noisy."""
    left, right = TRACKED[record["exercise"]]
    times, values = [], []
    for frame in record["frames"]:
        points = frame["landmarks"]
        if points is None:
            continue
        times.append(frame["ptsMs"])
        values.append(-(points[left][1] + points[right][1]) / 2)
    times, values = np.array(times, dtype=float), np.array(values, dtype=float)
    if len(values) > 1:
        values = (values - values.mean()) / max(values.std(), 1e-9)
    return times, values


def best_offset(front: dict, side: dict) -> tuple[float, float]:
    """Front clock minus side clock at the same moment, in ms, and the correlation there."""
    guess = (side["_started"] - front["_started"]) * 1000
    front_t, front_v = height_signal(front)
    side_t, side_v = height_signal(side)
    if len(front_t) < 10 or len(side_t) < 10:
        return guess, float("nan")
    best = (guess, -2.0)
    for offset in np.arange(guess - SEARCH_S * 1000, guess + SEARCH_S * 1000 + 1, STEP_MS):
        # Side frame at time s happened when the front clock read s + offset.
        shifted = side_t + offset
        inside = (shifted >= front_t[0]) & (shifted <= front_t[-1])
        if inside.sum() < 30:
            continue
        resampled = np.interp(shifted[inside], front_t, front_v)
        a, b = resampled - resampled.mean(), side_v[inside] - side_v[inside].mean()
        correlation = float((a * b).sum() / max(np.sqrt((a * a).sum() * (b * b).sum()), 1e-9))
        if correlation > best[1]:
            best = (float(offset), correlation)
    return best


def match_reps(front: dict, side: dict, offset: float) -> list[tuple[int, int]]:
    """(side rep index, front rep index) pairs, closest bottoms first."""
    candidates = sorted(
        (abs(f["bottomPtsMs"] - (s["bottomPtsMs"] + offset)), s["index"], f["index"])
        for s in side["reps"] for f in front["reps"]
    )
    used_side, used_front, matches = set(), set(), []
    for gap, s, f in candidates:
        if gap > MATCH_S * 1000 or s in used_side or f in used_front:
            continue
        used_side.add(s)
        used_front.add(f)
        matches.append((s, f))
    return sorted(matches)


def pair(directory: Path, out: Path) -> None:
    records = load(directory)
    fronts = [r for r in records if r["view"] == "front"]
    sides = [r for r in records if r["view"] == "side"]
    candidates = sorted(
        (abs(f["_started"] - s["_started"]), f["setId"], s["setId"])
        for f in fronts for s in sides
        if key(f) == key(s) and abs(f["_started"] - s["_started"]) <= MAX_START_GAP_S
    )
    by_id = {r["setId"]: r for r in records}
    paired, rows = set(), []
    for _, front_id, side_id in candidates:
        if front_id in paired or side_id in paired:
            continue
        paired |= {front_id, side_id}
        front, side = by_id[front_id], by_id[side_id]
        offset, correlation = best_offset(front, side)
        matches = match_reps(front, side, offset)
        rows.append({
            "side_set": side_id, "front_set": front_id, "participant": front["participantId"],
            "exercise": front["exercise"], "intent": front["intent"],
            "intended": ",".join(front["intendedErrors"]), "offset_ms": round(offset),
            "correlation": round(correlation, 3), "side_reps": len(side["reps"]), "front_reps": len(front["reps"]),
            "matched": len(matches), "rep_map": ";".join(f"{s}:{f}" for s, f in matches),
        })

    rows.sort(key=lambda row: by_id[row["side_set"]]["_started"])
    fields = ["side_set", "front_set", "participant", "exercise", "intent", "intended", "offset_ms", "correlation",
              "side_reps", "front_reps", "matched", "rep_map"]
    with open(out, "w", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)

    print(f"{len(rows)} pairs written to {out}")
    print(f'{"side":8} {"front":8} {"who":4} {"exercise":8} {"intent":10} {"offset":>8} {"corr":>5} {"reps s/f/matched":>17}')
    for row in rows:
        flags = []
        if not row["correlation"] >= WARN_CORRELATION:
            flags.append("motion lines up poorly")
        if not row["side_reps"] == row["front_reps"] == row["matched"]:
            flags.append("rep counts differ")
        print(f'{row["side_set"][:8]} {row["front_set"][:8]} {row["participant"]:4} {row["exercise"]:8} '
              f'{row["intent"]:10} {row["offset_ms"]:7d}ms {row["correlation"]:5.2f} '
              f'{row["side_reps"]:>7}/{row["front_reps"]}/{row["matched"]}'
              + (f'   <- {", ".join(flags)}' if flags else ""))
    unpaired = [r for r in records if r["setId"] not in paired]
    if unpaired:
        print(f"\n{len(unpaired)} sets without a partner:")
        for r in sorted(unpaired, key=lambda r: r["_started"]):
            print(f'  {r["setId"][:8]} {r["participantId"]} {r["exercise"]} {r["view"]} {r["intent"]} '
                  f'{",".join(r["intendedErrors"])} started {r["startedAt"][11:19]}')


def read_pairs(path: Path) -> list[dict]:
    with open(path, newline="") as file:
        rows = list(csv.DictReader(file))
    for row in rows:
        row["rep_map"] = [tuple(int(x) for x in item.split(":")) for item in row["rep_map"].split(";") if item]
    return rows


def propagate(pairs_path: Path, labels: Path, labeler: str) -> None:
    copied = skipped = 0
    for row in read_pairs(pairs_path):
        source = labels / f'{row["side_set"]}.{labeler}.json'
        if not source.exists():
            skipped += 1
            continue
        record = json.loads(source.read_text())
        by_index = {rep["repIndex"]: rep for rep in record["reps"]}
        reps = [{**by_index[s], "repIndex": f, "copiedFromRep": s} for s, f in row["rep_map"] if s in by_index]
        output = {**record, "setId": row["front_set"], "copiedFrom": row["side_set"], "reps": reps}
        (labels / f'{row["front_set"]}.{labeler}.json').write_text(json.dumps(output, indent=1))
        copied += 1
    print(f"copied {labeler} labels to {copied} front sets; {skipped} side sets had no {labeler} labels yet")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    commands = parser.add_subparsers(dest="command", required=True)
    pairing = commands.add_parser("pair")
    pairing.add_argument("sets", type=Path)
    pairing.add_argument("--out", type=Path)
    copying = commands.add_parser("propagate")
    copying.add_argument("pairs", type=Path)
    copying.add_argument("labels", type=Path)
    copying.add_argument("--labeler", default="final")
    arguments = parser.parse_args()
    if arguments.command == "pair":
        pair(arguments.sets, arguments.out or arguments.sets.resolve().parent / "pairs.csv")
    else:
        propagate(arguments.pairs, arguments.labels, arguments.labeler)


if __name__ == "__main__":
    main()
