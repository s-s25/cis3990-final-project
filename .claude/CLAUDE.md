## Overview

FormCoach is a CIS 3990 final project: an iPhone app that counts squats, push-ups, and sit-ups and flags form mistakes, using on-device pose estimation.

- `FormCoach/`: the iOS app. `FormCoach/Packages/FormCoachCore` holds the logic that doesn't touch hardware; test it with `swift test` from that folder.
- `analysis/`: Python tools for labeling, agreement, dataset checks, and model training. The environment is managed by uv with Python 3.12.
- `docs/`: the proposal, plans, results, labeling guide, and IRB drafts.
- `data/`: recordings and datasets. Not in git.

Model training runs on a Linux machine with no NVIDIA GPU. See `docs/training-on-linux.md`.

## Gudidelines

- On Linux, set up with `bash analysis/setup_linux.sh`. Run Python as `analysis/.venv/bin/python` from `analysis/`.
- After changing dependencies in `analysis/pyproject.toml`, run `uv lock` and commit `uv.lock`.
- Training scripts call `runtime.configure()` first, so runs are seeded and use the right device and thread count.
- Split data by participant, never by rep or set.
- Record results and threshold changes in `docs/`, with the date and what they were measured on.

## Non-negotiables

- No photos or video of people in git, in `docs/`, or on the Linux machine. Video stays in the restricted team folder.
- No participant names anywhere in the repo or data. Use the participant code.
- Don't record anyone outside the team until the IRB has answered in writing. See `docs/irb/README.md`.
- Don't commit the local signing change in `FormCoach/FormCoach.xcodeproj/project.pbxproj`.
