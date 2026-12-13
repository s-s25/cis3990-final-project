// FormCoach final report. Build: typst compile docs/report/report.typ

#let navy = rgb("#1B2A4A")
#let teal = rgb("#2A9D8F")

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
#show table: set par(justify: false)
#show figure.caption: set text(size: 0.92em)

#align(center)[
  #text(size: 17pt, weight: "bold", fill: navy)[FormCoach: On-Device Exercise Form Feedback] \
  #v(0.3em)
  #text(size: 11pt)[Stephen Schmidt and Andrew Chelimo] \
  #text(size: 10pt, fill: luma(90))[CIS 3990: Mobile and IoT Computing, Fall 2026 · University of Pennsylvania] \
  #v(0.2em)
  #text(size: 10pt)[Code: #link("https://github.com/s-s25/cis3990-final-project/tree/submission")[github.com/s-s25/cis3990-final-project] · Demo video: #link("https://drive.google.com/file/d/1WDhPeHzleWMpkk1u1-N6mePg39xZyztw/view")[Google Drive]]
]

#v(0.5em)
#block(inset: (x: 2em))[
  *Abstract.* FormCoach is an iPhone app that counts squats, push-ups, and sit-ups and flags form mistakes as they happen, entirely on the phone. It runs MediaPipe's pose model on the camera feed, finds each rep with a small state machine, and judges the rep two ways: with hand-written joint-angle rules, and with a 43 KB convolutional network running in Core ML. We asked how much a trained classifier gains over rules, and at what cost on the phone. The pipeline runs at about 22 pose results per second with MediaPipe's largest model on an iPhone 16 Pro Max and gives feedback about 72 ms after a rep ends; the classifier adds about 2 ms per rep. Because only we could be recorded, we built a simulator that turns our own recorded reps into new people with known form errors, filmed by a virtual phone, and we fitted its noise to real recordings. On unseen simulated people the trained models reach a macro-F1 of 0.92 to 1.00 against 0.00 to 0.71 for the rules, mostly because the rules decline to judge errors their camera view can't show. We then tested on 152 real reps recorded a month after the simulator was fitted. That first test found real failures: the counter found only 9 of 21 front-view push-ups, because the carpet hid the hands, and the knee-valgus rule missed all 8 deliberate reps. We fixed both on those same sets (21 of 21 and 8 of 8), so those are development numbers, not a test. The simulation-trained models, which never saw these reps, did not beat the rules overall: the CNN caught every knee-valgus and elbow-flare rep, but missed every shallow side-view squat the rules caught and raised false heel-lift alarms on 7 of 8 clean squats. Last, we tested everything once on the second author's 53 reps, recorded after every fix on a different phone. The counter found all 53 but counted 10 extra, mostly while sitting down for sit-ups or getting up after them. A CNN trained also on T01’s real reps told lifted heels from flat ones (5 of 8 caught, no false alarms) where the simulation-only CNN flagged nearly every squat, and it now ships in the app; both CNNs flagged elbow flare on every correct front-view push-up.
]

= Introduction

Bodyweight exercises need no equipment, which makes them the first strength training most people do alone. Without a coach, though, people rarely know whether their form is right. Shallow squats, sagging hips in a push-up, and pulling on the neck in a sit-up reduce the benefit and, over many reps, raise the risk of injury. A trainer fixes these with a short spoken cue right after the rep. A phone propped against a wall has everything needed to do the same: a camera, enough compute for real-time pose estimation, and a speaker.

Doing this well is a mobile systems problem as much as a modeling one. The camera sees a noisy, partly occluded 2D view of a 3D body; some mistakes can't be seen from some angles; and everything has to fit in a phone's time, memory, and battery budget. Running on the device also keeps workout video private and works without a network.

We set out to answer one question: *how much does a small trained classifier improve on hand-written joint-angle rules for detecting form errors, and what does it cost on the phone?* Along the way we asked a second one the proposal listed as a goal: which errors can be seen from the front, where a user can watch the screen, and which need a side view?

Our contributions:

- *A working iPhone app* (Section 3) that counts reps and gives spoken and visual feedback for three exercises and ten form errors, with both the rules and a Core ML classifier judging every rep. It records everything a set produces, so any set can be replayed through the app's own code on a Mac.
- *A simulator* (Section 5) that builds new people from our recorded reps, puts in form errors with exact labels, films them with a virtual phone at chosen angles, and adds MediaPipe-like errors fitted to real recordings. We also measure how close it gets to real data.
- *An evaluation* (Section 6) of rep counting, rules versus models, front versus side views, camera placement, quantization, and on-device cost, with every model tested on simulated people it didn't train on, on real reps recorded a month after the simulator was built, and on a second person held out until every fix was made.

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

FormCoach is a native iOS app (Swift, SwiftUI, AVFoundation; 7,500 lines of Swift with tests). It opens as a coach: the user picks an exercise and where the phone is, a drawn guide shows where to put the phone, a hint asks them to step back if their body doesn't fit the frame, and after each set a summary lists the reps, each rep's verdicts from both judges, the most common error, and a tip. A research mode adds the recording controls we used to collect data. @pipeline shows the pipeline. The front camera streams 720p frames at 30 fps. Each frame goes to MediaPipe's Pose Landmarker (Tasks 1.2.2) in live-stream mode, Heavy model on the GPU by default; a frame arriving while the previous one is still being processed is dropped rather than queued, so latency doesn't grow. Landmarks are smoothed with a One Euro filter @casiez2012oneeuro, which removes jitter at rest while keeping up with fast movement.

Everything that doesn't touch hardware lives in a Swift package, `FormCoachCore`: the filter, the rep counter, the rules, the classifier's feature code, and the set file format. It has 114 unit tests and builds on macOS, which matters for Section 3.5.

== Counting reps

