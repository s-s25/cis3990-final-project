# December 12 Results

T01 recorded 23 sets alone on December 12, 2026, on the iPhone 16 Pro Max (front camera, Heavy on the GPU, video saved, coach off), app build `feature/final-submission` at 941f379. T02 did not record. Everything below is measured on those sets, replayed with `formcoach-replay` at cb7ef94; the replayed reps match the phone's on all 23 sets.

## Corrections made before analysis

Made by hand in `data/sets`, on T01's word, before any results were computed. The phone's originals are kept in `data/incoming/T01-2026-12-12-phone/`.

| Set | Was | Now | Why |
|---|---|---|---|
| C74E3923 (squat, side) | intent `correct` | `natural` | The first two squat sets were natural; the picker was left on Correct |
| 47D6583C (squat, front) | intent `correct` | `natural` | Same |
| 30EBA724 (push-up, side) | errors `hips_sag`, `elbow_flare` | `hips_sag` | Elbow flare was still ticked from the previous set |
| 514EF54D | saved as a squat set | dropped | Push-ups recorded with Squat selected; not copied to `data/sets` |

The push-up partial-range set was skipped. The Lite and Full speed sets and the 20-minute battery test were not recorded.

## Hand counts

Each set's reps were counted from its `review_sets.py` sheet: the movement trace (hip height for squats, shoulder height otherwise) and the frames at each rep. Where the trace was unclear (sit-ups from the front), a second trace of hip-to-shoulder height settled it. The counts and rep times are in `data/rep_truth_2026-12-12.csv`; `analysis/real_counts.py` scores the counter against them.

| Exercise | View | Sets | Reps done | Counted | Matched | Missed | Extra |
|---|---|---|---|---|---|---|---|
| Squat | front | 4 | 30 | 30 | 30 | 0 | 0 |
| Squat | side | 5 | 31 | 31 | 31 | 0 | 0 |
| Push-up | front | 3 | 21 | 9 | 9 | 12 | 0 |
| Push-up | side | 4 | 26 | 26 | 26 | 0 | 0 |
| Sit-up | front | 2 | 15 | 19 | 15 | 0 | 4 |
| Sit-up | side | 5 | 29 | 27 | 24 | 5 | 3 |

T01's natural sit-up sets had 7 reps each; every other natural and correct set had 8.

**Front-view push-ups.** The phone sat on a carpet 1.5 to 2 m ahead of the hands, and the pile hid them. The wrists were in plain view in the frame (median position y = 0.6), but MediaPipe's visibility for the right wrist reached 0.5 in only 12 to 45% of frames, and the counter's front signal needs both wrists at 0.5. Shoulders were visible in 91 to 100% of frames.

A fix was tried and not kept: holding each planted joint (wrists, ankles, hips) at its last confident position. Front push-ups went from 3, 5, 1 counted to 11, 7, 3. The last 8 of the 11 matched real reps and the first 3 were getting into position. It also took the November front squat set 86EF8EBE from 9 reps to 33. The patch is not in the repository; the idea needs a gate against getting into position, like the side view's plank check, before it can ship.

**Sit-ups.** Most extra reps were lying down at the start or getting up at the end. Sit-ups have no equivalent of the push-ups' plank check.

## Simulation-trained models on real reps

`sim_results.py ../data/sim-v2 ../data/sim-v2-placement ../data/replay/dec12 ../data/sim-v2/models --coreml ../data/coreml-sim-v2`. Models trained on simulator version 2 (16 people built from T01's November reps); labels from each set's instruction (correct: no errors; deliberate: the intended error, others unknown). Squats and push-ups only. Counts are reps flagged over reps.

| Error | View | Error reps: rules / MLP / CNN | Clean reps: rules / MLP / CNN |
|---|---|---|---|
| Forward lean | side | 5/5, 5/5, 5/5 | 0/8, 0/8, 0/8 |
| Insufficient depth | side | 5/5, 0/5, 0/5 | 0/8, 0/8, 0/8 |
| Insufficient depth | front | 6/6, 5/6, 6/6 | 0/8, 0/8, 6/8 |
| Knee valgus | front | 0/8, 4/8, 7/8 | 0/8, 0/8, 0/8 |
| Heel lift | side | off, 0/5, 0/5 | off, 8/8, 8/8 |
| Hip sag | side | can't tell, 0/5, 3/5 | can't tell, 0/8, 1/8 |
| Hip pike | side | can't tell, 5/5, 4/5 | 1/1 judged, 8/8, 7/8 |
| Elbow flare | front | 0/1, 0/1, 1/1 | 0/5, 1/5, 0/5 |
| Partial range | front | – | 5/5, 0/5, 0/5 |
| Partial range | side | – | 1/8, 0/8, 0/8 |

On side-view push-ups the near ankle sat at the edge of the frame, with median visibility 0.26 to 0.65, so the hip rules said can't tell. In the natural side-view squats, the forward-lean rule flagged 7 of 8 reps.

## Simulator fidelity out of sample

`sim_fidelity.py compare ../data/replay/dec12 ../data/sim-v2`. The version 2 noise was fitted on November sets only.

| Exercise | View | Feature gap (median SD) | Features over 1 SD | Real-vs-sim AUC |
|---|---|---|---|---|
| Squat | front | 0.47 | 28% | 1.00 |
| Squat | side | 0.74 | 35% | 1.00 |
| Push-up | front | 1.42 | 62% | 1.00 |
| Push-up | side | 0.90 | 47% | 1.00 |
| Sit-up | front | 1.61 | 69% | 0.97 |
| Sit-up | side | 1.04 | 52% | 1.00 |

Front-view sit-ups: shoulder spread real 0.85, simulated 3.49 (the simulated camera sees the torso nearly end-on). Front-view push-ups: the largest gaps are all visibility. Side-view squats: knee image jitter real 0.0029, simulated 0.0019; far knee visibility real 0.16, simulated 0.11.

## Cost on the phone

| Measure | Value |
|---|---|
| Pose results per second, Heavy, GPU | median 21.9, range 15.3 to 27.4, over 23 sets |
| Pose inference, Heavy | median of set means 26.6 ms, range 21.5 to 34.3 |
| Rep end to feedback decision | median 72 ms, 95th percentile 78 ms, 142 reps; 2 over 150 ms, the slowest 2.1 s on a false sit-up rep |
| CNN per rep on the phone (features + Core ML) | median 2.0 ms, 95th percentile 2.5 ms, 96 reps |
| Peak memory | 403 MB max, median 359 MB; mean 322 MB |
| Thermal state | nominal in all 23 sets |
| Battery | 40% at 21:46 UTC to 35% at 22:17 UTC, unplugged; iOS reports 5% steps |
