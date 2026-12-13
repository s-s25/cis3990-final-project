# FormCoach
@s-s25 @DaChelimo | Final course project for Penn CIS 3990: Mobile and IoT Computing

**FormCoach** is an iPhone app that counts squats, push-ups, and sit-ups and flags form mistakes as they happen, using on-device pose estimation (MediaPipe) and spoken cues. Every rep is judged by hand-written joint-angle rules and by a small trained classifier running in Core ML. The final report is [`docs/report/FormCoach-report.pdf`](docs/report/FormCoach-report.pdf), built from `report.typ` in the same folder with [Typst](https://typst.app).

## What's here

| Folder | What it holds |
|---|---|
| `FormCoach/` | The iOS app. `FormCoach/Packages/FormCoachCore` holds everything that doesn't touch hardware: smoothing, the rep counter, the rules, the classifier's features, and the set file format, plus `formcoach-replay`, which runs saved sets through that code on a Mac. |
| `analysis/` | Python tools: labeling, agreement, set pairing, dataset checks, simulation, training, and Core ML export. |
| `docs/` | The proposal, the report, the labeling guide and error definitions, the IRB drafts, and dated results. Each result says when it was measured and on what. |
| `data/` | Recordings, simulated sets, and results. Not in git (see [Data](#data)). |

## Build and run the app

Needs a Mac with Xcode 26 or later; the app targets iOS 26.

1. Open `FormCoach/FormCoach.xcodeproj`. The MediaPipe pose models are in `FormCoach/FormCoach/Pose/Models/`. A copy of the code without them, such as the submitted snapshot, gets them with `sh FormCoach/tools/fetch_pose_models.sh`.
2. Signing: the defaults are in `FormCoach/Signing.xcconfig`. To sign with your own team, create `FormCoach/Signing.local.xcconfig` (it's git-ignored) with your own values:
   ```
   DEVELOPMENT_TEAM = YOURTEAMID
   PRODUCT_BUNDLE_IDENTIFIER = edu.upenn.cis3990.FormCoach.yourname
   ```
3. Run on an iPhone. The camera needs a real device. On the phone, turn on Developer Mode (Settings → Privacy & Security) the first time.

To build for the simulator from the command line, build for arm64 only, since MediaPipe's simulator library has no x86_64 slice:

```
cd FormCoach
xcodebuild -project FormCoach.xcodeproj -scheme FormCoach \
  -destination 'platform=iOS Simulator,name=iPhone 17' ARCHS=arm64 ONLY_ACTIVE_ARCH=YES build
```

Tests for the core logic run on the Mac:

```
cd FormCoach/Packages/FormCoachCore
swift test
```

## Analysis environment

Python 3.12, managed by [uv](https://docs.astral.sh/uv/):

```
cd analysis
uv sync                      # on Linux: bash setup_linux.sh
.venv/bin/python <script>.py --help
```

After changing dependencies in `pyproject.toml`, run `uv lock` and commit `uv.lock`. Training scripts call `runtime.configure()` first, so runs are seeded and pick the right device. Training on the Linux machine is described in [`docs/training-on-linux.md`](docs/training-on-linux.md).

## Reproducing the results

From the repository root, with recordings in `data/sets` and labels in `data/labels`:

```
# Replay saved sets through the current app code
cd FormCoach/Packages/FormCoachCore && swift build -c release --product formcoach-replay && cd -
R=FormCoach/Packages/FormCoachCore/.build/release/formcoach-replay
$R data/sets --out data/replay/sets

cd analysis
# Pair the two phones' sets (writes data/pairs.csv), then label; the browser tool shows both views
# and saves to data/labels. Agreement and merging are in docs/recording-day.md.
.venv/bin/python pair_sets.py pair ../data/sets
.venv/bin/python label_sets.py ../data/sets --labeler <your-name> --pairs ../data/pairs.csv

# Fit the simulator's noise to the real sets and check how close simulated sets come
.venv/bin/python sim_fidelity.py calibrate ../data/replay/sets
.venv/bin/python simulate.py generate ../data/replay/sets ../data/sim --people 8 --labels ../data/labels
../$R ../data/sim/sets && .venv/bin/python simulate.py label ../data/sim
.venv/bin/python sim_fidelity.py compare ../data/replay/sets ../data/sim

# Rules vs. models, each person tested by models trained without them
.venv/bin/python train.py ../data/replay/sets ../data/labels --sim ../data/sim --save-models ../data/models
.venv/bin/python export_model.py export ../data/models ../data/coreml --model cnn
```

The dated docs give the exact commands and settings behind each number: [`simulation-results.md`](docs/simulation-results.md), [`coreml-in-app.md`](docs/coreml-in-app.md), [`m1-rep-segmentation-results.md`](docs/m1-rep-segmentation-results.md), and [`recording-day.md`](docs/recording-day.md).

## Data

- Only the two team members were recorded, coded T01 and T02. No names appear in the data.
- No photos or video of people go in git, in `docs/`, or on the training machine. Video stays in the team's restricted folder and is deleted by December 31, 2026.
- `data/` is git-ignored. Set files hold pose landmarks, not video, but landmarks aren't anonymous either, so they stay out of git too.
- No one outside the team is recorded without IRB approval; see [`docs/irb/README.md`](docs/irb/README.md).
