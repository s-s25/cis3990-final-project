# Fixes developed on T01's sets

**Started December 12, 2026, evening.** [`december-12-results.md`](december-12-results.md) measured what went wrong on T01's December 12 recordings, as a test. The fixes below were developed on those same sets, plus T01's November sets. From here on, all of T01's sets count as development data: numbers measured on them are development results, not a test. The held-out test is T02's sets, if they arrive (see [`adding-t02.md`](adding-t02.md)). Nothing is tuned on T02.

All numbers come from replaying the saved sets through the changed code with `formcoach-replay`, scored with `analysis/real_counts.py` against the hand counts in `data/rep_truth_2026-12-12.csv`. On December 12 the replay matched the phone on all 23 sets.

## Rep counting

| Exercise, view | Before (Dec 12 build) | After |
|---|---|---|
| Squat, front | 30 of 30 | 30 of 30 |
| Squat, side | 31 of 31 | 31 of 31 |
| Push-up, front | 9 of 21 | 21 of 21, 2 extra |
| Push-up, side | 26 of 26 | 26 of 26 |
| Sit-up, front | 15 of 15, 4 extra | 15 of 15 |
| Sit-up, side | 24 of 29, 3 extra | 29 of 29, 2 extra |
| **All** | **135 of 152, 7 extra** | **152 of 152, 4 extra** |

"X of Y" is true reps matched by a counted rep within 0.5 s; "extra" is counted reps with no true rep. No November set's count changed.

The changes, all in [`RepSignal.swift`](../FormCoach/Packages/FormCoachCore/Sources/FormCoachCore/RepSignal.swift):

1. **Front push-ups measure the elbows, not the wrists.**
   - The counter used the gap between the shoulders and the wrists. With the phone on the carpet, both wrists were visible in only 12 to 44% of frames, and where MediaPipe placed the hidden wrists they often moved the wrong way. Both elbows were visible in 87 to 90% of frames.
   - The shoulder-to-elbow gap closes by 0.5 to 0.8 shoulder widths on every true rep, so the span stays at 0.8.
   - The 2 extra reps are T01 getting into position, before the first push-up. A gate on the 3D torso angle doesn't separate them: setup frames measure a median 33 to 35 degrees, while real reps run 22 to 30 with peaks to 34. A gate tuned on one floor-level setup would be fragile, so there is none.
2. **Side sit-ups follow the torso's rise off the floor, not the hip angle.**
   - It's the same angle the partial-range rule already reads, with an increasing direction and a span of 65 degrees.
   - Sitting up and then standing never brings the torso back to the floor, so getting up at the end is no longer a rep. That removes the 3 extras.
   - The angle needs only the shoulder and hip, not the knee. That recovers the 5 missed reps, which fell in stretches where the knee dropped out.
   - The 2 remaining extras are settling in at the start of a set.
3. **Front sit-ups count only while a knee is at least 0.3 torso lengths above the hips.**
   - During reps the knees sat 0.5 to 1.5 torso lengths above the hips. While sitting down they were below.
   - This removes the 4 extras from sitting down at the start, including a double count that went with them.

Tests: `swift test`, 112 passing, 4 of them new.

Simulated results still need rerunning: the simulated sets were replayed with the old counter. Until they're rerun, the report's simulated counting numbers describe the December 12 build.
