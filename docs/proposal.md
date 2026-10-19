# CIS 3990 Project Proposal for FormCoach: On-Device Exercise Form Feedback

**CIS 3990: Mobile and IoT Computing — Fall 2026**

**Team members:** Stephen Schmidt and Andrew Chelimo

## Background and motivation

Bodyweight exercises such as push-ups, squats, and sit-ups are the most accessible form of strength training: they need no equipment and are often the first exercises people do on their own. Without a coach, however, people rarely know whether their form is correct. Common mistakes (shallow squats, sagging hips in a push-up, pulling on the neck during a sit-up) reduce the benefit of the exercise and, over many repetitions, increase the risk of injury. Personal trainers fix this with immediate verbal cues, but most people work out alone.

A smartphone placed in front of the user is a natural replacement: it already has a camera, enough compute to run pose estimation in real time, and a speaker for spoken cues. Doing this well is a full Mobile/IoT system problem rather than just a model problem. The camera sees a noisy, partially occluded 2D projection of a 3D body; people differ in body proportions, clothing, and rooms; labels for "correct form" are ambiguous; and the whole pipeline must run within a tight latency, memory, and battery budget on the phone. Running fully on-device also keeps workout video private, since nothing leaves the phone, and lets the app work without a network connection.

## Related work

**Pose estimation on mobile.** BlazePose [1], available through Google's MediaPipe Pose Landmarker, estimates 33 body landmarks in real time on phones and comes in lite, full, and heavy variants that trade accuracy for speed. Apple's Vision framework provides a similar body-pose API on iOS. These models answer *where the joints are*, not *whether the movement is correct*, which is the part we build.

**Exercise form assessment.** Pose Trainer [2] applied pose estimation to recorded exercise videos and compared joint angles against heuristics and reference executions. Later work trained learned models to detect form errors: Fitness-AQA [3] targets workout form assessment from video, and EC3D [4] provides 3D pose data for exercises performed with deliberate errors, with models that generate corrective feedback. Most of this work runs offline on a desktop GPU, processes pre-recorded video, and does not report the on-device latency, memory, or energy that a real coaching app would face.

**Commercial products.** Camera-based fitness products (for example, systems that use a TV camera or a dedicated depth sensor) count reps and give some form feedback, but they typically rely on dedicated hardware or cloud processing, cover a fixed set of exercises, and do not disclose how accurate their feedback is.

**What we do differently.** We build an end-to-end system that runs entirely on a phone (native Android and iOS apps), gives per-rep spoken and visual feedback, and is evaluated as a mobile system: we measure form-error detection accuracy on unseen people *together with* latency, memory, and battery cost, and we study which form errors can be detected from a front-facing camera versus a side view.

## Project goals

**Research question.** How much does a small trained form classifier improve over hand-written joint-angle rules for detecting push-up, squat, and sit-up form errors, and what does that improvement cost in latency, memory, and battery once the full pipeline is optimized to run on a phone?

**Goals.**

1. **Working app on both platforms.** Native Android and iOS apps that run pose estimation on the live camera feed, count reps, detect form errors, and give per-rep feedback (spoken cue for the most important error, a colored skeleton and text overlay, and an end-of-set summary) for push-ups, squats, and sit-ups, with no network connection.
2. **Baseline vs. trained model.** A rule-based baseline using joint-angle thresholds, compared against a small trained classifier that operates on each rep's sequence of landmarks.
3. **On-device efficiency.** Measure how quantizing or compressing the classifier, and choosing the lite, full, or heavy pose model, affects accuracy, frame rate, latency, memory, and battery drain, including over a sustained 20-minute session where the phone may heat up and throttle.
4. **Camera viewpoint study.** Our target setup is a front-facing view (the phone in front of the user, so they can see the screen and adjust). Since some errors are only visible from the side, we will measure which errors are reliably detectable from the front, and fall back to a side view where needed (most likely for squats).

**What counts as success** (targets, to be refined after the first data collection):

- Rep counting accuracy of at least 95% across all three exercises.
- Form-error detection macro-F1 of at least 0.8 on participants not seen during training, with the trained model clearly outperforming the rule-based baseline.
- The full pipeline running at 20+ frames per second on a mid-range phone, with feedback delivered within 0.5 s of the end of each rep.
- A quantized classifier that loses less than 2 percentage points of accuracy relative to the full-precision model.
- A reported battery cost per 20-minute session and a front-vs-side detectability table for every error type.

## Preliminary proposed approach

**Pipeline.** Camera frames → pose estimation (33 landmarks per frame) → temporal smoothing → rep segmentation → per-rep form classification → feedback.

