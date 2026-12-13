# Initial application: draft answers, page by page

On November 30, 2026, the instructor said to submit this as an expedited Initial application. Create it in eIRB (<https://apps.research.upenn.edu/irb>) as an Initial submission. The application itself serves as the protocol; Penn says most social-behavioral studies don't need a standalone protocol document.

Pages and field names follow Penn's published guidance, which describes the older HSERA layout. eIRB may label them differently. Don't leave any field blank; write "N/A" where a field doesn't apply.

## Screener: review level

Penn's advice to students: don't stress over the category, the IRB makes the final call, and "if in doubt, select the expedited application by responding that none of the exempt categories apply." An exempt application submitted for non-exempt research may have to be redone as a full application.

**Answer that no exempt category applies, then select expedited categories 4 and 6.** This matches the instructor's direction to apply as expedited.

| Option | Fit |
|---|---|
| Exempt category 3 (benign behavioral intervention with adults, recorded by audio or video) | Possible, but 45 minutes of exercise may not count as "brief" and "harmless" |
| Expedited category 4 (data collected by noninvasive procedures; the federal list names moderate exercise) | Fits |
| Expedited category 6 (data from video recordings made for research) | Fits |

The category wording above is from the federal lists as I recall them. Check it against the text shown in the eIRB screener before choosing.

## Basic Info

| Field | Answer |
|---|---|
| Protocol title | FormCoach: On-Device Exercise Form Feedback |
| Brief description | See "Abstract" below; paste the same text |
| Hospital sites | No |
| Type of research | Social and behavioral |

The title must match the consent form exactly.

## Personnel

| Field | Answer |
|---|---|
| Principal Investigator | Mingmin Zhao, Assistant Professor, Computer and Information Science (mingminz@cis.upenn.edu) |
| Other investigators | Stephen Schmidt (student, schmidt9@engineering.upenn.edu) and Andrew Chelimo (student, chelimo@engineering.upenn.edu). Give both edit permission |
| Study contact | Stephen Schmidt (student) |
| Responsible org | [CIS DEPARTMENT ORG CODE: ask the CIS department office. Do not use 2100] |
| Financial interests or intellectual property | None |
| CITI training | All three people need Human Participants Research training. Upload completion reports under Additional Documents if eIRB shows any as incomplete |

Tell the departmental approver for that org the submission is coming, so it isn't left waiting.

## Bio/HRPP or Soc page

| Field | Answer |
|---|---|
| Clinical trial | No |
| Cancer-related research | No |
| Medical information disclosure (PHI) | No |
| Out-of-state research | No |
| Primary focus | Sociobehavioral |
| Protocol interventions | Sociobehavioral |
| All drug, device, radiation, specimen, and hospital-service questions | No or N/A |

**Study instruments.** There are no surveys or questionnaires. The instrument is the FormCoach iPhone app, written by the student investigators. During each exercise set it records, for every camera frame, the positions of 33 body landmarks estimated by Google's MediaPipe Pose Landmarker running on the phone. If the participant agrees, it also saves video of the set. Sessions take place in a private room or quiet indoor space on Penn's campus. The session script and three eligibility questions are attached.

**Group modifications.** N/A. All participants follow the same procedure. There is no randomization.

**Method for assigning subjects to groups.** N/A.

**Administration of surveys and/or processes.** One session of about 45 minutes per participant, run in person by one of the two student investigators, who operates the phone. Video and landmark files are moved from the phone to Penn Box the same day and deleted from the phone.

**Data management.** Each participant is given a code (for example `P13`). The code, not the name, is entered in the app and attached to all files. A key linking names to codes is kept in a separate Penn Box folder that only the two students and the PI can open. Video is identifiable and is stored only in Penn Box. Video and the key are deleted by December 31, 2026. After that, the landmark files and form labels are de-identified. No identifiable data is shared outside the research team.

## Sponsor

| Field | Answer |
|---|---|
| Business administrator | [CIS DEPARTMENT BUSINESS ADMINISTRATOR, if the field is required] |
| Funding sponsor | None. Unfunded course project |
| Regulatory, IND, and industry sponsor | Leave blank |
| Project funding | No |

## Centers (sites)

N/A. Single site, Penn only.

## Protocol

**Abstract.** FormCoach is an iPhone app, built by two undergraduates for CIS 3990: Mobile and IoT Computing, that uses on-device pose estimation to count repetitions of squats, push-ups, and sit-ups and to flag common form mistakes. This study records up to 12 adult volunteers performing these exercises in a single 45-minute session each. The app saves body-landmark coordinates and, with the participant's agreement, video. The two students label each repetition for form mistakes from the video, train a small classifier on the landmark data, and compare it with hand-written rules. Data is coded, video is deleted by December 31, 2026, and results are reported only in aggregate.

**Overall objectives.** (1) Collect labeled examples of correct and incorrect exercise repetitions from several people. (2) Measure how accurately the app counts repetitions and detects form mistakes for people it wasn't trained on. (3) Compare a rule-based method with a trained classifier.

**Primary outcome variables.** Repetition-count accuracy; form-mistake detection accuracy (macro-F1) on participants held out from training; agreement between the two labelers (Cohen's kappa).

**Secondary outcome variables.** Which mistakes can be detected from a front view compared with a side view.

**Background.** People who exercise without a coach often can't tell whether their form is correct. Phone-based pose estimation (BlazePose, available as MediaPipe Pose Landmarker) locates body joints in real time but doesn't judge movement quality. Prior work on exercise form assessment (Pose Trainer; Fitness-AQA; EC3D) mostly runs offline on recorded video. No public dataset has labeled form mistakes for all three exercises, so the project needs its own recordings.

**Study design.** Single-session observational data collection with no control group. Each participant performs three exercises, each filmed from the front and from the side. For each exercise and view there are three short sets: natural (no instruction), correct (best form), and deliberate (a mild, named mistake, such as a shallow squat). Sessions run on Penn's campus between approval and December 2026.

**Study duration.** About 45 minutes per participant, in one visit, with no follow-up. The study runs from approval until December 31, 2026, when identifiable data is deleted.

**Resources necessary for human research protection.** The two student investigators built the app, have tested it on themselves, and will have completed CITI Human Participants Research training. The faculty PI supervises. Each session is run by one student in a room with clear floor space and an exercise mat. Both students follow the attached session script, and any change to the procedure is submitted as a modification first.

## Populations

| Field | Answer |
|---|---|
| Target population | Healthy adults aged 18 or older who are comfortable doing bodyweight exercise |
| Subjects enrolled by Penn researchers | 12 |
| Subjects enrolled by non-Penn researchers | 0 |
| Vulnerable populations (children, prisoners, pregnant persons targeted) | None targeted |
| Internet or social media recruitment | No public posts. Direct messages to people the investigators know |
| Compensation | None |

**Accrual.** The goal is 6 to 10 completed sessions; up to 12 may be enrolled to allow for withdrawals. Each student invites people they know personally.

**Key inclusion criteria.** Age 18 or older. Able to do squats, push-ups, and sit-ups without pain. Able to read and understand the English consent form.

**Key exclusion criteria.** Under 18. A current injury, recent surgery, or a medical condition for which the person has been advised not to exercise. Pain during any of the three exercises. These exclusions are for safety. Pregnancy alone is not an exclusion; the eligibility questions ask only whether the person has been advised not to exercise.

**Populations vulnerable to undue influence.** Most participants will be Penn students who know the investigators. To keep participation voluntary: the invitation says clearly that declining is fine; there is no payment or course credit; the investigators hold no authority over anyone invited; and participants are told their decision won't affect their standing with the University or their relationship with the investigators. Students in a course where either investigator is a teaching assistant or grader will not be invited.

**Subject recruitment.** Each student investigator sends the attached message individually, by text or direct message, to friends and classmates whose contact details they already have. No flyers, mailing lists, or public posts. Interested people receive the consent form to read before scheduling.

## Procedures

**Procedures.**

1. *Invitation.* The person receives the recruitment message and, if interested, the consent form.
2. *Arrival and consent (about 5 minutes).* The investigator goes through the consent form, answers questions, and asks the three eligibility questions. The participant signs, chooses whether to allow video, and gets a copy.
3. *Code.* The investigator assigns a code and records it in the key.
4. *Demonstration (about 5 minutes).* The investigator explains the session. Mistakes are demonstrated only after the natural sets, so they don't shape how the person moves.
5. *Recording (about 30 minutes).* For each of squats, push-ups, and sit-ups, from the front and from the side:
   - a natural set of up to 8 to 10 repetitions;
   - a correct set of up to 8 to 10 repetitions;
   - a deliberate set of about 5 repetitions of each named mistake, performed slowly and mildly.

   That is about 30 to 45 repetitions per exercise per view. The participant chooses the number, may do fewer, may use an easier variation such as knee push-ups, rests between sets, and may skip any exercise or mistake. The investigator stops the set if the participant reports pain. Spoken coaching in the app is turned off.
6. *End.* The investigator confirms the video choice again and reminds the participant how to withdraw.
7. *After the session.* Files are moved to Penn Box and deleted from the phone the same day.

The named mistakes are: for squats, shallow depth, leaning forward, knees moving inward, and heels lifting; for push-ups, sagging hips, raised hips, flared elbows, and partial range; for sit-ups, partial range, hands pulling on the head, and feet lifting.

| Field | Answer |
|---|---|
| Drug affecting the central nervous system | No |
| Deception | No |
| International research | No |
| Sensitive research information | No |
| Tissue or specimens; genetic testing; limited datasets | No or N/A |

**Analysis plan.** The two students independently label each repetition for each mistake (present, absent, or can't tell) using the video, and agreement is measured with Cohen's kappa. Participants are split into training and test groups by person. A small neural-network classifier is trained on landmark sequences in Python (PyTorch, scikit-learn) and compared with hand-written joint-angle rules using macro-F1 and per-mistake confusion matrices. Results are reported in aggregate.

**Subject confidentiality.** Files carry a code, never a name. The name-to-code key and signed consent forms are stored apart from the data, in a Penn Box folder limited to the two students and the PI. Signed paper forms are scanned into that folder the same day, and the paper is shredded. Video is stored only in Penn Box and on the recording phone until transfer, which happens the same day. Video is never placed in the project's code repository, shared, or shown in the report or demo. Video and the key are deleted by December 31, 2026. Landmark files contain coordinates only, with no image.

**Subject privacy.** Sessions take place in a private room or quiet space with only the participant and one investigator present. Participants wear their own exercise clothing. The camera records only during sets, and the participant can see when it is recording.

**Data disclosure.** None. No participant data is given to anyone outside the research team.

**Protected health information.** None collected. Identifiers collected: name and signature on the consent form, and full-body video including the face.

## Consent

**Consent process, overview.** One of the student investigators obtains written consent in person at the start of the session, before any recording. The person will already have received the form with the invitation. The investigator explains the purpose, what is recorded, the optional video, the risks, and the right to stop or withdraw, and answers questions. The participant signs and receives a copy. Video is a separate, optional choice on the form.

| Field | Answer |
|---|---|
| Children and adolescents | Not enrolled |
| Adults not competent to consent | Not enrolled |
| Waiver of consent | No waiver requested |

## Risk / Benefit

**Potential study risks.** (1) Mild muscle fatigue or soreness, as after an ordinary workout. (2) A small chance of a muscle or joint strain, including from the deliberate mistakes. This is reduced by excluding people with injuries or pain, by having mistakes performed slowly and mildly, by letting participants choose repetitions, rest, and skip anything, and by stopping if anything hurts. (3) Loss of confidentiality of the video, reduced by coding, restricted Penn Box storage, and deletion by December 31, 2026.

**Potential study benefits.** No direct benefit to participants. The project may help the students build an app that gives people useful feedback on exercise form.

**Alternatives.** The alternative is not to take part.

**Data and safety monitoring.** Not required; the study is minimal risk. The investigators will report any injury or data incident to the PI and the IRB promptly.

**Risk/benefit assessment.** The risks are no greater than those of ordinary exercise and everyday video recording, and are reasonable given the educational value of the project.

## Confirmation: documents to upload

- [ ] Consent form, in Penn's Word template (`05-consent-form.md`)
- [ ] Recruitment message (`06-recruitment-message.md`)
- [ ] Session script and eligibility questions (`07-session-script.md`)
- [ ] CITI completion reports for anyone eIRB shows as incomplete
- [ ] Cover letter listing these documents, if the form asks for one

After you click "I Accept", save the confirmation code. The PI approves the submission in eIRB, then the department approver, and only then does the IRB receive it.