Each exercise and view has one signal that moves through a rep. From the side it's an angle in the image: the knee for squats, the elbow for push-ups, and for sit-ups the torso's rise off the floor. From the front, where those angles are foreshortened, it's a vertical distance in the image divided by shoulder width: hips to ankles for squats, shoulders to elbows for push-ups, shoulders to hips for sit-ups. Each side of the body counts when its two joints are visible, and the visible sides are averaged, so a turned camera that hides the far leg doesn't stop the count; a frame with one side visible is skipped when the shoulders look narrow against the torso, as when someone walks past side-on. A state machine reads the signal as progress from the start position (0) to a full rep (1): it leaves rest at 0.25, needs to reach 0.45 to count, and finishes at 0.18 on the way back. The start position is learned, not fixed, because it depends on the person and the camera: it follows the signal at rest and drifts slowly so the user can shift their stance.

Most of these choices came from testing on our own sets. In November: side-view push-ups count only while the torso is within 35° of horizontal, so getting into and out of the plank isn't a rep; a rep that lasts over 15 s is dropped and the start position learned again; and a rep that turns back down before reaching the start position ends at the turnaround, so partial-range sets aren't merged into one long rep. The December sets led to the rest (Section 6.1): front-view push-ups follow the elbows because the carpet hid the hands, side-view sit-ups follow the torso because the hip angle needs a knee that often left the frame, and front-view sit-ups count only while a knee is raised above the hips, so sitting down and getting up aren't reps.

== Judging form: rules

We defined ten errors (@errors) with labeling criteria, borderline cases, a priority, and a spoken cue. The rules judge each finished rep on the smoothed landmarks and give each error one of three verdicts: *present*, *absent*, or *can't tell*. A rule says can't tell when the view can't show its error (knee valgus from the side, forward lean from the front), when the joints it needs were visible in under half the rep's frames, or when it's switched off. Side views measure in the image; front views use MediaPipe's 3D landmarks for depth, since a head-on camera can't see how far the knees bend. An error must last 0.2 s to count, which ignores single-frame spikes.

#figure(
  table(columns: (auto, 1fr, auto, auto), align: (left, left, center, center),
    table.header[Exercise][Errors, in priority order][Rules: front][Rules: side],
    [Squat], [knee valgus, forward lean, heels lifting, insufficient depth], [valgus, depth (3D)], [lean, depth],
    [Push-up], [hips sagging, hips piked, elbows flaring, partial range], [flare], [sag, pike, range],
    [Sit-up], [pulling on the neck, feet lifting, partial range], [neck, range], [neck, feet, range],
  ),
  caption: [The ten form errors, and the ones the rules judge from each view. Heel lift is switched off: on our first side-view sets it flagged all 24 reps while the heels stayed flat. Push-up range is judged only from the side: from the front, the 3D elbow angle made every full push-up look partial (Section 6.2).],
) <errors>

After each rep the app speaks the cue for the highest-priority present error ("Push your knees out", "Lift your hips"), colors the skeleton overlay, and shows the cue on screen. The same cue isn't repeated within 8 seconds; a different one is spoken right away.

== Judging form: trained classifier

The classifier sees each rep as a sequence. From every frame we compute 96 features: 10 joint angles (knees, hips, elbows, shoulders, ankles) from the image and the same 10 from the 3D landmarks, torso tilt in both, how far the hips sit off the shoulder-to-ankle line, knee-to-ankle width ratios, heel lift, hip height, wrist-to-ear distance, a neck angle, mean visibility, and the positions of 13 key joints relative to the hips, in the image and in 3D. Lengths are divided by torso or shoulder length, so the features don't depend on the person's size or distance from the camera. Gaps where no pose was found are filled from neighbouring frames, and each rep is resampled to 32 frames from its start to its end. A flag says whether the view is front or side, so one model serves both views.

We compare two small networks, one multi-label model per exercise:

