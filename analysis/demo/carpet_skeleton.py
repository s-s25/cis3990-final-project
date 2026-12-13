"""Line 10's visual: the front-view push-up set on the carpet as a skeleton only, with the app's count against the
hand count. Writes build/carpet.mp4, 1920x1080."""
import csv
import json
from pathlib import Path

import matplotlib
import numpy as np

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib import font_manager
from matplotlib.animation import FFMpegWriter

ROOT = Path(__file__).resolve().parents[2]
SET = "3598B573"
OUT = ROOT / "data/demo/build/carpet.mp4"
START, SECONDS, FPS = 8.6, 14, 30
NAVY, TEAL, CORAL, SHEET, AMBER = "#1B2A4A", "#2A9D8F", "#E76F51", "#141F38", "#E9C46A"
BONES = [(11, 12), (11, 13), (13, 15), (12, 14), (14, 16), (11, 23), (12, 24), (23, 24), (23, 25), (25, 27),
         (24, 26), (26, 28), (27, 29), (29, 31), (28, 30), (30, 32), (27, 31), (28, 32), (15, 17), (15, 19), (16, 18), (16, 20)]
for name in ("LinLibertine_R_G.ttf", "LinLibertine_RB_G.ttf"):
    font_manager.fontManager.addfont(str(Path.home() / "Library/Fonts" / name))
plt.rcParams["font.family"] = "Linux Libertine G"

record = json.loads(next(ROOT.glob(f"data/sets/{SET}*/{SET}*.json")).read_text())
with open(ROOT / "data/rep_truth_2026-12-12.csv") as f:
    truth = next(r for r in csv.DictReader(f) if r["setId"].startswith(SET))
done_at = [float(t) + 0.5 for t in truth["repTimes"].split(";")]
latency = {a["repIndex"]: a.get("decisionLatencyMs") or 72 for a in record["assessments"]}
counted_at = [(r["endPtsMs"] + latency.get(r["index"], 72)) / 1000 for r in record["reps"]]
frames = [f for f in record["frames"] if f["landmarks"]]
times = np.array([f["ptsMs"] / 1000 for f in frames])
w, h = record["capture"]["width"], record["capture"]["height"]

fig = plt.figure(figsize=(19.2, 10.8), dpi=100, facecolor=SHEET)
ax = fig.add_axes([0.03, 0.17, 0.6, 0.6 * 1920 / 1080 * h / w])
ax.set_facecolor(NAVY)
ax.set_xlim(0, w)
ax.set_ylim(h, 0)
ax.set_xticks([])
ax.set_yticks([])
for spine in ax.spines.values():
    spine.set_visible(False)
fig.text(0.03, 0.9, "Push-ups from the front, phone on the carpet", color="white", fontsize=40, va="center")
fig.text(0.03, 0.1, "Skeleton from the recorded set. Faded yellow: a joint MediaPipe couldn't see.", color="#BEC8DC", fontsize=22)
lines = [ax.plot([], [], lw=5, solid_capstyle="round")[0] for _ in BONES]
dots = ax.scatter([], [], s=60, zorder=3)
hands = ax.text(0, 0, "", color=AMBER, fontsize=26, ha="center", va="top")

fig.text(0.68, 0.7, "Push-ups done", color="#BEC8DC", fontsize=30)
done_text = fig.text(0.68, 0.6, "", color="white", fontsize=90, fontweight="bold", va="center")
fig.text(0.68, 0.46, "Counted by the app", color="#BEC8DC", fontsize=30)
count_text = fig.text(0.68, 0.36, "", color=TEAL, fontsize=90, fontweight="bold", va="center")
note = fig.text(0.68, 0.22, "", color=AMBER, fontsize=28, va="center")

writer = FFMpegWriter(fps=FPS, codec="libx264", extra_args=["-pix_fmt", "yuv420p", "-crf", "20"])
with writer.saving(fig, str(OUT), dpi=100):
    for k in range(SECONDS * FPS):
        t = START + k / FPS
        frame = frames[min(int(np.searchsorted(times, t)), len(frames) - 1)]
        p = np.array([[lm[0] * w, lm[1] * h, lm[3]] for lm in frame["landmarks"]])
        seen = p[:, 2] >= 0.5
        for line, (a, b) in zip(lines, BONES):
            line.set_data([p[a, 0], p[b, 0]], [p[a, 1], p[b, 1]])
            ok = seen[a] and seen[b]
            line.set_color(TEAL if ok else AMBER)
            line.set_alpha(1 if ok else 0.35)
        body = list(range(11, 33))
        dots.set_offsets(p[body, :2])
        dots.set_color(["white" if seen[i] else AMBER for i in body])
        dots.set_alpha(None)
        lost = not (seen[15] and seen[16])
        hands.set_text("hands hidden" if lost else "")
        hands.set_position(((p[15, 0] + p[16, 0]) / 2, max(p[15, 1], p[16, 1]) + 25))
        done, counted = sum(d <= t for d in done_at), sum(c <= t for c in counted_at)
        done_text.set_text(str(done))
        count_text.set_text(str(counted))
        count_text.set_color(TEAL if counted >= done else CORAL)
        note.set_text("The counter needs both\nwrists in view" if done > counted else "")
        writer.grab_frame(facecolor=SHEET)
print(OUT)
