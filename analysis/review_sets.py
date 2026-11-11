"""Draw a review sheet per recorded set, for hand-counting reps and checking the rules.

Each sheet has the movement trace with the app's reps shaded, then the bottom frame of every rep with the
recorded skeleton drawn on it and the rules' verdicts. If the skeleton sits on the body, the landmark
timestamps line up with the video.

Usage: .venv/bin/python review_sets.py <sets-directory> <output-directory>
"""

import json
import sys
from pathlib import Path

import cv2
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

BONES = [
    (11, 12), (11, 13), (13, 15), (12, 14), (14, 16), (11, 23), (12, 24), (23, 24),
    (23, 25), (25, 27), (24, 26), (26, 28), (27, 29), (29, 31), (28, 30), (30, 32),
]
# The landmark pair whose height moves most in each exercise: hips for squats, shoulders otherwise.
TRACKED = {"squat": (23, 24), "pushup": (11, 12), "situp": (11, 12)}


def trace(record: dict) -> tuple[list[float], list[float]]:
    a, b = TRACKED[record["exercise"]]
    posed = [f for f in record["frames"] if f["landmarks"] is not None]
    return (
        [f["ptsMs"] / 1000 for f in posed],
        [(f["landmarks"][a][1] + f["landmarks"][b][1]) / 2 for f in posed],
    )


def nearest_pose(record: dict, ms: int) -> dict | None:
    posed = [f for f in record["frames"] if f["landmarks"] is not None]
    return min(posed, key=lambda f: abs(f["ptsMs"] - ms)) if posed else None


def frame_with_skeleton(video: cv2.VideoCapture, record: dict, ms: int):
    pose = nearest_pose(record, ms)
    if pose is None:
        return None
    video.set(cv2.CAP_PROP_POS_MSEC, pose["ptsMs"])
    ok, image = video.read()
    if not ok:
        return None
    height, width = image.shape[:2]
    points = pose["landmarks"]
    for a, b in BONES:
        color = (0, 220, 0) if min(points[a][3], points[b][3]) >= 0.5 else (0, 200, 255)
        start = (int(points[a][0] * width), int(points[a][1] * height))
        end = (int(points[b][0] * width), int(points[b][1] * height))
        cv2.line(image, start, end, color, max(3, width // 160))
    return cv2.cvtColor(image, cv2.COLOR_BGR2RGB)


def short(error_id: str) -> str:
    return error_id.split("_", 1)[1]


def review(record: dict, video_path: Path, output: Path) -> None:
    reps = record["reps"]
    verdicts = {a["repIndex"]: a for a in record.get("assessments", [])}
    tiles = max(len(reps), 1)
    figure = plt.figure(figsize=(max(12, 2.4 * tiles), 7.5))
    grid = figure.add_gridspec(2, tiles, height_ratios=[1, 2.2])

    axis = figure.add_subplot(grid[0, :])
    times, heights = trace(record)
    axis.plot(times, heights, linewidth=1, color="black")
    axis.invert_yaxis()
    for rep in reps:
        axis.axvspan(rep["startPtsMs"] / 1000, rep["endPtsMs"] / 1000, color="tab:blue", alpha=0.2)
        axis.text(rep["bottomPtsMs"] / 1000, min(heights, default=0), str(rep["index"]), ha="center", va="bottom", fontsize=9)
    intended = ", ".join(short(e) for e in record["intendedErrors"]) or "none"
    axis.set_title(
        f'{record["setId"][:8]}  {record["exercise"]} {record["view"]}  {record["intent"]} (intended: {intended})  '
        f'{record["pose"]["model"]}/{record["pose"]["delegate"]}  app reps: {len(reps)}',
        fontsize=10,
    )
    axis.set_xlabel("seconds")
    axis.set_ylabel("height (lower = down)")

    video = cv2.VideoCapture(str(video_path)) if video_path.exists() else None
    for column, rep in enumerate(reps):
        tile = figure.add_subplot(grid[1, column])
        tile.axis("off")
        image = frame_with_skeleton(video, record, rep["bottomPtsMs"]) if video else None
        if image is not None:
            tile.imshow(image)
        assessment = verdicts.get(rep["index"])
        found = [short(e) for e, v in assessment["verdicts"].items() if v == "present"] if assessment else []
        tile.set_title(f'rep {rep["index"]} @ {rep["bottomPtsMs"] / 1000:.1f}s\n' + ("\n".join(found) or "none"), fontsize=8)
    if video:
        video.release()

    figure.tight_layout()
    figure.savefig(output, dpi=80)
    plt.close(figure)


if __name__ == "__main__":
    sets, out = Path(sys.argv[1]), Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    records = sorted(
        ((json.loads(p.read_text()), p.parent) for p in sets.glob("*/*.json")),
        key=lambda item: item[0]["startedAt"],
    )
    for number, (record, folder) in enumerate(records, 1):
        name = f'{number:02d}_{record["setId"][:8]}_{record["exercise"]}_{record["view"]}_{record["intent"]}.png'
        review(record, folder / f'{record["setId"]}.mp4', out / name)
        print(name)
