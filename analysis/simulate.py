"""Simulate exercise sets from the team's own recorded reps, with known form errors and camera setups.

We chose not to go through the IRB process, so no one outside the team is recorded. Instead, simulated people
are built on top of real motion: each simulated rep starts from one of T01's recorded reps (MediaPipe's 3D
world landmarks), then

1. **becomes a different person**: limb, torso, and shoulder and hip widths are rescaled along the skeleton,
   tempo changes, and the set may be mirrored left to right;
2. **gets form errors on purpose**, so every rep's label is known exactly. Depth and range errors replay the
   real rep cut off partway down. Lean, knee valgus, heel lift, hip sag and pike, and elbow flare move joints,
   with the change growing toward the bottom of the rep;
3. **is filmed by a virtual phone**: a camera placed in front of or beside the person, at a chosen height,
   distance, and angle, projects the skeleton into a 720x1280 or 1280x720 frame;
4. **gets MediaPipe-like errors**: smooth jitter in the image, depth that is squashed and noisier than the
   image plane in the 3D landmarks, lower visibility for limbs on the far side, and short dropouts.

Sets are written in the app's own `SetRecord` format, with no reps or rule verdicts. `formcoach-replay` then runs
them through the app's rep counter and rules, and `simulate.py label` matches the counted reps to the true ones
and writes labels for `train.py`.

Usage:
    .venv/bin/python simulate.py generate ../data/replay/sets ../data/sim --people 12
    .venv/bin/python simulate.py generate ../data/replay/sets ../data/sim-placement --people 6 --first 21 --placement
    ../FormCoach/Packages/FormCoachCore/.build/release/formcoach-replay ../data/sim/sets
    .venv/bin/python simulate.py label ../data/sim
"""

import argparse
import csv
import json
import uuid
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from pathlib import Path

import numpy as np

from dataset import ERRORS

SIMULATOR_VERSION = 1
FPS = 30
FRAME_MS = 1000 / FPS

# Reps from the November 10 recordings used as base motion. Side views only: MediaPipe's 3D landmarks are most
# reliable for the movement seen across the image, and the 3D shoulder width from the side (0.32 to 0.36 m)
# matches the front view (0.29 m), so the side reps can be turned to face any camera. Left out: squat set
# 86905151 reps 6 and 7, the irregular last reps (one stopped at 107 degrees of knee bend).
BASE_REPS = {
    "squat": [("046FF4B6", [0, 1, 2, 3, 4]), ("86905151", [0, 1, 2, 3, 4, 5])],
    "pushup": [("984C6ABE", [0, 1, 2, 3, 4])],
}
SIMULATED_ERRORS = {
    "squat": ["squat_knee_valgus", "squat_forward_lean", "squat_heels_lift", "squat_insufficient_depth"],
    "pushup": ["pushup_hips_sag", "pushup_hips_pike", "pushup_elbow_flare", "pushup_partial_rom"],
}
TRUNCATION_ERRORS = {"squat_insufficient_depth", "pushup_partial_rom"}
# Errors that can't happen together in one rep.
EXCLUSIVE = [{"pushup_hips_sag", "pushup_hips_pike"}]

PAIRS = [(1, 4), (2, 5), (3, 6), (7, 8), (9, 10), (11, 12), (13, 14), (15, 16), (17, 18), (19, 20), (21, 22),
         (23, 24), (25, 26), (27, 28), (29, 30), (31, 32)]
MIRROR = np.arange(33)
for a, b in PAIRS:
    MIRROR[a], MIRROR[b] = b, a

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
    source: str


def depth_angle(exercise: str, points: np.ndarray) -> np.ndarray:
    """The joint angle that closes through a rep: the more bent knee or elbow."""
    if exercise == "squat":
        return np.minimum(joint_angle(points[:, 23], points[:, 25], points[:, 27]),
                          joint_angle(points[:, 24], points[:, 26], points[:, 28]))
    return np.minimum(joint_angle(points[:, 11], points[:, 13], points[:, 15]),
                      joint_angle(points[:, 12], points[:, 14], points[:, 16]))


