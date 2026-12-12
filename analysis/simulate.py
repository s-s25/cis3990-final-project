"""Simulate exercise sets from the team's own recorded reps, with known form errors and camera setups.

We chose not to go through the IRB process, so only the two of us are recorded. Simulated people are built on
top of that real motion. Each simulated person is based on one of us, and each of their reps starts from one
of that person's recorded reps (MediaPipe's 3D world landmarks, from the side view), which then

1. **is cleaned up**: smoothed, turned to face forward by the hips and shoulders, and made left-right
   symmetric from the limbs nearer the recording phone, whose 3D estimate is much better than the far side's.
   Shoulder, hip, and stance widths come from the person's front-view sets, where they lie in the image plane;
2. **becomes a different person**: limb, torso, and width proportions, tempo, arm posture, and mirroring;
3. **gets form errors**, so every rep's label is known. When labeled real reps are given, half of the reps
   meant to show an error are real reps that showed it. The rest get it put in on purpose: depth and range
   errors replay the real rep cut off partway, and lean, knee valgus, heel lift, hip sag and pike, elbow flare,
   feet lifting, and neck pull move joints, with the change growing toward the deepest point of the rep;
4. **is filmed by a virtual phone** in front of or beside the person, at a chosen height, distance, and angle,
   which projects the skeleton into a 720x1280 or 1280x720 frame;
5. **gets MediaPipe-like errors**: jitter in the image and the 3D landmarks, stretched 3D depth, visibility
   for each joint on the near and far side of the body, and short dropouts. Jitter and visibility are fitted
   per joint and camera view to real recordings (`sim_noise.json`, from `sim_fidelity.py calibrate`).

Sets are written in the app's own `SetRecord` format, with no reps or rule verdicts. `formcoach-replay` then runs
them through the app's rep counter and rules, and `simulate.py label` matches the counted reps to the true ones
and writes labels for `train.py`. A simulated person's code starts with the real person it's based on, as in
`T02-S04`, so training and testing can be split by real person.

Version 2 (December 11, 2026) changed from version 1: people are turned by their hips and shoulders, not their
toes (one base set's 3D feet pointed 45 degrees off its shoulders, so its "side" views were three-quarter
views); bodies are made symmetric from the near side; noise and visibility are fitted to real recordings
instead of guessed; 3D depth is stretched rather than squashed (see `docs/simulation-results.md`); arm
posture varies; real error reps can be base motion; and sit-ups are simulated.

Usage:
    .venv/bin/python simulate.py generate <real-sets> <out> --people 8 [--labels ../data/labels --labeler final]
    .venv/bin/python simulate.py generate <real-sets> <out> --people 3 --first 21 --placement --seed 1
    ../FormCoach/Packages/FormCoachCore/.build/release/formcoach-replay <out>/sets
    .venv/bin/python simulate.py label <out>

Without `--labels`, the base motion is T01's November 10 reps in BASE_REPS, all assumed correct.
"""

import argparse
import csv
import json
import uuid
from collections import defaultdict
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
from pathlib import Path

import numpy as np
from scipy.signal import savgol_filter

from dataset import ERRORS, load_labels
from sim_fidelity import GROUPS, excluded, exercise_window

SIMULATOR_VERSION = 2
NOISE_PATH = Path(__file__).resolve().parent / "sim_noise.json"
GROUP_OF = {joint: group for group, joints in GROUPS.items() for joint in joints}
FPS = 30
FRAME_MS = 1000 / FPS

# T01's November 10 reps, used when no labels are given. Side views only. Left out: squat set 86905151
# reps 6 and 7, the irregular last reps (one stopped at 107 degrees of knee bend).
BASE_REPS = {
    "squat": [("046FF4B6", [0, 1, 2, 3, 4]), ("86905151", [0, 1, 2, 3, 4, 5])],
    "pushup": [("984C6ABE", [0, 1, 2, 3, 4])],
    "situp": [("0678E01B", [0, 1])],
}
SIMULATED_ERRORS = {
    "squat": ["squat_knee_valgus", "squat_forward_lean", "squat_heels_lift", "squat_insufficient_depth"],
    "pushup": ["pushup_hips_sag", "pushup_hips_pike", "pushup_elbow_flare", "pushup_partial_rom"],
    "situp": ["situp_neck_pull", "situp_feet_lift", "situp_partial_rom"],
}
TRUNCATION_ERRORS = {"squat_insufficient_depth", "pushup_partial_rom", "situp_partial_rom"}
# Errors that can't happen together in one rep.
EXCLUSIVE = [{"pushup_hips_sag", "pushup_hips_pike"}]
# Share of reps meant to show an error that use a real rep with that error, when one exists.
REAL_SHARE = 0.5

PAIRS = [(1, 4), (2, 5), (3, 6), (7, 8), (9, 10), (11, 12), (13, 14), (15, 16), (17, 18), (19, 20), (21, 22),
         (23, 24), (25, 26), (27, 28), (29, 30), (31, 32)]
MIRROR = np.arange(33)
for a, b in PAIRS:
    MIRROR[a], MIRROR[b] = b, a
# Across-the-body widths taken from front-view sets: (left joint, right joint).
WIDTHS = {"shoulder": (11, 12), "hip": (23, 24), "ankle": (27, 28)}

# Skeleton for rescaling: (child, parent, segment). "hip" and "shoulder" are the midpoints.
TREE = [
    (23, "hip", "hip_width"), (24, "hip", "hip_width"),
    (25, 23, "thigh"), (27, 25, "shin"), (29, 27, "foot"), (31, 27, "foot"),
    (26, 24, "thigh"), (28, 26, "shin"), (30, 28, "foot"), (32, 28, "foot"),
    ("shoulder", "hip", "torso"), (11, "shoulder", "shoulder_width"), (12, "shoulder", "shoulder_width"),
    (13, 11, "upper_arm"), (15, 13, "forearm"), (17, 15, "hand"), (19, 15, "hand"), (21, 15, "hand"),
    (14, 12, "upper_arm"), (16, 14, "forearm"), (18, 16, "hand"), (20, 16, "hand"), (22, 16, "hand"),
] + [(j, "shoulder", "head") for j in range(11)]
SEGMENTS = ["hip_width", "thigh", "shin", "foot", "torso", "shoulder_width", "upper_arm", "forearm", "hand", "head"]


# ----- Geometry -----

def joint_angle(a: np.ndarray, vertex: np.ndarray, b: np.ndarray) -> np.ndarray:
    u, v = a - vertex, b - vertex
    cos = (u * v).sum(-1) / np.maximum(np.linalg.norm(u, axis=-1) * np.linalg.norm(v, axis=-1), 1e-9)
    return np.degrees(np.arccos(np.clip(cos, -1, 1)))


