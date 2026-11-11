# FormCoach: Milestone 1 Plan (Feasibility and Setup)

**Goal:** a team research app on iPhone that runs MediaPipe pose on the live camera, draws a skeleton, counts reps for squats, push-ups, and sit-ups, and records synced landmarks and video. The milestone also delivers the finalized error list, the labeling guide, and the public dataset check.

**Why it matters now:** the proposal's Milestone 1 window closed Nov 1, and Milestone 2 ends Nov 15. Participant data collection in Milestone 2 cannot start until the recording mode and labeling guide exist, so those come first.

## Decisions

| Topic | Decision |
|---|---|
| Scope | All Milestone 1 deliverables: app features and written docs |
| Audience | Team research tool with a debug-style UI; demo polish comes later |
| Platform | iOS only, using the existing `FormCoach/` project; deployment target lowered from 27.0 to 26.0 |
| Pose engine | MediaPipe Pose Landmarker only, behind a small protocol |
| Camera | Selfie camera by default, with a rear-camera toggle |
| Export | One JSON file per set, available through Files and the share sheet |
| Video | Saved alongside landmarks, frame-aligned, opt-in per participant |
| Video retention | Kept in a private team folder for the semester, then deleted; never in git |
| Labeling | Two labelers, independently, in a Mac tool built in Milestone 2 |
| Rep segmentation bar | Live on device, measured on the team's own sets, aiming for 95% |
| Error labels | Multi-label per rep; sagging and piked hips are separate; each error has a cue priority |

### Defaults chosen without asking (say so to change any)

- **MediaPipe 1.2.2 through a local Swift package** (`FormCoach/Packages/MediaPipeBinaries`) that references Google's binaries by checksum. CocoaPods can't read this project format (`objectVersion` 90; the installed gem stops at 77), and Xcode rejects the remote MediaPipe package, even pinned by revision, because its manifest uses unsafe linker flags.
- **iPhone only.** The project currently also targets iPad and Vision; this drops them.
- **Bundle ID** `edu.upenn.cis3990.FormCoach`, replacing the generated placeholder.
- **Pose models:** all three `.task` files (float16, about 45 MB total) committed under the app target, so a fresh clone builds. `full` is the starting default, selectable in the app.
- **Capture:** 1280×720 at 30 fps.
- **Recording flow:** a team member operates the phone: fill in setup, tap Start, 5-second countdown, tap Stop.
- **Exercise and view** are chosen manually for each set.
- **Orientation** is read when a set starts and locked for that set, because side-view floor exercises need landscape.
- **Branch:** `feature/milestone-1-ios` from `main`. Nothing is committed unless you ask.

## Out of scope for Milestone 1

Form-error detection or rules, spoken feedback, colored per-rep feedback, the trained classifier, the labeling tool, participant data collection, the 20-minute battery study, Android, automatic exercise detection, and offline re-segmentation in Python.

## Project setup changes

1. Set the deployment target to 26.0, device family to iPhone, and the real bundle ID.
2. Add the `MediaPipeTasksVision` package.
3. Add camera usage text and file-sharing keys, so recordings appear in the Files app.
4. Extend `.gitignore` with `.DS_Store`, `xcuserdata/`, `DerivedData/`, and video types.

**Naming constraint:** `.gitignore` already ignores any folder named `data/`, so no source folder can use that name.

## Architecture

```
AVCaptureSession (30 fps, one serial queue)
  ├─ every frame ────────────────► AVAssetWriter ─► <setId>.mp4
  └─ latest frame ─► PoseEstimator (MediaPipe liveStream)
                        └─ landmarks + source timestamp
                             ├─ raw ─────────────► SetRecorder ─► <setId>.json
                             └─ One Euro filter ─► SkeletonOverlay
                                                 └─ RepSegmenter ─► HUD, reps[]
```

- **`AVAssetWriter`, not `AVCaptureMovieFileOutput`:** the same sample buffers feed both paths, so every landmark frame maps to a video frame by its timestamp.
- **Pose may skip frames, video may not:** MediaPipe drops frames when busy. Each pose result carries its source timestamp, so skipped frames are visible in the data.
- **Raw landmarks are stored, smoothed ones are not.** Smoothing can be recomputed, and the classifier study may want different parameters.
- **Selfie mirroring is display-only.** MediaPipe receives the unmirrored buffer, so left and right stay anatomical in the data.
- **Concurrency:** the project defaults to `MainActor` isolation, so the capture and pose pipeline types are explicitly `nonisolated`, and only UI state hops to the main actor. The MediaPipe result delegate must not retain the pipeline strongly.

