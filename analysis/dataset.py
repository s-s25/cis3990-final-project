"""Turn recorded sets and labels into per-rep examples for training and evaluation.

Each rep becomes a fixed-length sequence of per-frame features, a set of summary features, the rules'
verdicts from the app, and the labels. Shared by `train.py`, `merge_labels.py`, and `rep_counts.py`.

Features use both kinds of landmark the app saves: image landmarks (scaled to pixels so angles aren't
distorted by the frame's aspect ratio) and world landmarks (3D, in meters, centered on the hips). Lengths are
divided by a body length, so the person's size and distance from the camera cancel out.
"""

import json
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

FEATURE_VERSION = 1
FRAMES_PER_REP = 32

NOSE, LEFT_EAR, RIGHT_EAR = 0, 7, 8
LEFT_SHOULDER, RIGHT_SHOULDER, LEFT_ELBOW, RIGHT_ELBOW, LEFT_WRIST, RIGHT_WRIST = 11, 12, 13, 14, 15, 16
LEFT_HIP, RIGHT_HIP, LEFT_KNEE, RIGHT_KNEE, LEFT_ANKLE, RIGHT_ANKLE = 23, 24, 25, 26, 27, 28
LEFT_HEEL, RIGHT_HEEL, LEFT_TOE, RIGHT_TOE = 29, 30, 31, 32
KEY_JOINTS = [NOSE, LEFT_SHOULDER, RIGHT_SHOULDER, LEFT_ELBOW, RIGHT_ELBOW, LEFT_WRIST, RIGHT_WRIST,
              LEFT_HIP, RIGHT_HIP, LEFT_KNEE, RIGHT_KNEE, LEFT_ANKLE, RIGHT_ANKLE]

# Joint angles as (end, vertex, end), measured once in the image and once in 3D.
ANGLES = {
    "knee_l": (LEFT_HIP, LEFT_KNEE, LEFT_ANKLE), "knee_r": (RIGHT_HIP, RIGHT_KNEE, RIGHT_ANKLE),
    "hip_l": (LEFT_SHOULDER, LEFT_HIP, LEFT_KNEE), "hip_r": (RIGHT_SHOULDER, RIGHT_HIP, RIGHT_KNEE),
    "elbow_l": (LEFT_SHOULDER, LEFT_ELBOW, LEFT_WRIST), "elbow_r": (RIGHT_SHOULDER, RIGHT_ELBOW, RIGHT_WRIST),
    "shoulder_l": (LEFT_HIP, LEFT_SHOULDER, LEFT_ELBOW), "shoulder_r": (RIGHT_HIP, RIGHT_SHOULDER, RIGHT_ELBOW),
    "ankle_l": (LEFT_KNEE, LEFT_ANKLE, LEFT_TOE), "ankle_r": (RIGHT_KNEE, RIGHT_ANKLE, RIGHT_TOE),
}
SCALAR_FEATURES = (
    [f"{name}_2d" for name in ANGLES] + [f"{name}_3d" for name in ANGLES]
    + ["torso_lean_2d", "torso_lean_3d", "body_line_offset", "knee_ankle_ratio_2d", "knee_ankle_ratio_3d",
       "heel_lift_l", "heel_lift_r", "feet_height", "wrist_ear_distance", "neck_flexion", "visibility"]
)
COORDINATE_FEATURES = (
    [f"img_{j}_{axis}" for j in KEY_JOINTS for axis in "xy"]
    + [f"world_{j}_{axis}" for j in KEY_JOINTS for axis in "xyz"]
)
FRAME_FEATURES = SCALAR_FEATURES + COORDINATE_FEATURES
SUMMARY_FEATURES = [f"{name}_{stat}" for name in SCALAR_FEATURES for stat in ("min", "max", "mean", "bottom")]

ERRORS = {
    "squat": ["squat_knee_valgus", "squat_forward_lean", "squat_heels_lift", "squat_insufficient_depth"],
    "pushup": ["pushup_hips_sag", "pushup_hips_pike", "pushup_elbow_flare", "pushup_partial_rom"],
    "situp": ["situp_neck_pull", "situp_feet_lift", "situp_partial_rom"],
}