def facing(exercise: str, points: np.ndarray) -> np.ndarray:
    """Horizontal direction the person faces: toes for a squat, head for a push-up."""
    if exercise == "squat":
        vector = (points[:, [31, 32]] - points[:, [29, 30]]).mean(axis=(0, 1))
    else:
        vector = (points[:, [11, 12]].mean(1) - points[:, [27, 28]].mean(1)).mean(0)
    vector[1] = 0
    return vector / np.linalg.norm(vector)


def load_base(sets: Path, exercise: str) -> list[Motion]:
    motions = []
    for prefix, indexes in BASE_REPS[exercise]:
        path = next(sets.glob(f"{prefix}*/*.json"))
        record = json.loads(path.read_text())
        frames = [f for f in record["frames"] if f["world"] is not None]
        times = np.array([f["ptsMs"] for f in frames], dtype=float)
        world = np.array([f["world"] for f in frames], dtype=float)[:, :, :3]
        direction = facing(exercise, world)
        turn = np.pi - np.arctan2(direction[0], direction[2])  # rotate so the person faces -z
        world = world @ rotation_y(turn).T
        reps = {rep["index"]: rep for rep in record["reps"]}
        for index in indexes:
            rep = reps[index]
            inside = (times >= rep["startPtsMs"]) & (times <= rep["endPtsMs"])
            points = world[inside].copy()
            if exercise == "squat":
                # Side-view 3D can't measure how far the knees sit to the side, so start each knee on the line
                # from its hip to its ankle; each simulated person's own knee track is added later.
                # Feet stay planted, so hold their side-to-side position at the rep's median.
                points[:, 27:33, 0] = np.median(points[:, 27:33, 0], axis=0)
                # Same for the hips, which only move side to side as a pair.
                centre = points[:, [23, 24], 0].mean(1, keepdims=True)
                half = np.median(points[:, [23, 24], 0] - centre, axis=0)
                points[:, [23, 24], 0] = centre + half
                for hip, knee, ankle in ((23, 25, 27), (24, 26, 28)):
                    share = (points[:, knee, 1] - points[:, hip, 1]) / (points[:, ankle, 1] - points[:, hip, 1])
                    points[:, knee, 0] = points[:, hip, 0] + share * (points[:, ankle, 0] - points[:, hip, 0])
            motions.append(Motion(times[inside] - times[inside][0], points, f"{prefix}#{index}"))
    return motions


# ----- One simulated person -----

@dataclass
class Person:
    code: str
    height: float
    segments: dict
    tempo: float
    lean_bias: float      # radians, natural extra forward lean in squats
    stance: float         # metres, natural knee track outward (+) or inward (-) at the bottom of a squat
    depth_habit: float    # share of full depth reached on a correct rep


def make_person(code: str, rng: np.random.Generator) -> Person:
    segments = {name: float(rng.uniform(0.9, 1.1)) for name in SEGMENTS}
    segments["shoulder_width"] = float(rng.uniform(0.88, 1.15))
    segments["hip_width"] = float(rng.uniform(0.88, 1.15))
    return Person(code=code, height=float(rng.uniform(0.88, 1.12)), segments=segments,
                  tempo=float(rng.uniform(0.75, 1.3)), lean_bias=float(np.radians(rng.uniform(-6, 8))),
                  stance=float(rng.uniform(0.0, 0.04)), depth_habit=float(rng.uniform(0.92, 1.0)))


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


