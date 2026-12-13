"""Records candidate demo clips: each recorded set played back through the app's coach screen in the simulator."""
import json
import signal
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "data/demo/candidates"
OUT.mkdir(parents=True, exist_ok=True)
APP = "edu.upenn.cis3990.FormCoach.stephen"
UDID = "booted"
# number, set prefix, label, feedback source, reps to show, fixed window (or None)
CANDIDATES = [
    (1, "649F3124", "Squats, front, good form", "rules", 4, None),
    (2, "47D6583C", "Squats, front, natural", "rules", 4, None),
    (3, "B99A4E02", "Squats, front, knees caving in (model feedback)", "model", 4, None),
    (4, "D8666F69", "Squats, side, leaning forward", "rules", 4, (0.0, 18.9)),
    (5, "65658F04", "Squats, front, too shallow", "rules", 4, None),
    (6, "25ABED73", "Squats, side, good form", "rules", 4, None),
    (7, "9CA77F56", "Push-ups, side, good form", "rules", 4, (1.0, 22.0)),
    (8, "30EBA724", "Push-ups, side, hips sagging (model feedback)", "model", 4, None),
    (9, "DA2B2A85", "Push-ups, side, natural", "rules", 4, None),
    (10, "3598B573", "Push-ups, front, on the carpet (counter misses reps)", "rules", 0, (9.0, 18.0)),
    (11, "11872002", "Sit-ups, side, feet lifting", "rules", 4, (0.0, 12.4)),
    (12, "09E832ED", "Sit-ups, front, natural", "rules", 4, (6.5, 17.0)),
]

def window(record, reps_to_show, fixed):
    if fixed:
        return fixed
    reps = record["reps"][:reps_to_show]
    last = record["frames"][-1]["ptsMs"] / 1000
    return max(0.0, reps[0]["startPtsMs"] / 1000 - 1.2), min(last, reps[-1]["endPtsMs"] / 1000 + 2.4)

manifest = []
only = {int(a) for a in sys.argv[1:]}
for number, prefix, label, source, n, fixed in CANDIDATES:
    if only and number not in only:
        continue
    path = next(ROOT.glob(f"data/sets/{prefix}*/{prefix}*.json"))
    record = json.loads(path.read_text())
    start, end = window(record, n, fixed)
    raw = OUT / f"raw-{number:02d}.mp4"
    subprocess.run(["xcrun", "simctl", "terminate", UDID, APP], capture_output=True, check=False)
    time.sleep(0.5)
    recorder = subprocess.Popen(["xcrun", "simctl", "io", UDID, "recordVideo", "--codec=h264", "--force", str(raw)],
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(1.0)
    subprocess.run(["xcrun", "simctl", "launch", UDID, APP, "-sampleScreen", "replay", "-replaySet", str(path),
                    "-replayFrom", f"{start:.2f}", "-replayTo", f"{end:.2f}", "-replaySource", source], capture_output=True, check=True)
    time.sleep(end - start + 2.5)
    recorder.send_signal(signal.SIGINT)
    recorder.wait(timeout=30)
    landscape = record["capture"]["width"] > record["capture"]["height"]
    manifest.append({"number": number, "set": path.parent.name, "label": label, "source": source,
                     "from": round(start, 2), "to": round(end, 2), "landscape": landscape, "raw": raw.name})
    print(number, label, f"{start:.1f}-{end:.1f}s", "landscape" if landscape else "portrait", flush=True)

existing = OUT / "manifest.json"
old = {m["number"]: m for m in json.loads(existing.read_text())} if existing.exists() else {}
old.update({m["number"]: m for m in manifest})
existing.write_text(json.dumps(sorted(old.values(), key=lambda m: m["number"]), indent=1))
