# Milestone 1 Rep Segmentation Results

**Status:** not yet run. This needs a physical iPhone and real exercise sets.

## Method

Each teammate performs at least 10 reps of each exercise in each view, including a few intentionally shallow reps. Count reps by hand and compare with the app's count. Accuracy for a row is `1 - |app - actual| / actual`. The target is at least 95%.

- Device and iOS version:
- Pose model and processor:
- Date:

## Results

| Exercise | View | Signal | Person | Actual reps | App reps | Accuracy | Notes |
|---|---|---|---|---|---|---|---|
| Squat | Front | Displacement | | | | | |
| Squat | Front | 3D angle | | | | | |
| Squat | Side | Knee angle | | | | | |
| Push-up | Front | Displacement | | | | | |
| Push-up | Front | 3D angle | | | | | |
| Push-up | Side | Elbow angle | | | | | |
| Sit-up | Front | Displacement | | | | | |
| Sit-up | Front | 3D angle | | | | | |
| Sit-up | Side | Hip angle | | | | | |

Report any combination below 95% with its cause; front-view failures are an input to the viewpoint study.

## Pose model performance

Read these from the HUD after about a minute of steady tracking.

| Model | Processor | FPS | Inference (ms) | Thermal state | Notes |
|---|---|---|---|---|---|
| Lite | GPU | | | | |
| Full | GPU | | | | |
| Heavy | GPU | | | | |
| Full | CPU | | | | |

## Threshold changes

Starting values are in `RepSignalConfig.standard` and `RepThresholds`. Record any tuning here.

| Exercise and view | Setting | From | To | Why |
|---|---|---|---|---|
| | | | | |
