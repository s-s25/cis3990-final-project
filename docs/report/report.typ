// FormCoach final report. Build: typst compile docs/report/report.typ
// Draft markers: #todo[...] renders in red. Search for "todo[" before submitting; none may remain.

#let navy = rgb("#1B2A4A")
#let teal = rgb("#2A9D8F")
#let draft = true
#let todo(body) = if draft { box(fill: rgb("#FDECEA"), inset: (x: 3pt, y: 1pt), radius: 2pt, text(fill: rgb("#B3261E"), size: 0.9em)[TODO: #body]) }

#set document(title: "FormCoach: On-Device Exercise Form Feedback", author: ("Stephen Schmidt", "Andrew Chelimo"))
#set page(paper: "us-letter", margin: (x: 1in, y: 1in), numbering: "1")
#set text(font: "Linux Libertine G", size: 10.5pt, lang: "en")
#set par(justify: true, leading: 0.62em)
#set heading(numbering: "1.1")
#show heading: set text(fill: navy)
#show heading.where(level: 1): it => { v(0.6em); it; v(0.2em) }
#show link: set text(fill: teal)
#show raw: set text(size: 0.92em)
#set table(stroke: (x, y) => if y == 0 { (bottom: 0.7pt + navy) } else { (bottom: 0.3pt + luma(200)) }, inset: (x: 5pt, y: 3.5pt))
#show table.cell.where(y: 0): set text(weight: "bold")
#show figure.caption: set text(size: 0.92em)

#align(center)[
  #text(size: 17pt, weight: "bold", fill: navy)[FormCoach: On-Device Exercise Form Feedback] \
  #v(0.3em)
  #text(size: 11pt)[Stephen Schmidt and Andrew Chelimo] \
  #text(size: 10pt, fill: luma(90))[CIS 3990: Mobile and IoT Computing, Fall 2026 · University of Pennsylvania]
]

#v(0.5em)
#block(inset: (x: 2em))[
  *Abstract.* FormCoach is an iPhone app that counts squats, push-ups, and sit-ups and flags form mistakes as they happen, entirely on the phone. It runs MediaPipe's pose model on the camera feed, finds each rep with a small state machine, and judges the rep two ways: with hand-written joint-angle rules, and with a 43 KB convolutional network running in Core ML. We asked how much a trained classifier gains over rules, and at what cost on the phone. The pipeline runs at 20 to 30 pose results per second on an iPhone 16 Pro Max and gives feedback about 72 ms after a rep ends. The classifier adds under a millisecond per rep. Because only the two of us could be recorded, we built a simulator that turns our own recorded reps into new people with known form errors, filmed by a virtual phone, and we fitted its noise to real recordings. On unseen simulated people the trained models reach a macro-F1 of 0.91 to 1.00 against 0.07 to 0.71 for the rules. Most of that gap comes from the rules declining to judge errors their camera view can't show: on the reps they do judge, the rules nearly match the models, except on front-view push-ups. On real reps, models trained only on simulation did no better than the rules. #todo[one sentence with the cross-person result from December 12: train on one of us, test on the other.]
]

= Introduction

Bodyweight exercises need no equipment, which makes them the first strength training most people do alone. Without a coach, though, people rarely know whether their form is right. Shallow squats, sagging hips in a push-up, and pulling on the neck in a sit-up reduce the benefit and, over many reps, raise the risk of injury. A trainer fixes these with a short spoken cue right after the rep. A phone propped against a wall has everything needed to do the same: a camera, enough compute for real-time pose estimation, and a speaker.

Doing this well is a mobile systems problem as much as a modelling one. The camera sees a noisy, partly occluded 2D view of a 3D body; some mistakes can't be seen from some angles; and everything has to fit in a phone's time, memory, and battery budget. Running on the device also keeps workout video private and works without a network.

We set out to answer one question: *how much does a small trained classifier improve on hand-written joint-angle rules for detecting form errors, and what does it cost on the phone?* Along the way we asked a second one the proposal listed as a goal: which errors can be seen from the front, where a user can watch the screen, and which need a side view?