def rotation_y(angle: float) -> np.ndarray:
    c, s = np.cos(angle), np.sin(angle)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def rotate_about(points: np.ndarray, origin: np.ndarray, axis: np.ndarray, angle: np.ndarray) -> np.ndarray:
    """Rodrigues rotation per frame. points n x k x 3, origin and axis n x 3, angle n (radians)."""
    k = axis / np.maximum(np.linalg.norm(axis, axis=-1, keepdims=True), 1e-9)
    v = points - origin[:, None]
    c, s = np.cos(angle)[:, None, None], np.sin(angle)[:, None, None]
    kk = k[:, None]
    cross = np.cross(kk, v)
    dot = (v * kk).sum(-1, keepdims=True)
    return origin[:, None] + v * c + cross * s + kk * dot * (1 - c)


def unit(vectors: np.ndarray) -> np.ndarray:
    return vectors / np.maximum(np.linalg.norm(vectors, axis=-1, keepdims=True), 1e-9)


def smooth(signal: np.ndarray, frames: int) -> np.ndarray:
    """Moving average along the first axis, keeping length."""
    if frames <= 1 or len(signal) < 3:
        return signal
    kernel = np.ones(frames) / frames
    padded = np.concatenate([np.repeat(signal[:1], frames, 0), signal, np.repeat(signal[-1:], frames, 0)])
    out = np.stack([np.convolve(padded[:, i], kernel, mode="same") for i in range(padded.shape[1])], axis=1)
    return out[frames:-frames]


# ----- Base motion -----

@dataclass
class Motion:
    times: np.ndarray      # ms from the rep's start
    points: np.ndarray     # frames x 33 x 3, metres, hip-centred, facing -z, y down
    source: str            # set and rep, for tracing
    set_id: str
    person: str            # the real person it came from
    labels: dict | None    # the rep's real labels; None when assumed correct

    def present(self) -> set[str]:
        return {error for error, verdict in (self.labels or {}).items() if verdict == "present"}

    def unknown(self) -> set[str]:
        return {error for error, verdict in (self.labels or {}).items() if verdict == "cant_tell"}


def depth_angle(exercise: str, points: np.ndarray) -> np.ndarray:
    """The joint angle that closes through a rep: the more bent knee (squat), elbow (push-up), or hip (sit-up)."""
    joints = {"squat": ((23, 25, 27), (24, 26, 28)), "pushup": ((11, 13, 15), (12, 14, 16)),
              "situp": ((11, 23, 25), (12, 24, 26))}[exercise]
    return np.minimum(*(joint_angle(points[:, a], points[:, b], points[:, c]) for a, b, c in joints))


def facing(exercise: str, points: np.ndarray) -> np.ndarray:
    """Horizontal direction the person faces, square to their hips and shoulders.

    The hips and shoulders decide what a camera sees. MediaPipe's 3D feet can point well away from them: in
    set 86905151 they were 45 degrees off, which turned the simulated person three-quarters to the camera.
    A hint picks which of the two square directions counts as forward, which is where the "front" phone goes:
    the toes for a squat, the head for a push-up (phone ahead of the hands), the feet for a sit-up (phone at
    the feet)."""
    if exercise == "squat":
        hint = (points[:, [31, 32]] - points[:, [29, 30]]).mean(axis=(0, 1))
    elif exercise == "pushup":
        hint = (points[:, [11, 12]].mean(1) - points[:, [27, 28]].mean(1)).mean(0)
    else:
        hint = (points[:, [27, 28]].mean(1) - points[:, [11, 12]].mean(1)).mean(0)
    across = ((points[:, 11] - points[:, 12]) + (points[:, 23] - points[:, 24])).mean(0)
    vector = np.array([-across[2], 0.0, across[0]])
    if vector @ hint < 0:
        vector = -vector
    return vector / np.linalg.norm(vector)