def apply_errors(exercise: str, points: np.ndarray, errors: set[str], person: Person,
                 rng: np.random.Generator) -> np.ndarray:
    """Joint edits for the errors that aren't a change of depth. Each grows toward the bottom of the rep."""
    points = points.copy()
    angle = depth_angle(exercise, points)
    weight = np.clip((angle.max() - angle) / max(angle.max() - angle.min(), 1e-6), 0, 1)
    weight = weight ** 0.8
    n = len(points)
    lateral = points[:, 23] - points[:, 24]                 # towards the person's left
    lateral /= np.maximum(np.linalg.norm(lateral, axis=1, keepdims=True), 1e-9)
    forward = np.tile([0.0, 0.0, -1.0], (n, 1))
    body = person.height

    if exercise == "squat":
        lean = person.lean_bias + (np.radians(rng.uniform(22, 38)) if "squat_forward_lean" in errors else 0.0)
        if lean:
            upper = list(range(23))
            hip = points[:, [23, 24]].mean(1)
            trial = rotate_about(points[:, upper], hip, lateral, np.full(n, 0.1))
            sign = 1.0 if ((trial[:, 11] - points[:, 11]) * forward).sum(1).mean() > 0 else -1.0
            points[:, upper] = rotate_about(points[:, upper], hip, lateral, sign * lean * weight)
        inward = -person.stance + (rng.uniform(0.07, 0.13) * body if "squat_knee_valgus" in errors else 0.0)
        points[:, 25] -= (inward * weight)[:, None] * lateral
        points[:, 26] += (inward * weight)[:, None] * lateral
        if "squat_heels_lift" in errors:
            lift = rng.uniform(0.035, 0.065) * body * weight
            points[:, [29, 30], 1] -= lift[:, None]
            points[:, [27, 28], 1] -= 0.6 * lift[:, None]
    else:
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
    return points


def build_rep(exercise: str, base: Motion, errors: set[str], person: Person, mirror: bool,
              rng: np.random.Generator) -> np.ndarray:
    points = base.points[:, MIRROR] * np.array([-1.0, 1.0, 1.0]) if mirror else base.points
    if errors & TRUNCATION_ERRORS:
        points = truncate(exercise, points, rng.uniform(0.42, 0.6))
    else:
        points = truncate(exercise, points, person.depth_habit)
    tempo = person.tempo * rng.uniform(0.9, 1.1)
    _, points = resample(np.arange(len(points)) * (base.times[-1] / max(len(points) - 1, 1)), points, tempo)
    points = rescale(points, person)
    points = apply_errors(exercise, points, errors, person, rng)
    # Feet stay planted: hold the ankle midpoint still, so the hips move instead.
    anchor = smooth(points[:, [27, 28]].mean(1), 7)
    return points - anchor[:, None]


@dataclass
class TrueRep:
    start: float
    bottom: float
    end: float
    errors: list


def build_set(exercise: str, bases: list[Motion], person: Person, rep_errors: list[set[str]],
              rng: np.random.Generator) -> tuple[np.ndarray, list[TrueRep]]:
    """A whole set in body coordinates, standing still before, between, and after reps."""
    mirror = bool(rng.random() < 0.5)
    reps = [build_rep(exercise, bases[rng.integers(len(bases))], errors, person, mirror, rng)
            for errors in rep_errors]
    pieces, truth, clock = [], [], 0
    lead = int(rng.uniform(1.5, 2.5) * FPS)
    pieces.append(np.repeat(reps[0][:1], lead, 0))
    clock += lead
    for i, rep in enumerate(reps):
        angle = depth_angle(exercise, rep)
        truth.append(TrueRep(clock * FRAME_MS, (clock + int(np.argmin(angle))) * FRAME_MS,
                             (clock + len(rep) - 1) * FRAME_MS, sorted(rep_errors[i])))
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
    depth_squash: float   # MediaPipe compresses depth in its 3D landmarks
    depth_noise: float
    image_noise: float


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
        depth_squash=float(rng.uniform(0.7, 0.95)), depth_noise=float(rng.uniform(0.02, 0.04)),
        image_noise=float(rng.uniform(0.002, 0.005)),
    )


