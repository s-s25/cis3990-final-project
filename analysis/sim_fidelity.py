"""Measure how closely simulated sets match real ones, and fit the simulator's noise to real recordings.

`compare` measures real and simulated sets the same way, per exercise and camera view, and prints them side
by side:

- **image jitter** per joint group: the typical frame-to-frame wobble left after fitting a smooth curve through
  each landmark (Savitzky-Golay, 7 frames), as a share of the torso's length in the image;
- **3D jitter** per joint group, the same in meters, across the image (x, y) and in depth (z);
- **visibility** per joint group, for the side of the body nearer the camera and the side farther away (in a
  front view both sides count as near);
- **tracked**: the share of frames with a pose;
- **shoulder spread**: shoulder width across the image as a share of torso length. Near 0 from the side, about
  0.65 from the front. It checks that a simulated "side" camera really films from the side.
- **real-vs-simulated AUC**: a logistic regression on each rep's summary features (the MLP's inputs) tries to
  tell real reps from simulated ones, tested on sets it didn't train on. 0.5 means it can't tell them apart;
  1.0 means they're trivially different.

Only frames from one second before the first rep to one second after the last count, so walking into place
doesn't affect the numbers.

`calibrate` writes the real numbers to `sim_noise.json`, which `simulate.py` reads to set its noise.

Usage: .venv/bin/python sim_fidelity.py compare <real-sets> <sim-directory> [--out report.md]
       .venv/bin/python sim_fidelity.py calibrate <real-sets> [--out sim_noise.json]
"""

import argparse
import csv
import json
from collections import defaultdict
from datetime import date
from pathlib import Path

import numpy as np
from scipy.signal import savgol_filter
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import roc_auc_score
from sklearn.model_selection import GroupKFold
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler

from dataset import SUMMARY_FEATURES, rep_examples

GROUPS = {
    "face": list(range(11)), "shoulder": [11, 12], "elbow": [13, 14], "wrist": [15, 16],
    "hand": [17, 18, 19, 20, 21, 22], "hip": [23, 24], "knee": [25, 26], "ankle": [27, 28], "foot": [29, 30, 31, 32],
}
LEFT = {1, 2, 3, 7, 9} | set(range(11, 33, 2))
RIGHT = {4, 5, 6, 8, 10} | set(range(12, 33, 2))
SHOWN = ["shoulder", "hip", "knee", "ankle", "foot", "wrist"]
# Sets left out of calibration and comparison: November 10's front squat set with two minutes of setup and a
# second person walking through (see docs/m1-rep-segmentation-results.md).
EXCLUDED = {"86EF8EBE-847E-4FBB-A470-C679F00E1172"}
# More sets to leave out of fitting and comparison, one set ID or ID prefix per line, "#" for comments: the
# battery test, camera-placement checks, and anything else that isn't an ordinary set.
EXCLUDE_FILE = Path(__file__).resolve().parent.parent / "data" / "excluded_sets.txt"


def excluded(set_id: str) -> bool:
    if set_id in EXCLUDED:
        return True
    if EXCLUDE_FILE.exists():
        for line in EXCLUDE_FILE.read_text().splitlines():
            prefix = line.split("#")[0].strip()
            if prefix and set_id.upper().startswith(prefix.upper()):
                return True
    return False


def load(directory: Path, limit_per_kind: int | None = None, people: list[str] | None = None) -> list[dict]:
    """Sets with counted reps. `people` keeps only those real people and simulated people based on them."""
    records, counts = [], defaultdict(int)
    for path in sorted(directory.glob("*/*.json")):
        record = json.loads(path.read_text())
        kind = (record["exercise"], record["view"])
        if excluded(record["setId"]) or not record["reps"]:
            continue
        if people and record["participantId"].split("-")[0] not in people:
            continue
        if limit_per_kind and counts[kind] >= limit_per_kind:
            continue
        counts[kind] += 1
        records.append(record)
    return records