def uniform_and_smooth(times: np.ndarray, world: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Resample to an even 30 fps and smooth, so MediaPipe's 3D jitter in the base motion isn't counted on top
    of the jitter the simulator adds."""
    grid = np.arange(times[0], times[-1] + 1e-6, FRAME_MS)
    flat = world.reshape(len(world), -1)
    even = np.stack([np.interp(grid, times, flat[:, c]) for c in range(flat.shape[1])], axis=1)
    if len(grid) >= 11:
        even = savgol_filter(even, 11, 2, axis=0)
    return grid, even.reshape(len(grid), 33, 3)


def near_is_left(record: dict) -> bool:
    """Whether the person's left side faced the recording phone, from each side's visibility in the image."""
    visibility = np.array([[point[3] for point in frame["landmarks"]] for frame in record["frames"] if frame["landmarks"]])
    return visibility[:, list(range(11, 33, 2))].mean() >= visibility[:, list(range(12, 33, 2))].mean()


def body_widths(records: list[dict], participant: str, exercise: str) -> dict[str, float]:
    """Across-the-body widths from the person's front-view sets, where they lie in the image plane.

    Shoulders and hips come from front-view squats if there are any, else any front view; stance (ankles) only
    from the same exercise, since it depends on the exercise."""
    found = defaultdict(list)
    fronts = [r for r in records if r["view"] == "front" and r["participantId"] == participant and r["reps"]]
    squats = [r for r in fronts if r["exercise"] == "squat"]
    for record in squats or fronts:
        world = np.array([f["world"] for f in exercise_window(record) if f["world"]], dtype=float)[:, :, :3]
        for name in ("shoulder", "hip"):
            a, b = WIDTHS[name]
            found[name].append(np.median(np.linalg.norm(world[:, a] - world[:, b], axis=1)))
    for record in (r for r in fronts if r["exercise"] == exercise):
        world = np.array([f["world"] for f in exercise_window(record) if f["world"]], dtype=float)[:, :, :3]
        found["ankle"].append(np.median(np.linalg.norm(world[:, 27] - world[:, 28], axis=1)))
    return {name: float(np.median(values)) for name, values in found.items()}


def symmetrize(points: np.ndarray, near_left: bool, widths: dict[str, float]) -> np.ndarray:
    """Copy the near side's limbs onto the far side, mirrored across the body, then set the widths.

    MediaPipe's 3D estimate of the limbs farther from the phone is poor (in November's side views the far knee
    never straightened past about 160 degrees), and squats, push-ups, and sit-ups are done with both sides alike.
    The simulator adds asymmetric errors itself."""
    points = points.copy()
    middle = points[:, [23, 24], 0].mean(1)
    for left, right in PAIRS:
        source, target = (left, right) if near_left else (right, left)
        points[:, target] = points[:, source]
        points[:, target, 0] = 2 * middle - points[:, source, 0]
    for name, (left, right) in WIDTHS.items():
        if name not in widths:
            continue
        centre = points[:, [left, right], 0].mean(1)
        sign = 1.0 if np.median(points[:, left, 0] - points[:, right, 0]) >= 0 else -1.0
        shift = centre + sign * widths[name] / 2 - points[:, left, 0]
        lefts, rights = ([27, 29, 31], [28, 30, 32]) if name == "ankle" else ([left], [right])
        for joint in lefts:
            points[:, joint, 0] += shift
        for joint in rights:
            points[:, joint, 0] -= shift
    return points


FORWARD_HINT = {"squat": ((31, 32), (29, 30)), "pushup": ((11, 12), (27, 28)), "situp": ((27, 28), (11, 12))}


def prepare(record: dict, exercise: str, widths: dict[str, float]) -> tuple[np.ndarray, np.ndarray]:
    """A whole recorded side-view set's motion, cleaned up, in metres, hip-centred and facing -z.

    The forward and vertical coordinates come from the image, not the 3D landmarks. A side view's image plane
    is the plane the exercise moves in, and the near side's image landmarks are MediaPipe's most reliable
    output: in November's sets they showed the full range of motion (knees reached 176-180 degrees standing,
    elbows 170 at a push-up's top) while the 3D landmarks squeezed it (170 and 155). The 3D landmarks still
    give the direction across the body, and the image is scaled to metres by the 3D torso length."""
    frames = [f for f in record["frames"] if f["world"] is not None and f["landmarks"] is not None]
    times = np.array([f["ptsMs"] for f in frames], dtype=float)
    world = np.array([f["world"] for f in frames], dtype=float)[:, :, :3]
    pixels = np.array([f["landmarks"] for f in frames], dtype=float)[:, :, :2] * [record["capture"]["width"], record["capture"]["height"]]
    direction = facing(exercise, world)
    world = world @ rotation_y(np.pi - np.arctan2(direction[0], direction[2])).T

    torso = lambda p: np.linalg.norm(p[:, [11, 12]].mean(1) - p[:, [23, 24]].mean(1), axis=-1)  # noqa: E731
    metres_per_pixel = float(np.median(torso(world) / np.maximum(torso(pixels), 1e-6)))
    ahead, behind = FORWARD_HINT[exercise]
    forward = np.sign(np.median(pixels[:, list(ahead), 0].mean(1) - pixels[:, list(behind), 0].mean(1))) or 1.0
    centred = (pixels - pixels[:, [23, 24]].mean(1, keepdims=True)) * metres_per_pixel
    body = np.stack([world[..., 0], centred[..., 1], -forward * centred[..., 0]], axis=-1)

    times, body = uniform_and_smooth(times, body)
    # Without front-view sets, fall back on the 3D widths from this set.
    fallback = {name: float(np.median(np.linalg.norm(world[:, a] - world[:, b], axis=1)))
                for name, (a, b) in WIDTHS.items() if name != "ankle"}
    return times, symmetrize(body, near_is_left(record), fallback | widths)


def cut_rep(exercise: str, times: np.ndarray, world: np.ndarray, reps: list[dict], index: int) -> tuple[np.ndarray, np.ndarray]:
    """One rep, from the standing (or resting) pose before it to the one after.

    The app's rep counter starts and ends a rep once the movement is under way, so its bounds cut off the last
    few degrees of standing up: in November's squats the knee was at about 160 degrees at the bounds and 175
    between reps. Each side is extended to where the depth angle peaks, at most halfway to the next rep and
    at most a second."""
    order = sorted(reps, key=lambda r: r["startPtsMs"])
    position = next(i for i, r in enumerate(order) if r["index"] == index)
    rep = order[position]
    earliest = max(rep["startPtsMs"] - 1000, (order[position - 1]["endPtsMs"] + rep["startPtsMs"]) / 2 if position else -np.inf)
    latest = min(rep["endPtsMs"] + 1000,
                 (rep["endPtsMs"] + order[position + 1]["startPtsMs"]) / 2 if position + 1 < len(order) else np.inf)
    angle = depth_angle(exercise, world)
    before = np.where((times >= earliest) & (times <= rep["startPtsMs"]))[0]
    after = np.where((times >= rep["endPtsMs"]) & (times <= latest))[0]
    if not len(before) or not len(after):
        return times[:0], world[:0]
    start, end = before[np.argmax(angle[before])], after[np.argmax(angle[after])]
    points = world[start: end + 1].copy()
    if exercise == "squat":
        # Feet stay planted, so hold their side-to-side position at the rep's median. Each knee starts on the
        # line from its hip to its ankle; each simulated person's own knee track is added later.
        points[:, 27:33, 0] = np.median(points[:, 27:33, 0], axis=0)
        for hip, knee, ankle in ((23, 25, 27), (24, 26, 28)):
            share = (points[:, knee, 1] - points[:, hip, 1]) / (points[:, ankle, 1] - points[:, hip, 1])
            points[:, knee, 0] = points[:, hip, 0] + share * (points[:, ankle, 0] - points[:, hip, 0])
    return times[start: end + 1] - times[start], points


def base_choices(records: list[dict], exercise: str, labels: Path | None, labeler: str) -> list[tuple[dict, int, dict | None]]:
    """Which recorded reps to build on: every labeled, usable side-view rep, or BASE_REPS without labels."""
    if labels is None:
        return [(record, index, None) for prefix, indexes in BASE_REPS.get(exercise, [])
                for record in records if record["setId"].startswith(prefix) for index in indexes]
    found = load_labels(labels, labeler)
    choices = []
    for record in records:
        if record["exercise"] != exercise or record["view"] != "side":
            continue
        for rep in record["reps"]:
            label = found.get((record["setId"], rep["index"]))
            if label and not label["unusable"]:
                choices.append((record, rep["index"], label["labels"]))
    return choices


def check_base(exercise: str, points: np.ndarray) -> str | None:
    """Why a recorded rep can't be base motion, or None if it can.

    A base rep has to move far enough, start and end at rest, and have no tracking jumps: one bad rep is
    copied into every simulated person built on it."""
    torso = points[:, [11, 12]].mean(1) - points[:, [23, 24]].mean(1)
    jump = np.linalg.norm(np.diff(torso, axis=0), axis=1).max(initial=0)
    if jump > 0.12:
        return f"tracking jump ({jump:.2f} m in a frame)"
    angle = depth_angle(exercise, points)
    rest, bottom = max(angle[0], angle[-1]), angle.min()
    if rest - bottom < 40:
        return f"range only {rest - bottom:.0f} degrees"
    if min(angle[0], angle[-1]) < rest - 20:
        return f"doesn't end where it started ({angle[0]:.0f} and {angle[-1]:.0f} degrees)"
    # The same joint angle can come from a different pose: November's only sit-up ended with the person
    # standing up, whose hip angle matches lying down.
    turn = np.degrees(np.arccos(np.clip(unit(torso[0]) @ unit(torso[-1]), -1, 1)))
    if turn > 30:
        return f"doesn't end where it started (the torso turned {turn:.0f} degrees)"
    return None


def mirror_half(exercise: str, times: np.ndarray, points: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """A whole rep from the first half of one: from the start to the bottom, then the same poses backward."""
    bottom = int(np.argmin(depth_angle(exercise, points)))
    half = points[: bottom + 1]
    return np.arange(2 * len(half) - 1) * FRAME_MS, np.concatenate([half, half[-2::-1]])


def load_base(records: list[dict], exercise: str, labels: Path | None = None, labeler: str = "final") -> list[Motion]:
    motions, prepared, widths = [], {}, {}
    for record, index, rep_labels in base_choices(records, exercise, labels, labeler):
        person = record["participantId"]
        if person not in widths:
            widths[person] = body_widths(records, person, exercise)
        if record["setId"] not in prepared:
            prepared[record["setId"]] = prepare(record, exercise, widths[person])
        times, points = cut_rep(exercise, *prepared[record["setId"]], record["reps"], index)
        source = f"{record['setId'][:8]}#{index}"
        if len(points) < 10:
            continue
        problem = check_base(exercise, points)
        if problem and "end where it started" in problem:
            mirrored = mirror_half(exercise, times, points)
            if check_base(exercise, mirrored[1]) is None:
                print(f"  {exercise} base {source}: {problem}; using its first half, mirrored")
                (times, points), problem = mirrored, None
        if problem:
            print(f"  {exercise} base {source} left out: {problem}")
            continue
        motions.append(Motion(times, points, source, record["setId"], person, rep_labels))
    return motions


# ----- One simulated person -----

@dataclass
class Person:
    code: str
    source: str           # the real person this one is based on
    height: float
    segments: dict
    tempo: float
    lean_bias: float      # radians, natural extra forward lean in squats
    stance: float         # metres, natural knee track outward (+) or inward (-) at the bottom of a squat
    depth_habit: float    # share of full depth reached on a correct rep
    arms: dict = field(default_factory=dict)  # squat arm posture; empty keeps the recorded arms
    hands_behind_head: bool = False            # sit-up arm posture; otherwise the recorded arms


def make_person(code: str, source: str, rng: np.random.Generator) -> Person:
    segments = {name: float(rng.uniform(0.9, 1.1)) for name in SEGMENTS}
    segments["shoulder_width"] = float(rng.uniform(0.88, 1.15))
    segments["hip_width"] = float(rng.uniform(0.88, 1.15))
    # About half of people hold their arms out in front in a squat, raising them as they go down.
    arms = {"top": float(rng.uniform(10, 35)), "bottom": float(rng.uniform(55, 95)), "bend": float(rng.uniform(0, 15))} \
        if rng.random() < 0.5 else {}
    return Person(code=code, source=source, height=float(rng.uniform(0.88, 1.12)), segments=segments,
                  tempo=float(rng.uniform(0.75, 1.3)), lean_bias=float(np.radians(rng.uniform(-6, 8))),
                  stance=float(rng.uniform(0.0, 0.04)), depth_habit=float(rng.uniform(0.92, 1.0)), arms=arms,
                  hands_behind_head=bool(rng.random() < 0.5))


def rescale(points: np.ndarray, person: Person) -> np.ndarray:
    old = {j: points[:, j] for j in range(33)}
    old["hip"] = points[:, [23, 24]].mean(1)
    old["shoulder"] = points[:, [11, 12]].mean(1)
    new = {"hip": np.zeros_like(old["hip"])}
    for child, parent, segment in TREE:
        new[child] = new[parent] + (old[child] - old[parent]) * person.segments[segment] * person.height
    return np.stack([new[j] for j in range(33)], axis=1)


# ----- Building one rep -----

def resample(times: np.ndarray, points: np.ndarray, duration_scale: float) -> tuple[np.ndarray, np.ndarray]:
    new_times = np.arange(0, times[-1] * duration_scale + 1e-6, FRAME_MS)
    source = new_times / duration_scale
    flat = points.reshape(len(points), -1)
    out = np.stack([np.interp(source, times, flat[:, c]) for c in range(flat.shape[1])], axis=1)
    return new_times, out.reshape(len(new_times), 33, 3)


def truncate(exercise: str, points: np.ndarray, reach: float) -> np.ndarray:
    """The same rep, turned around once it reaches `reach` of its full depth: a shallow rep made of real poses."""
    angle = depth_angle(exercise, smooth(points.reshape(len(points), -1), 3).reshape(points.shape))
    rest, bottom = max(angle[0], angle[-1]), angle.min()
    progress = (rest - angle) / max(rest - bottom, 1e-6)
    deep = np.where(progress >= reach)[0]
    if len(deep) < 2 or reach >= 0.999:
        return points
    down, up = deep[0], deep[-1]
    blend = np.linspace(0, 1, 5)[1:-1, None, None]
    turn = points[down] * (1 - blend) + points[up] * blend
    return np.concatenate([points[: down + 1], turn, points[up:]])


def sign_toward(points: np.ndarray, joints: list[int], origin: np.ndarray, axis: np.ndarray, target_joint: int,
                closer_to: np.ndarray) -> float:
    """Which way to rotate `joints` about `axis` so that `target_joint` moves closer to `closer_to`."""
    trial = rotate_about(points[:, joints], origin, axis, np.full(len(points), 0.1))
    index = joints.index(target_joint)
    before = np.linalg.norm(points[:, target_joint] - closer_to, axis=1).mean()
    after = np.linalg.norm(trial[:, index] - closer_to, axis=1).mean()
    return 1.0 if after < before else -1.0


def hold_arms_forward(points: np.ndarray, weight: np.ndarray, arms: dict) -> np.ndarray:
    """Straight arms held out in front, rising from `top` to `bottom` degrees off the torso through the rep."""
    shoulders, hips = points[:, [11, 12]].mean(1), points[:, [23, 24]].mean(1)
    down = unit(hips - shoulders)
    ahead = np.tile([0.0, 0.0, -1.0], (len(points), 1))
    ahead = unit(ahead - (ahead * down).sum(1, keepdims=True) * down)
    angle = np.radians(arms["top"] + (arms["bottom"] - arms["top"]) * weight)[:, None]
    upper_dir = np.cos(angle) * down + np.sin(angle) * ahead
    bend = angle + np.radians(arms["bend"])
    fore_dir = np.cos(bend) * down + np.sin(bend) * ahead
    for shoulder, elbow, wrist, hand in ((11, 13, 15, (17, 19, 21)), (12, 14, 16, (18, 20, 22))):
        upper = np.median(np.linalg.norm(points[:, elbow] - points[:, shoulder], axis=1))
        fore = np.median(np.linalg.norm(points[:, wrist] - points[:, elbow], axis=1))
        points[:, elbow] = points[:, shoulder] + upper * upper_dir
        points[:, wrist] = points[:, elbow] + fore * fore_dir
        for joint in hand:
            points[:, joint] = points[:, wrist] + 0.07 * fore_dir
    return points


def hands_behind_head(points: np.ndarray) -> np.ndarray:
    """The usual sit-up posture: fingers behind the head, elbows out to the sides."""
    ears = points[:, [7, 8]].mean(1)
    back = unit(ears - points[:, 0])
    for side, (shoulder, elbow, wrist, hand, ear) in enumerate(((11, 13, 15, (17, 19, 21), 7), (12, 14, 16, (18, 20, 22), 8))):
        outward = unit(points[:, shoulder] - points[:, [11, 12]].mean(1))
        points[:, wrist] = points[:, ear] + 0.05 * back
        points[:, elbow] = points[:, shoulder] + 0.6 * (ears - points[:, [11, 12]].mean(1)) + 0.15 * outward
        for joint in hand:
            points[:, joint] = points[:, wrist] + 0.03 * back
    return points


def apply_errors(exercise: str, points: np.ndarray, errors: set[str], person: Person,
                 rng: np.random.Generator, behind_head: bool = False) -> np.ndarray:
    """Posture and the joint edits for errors that aren't a change of depth. Each grows toward the bottom."""
    points = points.copy()
    angle = depth_angle(exercise, points)
    weight = np.clip((angle.max() - angle) / max(angle.max() - angle.min(), 1e-6), 0, 1)
    weight = weight ** 0.8
    n = len(points)
    lateral = unit(points[:, 23] - points[:, 24])           # towards the person's left
    body = person.height

    if exercise == "squat":
        if person.arms:
            points = hold_arms_forward(points, weight, person.arms)
        lean = person.lean_bias + (np.radians(rng.uniform(22, 38)) if "squat_forward_lean" in errors else 0.0)
        if lean:
            upper = list(range(23))
            hip = points[:, [23, 24]].mean(1)
            ahead = hip + np.array([0.0, 0.0, -1.0])
            sign = sign_toward(points, upper, hip, lateral, 11, ahead)
            points[:, upper] = rotate_about(points[:, upper], hip, lateral, sign * lean * weight)
        inward = -person.stance + (rng.uniform(0.07, 0.13) * body if "squat_knee_valgus" in errors else 0.0)
        points[:, 25] -= (inward * weight)[:, None] * lateral
        points[:, 26] += (inward * weight)[:, None] * lateral
        if "squat_heels_lift" in errors:
            lift = rng.uniform(0.035, 0.065) * body * weight
            points[:, [29, 30], 1] -= lift[:, None]
            points[:, [27, 28], 1] -= 0.6 * lift[:, None]
    elif exercise == "pushup":
        line = np.linalg.norm(points[:, [11, 12]].mean(1) - points[:, [27, 28]].mean(1), axis=1).mean()
        for error, direction in (("pushup_hips_sag", 1.0), ("pushup_hips_pike", -1.0)):
            if error in errors:
                shift = direction * rng.uniform(0.09, 0.15 if direction > 0 else 0.17) * line
                points[:, [23, 24], 1] += shift
                points[:, [25, 26], 1] += 0.5 * shift
        if "pushup_elbow_flare" in errors:
            out = rng.uniform(0.08, 0.14) * body * weight
            points[:, 13] += out[:, None] * lateral
            points[:, 14] -= out[:, None] * lateral
    else:
        if behind_head:
            points = hands_behind_head(points)
        if "situp_feet_lift" in errors:
            lift = rng.uniform(0.04, 0.08) * body * weight
            points[:, 27:33, 1] -= lift[:, None]
            points[:, [25, 26], 1] -= 0.5 * lift[:, None]
        if "situp_neck_pull" in errors and behind_head:
            # The hands pull the chin toward the chest near the top: the head and hands turn forward about
            # the shoulders.
            shoulders = points[:, [11, 12]].mean(1)
            moving = list(range(11)) + [13, 14, 15, 16, 17, 18, 19, 20, 21, 22]
            chest = 0.7 * shoulders + 0.3 * points[:, [23, 24]].mean(1)
            sign = sign_toward(points, moving, shoulders, lateral, 0, chest)
            turn = np.radians(rng.uniform(30, 45)) * weight
            points[:, moving] = rotate_about(points[:, moving], shoulders, lateral, sign * turn)
    return points


