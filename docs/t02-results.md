# T02: the held-out test

**Measured December 12, 2026, night**, on T02's 8 sets recorded that evening (8:28 to 8:38 PM). They arrived after the counter and rule fixes in [`fixes-on-t01.md`](fixes-on-t01.md) and after both model candidates in [`model-candidates.md`](model-candidates.md) were frozen. Nothing was tuned on them. Commands are in [`adding-t02.md`](adding-t02.md); results are in `data/results/t02/`. Counting comes from `real_counts.py`; the form table comes from `t02_check.py ../data/replay/t02 ../data/rep_truth_2026-12-12-T02.csv A=../data/sim-v3/models B=../data/simreal-v4/models`.

## The sets

| Set | Exercise | View | Intent | Hand count | Note |
|---|---|---|---|---|---|
| 2C47301D | Squat | front | correct | 8 | |
| 014E3F77 | Squat | side | correct | 8 | |
| 7FC9D439 | Squat | side | deliberate: heels lift | 8 | |
| 27AEE282 | Push-up | front | correct | 8 | |
| 6F1D0EF6 | Sit-up | side | correct | 0 | Aborted: phone too close, no sit-ups. Left out. |
| 705A3580 | Sit-up | side | deliberate: neck pull | 8 | |
| 7041551C | Sit-up | side | deliberate: partial range | 8 | |
| 106521D1 | Sit-up | side | deliberate: feet lift | 5 | |

- **Recorded differently from T01:** a newer iPhone (model identifier `iPhone18,2`, iOS 27.2.1), MediaPipe's **Full** model rather than Heavy, and push-ups and sit-ups in portrait rather than landscape.
- **Not recorded:** natural sets, side push-ups, front sit-ups, and every deliberate squat and push-up error except heel lift.
- **Fixed before analysis:** two sets had notes typed into the participant code ("T02 SQUAT SIDE CORRECT", "T02 SQUAT SIDE HEELS LIFTED"). The notes matched the saved exercise, view, and intent, and the code was set to `T02` (`data/incoming/T02-2026-12-12/FIXES.txt`).
- **Hand counts** (`data/rep_truth_2026-12-12-T02.csv`) come from each set's movement trace and its video frames at 1 per second, and 4 per second around unclear moments. A counted rep matches a sit-up when its window holds that sit-up. When T02's last sit-up flowed straight into getting up, the one counted rep holding both counts as that sit-up.
- **On the phone:** 30 pose results per second, 12.1 to 12.8 ms pose inference, 53 to 56 ms median from rep end to feedback, thermal state nominal, memory 313 to 353 MB.

## Counting (final counter, replayed)

| Exercise, view | True reps | Matched | Extra |
|---|---|---|---|
| Squat, front | 8 | 8 | 1 (walking up to the phone) |
| Squat, side | 16 | 16 | 0 |
| Push-up, front | 8 | 8 | 0 |
| Sit-up, side | 21 | 21 | 9 |
| **All** | **53** | **53** | **10** |

All 9 sit-up extras are sitting down and settling in, propped on the hands, or getting up and walking to the phone. T01's fixes stopped lying down and getting up from counting for T01, but T02 sat down and got up differently.

## Form: rules and both candidates

Only counted reps matched to a hand-counted rep are scored (32 squats and push-ups, 21 sit-ups). Labels come from each set's instruction, as for T01. "Clean" reps are from the correct set in that view.

| Error | View | Reps | Rules | A: MLP | A: CNN | B: MLP | B: CNN |
|---|---|---|---|---|---|---|---|
| Heel lift, lifted | side | 8 | off | 8 | 7 | 8 | 5 |
| Heel lift, clean | side | 8 | off | 7 | 8 | 6 | **0** |
| Heel lift, clean | front | 8 | off | 2 | 0 | 8 | 0 |
| Forward lean, clean | side | 8 | 8 | 0 | 0 | 7 | 2 |
| Knee valgus, clean | front | 8 | 0 | 0 | 0 | 0 | 0 |
| Knee valgus, clean | side | 8 | c.t. | 0 | 7 | 0 | 0 |
| Depth, clean | front | 8 | 0 | 0 | 0 | 0 | 0 |
| Depth, clean | side | 8 | 0 | 0 | 0 | 0 | 0 |
| Elbow flare, clean | front | 8 | 2 | 0 | 8 | 3 | 8 |
| Hip pike, clean | front | 8 | c.t. | 4 | 0 | 1 | 0 |
| Hip sag, clean | front | 8 | c.t. | 0 | 0 | 0 | 0 |
| Partial range, clean | front | 8 | c.t. | 0 | 0 | 0 | 0 |
| Neck pull, deliberate | side | 8 | 1 | 8 | 0 | 0 | 5 |
| Partial range, deliberate | side | 8 | 3 | 5 | 8 | 0 | 0 |
| Feet lift, deliberate | side | 5 | 4 | 2 | 2 | 1 | 4 |

c.t.: the rule said can't tell on every rep. The correct sit-up set was the aborted one, so sit-ups have no clean reps, and a model that flags everything would look perfect on the deliberate rows.

What it shows:

- **B's CNN is the better model on T02.** It tells lifted heels from flat ones (5 of 8 caught, 0 of 8 false alarms), where A's CNN flags nearly every squat either way (7 of 8, and 8 of 8). On clean squats and push-ups it raises 10 flags against A's 23. Training on T01's real reps, plus a simulator built on far more of T01's motion, helped on someone else.
- **Both CNNs flag every one of T02's correct front push-ups for elbow flare,** and the rule flags 2. At the bottom of T02's reps the hands are set wide and, in portrait, the elbows reach the edges of the frame. Whether that is flare would take a labeller to say.
- **The forward-lean rule flagged all 8 of T02's correct side squats,** as it flagged 7 of 8 of T01's natural ones. Either its limit, 45 degrees of torso lean, is strict for real squats, or both of us lean. A labeller would have to say.
- **The rule fixes made on T01 raised no new false alarms:** knee valgus (limit 0.06) flagged none of 8 clean front squats, and front depth none of 8.
- **Sit-up rules:** feet lift caught 4 of 5, partial range 3 of 8, neck pull 1 of 8.

## Decision

Candidate B's squat and push-up CNNs replace candidate A's in the app, as `model-candidates.md` said the test would decide. Both results stay in the report. Rules stay the default feedback source.