Our contributions:

- *A working iPhone app* (Section 3) that counts reps and gives spoken and visual feedback for three exercises and ten form errors, with both the rules and a Core ML classifier judging every rep. It records everything a set produces, so any set can be replayed through the app's own code on a Mac.
- *A simulator* (Section 5) that builds new people from our recorded reps, puts in form errors with exact labels, films them with a virtual phone at chosen angles, and adds MediaPipe-like errors fitted to real recordings. We also measure how close it gets to real data.
- *An evaluation* (Section 6) of rep counting, rules versus models, front versus side views, camera placement, quantization, and on-device cost, with every model tested on people it didn't train on.

= Related work

*Pose estimation on phones.* BlazePose @bazarevsky2020blazepose, available as MediaPipe's Pose Landmarker, finds 33 body landmarks in real time on a phone, in Lite, Full, and Heavy sizes. It gives each landmark in the image and as a rough 3D position in metres. Apple's Vision framework offers a similar body-pose API. These models say where the joints are, not whether the movement is right, which is the part we build.

*Exercise form assessment.* Pose Trainer @chen2020posetrainer ran pose estimation on recorded exercise video and compared joint angles with heuristics and reference performances. Later work learned to detect form errors from data: Fitness-AQA @parmar2022fitnessaqa assesses workout form from video, and EC3D @zhao2022ec3d collects 3D poses of exercises done with deliberate errors and generates corrective feedback. Most of this work runs offline on a desktop GPU over recorded video and doesn't report the latency, memory, or energy a phone would face.

*Synthetic training data for pose tasks.* Rendering or animating synthetic people is a common answer to scarce labeled data in human pose and action recognition @varol2017surreal. Our simulator works one level higher: it never renders pixels. It perturbs real landmark trajectories and simulates the pose estimator's errors directly, which is cheap enough to run on a laptop in minutes.

*Commercial products.* Camera-based fitness systems count reps and give some form feedback, but usually rely on dedicated hardware or cloud processing and don't say how accurate their feedback is.

