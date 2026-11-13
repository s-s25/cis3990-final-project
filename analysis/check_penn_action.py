"""Check how well MediaPipe pose works on Penn Action's squat, push-up, and sit-up clips.

Runs the pose model the app uses on a random sample of sequences per exercise and reports how many frames
get a pose, and how close the landmarks are to the dataset's hand-annotated joints. A pose that is detected
but far from the annotation is usually on the wrong person or badly wrong.

Usage: .venv/bin/python check_penn_action.py <Penn_Action-directory> [--model full] [--sample 30] [--seed 0]
"""

import argparse
import random
import statistics
from collections import Counter
from pathlib import Path

import cv2
import mediapipe as mp
import numpy as np
from scipy.io import loadmat

EXERCISES = ["squat", "pushup", "situp"]
MODELS = Path(__file__).resolve().parent.parent / "FormCoach" / "FormCoach" / "Pose" / "Models"
# Penn Action's 13 joints, in order, as MediaPipe landmark indices: head, then shoulders, elbows,
# wrists, hips, knees, and ankles, left before right.
PENN_TO_MEDIAPIPE = [0, 11, 12, 13, 14, 15, 16, 23, 24, 25, 26, 27, 28]
SWAPPED = [0, 12, 11, 14, 13, 16, 15, 24, 23, 26, 25, 28, 27]
# A landmark within this share of the person's bounding-box diagonal of the annotation counts as close.
CLOSE = 0.1


def annotations(root: Path) -> dict[str, list[dict]]:
    by_exercise: dict[str, list[dict]] = {exercise: [] for exercise in EXERCISES}
    for path in sorted((root / "labels").glob("*.mat")):
        mat = loadmat(path, squeeze_me=True)
        if mat["action"] in by_exercise:
            by_exercise[mat["action"]].append({
                "id": path.stem,
                "view": str(mat["pose"]),
                "x": np.atleast_2d(mat["x"]),
                "y": np.atleast_2d(mat["y"]),
                "visible": np.atleast_2d(mat["visibility"]).astype(bool),
                "bbox": np.atleast_2d(mat["bbox"]),
            })
    return by_exercise


def run_sequence(root: Path, sequence: dict, model: Path) -> dict:
    options = mp.tasks.vision.PoseLandmarkerOptions(
        base_options=mp.tasks.BaseOptions(model_asset_path=str(model)),
        running_mode=mp.tasks.vision.RunningMode.VIDEO,
    )
    frames = sorted((root / "frames" / sequence["id"]).glob("*.jpg"))
    count = min(len(frames), len(sequence["x"]))
    detected, errors = 0, []
    with mp.tasks.vision.PoseLandmarker.create_from_options(options) as landmarker:
        for index in range(count):
            image = cv2.cvtColor(cv2.imread(str(frames[index])), cv2.COLOR_BGR2RGB)
            height, width = image.shape[:2]
            # The clips have no timestamps; 30 fps is assumed, which only affects the model's tracking.
            result = landmarker.detect_for_video(mp.Image(image_format=mp.ImageFormat.SRGB, data=image), index * 33)
            if not result.pose_landmarks:
                continue
            detected += 1
            points = np.array([[p.x * width, p.y * height] for p in result.pose_landmarks[0]])
            truth = np.stack([sequence["x"][index], sequence["y"][index]], axis=1)
            visible = sequence["visible"][index]
            if index >= len(sequence["bbox"]) or not visible.any():
                continue
            x1, y1, x2, y2 = sequence["bbox"][index]
            diagonal = float(np.hypot(x2 - x1, y2 - y1))
            if diagonal <= 0:
                continue
            # The dataset's left and right don't always match the model's, so take the better assignment.
            distance = min(
                (np.linalg.norm(points[order] - truth, axis=1)[visible] / diagonal for order in (PENN_TO_MEDIAPIPE, SWAPPED)),
                key=lambda d: d.mean(),
            )
            errors.extend(distance.tolist())
    return {"frames": count, "detected": detected, "errors": errors}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("root", type=Path)
    parser.add_argument("--model", default="full", choices=["lite", "full", "heavy"])
    parser.add_argument("--sample", type=int, default=30, help="sequences per exercise")
    parser.add_argument("--seed", type=int, default=0)
    arguments = parser.parse_args()

    model = MODELS / f"pose_landmarker_{arguments.model}.task"
    by_exercise = annotations(arguments.root)
    print(f"model: {arguments.model}, sample: {arguments.sample} sequences per exercise, seed {arguments.seed}\n")
    for exercise, sequences in by_exercise.items():
        views = Counter(sequence["view"] for sequence in sequences)
        sample = random.Random(arguments.seed).sample(sequences, min(arguments.sample, len(sequences)))
        results = [run_sequence(arguments.root, sequence, model) for sequence in sample]
        frames = sum(r["frames"] for r in results)
        detected = sum(r["detected"] for r in results)
        errors = [e for r in results for e in r["errors"]]
        rates = [r["detected"] / r["frames"] for r in results if r["frames"]]
        usable = sum(rate >= 0.9 for rate in rates)
        print(f"{exercise}: {len(sequences)} sequences, views {dict(views.most_common())}")
        print(f"  sampled {len(sample)} sequences, {frames} frames, median {statistics.median(r['frames'] for r in results):.0f} frames each")
        print(f"  frames with a pose: {detected / frames:.0%}; sequences with a pose in at least 90% of frames: {usable} of {len(sample)}")
        if errors:
            close = sum(e <= CLOSE for e in errors) / len(errors)
            print(f"  joints within {CLOSE:.0%} of the box diagonal of the annotation: {close:.0%}; median error {statistics.median(errors):.1%}\n")
