# Where the project stands

**Written December 12, 2026, evening; updated late that night with T02's results, and on December 13 with the voiceover split.** Everything is on branch `feature/final-submission`. Due **8 PM Sunday, December 13**, on Gradescope, as one zip:

- the report PDF;
- a text file naming the three peer projects we liked most;
- optionally, the demo video.

## Done

- **App:**
  - Counts squats, push-ups, and sit-ups, and gives spoken form cues.
  - Runs MediaPipe Heavy on the GPU at a median 22 poses/s. Feedback comes 72 ms after a rep ends.
  - A 43 KB Core ML network runs next to the rules, at about 2 ms per rep.
- **Report:** [`docs/report/report.typ`](report/report.typ), 17 pages. Its numbers come from [`december-12-results.md`](december-12-results.md), [`fixes-on-t01.md`](fixes-on-t01.md), [`simulation-results.md`](simulation-results.md), and [`t02-results.md`](t02-results.md).
- **Demo video:** finished, with a card showing the fixes and one for T02's held-out test. T01 reads lines 1 to 6, 9, and 10; T02 reads 7, 8, 11, and 12. Until T02's takes arrive, T01's takes of 7, 8, and 12 play and line 11's card is silent. See [`demo-video.md`](demo-video.md). The file is in the team Drive folder, not in git.
- **Submission zip:** `data/submission/make_zip.sh` builds `data/submission/FormCoach-final.zip` from the report PDF, `peer-projects.txt`, and the video. Rebuild it after the last video change.

## T02's sets: the held-out test

T02 recorded 8 sets on December 12, 8:28 to 8:38 PM; 7 are usable (the correct sit-up set was aborted). They arrived after every fix and after both model candidates were frozen, and each was tested once ([`t02-results.md`](t02-results.md)):

- **Counting:** all 53 reps found, 10 extra. Nine extras are sitting down before sit-ups or getting up after them; one is walking up to the phone after front squats.
- **Models:** candidate B won. Its CNN caught 5 of 8 lifted-heel reps with no false alarms on flat heels, and raised 10 false flags on correct squats and push-ups against candidate A's 23. **The app now ships B's squat and push-up CNNs.**
- **Still wrong on T02:** both CNNs flag elbow flare on every correct front push-up; the forward-lean rule flags every correct side squat.
- **Not retrained on T02.** Retraining with both people (step 5 of [`adding-t02.md`](adding-t02.md)) waits until after the submission, so the report's T02 numbers stay a test.

## Andrew: what's left

- **Voiceover:** record lines 7, 8, 11, and 12 of the script in [`demo-video.md`](demo-video.md) as one voice memo. Your takes replace T01's for those lines.
- **Don't tune anything on your own sets.** They are the report's only held-out test.

## What changed on the night of December 12

The December 12 sets showed what was going wrong, and it's now fixed on T01's sets ([`fixes-on-t01.md`](fixes-on-t01.md)):

- **Front push-ups** follow the elbows, which the carpet doesn't hide: 9 of 21 counted before, 21 of 21 now.
- **Sit-ups** no longer count lying down or getting up, and side sit-ups follow the torso: 39 of 44 with 7 extra before, 44 of 44 with 2 extra now.
- **Front views** count from one side when a turned camera hides the other. In simulation, front squats turned 45 degrees went from 32% to 98%.
- **Rules:** the knee-valgus limit (0.2 to 0.06) and elbow-flare limit (75 to 55 degrees) now catch T01's real errors. Partial range is judged only from the side.
- **Models:** retrained on the fixed counter (simulator v3, candidate A). A second candidate trained also on T01's real reps (B) was frozen for the T02 test ([`model-candidates.md`](model-candidates.md)), and won it.
- **Report** updated: T01's December 12 sets are a first test, then development data. Every "after fixes" number is labelled as development.

Still open: hip sag and pike can't be judged on T01's side push-ups because the near leg was out of frame. Keep your whole body in frame for side push-ups.
