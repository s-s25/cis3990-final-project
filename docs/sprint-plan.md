# Final Sprint Plan (December 5 to 9, 2026)

**Superseded December 7, 2026.** The December 5 recording day didn't happen, and the team chose not to go through the IRB process. The presentation uses sets simulated from T01's November 10 recordings instead; see [simulation-results.md](simulation-results.md). Recording both team members is planned for December 12 with two phones at once; [recording-day.md](recording-day.md) replaces the protocol below.

**Dates:** record and label Saturday, December 5. Results and slides Sunday, December 6. Present Monday, December 7. Final submission Wednesday, December 9.

**Data:** only the two of us, `T01` (Stephen) and `T02` (Andrew). No one else is recorded until the IRB's approval letter arrives; see [irb/README.md](irb/README.md). With two people, "tested on unseen people" means training on one of us and testing on the other, both ways. Report that as the main limitation.

**One phone** (Stephen's iPhone 16 Pro Max) for every set, so the speed and battery numbers come from one device.

## Before Saturday

- [ ] Both: CITI training and the IRB submission ([irb/README.md](irb/README.md)).
- [ ] Stephen: install the `feature/final-sprint` build on the phone. It adds battery and thermal logging to each set.
- [ ] Andrew: on your Mac, `cd analysis && uv sync`, then check that `label_sets.py` opens.
- [ ] Find a room with clear floor space, a mat, a stand or tripod for the phone, and even light.

## Saturday, December 5

### 9:00 Setup

- App settings for every protocol set: **Heavy** model on **GPU**, **Save video** on, **Coach during this set** off.
- Participant code `T01` or `T02`. Never a name.
- The operator writes down each set's real rep count right after it ends, in order. This becomes the hand count for rep counting accuracy.

### 9:30 to 12:30 Record

Set up the phone once per position, then record both of us before moving it. Placement is in [labeling-guide.md](labeling-guide.md).

| # | Position | Orientation | Sets per person |
|---|---|---|---|
| 1 | Squat, front | Portrait | natural, correct, one deliberate set per error (4) |
| 2 | Squat, side | Portrait | natural, correct, one deliberate set per error (4) |
| 3 | Push-up, side | Landscape | natural, correct, one deliberate set per error (4) |
| 4 | Push-up, front | Landscape | natural, correct, one deliberate set per error (4) |
| 5 | Sit-up, side | Landscape | natural, correct, one deliberate set per error (3) |
| 6 | Sit-up, front | Landscape | natural, correct, one deliberate set per error (3) |

- Natural and correct sets: about 10 reps each. Deliberate sets: about 5 reps of one error, with only that error ticked.
- Record every error from both views, even ones a view probably can't show. The front-vs-side comparison depends on it.
- If time runs short, combine an exercise's errors into one deliberate set rather than dropping a view.
- About 34 sets and 230 reps per person.

**Extras** (from issue #4):

- [ ] Squat front, deliberate **knee valgus**: knees clearly touching inward, feet well inside the frame.
- [ ] Squat front, one correct set with **Front signal** set to **3D angle**.
- [ ] Squat side, one correct set on **Lite** and one on **Full**, for the speed table.

### 12:30 Transfer and check, before packing up

1. AirDrop the sets from the Files app to Stephen's Mac, into `data/sets/`.
2. Check that every set has reps and video. Re-record any that don't while the room is still set up:

   ```
   cd analysis && .venv/bin/python summarize_sets.py ../data/sets
   ```

3. Copy video to the Penn Box recordings folder, then delete the sets from the phone.

### 13:30 to 17:30 Label

| Who | Labels | Why |
|---|---|---|
| Stephen | All of Andrew's sets, plus your own natural sets | You don't know which errors Andrew intended |
| Andrew | All of Stephen's sets, plus your own natural sets | Same |

The natural sets get labeled by both of us. That's about a quarter of the reps, from both people and every exercise and view, which is the overlap for measuring agreement.

```
cd analysis
.venv/bin/python label_sets.py ../data/sets --labeler stephen    # or --labeler andrew
```

Andrew labels on his own Mac, using the video from Penn Box. Send the label files (`data/labels/*.andrew.json`) to Stephen when done. They hold no video or names.

**Battery test, during labeling:** a 20-minute set with the phone unplugged, Heavy on GPU, video **off**, filming whoever is labeling. Start it with the battery under 100%, since iOS reports full charge coarsely. In the rep count sheet, mark it `use = no`.

### 19:00 Agreement and final labels

```
.venv/bin/python agreement.py ../data/labels stephen andrew      # record the kappa now, before discussing
.venv/bin/python merge_labels.py ../data/labels stephen andrew   # writes *.final.json and lists disagreements
.venv/bin/python label_sets.py ../data/sets --labeler final      # settle each listed rep together
```

If an error's kappa is under about 0.6, tighten its definition in [error-taxonomy.md](error-taxonomy.md) first, then settle it.

## Sunday, December 6

### 9:00 Results

```
cd analysis
.venv/bin/python results_tables.py template ../data/sets ../data/rep_counts.csv   # fill in actual_reps from the sheet
.venv/bin/python results_tables.py report ../data/sets ../data/rep_counts.csv     # rep counts, speed, latency, battery
.venv/bin/python train.py ../data/sets ../data/labels --save-models ../data/models  # rules vs. models, per view
.venv/bin/python export_model.py evaluate ../data/sets ../data/labels             # accuracy at fp32, fp16, int8
.venv/bin/python export_model.py export ../data/models ../data/coreml             # Core ML files for the app
```

`train.py` writes `data/results/train-<date>/report.md`. Training takes seconds, so the Mac is fine. The export step needs macOS. To train on the Pavilion instead, copy only landmarks and labels: `rsync -av --exclude='*.mp4' --exclude='*.mov' data/sets data/labels pavilion-sh:cis3990-final-project/data/`.

### 12:00 Write the results into `docs/`

With the date and what they were measured on:

- Rep counting accuracy for all three exercises, front and side, both people.
- Rules vs. MLP vs. CNN, macro-F1 per error and per view, on the unseen person.
- Front-vs-side table: for each error, how often the labelers said "can't tell" from each view, and the F1 from each view.
- Pose model speed on the phone (Lite, Full, Heavy) and landmark accuracy on Penn Action.
- Quantization: accuracy and model size at fp32, fp16, int8.
- Feedback latency, battery drain per 20 minutes, and frame rate and thermal state over the 20-minute set.

### 13:00 to 17:00 Slides and demo setup

1. Problem: form feedback without a coach, on the phone.
2. System: camera → pose → smoothing → rep counting → rules or classifier → spoken cue.
3. Live demo: squats from the front, then push-ups from the side.
4. Data: two people, the protocol, labeling, and agreement (kappa).
5. Rep counting accuracy.
6. Rules vs. trained model on an unseen person.
7. What the front camera can and can't see.
8. Cost on the phone: model size, frames per second, latency, battery, heat.
9. Limitations (two people, acted errors) and what's next (participants after IRB approval).

### 17:00 to 19:00 Rehearse

- Two full run-throughs with the live demo, timed.
- Record a backup screen recording of the demo on the phone. Keep it off the repo.
- Demo checklist: phone charged, stand, mat, airplane mode on, Coach on, participant code `T01`.

## Monday to Wednesday

- Present Monday.
- Report by Wednesday: introduction, related work, system, data and labeling, results (the list above), limitations, ethics and IRB, and conclusion.
- Stretch goal: run the exported Core ML model in the app next to the rules. Done December 11; see [coreml-in-app.md](coreml-in-app.md).
- Video stays in Penn Box and is deleted by December 31.

## Cut

- **Android.** The proposal already made it optional.
- **EC3D** and hand-counting reps in Penn Action clips.
- **8 to 10 participants:** two team members instead, unless the IRB approves in time.
- **Accuracy per pose model on our own data:** speed per model on the phone, and accuracy per model on Penn Action instead.
