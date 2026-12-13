#!/bin/bash
# Replays T01's sets and simulator v3 with the current code, relabels, retrains, exports, and writes results.
set -euo pipefail
cd "$(dirname "$0")/../.."
R=FormCoach/Packages/FormCoachCore/.build/release/formcoach-replay
(cd FormCoach/Packages/FormCoachCore && swift build -c release --product formcoach-replay)
rm -rf data/replay/sets && $R data/sets --out data/replay/sets
$R data/sim-v3/sets && $R data/sim-v3-placement/sets
cd analysis
.venv/bin/python simulate.py label ../data/sim-v3 && .venv/bin/python simulate.py label ../data/sim-v3-placement
.venv/bin/python train.py ../data/sim-v3/sets ../data/sim-v3/labels --labeler sim --out ../data/results/sim-v3-train --save-models ../data/sim-v3/models
.venv/bin/python export_model.py export ../data/sim-v3/models ../data/coreml-sim-v3 --model cnn
.venv/bin/python sim_results.py ../data/sim-v3 ../data/sim-v3-placement ../data/replay/dec12 ../data/sim-v3/models --coreml ../data/coreml-sim-v3 --out ../data/results/sim-v3-results
.venv/bin/python real_counts.py ../data/replay/dec12 ../data/rep_truth_2026-12-12.csv --out ../data/results/sim-v3-results/real_counts.json
echo DONE