#figure(
  {
    set text(size: 8.5pt)
    let stage(label, sub) = box(stroke: 0.8pt + navy, radius: 3pt, inset: (x: 5pt, y: 4pt), width: 62pt, align(center)[*#label* \ #text(fill: luma(80))[#sub]])
    let arrow = box(baseline: -10pt, text(fill: teal, size: 12pt)[→])
    stack(dir: ltr, spacing: 3pt,
      stage("Camera", "30 fps, 720p"), arrow,
      stage("Pose", "MediaPipe, 33 points"), arrow,
      stage("Smoothing", "One Euro"), arrow,
      stage("Rep counter", "state machine"), arrow,
      stage("Judge rep", "rules + CNN"), arrow,
      stage("Feedback", "voice, overlay"),
    )
  },
  caption: [The app's pipeline. Every stage after the camera runs on each frame; judging and feedback run once per rep. Raw poses go to the CNN, smoothed ones to the rules.],
) <pipeline>

= System

== App and pipeline

FormCoach is a native iOS app (Swift, SwiftUI, AVFoundation; 5,500 lines of Swift). @pipeline shows the pipeline. The front camera streams 720p frames at 30 fps. Each frame goes to MediaPipe's Pose Landmarker (Tasks 1.2.2) in live-stream mode, Heavy model on the GPU by default; a frame arriving while the previous one is still being processed is dropped rather than queued, so latency doesn't grow. Landmarks are smoothed with a One Euro filter @casiez2012oneeuro, which removes jitter at rest while keeping up with fast movement.

Everything that doesn't touch hardware lives in a Swift package, `FormCoachCore`: the filter, the rep counter, the rules, the classifier's feature code, and the set file format. It has 83 unit tests and builds on macOS, which matters for Section 3.5.

== Counting reps

Each exercise and view has one signal that moves through a rep. From the side it's a joint angle in the image: the knee for squats, the elbow for push-ups, the hip for sit-ups. From the front, where those angles are foreshortened, it's a vertical distance in the image divided by shoulder width: hips to ankles for squats, shoulders to wrists for push-ups. A state machine reads the signal as progress from the start position (0) to a full rep (1): it leaves rest at 0.25, needs to reach 0.45 to count, and finishes at 0.18 on the way back. The start position is learned, not fixed, because it depends on the person and the camera: it follows the signal at rest and drifts slowly so the user can shift their stance.

Three fixes came from testing on our own sets. Side-view push-ups count only while the torso is within 35° of horizontal; before this, getting into and out of the plank counted as reps. A rep that lasts over 15 s is dropped and the start position learned again, which unstuck the counter after a jump in the signal. And a rep that turns back down before reaching the start position ends at the turnaround, so partial-range sets aren't merged into one long rep.

== Judging form: rules

We defined ten errors (@errors) with labelling criteria, borderline cases, a priority, and a spoken cue. The rules judge each finished rep on the smoothed landmarks and give each error one of three verdicts: *present*, *absent*, or *can't tell*. A rule says can't tell when the view can't show its error (knee valgus from the side, forward lean from the front), when the joints it needs were visible in under half the rep's frames, or when it's switched off. Side views measure in the image; front views use MediaPipe's 3D landmarks for depth, since a head-on camera can't see how far the knees bend. An error must last 0.2 s to count, which ignores single-frame spikes.

#figure(
  table(columns: (auto, 1fr, auto, auto), align: (left, left, center, center),
    table.header[Exercise][Errors, in priority order][Rules: front][Rules: side],
    [Squat], [knee valgus, forward lean, heels lifting, insufficient depth], [valgus, depth (3D)], [lean, depth],
    [Push-up], [hips sagging, hips piked, elbows flaring, partial range], [flare, range], [sag, pike, range],
    [Sit-up], [pulling on the neck, feet lifting, partial range], [neck, range], [neck, feet, range],
  ),
  caption: [The ten form errors, and the ones the rules judge from each view. Heel lift is switched off: on our first side-view sets it flagged all 24 reps while the heels stayed flat.],
) <errors>

After each rep the app speaks the cue for the highest-priority present error ("Push your knees out", "Lift your hips"), colours the skeleton overlay, and shows the cue on screen. The same cue isn't repeated within 8 seconds; a different one is spoken right away.

== Judging form: trained classifier

The classifier sees each rep as a sequence. From every frame we compute 96 features: 10 joint angles (knees, hips, elbows, shoulders, ankles) from the image and the same 10 from the 3D landmarks, torso tilt in both, how far the hips sit off the shoulder-to-ankle line, knee-to-ankle width ratios, heel lift, hip height, wrist-to-ear distance, a neck angle, mean visibility, and the positions of 13 key joints relative to the hips, in the image and in 3D. Lengths are divided by torso or shoulder length, so the features don't depend on the person's size or distance from the camera. Gaps where no pose was found are filled from neighbouring frames, and each rep is resampled to 32 frames from its start to its end. A flag says whether the view is front or side, so one model serves both views.

We compare two small networks, one multi-label model per exercise:

- an *MLP* on 124 summary features (each frame feature's minimum, maximum, mean, and value at the deepest point), with one hidden layer of 64 units;
- a *1D CNN* on the 32-frame sequence, with two convolutions of width 5 and 48 channels, pooled by mean and maximum (35,284 parameters).

Both are trained in PyTorch with a loss that ignores can't-tell labels and weights the rarer present labels. For the phone, the CNN is exported to Core ML with normalization and the sigmoid built in, and quantized to 8-bit weights (43 KB). The app computes the same 96 features in Swift on the *raw* landmarks, since that's what training used, and a unit test checks them against Python on a fixture set: the largest difference is $7.6 times 10^(-6)$, one float32 step. A setting chooses whether the rules or the model drives the feedback. Both always run, and both are saved.

== Recording and replay

Every set can be saved as a JSON file holding each frame's 33 image and 3D landmarks with visibility, the reps the counter found, every rule verdict and model probability, the settings, and a runtime summary: frame rate, inference time, dropped frames, thermal state, battery, and memory. Video is optional and stays on the phone. A command-line tool, `formcoach-replay`, runs saved sets through the app's own smoothing, counter, rules, and model on a Mac. Every threshold change was tested this way on all recorded sets before going to the phone, and the simulator (Section 5) depends on it: simulated sets are written in the same format and judged by exactly the app's code.

The analysis side (Python; 3,700 lines) includes a browser-based labelling tool that plays a set's video with its skeleton overlaid, one rep at a time, and shows the other phone's view of the same rep next to it; an agreement script (Cohen's $kappa$ per error); and the dataset, training, simulation, fidelity, and export scripts. Data is always split by person, never by rep or set.

= Data

== Who we recorded, and why only us

Our proposal planned 8 to 10 participants. That plan met two obstacles. The first was recruiting: when we asked friends to be filmed doing push-ups for a class project, the most common answer was some version of "and where exactly does that video go?" — a fair question to put to an app whose main selling point is that nothing leaves the phone, and one that turned out to be easier to answer in a README than over dinner. The second was ours: recording people outside the team needed approval from Penn's IRB. The instructor suggested an expedited application, and we drafted the documents (consent form, recruitment message, session script), but we chose not to apply. Between the required human-subjects training, the application, and then recording and labelling video for ten people, it would have taken most of the time left for building the system.

So the only people recorded are the two of us, coded T01 and T02. That is the project's biggest limitation, and it shaped the rest of the design: we record both of us with two phones at once to get the most out of each rep, we test every model on the person it didn't train on, and we built the simulator in Section 5 to stretch two people's motion into many. Video never enters the repository or the training machine; it stays in a restricted team folder and is deleted by December 31, 2026. No name appears in the data, only the codes.

== Recording protocol

On November 10, T01 recorded 11 sets from a single phone: squats from the front and side, push-ups and a sit-up from the side. We used 8 of them; the rest were setup, aborted attempts, and a set with a second person walking through the frame.

#todo[December 12 recording: replace this paragraph with what actually happened.] On December 12 we recorded both of us with two phones filming each set at once, one from the front (an iPhone 16 Pro Max, the app's intended setup) and one from the side. Each phone runs the app independently; the sets are paired afterwards by start time, and a cross-correlation of each view's hip or shoulder height refines the alignment to within 20 ms. A pair is labelled once, from the side view where most errors are clearest, and the labels carry over to the front view. That gives every front-view rep a label judged from the better view, which is what the viewpoint study needs. Per person: a natural set first, then a correct set, one deliberate set of 5 reps per error, and natural and correct sets of 8 reps, for each exercise.

#figure(
  table(columns: 6, align: (left, center, center, center, center, center),
    table.header[Person][Sets][Reps][Labelled usable][Present labels][Agreement ($kappa$)],
    [T01], [#todo[n]], [#todo[n]], [#todo[n]], [#todo[n]], [#todo[κ]],
    [T02], [#todo[n]], [#todo[n]], [#todo[n]], [#todo[n]], [#todo[κ]],
  ),
  caption: [Real data. Agreement is Cohen's $kappa$ between the two labellers on a shared subset, averaged over errors.],
) <data>

= Simulation

Two people can't show a model the range of bodies, tempos, and camera placements it will meet. Rendering synthetic video would be expensive and would then need the pose model to run on it. Instead, our simulator works directly on landmarks: it builds new people from our recorded reps, puts in form errors with exact labels, and simulates the camera and the pose estimator's errors.

== Method

*Base motion.* Each simulated person is based on one of us, and each of their reps starts from one of that person's recorded side-view reps. In a side view, the image plane is the plane the exercise moves in, and the near side's image landmarks are MediaPipe's most reliable output, so the forward and vertical motion comes from the image, scaled to metres by the 3D torso length. The near side's limbs are copied onto the far side, and shoulder, hip, and stance widths come from the same person's front-view sets, where they lie in the image plane. Each rep runs from standing to standing. A base rep is rejected if it moves under 40°, has a tracking jump, or ends in a different pose than it started; our November sit-up set, which ended with T01 standing up, taught us that check.

*A new person.* Limb, torso, and width proportions are rescaled along the skeleton (±10%, height ±12%), tempo changes by 0.75 to 1.3×, the rep may be mirrored, and each person gets a natural forward lean, knee track, depth habit, and arm posture (half hold their arms out in front in a squat; half put their hands behind their head in a sit-up).

*Form errors.* With real labelled reps, half of the reps meant to show an error are real reps that showed it. The rest have it put in: depth and range errors replay the real rep turned around at 42 to 60% of its depth, so even shallow reps are made of real poses; lean, knee valgus, heel lift, hip sag and pike, elbow flare, feet lifting, and neck pull move joints, with the change growing toward the deepest point of the rep.

*The virtual phone* is placed in front of the person (0°) or beside them (±90°), with ±6° of placement error, at a chosen height and distance, in portrait for squats and landscape otherwise, and projects the skeleton into the frame. A placement set turns it 15, 30, or 45° toward the other view. Between the two views, jitter and visibility are blended from the front and side fits by how far the camera is turned; no real recording checks that blend.

*Estimator errors.* We fitted these to the real sets rather than guessing: image jitter, 3D jitter, and visibility for each joint group on the near and far side, per exercise and view. One effect surprised us. MediaPipe's 3D landmarks squeeze the range of motion toward the average pose: a real push-up's elbows read 170° to 49° in the image but 155° to 84° in 3D. We measured the share of the range the 3D landmarks keep (0.62 for side-view push-ups, 0.88 for side-view squats) and apply it. November had no front-view push-ups or sit-ups, so those borrow jitter and visibility from front-view squats and the range squeeze from their own side view.

Simulated sets are written in the app's set format and replayed through the app's code, and each counted rep is matched to the true rep containing its deepest point. A simulated person's code names the real person they're based on (`T02-S04`), so a model tested on T02 never trains on anyone built from T02.

== How close is it?

We compared simulated sets with T01's real ones in three ways: the noise itself, the gap between real and simulated reps feature by feature (the median over the 124 summary features of the difference in means divided by the pooled standard deviation), and a classifier trying to tell real reps from simulated ones (@fidelity).

#figure(
  table(columns: 5, align: (left, center, center, center, center),
    table.header[][Squat, side: v1][Squat, side: v2][Squat, front: v1][Squat, front: v2],
    [Shoulder spread in the image (real: 0.05 side, 0.68 front)], [0.38], [0.03], [0.66], [0.65],
    [Knee image jitter, share of torso length (real: 0.0018)], [0.0066], [0.0019], [], [],
    [Far-side knee visibility (real: 0.08)], [0.70], [0.09], [], [],
    [Feature gap, median standard deviations], [0.45], [0.33], [0.64], [0.68],
    [Features more than 1 SD apart], [19%], [13%], [39%], [39%],
    [Real-vs-simulated AUC], [0.96], [0.97], [1.00], [1.00],
  ),
  caption: [Simulated sets compared with T01's real November sets. v1 is the first version; v2 fixes the problems it exposed and is behind every simulated result in Section 6. The v2 noise was fitted on these same real sets, so its match is in-sample. #todo[add the out-of-sample check: fit on T01, compare with T02.]],
) <fidelity>

The comparison found a real bug. In version 1, people were turned to face the camera by their toes, and MediaPipe's 3D feet in one base set pointed 45° away from the shoulders, so about half of the "side" views were really three-quarter views (shoulder spread 0.38 against 0.05). It also found that image jitter was 3 to 10 times too high and the far side of the body far too visible. Version 2 fixes all three. The real-vs-simulated AUC stays near 1, because with 12 to 24 real reps and 124 features a classifier can always find some difference; the feature gap shows the progress better. The largest remaining gaps are arm posture (in T01's front-view sets the arms were held out in front, and simulated people vary) and knee width in the side-view 3D landmarks, which MediaPipe overstates.

= Evaluation

Unless noted, the phone is an iPhone 16 Pro Max running iOS 27, using the front camera at 720p, with the Heavy pose model on the GPU. Simulated results use version 2 of the simulator: 16 people built from T01's November reps, 544 sets and 3,296 reps, each person tested by models trained on the other 15. We leave simulated sit-ups out of the comparisons: all of their motion comes from one real half-rep, mirrored. *Every simulated number is a best case*: simulated errors are cleaner than real ones, and all of that motion comes from one person.

== Rep counting

#figure(
  table(columns: 5, align: (left, center, center, center, center),
    table.header[Exercise][View][Real (Nov. 10)][Real (Dec. 12)][Simulated],
    [Squat], [front], [12 / 12], [#todo[n]], [92.9%],
    [Squat], [side], [24 / 24], [#todo[n]], [100%],
    [Push-up], [front], [–], [#todo[n]], [97.6%],
    [Push-up], [side], [5 / 5], [#todo[n]], [99.8%],
    [Sit-up], [front], [–], [#todo[n]], [–],
    [Sit-up], [side], [–], [#todo[n]], [–],
  ),
  caption: [Rep counting. Real counts are reps counted over reps done, from video; simulated is the share of true reps counted, with extras counted against it. The November push-up count is after the plank-angle fix (7 counted live before it).],
) <counting>

The proposal's target was 95%. On real sets the counter missed nothing and counted nothing extra once the push-up fix was in. On simulated sets, side-view squats were counted perfectly and front-view squats were the weakest, at 93%.

Camera placement matters more than anything else we varied (@placement). Front-view squats hold near 90% up to 30° of turn, then collapse to 32% at 45°: the far hip and ankle fall below the counter's visibility cutoff, in the worst sets in every frame, so reps go uncounted. Push-ups lose counts gradually in both views, to 83 to 87% at 45°. Side-view squats stay perfect up to 30°. Because visibility between the two views is blended rather than measured, the 45° numbers are the least certain.

#figure(
  image("figures/placement.svg", width: 78%),
  caption: [Simulated rep counting by how far the camera is turned from its intended angle, for 6 people never used in training (96 sets, 960 reps). Counting accuracy is one minus the count error over the true reps, so extra reps count against it like missed ones.],
) <placement>

== Rules versus trained models

*Unseen simulated people.* @sim-f1 shows macro-F1 over each exercise's errors. The models are far ahead, but the comparison flatters them in a specific way: a rule that says can't tell counts as not flagging. The rules decline, by design, to judge an error from a view that can't show it, so knee valgus from the side and hip sag from the front score 0 for the rules and 0.99 to 1.00 for the models. Scored only on the reps they judged, the rules nearly match the models on squats from the front (0.96 against 0.91 to 0.93) and push-ups from the side (0.95 against 0.99 to 1.00). Front-view push-ups are the exception, and the cause there is the simulator rather than the rules. The elbow-flare rule judged every simulated flared rep and flagged none, because the flare the simulator adds never reaches the rule's 75° limit. The partial-range rule flagged 468 of 472 clean reps: from the front it reads the 3D elbow angle, and simulated front views borrow the side view's squeezed range. Neither could be checked before we had real front-view push-ups. #todo[check both rules on the December 12 front-view push-ups.]

*A rule fixed on real reps.* The push-up partial-range rule's lockout limit was 155°, and on T01's real side-view push-ups it flagged 2 of 5 straight-armed reps. The elbow angle in the image peaked at 162 to 168°, but a rep runs from just after one lockout to just as the arms lock again, so only a frame or two show it, and held for 0.1 s the angle was 153 to 158°. We lowered the limit to 150°, which flags none of the five.

#figure(
  table(columns: 6, align: (left, left, center, center, center, center),
    table.header[Exercise][View][Rules][Rules, judged][MLP][CNN],
    [Squat], [front], [0.48], [0.96], [0.93], [0.91],
    [Squat], [side], [0.43], [0.85], [0.96], [0.94],
    [Push-up], [front], [0.07], [0.14], [1.00], [1.00],
    [Push-up], [side], [0.71], [0.95], [1.00], [0.99],
  ),
  caption: [Macro-F1 on unseen *simulated* people (simulator v2). A rule's can't tell counts as not flagged; "Rules, judged" scores only the reps a rule gave a verdict on. Heel lift is switched off, so the rules never judge it.],
) <sim-f1>

*Real reps, simulation-trained models.* Run on T01's November reps the simulator didn't use, with labels taken from each set's intent, the simulation-trained models did no better than the rules. Of five deliberately shallow squats, video review found only two actually shallow, and all three methods flagged those two. On forward lean the rules flagged 5 of 6 deliberate reps, and both models 4. None of the three flagged any of 5 deliberate knee-valgus reps from the front. Version 1's MLP had flagged heel lift on 10 of 11 real squats with flat heels, because version 1's foot landmarks were far cleaner than real ones; that is what prompted fitting the noise in version 2. With 25 test reps from one person, this is a sanity check, not a result.

*Real reps, cross-person.* #todo[December 12 results from `train.py --sim`: each of us tested by models trained on the other, comparing rules, rules on judged reps only, real-only, sim-only, and sim+real training. Fill @cross.]

#figure(
  table(columns: 8, align: (left, left, center, center, center, center, center, center),
    table.header[Exercise][Tested on][Rules][Rules, judged][CNN real][CNN sim][CNN sim+real][MLP sim+real],
    [Squat], [T01], [#todo[]], [], [], [], [], [],
    [Squat], [T02], [], [], [], [], [], [],
    [Push-up], [T01], [], [], [], [], [], [],
    [Push-up], [T02], [], [], [], [], [], [],
    [Sit-up], [T01], [], [], [], [], [], [],
    [Sit-up], [T02], [], [], [], [], [], [],
  ),
  caption: [Macro-F1 on *real* reps of a person the models didn't train on. "Rules, judged" scores only the reps the rule gave a verdict on.],
) <cross>

== Front versus side

#todo[Replace with the December 12 paired-view table: per error, rules and model F1 from the front and from the side on the same reps.] On simulated people the trained models detect every error from both views with F1 of at least 0.93, except heel lift (0.73 to 0.87), including errors our taxonomy rated "poor" from that view: knee valgus from the side (0.99), hip sag and pike from the front (1.00). This says the simulated 3D landmarks carry the information, not that real ones do; how a model sees an error from the "wrong" view depends on how well the simulator models MediaPipe's depth error, and our fidelity check shows that's where the simulator is weakest. For squat depth from the front, real 3D knee angles at the bottom of T01's full squats (52° to 69°) matched the side view's (53° to 67°), so a front-view depth rule on the 3D angle is plausible; it flagged none of 12 full front-view squats.

== Cost on the phone

#figure(
  table(columns: 4, align: (left, center, center, left),
    table.header[Measure][Value][Target][Measured on],
    [Pose results per second, Heavy, GPU], [20–26 (median 23.6)], [20+], [6 sets, Nov. 10],
    [Pose results per second, Full, GPU], [30], [20+], [1 set, Nov. 10],
    [Pose inference, Heavy / Full], [25.3 / 15.7 ms], [], [same],
    [Rep end to feedback decision], [72 ms median, 86 ms max], [< 500 ms], [43 reps, Nov. 10],
    [CNN per rep, features + Core ML], [0.38 ms (Mac); #todo[phone]], [], [Dec. 11],
    [CNN size, int8 / fp32], [43 / 145 KB], [], [],
    [Quantization: decisions changed vs. PyTorch], [0 of 936], [< 2 points], [simulated reps],
    [Battery over 20 minutes], [#todo[%]], [report it], [#todo[Dec. 12]],
    [Peak memory], [#todo[MB]], [], [#todo[Dec. 12]],
    [Thermal state over 20 minutes], [#todo[]], [], [#todo[Dec. 12]],
  ),
  caption: [On-device cost on an iPhone 16 Pro Max (iOS 27). The camera delivers 30 frames per second; frames that arrive while the pose model is busy are dropped.],
) <cost>

The trained classifier is nearly free next to pose estimation: it runs once per rep, not per frame, and takes under a millisecond on a Mac, almost all of it computing features. Int8 quantization shrank it 3.3×, from 145 KB to 43 KB, without changing a single one of 932 decisions on simulated squat and push-up reps (one per rep and error). The pose model is where the budget goes. On Penn Action @zhang2013actemes clips, Heavy put 87% of squat landmarks within 10% of the annotated joint against 85% for Full and 81% for Lite, and took nearly twice as long as Full; on the phone Full kept up with the camera at 30 results per second and Heavy managed about 24. #todo[Lite on the phone, Dec. 12.]

= Discussion

*What the simulator is good for.* It made the project testable without a cohort: it found the counter's weakness on turned cameras, exposed the push-up lockout threshold, gave the models something to learn from, and let us test every stage on thousands of labelled reps. Building and checking it also taught us things about MediaPipe itself that we didn't know: the 3D landmarks squeeze the range of motion, overstate knee width from the side, and can point the feet 45° from the shoulders.

*What it isn't.* It can't produce motion we never did, so a model trained on it learns our habits. It reproduces the pose estimator's noise but not all of its biases, and the large simulated gains did not appear on real reps. That's why the result that matters is the cross-person test on real reps, and why we report simulated numbers only as best cases.

*Rules have an advantage we undervalued.* A rule that says "I can't see that from here" is honest in a way a classifier's probability isn't; scoring abstentions as misses makes the rules look worse than they are to a user, who simply hears nothing. #todo[revisit after the cross-person result: does the model win only on errors the rules abstain on?]

= Limitations

- *Two people.* Every real result comes from the two of us, both students, recorded in a few rooms with similar lighting and clothing. Results for anyone else are untested.
- *Acted errors.* Most error reps are deliberate, and deliberate errors are cleaner and more exaggerated than natural ones. Natural sets are reported separately where we have them.
- *One phone for cost.* Speed, battery, and memory come from one iPhone 16 Pro Max, a recent high-end model. The proposal's "mid-range phone" wasn't tested.
- *No Android app.* The proposal hoped for one; we built the full pipeline on iOS only.
- *The simulator's fidelity was fitted and checked on the same person*, until the December 12 data. #todo[update after the out-of-sample check.]

= Ethics and data handling

All recording was of the two authors, who consented by doing it. Video was used only to label reps; it never entered the repository, the documents, or the training machine, and it will be deleted by December 31, 2026. The data and code use participant codes, never names. Pose landmarks are far less identifying than video but not anonymous (a gait or a body's proportions can identify someone), so the landmark files are kept out of the repository too. Running entirely on the phone was a design goal for the same reason: a user's workout video never leaves their device. Before recording anyone else, a project like this needs IRB review; our drafted documents are in the repository for that purpose.

= Conclusion

FormCoach counts reps and gives spoken form feedback on a phone in real time, well within the latency target, and runs a trained classifier next to the rules for under a millisecond per rep. On simulated people the trained model is far better than the rules, mostly because it judges errors the rules won't from a given view. On real reps the picture is #todo[the cross-person result]. The most useful thing we built may be the tooling around the app: a recording format that captures everything, a replay tool that runs the app's exact code on any saved set, and a simulator we could measure against reality. With more people, the next steps are to train on real reps from many bodies, tune rule thresholds per view on real data, and test on mid-range phones.

#heading(numbering: none)[Code and reproduction]

The code is in the course repository on branch `feature/final-submission`. `README.md` covers building the app and the analysis environment; `docs/` holds the dated results each number here comes from: `m1-rep-segmentation-results.md`, `dataset-check.md`, `simulation-results.md`, `coreml-in-app.md`, and `recording-day.md`.

#bibliography("references.bib", style: "ieee")
