# Public Dataset Check

**Status:** source check complete. Penn Action has been downloaded and run through MediaPipe (November 12, 2026); EC3D hasn't been downloaded. Sources checked November 9, 2026.

## Summary

Neither dataset replaces our own recordings. No public dataset here has labeled form errors for all three exercises.

| | Penn Action | EC3D |
|---|---|---|
| Exercises we need | Squat, push-up, sit-up | Squat only (also lunges and planks) |
| Form-error labels | None | Yes, correct and incorrect reps |
| Pose format | 13 2D joints per frame, in video | 25 3D joints |
| Subjects | Consumer video, many people | 4 |
| Skeleton match with our 33 landmarks | Only after running MediaPipe on the video | Needs joint mapping; 3D, so not directly comparable |
| Best use | Testing rep segmentation; pretraining | Extra squat-error test data, at most |

## Penn Action

- **Contents:** 2,326 video sequences across 15 actions. Annotations include the action, a coarse viewpoint, 2D joints with visibility, bounding boxes, and a train/test flag.
- **Our exercises:** 231 `squat`, 211 `pushup`, and 100 `situp` sequences, split about evenly between train and test. The label files use these names; the dataset's README spells them `squats`, `push_ups`, and `sit_ups`.
- **Download:** [`Penn_Action.tar.gz`](https://www.cis.upenn.edu/~kostas/Penn_Action.tar.gz), confirmed available, 3.24 GB.
- **License:** none found on the [project page](https://dreamdragon.github.io/PennAction). Confirm terms before redistributing anything derived from it; it's reasonable to cite for coursework.
- **Limits:** no form labels, no rep counts, and clips are not guaranteed to contain complete reps. Clips are short, with a median of 45 to 89 frames.

### MediaPipe on Penn Action

Every squat, push-up, and sit-up sequence, run through the Full pose model with `analysis/check_penn_action.py` on a Mac. "Close" means a landmark within 10% of the person's bounding-box diagonal of the hand-annotated joint, over joints the dataset marks visible.

| Exercise | Sequences | Frames | Frames with a pose | Sequences with a pose in 90% of frames | Landmarks close to the annotation | Median error |
|---|---|---|---|---|---|---|
| Squat | 231 | 21,351 | 96% | 199 (86%) | 85% | 3.5% |
| Push-up | 211 | 10,513 | 97% | 200 (95%) | 87% | 2.8% |
| Sit-up | 100 | 8,763 | 100% | 99 (99%) | 79% | 3.6% |

| Exercise | Side (left or right) | Front | Back |
|---|---|---|---|
| Squat | 180 | 41 | 10 |
| Push-up | 173 | 37 | 1 |
| Sit-up | 94 | 5 | 1 |

- Detection is reliable enough to use these clips. About one landmark in six lands away from the annotation, and more for sit-ups, so expect noisier poses than in our own recordings.
- Most clips are side views. There are only 5 front-view sit-up clips, so Penn Action can't test front-view sit-ups.
- The dataset has no rep counts, so using it to test rep segmentation means counting reps by hand first.
- This ran in Python on a Mac, not in the app, and the clips are at most 640×480.

### Pose model size on Penn Action

Every squat, push-up, and sit-up sequence, run through each pose model with `analysis/check_penn_action.py --sample 1000` on November 30, 2026, on a MacBook Pro M4 (CPU, Python, MediaPipe's Python package). The Full numbers match the November 12 run exactly. "Close" and median error are as defined above.

| Model | Squat: close, median error | Push-up: close, median error | Sit-up: close, median error | Frames with a pose (squat, push-up, sit-up) | Time for all 40,627 frames |
|---|---|---|---|---|---|
| Lite | 81%, 4.2% | 84%, 3.4% | 77%, 4.4% | 97%, 97%, 100% | 297 s |
| Full | 85%, 3.5% | 87%, 2.8% | 79%, 3.6% | 96%, 97%, 100% | 348 s |
| Heavy | 87%, 3.1% | 87%, 2.5% | 80%, 3.2% | 96%, 97%, 99% | 672 s |

- Heavy is the most accurate, but only slightly better than Full: up to 2 points more landmarks close to the annotation, and 0.3 to 0.4 points lower median error. It took nearly twice as long.
- Lite loses 2 to 4 points of "close" landmarks compared with Full, and has the highest median error on every exercise.
- On the phone, Heavy gave about 22 pose results per second and Full about 29 (November 10 sets, iPhone 16 Pro Max, GPU). The times here include reading the images, so they compare the models but aren't phone speeds.

## EC3D

- **Contents:** squats, lunges, and planks performed correctly and incorrectly by 4 subjects. `data_3D.pickle` holds labels and 3D coordinates for 29,789 frames of 25 joints.
- **Download:** a Google Drive folder linked from the authors' [code repository](https://github.com/Jacoo-Zhao/3D-Pose-Based-Feedback-For-Physical-Exercises). The proposal-stage search missed this link.
- **License:** the repository declares none. Ask the authors before using it in anything published.
- **Limits:** only one of our three exercises, and 4 subjects is too few to be a test set on its own. The data is 3D motion capture-style output, not MediaPipe's image landmarks, so a model trained on it may not transfer.
- **Safety:** the data ships as Python pickle files, which can run code when loaded. Load them only in an isolated environment.

## Recommendation

1. Rely on our own recordings for training and evaluation.
2. Use Penn Action only as an extra check on rep segmentation for all three exercises.
3. Treat EC3D as optional for Milestone 3, for squats only, if time allows.

## Remaining checks

- [x] Download Penn Action and count usable sequences per exercise.
- [x] Run MediaPipe on each exercise and record the detection rate.
- [ ] Hand-count reps on a sample of Penn Action clips, if it's used to test rep segmentation.
- [ ] Confirm the EC3D Drive folder is still accessible and matches the README.

Python analysis needs a virtual environment on Python 3.11 or 3.12.
