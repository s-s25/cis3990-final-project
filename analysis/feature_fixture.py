"""Write the test fixture that checks the app's Swift features against `dataset.py`.

The trained models are only as good as the features the phone gives them, so the app's feature code is tested
against this file's numbers. It takes one simulated set (never a real recording, so no one's data lands in git),
keeps the frames of its first reps plus a few frames on each side, and breaks some frames on purpose so the
edge cases get tested:

- one frame with landmarks but no world landmarks, which counts as no pose;
- two frames where the left knee sits on the left hip, so the knee and hip angles are undefined (NaN) and get
  filled like a missing pose, one of them on a rep's first frame.

Then it computes Python's model inputs for each rep twice: once as recorded, and once with the frame size
swapped and the other camera view, so the pixel scaling and the view flag are checked as well.

Python computes from the landmarks rounded to float32 first, because that is what the app reads (MediaPipe's
landmarks are floats). Otherwise the difference between float32 and float64 landmarks, up to about 5e-4 degrees
in an angle, would hide any smaller drift in the feature code itself.

Usage: .venv/bin/python feature_fixture.py <set-json> [--reps 2] [--out PATH]
"""

import argparse
import copy
import json
from pathlib import Path

import numpy as np

from dataset import FEATURE_VERSION, FRAME_FEATURES, FRAMES_PER_REP, LEFT_HIP, LEFT_KNEE, SUMMARY_FEATURES, rep_examples
from train import sequence_inputs, summary_inputs

DEFAULT_OUT = Path("../FormCoach/Packages/FormCoachCore/Tests/FormCoachCoreTests/Resources/feature-fixture.json")
MARGIN_FRAMES = 3


def rounded(values: np.ndarray) -> list:
    """Eight significant digits, which is past float32 precision and keeps the file small."""
    return np.vectorize(lambda x: float(f"{x:.8g}"), otypes=[float])(values).tolist()


def as_float32(record: dict) -> dict:
    """The record with every landmark value rounded to float32, as the app's Swift code reads it."""
    def landmarks(values: list | None) -> list | None:
        return None if values is None else np.array(values, dtype=np.float32).astype(float).tolist()
    return dict(record, frames=[dict(frame, landmarks=landmarks(frame["landmarks"]), world=landmarks(frame["world"]))
                                for frame in record["frames"]])


def trim(record: dict, reps: int) -> dict:
    """The first `reps` reps and the frames around each, which is all the features read."""
    record = copy.deepcopy(record)
    record["reps"] = record["reps"][:reps]
    times = [frame["ptsMs"] for frame in record["frames"]]
    keep = set()
    for rep in record["reps"]:
        inside = [i for i, t in enumerate(times) if rep["startPtsMs"] <= t <= rep["endPtsMs"]]
        keep.update(range(max(inside[0] - MARGIN_FRAMES, 0), min(inside[-1] + MARGIN_FRAMES + 1, len(times))))
    record["frames"] = [record["frames"][i] for i in sorted(keep)]
    return record


def break_frames(record: dict) -> list[str]:
    """Makes the edge cases described at the top. Returns what was changed, for the fixture's notes."""
    frames, reps = record["frames"], record["reps"]
    inside = [[i for i, f in enumerate(frames) if rep["startPtsMs"] <= f["ptsMs"] <= rep["endPtsMs"]] for rep in reps]
    posed = [[i for i in rep if frames[i]["landmarks"] is not None] for rep in inside]
    changes = []

    last = posed[0][-1]
    frames[last]["world"] = None
    changes.append(f"frame at {frames[last]['ptsMs']} ms: world landmarks removed")

    for i in (posed[0][len(posed[0]) // 3], posed[-1][0]):
        for key in ("landmarks", "world"):
            frames[i][key][LEFT_KNEE] = list(frames[i][key][LEFT_HIP])
        changes.append(f"frame at {frames[i]['ptsMs']} ms: left knee moved onto the left hip")
    return changes


def expected(record: dict) -> list[dict]:
    reps = rep_examples(as_float32(record))
    sequences, summaries = sequence_inputs(reps), summary_inputs(reps)
    if not (np.isfinite(sequences).all() and np.isfinite(summaries).all()):
        raise SystemExit("Python's features have NaN left in them, which the fixture can't hold.")
    return [{"repIndex": rep.rep_index, "sequence": rounded(sequence), "summary": rounded(summary)}
            for rep, sequence, summary in zip(reps, sequences, summaries)]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("set", type=Path)
    parser.add_argument("--reps", type=int, default=2)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    arguments = parser.parse_args()

    source = json.loads(arguments.set.read_text())
    if source["device"]["model"] != "simulated":
        raise SystemExit("Use a simulated set: real recordings must not be copied into git.")
    record = trim(source, arguments.reps)
    changes = break_frames(record)

    swapped = copy.deepcopy(record)
    swapped["capture"]["width"], swapped["capture"]["height"] = record["capture"]["height"], record["capture"]["width"]
    swapped["view"] = "side" if record["view"] == "front" else "front"

    cases = []
    for name, variant in (("as recorded", record), ("frame size swapped, other view", swapped)):
        cases.append({
            "name": name,
            "width": variant["capture"]["width"],
            "height": variant["capture"]["height"],
            "view": variant["view"],
            "reps": expected(variant),
        })

    fixture = {
        "about": "Python's model inputs for a simulated set, from analysis/feature_fixture.py. "
                 "Sequences are features x frames, as the CNN takes them; the last feature is the view flag.",
        "setId": record["setId"],
        "participantId": record["participantId"],
        "exercise": record["exercise"],
        "featureVersion": FEATURE_VERSION,
        "framesPerRep": FRAMES_PER_REP,
        "frameFeatures": FRAME_FEATURES,
        "summaryFeatures": SUMMARY_FEATURES,
        "changes": changes,
        "frames": record["frames"],
        "reps": record["reps"],
        "cases": cases,
    }
    arguments.out.parent.mkdir(parents=True, exist_ok=True)
    arguments.out.write_text(json.dumps(fixture, separators=(",", ":")) + "\n")
    size = arguments.out.stat().st_size / 1024
    print(f"wrote {arguments.out} ({size:.0f} KB): {len(record['frames'])} frames, {len(record['reps'])} reps")
    for change in changes:
        print(f"  {change}")


if __name__ == "__main__":
    main()