### Code layout

```
FormCoach/
  FormCoach/                     App target (synchronized folder)
    App/        MyApp, ContentView
    Capture/    CameraService, VideoWriter
    Pose/       PoseEstimating protocol, MediaPipePoseEstimator, model files
    Recording/  SetRecorder, RecordingStore
    UI/         LiveView, SkeletonOverlay, MetricsHUD, SetSetupSheet, RecordingsView
  Packages/FormCoachCore/        Pure Swift, no camera or MediaPipe imports
    Landmark types, joint geometry, OneEuroFilter, RepSegmenter, set schema
    Tests/
```

The local package holds all logic that doesn't touch hardware. Its tests run with `swift test` on the Mac in seconds, with no phone or simulator.

### App screens

- **Live:** camera preview, skeleton, and HUD showing FPS, inference time, pose confidence, thermal state, segmentation signal, phase, and rep count. Controls for camera, model, CPU/GPU, Start, and Stop.
- **Set setup sheet:** pseudonymous participant ID, exercise, view, intended errors or "correct", and save-video toggle.
- **Recordings:** list of sets with rep count and size, plus share and delete.

## Data format

Each set is a folder: `sets/<setId>/<setId>.json` plus an optional `<setId>.mp4`. The filenames carry the ID because the Share button sends files without their folder.

```jsonc
{
  "schemaVersion": 1,
  "setId": "uuid",
  "participantId": "P03",
  "exercise": "squat",            // squat | pushup | situp
  "view": "front",                // front | side
  "intent": "deliberate",         // correct | deliberate | natural
  "intendedErrors": ["squat_knee_valgus"],  // empty unless intent is deliberate
  "capture": { "camera": "front", "orientation": "portrait", "rotationAngle": 90, "width": 720, "height": 1280, "fps": 30 },
  "pose": { "model": "full", "delegate": "gpu", "mediapipeVersion": "1.2.2" },
  "device": { "model": "iPhone17,3", "os": "26.6.1" },
  "appBuild": "1.0 (1)",
  "startedAt": "ISO-8601",
  "hasVideo": true,
  "frames": [
    { "ptsMs": 0, "landmarks": [[0.0, 0.0, 0.0, 0.0, 0.0]], "world": [[0.0, 0.0, 0.0, 0.0, 0.0]] }
    // landmarks and world each hold 33 rows of [x, y, z, visibility, presence]; a frame with no pose has null arrays
  ],
  "reps": [ { "index": 0, "startPtsMs": 1200, "bottomPtsMs": 2100, "endPtsMs": 3050, "source": "live" } ],
  "segmenterConfig": { },
  "runtimeSummary": { "framesCaptured": 900, "framesWithPose": 880, "videoFramesDropped": 0, "meanInferenceMs": 0, "thermalPeak": "nominal" }
}
```

`ptsMs` is relative to the first video frame. Labels go in separate per-labeler files in Milestone 2, so neither labeler sees the other's work.

**Schema version 2** (Milestone 2) adds three fields:

- `assessments`: one entry per rep with `repIndex`, `verdicts` (error ID to `present`, `absent`, or `cant_tell`), the spoken `cue` or null, and `decisionLatencyMs`.
- `ruleConfig`: the rule thresholds used, described in `error-taxonomy.md`.
- `feedbackEnabled`: whether the participant heard and saw cues during the set.

## Rep segmentation

A per-exercise, per-view state machine: `top → descending → bottom → ascending → top`, with hysteresis, a minimum rep duration, and low-visibility frames ignored.

**Reps with bad form must still count.** Thresholds are set looser than the error boundaries, so a shallow squat is counted as a rep and later flagged as shallow, not missed.

| Exercise | Side view signal | Front view signal |
|---|---|---|
| Squat | Knee angle (hip, knee, ankle) | Hip height above ankles |
| Push-up | Elbow angle (shoulder, elbow, wrist) | Shoulder height above wrists |
| Sit-up | Torso angle at the hip | Shoulder height above hips |

Front-view distances are measured in shoulder widths, so camera distance cancels out. The start position is learned per set rather than fixed, because it varies by person and camera placement.

