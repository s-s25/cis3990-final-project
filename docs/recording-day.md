# Recording Day (Saturday, December 12, 2026)

**Changed December 12:** we can't count on recording together, so each of us records alone on our own iPhone, front and side as separate sets, by 6 PM. The short version we shared is the Claude doc "FormCoach recording instructions": 24 sets each (natural and correct sets of 8 reps in each view; 5-rep error sets, side-view errors from the side and front-view errors from the front), uploaded to a FormCoach folder on Stephen's Penn Google Drive shared only between us. With no second phone, nothing is paired, and `pair_sets.py` will list every set as unpaired. The two-phone plan below still applies if we do record together.

**Who:** only the two of us, `T01` (Stephen) and `T02` (Andrew). Never a name in the app.

**What's new:** two phones film every set at once, one from the front and one from the side. Each rep is then seen from both views, so:

- one label per rep covers both views, which halves labeling;
- the front-vs-side comparison uses the same reps, not different ones;
- the side view shows how far each joint really moved toward the camera, so we can measure how wrong MediaPipe's depth is from the front, and set the simulator to match.

| Phone | Device | View | Why |
|---|---|---|---|
| A | Stephen's iPhone 16 Pro Max | Front | The app's intended setup. Speed, battery, and memory numbers come only from this phone |
| B | Andrew's iPhone | Side | Landmarks for the side view and the depth check |

## Tonight (Friday)

- [ ] **Stephen:** build `feature/final-submission` onto both phones from your Mac. Your signing is already in `FormCoach/Signing.local.xcconfig` (git ignores it), so `project.pbxproj` needs no edit; the old uncommitted signing change is gone and saved in a patch if you ever want it. For Andrew's phone: plug it in, turn on **Settings > Privacy & Security > Developer Mode**, restart it when asked, then pick it as the run destination in Xcode.
- [ ] **Both phones:** **Settings > General > Date & Time > Set Automatically** on. The pairing script uses each set's start time.
- [ ] **Test run:** on each phone, record one 15-second squat set with video on, AirDrop both to the Mac into `data/sets/`, and check them:

  ```
  cd analysis && .venv/bin/python summarize_sets.py ../data/sets
  ```

  Then delete the two test sets from `data/sets/` and from the phones.
- [ ] **Andrew:** on your Mac, `cd analysis && uv sync`, then check that `label_sets.py` opens.
- [ ] **Stuff:** two phone stands or tripods, a mat, a room with about 3 m clear in front of and beside the mat, even light, fitted clothes.

## Settings for every set, on both phones

