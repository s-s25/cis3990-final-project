"""Six simulated people as skeletons (no video), for the demo's simulator section. Writes build/sim.mp4, 1920x1080."""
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
SIM = ROOT / "data/sim-v2"
OUT = ROOT / "data/demo/build/sim.mp4"
NAVY, TEAL, CORAL, SHEET = "#1B2A4A", "#2A9D8F", "#E76F51", "#141F38"
BONES = [(11, 12), (11, 13), (13, 15), (12, 14), (14, 16), (11, 23), (12, 24), (23, 24), (23, 25), (25, 27),
         (24, 26), (26, 28), (27, 29), (29, 31), (28, 30), (30, 32), (27, 31), (28, 32)]
NAMES = {"squat_knee_valgus": "knees caving in", "squat_forward_lean": "leaning forward", "squat_insufficient_depth": "too shallow",
         "pushup_hips_sag": "hips sagging", "pushup_hips_pike": "hips piked", "situp_feet_lift": "feet lifting"}
for f in font_manager.findSystemFonts():
    if "LinLibertine_R" in f or "Libertine" in f and f.endswith("R_G.ttf"):
        font_manager.fontManager.addfont(f)
plt.rcParams["font.family"] = "Linux Libertine G"

with open(SIM / "manifest.csv") as f:
    rows = list(csv.DictReader(f))
def pick(person, exercise, view, error):
    for r in rows:
        if r["participant"] == person and r["exercise"] == exercise and r["view"] == view:
            rec = json.loads((SIM / "sets" / r["setId"] / f"{r['setId']}.json").read_text())
            errs = rec.get("intendedErrors") or []
            if (error is None and rec["intent"] == "correct") or (error in errs):
                return rec
    raise SystemExit(f"none for {person} {exercise} {view} {error}")

panels = [pick("T01-S03", "squat", "front", "squat_knee_valgus"), pick("T01-S05", "squat", "side", "squat_forward_lean"),
          pick("T01-S11", "squat", "side", "squat_insufficient_depth"), pick("T01-S07", "squat", "front", None),
          pick("T01-S02", "pushup", "side", "pushup_hips_sag"), pick("T01-S09", "pushup", "side", None)]

SECONDS, FPS = 8, 30
fig = plt.figure(figsize=(19.2, 10.8), dpi=100, facecolor=SHEET)
axes = [fig.add_axes([0.02 + (i % 3) * 0.327, 0.52 - (i // 3) * 0.47, 0.31, 0.42]) for i in range(6)]
artists = []
for ax, rec in zip(axes, panels):
    ax.set_facecolor(NAVY); ax.set_xticks([]); ax.set_yticks([])
    for s in ax.spines.values(): s.set_visible(False)
    w, h = rec["capture"]["width"], rec["capture"]["height"]
    frames = [f for f in rec["frames"] if f["landmarks"]]
    pts = np.array([[[l[0] * w, l[1] * h] for l in f["landmarks"]] for f in frames])
    start = max(0, rec["reps"][0]["startPtsMs"] - 500) if rec["reps"] else 0
    times = np.array([f["ptsMs"] for f in frames])
    lo, hi = np.percentile(pts[:, 11:, :].reshape(-1, 2), [1, 99], axis=0)
    cx, cy = (lo + hi) / 2; span = max(hi[0] - lo[0], (hi[1] - lo[1]) * 0.31 / 0.42 * 1.9 / 1.08) * 0.65 + 40
    ax.set_xlim(cx - span * 1.25, cx + span * 1.25); ax.set_ylim(cy + span * 0.95, cy - span * 0.95); ax.set_aspect("equal", adjustable="datalim")
    err = (rec.get("intendedErrors") or [None])[0]
    color = CORAL if err else TEAL
    label = f"{rec['participantId']} · {rec['exercise'].replace('pushup', 'push-up')} · {rec['view']} · " + (NAMES.get(err, err) if err else "good form")
    ax.text(0.03, 0.95, label, transform=ax.transAxes, color="white", fontsize=17, va="top")
    lines = [ax.plot([], [], color=color, lw=4, solid_capstyle="round")[0] for _ in BONES]
    dots, = ax.plot([], [], "o", color="white", ms=5)
    artists.append((pts, times, start, lines, dots))
fig.text(0.5, 0.965, "Simulated people, built from our own reps, with known mistakes", color="white", fontsize=30, ha="center", va="top")

writer = FFMpegWriter(fps=FPS, codec="libx264", extra_args=["-pix_fmt", "yuv420p", "-crf", "20"])
with writer.saving(fig, str(OUT), dpi=100):
    for k in range(SECONDS * FPS):
        for pts, times, start, lines, dots in artists:
            t = start + k * 1000 / FPS
            i = min(int(np.searchsorted(times, t)), len(times) - 1)
            p = pts[i]
            for line, (a, b) in zip(lines, BONES):
                line.set_data([p[a, 0], p[b, 0]], [p[a, 1], p[b, 1]])
            dots.set_data(p[11:29, 0], p[11:29, 1])
        writer.grab_frame(facecolor=SHEET)
print(OUT)