- an *MLP* on 124 summary features (each frame feature's minimum, maximum, mean, and value at the deepest point), with one hidden layer of 64 units;
- a *1D CNN* on the 32-frame sequence, with two convolutions of width 5 and 48 channels, pooled by mean and maximum (35,284 parameters).

Both are trained in PyTorch with a loss that ignores can't-tell labels and weights the rarer present labels. For the phone, the CNN is exported to Core ML with normalization and the sigmoid built in, and quantized to 8-bit weights (43 KB). The app computes the same 96 features in Swift on the *raw* landmarks, since that's what training used, and a unit test checks them against Python on a fixture set: the largest difference is $7.6 times 10^(-6)$, one float32 step. A setting chooses whether the rules or the model drives the feedback. Both always run, and both are saved.

== Recording and replay

Every set can be saved as a JSON file holding each frame's 33 image and 3D landmarks with visibility, the reps the counter found, every rule verdict and model probability, the settings, and a runtime summary: frame rate, inference time, dropped frames, thermal state, battery, and memory. Video is optional and stays on the phone. A command-line tool, `formcoach-replay`, runs saved sets through the app's own smoothing, counter, rules, and model on a Mac. Every threshold change was tested this way on all recorded sets before going to the phone, and the simulator (Section 5) depends on it: simulated sets are written in the same format and judged by exactly the app's code.

The analysis side (Python; 3,900 lines) includes a browser-based labeling tool that plays a set's video with its skeleton overlaid, one rep at a time, and shows the other phone's view of the same rep next to it; an agreement script (Cohen's $kappa$ per error); and the dataset, training, simulation, fidelity, and export scripts. Data is always split by person, never by rep or set.

= Data

== Who we recorded, and why only us

Our proposal planned 8 to 10 participants. That plan met two obstacles. The first was recruiting: when we asked friends to be filmed doing push-ups for a class project, the most common answer was some version of "and where exactly does that video go?" — a fair question to put to an app whose main selling point is that nothing leaves the phone, and one that turned out to be easier to answer in a README than over dinner. The second was ours: recording people outside the team needed approval from Penn's IRB. The instructor suggested an expedited application, and we drafted the documents (consent form, recruitment message, session script), but we chose not to apply. Between the required human-subjects training, the application, and then recording and labeling video for ten people, it would have taken most of the time left for building the system.

So the only people we could record were the two of us, coded T01 and T02. Most of the data is T01’s. T02’s sets arrived after every fix in Section 6 had been made and both model candidates had been frozen, so they became the held-out test. Two people, one of them recorded far more than the other, is the project's biggest limitation, and it shaped the rest of the design: we built the simulator in Section 5 to stretch one person's motion into many, and we tested both the simulator and the models on real sets recorded a month after the simulator was fitted. Video never enters the repository or the Linux training machine; it stays on T01’s laptop and in a restricted team folder and is deleted by December 31, 2026. No name appears in the data, only the codes.

== Recording protocol

In November, T01 recorded 11 sets from a single phone: squats from the front and side, push-ups and a sit-up from the side. We used 8 of them; the rest were setup, aborted attempts, and a set with a second person walking through the frame.

In December, T01 recorded 23 sets alone with one phone, the iPhone 16 Pro Max with its front camera and the Heavy model on the GPU, saving video; front and side views were separate sets (@data). For each exercise came a natural set first (move as you normally would), then a correct set (best form), each from both views, then one deliberate set of about 5 reps per error, from the view the taxonomy rates best for it. The push-up partial-range set was skipped. Three recording slips were corrected before any analysis: two natural squat sets saved as correct, a hip-sag set that also had elbow flare ticked, and a push-up set saved as a squat set, which we dropped.

T02 recorded 8 sets on a newer phone, an iPhone 17 Pro Max, with MediaPipe's Full model and push-ups and sit-ups in portrait rather than landscape: correct squats from both views and lifted heels from the side, correct push-ups from the front, and sit-ups from the side with neck pull, partial range, and feet lifting. The correct sit-up set ended before any sit-ups, with the phone too close, and is left out. Natural sets, side-view push-ups, front-view sit-ups, and the other deliberate errors weren't recorded. Two sets had notes typed into the participant code; we reset it to T02 after checking the notes against the saved exercise and view.

The plan was for each of us to label the other's reps blind to the intended errors, and for both to label the natural sets so we could measure agreement. With T02’s sets arriving last, that did not happen. Instead, every set's rep count was checked by hand against its movement trace and the video frames, and form labels come from each set's instruction: a correct set has no errors, and a deliberate set has its intended error. That is weaker than labeling. A deliberate rep may not show its error clearly, a correct rep may show one anyway, and natural sets get no form labels at all.

#figure(
  table(columns: 6, align: (left, center, center, center, center, center),
    table.header[Exercise][Sets (front / side)][Reps][Natural][Correct][Deliberate],
    table.cell(colspan: 6, align: left)[_T01_],
    [Squat], [4 / 5], [61], [16], [16], [29],
    [Push-up], [3 / 4], [47], [16], [16], [15],
    [Sit-up], [2 / 5], [44], [14], [16], [14],
    [Total], [9 / 14], [152], [46], [48], [58],
    table.cell(colspan: 6, align: left)[_T02_],
    [Squat], [1 / 2], [24], [–], [16], [8],
    [Push-up], [1 / 0], [8], [–], [8], [–],
    [Sit-up], [0 / 3], [21], [–], [–], [21],
    [Total], [2 / 5], [53], [–], [24], [29],
  ),
  caption: [T01’s and T02’s December recordings. Reps are hand counts. T01’s deliberate errors: knee valgus (front), insufficient depth (front and side), forward lean, heel lift; elbow flare (front), hip sag, hip pike; feet lifting, partial range, pulling on the neck. T02’s: heel lift; pulling on the neck, partial range, feet lifting. T02’s aborted sit-up set is left out.],
) <data>

= Simulation

Two people can't show a model the range of bodies, tempos, and camera placements it will meet. Rendering synthetic video would be expensive and would then need the pose model to run on it. Instead, our simulator works directly on landmarks: it builds new people from our recorded reps, puts in form errors with exact labels, and simulates the camera and the pose estimator's errors.

== Method

*Base motion.* Each simulated person is based on one of us, and each of their reps starts from one of that person's recorded side-view reps. In a side view, the image plane is the plane the exercise moves in, and the near side's image landmarks are MediaPipe's most reliable output, so the forward and vertical motion comes from the image, scaled to metres by the 3D torso length. The near side's limbs are copied onto the far side, and shoulder, hip, and stance widths come from the same person's front-view sets, where they lie in the image plane. Each rep runs from standing to standing. A base rep is rejected if it moves under 40°, has a tracking jump, or ends in a different pose than it started; our November sit-up set, which ended with T01 standing up, taught us that check.

*A new person.* Limb, torso, and width proportions are rescaled along the skeleton (±10%, height ±12%), tempo changes by 0.75 to 1.3×, the rep may be mirrored, and each person gets a natural forward lean, knee track, depth habit, and arm posture (half hold their arms out in front in a squat; half put their hands behind their head in a sit-up).

*Form errors.* With real labeled reps, half of the reps meant to show an error are real reps that showed it. The rest have it put in: depth and range errors replay the real rep turned around at 42 to 60% of its depth, so even shallow reps are made of real poses; lean, knee valgus, heel lift, hip sag and pike, elbow flare, feet lifting, and neck pull move joints, with the change growing toward the deepest point of the rep.

*The virtual phone* is placed in front of the person (0°) or beside them (±90°), with ±6° of placement error, at a chosen height and distance, in portrait for squats and landscape otherwise, and projects the skeleton into the frame. A placement set turns it 15, 30, or 45° toward the other view. Between the two views, jitter and visibility are blended from the front and side fits by how far the camera is turned; no real recording checks that blend.

*Estimator errors.* We fitted these to the real sets rather than guessing: image jitter, 3D jitter, and visibility for each joint group on the near and far side, per exercise and view. One effect surprised us. MediaPipe's 3D landmarks squeeze the range of motion toward the average pose: a real push-up's elbows read 170° to 49° in the image but 155° to 84° in 3D. We measured the share of the range the 3D landmarks keep (0.62 for side-view push-ups, 0.88 for side-view squats) and apply it. November had no front-view push-ups or sit-ups, so those borrow jitter and visibility from front-view squats and the range squeeze from their own side view.

Simulated sets are written in the app's set format and replayed through the app's code, and each counted rep is matched to the true rep containing its deepest point. A simulated person's code names the real person they're based on (`T01-S04`), so with more than one real person a model can be tested on someone it never saw any version of.

== How close is it?

We compared simulated sets with T01’s real ones in three ways: the noise itself, the gap between real and simulated reps feature by feature (the median over the 124 summary features of the difference in means divided by the pooled standard deviation), and a classifier trying to tell real reps from simulated ones (@fidelity).

#figure(placement: auto,
  table(columns: 5, align: (left, center, center, center, center),
    table.header[][Squat, side: v1][Squat, side: v2][Squat, front: v1][Squat, front: v2],
    [Shoulder spread in the image (real: 0.05 side, 0.68 front)], [0.38], [0.03], [0.66], [0.65],
    [Knee image jitter, share of torso length (real: 0.0018)], [0.0066], [0.0019], [], [],
    [Far-side knee visibility (real: 0.08)], [0.70], [0.09], [], [],
    [Feature gap, median standard deviations], [0.45], [0.33], [0.64], [0.68],
    [Features more than 1 SD apart], [19%], [13%], [39%], [39%],
    [Real-vs-simulated AUC], [0.96], [0.97], [1.00], [1.00],
  ),
  caption: [Simulated sets compared with T01’s real November sets. v1 is the first version; v2 fixes the problems it exposed and is behind every simulated result in Section 6. The v2 noise was fitted on these same real sets, so its match is in-sample; @fidelity-dec checks it on new sets.],
) <fidelity>

