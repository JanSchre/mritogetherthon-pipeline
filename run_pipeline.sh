#!/usr/bin/env bash
# Team 16: the whole pipeline, unattended. Results in $OUT (default ./output).
set -euo pipefail
cd "$(dirname "$0")"
OUT="${OUT:-$PWD/output}"
mkdir -p "$OUT"

echo "== 1. sequence"
python day1/build_sequence.py --out "$OUT"          # sequence.seq, bvals, bvecs

echo "== 2. simulation"
julia --project=/opt/julia/env day2/simulation/simulate.jl \
    --seq "$OUT/sequence.seq" --bvals "$OUT/bvals" --out "$OUT/raw.mrd" --motion full

echo "== 3. reconstruction"
python day2/reconstruction/recon.py --raw "$OUT/raw.mrd" --seq "$OUT/sequence.seq" \
    --bvals "$OUT/bvals" --bvecs "$OUT/bvecs" --out "$OUT/dwi.nii.gz" --png "$OUT/dwi_overview.png"

# echo "== 4. postprocessing"    -> dwi.nii.gz
# echo "== 5. analysis"          -> adc.nii.gz, metrics.json

echo "done: $OUT"
