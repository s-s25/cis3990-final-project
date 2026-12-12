# Demo Video Plan

**Filming:** Sunday, December 13, around noon, with the final build. **Length:** 2 to 3 minutes. **Due with the report:** 8 PM, Gradescope.

The video shows the two of us exercising, so it's handled like the rest of the video: the file stays in the team's restricted folder, never in git or `docs/`. Upload it wherever the submission asks (an unlisted link or a direct upload), and delete our copies by December 31.

## Setup

- **Phone A** (Stephen's iPhone 16 Pro Max) runs the final build with the redesigned screens. In settings: Research mode off, Cues between sets on, Feedback from Rules unless a scene says otherwise. With Research mode off nothing is saved. Turn on iOS screen recording with the microphone, so the spoken cues are recorded (Control Center → long-press Screen Recording → Microphone on).
- **One person can film it.** Phone A's screen recording carries the video on its own: the app shows the camera image with the skeleton on top, the rep count, and each cue. After tapping Start there's a 5-second countdown to get into place.
- **Phone B is optional.** If Andrew is there, his iPhone films from behind and to the side of phone A, so the person and phone A's screen are both in shot (landscape, 1080p at 30 fps). Clap at the start of each take to line up the two recordings.
- A quiet room, phones charged, Do Not Disturb on.
- Edit in iMovie: phone A's screen recording full screen, with phone B's footage as a picture-in-picture if there is any. Record the voice-over afterward on a phone or laptop, reading from the script below.

## Shots

| # | Time | What's on screen | Voice-over (draft) |
|---|---|---|---|
| 1 | 0:00–0:15 | Title card: "FormCoach: on-device form feedback", our names, CIS 3990 | "Most people who work out alone never find out their form is off. FormCoach is an iPhone app that watches your squats, push-ups, and sit-ups and tells you, right after each rep, what to fix." |
| 2 | 0:15–0:30 | Phone A propped up; on the coach screen, pick Squat and Front view, then tap the placement line ("Portrait · 2.5–3 m · Hip height") to open the drawn setup guide | "You prop the phone up, pick an exercise and where the phone is, and it shows you where to stand. Nothing leaves the phone: no account, no network." |
| 3 | 0:30–0:55 | Tap Start, step back during the countdown, then 5 good squats facing phone A; the count goes up on screen | "MediaPipe finds 33 body points in every frame, about 24 times a second, and a small state machine counts each rep." |
| 4 | 0:55–1:20 | 3 squats with knees caving in; the cue "Push your knees out" is spoken and shown | "When a rep goes wrong, it says so, about 70 milliseconds after you stand up. Here my knees cave in." |
| 5 | 1:20–1:40 | Side view: shallow squats, cue "Go a little lower"; then a push-up set with hips sagging, cue "Lift your hips" | "Some mistakes only show from the side, like depth and sagging hips, so you can also put the phone beside you." |
| 6 | 1:40–1:55 | End-of-set summary: reps, time, reps with good form, the most common issue with a tip, and every rep's verdict | "After each set you get a summary: reps, what went wrong, and one tip." |
| 7 | 1:55–2:15 | Settings: "Feedback from" switched to Model; one set; its summary lists what the rules and the model each found on every rep; "Show metrics" turned on briefly | "Every rep is judged two ways: by hand-written rules, and by a 43-kilobyte neural network running in Core ML, which takes under a millisecond. The research overlay shows frame rate and latency." |
| 8 | 2:15–2:40 | Screen captures, no people: the simulator's skeleton playback or a chart of results, the labelling tool on a skeleton-only view | "Only the two of us could be recorded, so we built a simulator that turns our own reps into new people with known mistakes, and tested every model on the person it didn't train on." |
| 9 | 2:40–2:55 | Closing card with the headline result and the repository | "The full results are in our report." (Lead with the one-line result from the report.) |

## Before filming

- [ ] Final build installed on phone A and launched once. Research mode off. Settings → Feedback from offers Model, so both models loaded.
- [ ] Do each scene once without recording to check the cue fires. Deliberate errors need to be clear: knees visibly in, hips visibly low.
- [ ] Check the audio: the spoken cue must be audible in phone A's screen recording.
- [ ] Shot 8 uses only skeletons, charts, and code. No video of people from the recording day appears, even blurred.

## After filming

- [ ] Edit, add the voice-over, export at 1080p.
- [ ] Watch it once end to end with the sound on.
- [ ] Put the file in the team folder and submit it with the report.