def build_rep(exercise: str, base: Motion, errors: set[str], person: Person, mirror: bool,
              rng: np.random.Generator, behind_head: bool = False) -> np.ndarray:
    points = base.points[:, MIRROR] * np.array([-1.0, 1.0, 1.0]) if mirror else base.points
    if errors & TRUNCATION_ERRORS:
        points = truncate(exercise, points, rng.uniform(0.42, 0.6))
    else:
        points = truncate(exercise, points, person.depth_habit)
    tempo = person.tempo * rng.uniform(0.9, 1.1)
    _, points = resample(np.arange(len(points)) * (base.times[-1] / max(len(points) - 1, 1)), points, tempo)
    points = rescale(points, person)
    points = apply_errors(exercise, points, errors, person, rng, behind_head)
    # Feet stay planted: hold the ankle midpoint still, so the hips move instead.
    anchor = smooth(points[:, [27, 28]].mean(1), 7)
    return points - anchor[:, None]


@dataclass
class TrueRep:
    start: float
    bottom: float
    end: float
    errors: list           # present
    unknown: list          # the real base rep's "can't tell" labels, which stay unknown
    base: str


def pick_base(bases: list[Motion], wanted: set[str], rng: np.random.Generator) -> tuple[Motion, set[str]]:
    """A base rep for a rep that should show `wanted`, and the errors still to put in on purpose.

    Half the time, a real rep labeled with exactly those errors, if one exists; otherwise a correct real rep."""
    if wanted and rng.random() < REAL_SHARE:
        real = [b for b in bases if b.labels is not None and b.present() == wanted]
        if real:
            return real[rng.integers(len(real))], set()
    correct = [b for b in bases if not b.present()] or bases
    return correct[rng.integers(len(correct))], set(wanted)


