# FormCoach Labeling and Data Collection Guide

Error definitions live in [error-taxonomy.md](error-taxonomy.md). Record real data only after the consent items below are settled.

## Before collecting from participants

- [ ] Get the IRB's written answer: a not-human-subjects-research determination, or approval of a full application. The plan and draft forms are in [irb/README.md](irb/README.md).
- [ ] Choose the private team folder for video, accessible only to Stephen and Andrew.
- [ ] Agree on the consent form. A draft is in [consent-form.md](consent-form.md); it changes if the instructor's answer does.

## Consent and video handling

Tell each participant, in writing, what is collected and get their consent before recording.

| Rule | Detail |
|---|---|
| Landmarks | Always saved. They're coordinates without images, tied only to a pseudonym such as `P03` |
| Video | Opt-in, per participant. Turn on **Save video** only after they agree |
| Identity | Never enter a name in the app. Keep any pseudonym-to-name key separate from the data, or don't keep one |
| Transfer | AirDrop or cable to a teammate's Mac, then into the private team folder |
| Storage | Never in git. The repo ignores `data/`, `.mp4`, and `.mov` |
| Retention | Video is kept for the semester so labels can be rechecked, then deleted once the course ends |
| Withdrawal | If someone withdraws, delete their sets using their pseudonym, on the phone and in the team folder |

Delete a set's video from the recording iPhone once it's safely in the team folder.

## Filming setup

Prop the phone so it stays still, and keep the whole body in frame for the entire rep. Check that the skeleton is green on the joints that matter before starting. Wear fitted clothing where possible, use even lighting, and avoid a cluttered background.

| Exercise | View | Phone placement | Orientation |
|---|---|---|---|
| Squat | Front | About 2.5–3 m away, at hip height, facing the participant | Portrait |
| Squat | Side | About 2.5–3 m away, at hip height, level with the hips and at 90° to the body | Portrait |
| Push-up | Front | On the floor or a low support, about 1.5–2 m ahead of the hands, angled slightly up | Landscape |
| Push-up | Side | About 2–3 m away, at about 30–50 cm height, at 90° to the body | Landscape |
| Sit-up | Front | At the feet, about 1.5–2 m away, at about 30–50 cm height | Landscape |
| Sit-up | Side | About 2–3 m away, at about 30–50 cm height, at 90° to the body | Landscape |

Distances are starting points; adjust them if a joint leaves the frame. Set the orientation before tapping Start, because it locks for the set.

## Session protocol

1. Assign a pseudonym and confirm consent, including the video choice.
2. Demonstrate each exercise and error. Let the participant practice.
3. For each exercise and view, record:

| Set | Instruction in the app | Reps | Purpose |
|---|---|---|---|
| Natural | **Natural** | 8–10 | Performed with no coaching; held-out realism check |
| Correct | **Correct** | 8–10 | Clean examples |
| Deliberate | **Deliberate error**, with the intended errors ticked | 5–8 per error | Examples of each error |

Record the natural set **first**, before the participant sees any error demonstrations. Rest between sets, and stop if anything hurts.

**Using the app:** choose the exercise and view, tap **Record Set**, fill in the sheet, tap **Start**, wait for the 5-second countdown, perform the set, and tap **Stop**.

Leave **Coach during this set** off for participant sets. Spoken cues change how people move, especially in natural sets. The rules still run and save their verdicts either way.

## Who records whom

Each teammate recruits and records half of the participants, 4 to 5 each. Pseudonyms come from separate ranges so they can't collide: Stephen uses `P11` to `P15`, Andrew uses `P21` to `P25`. The team's own test sets keep `T01` and `T02`.

A full session is 18 sets: 3 exercises, 2 views, and the 3 sets in the table above. Allow about 45 minutes per participant. If someone has less time, finish whole exercises rather than leaving one without a view.

## Labeling rules

Label every rep the app segmented, using the video where it exists and the skeleton otherwise.

Labels are made in a browser tool that runs on your own Mac. Put the exported set folders in one directory, then run this from `analysis/`:

```
.venv/bin/python label_sets.py <sets-directory> --labeler <your-name>
```

It loops each rep with the skeleton drawn on the video and shows the taxonomy's definition beside each error. It saves as you go to `labels/<setId>.<your-name>.json`, next to the sets directory. It doesn't show the rules' verdicts, the set's intended errors, or anyone else's labels.

1. Label from the definitions in the taxonomy, not from the set's intended error. A deliberate set can contain other errors or fail to show the intended one.
2. Mark every error present. If there are none, mark the rep correct.
3. Label each error as **present**, **absent**, or **can't tell**. Use "can't tell" when the view truly doesn't show it, such as heel lift hidden from the front. This is what the viewpoint study measures, so don't guess.
4. Mark a rep **unusable** if tracking failed, the body left the frame, or the boundaries are wrong. Note the reason, and don't train on it.
5. If the app missed or merged a rep, flag the set rather than correcting it by hand. Boundary fixes are made in one pass afterward.

## Independent labeling and agreement

- Andrew and Stephen label separately, without seeing each other's labels. Each labeler's work goes in a separate file (`labels/<setId>.<labeler>.json`, created by the Milestone 2 tool).
- Both label at least 20% of the reps, covering every participant, exercise, and view. If time allows, label everything twice.
- Measure agreement per error with **Cohen's kappa**, using `analysis/agreement.py <labels-directory> <labeler-a> <labeler-b>`. Below about 0.6, the definition needs tightening: discuss it, update the taxonomy, and relabel that error.
- Settle disagreements by discussion and keep the agreed label as the final one. Report the kappa from **before** discussion.
- After measuring agreement, `analysis/merge_labels.py <labels-directory> <labeler-a> <labeler-b>` writes the final labels (`labels/<setId>.final.json`) and lists the reps you disagreed on. Settle those together in the labeling tool with `--labeler final`. Training and evaluation read the final labels.

## Train and test split

Split by **participant**, never by rep or set. Every rep from a participant belongs to exactly one split. Natural sets are reported separately so results show the effect of acted errors.