def exercise_window(record: dict) -> list[dict]:
    start = record["reps"][0]["startPtsMs"] - 1000
    end = record["reps"][-1]["endPtsMs"] + 1000
    return [frame for frame in record["frames"] if start <= frame["ptsMs"] <= end]


def residual(series: np.ndarray) -> np.ndarray:
    """What's left of each landmark after a smooth fit, over runs of consecutive posed frames."""
    if len(series) < 9:
        return np.empty((0,) + series.shape[1:])
    return series - savgol_filter(series, 7, 2, axis=0)


def near_side(visibility: np.ndarray, view: str) -> set[int]:
    """Joints on the side nearer the camera; in a front view, every joint."""
    if view == "front":
        return LEFT | RIGHT | {0}
    left = visibility[:, sorted(j for j in LEFT if j >= 11)].mean()
    right = visibility[:, sorted(j for j in RIGHT if j >= 11)].mean()
    return (LEFT if left >= right else RIGHT) | {0}


def measure_set(record: dict) -> dict:
    frames = exercise_window(record)
    width, height = record["capture"]["width"], record["capture"]["height"]
    posed = [frame for frame in frames if frame["landmarks"] is not None and frame["world"] is not None]
    out = {"exercise": record["exercise"], "view": record["view"], "set": record["setId"],
           "tracked": len(posed) / max(len(frames), 1)}
    if len(posed) < 15:
        return out
    image = np.array([frame["landmarks"] for frame in posed], dtype=float)
    world = np.array([frame["world"] for frame in posed], dtype=float)[:, :, :3]
    visibility = image[:, :, 3]
    pixels = image[:, :, :2] * [width, height]
    torso = np.median(np.linalg.norm(pixels[:, [11, 12]].mean(1) - pixels[:, [23, 24]].mean(1), axis=1))

    # Split into runs without a missing frame, so the smooth fit never bridges a gap.
    times = np.array([frame["ptsMs"] for frame in posed])
    breaks = np.where(np.diff(times) > 120)[0] + 1
    image_res, world_res = [], []
    for run in np.split(np.arange(len(posed)), breaks):
        image_res.append(residual(pixels[run]))
        world_res.append(residual(world[run]))
    image_res, world_res = np.concatenate(image_res), np.concatenate(world_res)

    near = near_side(visibility, record["view"])
    for group, joints in GROUPS.items():
        out[f"jitter_{group}"] = float(np.median(np.abs(image_res[:, joints, :]))) / torso
        out[f"world_xy_{group}"] = float(np.median(np.abs(world_res[:, joints, :2])))
        out[f"world_z_{group}"] = float(np.median(np.abs(world_res[:, joints, 2])))
        near_joints = [j for j in joints if j in near]
        far_joints = [j for j in joints if j not in near]
        out[f"vis_near_{group}"] = float(np.median(visibility[:, near_joints])) if near_joints else None
        out[f"vis_far_{group}"] = float(np.median(visibility[:, far_joints])) if far_joints else None
        # Within-set spread of the group's visibility from frame to frame.
        side = near_joints or joints
        out[f"vis_sd_{group}"] = float(np.std(visibility[:, side].mean(1)))
    shoulder_dx = np.abs(pixels[:, 11, 0] - pixels[:, 12, 0])
    torso_each = np.linalg.norm(pixels[:, [11, 12]].mean(1) - pixels[:, [23, 24]].mean(1), axis=1)
    out["shoulder_spread"] = float(np.median(shoulder_dx / np.maximum(torso_each, 1e-6)))
    return out