def correlated_noise(shape: tuple, sigma: float, rng: np.random.Generator, rho: float = 0.85) -> np.ndarray:
    """AR(1) noise along the first axis: pose estimators wander smoothly rather than flicker."""
    out = np.empty(shape)
    out[0] = rng.normal(0, sigma, shape[1:])
    innovation = sigma * np.sqrt(1 - rho**2)
    for t in range(1, shape[0]):
        out[t] = rho * out[t - 1] + rng.normal(0, innovation, shape[1:])
    return out


def film(points: np.ndarray, camera: Camera, rng: np.random.Generator) -> list[dict]:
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
    x = u / camera.width + correlated_noise((n, 33), camera.image_noise, rng) + rng.normal(0, 0.0015, (n, 33))
    y = v / camera.height_px + correlated_noise((n, 33), camera.image_noise, rng) + rng.normal(0, 0.0015, (n, 33))
    hip_cam = cam[:, [23, 24]].mean(1)
    z = (cam[..., 2] - hip_cam[:, None, 2]) * camera.focal / np.maximum(hip_cam[:, None, 2], 1e-6) / camera.width

    # Visibility: the limb on the far side of the body is partly hidden.
    visibility = np.full((n, 33), 0.98) - np.abs(rng.normal(0, 0.02, (n, 33)))
    far_drop = rng.uniform(0.15, 0.4)
    for a, b in PAIRS:
        farther_a = cam[:, a, 2] > cam[:, b, 2] + 0.08
        farther_b = cam[:, b, 2] > cam[:, a, 2] + 0.08
        visibility[farther_a, a] -= far_drop
        visibility[farther_b, b] -= far_drop
    visibility[~inside] = 0.05

    world = (turned - turned[:, [23, 24]].mean(1, keepdims=True)) @ rotation.T
    world[..., 2] *= camera.depth_squash
    world[..., :2] += correlated_noise((n, 33, 2), 0.012, rng)
    world[..., 2] += correlated_noise((n, 33), camera.depth_noise, rng)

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

def set_plan(exercise: str, rng: np.random.Generator) -> list[tuple[str, list[set[str]]]]:
    """Per view: a correct set, a deliberate set per error, and a natural set with mixed errors."""
    errors = SIMULATED_ERRORS[exercise]
    plan = [("correct", [set() for _ in range(8)])]
    plan += [("deliberate", [{error} for _ in range(5)]) for error in errors]
    natural = []
    for _ in range(8):
        chosen = {error for error in errors if rng.random() < 0.22}
        for group in EXCLUSIVE:
            both = sorted(chosen & group)
            if len(both) > 1:
                chosen -= {both[rng.integers(len(both))]}
        natural.append(chosen)
    plan.append(("natural", natural))
    return plan


def template(sets: Path, exercise: str) -> dict:
    prefix = BASE_REPS[exercise][0][0]
    record = json.loads(next(sets.glob(f"{prefix}*/*.json")).read_text())
    # Results and settings that belong to the real set's own reps and session don't carry over.
    skip = ("frames", "reps", "assessments", "modelAssessments", "feedbackSource")
    return {key: value for key, value in record.items() if key not in skip}


