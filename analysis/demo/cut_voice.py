"""Cuts a voiceover recording into the demo script's lines, keeping the last good take of each.

Transcribes locally with whisper.cpp (nothing leaves the Mac), finds the pauses, and matches each stretch of speech to a
script line. Writes OUT/lineNN.wav for each script line it finds, and OUT/report.txt.

Usage: analysis/.venv/bin/python analysis/demo/cut_voice.py OUT recording1.m4a [recording2.m4a ...]
"""
import difflib
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from build_demo import LINES

MODEL = Path.home() / ".cache/whisper-cpp/ggml-small.en.bin"
NUMBERS = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]


def words_of(text):
    text = text.lower().replace("-", " ")
    return re.findall(r"[a-z0-9']+", text)


def run(args):
    return subprocess.run(args, capture_output=True, text=True, check=True)


def speech_regions(wav, total):
    """Stretches of speech between pauses of at least 0.6 s."""
    out = subprocess.run(["ffmpeg", "-i", str(wav), "-af", "silencedetect=noise=-38dB:d=0.6", "-f", "null", "-"],
                         capture_output=True, text=True, check=True).stderr
    starts = [float(x) for x in re.findall(r"silence_start: ([\d.]+)", out)]
    ends = [float(x) for x in re.findall(r"silence_end: ([\d.]+)", out)]
    regions, cursor = [], 0.0
    for s, e in zip(starts, ends + [total] * (len(starts) - len(ends))):
        if s - cursor > 0.15:
            regions.append([cursor, s])
        cursor = e
    if total - cursor > 0.15:
        regions.append([cursor, total])
    return regions


def transcribe(wav, region, scratch):
    """The words in one stretch of speech, transcribed on their own so the cut points come from the pauses."""
    chunk = scratch / "chunk.wav"
    run(["ffmpeg", "-y", "-ss", f"{max(0.0, region[0] - 0.1):.3f}", "-to", f"{region[1] + 0.1:.3f}", "-i", str(wav), str(chunk)])
    run(["whisper-cli", "-m", str(MODEL), "-f", str(chunk), "-nt", "-np", "-otxt", "-of", str(scratch / "chunk")])
    return " ".join((scratch / "chunk.txt").read_text().split())


def strip_line_number(tokens):
    """Drops a spoken "line three" or "three." at the start of a take."""
    if tokens and tokens[0] == "line":
        tokens = tokens[1:]
    if tokens and (tokens[0] in NUMBERS or tokens[0].isdigit()):
        tokens = tokens[1:]
    return tokens


def score(tokens, line):
    return difflib.SequenceMatcher(None, tokens, words_of(line), autojunk=False).ratio()


def main():
    out = Path(sys.argv[1])
    sources = [Path(p) for p in sys.argv[2:]]
    out.mkdir(parents=True, exist_ok=True)
    full, wav = out / "all48k.wav", out / "all16k.wav"
    inputs = [arg for p in sources for arg in ("-i", str(p))]
    run(["ffmpeg", "-y", *inputs, "-filter_complex", f"concat=n={len(sources)}:v=0:a=1", "-ar", "48000", "-ac", "1", str(full)])
    run(["ffmpeg", "-y", "-i", str(full), "-ar", "16000", str(wav)])
    total = float(run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(wav)]).stdout)
    regions = speech_regions(wav, total)
    for region in regions:
        region.append(transcribe(wav, region, out))
    (out / "regions.txt").write_text("".join(f"{r[0]:8.2f} {r[1]:8.2f}  {r[2]}\n" for r in regions))

    # Every run of up to five consecutive regions is a candidate take; score it against each line.
    candidates = []
    for i in range(len(regions)):
        for j in range(i, min(i + 5, len(regions))):
            tokens = strip_line_number(words_of(" ".join(r[2] for r in regions[i:j + 1])))
            if not tokens:
                continue
            for number, line in enumerate(LINES, start=1):
                candidates.append((score(tokens, line), number, i, j))

    report = []
    for number, line in enumerate(LINES, start=1):
        mine = [c for c in candidates if c[1] == number]
        best = max((c[0] for c in mine), default=0)
        if best < 0.55:
            report.append(f"line {number:2d}: NOT FOUND (best match {best:.2f})")
            continue
        # The last take that reads the line about as well as the best one.
        good = [c for c in mine if c[0] >= best - 0.08]
        latest = max(c[2] for c in good)
        take = max((c for c in good if c[2] == latest), key=lambda c: c[0])
        _, _, i, j = take
        text = " ".join(r[2] for r in regions[i:j + 1])
        lead = words_of(text)[:1]
        flag = "  CHECK: starts with the spoken line number" if lead and (lead[0] in ("line", *NUMBERS) or lead[0].isdigit()) else ""
        start, end = max(0.0, regions[i][0] - 0.08), regions[j][1] + 0.2
        run(["ffmpeg", "-y", "-ss", f"{start:.3f}", "-to", f"{end:.3f}", "-i", str(full),
             "-af", "highpass=f=70,afade=t=in:d=0.03,areverse,afade=t=in:d=0.08,areverse", "-ar", "48000", "-ac", "1",
             str(out / f"line{number:02d}.wav")])
        report.append(f"line {number:2d}: {start:7.2f}-{end:7.2f}s  match {take[0]:.2f}  {text}{flag}")
    (out / "report.txt").write_text("\n".join(report) + "\n")
    print("\n".join(report))


if __name__ == "__main__":
    main()
