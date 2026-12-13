# Simulation Results

> **Superseded for the final report (December 12, 2026, night):** the report's simulated numbers come from simulator v3, which is version 2's people replayed through the fixed counter and rules. See [`fixes-on-t01.md`](fixes-on-t01.md) and `data/results/sim-v3-results/`. The version 2 numbers below stay as the record.

**Date:** December 7, 2026. **Measured on:** sets simulated from T01's November 10 recordings (iPhone 16 Pro Max, iOS 27.0.1), replayed through the app's code on branch `feature/final-sprint`; models trained on a MacBook Pro (Apple silicon, PyTorch on MPS), seed 0, 300 epochs. Training ran on the Mac rather than the Pavilion because it takes minutes and the Core ML export needs macOS.

## Simulator version 2 (December 11, 2026)

**Measured on:** T01's November 10 sets, replayed (`data/replay/sets`, excluding setup set 86EF8EBE), against simulated sets from [`analysis/simulate.py`](../analysis/simulate.py) version 1 (`data/sim`, the sets behind every number below this section) and version 2 (3 simulated people, 102 sets), compared by [`analysis/sim_fidelity.py`](../analysis/sim_fidelity.py) on a MacBook Pro.

**Version 1's side views weren't side views.** MediaPipe's 3D feet in base set 86905151 pointed about 45° away from the shoulders, and version 1 turned each person by their toes, so about half of the simulated "side" sets filmed people three-quarters on. How far apart the shoulders sit in the image (shoulder spread, 0 side-on, about 0.7 head-on) was 0.38 for simulated side sets against 0.05 for real ones. Every side-view result below this section carries that error.

What changed in version 2:

- **Facing:** people are turned square to their hips and shoulders, not their toes.
- **Base motion from the image:** in a side view the image plane is the plane the exercise moves in, and the near side's image landmarks show the full range of motion. The 3D landmarks squeeze it: real knees read 176 to 180° standing in the image but about 170° in 3D, and a push-up's elbows 170° at the top in the image but 155° in 3D. Version 1 took the 3D landmarks, so no simulated person ever fully straightened their legs. Version 2 takes forward and vertical positions from the near side's image, scaled to metres by the 3D torso length (torso and limb scales agree within 1 to 3%), and copies the near side's limbs onto the far side.
- **Widths from the front:** shoulder (0.29 m), hip, and stance widths come from the person's front-view sets, where they lie in the image plane.
- **Base reps run from standing to standing.** The app's rep counter starts a rep once the movement is under way, about 10° into a squat; reps are extended to the standing pose on each side.
- **Bad base reps are left out.** A base rep must move at least 40°, have no tracking jumps, and end in the pose it started in. November's only sit-up ended with T01 standing up, so it's used as its first half, played forward and back; the set's second "rep" had a 0.27 m tracking jump and is left out.
- **Fitted estimator errors:** image jitter, 3D jitter, and visibility per joint group, near and far side, per exercise and view, fitted to the real sets (`sim_fidelity.py calibrate`, saved in `analysis/sim_noise.json`). The 3D landmarks are squeezed toward the set's average pose by the share of the range MediaPipe keeps: 0.62 for side-view push-ups, 0.84 for sit-ups, 0.88 for side-view squats, and 0.80 for front-view squats. 3D depth is stretched 1.1 to 1.35× instead of squashed: shoulder width read 0.32 to 0.37 m from the side but 0.29 m from the front.
- **More variety:** half of simulated people hold their arms out in front in squats, and half put their hands behind their head in sit-ups (always, in neck-pull sets).
- **Ready for Saturday's data:** with `--labels`, every labeled side-view rep is base motion, and half of the reps meant to show an error are real reps labeled with it. A simulated person's code starts with the real person they're based on (`T02-S04`), so `train.py --sim` can leave out everyone built from the person it tests.

How close the simulated sets are to the real ones. The feature gap is the median, over the 124 rep summary features, of the difference in means divided by the pooled standard deviation. The AUC is a logistic regression telling real reps from simulated ones, tested on sets it didn't train on; 0.5 would mean it can't tell them apart.

| | Squat, side: v1 | Squat, side: v2 | Squat, front: v1 | Squat, front: v2 | Push-up, side: v1 | Push-up, side: v2 |
|---|---|---|---|---|---|---|
| Shoulder spread (real 0.05 side, 0.68 front) | 0.38 | 0.03 | 0.66 | 0.65 | 0.13 | 0.08 |
| Knee image jitter, share of torso (real 0.0018) | 0.0066 | 0.0019 | | | | |
| Far-side knee visibility (real 0.08) | 0.70 | 0.09 | | | | |
| Feature gap, median SD | 0.45 | 0.33 | 0.64 | 0.68 | 0.96 | 0.90 |
| Features more than 1 SD apart | 19% | 13% | 39% | 39% | 48% | 44% |
| Real-vs-simulated AUC | 0.96 | 0.97 | 1.00 | 1.00 | – | – |

**What this says:**

- Noise and visibility now match closely, but they were fitted on these same sets, so that match is in-sample. The test that counts is fitting on T01 and comparing with T02's sets from December 12.
- The AUC stays near 1. With 12 to 24 real reps from one person and 124 features, a classifier can always find some difference, so the AUC can't rank versions; the feature gap can.
- Side-view squats improved most. Their largest remaining gaps are knee width in the 3D landmarks, which MediaPipe overstates from the side, and arm angles.
- The front view didn't improve: its largest gaps are arm angles. In T01's front sets the arms were held out in front; in the side sets they hung down. Simulated people vary, so they match neither.
- Sit-ups can't be checked: the only real sit-up set is the one described above.

