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
   - The shoulder-to-elbow gap closes by 0.5 to 0.8 shoulder widths on every true rep.
   - The span is 0.6 shoulder widths (0.8 for the wrists). A shallow push-up closes the elbow gap by only about 0.3, and shallow reps should still count so the rules can flag them. At 0.8, simulated front push-ups counted 88.2%, missing partial-range reps. At 0.6 they count 98.1%, and T01's front sets count the same as at 0.8. At 0.5 one more real extra rep appears.
   - The 2 extra reps are T01 getting into position, before the first push-up. A gate on the 3D torso angle doesn't separate them: setup frames measure a median 33 to 35 degrees, while real reps run 22 to 30 with peaks to 34. A gate tuned on one floor-level setup would be fragile, so there is none.
2. **Side sit-ups follow the torso's rise off the floor, not the hip angle.**
   - It's the same angle the partial-range rule already reads, with an increasing direction and a span of 65 degrees.
   - Sitting up and then standing never brings the torso back to the floor, so getting up at the end is no longer a rep. That removes the 3 extras.
   - The angle needs only the shoulder and hip, not the knee. That recovers the 5 missed reps, which fell in stretches where the knee dropped out.
   - The 2 remaining extras are settling in at the start of a set.
3. **Front sit-ups count only while a knee is at least 0.3 torso lengths above the hips.**
   - During reps the knees sat 0.5 to 1.5 torso lengths above the hips. While sitting down they were below.
   - This removes the 4 extras from sitting down at the start, including a double count that went with them.

4. **Front views count from one side when the other is hidden** (later the same night).
   - The front signal averaged the left and right sides and needed both visible. Simulated people filmed with the camera turned 45 degrees lost the far elbow, hip, or ankle in most frames, so whole sets went uncounted: front push-ups at 45 degrees fell from 83% with the wrists to 13% with the elbows, and front squats were at 32%.
   - Now each side counts when its two joints are visible, and the visible sides are averaged. Turning the camera changes vertical distances very little, so one side measures the same thing.
   - A one-sided frame is skipped when shoulder width is under 0.35 of the torso's length, which means the person is turned side-on. Without that check, November's two-minute front squat setup set (`86EF8EBE`, never scored, with walking and a second person) went from 9 counted reps to 15, all 6 new ones in stretches where the shoulders measured 0.16 to 0.39 of the torso. December 12 front reps measure 0.65 or more; simulated reps at 45 degrees have a median of 0.48.
   - No real set's count changes. Simulated placement: front push-ups at 45 degrees 13% to 83%, front squats at 30 degrees 88% to 100% and at 45 degrees 32% to 98%.

Tried and not kept:

- **A smaller span for front squats.** Simulated front squats count 92.9%, and every missed rep is a deliberately shallow one (34 of 95 missed; no clean rep is missed). Lowering the span from 1.1 to 0.9 shoulder widths raises that to 95.1%, and 0.8 to 96.4%. But both add an extra rep to T01's real set `B99A4E02`, 2 s after the last squat, when T01 walked to the phone. T01's six real shallow front squats already count at 1.1, so simulated shallow reps (turned around at 42 to 60% of depth) are likely shallower than real ones. The span stays at 1.1.

Tests: `swift test`, 114 passing, 6 of them new.

## Form rules

Development results on T01's December 12 reps, replayed with the fixed counter. Labels come from each set's instruction, as in `december-12-results.md`.

| Error, view | Error reps flagged, before | After | Clean reps flagged, before | After |
|---|---|---|---|---|
| Knee valgus, front | 0 of 8 | **8 of 8** | 0 of 8 | 0 of 8 |
| Elbow flare, front | 0 of 5 | **2 of 5** | 0 of 8 | 0 of 8 |
| Partial range, front | – | – | 8 of 8 | **can't tell** |

The changes, in [`FormRules.swift`](../FormCoach/Packages/FormCoachCore/Sources/FormCoachCore/FormRules.swift):

1. **Knee valgus threshold: 0.2 to 0.06 shoulder widths.** Deliberate reps measured 0.09 to 0.16, clean front squats at most 0.03. The new threshold sits halfway between.
2. **Elbow flare threshold: 75 to 55 degrees.** It caught 3 of 5 flared reps until the front signal started counting one-sided frames (change 4 above), which moved the reps' start and end slightly; now it catches 2 of 5, because the flared reps measure close to the limit. From the front, MediaPipe's 3D landmarks read the upper arm's angle low. Deliberate flare measured 48 to 61, the correct set 31 to 54. Natural reps reached 68, but only on the rep that included getting into position.
3. **Partial range is judged only from the side.**
   - From the front, full push-ups bottomed out at 104 to 112 degrees on the 3D elbow, so the 100-degree limit flagged every clean rep. T01 recorded no partial-range front set, so there's nothing to tune a front threshold on.
   - The side view, which the taxonomy rates Good, and the models still cover it: neither model flagged a clean front rep.

Not changed:

- **Hip sag and pike** still say "can't tell" on the December 12 side push-ups. The near leg was out of frame: the ankle and the knee were both missing from most frames of every rep, so there is no body line to measure. The fix is framing, not the rule.
- **Heel lift** stays off, as before.

## Simulated results with the fixes (simulator v3)

Simulator v3 is version 2's 16 + 6 simulated people, unchanged, replayed through the fixed counter and rules, relabeled, and retrained. The commands are in [`analysis/pipelines/rebuild_sim_v3.sh`](../analysis/pipelines/rebuild_sim_v3.sh), and the results are in `data/results/sim-v3-results/`.

Counting, simulated people, camera at its intended angle:

| | v2 (December 12 build) | v3 |
|---|---|---|
| Push-up, front | 97.6% | 98.1% |
| Push-up, side | 99.8% | 99.8% |
| Sit-up, front | 100% | 100% |
| Sit-up, side | 96.0% | 98.0% |
| Squat, front | 92.9% | 92.9% |
| Squat, side | 100% | 100% |

The v3 CNN on T01's December 12 reps (a test for the models, which never saw those reps; the rules were tuned on them):

- **Catches:** 8 of 8 knee valgus, 5 of 5 elbow flare, 6 of 6 shallow front squats, 5 of 5 forward lean.
- **Misses:** all 5 shallow side squats.
- **False flags on clean reps:** heel lift on 7 of 8 squats, hip pike on 8 of 8 side push-ups, and depth on 5 of 8 front squats.

The app now ships these models (see `coreml-in-app.md`).
