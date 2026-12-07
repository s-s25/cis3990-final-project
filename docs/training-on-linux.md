# Training on the Linux Machine

Model training runs on Stephen's HP Pavilion, reached over Tailscale, with Claude Code running on it. The iOS app and the labeling tool stay on the Mac.

**Status:** set up on November 17, 2026. The repo is cloned at `~/cis3990-final-project`, the Python environment is installed, the check passes, and Claude Code 2.1.326 is installed but not signed in. No data has been copied yet. The training script is `analysis/train.py`, added on November 30.

## The machine

Checked over SSH on November 17, 2026.

| | |
|---|---|
| System | Debian 13, x86-64 |
| Processor | AMD Ryzen 7 7730U: 8 cores, 16 threads |
| Memory | 14 GB |
| Graphics | Integrated AMD Radeon. No NVIDIA GPU, so PyTorch trains on the CPU |
| Disk | About 400 GB free |
| Sleep | Suspend is disabled, so long runs aren't interrupted |
| Installed | git, gh (signed in), tmux, curl, rsync, uv, Claude Code, and the graphics libraries OpenCV and MediaPipe need |
| Missing | ffmpeg, which needs `sudo apt install ffmpeg`. Training doesn't use it |

The system Python is 3.13, so uv downloaded the 3.12 the project needs. The environment takes 1.6 GB.

### Training speed

`runtime.py` on the Pavilion, timing a small 1D CNN on a batch of 64 reps:

| Threads | Training steps per second |
|---|---|
| 1 | 49 |
| 4 | 125 |
| 8 | 147 |
| 16 | 141 |

Eight threads, one per physical core, is fastest, and that's what `configure()` sets. At this speed a pass over a few thousand reps takes under a second, so the CPU is enough.

## What changed for Linux

- **PyTorch installs as the CPU build on Linux.** The default Linux build brings about 20 CUDA packages, several GB, that this machine can't use. macOS still gets the standard build, which uses the Mac's GPU.
- **`analysis/runtime.py`** gives training scripts one `configure()` call that seeds every random source, sets PyTorch to the physical core count, and picks the device. Run on its own, it checks the environment and times a small training loop.
- **`analysis/setup_linux.sh`** installs uv if it's missing, installs the locked dependencies, and runs that check.

## One-time setup

Steps 1 and 2 are done. Signing in to Claude Code is the only step left.

SSH access uses two host names from Stephen's SSH config: `pavilion` opens a tmux session, and `pavilion-sh` is a plain shell. Use `pavilion-sh` for `rsync` and `scp`, which fail against `pavilion`.

1. Clone the repo on the Pavilion:

   ```
   gh repo clone s-s25/cis3990-final-project ~/cis3990-final-project
   ```

2. Set up Python and check it:

   ```
   bash ~/cis3990-final-project/analysis/setup_linux.sh
   ```

3. Claude Code is installed. Run `claude` on the Pavilion and sign in.

## Copying data

`data/` is not in git. From the Mac, copy the landmark files and labels, and leave video behind:

```
rsync -av --exclude='*.mp4' --exclude='*.mov' data/sets data/labels pavilion-sh:cis3990-final-project/data/
```

**Video never goes to the Pavilion.** Training reads only landmark JSON and label files. Participant video stays in the restricted team folder, as the consent form promises.

## Running

- Start long runs inside the `pavilion` tmux session, so they survive a dropped connection.
- Run scripts with `analysis/.venv/bin/python`, from `analysis/`.
- Keep the laptop plugged in.

## Training and export

- `analysis/train.py` trains and tests the classifiers. It calls `runtime.configure()` first and runs in seconds on either machine.
- The phone uses Core ML instead of LiteRT, since Android was cut. `analysis/export_model.py` converts and checks the models. Core ML prediction only runs on macOS, so export on the Mac; `coremltools` is installed only there.
