# Demo Video

**Built December 12, 2026.** 101 seconds, 1080p.

No new filming was needed. The video uses T01's December 12 sets, played back through the app's real coach screen in the iOS Simulator. Each clip shows:

- the set's own video and skeleton;
- the rep count and cues the phone produced live, at the moments it produced them.

Every clip is captioned "Recorded set, played back through the app." T01 recorded the voiceover.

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
| `build_demo.py` | Holds the script (`LINES`) and the visuals for each line (`PLAN`), and assembles the video. Run it with `--voice <dir>` for recorded lines; without it, macOS `say` stands in. |

Clips used: 4 (side squats, forward lean), 7 (side push-ups), and 11 (side sit-ups, feet lifting). T01 chose them.

Lines 9 and 10 describe the first test on T01's December 12 sets, before the fixes in [`fixes-on-t01.md`](fixes-on-t01.md). The cards on screen match: line 9's card is titled "First test", and line 10 ends on a "Fixed after that test" card with the recounts (front push-ups 21 of 21, all 152 reps), noting that the fixes were tuned on those same sets. That card was added on the night of December 12 without re-recording the voice.

Any line can be re-recorded on its own. Cut the new take into its own folder, copy that `lineNN.wav` over the old one, and rebuild.

## Script

1. Most people who work out alone never find out their form is off. FormCoach is an iPhone app that watches your squats, push-ups, and sit-ups, counts every rep, and tells you what to fix.
2. You prop the phone up, pick the exercise and where the phone sits, and it shows you where to stand. Everything runs on the phone. There's no account, no network, and no video leaves it.
3. About twenty times a second, MediaPipe finds thirty-three points on your body, and a small state machine turns their movement into reps.
4. When a rep goes wrong, it tells you about a tenth of a second after the rep ends. Here I lean too far forward, and it tells me to keep my chest up.
5. Some mistakes only show from the side, like sagging hips or feet that come up in a sit-up. So the phone can go beside you, too.
6. After each set, you get a summary: your reps, what went wrong, and one tip for next time.
7. Every rep is judged two ways: by hand-written rules, and by a small neural network running in Core ML. The network is forty-three kilobytes and takes about two milliseconds per rep on the phone.
8. We could only record ourselves, so we built a simulator. It turns our recorded reps into new people with known mistakes, and every model is tested on simulated people it never trained on.
9. Then we checked it on my real sets. It counted every squat and every side-view push-up correctly.
10. It also showed us where it breaks. With the phone on the carpet, the carpet hid my hands, and push-up counting from the front fell apart. Where the phone sits matters as much as the model.
11. The full results are in our report. Thanks for watching.
