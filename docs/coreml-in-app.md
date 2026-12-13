# Core ML in the App

**Date:** December 11, 2026. **Measured on:** branch `feature/coreml-in-app`, a MacBook Pro (Apple M6, macOS 27.2.1) and the iPhone 17 simulator (iOS 27.2). Not yet run on a phone.

The trained form classifier now runs in the app next to the rules. Both judge every rep and both are saved. A setting picks which one drives the feedback on screen and the spoken cue. The rules stay the default.

## What runs where

When the rep counter finishes a rep, the pipeline runs two checks on its queue:

- **Rules:** `FormRules.assess` on the smoothed poses, as before.
- **Model:** `FormClassifier.assess` on the raw poses. Training used the raw landmarks saved in set files, not the One Euro output, so the pipeline keeps a buffer of raw frames as well, including frames with no pose.

The model step has three parts:

1. **Features** (`RepFeatures` in FormCoachCore, no Core ML). It copies `analysis/dataset.py`: 96 values per frame, gaps filled by frame number, resampled to 32 frames from the rep's start to its end, and the view flag (1 for front, 0 for side) added last.
2. **Prediction** (`BundledClassifiers` in `FormCoach/Classifier/`). The CNN runs with Core ML. Normalization and the sigmoid are built into the model, so it gets raw features and returns probabilities.
3. **Decision.** An error is present when its probability is at least the metadata's threshold, 0.5. The cue is the present error with the highest priority, the same rule the rules use.

The models load once at launch, on a background queue, not the camera's. Each is checked against its metadata (input and output shapes) and against the feature names the Swift code computes, then run once on made-up input to warm up. If anything doesn't match, the log gets a fault (subsystem `edu.upenn.cis3990.FormCoach`, category `classifier`) that names the first bad feature. That exercise then uses the rules, and the settings menu says so.

On the Mac, `formcoach-replay --model` runs the same feature code and Core ML on saved sets, and `analysis/compare_predictions.py` checks the results against Python.

## Model files

