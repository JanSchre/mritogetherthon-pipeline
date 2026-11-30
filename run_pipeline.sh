#!/usr/bin/env bash
# Team 16: the whole pipeline, unattended. Results in $OUT (default ./output).
set -euo pipefail
cd "$(dirname "$0")"
OUT="${OUT:-$PWD/output}"
mkdir -p "$OUT"

echo "== 1. sequence"
python day1/build_sequence.py --out "$OUT"          # sequence.seq, bvals, bvecs

# echo "== 2. simulation"        -> raw.mrd
# echo "== 3. reconstruction"    -> dwi.nii.gz
# echo "== 4. postprocessing"    -> dwi.nii.gz
# echo "== 5. analysis"          -> adc.nii.gz, metrics.json

echo "done: $OUT"