- **Pose estimation.** We will use MediaPipe Pose Landmarker on both Android and iOS so that both apps produce the same skeleton and can share one trained classifier. Landmarks are smoothed with a One Euro filter [5] to reduce jitter, and frames with low landmark confidence are ignored rather than used for feedback.
- **Rep segmentation.** A small state machine on a key joint angle per exercise (knee angle for squats, elbow angle for push-ups, hip/torso angle for sit-ups) detects the start, bottom, and end of each rep. Every later stage works per rep.
- **Features.** To be robust to body size and distance from the camera, we use joint angles and limb-length-normalized landmark positions rather than raw pixel coordinates.
- **Form errors (initial list).** Each exercise has 3–4 target errors, refined based on what is visible from the front:
  - *Squat:* insufficient depth, excessive forward lean, knees caving inward (front view), heels lifting.
  - *Push-up:* sagging or piked hips, partial range of motion, elbows flaring outward (front view).
  - *Sit-up:* incomplete range of motion, pulling on the neck, feet lifting off the floor.
- **Baseline.** Hand-written thresholds on joint angles at key points in the rep, based on standard coaching criteria (for example, hip below knee for squat depth).
- **Trained model.** A small classifier over each rep's feature sequence (a 1D convolutional network or a small recurrent network, with a simple multilayer perceptron on summary features as an intermediate comparison), trained in PyTorch and exported to LiteRT (TensorFlow Lite) so the same model runs on both platforms. We will then apply post-training quantization (int8 / float16) and measure its effect.
- **Feedback.** After each rep, the app speaks one cue for the highest-priority error (using Android TextToSpeech and iOS AVSpeechSynthesizer), colors the skeleton overlay, and updates the rep counter. A cool-down prevents repeating the same cue every rep.

**Data.** We will record our own data with an in-app recording mode that saves landmark sequences (not video) and labels, from roughly 8–10 consenting participants performing correct reps and deliberate versions of each error, from both front and side views. Each rep is labeled by both team members independently on a subset to check agreement. We will also examine public datasets (Penn Action [6] for squats, push-ups, and sit-ups; EC3D [4] for labeled squat errors) for pre-training or extra test data.

**Evaluation.** Accuracy is always reported on held-out participants, never on reps from people seen during training. We compare rules vs. trained model (macro-F1, per-error confusion matrices, rep-count error), pose model size (lite/full/heavy), quantized vs. full-precision classifiers, and front vs. side view. Efficiency is measured on at least one Android and one iOS device: frames per second, per-stage latency, peak memory, battery drain, and frame rate over a 20-minute session.

**Technologies.** Android: Kotlin, Jetpack Compose, CameraX, MediaPipe Tasks, LiteRT. iOS: Swift, SwiftUI, AVFoundation, MediaPipe Tasks, LiteRT (with Core ML as a possible comparison). Training and analysis: Python, NumPy, pandas, scikit-learn, PyTorch.

**Main risks.** (1) Many errors are hard to see from the front (squat depth, push-up hip sag), which is why the viewpoint study is a goal rather than an assumption. (2) Self-occlusion, loose clothing, and lighting degrade pose quality. (3) Deliberately acted errors may be exaggerated compared with natural ones, so we will include natural reps in the test set. (4) Building two native apps doubles the app work; we will build the full pipeline on Android first and port the shared model and logic to iOS once it is stable.

## Milestones and expected deliverables

| Timeline | Milestone | Expected deliverable |
|---|---|---|
| Oct 19 – Nov 1 | Feasibility and setup | MediaPipe pose running on live camera on Android and iOS with skeleton overlay; landmark recording mode; rep segmentation working for all three exercises; finalized error list and labeling guide; public datasets checked. |
| Nov 2 – Nov 15 | Initial prototype | Rule-based baseline with per-rep spoken and visual feedback on Android; first round of labeled data collected from participants in front and side views. |
| Nov 16 – Nov 29 | Development and evaluation | Trained and quantized classifier deployed on Android and iOS; experimental results for rules vs. trained model, pose model size, quantization, front vs. side view, and latency/memory/battery. |
| Dec 2 (report Dec 7) | Final demonstration | Completed apps on both platforms; live demo of a user doing push-ups, squats, and sit-ups with real-time feedback; final report with evaluation results. |

## References

1. V. Bazarevsky, I. Grishchenko, K. Raveendran, T. Zhu, F. Zhang, and M. Grundmann. *BlazePose: On-device Real-time Body Pose Tracking*. CVPR Workshop on Computer Vision for Augmented and Virtual Reality, 2020.
2. S. Chen and R. R. Yang. *Pose Trainer: Correcting Exercise Posture using Pose Estimation*. arXiv preprint, 2020.
3. P. Parmar, A. Gharat, and H. Rhodin. *Domain Knowledge-Informed Self-Supervised Representations for Workout Form Assessment*. ECCV, 2022.
4. Z. Zhao, S. Kiciroglu, H. Vinzant, Y. Cheng, I. Katircioglu, M. Salzmann, and P. Fua. *3D Pose Based Feedback for Physical Exercises*. ACCV, 2022.
5. G. Casiez, N. Roussel, and D. Vogel. *1€ Filter: A Simple Speed-based Low-pass Filter for Noisy Input in Interactive Systems*. CHI, 2012.
6. W. Zhang, M. Zhu, and K. G. Derpanis. *From Actemes to Action: A Strongly-supervised Representation for Detailed Action Understanding*. ICCV, 2013.
