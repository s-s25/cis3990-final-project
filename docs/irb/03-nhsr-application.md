# Not Human Subjects Research (NHSR) application: draft answers

Submit in eIRB (<https://apps.research.upenn.edu/irb>; the NHSR form is linked from <https://irb.upenn.edu/?p=388>). Penn doesn't publish the form's questions, so these answers are organized by the questions a determination turns on. Paste the matching answer into whatever field asks for it.

Answer every question truthfully as asked. The IRB decides the outcome; these answers describe the project, they don't argue for a result.

## Project title

FormCoach: On-Device Exercise Form Feedback (CIS 3990 course project)

## People

| Role | Person |
|---|---|
| Faculty contact or PI, if the form requires one | [INSTRUCTOR NAME, TITLE, DEPARTMENT, EMAIL] |
| Students | Stephen Schmidt, [PENN EMAIL]; Andrew Chelimo, [PENN EMAIL] |
| Department | Computer and Information Science, School of Engineering and Applied Science |

## Short description

FormCoach is a final project for CIS 3990: Mobile and IoT Computing, Fall 2026. Two undergraduates built an iPhone app that runs a pose-estimation model on the camera feed, counts repetitions of squats, push-ups, and sit-ups, and flags common form mistakes. The course asks each team to build a mobile system and evaluate it. To train a small classifier and test the app, we want to record about 6 to 10 adult volunteers doing these exercises.

## Purpose of the activity

The purpose is educational: to complete a graded course project and practice building and evaluating a mobile sensing system. The project compares two ways of detecting form mistakes in the app (hand-written rules and a small trained classifier) and measures the app's speed, memory, and battery use on a phone.

## Is it designed to develop or contribute to generalizable knowledge?

It is not intended to. The results describe how well this app works. They will appear in a course report and an in-class demonstration on December 2, 2026. We don't plan to publish, present outside the course, or release the data.

The project does have a stated question (does a trained classifier detect form mistakes better than rules, and at what cost on the phone). The question is about the software, not about the people recorded. We mention it because Penn's guidance says course projects that test a hypothesis should be brought to the IRB.

## Does it involve interaction or intervention with living people?

Yes. Each volunteer attends one session of about 45 minutes with one of the two students. They are asked to do squats, push-ups, and sit-ups in front of a phone: some as they normally would, some with their best form, and some with a mild, deliberate mistake such as a shallow squat. They choose how many repetitions to do, rest when they like, and can skip anything.

## What information is collected, and is it identifiable?

| Data | Identifiable? | Handling |
|---|---|---|
| Body landmarks: the positions of 33 points on the body in each frame | No image; filed under a code such as `P13` | Kept after the course in de-identified form |
| Video of the exercises, only if the person agrees | Yes, it shows the person | Seen only by the two students, for labeling. Stored in Penn Box. Deleted by December 31, 2026 |
| A key matching names to codes | Yes | Kept separately so a person can withdraw. Destroyed when the videos are deleted |
| Signed consent forms | Yes | Kept separately from the data |

No health information, demographic details, or sensitive information is collected. No information comes from records.

## Who are the participants?

Adults aged 18 or older, recruited by direct personal invitation from among the students' friends and classmates. No children, no patients, no one who reports an injury or condition that makes exercise unsafe. No payment and no course credit.

## Risks

Mild muscle fatigue or soreness, as in an ordinary workout, and a small chance of a strain. The second risk is loss of confidentiality of the video.

## Funding and other factors

- No funding or sponsor.
- No drugs, devices under FDA regulation, or medical procedures. The app gives exercise feedback and makes no medical claims.
- No protected health information; HIPAA does not apply.
- Conducted only at Penn, by Penn students.

## What we're asking

A determination of whether this course project is human subjects research. If it is, we'll submit an Initial application; our faculty contact has agreed to serve as PI. [CONFIRM WITH INSTRUCTOR BEFORE KEEPING THIS SENTENCE]

## Attachments to offer

- `05-consent-form.md` (as Word)
- `06-recruitment-message.md`
- `07-session-script.md`