@dataclass
class Rep:
    set_id: str
    rep_index: int
    participant: str
    exercise: str
    view: str
    intent: str
    sequence: np.ndarray          # FRAMES_PER_REP x len(FRAME_FEATURES)
    summary: np.ndarray           # len(SUMMARY_FEATURES)
    tracked: float                # share of the rep's frames with a pose
    rules: dict[str, str]         # error ID to present, absent, or cant_tell, from the app
    labels: dict[str, str] = field(default_factory=dict)
    unusable: bool = False


def angle(a: np.ndarray, vertex: np.ndarray, b: np.ndarray) -> float:
    u, v = a - vertex, b - vertex
    norm = np.linalg.norm(u) * np.linalg.norm(v)
    if norm < 1e-9:
        return np.nan
    return float(np.degrees(np.arccos(np.clip(np.dot(u, v) / norm, -1.0, 1.0))))


def tilt_from_vertical(vector: np.ndarray, up: np.ndarray) -> float:
    """Angle between a vector and straight up, in degrees. Both image and world y point down."""
    return angle(vector, np.zeros_like(vector), up)


def frame_features(image: np.ndarray, world: np.ndarray) -> np.ndarray:
    """Features for one frame. `image` is 33 x 3 in pixels (z unused), `world` is 33 x 3 in meters."""
    p, w = image[:, :2], world
    mid = lambda points, i, j: (points[i] + points[j]) / 2  # noqa: E731
    shoulders_p, hips_p, ankles_p = mid(p, 11, 12), mid(p, 23, 24), mid(p, 27, 28)
    shoulders_w, hips_w = mid(w, 11, 12), mid(w, 23, 24)
    torso_p = max(np.linalg.norm(shoulders_p - hips_p), 1e-6)
    torso_w = max(np.linalg.norm(shoulders_w - hips_w), 1e-6)

    values = [angle(p[a], p[v], p[b]) for a, v, b in ANGLES.values()]
    values += [angle(w[a], w[v], w[b]) for a, v, b in ANGLES.values()]
    values.append(tilt_from_vertical(shoulders_p - hips_p, np.array([0.0, -1.0])))
    values.append(tilt_from_vertical(shoulders_w - hips_w, np.array([0.0, -1.0, 0.0])))

    # How far the hips sit off the shoulder-to-ankle line, as a share of that line's length. Positive is
    # lower in the image: sagging in a push-up seen from the side, piking when negative.
    line = ankles_p - shoulders_p
    length = max(np.linalg.norm(line), 1e-6)
    along = np.dot(hips_p - shoulders_p, line) / length**2
    values.append(float((hips_p - (shoulders_p + along * line))[1] / length))

    knees_p, ankles_gap_p = np.linalg.norm(p[25] - p[26]), max(np.linalg.norm(p[27] - p[28]), 1e-6)
    knees_w, ankles_gap_w = np.linalg.norm(w[25] - w[26]), max(np.linalg.norm(w[27] - w[28]), 1e-6)
    values += [knees_p / ankles_gap_p, knees_w / ankles_gap_w]

    for heel, toe, knee, ankle in ((29, 31, 25, 27), (30, 32, 26, 28)):
        shin = max(np.linalg.norm(p[knee] - p[ankle]), 1e-6)
        values.append(float((p[toe][1] - p[heel][1]) / shin))
    values.append(float((hips_p[1] - ankles_p[1]) / torso_p))

    ears = [w[LEFT_EAR], w[RIGHT_EAR]]
    wrists = [w[LEFT_WRIST], w[RIGHT_WRIST]]
    shoulder_width = max(np.linalg.norm(w[11] - w[12]), 1e-6)
    values.append(min(np.linalg.norm(wr - ear) for wr in wrists for ear in ears) / shoulder_width)
    values.append(angle(w[NOSE], shoulders_w, hips_w))
    values.append(float(np.mean(image[KEY_JOINTS, 2])))

    coordinates = ((p[KEY_JOINTS] - hips_p) / torso_p).ravel().tolist()
    coordinates += ((w[KEY_JOINTS] - hips_w) / torso_w).ravel().tolist()
    return np.array(values + coordinates, dtype=np.float32)