**This differs from the proposal.** A joint angle seen head-on is foreshortened and barely changes, so the front view starts with a displacement signal. World-landmark angles get tested as an alternative (selectable in the app's settings menu), and whichever measures better is kept. Thresholds start as estimates and are tuned from the live HUD.

## Build order

| # | Phase | Done when |
|---|---|---|
| 1 | Project setup | App builds for a device and launches on an iPhone |
| 2 | Core package | Geometry, filter, segmenter, and schema tests pass with `swift test` |
| 3 | Camera and preview | Live preview in both cameras and orientations at about 30 fps |
| 4 | Pose and skeleton | Skeleton tracks the body correctly, including selfie mirroring and landscape; HUD shows FPS and inference time; models switch live |
| 5 | Rep segmentation | Live count and phase work for all three exercises in both views |
| 6 | Recording and export | A set produces valid JSON and video; a frame from the JSON lines up with the video at the same timestamp; export works through Files and AirDrop |
| 7 | Docs | Error list, labeling guide, and dataset check written |
| 8 | Acceptance run | Results below recorded |

## Written deliverables

### `docs/error-taxonomy.md` (draft to confirm as a team)

Lower priority number means it is spoken first. Viewpoint columns are hypotheses for the viewpoint study, not findings.

| Exercise | Error ID | Priority | Front | Side |
|---|---|---|---|---|
| Squat | `squat_knee_valgus` | 1 | Good | Poor |
| Squat | `squat_forward_lean` | 2 | Poor | Good |
| Squat | `squat_heels_lift` | 3 | Poor | Moderate |
| Squat | `squat_insufficient_depth` | 4 | Poor | Good |
| Push-up | `pushup_hips_sag` | 1 | Poor | Good |
| Push-up | `pushup_hips_pike` | 2 | Poor | Good |
| Push-up | `pushup_elbow_flare` | 3 | Good | Poor |
| Push-up | `pushup_partial_rom` | 4 | Moderate | Good |
| Sit-up | `situp_neck_pull` | 1 | Moderate | Moderate |
| Sit-up | `situp_feet_lift` | 2 | Poor | Good |
| Sit-up | `situp_partial_rom` | 3 | Moderate | Good |

Each error gets a written criterion, a borderline example, and a coaching cue.

### `docs/labeling-guide.md`

Filming setup per exercise and view (distance, height, framing), participant protocol (correct and deliberate-error sets, plus natural reps for the test set), per-rep labeling rules, handling unusable reps, the two-labeler process and agreement measure, and the consent and video-handling rules.

### `docs/dataset-check.md`

| Dataset | Known so far | Still to check |
|---|---|---|
| Penn Action | 2,326 sequences across 15 actions, including push-ups, sit-ups, and squats; 2D joints and coarse viewpoint; no form-error labels | Download, per-class counts, MediaPipe success rate on a sample, license terms |
| EC3D | Squats, lunges, and planks, with correct and incorrect reps from 4 subjects; no push-ups or sit-ups | Search found no download link, so contact the authors; check squat label overlap |

Python analysis needs its own virtual environment on Python 3.11 or 3.12. The system Python is 3.14, which MediaPipe's Python package may not support yet.

## Acceptance test

Both teammates perform at least 10 reps of each exercise in each view, including some intentionally shallow reps: 12 sets and at least 120 reps. Count by hand and compare with the app.

- Results go in `docs/m1-rep-segmentation-results.md`, per exercise and view, along with observed FPS and inference time for each pose model.
- The target is at least 95% count accuracy. If a combination misses it, the result is reported with its cause. A front-view failure is a real input to the viewpoint study, not something to hide.

| Verified by | Items |
|---|---|
| Claude | Project builds for device, `swift test` results, JSON schema |
| You and Stephen, on a phone | Camera behavior, skeleton accuracy, live FPS, real-exercise rep counts |

The simulator has no live camera, so phases 3 to 6 need a physical iPhone. Both iPhones showed as offline during planning, so one needs to be connected and unlocked for device runs.

## Risks

| Risk | Plan |
|---|---|
| Front-view reps are hard to segment | Displacement signals first; results feed the viewpoint study |
| Floor exercises occlude joints or leave the frame | Filming guide, rear-camera toggle, low-visibility frames ignored |
| Pose plus video encoding hurts FPS or heats the phone | HUD and thermal state from the start; drop to `lite` or lower capture quality if needed |
| MediaPipe 1.2.2 was released only days ago | Pinned by checksum; update the wrapper package to 1.2.0's URLs if it misbehaves |
| Participant video needs approval | Confirm with the instructor before Milestone 2 collection, including whether IRB review applies |

## Proposal text that needs updating

- "Saves landmark sequences (not video)" is no longer accurate for data collection.
- "Nothing leaves the phone" should be scoped to the app's live inference. Consented study video is stored for labeling during the semester, so the report should state that and the deletion plan.
- The front-view segmentation signal differs from "key joint angle per exercise".
- EC3D has squats only among the three target exercises.