def build_set(exercise: str, bases: list[Motion], person: Person, rep_errors: list[set[str]],
              rng: np.random.Generator) -> tuple[np.ndarray, list[TrueRep]]:
    """A whole set in body coordinates, standing still before, between, and after reps."""
    mirror = bool(rng.random() < 0.5)
    # Neck pull needs the hands behind the head, so a set with it is done that way throughout.
    behind_head = person.hands_behind_head or any("situp_neck_pull" in errors for errors in rep_errors)
    reps, truth_parts = [], []
    for errors in rep_errors:
        base, synthetic = pick_base(bases, errors, rng)
        reps.append(build_rep(exercise, base, synthetic, person, mirror, rng, behind_head))
        present = synthetic | base.present()
        truth_parts.append((sorted(present), sorted(base.unknown() - present), base.source))
    pieces, truth, clock = [], [], 0
    lead = int(rng.uniform(1.5, 2.5) * FPS)
    pieces.append(np.repeat(reps[0][:1], lead, 0))
    clock += lead
    for i, rep in enumerate(reps):
        angle = depth_angle(exercise, rep)
        present, unknown, source = truth_parts[i]
        truth.append(TrueRep(clock * FRAME_MS, (clock + int(np.argmin(angle))) * FRAME_MS,
                             (clock + len(rep) - 1) * FRAME_MS, present, unknown, source))
        pieces.append(rep)
        clock += len(rep)
        following = reps[i + 1][0] if i + 1 < len(reps) else rep[-1]
        gap = int(rng.uniform(0.5, 1.3) * FPS)
        steps = np.linspace(0, 1, gap)[:, None, None]
        pieces.append(rep[-1] * (1 - steps) + following * steps)
        clock += gap
    pieces.append(np.repeat(reps[-1][-1:], FPS, 0))
    return np.concatenate(pieces), truth


