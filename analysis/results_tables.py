"""Make the results tables for docs/: rep counting accuracy, pose model speed, feedback latency, and battery.

Rep counting needs the real count for each set, counted by hand from the video. `template` writes a CSV with
one row per set and the app's count filled in; add the real count in `actual_reps`, and set `use` to `no`
for false starts. Running it again adds only new sets and keeps what you've typed.

Accuracy for a row is 1 - sum(|app - actual|) / sum(actual) over its sets, so an over-count in one set
can't cancel an under-count in another.

Usage: .venv/bin/python results_tables.py template <sets-directory> <counts.csv>
       .venv/bin/python results_tables.py report <sets-directory> <counts.csv>
"""

import csv
import statistics
import sys
from collections import defaultdict
from pathlib import Path

from dataset import load_sets

COLUMNS = ["setId", "started", "participant", "exercise", "view", "intent", "signal", "model", "delegate",
           "app_reps", "actual_reps", "use", "notes"]
EXERCISE_ORDER = {"squat": 0, "pushup": 1, "situp": 2}


def duration_seconds(record: dict) -> float:
    frames = record["frames"]
    return (frames[-1]["ptsMs"] - frames[0]["ptsMs"]) / 1000 if len(frames) > 1 else 0.0


def row_for(record: dict) -> dict:
    return {
        "setId": record["setId"], "started": record["startedAt"][:16], "participant": record["participantId"],
        "exercise": record["exercise"], "view": record["view"], "intent": record["intent"],
        # The signal setting only applies from the front; side views always count with a joint angle.
        "signal": record["segmenterConfig"]["signal"]["variant"] if record["view"] == "front" else "joint angle",
        "model": record["pose"]["model"],
        "delegate": record["pose"]["delegate"], "app_reps": len(record["reps"]), "actual_reps": "", "use": "yes",
        "notes": "",
    }


def template(sets: Path, path: Path) -> None:
    existing = {}
    if path.exists():
        with open(path, newline="") as file:
            existing = {row["setId"]: row for row in csv.DictReader(file)}
    records = load_sets(sets)
    rows = [existing.get(record["setId"]) or row_for(record) for record in records]
    rows += [row for set_id, row in existing.items() if set_id not in {r["setId"] for r in records}]
    with open(path, "w", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=COLUMNS)
        writer.writeheader()
        writer.writerows(rows)
    added = len(rows) - len(existing)
    print(f"wrote {path}: {len(rows)} sets, {added} new. Fill in actual_reps, and set use to no for false starts.")


def rep_table(sets: Path, path: Path) -> list[str]:
    with open(path, newline="") as file:
        rows = [row for row in csv.DictReader(file) if row["use"].strip().lower() == "yes" and row["actual_reps"].strip()]
    groups: dict[tuple, list[dict]] = defaultdict(list)
    for row in rows:
        groups[(row["exercise"], row["view"], row["signal"], row["participant"])].append(row)
    lines = ["| Exercise | View | Signal | Person | Sets | Actual reps | App reps | Miscounted | Accuracy |",
             "|---|---|---|---|---|---|---|---|---|"]
    totals: dict[tuple, list[int]] = defaultdict(lambda: [0, 0, 0])
    for key in sorted(groups, key=lambda k: (EXERCISE_ORDER.get(k[0], 9), k[1], k[2], k[3])):
        actual = sum(int(r["actual_reps"]) for r in groups[key])
        app = sum(int(r["app_reps"]) for r in groups[key])
        missed = sum(abs(int(r["app_reps"]) - int(r["actual_reps"])) for r in groups[key])
        accuracy = 1 - missed / actual if actual else float("nan")
        for total_key in ((key[0], key[1], key[2]), ("all", "", "")):
            totals[total_key][0] += actual
            totals[total_key][1] += app
            totals[total_key][2] += missed
        lines.append(f"| {key[0]} | {key[1]} | {key[2]} | {key[3]} | {len(groups[key])} | {actual} | {app} | {missed} | {accuracy:.0%} |")
    lines += ["", "| Exercise | View | Signal | Actual reps | Miscounted | Accuracy |", "|---|---|---|---|---|---|"]
    for key, (actual, _, missed) in sorted(totals.items(), key=lambda kv: (kv[0][0] == "all", EXERCISE_ORDER.get(kv[0][0], 9), kv[0][1:])):
        lines.append(f"| {key[0]} | {key[1]} | {key[2]} | {actual} | {missed} | {1 - missed / actual if actual else float('nan'):.0%} |")
    return lines


