#!/usr/bin/env bash
set -u
RAW="C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-o-mdf-1/raw"
export S1C_REPEATS=1 S1C_SWEEPS=1 S1C_ROT=0
declare -A B=( [mdf0]=/d/mdf-0-target/release/osel_timing.exe [mdf1]=/d/mdf-1-target/release/osel_timing.exe [mdfs]=/d/mdf-s-target/release/osel_timing.exe [mdfdef]=/d/mdf-def-target/release/osel_timing.exe [mdfcnt0]=/d/mdf-cnt0-target/release/osel_timing.exe [mdfcnt1]=/d/mdf-cnt1-target/release/osel_timing.exe )
for adm in continuous tiered; do
  for spec in "moderate 402" "ubiquitous 401" "mixed 102" "rare 403"; do
    set -- $spec; regime=$1; seed=$2
    for b in mdf0 mdf1 mdfs mdfdef mdfcnt0 mdfcnt1; do
      OSEL_ADMISSION=$adm OSEL_BUILD_LABEL=$b "${B[$b]}" scale "$regime" "$seed" 10000 "$RAW/par_${regime}_${adm}_${b}.json" > /dev/null 2>&1 || echo "FAIL $regime $adm $b"
    done
    echo "done $regime $adm $(date -u +%H:%M:%S)"
  done
done
for b in mdf0 mdf1 mdfs mdfdef mdfcnt0 mdfcnt1; do
  OSEL_ADMISSION=continuous OSEL_BUILD_LABEL=$b "${B[$b]}" scale mixed 102 100000 "$RAW/par_100k_mixed_continuous_${b}.json" > /dev/null 2>&1 || echo "FAIL 100k $b"
  echo "done 100k $b $(date -u +%H:%M:%S)"
done
echo MDF_REGIMES_DONE
touch /d/mdf_regimes_done.flag
