#!/usr/bin/env bash
# The steps after the December 12 recording, in order. Run from anywhere; paths are relative to this file.
#
#   bash analysis/after_recording.sh check     right after recording: summarize, replay, pair, compare reps
#   bash analysis/after_recording.sh results   once labels are merged (*.final.json): every number for the report
#
# Before `results`, list sets that aren't ordinary sets (the battery test, the 30 and 45 degree placement
# checks) in data/excluded_sets.txt, one set ID prefix per line, so they don't shape the simulator's noise.
# Settings: PEOPLE (simulated people per real person, default 8), EPOCHS (default 300).
set -euo pipefail
cd "$(dirname "$0")"

PY=.venv/bin/python
DATA=${DATA:-../data}
CORE=../FormCoach/Packages/FormCoachCore
REPLAY=$CORE/.build/release/formcoach-replay
OUT=$DATA/results/final-$(date +%F)
PEOPLE=${PEOPLE:-8}
EPOCHS=${EPOCHS:-300}

build_replay() {
  (cd "$CORE" && swift build -c release --product formcoach-replay > /dev/null)
}

# Labels are made on the phones' own sets and matched to reps by number, but training reads the replayed
# copies. Replay runs the same code as the phone build, so the reps should be identical; say so if not.
compare_reps() {
  $PY - "$DATA/sets" "$DATA/replay/sets" <<'EOF'
import json, sys
from pathlib import Path
original, replayed = Path(sys.argv[1]), Path(sys.argv[2])
different = 0
for path in sorted(original.glob("*/*.json")):
    copy = replayed / path.parent.name / path.name
    if not copy.exists():
        print(f"  not replayed: {path.parent.name[:8]}")
        different += 1
        continue
    a = [(r["startPtsMs"], r["bottomPtsMs"], r["endPtsMs"]) for r in json.loads(path.read_text())["reps"]]
    b = [(r["startPtsMs"], r["bottomPtsMs"], r["endPtsMs"]) for r in json.loads(copy.read_text())["reps"]]
    if len(a) != len(b) or any(abs(x - y) > 100 for ra, rb in zip(a, b) for x, y in zip(ra, rb)):
        print(f"  reps differ: {path.parent.name[:8]}: phone {len(a)}, replay {len(b)}")
        different += 1
print("reps match between the phones' sets and the replay" if not different else
      f"{different} sets differ: their labels may not line up with the replayed reps; check before training")
EOF
}

check() {
  build_replay
  $PY summarize_sets.py "$DATA/sets"
  "$REPLAY" "$DATA/sets" --out "$DATA/replay/sets"
  compare_reps
  $PY pair_sets.py pair "$DATA/sets"
}

results() {
  mkdir -p "$OUT"
  build_replay
  "$REPLAY" "$DATA/sets" --out "$DATA/replay/sets"
  compare_reps
  # Front sets get the labels of their side partners.
  $PY pair_sets.py propagate "$DATA/pairs.csv" "$DATA/labels" --labeler final
  $PY agreement.py "$DATA/labels" stephen andrew | tee "$OUT/agreement.txt" || true

  # Noise fitted on both people, for the main simulation.
  $PY sim_fidelity.py calibrate "$DATA/replay/sets"
  cp sim_noise.json "$OUT/sim_noise.json"

  # Out-of-sample fidelity: fit on one person, simulate from them, compare with each person.
  for fit in T01 T02; do
    other=$([ "$fit" = T01 ] && echo T02 || echo T01)
    $PY sim_fidelity.py calibrate "$DATA/replay/sets" --people "$fit" --out "$OUT/noise-$fit.json"
    rm -rf "$DATA/sim-check-$fit"
    $PY simulate.py generate "$DATA/replay/sets" "$DATA/sim-check-$fit" --people 3 --from "$fit" \
      --noise "$OUT/noise-$fit.json" --labels "$DATA/labels"
    "$REPLAY" "$DATA/sim-check-$fit/sets" | tail -1
    $PY simulate.py label "$DATA/sim-check-$fit"
    for test in "$fit" "$other"; do
      $PY sim_fidelity.py compare "$DATA/replay/sets" "$DATA/sim-check-$fit" --real-people "$test" \
        --out "$OUT/fidelity-fit-$fit-test-$test.md" | grep -E "^## |AUC"
    done
  done

  # Main simulation: PEOPLE simulated people from each of us.
  rm -rf "$DATA/sim-final"
  $PY simulate.py generate "$DATA/replay/sets" "$DATA/sim-final" --people "$PEOPLE" --labels "$DATA/labels"
  "$REPLAY" "$DATA/sim-final/sets" | tail -1
  $PY simulate.py label "$DATA/sim-final"
  cp "$DATA/sim-final/rep_counts.csv" "$OUT/sim_rep_counts.csv"

  # Rules vs. models, each of us tested by models trained without them; then the models for the app.
  $PY train.py "$DATA/replay/sets" "$DATA/labels" --sim "$DATA/sim-final" --epochs "$EPOCHS" \
    --out "$OUT/train" --save-models "$DATA/models-final"
  $PY export_model.py export "$DATA/models-final" "$DATA/coreml-final" --model cnn

  echo
  echo "Done. Results in $OUT; Core ML models in $DATA/coreml-final."
  echo "To bundle the new models, follow 'Swapping in a retrained model' in docs/coreml-in-app.md."
}

case "${1:-}" in
  check) check ;;
  results) results ;;
  *) echo "usage: bash analysis/after_recording.sh check|results" >&2; exit 2 ;;
esac