def performance_table(records: list[dict]) -> list[str]:
    groups: dict[tuple, list[dict]] = defaultdict(list)
    for record in records:
        if duration_seconds(record) >= 5:
            groups[(record["pose"]["model"], record["pose"]["delegate"])].append(record)
    order = {"lite": 0, "full": 1, "heavy": 2}
    lines = ["| Model | Processor | Sets | Pose results per second (median, range) | Inference ms (median, range) | Worst thermal state |",
             "|---|---|---|---|---|---|"]
    states = ["nominal", "fair", "serious", "critical"]
    for key in sorted(groups, key=lambda k: (order.get(k[0], 9), k[1])):
        fps = [r["runtimeSummary"]["framesWithPose"] / duration_seconds(r) for r in groups[key]]
        inference = [r["runtimeSummary"]["meanInferenceMs"] for r in groups[key]]
        worst = max((r["runtimeSummary"]["thermalPeak"] for r in groups[key]), key=lambda s: states.index(s) if s in states else -1)
        lines.append(f"| {key[0]} | {key[1]} | {len(groups[key])} | {statistics.median(fps):.1f} ({min(fps):.1f}–{max(fps):.1f}) | "
                     f"{statistics.median(inference):.1f} ({min(inference):.1f}–{max(inference):.1f}) | {worst} |")
    return lines


def latency_lines(records: list[dict]) -> list[str]:
    latencies = sorted(a["decisionLatencyMs"] for r in records for a in r.get("assessments", []) if a["decisionLatencyMs"] is not None)
    if not latencies:
        return ["No rule decisions with a latency recorded."]
    p95 = latencies[min(len(latencies) - 1, round(0.95 * (len(latencies) - 1)))]
    return [f"From the frame that ended a rep to the rules' decision, across {len(latencies)} reps: "
            f"median {statistics.median(latencies):.0f} ms, 95th percentile {p95:.0f} ms, maximum {latencies[-1]:.0f} ms."]


def battery_lines(records: list[dict]) -> list[str]:
    lines = []
    for record in records:
        battery = record["runtimeSummary"].get("battery")
        minutes = duration_seconds(record) / 60
        if not battery or minutes < 5:
            continue
        start, end = battery["start"], battery["end"]
        charging = " (plugged in, so not a drain measurement)" if start["charging"] or end["charging"] else ""
        timeline = record["runtimeSummary"].get("thermalTimeline") or []
        thermal = ", ".join(f"{change['state']} at {change['ptsMs'] / 60000:.1f} min" for change in timeline) or "not recorded"
        posed = [f["ptsMs"] for f in record["frames"] if f["landmarks"] is not None]
        first, last = posed[: len(posed) // 10], posed[-(len(posed) // 10):] if posed else []
        rate = lambda times: (len(times) - 1) / ((times[-1] - times[0]) / 1000) if len(times) > 1 and times[-1] > times[0] else float("nan")  # noqa: E731
        lines.append(
            f"- Set {record['setId'][:8]} ({record['pose']['model']}, {record['pose']['delegate']}, video "
            f"{'on' if record['hasVideo'] else 'off'}): {minutes:.1f} min, battery {start['level']:.0%} to {end['level']:.0%}, "
            f"{(start['level'] - end['level']) * 100 / minutes * 20:.1f} points per 20 minutes{charging}. "
            f"Pose results per second {rate(first):.1f} in the first tenth, {rate(last):.1f} in the last tenth. Thermal: {thermal}."
        )
    return lines or ["No set of 5 minutes or longer with battery readings."]


def report(sets: Path, path: Path) -> None:
    records = load_sets(sets)
    lines = ["## Rep counting", ""] + rep_table(sets, path)
    lines += ["", "## Pose model speed on the phone", "", "Sets of at least 5 seconds. \"Pose results per second\" is frames with a pose divided by the set's length; the camera runs at 30.", ""]
    lines += performance_table(records)
    lines += ["", "## Feedback latency", ""] + latency_lines(records)
    lines += ["", "## Battery and heat over long sets", ""] + battery_lines(records)
    print("\n".join(lines))


if __name__ == "__main__":
    if len(sys.argv) != 4 or sys.argv[1] not in ("template", "report"):
        sys.exit(__doc__)
    command, sets_directory, counts = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
    template(sets_directory, counts) if command == "template" else report(sets_directory, counts)
