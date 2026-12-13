# Demo Video

**Built December 12, 2026; rebuilt that night with the T02 card. Lines split between us on December 13.** 108 seconds, 1080p.

No new filming was needed. The video uses T01's December 12 sets, played back through the app's real coach screen in the iOS Simulator. Each clip shows:

- the set's own video and skeleton;
- the rep count and cues the phone produced live, at the moments it produced them.

Every clip is captioned "Recorded set, played back through the app." T01 reads lines 1 to 6, 9, and 10; T02 reads lines 7, 8, 11, and 12 (4 of 12 lines, about 40% of the words). T01 recorded all of lines 1 to 10 and 12 first, so until T02's takes arrive, T01's takes of 7, 8, and 12 play, and line 11's card plays without a voice.

The video shows a team member exercising. The file stays in the team's restricted Drive folder and `data/demo/`, never in git or `docs/`. It goes into the Gradescope zip and is deleted by December 31.

## How it's made

The DEBUG-only replay screen lives in [`ReplayScreen.swift`](../FormCoach/FormCoach/UI/ReplayScreen.swift). Launch a Debug build in the Simulator with:

```
-sampleScreen replay -replaySet <path>/<setId>.json [-replayFrom 3 -replayTo 12 -replaySource model]
```

`-sampleScreen recap` with the same `-replaySet` shows that set's end-of-set summary.

The scripts are in [`analysis/demo/`](../analysis/demo). Their outputs go to `data/demo/`.

| Script | What it does |
|---|---|
| `record_candidates.py` | Records the candidate clips from the booted Simulator. |
| `sim_skeletons.py` | Animates six simulated people as skeletons only. |
| `carpet_skeleton.py` | Line 10's first visual: the front push-up set on the carpet as a skeleton, with the count the phone made live against the hand count. |
| `cut_voice.py` | Cuts a voice memo into the script's lines, keeping the last good take of each. It transcribes locally with whisper.cpp (`brew install whisper-cpp`, model `ggml-small.en.bin` in `~/.cache/whisper-cpp/`). |
| `build_demo.py` | Holds the script (`LINES`) and the visuals for each line (`PLAN`), and assembles the video. Run it with `--voice <dir> [<dir> ...]` for recorded lines: each line uses the last folder that has its take, and a line no folder has plays silent. Without `--voice`, macOS `say` stands in. |

Clips used: 4 (side squats, forward lean), 7 (side push-ups), and 11 (side sit-ups, feet lifting). T01 chose them.

Lines 9 and 10 describe the first test on T01's December 12 sets, before the fixes in [`fixes-on-t01.md`](fixes-on-t01.md). The cards on screen match: line 9's card is titled "First test", and line 10 ends on a "Fixed after that test" card with the recounts (front push-ups 21 of 21, all 152 reps), noting that the fixes were tuned on those same sets. That card was added on the night of December 12 without re-recording the voice.

Line 11 reports the held-out test on T02's sets ([`t02-results.md`](t02-results.md)). Its card shows reps found (53 of 53), the 10 extra reps, and candidate B's heel-lift result (5 of 8 caught, 0 of 8 flat heels flagged), with the simulation-only model's 8 of 8 false alarms and the flare false alarms in the footnote.

Takes live in one folder per speaker under `data/demo/voice/`: `t01/` holds T01's (the closing take moved from line 11 to line 12 when the T02 line was added), and `t02/` is for T02's. To add T02's takes and rebuild:

```
analysis/.venv/bin/python analysis/demo/cut_voice.py data/demo/voice/t02 <recording>.m4a
analysis/.venv/bin/python analysis/demo/build_demo.py --voice data/demo/voice/t01 data/demo/voice/t02 --out data/demo/FormCoach-demo.mp4
```

Check `data/demo/voice/t02/report.txt`: only lines 7, 8, 11, and 12 should be found, and the rest show as NOT FOUND. Because `t02` comes last after `--voice`, T02's take of a line replaces T01's.

## Script

1. Most people who work out alone never find out their form is off. FormCoach is an iPhone app that watches your squats, push-ups, and sit-ups, counts every rep, and tells you what to fix.
2. You prop the phone up, pick the exercise and where the phone sits, and it shows you where to stand. Everything runs on the phone. There's no account, no network, and no video leaves it.
3. About twenty times a second, MediaPipe finds thirty-three points on your body, and a small state machine turns their movement into reps.
4. When a rep goes wrong, it tells you about a tenth of a second after the rep ends. Here I lean too far forward, and it tells me to keep my chest up.
5. Some mistakes only show from the side, like sagging hips or feet that come up in a sit-up. So the phone can go beside you, too.
6. After each set, you get a summary: your reps, what went wrong, and one tip for next time.
7. *(T02)* Every rep is judged two ways: by hand-written rules, and by a small neural network running in Core ML. The network is forty-three kilobytes and takes about two milliseconds per rep on the phone.
8. *(T02)* We could only record ourselves, so we built a simulator. It turns our recorded reps into new people with known mistakes, and every model is tested on simulated people it never trained on.
9. Then we checked it on my real sets. It counted every squat and every side-view push-up correctly.
10. It also showed us where it breaks. With the phone on the carpet, the carpet hid my hands, and push-up counting from the front fell apart. Where the phone sits matters as much as the model.
11. *(T02)* Then we tested the finished app once on my sets, which nothing had been tuned on. It found all fifty-three of my reps, but it counted ten extra, mostly while I sat down and got up for sit-ups. And the model that also trained on real reps could tell my lifted heels from flat ones, so that's the one the app now ships.
12. *(T02)* The full results are in our report. Thanks for watching.
