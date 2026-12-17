#!/usr/bin/env bash
# Rebuild and rerun every check behind reports/OBLIGATIONS-V01.md. Writes under D:/abyss-living-eye-01-obligations-*.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=D:/abyss-living-eye-01-obligations
O=$ROOT-data
mkdir -p $O/results-kept && cp -r results $O/results-kept/$(date +%s)  # registered files are replaced below
(cd .. && sha256sum -c abyss-living-eye-01-obligations-v01/results/original-hashes-before.sha256 --quiet)
(cd corrected && CARGO_TARGET_DIR=$ROOT-target cargo test --release && CARGO_TARGET_DIR=$ROOT-target cargo build --release)
$ROOT-target/release/run_expedition.exe
run_driver() { # exe variant outdir
  "$1" warm "$2" "$3"; for k in 0 1 2 3 4 5; do "$1" cold "$2" "$3" $k; done; "$1" dots "$2" "$3"; }
(cd verify && CARGO_TARGET_DIR=$ROOT-target cargo build --release)
X=$ROOT-target/release/le-obligations-verify.exe
run_driver $X shipped $O/shipped
run_driver $X corrected $O/corrected
$X afe - $O/afe
(cd verify && CARGO_TARGET_DIR=$ROOT-target-rt cargo build --release --features roundtrip)
run_driver $ROOT-target-rt/release/le-obligations-verify.exe corrected $O/corrected_roundtrip
python -I -B scripts/check.py $O results/independent-check.json >/dev/null
python -I -B scripts/creative_eye.py results/creative-eye.json >/dev/null
(cd verify-fb && CARGO_TARGET_DIR=$ROOT-target-fb cargo build --release)
$ROOT-target-fb/release/le-obligations-verify-fb.exe $O/fb
python -I -B scripts/check_fb.py $O/fb/fb.json results/tq4-native-bound.json
# Inheritance archive (skipped if it is not on this machine)
Z=D:/1Download/abyss_living_eye_mathematical_inheritance_v01.zip
if [ -f "$Z" ]; then
  R=$O/archive-replay-$(date +%s)
  python -I -B scripts/replay_archive.py "$Z" "$R" results/archive-replay.json >/dev/null
  python -I -B scripts/export_pass_i.py "$R/abyss_living_eye_pass_i/abyss_living_eye_pass_i.py" "$O/pass_i_population.json" >/dev/null
  $X creative "$O/pass_i_population.json" results/native-pass-i.json
  python -I -B scripts/export_pass_ii_iii.py "$R/abyss_living_eye_pass_ii" "$R/abyss_living_eye_pass_iii" "$O/fixtures" >/dev/null
  $X fixtures "$O/fixtures" results/native-pass-ii-iii.json
fi
echo REPRODUCED
