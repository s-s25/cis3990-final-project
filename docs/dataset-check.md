# Public Dataset Check

**Status:** source check complete; the datasets haven't been downloaded or run through MediaPipe yet. Checked November 9, 2026.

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
- **Limits:** no form labels, and clips are not guaranteed to contain complete reps.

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

- [ ] Download Penn Action and count usable sequences per exercise.
- [ ] Run MediaPipe on a sample of each exercise and record the detection rate.
- [ ] Confirm the EC3D Drive folder is still accessible and matches the README.

Python analysis needs a virtual environment on Python 3.11 or 3.12.