The comparison found a real bug. In version 1, people were turned to face the camera by their toes, and MediaPipe's 3D feet in one base set pointed 45° away from the shoulders, so about half of the "side" views were really three-quarter views (shoulder spread 0.38 against 0.05). It also found that image jitter was 3 to 10 times too high and the far side of the body far too visible. Version 2 fixes all three. The real-vs-simulated AUC stays near 1, because with 12 to 24 real reps and 124 features a classifier can always find some difference; the feature gap shows the progress better. The largest remaining gaps are arm posture (in T01’s front-view sets the arms were held out in front, and simulated people vary) and knee width in the side-view 3D landmarks, which MediaPipe overstates.

*Out of sample.* The December sets were recorded a month after the noise was fitted and include the views November never recorded. @fidelity-dec compares them with the same version 2 simulation. Squats held up: the feature gap was 0.47 SD from the front and 0.74 from the side, close to the in-sample values. The two views the simulator had to guess were much worse. Real front-view push-ups were far less visible than simulated ones, because the carpet hid the hands, and in front-view sit-ups the simulated camera saw the torso almost end-on, with the shoulders 3.5 torso lengths wide in the image against 0.85 in reality. A classifier told real from simulated reps almost perfectly in every view.

#figure(
  table(columns: 5, align: (left, left, center, center, left),
    table.header[Exercise][View][Feature gap (SD)][AUC][Largest difference],
    [Squat], [front], [0.47], [1.00], [arm posture (wrist to ear)],
    [Squat], [side], [0.74], [1.00], [spread thin, none over 2.4 SD],
    [Push-up], [front], [1.42], [1.00], [visibility: hands hidden by carpet],
    [Push-up], [side], [0.90], [1.00], [visibility: near ankle at frame edge],
    [Sit-up], [front], [1.61], [0.97], [camera placement (shoulder spread)],
    [Sit-up], [side], [1.04], [1.00], [3D knee-to-ankle width],
  ),
  caption: [Simulator version 2, fitted on November sets, against T01’s December sets (out of sample). Feature gap is the median over 124 summary features, in pooled standard deviations; AUC is a real-versus-simulated classifier's, where 0.5 means indistinguishable.],
) <fidelity-dec>

= Evaluation

Unless noted, the phone is an iPhone 16 Pro Max running iOS 27, using the front camera at 720p, with the Heavy pose model on the GPU; T02’s sets used an iPhone 17 Pro Max with the Full model. Simulated results use version 3 of the simulator: version 2’s 16 people built from T01’s November reps (544 sets, 3,296 reps), replayed through the final app code, with each person tested by models trained on the other 15. Version 3 changes no simulated motion or noise, so Section 5’s fidelity checks apply to it unchanged. We leave simulated sit-ups out of the comparisons: all of their motion comes from one real half-rep, mirrored. *Every simulated number is a best case*: simulated errors are cleaner than real ones, and all of that motion comes from one person.

*Test first, then development.* T01’s December sets were first a test of the app as it stood when they were recorded; the "first test" numbers below report it. We then used the same sets to fix the counter and three rule thresholds. Every number measured after a fix is a development result: it shows the fix works on the data it was made for, not that it generalizes. The simulation-trained models never saw these reps, so for them the December sets remain a test. T02’s sets are the held-out test: they arrived after every fix had been made and both model candidates (Section 6.2) had been frozen, and we ran each once and changed nothing on them before writing this.

== Rep counting

#figure(
  table(columns: 7, align: (left, center, center, center, center, center, center),
    table.header[Exercise][View][T01, Nov.][T01, Dec.: first test][T01, Dec.: after fixes][T02: held out][Simulated],
    [Squat], [front], [12 / 12], [30 / 30], [30 / 30], [8 / 8, +1], [92.9%],
    [Squat], [side], [24 / 24], [31 / 31], [31 / 31], [16 / 16], [100%],
    [Push-up], [front], [–], [9 / 21], [21 / 21, +2], [8 / 8], [98.1%],
    [Push-up], [side], [5 / 5], [26 / 26], [26 / 26], [–], [99.8%],
    [Sit-up], [front], [–], [15 / 15, +4], [15 / 15], [–], [–],
    [Sit-up], [side], [–], [24 / 29, +3], [29 / 29, +2], [21 / 21, +9], [–],
  ),
  caption: [Rep counting. Real counts are reps counted correctly over reps done, checked by hand against each set's movement trace and frames; "+4" means 4 extra reps were counted that weren't there. "After fixes" is a development result: the fixes were made on these sets. T02’s sets were counted once, with the final counter, after every fix. Simulated is the share of true reps counted, with extras counted against it, using the final counter. The November push-up count is after the plank-angle fix (7 counted live before it); no November count changed with the December fixes.],
) <counting>

