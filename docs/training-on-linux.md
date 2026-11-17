# Training on the Linux Machine

Model training runs on Stephen's HP Pavilion, reached over Tailscale, with Claude Code running on it. The iOS app and the labeling tool stay on the Mac.

**Status:** the setup below resolves for this machine and the check script runs on the Mac. Nothing has been installed or run on the Pavilion yet.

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
| Present | git, gh, tmux, curl, rsync, and the graphics libraries OpenCV and MediaPipe need |
| Missing | uv, Claude Code, ffmpeg. The system Python is 3.13; uv downloads the 3.12 the project needs |

The rep classifier is small, so the CPU is enough. `runtime.py` prints how many training steps per second this machine manages.

## What changed for Linux

- **PyTorch installs as the CPU build on Linux.** The default Linux build brings about 20 CUDA packages, several GB, that this machine can't use. macOS still gets the standard build, which uses the Mac's GPU.
- **`analysis/runtime.py`** gives training scripts one `configure()` call that seeds every random source, sets PyTorch to the physical core count, and picks the device. Run on its own, it checks the environment and times a small training loop.
- **`analysis/setup_linux.sh`** installs uv if it's missing, installs the locked dependencies, and runs that check.

## One-time setup

SSH access uses two host names from Stephen's SSH config: `pavilion` opens a tmux session, and `pavilion-sh` is a plain shell. Use `pavilion-sh` for `rsync` and `scp`, which fail against `pavilion`.

1. Clone the repo on the Pavilion:

   ```
   gh repo clone s-s25/cis3990-final-project ~/cis3990-final-project
   ```

2. Set up Python and check it:

   ```
   bash ~/cis3990-final-project/analysis/setup_linux.sh
   ```

3. Install Claude Code and sign in, following <https://code.claude.com/docs/en/setup>.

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

## Still to do

- Run `setup_linux.sh` on the Pavilion and record the steps per second it prints here.
- Write the training script. It should call `runtime.configure()` first.
- Exporting to LiteRT for the phone needs its own packages, which aren't installed yet.