| Exercise | Files in `FormCoach/FormCoach/Classifier/Models/` | Trained on | Size |
|---|---|---|---|
| Squat | `FormCoach_squat_cnn_int8.mlpackage`, `FormCoach_squat_cnn.json` | Candidate B: simulator v4 (16 people from T01's November and December 12 reps) plus T01's real labeled reps, 1,672 reps | 43 KB |
| Push-up | `FormCoach_pushup_cnn_int8.mlpackage`, `FormCoach_pushup_cnn.json` | Candidate B, 1,702 reps | 43 KB |
| Sit-up | none | | |

Since the T02 test on December 12, 2026, these are candidate B's models, copied from `data/coreml-simreal-v4` ([`model-candidates.md`](model-candidates.md), [`t02-results.md`](t02-results.md)). On T02, a person neither candidate saw, B's CNN told lifted heels from flat ones and raised fewer than half of candidate A's false alarms on clean reps. It still flags elbow flare on every one of T02's correct front push-ups. That's why Rules stays the default. Before that, the app shipped candidate A (`data/coreml-sim-v3`), and before December 12 the December 7 models from `data/coreml`. Sit-ups have no model, so they always use the rules.

Xcode compiles each `.mlpackage` into the app as a `.mlmodelc`. The app loads it by file name with `MLModel`, not through the class Xcode generates, so a new model is just new files.

## Saved in set files

Two optional fields, so older sets still decode:

- `modelAssessments`: one entry per rep, matched to `reps` by `repIndex`. Each has `model` (the file name), `probabilities` (error ID to probability), `threshold`, and `latencyMs` (features and prediction). Missing when no model ran: sit-ups, a model that failed to load, or sets from before this change.
- `feedbackSource`: `rules` or `model`, the source that drove the cues during the set. It's what a participant heard if `feedbackEnabled` is true.

## Swapping in a retrained model

1. Train and save: `.venv/bin/python train.py <sets> <labels> --save-models <models-dir>`.
2. Export: `.venv/bin/python export_model.py export <models-dir> ../data/coreml --model cnn`.
3. Copy `FormCoach_<exercise>_cnn_int8.mlpackage` and `FormCoach_<exercise>_cnn.json` from `data/coreml` into `FormCoach/FormCoach/Classifier/Models/`, replacing the old files. Keep the names.
4. Run `swift test` in `FormCoach/Packages/FormCoachCore`. One test checks the bundled metadata's feature list against the Swift features.
5. Build, run, and look for `Loaded FormCoach_<exercise>_cnn_int8` in the log.

To bundle another precision or the MLP, change the file names in `BundledClassifiers.files`. To change the features, change `dataset.py` and `RepFeatures.swift` together, bump `FEATURE_VERSION` and `RepFeatures.version`, retrain, and regenerate the test fixture with `analysis/feature_fixture.py`.

## Parity check

**Features, Swift vs. Python** (`RepFeatureTests`, run by `swift test`). The fixture is the first 2 reps of simulated set 23791FC8 (S01, push-up, front, 1280x720), 96 frames. Three frames are broken on purpose: one has no world landmarks, and two put a knee on its hip so the angles there are undefined. A second copy swaps the frame size and uses the side view, to test the pixel scaling and the view flag. Largest difference, over both reps in both copies: **7.6e-6**, on an angle near 100 degrees. That is 7.6e-8 relative, one float32 step. The test fails above 1e-4 relative. When the pixel scaling was broken on purpose, the test failed by 61 degrees.

At first Python parsed the landmarks as doubles while Swift reads floats, and the largest difference was 4.9e-4. Rounding Python's landmarks to float32 moved Python's own features by the same amount, so that gap was input precision, not a mismatch in the code. The fixture now starts both sides from the same float32 values.

**Predictions, app vs. Python.** `formcoach-replay --model` scored each rep with the Swift features and Core ML. `compare_predictions.py` scored the same reps with `dataset.py` and coremltools. Both used the int8 CNNs.

| Sets | Reps | Largest probability difference | Present or absent calls that differ |
|---|---|---|---|
| Simulated, `data/sim/sets` (384 sets) | 2,275 | 1.2e-4 | 0 |
| Team's real sets, `data/sets` (11 sets) | 50 | 2.4e-4 | 0 |

## Speed

- **Per rep, on the Mac:** features and prediction took a median of 0.38 ms, and 0.64 ms at most, over the 2,275 simulated reps. The export measured prediction alone at about 0.03 ms, so the features are most of the cost.
- **Loading, on the simulator:** 251 ms for the first model, which includes Core ML's setup, and 53 ms for the second. This happens once at launch.
- **On the phone:** not measured yet. The HUD's "Model" row shows each rep's time, and each saved rep has `latencyMs`. Since December 12 the app opens in coach mode, where the HUD is hidden: turn on **Show metrics** or **Research mode** in settings to see it.

## To check on a real phone

- The log shows `Loaded FormCoach_squat_cnn_int8` and `Loaded FormCoach_pushup_cnn_int8` at launch, with no faults.
- With "Feedback from" set to Model, the feedback bubble says "Model" under the cue, and the HUD's "Model" row shows a time after each rep.
- Pose frame rate doesn't drop. Core ML picks the compute unit itself, and MediaPipe uses the GPU.
- A saved set has `modelAssessments` with one entry per rep, and `feedbackSource`.
- For sit-ups, choosing Model shows "There's no sit-up model, so the rules give feedback."

## Reproduce

```
cd FormCoach/Packages/FormCoachCore
swift test
swift build -c release --product formcoach-replay
.build/release/formcoach-replay ../../../data/sim/sets --out /tmp/replay-sim --model ../../../data/coreml
cd ../../../analysis
.venv/bin/python feature_fixture.py ../data/sim/sets/23791FC8-2327-506D-099E-7A4DF95DC19D/23791FC8-2327-506D-099E-7A4DF95DC19D.json
.venv/bin/python compare_predictions.py /tmp/replay-sim ../data/coreml
```