The proposal's target was 95%. On real squats and side-view push-ups the counter was exact in both sessions, 87 of 87 reps in December with nothing extra. The first test found two failures the simulator had not predicted. Front-view push-ups found only 9 of 21 reps: with the phone on a carpet, the pile hid the hands, MediaPipe's confidence in the right wrist reached the counter's 0.5 cutoff in only 12 to 45% of frames, and the counter needed both wrists. Sit-ups lost 5 of 29 side-view reps and counted 7 extra across both views, nearly all of them lying down at the start or getting up at the end.

The fixes followed from the causes. Front-view push-ups now follow the elbows, which were visible in 87 to 90% of frames, and count all 21 reps, with 2 extra while T01 got into position. Side-view sit-ups now follow the torso's rise off the floor, which needs only the shoulder and hip: the reps lost when the knee left the frame come back, and getting up no longer completes a rep. Front-view sit-ups count only while a knee is raised. All 44 sit-ups now count, with 2 extra while settling in. On simulated sets, side-view squats were counted perfectly and front-view squats were the weakest, at 93%, and every rep they missed was a deliberately shallow one. A smaller span would count those, but it added an extra rep to a real set when T01 walked to the phone, so we kept it.

*T02, held out.* With a different body, phone, pose model, and orientation, the counter found all 53 of T02’s reps, three of them the last sit-up of a set counted together with getting up. It also counted 10 extra, so by the simulation's measure it scored 97% on squats and push-ups but 57% on sit-ups. All 9 sit-up extras came before the first sit-up or after the last, as T02 sat down and settled in, propped on the hands, or got up and walked to the phone; the other was T02 walking up to the phone after the front squats. T01’s fixes stopped lying down and getting up from counting for T01, but T02 sat down and got up differently, so extra reps outside the exercise remain the counter's main failure on real sets. The fix is to count only once the person has settled into the exercise's starting position; we haven't made it, so that T02’s sets could stay a test.

Camera placement was the largest effect we measured in simulation (@placement). The first counter averaged both sides of the body and needed both visible; turned 45°, the far hip and ankle fall below the visibility cutoff, and front-view squats collapsed to 32%. Counting from whichever side is visible, and skipping one-sided frames where the shoulders look side-on, keeps front-view squats at 90 to 100% at every angle we tried, and front-view push-ups at 97 to 98% up to 30°. At 45° front-view push-ups count 83%, now by counting some reps twice rather than missing them. Side-view squats stay perfect up to 30°, and side-view push-ups lose counts gradually, to 87% at 45°. Because visibility between the two views is blended rather than measured, the 45° numbers are the least certain, and no real set was recorded with a turned camera.

#figure(
  image("figures/placement.svg", width: 78%),
  caption: [Simulated rep counting with the final counter, by how far the camera is turned from its intended angle, for 6 people never used in training (96 sets, 960 reps). Counting accuracy is one minus the count error over the true reps, so extra reps count against it like missed ones.],
) <placement>

== Rules versus trained models

*Unseen simulated people.* @sim-f1 shows macro-F1 over each exercise's errors. The models are far ahead, but the comparison flatters them in a specific way: a rule that says can't tell counts as not flagging. The rules decline, by design, to judge an error from a view that can't show it, so knee valgus from the side and hip sag from the front score 0 for the rules and 0.99 to 1.00 for the models. Scored only on the reps they judged, the rules beat the models on squats from the front (0.99 against 0.92 to 0.93) and nearly match them on push-ups from the side (0.95 against 1.00). Front-view push-ups are the exception, and the cause there is the simulator rather than the rules. Their one remaining rule, elbow flare, judged every simulated flared rep and flagged none, even at the lower limit we set on real reps below; on T01’s real flared reps it caught 2 of 5. The flare the simulator adds, elbows moved out by 8 to 14% of height, doesn't look like T01’s flare to the rule.

*Rules fixed on real reps.* The push-up partial-range rule's lockout limit was 155°, and on T01’s November side-view push-ups it flagged 2 of 5 straight-armed reps. The elbow angle in the image peaked at 162 to 168°, but a rep runs from just after one lockout to just as the arms lock again, so only a frame or two show it, and held for 0.1 s the angle was 153 to 158°. We lowered the limit to 150°, which flags none of the five. The December first test found three more problems, and we fixed them on those reps, so the rule columns for these errors in @real-check are development numbers. The knee-valgus rule flagged none of 8 deliberate reps: T01’s valgus measured 0.09 to 0.16 shoulder widths against a 0.2 limit, and clean front squats at most 0.03, so the limit is now 0.06. The elbow-flare rule flagged none of 5 flared reps: from the front, MediaPipe's 3D landmarks read the upper arm's angle low, with deliberate flare at 48 to 61° against a 75° limit and the correct set at 31 to 54°, so the limit is now 55°. The partial-range rule flagged every clean front-view push-up, because the 3D elbow angle bottomed out at 104 to 112° on full reps against a 100° limit; with no partial-range set recorded from the front to set a new limit on, the rule now judges range only from the side.

#figure(
  table(columns: 6, align: (left, left, center, center, center, center),
    table.header[Exercise][View][Rules][Rules, judged][MLP][CNN],
    [Squat], [front], [0.49], [0.99], [0.93], [0.92],
    [Squat], [side], [0.43], [0.85], [0.96], [0.94],
    [Push-up], [front], [0.00], [0.00], [1.00], [1.00],
    [Push-up], [side], [0.71], [0.95], [1.00], [1.00],
  ),
  caption: [Macro-F1 on unseen *simulated* people (simulator v3, final rules). A rule's can't tell counts as not flagged; "Rules, judged" scores only the reps a rule gave a verdict on. Heel lift is switched off, so the rules never judge it, and from the front the only push-up rule left is elbow flare.],
) <sim-f1>