def generate(sets: Path, out: Path, people: int, first: int, placement: bool, seed: int) -> None:
    rng = np.random.default_rng(seed)
    (out / "sets").mkdir(parents=True, exist_ok=True)
    (out / "truth").mkdir(parents=True, exist_ok=True)
    manifest = []
    bases = {exercise: load_base(sets, exercise) for exercise in BASE_REPS}
    templates = {exercise: template(sets, exercise) for exercise in BASE_REPS}
    started = datetime(2026, 12, 7, tzinfo=timezone.utc)
    offsets = [0, 15, 30, 45] if placement else [0]
    for number in range(first, first + people):
        person = make_person(f"S{number:02d}", rng)
        for exercise in BASE_REPS:
            for view in ("front", "side"):
                for offset in offsets:
                    plan = set_plan(exercise, rng) if not placement else [
                        ("natural", [{e for e in SIMULATED_ERRORS[exercise] if rng.random() < 0.3} - (
                            {"pushup_hips_pike"} if exercise == "pushup" else set()) for _ in range(10)])]
                    for intent, rep_errors in plan:
                        points, truth = build_set(exercise, bases[exercise], person, rep_errors, rng)
                        camera = make_camera(exercise, view, offset, rng)
                        frames = film(points, camera, rng)
                        set_id = str(uuid.UUID(int=int(rng.integers(0, 2**63)) << 64 | int(rng.integers(0, 2**63)))).upper()
                        record = dict(templates[exercise])
                        intended = sorted(rep_errors[0]) if intent == "deliberate" else []
                        record.update({
                            "setId": set_id, "participantId": person.code, "exercise": exercise, "view": view,
                            "intent": intent, "intendedErrors": intended, "hasVideo": False, "feedbackEnabled": False,
                            "appBuild": f"simulator {SIMULATOR_VERSION}",
                            "startedAt": (started + timedelta(minutes=len(manifest))).isoformat().replace("+00:00", "Z"),
                            "capture": {"camera": "simulated", "orientation": "portrait" if camera.width < camera.height_px else "landscape",
                                        "rotationAngle": 0, "width": camera.width, "height": camera.height_px, "fps": FPS},
                            "pose": {"model": "simulated", "delegate": "none", "mediapipeVersion": "simulated"},
                            "device": {"model": "simulated", "os": "simulated"},
                            "frames": frames, "reps": [], "assessments": [],
                        })
                        record["segmenterConfig"] = json.loads(json.dumps(record["segmenterConfig"]))
                        record["segmenterConfig"]["signal"].update({"exercise": exercise, "view": view, "variant": "displacement"})
                        record["runtimeSummary"] = {"framesCaptured": len(frames),
                                                    "framesWithPose": sum(f["landmarks"] is not None for f in frames),
                                                    "videoFramesDropped": 0, "meanInferenceMs": 0, "thermalPeak": "nominal"}
                        folder = out / "sets" / set_id
                        folder.mkdir(exist_ok=True)
                        (folder / f"{set_id}.json").write_text(json.dumps(record, separators=(",", ":")))
                        (out / "truth" / f"{set_id}.json").write_text(json.dumps({
                            "setId": set_id, "reps": [vars(rep) for rep in truth],
                            "camera": vars(camera), "person": vars(person), "yawOffset": offset,
                        }))
                        manifest.append({"setId": set_id, "participant": person.code, "exercise": exercise,
                                         "view": view, "intent": intent, "yawOffset": offset,
                                         "cameraYaw": round(camera.yaw, 1), "trueReps": len(truth)})
            print(f"{person.code} {exercise}: done", flush=True)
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
            present = set(truth[match]["errors"])
            reps.append({"repIndex": rep["index"], "unusable": False, "unusableReason": "",
                         "labels": {e: "present" if e in present else "absent" for e in ERRORS[record["exercise"]]},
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
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    commands = parser.add_subparsers(dest="command", required=True)
    gen = commands.add_parser("generate")
    gen.add_argument("sets", type=Path, help="replayed real sets, for base motion")
    gen.add_argument("out", type=Path)
    gen.add_argument("--people", type=int, default=12)
    gen.add_argument("--first", type=int, default=1)
    gen.add_argument("--placement", action="store_true", help="natural sets with the camera off its nominal angle")
    gen.add_argument("--seed", type=int, default=0)
    lab = commands.add_parser("label")
    lab.add_argument("out", type=Path)
    arguments = parser.parse_args()
    if arguments.command == "generate":
        generate(arguments.sets, arguments.out, arguments.people, arguments.first, arguments.placement, arguments.seed)
    else:
        label(arguments.out)


if __name__ == "__main__":
    main()
