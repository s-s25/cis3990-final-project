"""Summarize recorded FormCoach sets: one row per set, plus rule verdicts per rep.

Usage: .venv/bin/python summarize_sets.py <sets-directory> [--reps]
"""

import json
import statistics
import sys
from pathlib import Path


def load_sets(directory: Path) -> list[dict]:
    sets = [json.loads(path.read_text()) for path in sorted(directory.glob("*/*.json"))]
    return sorted(sets, key=lambda record: record["startedAt"])


def summarize(record: dict) -> dict:
    frames = record["frames"]
    seconds = frames[-1]["ptsMs"] / 1000 if frames else 0
    latencies = [a["decisionLatencyMs"] for a in record.get("assessments", []) if a["decisionLatencyMs"] is not None]
    runtime = record["runtimeSummary"]
    return {
        "set": record["setId"][:8],
        "started": record["startedAt"][11:19],
        "who": record["participantId"],
        "phone": record["device"]["model"],
        "exercise": record["exercise"],
        "view": record["view"],
        "intent": record["intent"],
        "intended": ",".join(e.split("_", 1)[1] for e in record["intendedErrors"]) or "-",
        "model": f'{record["pose"]["model"]}/{record["pose"]["delegate"]}',
        "orient": record["capture"]["orientation"],
        "secs": round(seconds, 1),
        "reps": len(record["reps"]),
        "poseFps": round(len(frames) / seconds, 1) if seconds else 0,
        "tracked%": round(100 * runtime["framesWithPose"] / max(len(frames), 1)),
        "inferMs": round(runtime["meanInferenceMs"], 1),
        "latencyMs": round(statistics.median(latencies)) if latencies else "-",
        "thermal": runtime["thermalPeak"],
        "memMB": round(runtime["memoryPeakMB"]) if runtime.get("memoryPeakMB") else "-",
        "video": "y" if record["hasVideo"] else "n",
    }


def print_table(rows: list[dict]) -> None:
    columns = list(rows[0])
    widths = {c: max(len(c), *(len(str(r[c])) for r in rows)) for c in columns}
    print("  ".join(c.ljust(widths[c]) for c in columns))
    for row in rows:
        print("  ".join(str(row[c]).ljust(widths[c]) for c in columns))


def print_reps(record: dict) -> None:
    print(f'\n{record["setId"][:8]} {record["exercise"]} {record["view"]} {record["intent"]}')
    assessments = {a["repIndex"]: a for a in record.get("assessments", [])}
    for rep in record["reps"]:
        assessment = assessments.get(rep["index"])
        if assessment is None:
            continue
        found = [e.split("_", 1)[1] for e, v in assessment["verdicts"].items() if v == "present"]
        seconds = (rep["endPtsMs"] - rep["startPtsMs"]) / 1000
        latency = assessment["decisionLatencyMs"]
        print(f'  rep {rep["index"]}: {rep["startPtsMs"] / 1000:5.1f}-{rep["endPtsMs"] / 1000:5.1f}s ({seconds:.1f}s)  '
              f'found: {", ".join(found) or "none"}  latency: {"-" if latency is None else f"{latency:.0f} ms"}')


if __name__ == "__main__":
    records = load_sets(Path(sys.argv[1]))
    print_table([summarize(r) for r in records])
    if "--reps" in sys.argv:
        for record in records:
            print_reps(record)