**Rep counting on version 2 sets:** 603 of 618 true reps counted and matched, with no extra reps. Squats were 209 of 216 and push-ups 213 of 216; sit-ups, new in version 2, were 181 of 186. These are 3 simulated people from T01 only, and they're replaced after December 12.

## Results on version 2 (December 12, 2026)

**Measured on:** 16 simulated people (T01-S01 to S16, 544 sets, 3,296 true reps) and 6 placement people (T01-S21 to S26, 144 sets, 1,440 reps), all built from T01's November 10 sets with the noise in `analysis/sim_noise.json` (fitted on those sets). Replayed through the app's code at commit `c34766a` (push-up lockout limit 150°) plus the profile fix below. Models trained on a MacBook Pro (MPS), seed 0, 300 epochs; each person is tested by models trained on the other 15. These replace the version 1 numbers in the sections below, which stay as the record of December 7. Sit-ups are left out of the rules-vs-models comparison: their motion comes from one real half-rep, mirrored.

**A bug found on the way.** A missing noise profile fell back to the same exercise's other view, so front-view push-ups (no real ones in November) got side-view visibility, where the far arm is almost never visible. Head-on that doesn't matter, but turned 15° one arm counts as far, drops under the counter's 0.5 visibility cutoff, and whole sets went uncounted: front-view push-ups counted 98%, 50%, 32%, and 43% at 0, 15, 30, and 45°. Now a missing profile takes jitter and visibility from another exercise in the same view, and the 3D range squeeze from the same exercise's other view (`noise_profile` in `simulate.py`). Front-view push-ups then count 98, 95, 90, and 83%. Nothing else changed: the other combinations have their own profiles.

Macro-F1, unseen simulated people. "Judged" scores only the reps the rule gave a verdict on.

| Exercise | View | Rules | Rules, judged | MLP | CNN |
|---|---|---|---|---|---|
| Squat | front | 0.48 | 0.96 | 0.93 | 0.91 |
| Squat | side | 0.43 | 0.85 | 0.96 | 0.94 |
| Push-up | front | 0.07 | 0.14 | 1.00 | 1.00 |
| Push-up | side | 0.71 | 0.95 | 1.00 | 0.99 |

- Where the rules judge, they nearly match the models, except on front-view push-ups.
- `pushup_elbow_flare` from the front judged all 111 simulated flared reps and flagged none: the simulated flare (elbows moved out by 8 to 14% of height) never reaches 75° as the rule measures it. No real flared push-up existed to compare against before December 12.
- `pushup_partial_rom` from the front flagged 468 of 472 clean reps. From the front it reads the 3D elbow angle, and the simulator applies the side view's squeeze (0.62) there, so simulated tops stay under 150°. Check both rules on the December 12 front-view push-ups.
- The models' weakest error is heel lift (F1 0.73 to 0.87); every other squat and push-up error is at least 0.93 in both views.

Rep counting, main set: squat front 92.9%, squat side 100%, push-up front 97.6%, push-up side 99.8% (3,222 of 3,296 true reps matched across all exercises, 2 extra). Placement set, accuracy by camera turn:

| Exercise | View | 0° | 15° | 30° | 45° |
|---|---|---|---|---|---|
| Squat | front | 92% | 90% | 88% | 32% |
| Squat | side | 100% | 100% | 100% | 92% |
| Push-up | front | 98% | 95% | 90% | 83% |
| Push-up | side | 98% | 100% | 92% | 87% |

At 45° front-view squats lose the far hip and ankle: in the sets that counted least, all six joints the counter needs were visible in 0 to 15% of frames. Visibility between the views is blended from the front and side fits by the sine of the turn, not measured, so the 45° numbers are the least certain.

Core ML: fp32 145 KB, fp16 77 KB, int8 43 KB per exercise; int8 changed none of 932 squat and push-up decisions (one per rep and error) on the placement people at 0°.

Real-rep check (T01's November reps not used as base motion, labels from each set's intent, 25 reps): forward lean, rules 5 of 6 deliberate reps, MLP and CNN 4; depth, all three flag the 2 reps video showed were actually shallow; knee valgus from the front, none of the three flags any of 5 deliberate reps.

Commands: as in Reproduce below, with `../data/sim-v2` and `../data/sim-v2-placement`, models in `../data/sim-v2/models`, Core ML in `../data/coreml-sim-v2`, results in `../data/results/sim-v2-train` and `../data/results/sim-v2-results`. The report's figure: `.venv/bin/python plot_placement.py ../data/results/sim-v2-results/results.json ../docs/report/figures/placement.svg`.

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
- `pushup_partial_rom` flags most clean reps. The lockout limit was 155°. The same rule flagged 2 of the 5 real push-ups. **Corrected and fixed December 12, 2026:** from the side the rule uses the image elbow angle, not the 3D one. On T01's November 10 side-view push-ups that angle peaks at 162 to 168°, but a rep runs from just after the top to just as the arms lock again, so only a frame or two show the lockout, and held for 0.1 s it is 153 to 158°. The limit is now 150°, which flags none of the 5. In version 1 of the simulator, the image came from the compressed 3D landmarks, so simulated tops were lower still.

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