def fill_gaps(matrix: np.ndarray) -> np.ndarray:
    """Linear interpolation over frames with no pose or undefined values, per feature."""
    matrix = matrix.copy()
    steps = np.arange(len(matrix))
    for column in range(matrix.shape[1]):
        values = matrix[:, column]
        known = np.isfinite(values)
        if known.all():
            continue
        matrix[:, column] = np.interp(steps, steps[known], values[known]) if known.any() else 0.0
    return matrix


def rep_examples(record: dict) -> list[Rep]:
    """One example per rep the app segmented. Reps with no pose at all are skipped."""
    capture = record["capture"]
    scale = np.array([capture["width"], capture["height"], 1.0])
    times = np.array([frame["ptsMs"] for frame in record["frames"]], dtype=float)
    rows = []
    for frame in record["frames"]:
        if frame["landmarks"] is None or frame["world"] is None:
            rows.append(np.full(len(FRAME_FEATURES), np.nan, dtype=np.float32))
            continue
        image = np.array(frame["landmarks"], dtype=float)
        image = np.column_stack([image[:, :2] * scale[:2], image[:, 3]])  # x, y in pixels, visibility
        world = np.array(frame["world"], dtype=float)[:, :3]
        rows.append(frame_features(image, world))
    features = np.array(rows) if rows else np.empty((0, len(FRAME_FEATURES)))
    has_pose = np.array([frame["landmarks"] is not None and frame["world"] is not None for frame in record["frames"]], dtype=bool)
    rules = {a["repIndex"]: a["verdicts"] for a in record.get("assessments", [])}

    examples = []
    for rep in record["reps"]:
        inside = (times >= rep["startPtsMs"]) & (times <= rep["endPtsMs"])
        posed = inside & has_pose
        if not posed.any():
            continue
        span = fill_gaps(features[inside])
        targets = np.linspace(rep["startPtsMs"], rep["endPtsMs"], FRAMES_PER_REP)
        sequence = np.column_stack([np.interp(targets, times[inside], span[:, c]) for c in range(span.shape[1])])
        scalars = span[:, : len(SCALAR_FEATURES)]
        bottom = scalars[np.argmin(np.abs(times[inside] - rep["bottomPtsMs"]))]
        summary = np.column_stack([scalars.min(0), scalars.max(0), scalars.mean(0), bottom]).ravel()
        examples.append(Rep(
            set_id=record["setId"], rep_index=rep["index"], participant=record["participantId"],
            exercise=record["exercise"], view=record["view"], intent=record["intent"],
            sequence=sequence.astype(np.float32), summary=summary.astype(np.float32),
            tracked=float(posed.sum() / inside.sum()), rules=rules.get(rep["index"], {}),
        ))
    return examples


def load_sets(directory: Path) -> list[dict]:
    """Every set under `directory`, as `<setId>/<setId>.json`, oldest first."""
    records = [json.loads(path.read_text()) for path in sorted(directory.glob("*/*.json"))]
    return sorted(records, key=lambda record: record["startedAt"])


def load_labels(directory: Path, labeler: str) -> dict[tuple[str, int], dict]:
    """Finished reps from one labeler's files, keyed by (setId, repIndex)."""
    reps = {}
    for path in sorted(directory.glob(f"*.{labeler}.json")):
        record = json.loads(path.read_text())
        for rep in record["reps"]:
            if rep["done"]:
                reps[(record["setId"], rep["repIndex"])] = rep
    return reps


def load_examples(sets: Path, labels: Path | None = None, labeler: str = "final") -> list[Rep]:
    """All reps, with labels attached when `labels` is given. Unlabeled reps are kept, without labels."""
    found = load_labels(labels, labeler) if labels else {}
    examples = []
    for record in load_sets(sets):
        for rep in rep_examples(record):
            label = found.get((rep.set_id, rep.rep_index))
            if label:
                rep.labels, rep.unusable = label["labels"], label["unusable"]
            examples.append(rep)
    return examples