# ----- The virtual phone -----

@dataclass
class Camera:
    yaw: float            # degrees: 0 films the person head-on, 90 from their side
    height: float         # metres above the floor
    distance: float
    width: int
    height_px: int
    focal: float
    depth_scale: float    # MediaPipe's 3D depth reads longer than it is; see docs/simulation-results.md
    noise_scale: float    # this set's jitter relative to the fitted typical level


def make_camera(exercise: str, view: str, yaw_offset: float, rng: np.random.Generator) -> Camera:
    # A placement offset turns the camera away from its nominal angle, towards the other view.
    if view == "front":
        yaw = yaw_offset * (1 if rng.random() < 0.5 else -1)
    else:
        side = 1 if rng.random() < 0.5 else -1
        yaw = side * (90.0 - yaw_offset)
    yaw += rng.uniform(-6, 6)
    portrait = exercise == "squat"
    width, height_px = (720, 1280) if portrait else (1280, 720)
    return Camera(
        yaw=float(yaw),
        height=float(rng.uniform(0.5, 1.1) if exercise == "squat" else rng.uniform(0.2, 0.55)),
        distance=float(rng.uniform(1.7, 2.5) if exercise == "squat" else rng.uniform(1.3, 2.0)),
        width=width, height_px=height_px, focal=float(640 / np.tan(np.radians(35)) * rng.uniform(0.95, 1.05)),
        # From November's sets: 3D shoulder width read 0.32-0.37 m from the side but 0.29 m from the front, and
        # torso lean read higher from the front than the side. Both suggest depth reads 1.2-1.3x too long.
        depth_scale=float(rng.uniform(1.1, 1.35)), noise_scale=float(rng.lognormal(0.0, 0.3)),
    )


def correlated_noise(shape: tuple, sigma, rng: np.random.Generator, rho: float = 0.85) -> np.ndarray:
    """AR(1) noise along the first axis: pose estimators wander smoothly rather than flicker. `sigma` may be
    an array that broadcasts against one frame, for a different level per joint."""
    out = np.empty(shape)
    sigma = np.broadcast_to(np.asarray(sigma, dtype=float), shape[1:])
    out[0] = rng.normal(0, 1, shape[1:]) * sigma
    innovation = sigma * np.sqrt(1 - rho**2)
    for t in range(1, shape[0]):
        out[t] = rho * out[t - 1] + rng.normal(0, 1, shape[1:]) * innovation
    return out


# Jitter is AR(1) with this frame-to-frame correlation. RESIDUAL_PER_SIGMA converts a fitted jitter level,
# measured as sim_fidelity.py does (median absolute residual after a 7-frame Savitzky-Golay fit), into the
# noise's standard deviation.
JITTER_RHO = 0.5


def _residual_per_sigma() -> float:
    noise = correlated_noise((20000, 1), 1.0, np.random.default_rng(0), JITTER_RHO)[:, 0]
    return float(np.median(np.abs(noise - savgol_filter(noise, 7, 2))))


RESIDUAL_PER_SIGMA = _residual_per_sigma()
_PROFILES: dict | None = None


def noise_profile(exercise: str, view: str) -> dict:
    """The fitted noise for an exercise and view, or the closest one fitted.

    Jitter and visibility depend mostly on where the camera is, so a missing profile is taken from another
    exercise filmed from the same view. How much the 3D landmarks squeeze the range depends on the joint that
    moves, so `worldRangeKept` comes from the same exercise's other view when it has one. Until December 12,
    2026, a missing profile was the same exercise's other view: front-view push-ups got side-view visibility,
    so turning the camera made the far arm vanish and whole sets went uncounted.
    """
    global _PROFILES
    if _PROFILES is None:
        _PROFILES = json.loads(NOISE_PATH.read_text())["profiles"]
        print(f"noise profile: {NOISE_PATH}")
    if f"{exercise}/{view}" in _PROFILES:
        return _PROFILES[f"{exercise}/{view}"]
    other = _PROFILES.get(f"{exercise}/{'side' if view == 'front' else 'front'}")
    same_view = sorted(k for k in _PROFILES if k.endswith("/" + view))
    if not same_view:
        return other or next(iter(_PROFILES.values()))
    profile = dict(_PROFILES[same_view[0]])
    if other and other.get("worldRangeKept"):
        profile["worldRangeKept"] = other["worldRangeKept"]
    return profile


def per_joint(profile: dict, name: str, fallback: str | None = None) -> np.ndarray:
    values = []
    for joint in range(33):
        group = profile["groups"][GROUP_OF[joint]]
        value = group.get(name)
        if value is None and fallback:
            value = group.get(fallback)
        values.append(value if value is not None else 0.0)
    return np.array(values, dtype=float)


