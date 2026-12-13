# Adding T02's recordings after the fact

Written December 12, 2026. The submission stands on T01's data alone. If T02 sends sets before the deadline, these steps add them, from the quickest result to the slowest. Each step is useful by itself; stop wherever time runs out.

**Done the night of December 12:** steps 1 to 4 and 6, on T02's 8 sets from that evening. Results and decisions are in [`t02-results.md`](t02-results.md). The hand counts are `data/rep_truth_2026-12-12-T02.csv`. Step 4 also passed `--real-truth` to `sim_results.py`, so only reps matched to a hand count are scored (extra reps such as walking to the phone aren't scored as clean reps). Step 5 waits until after the submission.

Run Python from `analysis/` as `.venv/bin/python`. Set `R=../FormCoach/Packages/FormCoachCore/.build/release/formcoach-replay` after building it (`swift build -c release --product formcoach-replay` in `FormCoach/Packages/FormCoachCore`).

## 1. Bring the sets in

Copy each `<setId>/` folder (its `.json` and `.mp4`) into `data/incoming/T02-<date>/`, then into `data/sets/`. Video stays in `data/` and the team folder, never in git or `docs/`. Check that every set says `T02` and that its exercise, view, and intent match what T02 says they did:

```
.venv/bin/python summarize_sets.py ../data/incoming/T02-<date>
```

Fix any wrong intent in the JSON before going on, and list the fixes in the results doc, as for T01 in `december-12-results.md`.

## 2. Count the reps by hand

```
.venv/bin/python review_sets.py ../data/incoming/T02-<date> ../data/review/T02-<date>
```

The review sheets contain images of T02. Keep them in `data/`. Add one row per set to `data/rep_truth_<date>-T02.csv`, with the same columns as `rep_truth_2026-12-12.csv`.

## 3. Replay through the current code

```
$R ../data/incoming/T02-<date> --out ../data/replay/t02
.venv/bin/python real_counts.py ../data/replay/t02 ../data/rep_truth_<date>-T02.csv --out ../data/results/t02/real_counts.json
```

This gives the counting table's T02 column.

## 4. Test both frozen candidates on a second person (no retraining)

The two model candidates in [`model-candidates.md`](model-candidates.md) were frozen before T02's sets existed. Test each once, as it is:

```
.venv/bin/python sim_results.py ../data/sim-v3 ../data/sim-v3-placement ../data/replay/t02 ../data/sim-v3/models \
    --coreml ../data/coreml-sim-v3 --out ../data/results/t02/candidate-a
.venv/bin/python sim_results.py ../data/sim-v4 ../data/sim-v4-placement ../data/replay/t02 ../data/simreal-v4/models \
    --coreml ../data/coreml-simreal-v4 --out ../data/results/t02/candidate-b
```

`real_check` in each output is the T02 version of the report's real-rep table, for the rules and that candidate's models. Labels come from each set's `intendedErrors`, as for T01, so fix any set saved with the wrong intent before replaying. The rules' columns are the first test of the December 12 rule fixes on someone new.

Don't change a threshold or retrain because of what T02 shows. Report it.

## 5. Retrain with both people (only after the report is final)

1. Label the real side-view reps with `label_sets.py`, one labeler per person.
2. Build a simulator on both people's labeled reps with `simulate.py generate ... --labels`.
3. Train with `train.py --sim`, which holds out each real person in turn.

This changes every model number in the report and uses up T02 as a test, so it's for after the submission.

## 6. Update the report

`docs/report/report.typ` says T02's recordings "were not ready in time" in Section 4.1 (Data), Section 6's opening ("Test first, then development"), and Limitations ("One person"). Also update:

- the abstract;
- the data table;
- the counting table, as a new column;
- the real-rep table, as T02 rows;
- the conclusion.

Record the new numbers, with the date and what they were measured on, in a new `docs/` results file.