def summarize(rows: list[dict]) -> dict[tuple[str, str], dict]:
    """Median of each measure over sets, per exercise and view."""
    grouped = defaultdict(list)
    for row in rows:
        grouped[(row["exercise"], row["view"])].append(row)
    summary = {}
    for kind, items in grouped.items():
        keys = {key for item in items for key in item if key not in ("exercise", "view", "set")}
        summary[kind] = {"sets": len(items)}
        for key in keys:
            values = [item[key] for item in items if item.get(key) is not None]
            summary[kind][key] = float(np.median(values)) if values else None
            if key.startswith("vis_") and len(values) > 1:
                summary[kind][key + "_between_sd"] = float(np.std(values))
    return summary


def domain_auc(real: list[dict], simulated: list[dict], exercise: str, view: str, seed: int = 0) -> tuple[float | None, int, int]:
    """Cross-validated AUC of telling real reps from simulated ones, grouped by set."""
    def reps(records):
        return [rep for record in records if record["exercise"] == exercise and record["view"] == view
                for rep in rep_examples(record)]
    real_reps, sim_reps = reps(real), reps(simulated)
    if len(real_reps) < 5 or len(sim_reps) < 5:
        return None, len(real_reps), len(sim_reps)
    rng = np.random.default_rng(seed)
    if len(sim_reps) > 4 * len(real_reps):
        sim_reps = [sim_reps[i] for i in rng.choice(len(sim_reps), 4 * len(real_reps), replace=False)]
    x = np.stack([rep.summary for rep in real_reps + sim_reps])
    x = np.nan_to_num(x)
    y = np.array([1] * len(real_reps) + [0] * len(sim_reps))
    groups = np.array([rep.set_id for rep in real_reps + sim_reps])
    folds = min(5, len(set(groups[y == 1])), len(set(groups[y == 0])))
    if folds < 2:
        return None, len(real_reps), len(sim_reps)
    scores = np.zeros(len(y))
    for train, test in GroupKFold(n_splits=folds).split(x, y, groups):
        if len(set(y[train])) < 2:
            continue
        model = make_pipeline(StandardScaler(), LogisticRegression(C=0.1, max_iter=2000))
        model.fit(x[train], y[train])
        scores[test] = model.predict_proba(x[test])[:, 1]
    return float(roc_auc_score(y, scores)), len(real_reps), len(sim_reps)


def feature_gaps(real: list[dict], simulated: list[dict], exercise: str, view: str) -> tuple[float, float, list] | None:
    """How far apart real and simulated reps are, feature by feature: the median standardized difference
    (|mean difference| / pooled standard deviation) over the rep summary features, the share of features
    more than one standard deviation apart, and the five largest. Unlike the AUC, this doesn't saturate as
    soon as any one feature differs."""
    def summaries(records):
        return [rep.summary for record in records if record["exercise"] == exercise and record["view"] == view
                for rep in rep_examples(record)]
    a, b = summaries(real), summaries(simulated)
    if len(a) < 2 or len(b) < 2:
        return None
    a, b = np.stack(a), np.stack(b)
    with np.errstate(all="ignore"):
        pooled = np.sqrt((np.nanvar(a, 0) + np.nanvar(b, 0)) / 2)
        gap = np.abs(np.nanmean(a, 0) - np.nanmean(b, 0)) / np.where(pooled > 1e-9, pooled, np.nan)
    keep = np.isfinite(gap)
    order = [i for i in np.argsort(-np.nan_to_num(gap, nan=-1)) if keep[i]][:5]
    return float(np.median(gap[keep])), float((gap[keep] > 1).mean()), [(SUMMARY_FEATURES[i], float(gap[i])) for i in order]


def fmt(value, digits=3) -> str:
    return "–" if value is None else f"{value:.{digits}f}"