def film(exercise: str, points: np.ndarray, camera: Camera, rng: np.random.Generator) -> list[dict]:
    """Project the set into image landmarks and camera-oriented 3D landmarks, with estimator errors."""
    turned = points @ rotation_y(np.radians(camera.yaw)).T
    floor = turned[:, :, 1].max()
    centre = turned.reshape(-1, 3).mean(0)

    for _ in range(12):
        position = np.array([centre[0], floor - camera.height, centre[2] - camera.distance])
        forward = centre - position
        forward /= np.linalg.norm(forward)
        right = np.cross(forward, [0.0, -1.0, 0.0])
        right /= np.linalg.norm(right)
        down = np.cross(forward, right)
        rotation = np.stack([right, down, forward])
        cam = (turned - position) @ rotation.T
        u = camera.focal * cam[..., 0] / cam[..., 2] + camera.width / 2
        v = camera.focal * cam[..., 1] / cam[..., 2] + camera.height_px / 2
        inside = (u > 0.03 * camera.width) & (u < 0.97 * camera.width) & (v > 0.02 * camera.height_px) & (v < 0.98 * camera.height_px)
        if inside[:, 11:].mean() > 0.995:
            break
        camera.distance *= 1.12

    n = len(points)
    # How far the camera is turned toward the person's side: 0 head-on, 1 side-on. Fitted levels for the two
    # views are blended by it, which covers cameras placed in between.
    sideways = abs(np.sin(np.radians(camera.yaw)))
    front_profile, side_profile = noise_profile(exercise, "front"), noise_profile(exercise, "side")

    def blend(name: str, fallback: str | None = None) -> np.ndarray:
        return (1 - sideways) * per_joint(front_profile, name, fallback) + sideways * per_joint(side_profile, name, fallback)

    # Image jitter, fitted as a share of the torso's length in the image.
    pixels = np.stack([u, v], axis=-1)
    torso_px = float(np.median(np.linalg.norm(pixels[:, [11, 12]].mean(1) - pixels[:, [23, 24]].mean(1), axis=1)))
    image_sigma = blend("jitter") * torso_px * camera.noise_scale / RESIDUAL_PER_SIGMA
    x = (u + correlated_noise((n, 33), image_sigma, rng, JITTER_RHO)) / camera.width
    y = (v + correlated_noise((n, 33), image_sigma, rng, JITTER_RHO)) / camera.height_px
    hip_cam = cam[:, [23, 24]].mean(1)
    z = (cam[..., 2] - hip_cam[:, None, 2]) * camera.focal / np.maximum(hip_cam[:, None, 2], 1e-6) / camera.width

    # Visibility per joint, from the fitted levels for the near and far side of the body. A joint counts as
    # far once it sits more than a few centimetres behind its partner on the other side.
    near_level, far_level = blend("visNear"), blend("visFar", "visNear")
    behind = np.zeros((n, 33))
    for a, b in PAIRS:
        behind[:, a] = cam[:, a, 2] - cam[:, b, 2]
        behind[:, b] = cam[:, b, 2] - cam[:, a, 2]
    farness = np.clip((behind - 0.03) / 0.15, 0, 1)
    level = near_level + farness * (far_level - near_level)
    between = blend("visBetweenSd")
    group_offset = {group: rng.normal(0, between[joints[0]]) for group, joints in GROUPS.items()}
    level += np.array([group_offset[GROUP_OF[j]] for j in range(33)])
    visibility = np.clip(level + correlated_noise((n, 33), blend("visFrameSd"), rng, 0.9), 0.01, 0.999)
    visibility[~inside] = 0.05

    # MediaPipe's 3D landmarks squeeze the range of motion toward the average pose (a push-up's elbows read
    # 155 to 84 degrees in 3D but 170 to 49 in the image). The share kept is fitted per exercise and view.
    kept = [profile.get("worldRangeKept") or 1.0 for profile in (front_profile, side_profile)]
    kept = (1 - sideways) * kept[0] + sideways * kept[1]
    relative = turned - turned[:, [23, 24]].mean(1, keepdims=True)
    average = relative.mean(0, keepdims=True)
    world = (average + kept * (relative - average)) @ rotation.T
    world[..., 2] *= camera.depth_scale
    world_xy = blend("worldXY") * camera.noise_scale / RESIDUAL_PER_SIGMA
    world_z = blend("worldZ") * camera.noise_scale / RESIDUAL_PER_SIGMA
    world[..., :2] += correlated_noise((n, 33, 2), world_xy[:, None], rng, JITTER_RHO)
    world[..., 2] += correlated_noise((n, 33), world_z, rng, JITTER_RHO)

    dropped = np.zeros(n, dtype=bool)
    for start in np.where(rng.random(n) < 0.004)[0]:
        dropped[start: start + rng.integers(2, 8)] = True

    frames = []
    for t in range(n):
        if dropped[t]:
            frames.append({"ptsMs": int(round(t * FRAME_MS)), "landmarks": None, "world": None})
            continue
        vis = np.round(visibility[t], 3)
        image = np.column_stack([x[t], y[t], z[t], vis, vis])
        world_t = np.column_stack([world[t], vis, vis])
        frames.append({"ptsMs": int(round(t * FRAME_MS)),
                       "landmarks": np.round(image, 5).tolist(), "world": np.round(world_t, 5).tolist()})
    return frames


# ----- Generation -----

def without_conflicts(chosen: set[str], rng: np.random.Generator) -> set[str]:
    for group in EXCLUSIVE:
        both = sorted(chosen & group)
        if len(both) > 1:
            chosen = chosen - {both[rng.integers(len(both))]}
    return chosen


def set_plan(exercise: str, rng: np.random.Generator) -> list[tuple[str, list[set[str]]]]:
    """Per view: a correct set, a deliberate set per error, and a natural set with mixed errors."""
    errors = SIMULATED_ERRORS[exercise]
    plan = [("correct", [set() for _ in range(8)])]
    plan += [("deliberate", [{error} for _ in range(5)]) for error in errors]
    plan.append(("natural", [without_conflicts({e for e in errors if rng.random() < 0.22}, rng) for _ in range(8)]))
    return plan


def placement_plan(exercise: str, rng: np.random.Generator) -> list[tuple[str, list[set[str]]]]:
    errors = SIMULATED_ERRORS[exercise]
    return [("natural", [without_conflicts({e for e in errors if rng.random() < 0.3}, rng) for _ in range(10)])]


def template_for(record: dict) -> dict:
    # Results and settings that belong to the real set's own reps and session don't carry over.
    skip = ("frames", "reps", "assessments", "modelAssessments", "feedbackSource")
    return {key: value for key, value in record.items() if key not in skip}