*Real reps, November.* Run on T01’s November reps the simulator didn't use, with labels taken from each set's intent, the simulation-trained models did no better than the rules. Of five deliberately shallow squats, video review found only two actually shallow, and all three methods flagged those two. On forward lean the rules flagged 5 of 6 deliberate reps, and both models 4. None of the three flagged any of 5 deliberate knee-valgus reps from the front. Version 1’s MLP had flagged heel lift on 10 of 11 real squats with flat heels, because version 1’s foot landmarks were far cleaner than real ones; that is what prompted fitting the noise in version 2. With 25 test reps from one person, this is a sanity check, not a result.

*Real reps, December.* @real-check runs the simulation-trained models on T01’s December sets, which the simulator never saw, with labels from each set's instruction, next to the rules as they are after the fixes above. Sit-ups are left out, as in simulation. With 5 to 8 reps per cell this is a small test of one person, so we report counts rather than F1. For the models it is a test; for the three marked rule cells it is not. Three patterns are clear.

- *The CNN caught the errors the original rules missed.* It flagged all 8 knee-valgus reps from the front and all 5 flared push-ups, with no false alarms on clean reps. The rules caught valgus only after we lowered the limit on these same reps, and flare on 2 of 5 even then.
- *The models failed where the simulator was least like reality.* They missed all 5 shallow side-view squats the rules caught, flagged heel lift on 7 or 8 of 8 clean squats, as version 1 had in November, and flagged hip pike on every clean push-up. The CNN also flagged 5 of 8 full front-view squats as too shallow.
- *The rules abstained where they couldn't see.* On side-view push-ups the near leg was out of frame, its knee and ankle missing from most frames, so the hip rules said can't tell on every hip-sag and pike rep rather than guess. The CNN flagged 3 of 5 sagging reps; the MLP flagged none.

The natural sets have no labels, but one number stands out: the forward-lean rule flagged 7 of 8 of T01’s natural side-view squats and none of the correct ones. Whether that is T01’s habit or a strict threshold would take a labeler to say.

