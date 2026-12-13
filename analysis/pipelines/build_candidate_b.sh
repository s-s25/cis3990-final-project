#!/bin/bash
# Candidate B: simulator v4 built from T01's November base reps and December 12 labeled side-view reps, with noise
# fitted to all of T01's sets; models trained on that simulation plus T01's real labeled reps.
set -euo pipefail
cd "$(dirname "$0")/.."
R=../FormCoach/Packages/FormCoachCore/.build/release/formcoach-replay
.venv/bin/python instruction_labels.py ../data/replay/dec12 ../data/rep_truth_2026-12-12.csv ../data/labels-t01
# The November reps simulator v2 was built on (BASE_REPS in simulate.py), labeled clean, so v4 keeps them too.
# Except the sit-up: November's only one is half a rep, mirrored, and its rest pose doesn't match December's, so
# the joins between it and December reps counted as 42 extra side sit-ups. December has 22 real side sit-ups.
.venv/bin/python - <<'PY'
import json
from pathlib import Path
from simulate import BASE_REPS, SIMULATED_ERRORS
for exercise, sets in BASE_REPS.items():
    if exercise == "situp":
        continue
    for prefix, keep in sets:
        record = json.loads(next(Path("../data/replay/sets").glob(f"{prefix}*/*.json")).read_text())
        reps = [{"repIndex": r["index"], "unusable": r["index"] not in keep,
                 "unusableReason": "" if r["index"] in keep else "not a November base rep",
                 "labels": {e: "absent" for e in SIMULATED_ERRORS[exercise]}, "done": True} for r in record["reps"]]
        out = {"setId": record["setId"], "labeler": "instructions", "reps": reps}
        Path(f"../data/labels-t01/{record['setId']}.instructions.json").write_text(json.dumps(out, indent=1))
PY
mkdir -p ../data/sim-v4-inputs
.venv/bin/python sim_fidelity.py calibrate ../data/replay/sets --people T01 --out ../data/sim-v4-inputs/sim_noise.json
NOISE=../data/sim-v4-inputs/sim_noise.json
rm -rf ../data/sim-v4 ../data/sim-v4-placement
.venv/bin/python simulate.py generate ../data/replay/sets ../data/sim-v4 --people 16 --labels ../data/labels-t01 --labeler instructions --noise $NOISE
.venv/bin/python simulate.py generate ../data/replay/sets ../data/sim-v4-placement --people 6 --first 21 --placement --seed 1 --labels ../data/labels-t01 --labeler instructions --noise $NOISE
$R ../data/sim-v4/sets && $R ../data/sim-v4-placement/sets
.venv/bin/python simulate.py label ../data/sim-v4 && .venv/bin/python simulate.py label ../data/sim-v4-placement
# Sim-only models on v4, for the simulated results.
.venv/bin/python train.py ../data/sim-v4/sets ../data/sim-v4/labels --labeler sim --out ../data/results/sim-v4-train --save-models ../data/sim-v4/models
# Candidate B: v4 simulation plus T01's real labeled reps. Trained before T02 exists, so T02 stays a clean test.
.venv/bin/python train.py ../data/replay/sets ../data/labels-t01 --labeler instructions --sim ../data/sim-v4 --out ../data/results/simreal-v4-train --save-models ../data/simreal-v4/models
.venv/bin/python export_model.py export ../data/simreal-v4/models ../data/coreml-simreal-v4 --model cnn
.venv/bin/python sim_results.py ../data/sim-v4 ../data/sim-v4-placement ../data/replay/dec12 ../data/sim-v4/models --out ../data/results/sim-v4-results
echo DONE