def generate(sets: Path, out: Path, people: int, first: int, placement: bool, seed: int,
             labels: Path | None, labeler: str, sources: list[str] | None = None) -> None:
    rng = np.random.default_rng(seed)
    (out / "sets").mkdir(parents=True, exist_ok=True)
    (out / "truth").mkdir(parents=True, exist_ok=True)
    records = [json.loads(p.read_text()) for p in sorted(sets.glob("*/*.json"))]
    records = [r for r in records if not excluded(r["setId"])]
    by_id = {r["setId"]: r for r in records}
    bases = {exercise: load_base(records, exercise, labels, labeler) for exercise in SIMULATED_ERRORS}
    for exercise, motions in bases.items():
        people_found = sorted({m.person for m in motions})
        real_errors = sum(bool(m.present()) for m in motions)
        print(f"{exercise}: {len(motions)} base reps from {', '.join(people_found) or 'nobody'}, {real_errors} with real errors")
    sources = sorted({m.person for motions in bases.values() for m in motions if not sources or m.person in sources})
    manifest = []
    started = datetime(2026, 12, 12, tzinfo=timezone.utc)
    offsets = [0, 15, 30, 45] if placement else [0]
    for source in sources:
        for number in range(first, first + people):
            person = make_person(f"{source}-S{number:02d}", source, rng)
            for exercise, motions in bases.items():
                own = [m for m in motions if m.person == source]
                if not own:
                    continue
                template = template_for(by_id[own[0].set_id])
                for view in ("front", "side"):
                    for offset in offsets:
                        plan = placement_plan(exercise, rng) if placement else set_plan(exercise, rng)
                        for intent, rep_errors in plan:
                            points, truth = build_set(exercise, own, person, rep_errors, rng)
                            camera = make_camera(exercise, view, offset, rng)
                            frames = film(exercise, points, camera, rng)
                            set_id = str(uuid.UUID(int=int(rng.integers(0, 2**63)) << 64 | int(rng.integers(0, 2**63)))).upper()
                            record = json.loads(json.dumps(template))
                            intended = sorted(rep_errors[0]) if intent == "deliberate" else []
                            record.update({
                                "setId": set_id, "participantId": person.code, "exercise": exercise, "view": view,
                                "intent": intent, "intendedErrors": intended, "hasVideo": False, "feedbackEnabled": False,
                                "appBuild": f"simulator {SIMULATOR_VERSION}",
                                "startedAt": (started + timedelta(minutes=len(manifest))).isoformat().replace("+00:00", "Z"),
                                "capture": {"camera": "simulated",
                                            "orientation": "portrait" if camera.width < camera.height_px else "landscape",
                                            "rotationAngle": 0, "width": camera.width, "height": camera.height_px, "fps": FPS},
                                "pose": {"model": "simulated", "delegate": "none", "mediapipeVersion": "simulated"},
                                "device": {"model": "simulated", "os": "simulated"},
                                "frames": frames, "reps": [], "assessments": [],
                            })
                            record["segmenterConfig"]["signal"].update({"exercise": exercise, "view": view, "variant": "displacement"})
                            record["runtimeSummary"] = {"framesCaptured": len(frames),
                                                        "framesWithPose": sum(f["landmarks"] is not None for f in frames),
                                                        "videoFramesDropped": 0, "meanInferenceMs": 0, "thermalPeak": "nominal"}
                            folder = out / "sets" / set_id
                            folder.mkdir(exist_ok=True)
                            (folder / f"{set_id}.json").write_text(json.dumps(record, separators=(",", ":")))
                            (out / "truth" / f"{set_id}.json").write_text(json.dumps({
                                "setId": set_id, "reps": [vars(rep) for rep in truth], "simulatorVersion": SIMULATOR_VERSION,
                                "camera": vars(camera), "person": vars(person), "yawOffset": offset,
                            }))
                            manifest.append({"setId": set_id, "participant": person.code, "source": source,
                                             "exercise": exercise, "view": view, "intent": intent, "yawOffset": offset,
                                             "cameraYaw": round(camera.yaw, 1), "trueReps": len(truth),
                                             "realBaseErrors": sum(bool(t.errors) and t.base in {m.source for m in own if m.present()} for t in truth)})
            print(f"{person.code}: done", flush=True)
    with open(out / "manifest.csv", "w", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=list(manifest[0]))
        writer.writeheader()
        writer.writerows(manifest)
    print(f"{len(manifest)} sets, {sum(m['trueReps'] for m in manifest)} reps in {out}")


# ----- Labels from the truth, after the app's replay -----

def label(out: Path) -> None:
    """Match each counted rep to the true rep containing its bottom, and write labels and rep counts."""
    (out / "labels").mkdir(exist_ok=True)
    manifest = {row["setId"]: row for row in csv.DictReader(open(out / "manifest.csv"))}
    counts = []
    matched_total = unmatched_total = 0
    for set_id, row in manifest.items():
        record = json.loads((out / "sets" / set_id / f"{set_id}.json").read_text())
        truth = json.loads((out / "truth" / f"{set_id}.json").read_text())["reps"]
        used = set()
        reps = []
        for rep in record["reps"]:
            match = next((i for i, t in enumerate(truth)
                          if i not in used and t["start"] - 150 <= rep["bottomPtsMs"] <= t["end"] + 150), None)
            if match is None:
                unmatched_total += 1
                reps.append({"repIndex": rep["index"], "unusable": True, "unusableReason": "no true rep (over-count)",
                             "labels": {}, "done": True})
                continue
            used.add(match)
            matched_total += 1
            present, unknown = set(truth[match]["errors"]), set(truth[match].get("unknown", []))
            reps.append({"repIndex": rep["index"], "unusable": False, "unusableReason": "",
                         "labels": {e: "present" if e in present else "cant_tell" if e in unknown else "absent"
                                    for e in ERRORS[record["exercise"]]},
                         "done": True})
        (out / "labels" / f"{set_id}.sim.json").write_text(json.dumps(
            {"setId": set_id, "labeler": "sim", "reps": reps}, indent=0))
        counts.append({**row, "countedReps": len(record["reps"]), "matchedReps": len(used)})
    with open(out / "rep_counts.csv", "w", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=list(counts[0]))
        writer.writeheader()
        writer.writerows(counts)
    true = sum(int(c["trueReps"]) for c in counts)
    counted = sum(c["countedReps"] for c in counts)
    print(f"{len(counts)} sets: {true} true reps, {counted} counted, {matched_total} matched, {unmatched_total} extra")


def main() -> None:
    global NOISE_PATH
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    commands = parser.add_subparsers(dest="command", required=True)
    gen = commands.add_parser("generate")
    gen.add_argument("sets", type=Path, help="replayed real sets, for base motion")
    gen.add_argument("out", type=Path)
    gen.add_argument("--people", type=int, default=8, help="simulated people per real person")
    gen.add_argument("--first", type=int, default=1)
    gen.add_argument("--placement", action="store_true", help="natural sets with the camera off its nominal angle")
    gen.add_argument("--seed", type=int, default=0)
    gen.add_argument("--labels", type=Path, help="labels for the real sets: build on every labeled side-view rep")
    gen.add_argument("--labeler", default="final")
    gen.add_argument("--from", dest="sources", nargs="+", help="only simulate people based on these real people")
    gen.add_argument("--noise", type=Path, default=NOISE_PATH, help="noise profile from sim_fidelity.py calibrate")
    lab = commands.add_parser("label")
    lab.add_argument("out", type=Path)
    arguments = parser.parse_args()
    if arguments.command == "generate":
        NOISE_PATH = arguments.noise
        generate(arguments.sets, arguments.out, arguments.people, arguments.first, arguments.placement, arguments.seed,
                 arguments.labels, arguments.labeler, arguments.sources)
    else:
        label(arguments.out)


if __name__ == "__main__":
    main()