def compare(real_dir: Path, sim_dir: Path, out: Path | None, real_people: list[str] | None = None,
            sim_people: list[str] | None = None) -> None:
    real = load(real_dir, people=real_people)
    sim_sets = sim_dir / "sets" if (sim_dir / "sets").exists() else sim_dir
    simulated = load(sim_sets, limit_per_kind=40, people=sim_people)
    real_summary = summarize([measure_set(r) for r in real])
    sim_summary = summarize([measure_set(r) for r in simulated])
    lines = [f"# Real vs. simulated sets", "",
             f"Run on {date.today().isoformat()}. Real: `{real_dir}`"
             + (f" ({', '.join(real_people)})" if real_people else "") + f". Simulated: `{sim_dir}`"
             + (f" (based on {', '.join(sim_people)})" if sim_people else "") + " (up to 40 sets per exercise and view).", ""]
    for kind in sorted(real_summary):
        if kind not in sim_summary:
            continue
        r, s = real_summary[kind], sim_summary[kind]
        auc, n_real, n_sim = domain_auc(real, simulated, *kind)
        gaps = feature_gaps(real, simulated, *kind)
        gap_text = "" if gaps is None else (
            f"Feature gap: median **{gaps[0]:.2f}** SD, {gaps[1]:.0%} of features over 1 SD; largest "
            + ", ".join(f"{name} {value:.1f}" for name, value in gaps[2]) + ". ")
        lines += [f"## {kind[0]}, {kind[1]} view ({r['sets']} real sets, {s['sets']} simulated)", "",
                  f"Real-vs-simulated AUC: **{fmt(auc, 2)}** ({n_real} real reps, {n_sim} simulated). " + gap_text +
                  f"Shoulder spread: real {fmt(r['shoulder_spread'], 2)}, simulated {fmt(s['shoulder_spread'], 2)}. "
                  f"Tracked: real {fmt(r['tracked'], 2)}, simulated {fmt(s['tracked'], 2)}.", "",
                  "| Joints | Image jitter (real / sim) | 3D jitter xy, mm | 3D jitter z, mm | Visibility near | Visibility far |",
                  "|---|---|---|---|---|---|"]
        for group in SHOWN:
            def pair(key, scale=1.0, digits=3):
                a, b = r.get(key), s.get(key)
                return f"{fmt(a * scale if a is not None else None, digits)} / {fmt(b * scale if b is not None else None, digits)}"
            lines.append(f"| {group} | {pair('jitter_' + group, digits=4)} | {pair('world_xy_' + group, 1000, 1)} | "
                         f"{pair('world_z_' + group, 1000, 1)} | {pair('vis_near_' + group, digits=2)} | {pair('vis_far_' + group, digits=2)} |")
        lines.append("")
    text = "\n".join(lines)
    print(text)
    if out:
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(text + "\n")


DEPTH_JOINTS = {"squat": (23, 25, 27), "pushup": (11, 13, 15), "situp": (11, 23, 25)}


def _angle(a: np.ndarray, vertex: np.ndarray, b: np.ndarray) -> np.ndarray:
    u, v = a - vertex, b - vertex
    cos = (u * v).sum(-1) / np.maximum(np.linalg.norm(u, axis=-1) * np.linalg.norm(v, axis=-1), 1e-9)
    return np.degrees(np.arccos(np.clip(cos, -1, 1)))


def _depth_ranges(record: dict) -> tuple[float, float] | None:
    """The range (5th to 95th percentile) of the joint angle that closes through a rep, in the image on the
    near side and in the 3D landmarks (both sides averaged), over the exercise window."""
    frames = [f for f in exercise_window(record) if f["landmarks"] and f["world"]]
    if len(frames) < 30:
        return None
    image = np.array([f["landmarks"] for f in frames])[:, :, :2] * [record["capture"]["width"], record["capture"]["height"]]
    world = np.array([f["world"] for f in frames])[:, :, :3]
    visibility = np.array([f["landmarks"] for f in frames])[:, :, 3]
    a, b, c = DEPTH_JOINTS[record["exercise"]]
    left_near = visibility[:, [a, b, c]].mean() >= visibility[:, [a + 1, b + 1, c + 1]].mean()
    near = (a, b, c) if left_near else (a + 1, b + 1, c + 1)
    spread = lambda x: float(np.percentile(x, 95) - np.percentile(x, 5))  # noqa: E731
    image_range = spread(_angle(image[:, near[0]], image[:, near[1]], image[:, near[2]]))
    world_angle = (_angle(world[:, a], world[:, b], world[:, c]) + _angle(world[:, a + 1], world[:, b + 1], world[:, c + 1])) / 2
    return image_range, spread(world_angle)