#figure(
  table(columns: 8, align: (left, left, center, center, center, center, center, center),
    table.header(
      table.cell(rowspan: 2)[Error], table.cell(rowspan: 2)[View],
      table.cell(colspan: 3)[Error reps flagged], table.cell(colspan: 3)[Clean reps flagged],
      [Rules], [MLP], [CNN], [Rules], [MLP], [CNN],
    ),
    [Forward lean], [side], [5/5], [5/5], [5/5], [0/8], [0/8], [0/8],
    [Insufficient depth], [side], [5/5], [0/5], [0/5], [0/8], [0/8], [0/8],
    [Insufficient depth], [front], [6/6], [4/6], [6/6], [0/8], [0/8], [5/8],
    [Knee valgus], [front], [8/8 #sym.dagger], [3/8], [8/8], [0/8 #sym.dagger], [0/8], [0/8],
    [Heel lift], [side], [off], [0/5], [0/5], [off], [8/8], [7/8],
    [Hip sag], [side], [c.t.], [0/5], [3/5], [c.t.], [0/8], [1/8],
    [Hip pike], [side], [c.t.], [5/5], [5/5], [1/1], [8/8], [8/8],
    [Elbow flare], [front], [2/5 #sym.dagger], [2/5], [5/5], [0/8 #sym.dagger], [0/8], [0/8],
    [Partial range], [front], [–], [–], [–], [c.t. #sym.dagger], [0/8], [0/8],
    [Partial range], [side], [–], [–], [–], [1/8], [0/8], [0/8],
  ),
  caption: [Simulation-trained models (simulator v3, candidate A) and the final rules on T01’s *real* December reps, labeled by each set's instruction. "Clean" reps come from the correct set in the same view. #sym.dagger: the rule's limit was set on these reps, so the cell is a development result; with the original limits these read 0/8 and 0/8 (valgus), 0/5 and 0/8 (flare), and 8/8 clean reps flagged (front partial range). c.t.: the rule said can't tell on every rep; for hip pike it judged 1 of 8 clean reps.],
) <real-check>

*Real reps, T02 (held out).* Before T02’s sets arrived we froze two sets of models. Candidate A is the simulation-trained models above. Candidate B trains on version 4 of the simulator, built the same way from all 78 of T01’s usable side-view reps from both days (38 of them showing real errors), with noise refitted to all of T01’s sets, together with T01’s 123 real labeled reps. B saw every T01 rep, so T02 is its only test. @t02-check runs both, once, on T02’s 32 squats and push-ups. T02 recorded only one deliberate squat or push-up error, heel lift, so most of the table counts false alarms on correct reps.

- *Real reps helped the CNN on someone new.* B's CNN caught 5 of T02’s 8 lifted-heel reps and flagged none of the 8 flat-heeled ones; A's flagged 7 and 8, so it couldn't tell them apart, as on T01. Across T02’s correct squats and push-ups, B's CNN raised 10 false flags against A's 23, the same number as the rules. The app now ships B's squat and push-up CNNs; int8 again changed none of their decisions (0 of 936).
- *Not every model improved.* B's MLP raised 25 false flags against A's 13, flagging heel lift on every front-view squat and forward lean on 7 of 8 side-view squats.
- *Two false alarms remain on correct reps.* Both CNNs flagged elbow flare on all 8 of T02’s correct front-view push-ups, and the rule on 2. At the bottom of those reps T02’s hands are set wide and, in portrait, the elbows reach the edges of the frame; whether that is flare would take a labeler to say. The forward-lean rule flagged all 8 of T02’s correct side-view squats, as it had 7 of 8 of T01’s natural ones.
- *The knee-valgus limit we lowered on T01 held.* It flagged none of T02’s 8 correct front-view squats, and neither depth rule flagged a correct squat.

Sit-ups have no correct reps on T02, since the correct set was the aborted one, and the app has no sit-up model, so we report only the rules' catches on the deliberate sets: feet lifting 4 of 5, partial range 3 of 8, and pulling on the neck 1 of 8.

#figure(
  table(columns: 7, align: (left, left, center, center, center, center, center),
    table.header(
      table.cell(rowspan: 2)[Reps], table.cell(rowspan: 2)[View], table.cell(rowspan: 2)[Rules],
      table.cell(colspan: 2)[Candidate A], table.cell(colspan: 2)[Candidate B],
      [MLP], [CNN], [MLP], [CNN],
    ),
    [Heel lift, lifted], [side], [off], [8/8], [7/8], [8/8], [5/8],
    table.cell(colspan: 7, align: left)[_Correct reps flagged for:_],
    [Heel lift], [side], [off], [7/8], [8/8], [6/8], [0/8],
    [Heel lift], [front], [off], [2/8], [0/8], [8/8], [0/8],
    [Forward lean], [side], [8/8], [0/8], [0/8], [7/8], [2/8],
    [Knee valgus], [front], [0/8], [0/8], [0/8], [0/8], [0/8],
    [Knee valgus], [side], [c.t.], [0/8], [7/8], [0/8], [0/8],
    [Insufficient depth], [both], [0/16], [0/16], [0/16], [0/16], [0/16],
    [Elbow flare], [front], [2/8], [0/8], [8/8], [3/8], [8/8],
    [Hip pike], [front], [c.t.], [4/8], [0/8], [1/8], [0/8],
    [Hip sag], [front], [c.t.], [0/8], [0/8], [0/8], [0/8],
    [Partial range], [front], [c.t.], [0/8], [0/8], [0/8], [0/8],
    [All false flags], [], [10], [13], [23], [25], [10],
  ),
  caption: [Both model candidates and the final rules on T02’s *real* squats and push-ups, tested once. Labels come from each set's instruction; "correct" reps come from T02’s correct sets. Only reps matched to a hand-counted rep are scored. c.t.: the rule said can't tell on every rep. Forward lean from the front, which nothing flagged, is left out.],
) <t02-check>

== Front versus side

T01 recorded squat depth from both views, which gives one direct real comparison: the rules flagged every shallow rep from both (6 of 6 from the front, on the 3D knee angle, and 5 of 5 from the side) and none of the full squats in either view's correct set. So a front-view depth rule on the 3D angle works on real reps, at least for one person's clearly shallow squats. Every other December error was recorded only from its best view, so the paired-view study the proposal planned rests on simulation. On simulated people the trained models detect every error from both views with F1 of at least 0.93, except heel lift (0.74 to 0.87), including errors our taxonomy rated "poor" from that view: knee valgus from the side (0.99), hip sag and pike from the front (1.00). This says the simulated 3D landmarks carry the information, not that real ones do; how a model sees an error from the "wrong" view depends on how well the simulator models MediaPipe's depth error, and our fidelity check shows that's where the simulator is weakest. For squat depth from the front, real 3D knee angles at the bottom of T01’s full squats (52° to 69°) matched the side view's (53° to 67°), so a front-view depth rule on the 3D angle is plausible; it flagged none of 12 full front-view squats.

== Cost on the phone

#figure(
  table(columns: 4, align: (left, center, center, left),
    table.header[Measure][Value][Target][Measured on],
    [Pose results per second, Heavy, GPU], [15–27 (median 22)], [20+], [T01’s 23 sets],
    [Pose results per second, Full, GPU], [30], [20+], [1 November set; T02’s 8 sets],
    [Pose inference, Full, T02’s phone], [12.1–12.8 ms], [], [T02’s 8 sets],
    [Pose inference, Heavy / Full], [26.6 / 15.7 ms], [], [December / November sets],
    [Rep end to feedback decision], [72 ms median, 78 ms 95th pct.], [< 500 ms], [142 reps],
    [Rep end to feedback, T02’s phone], [53–56 ms (set medians)], [< 500 ms], [T02’s 8 sets],
    [CNN per rep, features + Core ML], [2.0 ms median (phone), 0.38 ms (Mac)], [], [96 reps],
    [CNN size, int8 / fp32], [43 / 145 KB], [], [],
    [Quantization: decisions changed vs. PyTorch], [0 of 932 (A), 0 of 936 (B)], [< 2 points], [simulated reps],
    [Battery, unplugged, 30-minute session], [40% to 35%], [report it], [one session],
    [Peak memory], [403 MB (median 359)], [], [T01’s 23 sets],
    [Thermal state], [nominal throughout], [], [T01’s 23 sets],
  ),
  caption: [On-device cost on an iPhone 16 Pro Max (iOS 27), and on T02’s iPhone 17 Pro Max (iOS 27) where named. The camera delivers 30 frames per second; frames that arrive while the pose model is busy are dropped. Two of 142 feedback decisions took over 150 ms, the slowest 2.1 s, on a rep falsely counted while sitting down. iOS reports battery in 5% steps, so the battery figure is coarse; the planned 20-minute battery test was not run.],
) <cost>

The trained classifier is nearly free next to pose estimation: it runs once per rep, not per frame, and takes about 2 ms on the phone (0.38 ms on a Mac), almost all of it computing features, against about 27 ms of pose inference on every frame. Int8 quantization shrank it 3.3×, from 145 KB to 43 KB, without changing a single one of 932 decisions on simulated squat and push-up reps (one per rep and error). The pose model is where the budget goes. On Penn Action @zhang2013actemes clips, Heavy put 87% of squat landmarks within 10% of the annotated joint against 85% for Full and 81% for Lite, and took nearly twice as long as Full; on the phone Full kept up with the camera at 30 results per second and Heavy managed about 22. We didn't measure Lite on the phone. Over a 30-minute recording session the phone never left the nominal thermal state, and memory peaked at 403 MB.

= Discussion

*What the simulator is good for.* It made the project testable without a cohort: it found the counter's weakness on turned cameras, exposed the push-up lockout threshold, gave the models something to learn from, and let us test every stage on thousands of labeled reps. It also caught our own fixes' side effects before any real set could: switching front-view push-ups to the elbows first cut simulated partial-range reps from the count, then broke counting at 45° of turn, and both were fixed before the change shipped. Building and checking it also taught us things about MediaPipe itself that we didn't know: the 3D landmarks squeeze the range of motion, overstate knee width from the side, and can point the feet 45° from the shoulders.

*What it isn't.* It can't produce motion we never did, so a model trained on it learns our habits. It reproduces the pose estimator's noise but not all of its biases, and the large simulated gains did not appear on real reps. It also can't guess what it never saw: the two views November didn't record, front-view push-ups and sit-ups, were its worst matches a month later. That's why the result that matters is the test on real reps recorded after the simulator was fitted, and why we report simulated numbers only as best cases.

*Rules have an advantage we undervalued.* A rule that says "I can't see that from here" is honest in a way a classifier's probability isn't; scoring abstentions as misses makes the rules look worse than they are to a user, who simply hears nothing. On real reps the model didn't win only where the rules abstained. The CNN caught knee valgus and elbow flare that the original rules judged and missed, but it also confidently flagged heel lift on nearly every clean squat, and a user would rather hear nothing than "keep your heels down" after every good rep. The rules could be fixed by moving two numbers, but only because we had real reps to move them on. A model trained on real reps might keep the catches and lose the false alarms; candidate A learned from simulated people whose feet looked nothing like real ones. T02’s test points that way: candidate B, trained also on T01’s real reps, kept the heel-lift catches on someone new and lost the false alarms.

*A first test can only be used once.* The December sets were the first real test, and they found three counting failures and three rule limits that were wrong. Each was quick to fix, because the replay tool runs the app's own code on every saved set, and each fix was checked against every set we had and against simulation. But once the counter and rules were fixed on those sets, the sets could no longer test them. That's why the "after fixes" numbers are labeled as development results, and why T02’s sets were held back. They confirmed that the counter finds reps on a new body, phone, and pose model, and showed which fixes were fixes for T01 only: T02 sat down and got up for sit-ups in ways T01 hadn't, and all of T02’s correct front-view push-ups set off a flare flag.

= Limitations

- *Mostly one person.* Most real results come from T01, one student. T02’s held-out test is 7 sets and 53 reps, with no natural sets, side-view push-ups, front-view sit-ups, or correct sit-ups, and one deliberate squat or push-up error. Results for anyone else are untested.
- *Fixes tuned on the test.* The counter and rule fixes in Section 6 were made on the same December sets that measure them, so those numbers show the fixes work on the data they were made for. T02’s sets test them once, on 53 reps.
- *Labels from instructions, not labelers.* Form labels come from what each set asked for, not from someone watching each rep, and with 5 to 8 reps per error the real comparison is a small one.
- *Acted errors.* Most error reps are deliberate, and deliberate errors are cleaner and more exaggerated than natural ones. The natural sets have no form labels.
- *Two high-end phones for cost.* Speed, battery, and memory come mostly from one iPhone 16 Pro Max, with T02’s iPhone 17 Pro Max for the Full model. The proposal's "mid-range phone" wasn't tested, and the battery figure is coarse.
- *No Android app.* The proposal hoped for one; we built the full pipeline on iOS only.
- *The simulator doesn't pass for real.* Out of sample, a classifier told real December reps from simulated ones almost perfectly in every view (AUC 0.97 to 1.00), and the views November never recorded were the furthest off.

= Ethics and data handling

All recording was of the two authors, T01 and T02, who consented by doing it; a November set in which someone else walked through the frame was dropped. Video was used only to check rep counts and form. It never entered the repository, the documents, or the Linux training machine; it stays on T01’s laptop and in a restricted team folder, and it will be deleted by December 31, 2026. The one exception is the demo video, which shows only T01: it is shared by the link on the first page, and it will be deleted by the same date. The data and code use participant codes, never names. Pose landmarks are far less identifying than video but not anonymous (a gait or a body's proportions can identify someone), so the landmark files are kept out of the repository too. Running entirely on the phone was a design goal for the same reason: a user's workout video never leaves their device. Before recording anyone else, a project like this needs IRB review; our drafted documents are in the repository for that purpose.

= Conclusion

FormCoach counts reps and gives spoken form feedback on a phone in real time, well within the latency target, and runs a trained classifier next to the rules for about 2 ms per rep. On simulated people the trained model is far better than the rules, mostly because it judges errors the rules won't from a given view. On real reps the picture is mixed. The first test found the counter failing on front-view push-ups when the carpet hid the hands, and rule limits that missed T01’s real knee valgus and elbow flare; following the elbows and moving three limits fixed them on those sets. On T02, held out until then, the counter found all 53 reps but counted 10 extra while T02 sat down and got up, and a CNN trained also on T01’s real reps beat the simulation-only one, enough that the app now ships it. The simulation-trained models caught the errors the original rules missed but over-flagged others the simulator modeled poorly. Where the phone sits turned out to matter as much as which model judges the rep. The most useful thing we built may be the tooling around the app: a recording format that captures everything, a replay tool that runs the app's exact code on any saved set, and a simulator we could measure against reality. The next steps are to count only once the person is in position, train on real reps from many bodies, tune rule thresholds per view on real data, and test on mid-range phones.

#heading(numbering: none)[Code and reproduction]

The code is in our public repository, #link("https://github.com/s-s25/cis3990-final-project/tree/submission")[github.com/s-s25/cis3990-final-project], with its full history. The tag `submission` marks the commit we submitted. `README.md` covers building the app and the analysis environment. Each number here comes from a dated document in `docs/`, made by a script in `analysis/`:

- *Counting:* `m1-rep-segmentation-results.md`, `first-real-test.md`, and `fixes-on-t01.md`, scored by `real_counts.py`.
- *Simulation:* `simulation-results.md`. `pipelines/rebuild_sim_v3.sh` reruns every simulated number in Section 6 from the saved sets.
- *Models:* `model-candidates.md` and `coreml-in-app.md`. `sim_results.py` produces the real-rep check, and `pipelines/build_candidate_b.sh` builds candidate B.
- *T02:* `t02-results.md`. `t02_check.py` produces Table 8.
- *Data:* `recording-day.md` and `dataset-check.md`.

#bibliography("references.bib", style: "ieee")
