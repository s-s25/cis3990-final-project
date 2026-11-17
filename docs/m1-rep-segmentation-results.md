# Milestone 1 Rep Segmentation Results

**Status:** first run, one person, about 5 reps per set. Squats pass in both views. Side-view push-ups over-counted live when getting into and out of position; that's fixed in code and confirmed on the recorded set, but not yet re-run on a phone. Sit-ups and Andrew's sets are still to do. Treat these numbers as preliminary.

## Method

Each teammate performs at least 10 reps of each exercise in each view, including a few intentionally shallow reps. Count reps by hand and compare with the app's count. Accuracy for a row is `1 - |app - actual| / actual`. The target is at least 95%.

For this run, actual reps were counted from each set's video. `analysis/review_sets.py` draws the movement trace with the app's reps shaded, plus the bottom frame of every rep with its recorded skeleton.

- Device and iOS version: iPhone 16 Pro Max (iPhone17,2), iOS 27.0.1, selfie camera, portrait 720×1280
- Pose model and processor: Heavy on GPU for all rows except one side-squat set on Full
- Date: November 10, 2026

Of 11 recorded sets, 7 are used. The 4 left out are setup or false starts: one with a second person walking through, two aborted push-up attempts, and one partial sit-up.

## Results

| Exercise | View | Signal | Person | Actual reps | App reps | Accuracy | Notes |
|---|---|---|---|---|---|---|---|
| Squat | Front | Displacement | Stephen | 12 | 12 | 100% | 2 sets, one with deliberate knee valgus. About 15 s of setup before the reps added no false counts |
| Squat | Front | 3D angle | | | | | Not run |
| Squat | Side | Knee angle | Stephen | 24 | 24 | 100% | 4 sets, including deliberate shallow and forward-lean reps |
| Push-up | Front | Displacement | | | | | Not run |
| Push-up | Front | 3D angle | | | | | Not run |
| Push-up | Side | Elbow angle | Stephen | 5 | 7 | 60% | Getting down into position and standing up each counted as a rep. Fixed on November 12, see below |
| Sit-up | Front | Displacement | | | | | Not run |
| Sit-up | Front | 3D angle | | | | | Not run |
| Sit-up | Side | Hip angle | | | | | Not run |

Report any combination below 95% with its cause; front-view failures are an input to the viewpoint study.

**Push-up fix (November 12).** Side-view push-ups now count only while the torso is within 35° of horizontal. In the recorded sets the torso was under 20° in the plank and over 70° while standing or kneeling. Running the saved landmarks through the new code gives 5 reps for the 5 real ones, and 0 for the two aborted attempts that had counted 1 and 2. This is a replay of recorded landmarks, not a new live run, so the row above keeps the live numbers until the set is redone on a phone.

**Landmarks line up with the video.** On every set used, the recorded skeleton drawn at a rep's timestamp sits on the body in the video frame at that time.

## Pose model performance

Measured from each set's saved runtime summary, not the HUD. "FPS" is pose results per second; the camera runs at 30.

| Model | Processor | FPS | Inference (ms) | Thermal state | Notes |
|---|---|---|---|---|---|
| Lite | GPU | | | | Not run |
| Full | GPU | 30 | 15.7 | Nominal | 1 set, 44 s |
| Heavy | GPU | 20–26 (median 23.6) | 23.5–29.0 (median 25.3) | Nominal | 6 sets, 14–47 s each |
| Full | CPU | | | | Not run |

## Feedback latency

From capture of the frame that ended a rep to the rules' decision, across 43 reps: median 72 ms, 95th percentile 83 ms, maximum 86 ms. The proposal's target is 0.5 s. This excludes the time to start speaking.

## Rule checks

From the same sets, judged against the video. Only a few reps per error, so these are spot checks, not accuracy figures.

| Error | What happened |
|---|---|
| `squat_insufficient_depth` | Flagged both shallow reps in the deliberate set and none of its three full reps. Flagged 2 of 13 reps in correct sets, both the irregular last reps of one set. Also flagged 5 of 6 forward-lean reps, which were shallow too |
| `squat_forward_lean` | Flagged 5 of 6 deliberate-lean reps. Also flagged 3 of 13 reps in correct sets; one of those was a real forward bend, the others deep squats with a moderate lean |
| `squat_heels_lift` | Flagged all 24 side-view reps while the heels stayed flat. Switched off |
| `squat_knee_valgus` | Flagged none of the 5 deliberate-valgus reps, and none of 7 correct ones. The rule is unchanged, because the recording doesn't show the error: at the bottom of the deliberate reps the knees were 0.88 to 1.27 times as far apart as the ankles, against 0.96 to 1.16 in the correct set, and the feet sat at the edge of the frame with low ankle confidence. Re-record with the knees clearly touching inward and the feet well inside the frame before tuning |
| Push-up rules | On 5 real push-ups: hips piked on 1, partial range on 2. Not verified; the body is small in a portrait frame |

## 3D landmarks from the front

The instructor suggested using MediaPipe's 3D landmarks. Every set already saves them, so this compares them with the image on the November 10 squat sets. It's one person and 12 front-view reps, so it shows a direction, not a result.

| Measure | Side view | Front view |
|---|---|---|
| Knee angle at the bottom of a full squat, from the image | 54–67° | 95–164° on most reps, so the image can't show depth |
| Knee angle at the bottom of a full squat, from 3D | 53–67°, within about 5° of the image | 52–69° |
| 3D knee angle at the bottom of a deliberately shallow squat | 101–103° | No shallow front-view set yet |
| 3D torso lean on correct reps | 35–49° | 43–58° on most reps |

- **Depth from the front looks feasible.** The 3D knee angle from the front matches the side view for the same person. A front-view depth rule now flags a rep whose 3D knee angle stays over 85°. On the 12 full front-view reps it flagged none. It hasn't seen a shallow front-view rep.
- **Rep counting with the 3D angle** gave 7 of 7 and 5 of 5 when the two front-view sets were replayed, the same as the displacement signal. Not run live.
- **Forward lean from the front looks unreliable.** The 3D lean reads higher from the front, and most correct reps would cross the 45° limit, so it stays "can't tell".
- **Knee valgus** looked the same in 3D for the deliberate and correct sets, though that deliberate set doesn't show the error clearly.

## Threshold changes

Starting values are in `RepSignalConfig.standard` and `RepThresholds`. Record any tuning here.

| Exercise and view | Setting | From | To | Why |
|---|---|---|---|---|
| Squat, side | `squat_heels_lift` rule | On, 12° | Off | Flagged every rep with flat heels (November 10 sets) |
| Squat, front | `squat_insufficient_depth` rule | Can't tell | 3D knee angle over 85° | The 3D knee angle from the front matched the side view (November 10 sets) |
| Push-up, side | Torso angle for counting | No limit | Within 35° of horizontal | Getting into and out of the plank counted as reps (November 10 sets) |
| All | A rep that lasts over 15 s | Counter stayed mid-rep until tracking dropped | Rep abandoned and the start position relearned | In the 2-minute front squat setup set, a jump in the start position left the counter stuck for 9 s and 12 s (November 16 replay) |
| All | Going down again before reaching the start position | Merged into the previous rep | Previous rep ends at the turnaround, and the next starts there | Reps with no lockout, including deliberate partial-range sets, would have merged. Replay of the 8 usable November 10 sets gives the same counts; two reps end about 0.35 s earlier |
