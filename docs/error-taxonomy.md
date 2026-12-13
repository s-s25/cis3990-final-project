# FormCoach Error Taxonomy

**Status:** draft for the team to confirm before Milestone 2 data collection. The IDs below are already built into the app (`FormError` in `FormCoachCore`), so changing an ID means changing that code too.

## Rules

- A rep has **zero or more** errors. Zero means correct.
- When a rep has several errors, the app speaks only the one with the lowest priority number. Safety-related errors come first.
- Viewpoint columns are **hypotheses** for the viewpoint study, not findings.
- Numeric cutoffs are starting points for human labelers. Tune them after both labelers compare the first sets.

## Squat

| Priority | ID | Error | Label it when | Borderline: don't label | Spoken cue | Front | Side |
|---|---|---|---|---|---|---|---|
| 1 | `squat_knee_valgus` | Knees caving in | A knee visibly moves inside the line from hip to foot during the descent or ascent | A brief wobble of a few centimeters that corrects itself | "Push your knees out" | Good | Poor |
| 2 | `squat_forward_lean` | Excessive forward lean | At the bottom, the torso is closer to horizontal than vertical, or the chest drops toward the thighs | A moderate lean with a neutral back, which is normal in deep squats | "Keep your chest up" | Poor | Good |
| 3 | `squat_heels_lift` | Heels lifting | A heel visibly leaves the floor at any point | A shift of weight with the heel still down | "Keep your heels down" | Poor | Moderate |
| 4 | `squat_insufficient_depth` | Insufficient depth | At the lowest point, the hip crease stays clearly above the top of the knee | Hip crease level with the knee, which counts as adequate | "Go a little lower" | Poor | Good |

## Push-up

| Priority | ID | Error | Label it when | Borderline: don't label | Spoken cue | Front | Side |
|---|---|---|---|---|---|---|---|
| 1 | `pushup_hips_sag` | Hips sagging | Hips drop clearly below the line from shoulder to ankle | A slight natural curve that stays steady through the rep | "Lift your hips" | Poor | Good |
| 2 | `pushup_hips_pike` | Hips piked | Hips rise clearly above the line from shoulder to ankle | A small rise only at the very top of the rep | "Lower your hips" | Poor | Good |
| 3 | `pushup_elbow_flare` | Elbows flaring | At the bottom, the upper arms sit close to 90° from the torso | About 45–70° from the torso, which is acceptable | "Tuck your elbows" | Good | Poor |
| 4 | `pushup_partial_rom` | Partial range of motion | At the bottom, the elbows don't reach about 90°, or the arms don't straighten at the top | Elbows at about 90° with the chest slightly above the floor | "Go all the way down" | Moderate | Good |

## Sit-up

| Priority | ID | Error | Label it when | Borderline: don't label | Spoken cue | Front | Side |
|---|---|---|---|---|---|---|---|
| 1 | `situp_neck_pull` | Pulling on the neck | Hands are behind the head and the head is visibly pulled forward, chin toward chest, ahead of the torso | Hands touching the head with the neck staying neutral | "Relax your neck" | Moderate | Moderate |
| 2 | `situp_feet_lift` | Feet lifting | A foot visibly leaves the floor during the rep | Toes shifting with the heel still down | "Keep your feet down" | Poor | Good |
| 3 | `situp_partial_rom` | Incomplete range of motion | The torso doesn't get close to upright at the top, or the shoulders don't return to the floor | Torso a little short of vertical, with the elbows reaching the knees | "Come all the way up" | Moderate | Good |

## Rule-based baseline

The app checks every finished rep against these rules (`FormRules` in `FormCoachCore`), speaks the cue for the highest-priority error found, and saves every verdict with the set. This is the baseline the trained classifier is compared with in Milestone 3.

- Each verdict is **present**, **absent**, or **can't tell**, matching the labels.
- `squat_heels_lift` is switched off and always reports **can't tell**. On the team's first side-view sets (November 10) it flagged all 24 reps while the heels stayed flat in the video.
- An error is only judged from the views rated Good or Moderate above. From a Poor view it's always **can't tell**. Squat depth is the one exception: it's judged from the front using the 3D knee angle, to test whether 3D landmarks recover what the image hides.
- It's also **can't tell** when the joints a rule needs were visible in less than half of the rep's frames.
- Side views measure in the image. Front views use MediaPipe's 3D landmarks, since a head-on camera loses depth.
- An error must last at least 0.2 s within the rep. Depth and range checks use the deepest or highest point held for 0.1 s.
- Thresholds are starting estimates in `FormRuleThresholds`, saved in each set's `ruleConfig`. Tune them against the labels and record changes here.

| ID | Judged from | Flagged when | Starting threshold |
|---|---|---|---|
| `squat_knee_valgus` | Front | A knee sits inside the line from its hip to its ankle | 0.06 shoulder widths (was 0.2 until December 12, 2026; see `fixes-on-t01.md`) |
| `squat_forward_lean` | Side | Torso angle from vertical | Over 45° |
| `squat_heels_lift` | Off | Heel-to-toe line rises above its flattest angle in the rep | Over 12°, too noisy so far |
| `squat_insufficient_depth` | Side | Thigh still above horizontal at the deepest point | Over 20° |
| `squat_insufficient_depth` | Front | 3D knee angle doesn't close far enough at the deepest point | Over 85°; caught 6 of 6 shallow reps on December 12 |
| `pushup_hips_sag` | Side | Hip below the line from shoulder to ankle | 0.07 body lengths |
| `pushup_hips_pike` | Side | Hip above that line | 0.08 body lengths |
| `pushup_elbow_flare` | Front | Upper arm angle from the torso, in the plane of the back, near the bottom | Over 55° (was 75° until December 12, 2026; see `fixes-on-t01.md`) |
| `pushup_partial_rom` | Side (both until December 12, 2026) | Elbow doesn't bend below the bottom limit, or doesn't straighten past the top limit | 100° and 150° (was 155° until December 12, 2026) |
| `situp_neck_pull` | Both | Hands within reach of the head, and the neck bends forward from the torso | Wrist within 0.25 m of the nose; over 35° beyond the rep's most neutral point |
| `situp_feet_lift` | Side | Ankle rises off its resting height | 0.15 shin lengths |
| `situp_partial_rom` | Both | Torso doesn't get high enough at the top, or low enough at the bottom | 60° and 25° above horizontal |

The front-view sit-up rules, front-view squat depth, and `pushup_elbow_flare` depend on MediaPipe's 3D estimates, and the front-view sit-up rules assume the phone is level. Expect those to be the least reliable.
