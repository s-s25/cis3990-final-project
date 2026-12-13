# Where the project stands

**Written December 12, 2026, evening.** Everything is on branch `feature/final-submission`. Due **8 PM Sunday, December 13**, on Gradescope, as one zip:

- the report PDF;
- a text file naming the three peer projects we liked most;
- optionally, the demo video.

## Done, on T01's data alone

- **App:**
  - Counts squats, push-ups, and sit-ups, and gives spoken form cues.
  - Runs MediaPipe Heavy on the GPU at a median 22 poses/s. Feedback comes 72 ms after a rep ends.
  - A 43 KB Core ML network runs next to the rules, at about 2 ms per rep.
- **Report:** [`docs/report/report.typ`](report/report.typ), 14 pages. Its numbers come from [`december-12-results.md`](december-12-results.md) and [`simulation-results.md`](simulation-results.md).
- **Demo video:** finished. See [`demo-video.md`](demo-video.md). The file is in the team Drive folder, not in git.

## Andrew: what to do now

1. **Record** following the recording instructions doc, the same list of sets T01 recorded.
2. **Send the sets.**
   - In the app, open Recordings, then each set, then Share. Put the `.json` and `.mp4` files in the team Drive folder under `T02-<date>/`.
   - Note any set where the exercise, view, or intent chosen in the app was wrong, plus the number of reps you actually did, if you remember.
   - Never commit video to git.
3. **Don't tune anything on your own sets.** They are our only test on someone the system was never adjusted for, and that test is what the report is missing. If you want to work on the code, use T01's sets.
4. **Optional:** record any of the voiceover lines in [`demo-video.md`](demo-video.md)'s script. Your takes can replace T01's line by line.

## Plan for the last day

The report lists what the December 12 sets showed going wrong:

- Front push-ups on the carpet were undercounted (9 of 21): the carpet hid the hands.
- Lying down and getting up counted as extra sit-ups (7 extra).
- The hip rules couldn't judge side push-ups when the near ankle was at the edge of the frame.
- The knee-valgus rule caught none of the 8 deliberate reps.
- The simulation-trained models raised false heel-lift alarms on every clean real squat.

None of these is fixed yet. The plan:

1. **Develop on T01.** Fix the counter and rules, and fine-tune the models on T01's real reps plus simulation. All of T01's sets become development data, not test data.
2. **Test once on T02.** Measure counting, rules, and models on Andrew's sets, with nothing tuned on them. The commands are in [`adding-t02.md`](adding-t02.md).
3. **Update the report.** It will give T01 numbers as development results and T02 numbers as the held-out test.

If Andrew's sets don't arrive, the report keeps its current one-person results, plus the fixes measured on T01.
