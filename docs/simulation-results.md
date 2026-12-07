# Simulation Results

**Date:** December 7, 2026. **Measured on:** sets simulated from T01's November 10 recordings (iPhone 16 Pro Max, iOS 27.0.1), replayed through the app's code on branch `feature/final-sprint`; models trained on a MacBook Pro (Apple silicon, PyTorch on MPS), seed 0, 300 epochs. Training ran on the Mac rather than the Pavilion because it takes minutes and the Core ML export needs macOS.

## Why simulation

We chose not to go through the IRB process, so no one outside the team has been recorded (see [irb/README.md](irb/README.md)). The planned recording day with both team members didn't happen before the presentation. Instead, simulated people are built on top of our own recorded reps, with form errors put in on purpose so every rep's label is exact.

**Read every model number here as a best case.** Simulated errors are cleaner and more consistent than real ones, all base motion comes from one person, and how well a model sees an error from the "wrong" view depends on the simulator's model of MediaPipe's depth error. The check on real reps at the end is the result that counts.

## Method

- **Base motion** ([`analysis/simulate.py`](../analysis/simulate.py)): 11 side-view squat reps (sets 046FF4B6 reps 0 to 4, 86905151 reps 0 to 5) and 5 side-view push-up reps (984C6ABE). Left out: 86905151 reps 6 and 7, the irregular last reps. Sit-ups aren't simulated: there are only 2 usable real reps.
- **New person:** limb, torso, and shoulder and hip widths rescaled along the skeleton (±10%, height ±12%), tempo 0.75 to 1.3×, mirrored or not, natural lean and knee track.
- **Errors:** depth and range errors replay the real rep cut off at 42 to 60% of its depth; forward lean, knee valgus, heel lift, hip sag and pike, and elbow flare move joints, growing toward the bottom of the rep. Squat knees start on the hip-to-ankle line and feet are held still, because side-view 3D can't measure side-to-side position well.
- **Virtual phone:** front (0°) or side (±90°) with ±6° jitter, 0.5 to 1.1 m high for squats and 0.2 to 0.55 m for push-ups, 1.3 to 2.5 m away, 70° field of view on the long side, portrait for squats, landscape for push-ups.
- **Estimator errors:** smooth (AR(1)) image jitter, 3D depth squashed to 70 to 95% with 2 to 4 cm of extra noise, far-side limbs less visible, and short dropouts.
- **Replay** ([`formcoach-replay`](../FormCoach/Packages/FormCoachCore/Sources/formcoach-replay/main.swift)): each simulated set, saved in the app's `SetRecord` format, runs through the app's own smoothing, rep counter, and rules. Counted reps are matched to the true reps by their bottom time; extra reps are left out of classification.
- **Main set:** 16 simulated people (S01 to S16), each with front and side sets per exercise: 8 correct reps, 5 reps of each error, and 8 natural reps with mixed errors. 384 sets, 2,304 reps; 2,232 matched and used.
- **Placement set:** 6 more people (S21 to S26), never used in training, one natural set of 10 reps per exercise, view, and camera offset of 0, 15, 30, or 45° towards the other view. 96 sets, 960 reps.
- **Models** ([`analysis/train.py`](../analysis/train.py)): an MLP on per-rep summary features and a 1D CNN on 32 resampled frames, one multi-label model per exercise for both views. Each main-set person is tested by models trained on the other 15. "Can't tell" from a rule counts as not flagged.

## Rules vs. trained models, unseen simulated people

Macro-F1 over the 4 errors per exercise:

| Exercise | View | Rules | MLP | CNN |
|---|---|---|---|---|
| squat | front | 0.37 | 0.94 | 0.95 |
| squat | side | 0.42 | 0.93 | 0.92 |
| pushup | front | 0.23 | 0.98 | 0.99 |
| pushup | side | 0.57 | 0.97 | 0.98 |

Per error and view:

| Error | View | Present | Absent | Rules F1 | Rules abstain | MLP F1 | CNN F1 |
|---|---|---|---|---|---|---|---|
| `squat_knee_valgus` | front | 100 | 439 | 0.52 | 0% | 0.98 | 0.99 |
| `squat_knee_valgus` | side | 112 | 464 | 0.00 | 100% | 0.92 | 0.88 |
| `squat_forward_lean` | front | 99 | 440 | 0.00 | 100% | 0.93 | 0.95 |
| `squat_forward_lean` | side | 102 | 474 | 0.69 | 0% | 0.94 | 0.92 |
| `squat_heels_lift` | front | 95 | 444 | 0.00 | 100% | 0.87 | 0.87 |
| `squat_heels_lift` | side | 107 | 469 | 0.00 | 100% | 0.86 | 0.89 |
| `squat_insufficient_depth` | front | 95 | 444 | 0.97 | 0% | 0.97 | 0.97 |
| `squat_insufficient_depth` | side | 109 | 467 | 1.00 | 0% | 1.00 | 0.99 |
| `pushup_hips_sag` | front | 102 | 470 | 0.00 | 100% | 0.99 | 1.00 |
| `pushup_hips_sag` | side | 103 | 442 | 0.95 | 0% | 1.00 | 1.00 |
| `pushup_hips_pike` | front | 97 | 475 | 0.00 | 100% | 1.00 | 0.99 |
| `pushup_hips_pike` | side | 107 | 438 | 0.90 | 0% | 1.00 | 1.00 |
| `pushup_elbow_flare` | front | 115 | 457 | 0.32 | 1% | 0.93 | 0.96 |
| `pushup_elbow_flare` | side | 104 | 441 | 0.00 | 100% | 0.87 | 0.93 |
| `pushup_partial_rom` | front | 106 | 466 | 0.61 | 0% | 1.00 | 1.00 |
| `pushup_partial_rom` | side | 89 | 456 | 0.42 | 0% | 1.00 | 1.00 |

Why the rules score low:

- They abstain on views the taxonomy rates Poor, by design.
- `squat_heels_lift` is switched off (November 10).
- `squat_knee_valgus` from the front flags clean simulated reps too often: the simulated knee-to-ankle width at the bottom varies more (10th to 90th percentile 0.91 to 1.64) than in our real front-view squats (0.96 to 1.16), so this overstates the rule's false alarms.
- `pushup_partial_rom` flags most clean reps. The lockout limit is 155°, and MediaPipe's 3D elbow angle at the top of T01's real, straight-armed push-ups is 152 to 154°. The same rule flagged 2 of the 5 real push-ups. Lowering the limit to about 150° is the likely fix; not changed yet.

## Rep counting

On real sets, replaying the November 10 sets through today's code: squat side 24 of 24, squat front 12 of 12, push-up side 5 of 5 (7 counted live before the November 12 plank-angle fix).

Main simulated set:

| Exercise | View | Sets | True reps | Counted | Accuracy |
|---|---|---|---|---|---|
| pushup | front | 96 | 576 | 586 | 96.9% |
| pushup | side | 96 | 576 | 545 | 94.6% |
| squat | front | 96 | 576 | 568 | 91.0% |
| squat | side | 96 | 576 | 576 | 100.0% |

Placement set, accuracy by how far the camera is turned from square-on:

| Exercise | View | 0° | 15° | 30° | 45° |
|---|---|---|---|---|---|
| squat | front | 97% | 98% | 78% | 48% |
| squat | side | 100% | 100% | 100% | 97% |
| pushup | front | 98% | 95% | 87% | 60% |
| pushup | side | 95% | 97% | 80% | 65% |

Front views fail first, mostly by counting extra reps. Rule and model macro-F1 on the same placement sets:

| Exercise/view | Offset | Rules | MLP | CNN |
|---|---|---|---|---|
| squat front | 0° | 0.41 | 0.86 | 0.86 |
| squat front | 15° | 0.43 | 0.89 | 0.91 |
| squat front | 30° | 0.33 | 0.74 | 0.80 |
| squat front | 45° | 0.34 | 0.78 | 0.79 |
| squat side | 0° | 0.45 | 0.96 | 0.92 |
| squat side | 15° | 0.45 | 0.90 | 0.92 |
| squat side | 30° | 0.44 | 0.83 | 0.88 |
| squat side | 45° | 0.37 | 0.87 | 0.91 |
| pushup front | 0° | 0.37 | 0.92 | 0.96 |
| pushup front | 15° | 0.30 | 0.90 | 0.95 |
| pushup front | 30° | 0.42 | 0.86 | 0.87 |
| pushup front | 45° | 0.35 | 0.84 | 0.85 |
| pushup side | 0° | 0.51 | 0.85 | 0.93 |
| pushup side | 15° | 0.42 | 0.96 | 0.97 |
| pushup side | 30° | 0.54 | 0.94 | 0.93 |
| pushup side | 45° | 0.50 | 0.98 | 0.89 |

## Check on real reps

Models trained only on simulation, run on the real November 10 reps the simulator didn't use. Labels come from each set's intent (a correct set has no errors; a deliberate set has its intended error, and its other errors are unknown), not from per-rep review. Set 86EF8EBE (setup, a second person walking through) is left out as in [m1-rep-segmentation-results.md](m1-rep-segmentation-results.md).

