"""Figure for the report: simulated rep counting against how far the camera is turned from its intended angle.

Reads the `rep_counts_placement` rows `sim_results.py` writes to results.json. Accuracy is one minus the summed
absolute count error over the true reps, so extra reps count against it like missed ones.

Usage: .venv/bin/python plot_placement.py ../data/results/sim-v3-results/results.json ../docs/report/figures/placement.svg
                                          [--exercises squat pushup]
"""

import argparse
import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib import font_manager

VIEWS = {  # colour and marker per camera view; checked with the dataviz palette validator (light surface)
    "front": {"color": "#2A9D8F", "marker": "o", "label": "Front view"},
    "side": {"color": "#1b64be", "marker": "s", "label": "Side view"},
}
TITLES = {"squat": "Squat", "pushup": "Push-up", "situp": "Sit-up"}
TEXT, SECONDARY, GRID = "#191919", "#666666", "#e3e3e3"
TARGET = 95


def setup_font() -> None:
    for path in font_manager.findSystemFonts():
        if "LinLibertine_R_G" in path or "LinLibertine_RB_G" in path:
            font_manager.fontManager.addfont(path)
    names = {f.name for f in font_manager.fontManager.ttflist}
    plt.rcParams["font.family"] = "Linux Libertine G" if "Linux Libertine G" in names else "serif"
    plt.rcParams["svg.fonttype"] = "path"  # text as outlines, so the figure needs no font to show


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("results", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--exercises", nargs="+", default=["squat", "pushup"])
    parser.add_argument("--preview", type=Path, help="also write a PNG here, to look at")
    arguments = parser.parse_args()

    rows = json.loads(arguments.results.read_text())["rep_counts_placement"]
    setup_font()
    plt.rcParams.update({"font.size": 9, "axes.edgecolor": GRID, "axes.labelcolor": TEXT,
                         "xtick.color": SECONDARY, "ytick.color": SECONDARY, "text.color": TEXT})

    exercises = arguments.exercises
    figure, axes = plt.subplots(1, len(exercises), figsize=(2.3 * len(exercises), 2.3), sharey=True,
                                 layout="constrained")
    axes = [axes] if len(exercises) == 1 else list(axes)
    lowest = 100.0
    for axis, exercise in zip(axes, exercises):
        ends = []
        for view, style in VIEWS.items():
            points = sorted((int(r["yawOffset"]), 100 * r["accuracy"]) for r in rows
                            if r["exercise"] == exercise and r["view"] == view)
            if not points:
                continue
            xs, ys = zip(*points)
            lowest = min(lowest, *ys)
            axis.plot(xs, ys, color=style["color"], linewidth=1.6, marker=style["marker"], markersize=5,
                      markeredgecolor="white", markeredgewidth=0.8, label=style["label"], zorder=3, clip_on=False)
            ends.append(ys[-1])
        # Label only the 45-degree end of each line, nudged apart when they would overlap.
        ends.sort()
        places = list(ends)
        if len(ends) == 2 and ends[1] - ends[0] < 7:
            middle = (ends[0] + ends[1]) / 2
            places = [middle - 3.5, middle + 3.5]
        for value, y in zip(ends, places):
            axis.annotate(f"{value:.0f}%", (45, y), xytext=(6, 0), textcoords="offset points",
                          va="center", ha="left", fontsize=8, color=TEXT, annotation_clip=False)
        axis.axhline(TARGET, color=SECONDARY, linewidth=0.8, linestyle=(0, (3, 3)), zorder=1)
        axis.set_title(TITLES.get(exercise, exercise), fontsize=10, color=TEXT, loc="left", pad=4)
        axis.set_xticks([0, 15, 30, 45], ["0°", "15°", "30°", "45°"])
        axis.set_xlim(-3, 45)
        axis.grid(axis="y", color=GRID, linewidth=0.6, zorder=0)
        axis.tick_params(length=0, pad=3)
        for side in ("top", "right", "left"):
            axis.spines[side].set_visible(False)
    floor = max(0, 10 * int((lowest - 5) // 10))
    axes[0].set_ylim(floor, 101)
    axes[0].set_ylabel("Simulated reps counted correctly (%)", fontsize=8.5, color=SECONDARY)
    axes[-1].annotate("95% target", (45, TARGET), xytext=(0, 3), textcoords="offset points",
                      fontsize=7.5, color=SECONDARY, va="bottom", ha="right")
    figure.supxlabel("Camera turned from its intended angle", fontsize=8.5, color=SECONDARY)
    handles, labels = axes[0].get_legend_handles_labels()
    figure.legend(handles, labels, loc="outside upper right", ncol=2, frameon=False, fontsize=8.5, handlelength=1.8)
    figure.get_layout_engine().set(w_pad=0.05, wspace=0.08)
    arguments.out.parent.mkdir(parents=True, exist_ok=True)
    figure.savefig(arguments.out, bbox_inches="tight", pad_inches=0.02)
    if arguments.preview:
        figure.savefig(arguments.preview, dpi=200, bbox_inches="tight", pad_inches=0.02)
    print(f"wrote {arguments.out}")


if __name__ == "__main__":
    main()
