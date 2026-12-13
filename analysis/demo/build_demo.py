"""Builds the FormCoach demo video, 1920x1080 at 30 fps.

Each script line gets its visuals and its voiceover. Without recorded lines it uses macOS `say` as a placeholder voice.
With `--voice DIR [DIR ...]`, line N uses DIR/lineNN.wav from the last folder that has it, so one speaker's takes can
replace another's line by line. A line no folder has is left silent, its visuals at their minimum length.

Usage: analysis/.venv/bin/python analysis/demo/build_demo.py [--voice DIR [DIR ...]] [--out data/demo/FormCoach-demo.mp4]
"""
import argparse
import json
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
DEMO = ROOT / "data/demo"
BUILD = DEMO / "build"
CANDIDATES = DEMO / "candidates"
SCREENS = DEMO / "screens"
FONT = Path.home() / "Library/Fonts/LinLibertine_R_G.ttf"
FONT_BOLD = Path.home() / "Library/Fonts/LinLibertine_RB_G.ttf"
W, H, FPS = 1920, 1080, 30
BG = (20, 31, 56)          # Theme.sheet
NAVY = (27, 42, 74)
TEAL = (42, 157, 143)
CORAL = (231, 111, 81)
MUTED = (190, 200, 220)
LAUNCH_SKIP = 1.4          # seconds of app launch at the start of each simulator recording
REPLAY_NOTE = "Recorded set, played back through the app"

LINES = [
    "Most people who work out alone never find out their form is off. FormCoach is an iPhone app that watches your squats, push-ups, and sit-ups, counts every rep, and tells you what to fix.",
    "You prop the phone up, pick the exercise and where the phone sits, and it shows you where to stand. Everything runs on the phone. There's no account, no network, and no video leaves it.",
    "About twenty times a second, MediaPipe finds thirty-three points on your body, and a small state machine turns their movement into reps.",
    "When a rep goes wrong, it tells you about a tenth of a second after the rep ends. Here I lean too far forward, and it tells me to keep my chest up.",
    "Some mistakes only show from the side, like sagging hips or feet that come up in a sit-up. So the phone can go beside you, too.",
    "After each set, you get a summary: your reps, what went wrong, and one tip for next time.",
    "Every rep is judged two ways: by hand-written rules, and by a small neural network running in Core ML. The network is forty-three kilobytes and takes about two milliseconds per rep on the phone.",
    "We could only record ourselves, so we built a simulator. It turns our recorded reps into new people with known mistakes, and every model is tested on simulated people it never trained on.",
    "Then we checked it on my real sets. It counted every squat and every side-view push-up correctly.",
    "It also showed us where it breaks. With the phone on the carpet, the carpet hid my hands, and push-up counting from the front fell apart. Where the phone sits matters as much as the model.",
    "Then we tested the finished app once on my sets, which nothing had been tuned on. It found all fifty-three of my reps, but it counted ten extra, mostly while I sat down and got up for sit-ups. And the model that also trained on real reps could tell my lifted heels from flat ones, so that's the one the app now ships.",
    "The full results are in our report. Thanks for watching.",
]

# Visuals per line. The last visual of a line stretches to fill the line, for at least its seconds if it has them
# (2 s otherwise); the others keep their seconds.
PLAN = [
    [("card", "title", 3.5), ("wide", 7, "Counts every rep and tells you what to fix")],
    [("phones", ["coach", "guide"], "Pick the exercise and the view. It shows where to put the phone.")],
    [("wide", 7, "MediaPipe finds 33 body points, about 22 times a second")],
    [("phone", 4, "A spoken cue about 70 ms after each rep")],
    [("wide", 11, "Some mistakes need a side view")],
    [("phones", ["recap-lean"], "A summary after every set, with one tip")],
    [("phone", 4, "Rules and a 43 KB Core ML network judge every rep", 6.0),
     ("phones", ["recap-valgus"], "Here the rules saw good form. The model saw knees caving in.")],
    [("full", "sim", 5.0), ("card", "placement")],
    [("card", "results")],
    [("full", "carpet", 11.0), ("card", "fixed", 4.5)],
    [("card", "t02", 7.0)],
    [("card", "closing")],
]


def font(size, bold=False):
    return ImageFont.truetype(str(FONT_BOLD if bold else FONT), size)