- **Heavy** model on **GPU**. **Save video** on. **Coach during this set** off.
- Same exercise, instruction, and intended errors on both phones. View: **Front** on phone A, **Side** on phone B.
- Participant `T01` or `T02`.
- Turn the phone to its orientation before tapping Start, because it locks for the set: **portrait** for squats, **landscape** for push-ups and sit-ups. (All of November's push-ups and sit-ups were portrait, which made the body small.)

**Starting and stopping a set:** the operator starts phone B, then phone A, within a few seconds. The person exercising waits until both phones show the red Stop button, stands still for 2 seconds, does the reps, stands still for 2 seconds, and then the operator stops both phones. The operator writes down the real rep count right away (one count per set, not per phone).

## Placement

Set up both phones once per exercise, record both of us, then move them.

| Exercise | Phone A (front) | Phone B (side) | Orientation |
|---|---|---|---|
| Squat | 2.5–3 m away, hip height, facing you | 2.5–3 m away, hip height, at 90° to you | Portrait |
| Push-up | On the floor or a low box, 1.5–2 m ahead of the hands, tilted slightly up | 2–3 m away, 30–50 cm high, at 90° | Landscape |
| Sit-up | At the feet, 1.5–2 m away, 30–50 cm high | 2–3 m away, 30–50 cm high, at 90° | Landscape |

Before the first set at each position, check that the skeleton is green on the joints that matter on **both** screens, feet included.

## Sets, per person

17 sets each, about 100 reps, about 2 hours for both of us with rests. Do each exercise's **natural set first**. Deliberate errors should be mild and slow; skip any that hurts.

| Exercise | Natural | Correct | Deliberate, one set per error, 5 reps each |
|---|---|---|---|
| Squat | 8 reps | 8 reps | Knees caving in (clearly inward, feet well inside the frame), forward lean, heels lifting, shallow |
| Push-up | 8 reps | 8 reps | Hips sagging, hips piked, elbows flaring, partial range |
| Sit-up | 8 reps | 8 reps | Pulling on the neck (gently), feet lifting, partial range |

Order: squat setup (T01's 6 sets, then T02's 6), push-up setup (6 + 6), sit-up setup (5 + 5).

**If time runs short,** combine an exercise's deliberate errors into fewer sets (tick every error you do) rather than dropping an exercise.

### Extras, if there's time

- [ ] **Placement check:** with phone A turned 30° off square, one natural squat set and one natural push-up set. Then 45°. This tests the simulator's finding that front views start missing reps past 30°.
- [ ] **Model speed:** on phone A, one 30-second correct squat set on **Lite** and one on **Full**. Everything else is Heavy.

## Right after recording, before packing up

1. AirDrop every set from both phones (Files app, FormCoach folder) to Stephen's Mac, into `data/sets/`.
2. Pair and check them:

   ```
   bash analysis/after_recording.sh check
   ```

   This summarizes every set, replays them through the app's code (`data/replay/sets`), checks that the replay finds the same reps as the phone, and pairs each front set with its side set. It lists any set without a partner or with different rep counts. Re-record those while the room is still set up.
3. Write the set IDs of the battery test and the placement and model-speed checks into `data/excluded_sets.txt`, one per line with a comment, so they don't shape the simulator's noise fit.
4. Copy the video to the team's restricted folder, then delete the sets from both phones. Video never goes in git or onto the Pavilion.

## Afternoon: labeling

The labeling tool shows both views of the same rep side by side. One label per rep covers both sets of a pair.

| Who | Labels | Why |
|---|---|---|
| Stephen | All of T02's pairs, plus every natural pair | You don't know which errors Andrew intended |
| Andrew | All of T01's pairs, plus every natural pair | Same |

```
cd analysis
.venv/bin/python label_sets.py ../data/sets --labeler stephen --pairs ../data/pairs.csv    # or --labeler andrew
```

The natural pairs are labeled by both of us, for agreement (Cohen's kappa). Andrew labels on his own Mac with the sets and video copied from the team folder, then sends his label files (`data/labels/*.andrew.json`), which hold no video or names. After both finish:

```
.venv/bin/python agreement.py ../data/labels stephen andrew      # record the kappa before discussing
.venv/bin/python merge_labels.py ../data/labels stephen andrew   # writes *.final.json, lists disagreements
.venv/bin/python label_sets.py ../data/sets --labeler final --pairs ../data/pairs.csv   # settle them together
```

Then everything that produces the report's numbers (front labels copied from side partners, noise fit, out-of-sample fidelity, the main simulation, rules vs. models for each person, Core ML export) runs with:

```
bash analysis/after_recording.sh results     # results in data/results/final-<date>
```

Label from the taxonomy's definitions, not from the set's intended error. Use "can't tell" only when **neither** view shows the error.

## Battery, heat, and memory test (during labeling)

On phone A only: unplugged, battery under 100% (iOS reports a full charge coarsely), Heavy on GPU, **video off**, coach off. Record one 20-minute **natural squat, front** set of whoever is labeling, sitting at the desk in frame. Write it in the rep count sheet as `battery test, use = no`. The set file records battery at start and end, thermal state over time, and peak and mean memory.

## Sunday

The demo video is filmed around noon with the final build. The shot list will be in `docs/demo-video.md`.
