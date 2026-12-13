# Model candidates, frozen before T02

**Frozen December 12, 2026, 8:30 PM EST**, before any T02 set reached this machine (`data/incoming/` held only T01 folders). Neither candidate is changed after this. When T02's sets arrive, both are tested on them once, as they are, and the report gives both results, whichever wins.

| | Candidate A | Candidate B |
|---|---|---|
| Trained on | Simulator v3: 16 simulated people built from T01's November 10 reps | Simulator v4 (16 people built from T01's November and December 12 labeled side-view reps, noise fitted to all of T01's sets) plus T01's 123 real labeled reps |
| Real reps seen | None (simulated versions of 12 November base reps) | All of T01's labeled reps |
| Models | `data/sim-v3/models/` | `data/simreal-v4/models/` |
| Core ML | `data/coreml-sim-v3/` | `data/coreml-simreal-v4/` |
| Rebuild | [`rebuild_sim_v3.sh`](../analysis/pipelines/rebuild_sim_v3.sh) | [`build_candidate_b.sh`](../analysis/pipelines/build_candidate_b.sh) |
| In the app | Until the T02 test, December 12 | Since the T02 test, December 12: the squat and push-up CNNs |
| Tested on real reps | T01's December 12 reps, which it never saw (report, Table 7), and T02's sets | T02's sets only: it trained on all of T01's reps |

SHA-256 of the PyTorch files, first 16 hex digits:

| File | A | B |
|---|---|---|
| `squat.pt` | `5e9d0fc9b4ee602b` | `fc60ece971c7d91a` |
| `pushup.pt` | `2450926a8e1a5940` | `ce2841865f114792` |
| `situp.pt` | `dbc0bab3f1016610` | `167cd98b8f880174` |

Check them with `shasum -a 256 data/sim-v3/models/*.pt data/simreal-v4/models/*.pt`.

## Result on T02

Tested once each, December 12 night, on T02's 8 sets ([`t02-results.md`](t02-results.md)). Hashes checked unchanged before the test. **B won**: its CNN told T02's lifted heels from flat ones (5 of 8 caught, 0 of 8 false alarms, against A's 7 of 8 and 8 of 8), and raised 10 flags on T02's clean squats and push-ups against A's 23. Both CNNs flagged all 8 of T02's correct front push-ups for elbow flare. The app now ships B.

## Why two

Candidate A learned only from simulated people, and on T01's real reps it caught the knee valgus and elbow flare the original rules missed. But it also raised false heel-lift, hip-pike, and front-depth alarms where the simulator's people looked least like T01 (report, Section 6.2). Candidate B adds the real thing: T01's labeled reps in training, and a simulator built on far more of T01's motion (78 base reps against 12, 38 of them showing real errors). If B is better on T02, real reps help even from one person. If it's worse, it learned T01's habits.

The rules and the counter were also fixed on T01's sets ([`fixes-on-t01.md`](fixes-on-t01.md)), so T02 tests those fixes too.

## Notes on simulator v4

- Every December 12 base rep comes from a side-view set; front views are made by the virtual phone, as in version 2.
- November's only sit-up is left out: it was half a rep, mirrored, and its joins with December reps counted as 42 extra simulated side sit-ups. Without it, v4 counts 3,229 of 3,296 true reps with no extras.
- Candidate B has no held-out evaluation of its own. With one real person there is no one to hold out, so `train.py` skips straight to training on everyone.
- `data/results/sim-v4-results/` runs v4's simulation-only models on T01's December 12 reps. That is **not a test**: v4's simulated people are built from those same reps.