def wrap(draw, text, fnt, width):
    words, lines, line = text.split(), [], ""
    for word in words:
        trial = (line + " " + word).strip()
        if draw.textlength(trial, font=fnt) <= width:
            line = trial
        else:
            lines.append(line)
            line = word
    return lines + [line]


def caption_background(text, box, note=True, align="left"):
    """A navy frame with the caption inside `box` (x, y, width), and the replay note at the bottom."""
    image = Image.new("RGB", (W, H), BG)
    draw = ImageDraw.Draw(image)
    x, y, width = box
    fnt = font(58)
    for i, line in enumerate(wrap(draw, text, fnt, width)):
        lx = x if align == "left" else x + (width - draw.textlength(line, font=fnt)) / 2
        draw.text((lx, y + i * 74), line, font=fnt, fill="white")
    draw.rectangle([x, y - 34, x + 90, y - 28], fill=TEAL) if align == "left" else None
    if note:
        draw.text((W - 40, H - 34), REPLAY_NOTE, font=font(26), fill=MUTED, anchor="rs")
    return image


def card(name):
    image = Image.new("RGB", (W, H), BG)
    draw = ImageDraw.Draw(image)
    if name in ("title", "closing"):
        icon = ROOT / "FormCoach/FormCoach/Assets.xcassets/AppIcon.appiconset"
        icon_png = next(icon.glob("*.png"), None)
        top = 250
        if icon_png:
            ic = Image.open(icon_png).convert("RGBA").resize((220, 220))
            mask = Image.new("L", ic.size, 0)
            ImageDraw.Draw(mask).rounded_rectangle([0, 0, 219, 219], radius=50, fill=255)
            image.paste(ic, ((W - 220) // 2, top - 40), mask)
            top += 230
        draw.text((W / 2, top + 40), "FormCoach", font=font(120, bold=True), fill="white", anchor="mm")
        sub = "On-device form feedback for squats, push-ups, and sit-ups" if name == "title" else "The full results are in our report"
        draw.text((W / 2, top + 140), sub, font=font(50), fill=MUTED, anchor="mm")
        draw.text((W / 2, top + 250), "Stephen Schmidt · Andrew Chelimo", font=font(44), fill="white", anchor="mm")
        draw.text((W / 2, top + 310), "CIS 3990: Mobile and IoT Computing · Fall 2026 · University of Pennsylvania", font=font(34), fill=MUTED, anchor="mm")
    elif name == "results":
        draw.text((160, 150), "First test on my real sets, December 12", font=font(70, bold=True), fill="white")
        draw.text((160, 245), "Reps the counter got right, checked by hand against the video", font=font(40), fill=MUTED)
        rows = [("Squats, front and side", "61 of 61", TEAL), ("Push-ups, side", "26 of 26", TEAL),
                ("Push-ups, front (phone on the carpet)", "9 of 21", CORAL), ("Sit-ups, front and side", "39 of 44, 7 extra", (233, 196, 106))]
        for i, (label, value, color) in enumerate(rows):
            y = 380 + i * 135
            draw.rounded_rectangle([160, y, 1760, y + 105], radius=22, fill=NAVY)
            draw.rectangle([160, y, 172, y + 105], fill=color)
            draw.text((210, y + 52), label, font=font(52), fill="white", anchor="lm")
            draw.text((1720, y + 52), value, font=font(56, bold=True), fill=color, anchor="rm")
    elif name == "fixed":
        draw.text((160, 150), "Fixed after that test", font=font(70, bold=True), fill="white")
        draw.text((160, 245), "Same sets, counted again by the fixed app", font=font(40), fill=MUTED)
        rows = [("Push-ups, front: follow the elbows, which stay in view", "21 of 21", TEAL),
                ("Sit-ups: skip lying down and getting up", "44 of 44", TEAL),
                ("Every rep on my December 12 sets", "152 of 152", TEAL)]
        for i, (label, value, color) in enumerate(rows):
            y = 380 + i * 135
            draw.rounded_rectangle([160, y, 1760, y + 105], radius=22, fill=NAVY)
            draw.rectangle([160, y, 172, y + 105], fill=color)
            draw.text((210, y + 52), label, font=font(48), fill="white", anchor="lm")
            draw.text((1720, y + 52), value, font=font(56, bold=True), fill=color, anchor="rm")
        draw.text((160, 800), "4 extra reps, from getting into position. Tuned on these sets, so the real test is someone new.",
                  font=font(34), fill=MUTED)
    elif name == "t02":
        draw.text((160, 150), "Held-out test: a second person", font=font(70, bold=True), fill="white")
        draw.text((160, 245), "Recorded after every fix, with nothing tuned on it. A different iPhone and a smaller pose model.",
                  font=font(40), fill=MUTED)
        rows = [("Reps found", "53 of 53", TEAL),
                ("Extra reps, from getting into and out of position", "10", (233, 196, 106)),
                ("Lifted heels caught, model also trained on real reps", "5 of 8", TEAL),
                ("Flat heels wrongly flagged, same model", "0 of 8", TEAL)]
        for i, (label, value, color) in enumerate(rows):
            y = 380 + i * 135
            draw.rounded_rectangle([160, y, 1760, y + 105], radius=22, fill=NAVY)
            draw.rectangle([160, y, 172, y + 105], fill=color)
            draw.text((210, y + 52), label, font=font(48), fill="white", anchor="lm")
            draw.text((1720, y + 52), value, font=font(56, bold=True), fill=color, anchor="rm")
        draw.text((160, 935), "The simulation-only model flagged 8 of 8 flat heels. Both still flag every correct front push-up for elbow flare.",
                  font=font(34), fill=MUTED)
    elif name == "placement":
        chart = Image.open(BUILD / "placement.png").convert("RGB")
        scale = min(1640 / chart.width, 740 / chart.height)
        chart = chart.resize((int(chart.width * scale), int(chart.height * scale)), Image.LANCZOS)
        panel = Image.new("RGB", (chart.width + 60, chart.height + 60), "white")
        panel.paste(chart, (30, 30))
        image.paste(panel, ((W - panel.width) // 2, 190))
        draw.text((W / 2, 120), "Simulated people, camera turned from where it should be", font=font(56), fill="white", anchor="mm")
        draw.text((W - 40, H - 34), "Every simulated number is a best case", font=font(26), fill=MUTED, anchor="rs")
    path = BUILD / f"card-{name}.png"
    image.save(path)
    return path


def encode(args, out):
    subprocess.run(["ffmpeg", "-v", "error", "-y", *args, "-r", str(FPS), "-c:v", "libx264", "-crf", "18", "-preset", "medium",
                    "-pix_fmt", "yuv420p", "-an", str(out)], check=True)


def manifest():
    return {m["number"]: m for m in json.loads((CANDIDATES / "manifest.json").read_text())}


def render_visual(visual, seconds, out, offsets):
    kind = visual[0]
    fade = f"fade=t=in:st=0:d=0.25:color=0x141F38,fade=t=out:st={seconds - 0.25:.3f}:d=0.25:color=0x141F38"
    if kind == "card":
        encode(["-loop", "1", "-t", f"{seconds:.3f}", "-i", str(card(visual[1])), "-vf", fade], out)
    elif kind == "full":
        encode(["-i", str(BUILD / f"{visual[1]}.mp4"), "-vf", f"tpad=stop_mode=clone:stop_duration=30,trim=0:{seconds:.3f},{fade}"], out)
    elif kind == "phones":
        names, text = visual[1], visual[2]
        n = len(names)
        bg = caption_background(text, (220 + n * 500, 420, W - (220 + n * 500) - 100), note=False)
        for i, name in enumerate(names):
            shot = Image.open(SCREENS / f"{name}.png").convert("RGB")
            shot = shot.resize((int(shot.width * 960 / shot.height), 960), Image.LANCZOS)
            mask = Image.new("L", shot.size, 0)
            ImageDraw.Draw(mask).rounded_rectangle([0, 0, shot.width - 1, shot.height - 1], radius=48, fill=255)
            bg.paste(shot, (160 + i * 500, 60), mask)
        path = BUILD / f"bg-{out.stem}.png"
        bg.save(path)
        encode(["-loop", "1", "-t", f"{seconds:.3f}", "-i", str(path), "-vf", fade], out)
    elif kind in ("phone", "wide"):
        clip = manifest()[visual[1]]
        start = clip.get("skip", LAUNCH_SKIP) + offsets.get(visual[1], 0.0)
        offsets[visual[1]] = offsets.get(visual[1], 0.0) + seconds
        if kind == "phone":
            bg = caption_background(visual[2], (820, 430, 960))
            scale, pos = "scale=-2:980", "overlay=300:50"
            src = "[1:v]"
        else:
            bg = caption_background(visual[2], (210, 880, 1500), align="left")
            scale, pos = "transpose=2,scale=1500:-2", "overlay=210:70"
            src = "[1:v]"
        path = BUILD / f"bg-{out.stem}.png"
        bg.save(path)
        encode(["-loop", "1", "-t", f"{seconds:.3f}", "-i", str(path), "-ss", f"{start:.3f}", "-i", str(CANDIDATES / clip["raw"]),
                "-filter_complex", f"{src}{scale},fps={FPS},tpad=stop_mode=clone:stop_duration=30[c];[0:v][c]{pos}:shortest=1,{fade}"],
               out)


def duration(path):
    result = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(path)],
                            capture_output=True, text=True, check=True)
    return float(result.stdout.strip())


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--voice", type=Path, nargs="+")
    parser.add_argument("--out", type=Path, default=DEMO / "FormCoach-demo-draft.mp4")
    arguments = parser.parse_args()
    BUILD.mkdir(parents=True, exist_ok=True)

    lead, tail = 0.35, 0.55
    pieces, audio = [], []
    offsets = {}
    for number, (text, visuals) in enumerate(zip(LINES, PLAN), start=1):
        wav = BUILD / f"vo{number:02d}.wav"
        if arguments.voice:
            takes = [d / f"line{number:02d}.wav" for d in arguments.voice if (d / f"line{number:02d}.wav").exists()]
            if takes:
                subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(takes[-1]), "-af", "afftdn=nr=12:nf=-50", "-ar", "48000",
                                "-ac", "1", str(wav)], check=True)
                print(f"line {number}: {takes[-1].parent.name}", flush=True)
            else:
                subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "anullsrc=r=48000:cl=mono", "-t", "0.1",
                                str(wav)], check=True)
                print(f"line {number}: no take, silent", flush=True)
        else:
            aiff = BUILD / f"vo{number:02d}.aiff"
            subprocess.run(["say", "-v", "Samantha", "-r", "175", "-o", str(aiff), text], check=True)
            subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(aiff), "-ar", "48000", "-ac", "1", str(wav)], check=True)
        last_min = visuals[-1][-1] if isinstance(visuals[-1][-1], float) else 2.0
        total = max(lead + duration(wav) + tail, sum(v[-1] for v in visuals[:-1] if isinstance(v[-1], float)) + last_min)
        fixed = [v[-1] if isinstance(v[-1], float) else None for v in visuals]
        fixed[-1] = None
        last = total - sum(f for f in fixed if f)
        for k, visual in enumerate(visuals):
            seconds = fixed[k] if fixed[k] else last
            if isinstance(visual[-1], float):
                visual = visual[:-1]
            out = BUILD / f"seg{number:02d}{chr(97 + k)}.mp4"
            render_visual(visual, seconds, out, offsets)
            pieces.append(out)
        padded = BUILD / f"line{number:02d}.wav"
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(wav), "-af",
                        f"adelay={int(lead * 1000)},apad,atrim=0:{total:.3f}", "-ar", "48000", "-ac", "1", str(padded)], check=True)
        audio.append(padded)
        print(f"line {number}: {total:.1f}s", flush=True)

    (BUILD / "video.txt").write_text("".join(f"file '{p}'\n" for p in pieces))
    (BUILD / "audio.txt").write_text("".join(f"file '{p}'\n" for p in audio))
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", str(BUILD / "video.txt"), "-c", "copy",
                    str(BUILD / "video.mp4")], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", str(BUILD / "audio.txt"),
                    str(BUILD / "voice.wav")], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(BUILD / "video.mp4"), "-i", str(BUILD / "voice.wav"),
                    "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-af", "loudnorm=I=-16:TP=-1.5:LRA=11",
                    "-shortest", "-movflags", "+faststart", str(arguments.out)], check=True)
    print(arguments.out, f"{duration(arguments.out):.1f}s")


if __name__ == "__main__":
    main()
