# Adding T02's recordings after the fact

Written December 12, 2026. The submission stands on T01's data alone. If T02 sends sets before the deadline, these steps add them, from the quickest result to the slowest. Each step is useful by itself; stop wherever time runs out.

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

## 4. Test the existing models on a second person (no retraining)

The simulator and every model were built from T01's motion alone. T02 is the first test on someone they never saw:

```
.venv/bin/python sim_results.py ../data/sim-v2 ../data/sim-v2-placement ../data/replay/t02 ../data/sim-v2/models \
    --coreml ../data/coreml-sim-v2 --out ../data/results/t02/sim-results
```

`real_check` in the output is the T02 version of the report's real-rep table. Labels come from each set's instruction, as for T01.

## 5. Retrain with both people (only with hours to spare)

1. Label the real side-view reps with `label_sets.py`, one labeler per person.
2. Build a simulator on both people's labeled reps with `simulate.py generate ... --labels`.
3. Train with `train.py --sim`, which holds out each real person in turn.

This changes every model number in the report, so do it only if there's time to rewrite those sections.

## 6. Update the report

`docs/report/report.typ` mentions T02 not recording at line 128 (Data) and line 312 (Limitations). Also update:

- the abstract;
- the data table;
- the counting table, as a new column;
- the real-rep table, as T02 rows;
- the conclusion.

Record the new numbers, with the date and what they were measured on, in a new `docs/` results file.
