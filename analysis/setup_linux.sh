#!/usr/bin/env bash
# Sets up the Python environment on the Linux training machine, then checks it.
# Run from anywhere: bash analysis/setup_linux.sh
set -euo pipefail

cd "$(dirname "$0")"

if ! command -v uv >/dev/null 2>&1; then
    echo "Installing uv..."
    curl -LsSf https://astral.sh/uv/install.sh | sh
    export PATH="$HOME/.local/bin:$PATH"
fi

# Uses the committed lockfile exactly, and downloads Python 3.12 if the system has a different version.
uv sync --locked

.venv/bin/python runtime.py
