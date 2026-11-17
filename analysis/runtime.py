"""Device, thread, and seed setup shared by training scripts, plus an environment check.

Training runs on a Linux laptop with no NVIDIA GPU, and development happens on a Mac. Training scripts call
`configure()` so the same code picks CUDA, Apple's MPS, or the CPU, and so runs are repeatable.

Usage: .venv/bin/python runtime.py     prints the environment and times a small training loop
"""

import os
import platform
import random
import time

import numpy as np
import torch


def pick_device() -> torch.device:
    if torch.cuda.is_available():
        return torch.device("cuda")
    if torch.backends.mps.is_available():
        return torch.device("mps")
    return torch.device("cpu")


def physical_cores() -> int:
    """Physical cores on Linux, where the logical count includes hyperthreads that slow PyTorch down."""
    try:
        cores = set()
        with open("/proc/cpuinfo") as file:
            physical = core = None
            for line in file:
                key, _, value = line.partition(":")
                if key.strip() == "physical id":
                    physical = value.strip()
                elif key.strip() == "core id":
                    core = value.strip()
                elif not line.strip():
                    cores.add((physical, core))
            cores.add((physical, core))
        cores.discard((None, None))
        if cores:
            return len(cores)
    except OSError:
        pass
    return os.cpu_count() or 1


def configure(seed: int = 0, threads: int | None = None) -> torch.device:
    """Seeds every random source, sets CPU threads, and returns the device to train on."""
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)
    torch.set_num_threads(threads or physical_cores())
    return pick_device()


def steps_per_second(device: torch.device, threads: int, steps: int = 60) -> float:
    """Times training of a 1D CNN about the size of the planned rep classifier, on made-up data."""
    torch.set_num_threads(threads)
    torch.manual_seed(0)
    model = torch.nn.Sequential(
        torch.nn.Conv1d(99, 64, 5, padding=2), torch.nn.ReLU(),
        torch.nn.Conv1d(64, 64, 5, padding=2), torch.nn.ReLU(),
        torch.nn.AdaptiveAvgPool1d(1), torch.nn.Flatten(), torch.nn.Linear(64, 4),
    ).to(device)
    optimizer = torch.optim.Adam(model.parameters())
    # 64 reps of 90 frames, with 33 landmarks of x, y, z each.
    inputs = torch.randn(64, 99, 90, device=device)
    targets = torch.rand(64, 4, device=device).round()
    loss_function = torch.nn.BCEWithLogitsLoss()

    def step() -> None:
        optimizer.zero_grad()
        loss_function(model(inputs), targets).backward()
        optimizer.step()

    for _ in range(5):
        step()
    start = time.perf_counter()
    for _ in range(steps):
        step()
    if device.type == "mps":
        torch.mps.synchronize()
    return steps / (time.perf_counter() - start)


if __name__ == "__main__":
    import cv2
    import mediapipe
    import sklearn

    device = configure()
    cores = physical_cores()
    print(f"system     {platform.system()} {platform.machine()}, Python {platform.python_version()}")
    print(f"torch      {torch.__version__}, device {device}")
    print(f"cores      {cores} physical, {os.cpu_count()} logical")
    print(f"libraries  mediapipe {mediapipe.__version__}, opencv {cv2.__version__}, scikit-learn {sklearn.__version__}")

    print("\ntraining steps per second on a small 1D CNN (batch of 64 reps):")
    for threads in sorted({1, max(cores // 2, 1), cores, os.cpu_count() or cores}):
        note = "  <- configure() uses this" if threads == cores else ""
        print(f"  cpu, {threads:2d} threads  {steps_per_second(torch.device('cpu'), threads):7.1f}{note}")
    if device.type != "cpu":
        print(f"  {device.type}              {steps_per_second(device, cores):7.1f}")