def range_kept(records: list[dict]) -> dict[tuple[str, str], float]:
    """How much of the true range of motion MediaPipe's 3D landmarks keep, per exercise and view.

    The near-side image angle in a side view stands in for the truth. For front views, whose image doesn't
    show that angle, it's compared with the same person's side-view sets of the exercise."""
    measured = {r["setId"]: (r, _depth_ranges(r)) for r in records if r["reps"]}
    reference = defaultdict(list)
    for record, ranges in measured.values():
        if ranges and record["view"] == "side":
            reference[(record["participantId"], record["exercise"])].append(ranges[0])
    kept = defaultdict(list)
    for record, ranges in measured.values():
        truth = reference.get((record["participantId"], record["exercise"]))
        if ranges and truth:
            kept[(record["exercise"], record["view"])].append(ranges[1] / float(np.median(truth)))
    return {key: float(np.clip(np.median(values), 0.4, 1.0)) for key, values in kept.items()}


def calibrate(real_dir: Path, out: Path, people: list[str] | None = None) -> None:
    records = load(real_dir, people=people)
    rows = [measure_set(r) for r in records]
    summary = summarize(rows)
    kept = range_kept(records)
    profiles = {}
    for (exercise, view), values in summary.items():
        profile = {"sets": values["sets"], "tracked": values["tracked"], "worldRangeKept": kept.get((exercise, view)),
                   "groups": {}}
        for group in GROUPS:
            profile["groups"][group] = {
                "jitter": values.get(f"jitter_{group}"),
                "worldXY": values.get(f"world_xy_{group}"),
                "worldZ": values.get(f"world_z_{group}"),
                "visNear": values.get(f"vis_near_{group}"),
                "visFar": values.get(f"vis_far_{group}"),
                "visBetweenSd": values.get(f"vis_near_{group}_between_sd") or 0.05,
                "visFrameSd": values.get(f"vis_sd_{group}"),
            }
        profiles[f"{exercise}/{view}"] = profile
    participants = sorted({r["participantId"] for r in records})
    output = {"measuredOn": date.today().isoformat(), "source": str(real_dir), "participants": participants,
              "note": "Fitted by sim_fidelity.py calibrate. Exercise/view pairs missing here fall back in simulate.py.",
              "profiles": profiles}
    out.write_text(json.dumps(output, indent=1) + "\n")
    print(f"wrote {out}: " + ", ".join(f"{k} ({v['sets']} sets, 3D keeps {v['worldRangeKept'] or 0:.2f} of the range)"
                                      for k, v in sorted(profiles.items())))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    commands = parser.add_subparsers(dest="command", required=True)
    comparing = commands.add_parser("compare")
    comparing.add_argument("real", type=Path)
    comparing.add_argument("sim", type=Path)
    comparing.add_argument("--out", type=Path)
    comparing.add_argument("--real-people", nargs="+", help="only these real people, e.g. T02")
    comparing.add_argument("--sim-people", nargs="+", help="only simulated people based on these, e.g. T01")
    fitting = commands.add_parser("calibrate")
    fitting.add_argument("real", type=Path)
    fitting.add_argument("--out", type=Path, default=Path(__file__).resolve().parent / "sim_noise.json")
    fitting.add_argument("--people", nargs="+", help="fit on these people only, e.g. T01")
    arguments = parser.parse_args()
    if arguments.command == "compare":
        compare(arguments.real, arguments.sim, arguments.out, arguments.real_people, arguments.sim_people)
    else:
        calibrate(arguments.real, arguments.out, arguments.people)


if __name__ == "__main__":
    main()
