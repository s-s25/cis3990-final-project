# Where the project stands

**Written December 12, 2026, evening; updated 8:30 PM.** Everything is on branch `feature/final-submission`. Due **8 PM Sunday, December 13**, on Gradescope, as one zip:

- the report PDF;
- a text file naming the three peer projects we liked most;
- optionally, the demo video.

## Done, on T01's data alone

- **App:**
  - Counts squats, push-ups, and sit-ups, and gives spoken form cues.
  - Runs MediaPipe Heavy on the GPU at a median 22 poses/s. Feedback comes 72 ms after a rep ends.
  - A 43 KB Core ML network runs next to the rules, at about 2 ms per rep.
- **Report:** [`docs/report/report.typ`](report/report.typ), 16 pages. Its numbers come from [`december-12-results.md`](december-12-results.md), [`fixes-on-t01.md`](fixes-on-t01.md), and [`simulation-results.md`](simulation-results.md).
- **Demo video:** finished, with a card showing the fixes. See [`demo-video.md`](demo-video.md). The file is in the team Drive folder, not in git.

## Andrew: what to do now

1. **Record** following the recording instructions doc, the same list of sets T01 recorded.
2. **Send the sets.**
   - In the app, open Recordings, then each set, then Share. Put the `.json` and `.mp4` files in the team Drive folder under `T02-<date>/`.
   - Note any set where the exercise, view, or intent chosen in the app was wrong, plus the number of reps you actually did, if you remember.
   - Never commit video to git.
3. **Don't tune anything on your own sets.** They are our only test on someone the system was never adjusted for, and that test is what the report is missing. If you want to work on the code, use T01's sets.
4. **Optional:** record any of the voiceover lines in [`demo-video.md`](demo-video.md)'s script. Your takes can replace T01's line by line.

## What changed on the night of December 12

The December 12 sets showed what was going wrong, and it's now fixed on T01's sets ([`fixes-on-t01.md`](fixes-on-t01.md)):

- **Front push-ups** follow the elbows, which the carpet doesn't hide: 9 of 21 counted before, 21 of 21 now.
- **Sit-ups** no longer count lying down or getting up, and side sit-ups follow the torso: 39 of 44 with 7 extra before, 44 of 44 with 2 extra now.
- **Front views** count from one side when a turned camera hides the other. In simulation, front squats turned 45 degrees went from 32% to 98%.
- **Rules:** the knee-valgus limit (0.2 to 0.06) and elbow-flare limit (75 to 55 degrees) now catch T01's real errors. Partial range is judged only from the side.
- **Models:** retrained on the fixed counter (simulator v3); the app ships them. A second candidate trained on T01's real reps is frozen for the T02 test ([`model-candidates.md`](model-candidates.md)).
- **Report** updated: T01's December 12 sets are a first test, then development data. Every "after fixes" number is labelled as development.

Still open: hip sag and pike can't be judged on T01's side push-ups because the near leg was out of frame. Keep your whole body in frame for side push-ups.

## If T02's sets arrive

Follow [`adding-t02.md`](adding-t02.md): count by hand, replay, and test both frozen candidates once. Nothing gets tuned on T02. The report then gets a T02 column as the held-out test.

If they don't arrive, the submission stands as it is.