| Error | View | Label | Reps | Rules flagged | Rules abstained | MLP flagged | CNN flagged |
|---|---|---|---|---|---|---|---|
| `squat_forward_lean` | side | present | 6 | 5 | 0 | 4 | 2 |
| `squat_forward_lean` | side | absent | 2 | 1 | 0 | 1 | 1 |
| `squat_heels_lift` | side | absent | 2 | 0 | 2 | 1 | 0 |
| `squat_insufficient_depth` | side | present | 5 | 2 | 0 | 2 | 2 |
| `squat_insufficient_depth` | side | absent | 2 | 2 | 0 | 0 | 0 |
| `squat_knee_valgus` | front | present | 5 | 0 | 0 | 0 | 0 |
| `squat_knee_valgus` | front | absent | 7 | 0 | 0 | 3 | 0 |

- Of the 5 deliberately shallow reps, video review on November 10 found only 2 shallow, which is what all three methods flag.
- The deliberate knee-valgus set doesn't clearly show the error (see the November 10 notes), so no method flagging it says little.
- The 2 "absent" depth reps are 86905151 reps 6 and 7, the irregular last reps; rep 6 bottomed out at 107° of knee bend, so its "absent" label is probably wrong.

On the reps the simulator was built from (the models saw simulated versions of these, so they aren't a test), the MLP flags heel lift on 10 of 11 real squats and the CNN on 4:

Base reps:
| Error | View | Reps (absent) | Rules flagged | Rules abstained | MLP flagged | CNN flagged |
|---|---|---|---|---|---|---|
| `pushup_elbow_flare` | side | 5 | 0 | 5 | 0 | 0 |
| `pushup_hips_pike` | side | 5 | 1 | 0 | 0 | 0 |
| `pushup_hips_sag` | side | 5 | 0 | 0 | 0 | 0 |
| `pushup_partial_rom` | side | 5 | 2 | 0 | 0 | 0 |
| `squat_forward_lean` | side | 11 | 2 | 0 | 0 | 0 |
| `squat_heels_lift` | side | 11 | 0 | 11 | 10 | 4 |
| `squat_insufficient_depth` | side | 11 | 0 | 0 | 0 | 0 |
| `squat_knee_valgus` | side | 11 | 0 | 11 | 0 | 0 |

**Finding:** on real reps the simulation-trained models do no better than the rules, and real foot landmarks are noisier than simulated ones. The next step is real reps from both team members, to fine-tune and to test each person on the other.

## Core ML export

CNN exported with [`analysis/export_model.py`](../analysis/export_model.py) and run with Core ML on the Mac against the placement people at 0° (unseen):

| Exercise | Precision | Size (KB) | Macro-F1 | Decisions changed from PyTorch | Mac ms per rep |
|---|---|---|---|---|---|
| squat | fp32 | 145.2 | 0.896 | 0 of 472 | 0.153 |
| squat | fp16 | 76.6 | 0.896 | 0 of 472 | 0.034 |
| squat | int8 | 43.4 | 0.896 | 0 of 472 | 0.033 |
| pushup | fp32 | 145.2 | 0.955 | 0 of 464 | 0.034 |
| pushup | fp16 | 76.6 | 0.955 | 0 of 464 | 0.033 |
| pushup | int8 | 43.4 | 0.955 | 0 of 464 | 0.032 |

35,284 parameters per exercise. The MLP is 12.9 KB at int8. Not yet run on the phone.

## Reproduce

```
cd FormCoach/Packages/FormCoachCore && swift build -c release --product formcoach-replay && cd -
R=FormCoach/Packages/FormCoachCore/.build/release/formcoach-replay
$R data/sets --out data/replay/sets
cd analysis
.venv/bin/python simulate.py generate ../data/replay/sets ../data/sim --people 16
.venv/bin/python simulate.py generate ../data/replay/sets ../data/sim-placement --people 6 --first 21 --placement --seed 1
../$R ../data/sim/sets && ../$R ../data/sim-placement/sets
.venv/bin/python simulate.py label ../data/sim && .venv/bin/python simulate.py label ../data/sim-placement
.venv/bin/python train.py ../data/sim/sets ../data/sim/labels --labeler sim --out ../data/results/sim-train --save-models ../data/sim/models
.venv/bin/python export_model.py export ../data/sim/models ../data/coreml --model cnn
.venv/bin/python sim_results.py ../data/sim ../data/sim-placement ../data/replay/sets ../data/sim/models --coreml ../data/coreml
```
