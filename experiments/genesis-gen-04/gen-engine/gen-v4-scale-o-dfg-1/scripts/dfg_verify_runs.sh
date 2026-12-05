#!/usr/bin/env bash
set -u
RAW="C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-o-dfg-1/raw"
mkdir -p "$RAW"
export S1C_REPEATS=1 S1C_SWEEPS=1 S1C_ROT=0
declare -A B=( [dfg0]=/d/dfg-0-target/release/osel_timing.exe [dfg1a]=/d/dfg-1a-target/release/osel_timing.exe [dfg1b]=/d/dfg-1b-target/release/osel_timing.exe [dfgs]=/d/dfg-s-target/release/osel_timing.exe [dfgdstrict]=/d/dfg-dstrict-target/release/osel_timing.exe [dfgdmixed]=/d/dfg-dmixed-target/release/osel_timing.exe [dfg0cnt]=/d/dfg-0cnt-target/release/osel_timing.exe [dfg1acnt]=/d/dfg-1acnt-target/release/osel_timing.exe [dfg1bcnt]=/d/dfg-1bcnt-target/release/osel_timing.exe )
run() { # adm pop-kind args... ; out name
  local adm=$1 name=$2 b=$3; shift 3
  OSEL_ADMISSION=$adm OSEL_BUILD_LABEL=$b "${B[$b]}" "$@" "$RAW/d_${name}_${adm}_${b}.json" > /dev/null 2>&1 || echo "FAIL $name $adm $b"
}
for adm in continuous tiered; do
  for pop in r23 s01 longprose; do
    for b in dfg0 dfg1a dfg1b dfgs dfgdstrict dfgdmixed; do run $adm $pop $b $pop; done
    if [ $adm = continuous ]; then for b in dfg0cnt dfg1acnt dfg1bcnt; do run $adm $pop $b $pop; done; fi
  done
  for spec in "moderate 402" "ubiquitous 401" "mixed 102" "rare 403"; do
    set -- $spec; regime=$1; seed=$2
    for b in dfg0 dfg1a dfg1b dfgs dfgdstrict dfgdmixed; do run $adm "scale10k_${regime}" $b scale $regime $seed 10000; done
    if [ $adm = continuous ]; then for b in dfg0cnt dfg1acnt dfg1bcnt; do run $adm "scale10k_${regime}" $b scale $regime $seed 10000; done; fi
  done
  echo "done $adm $(date -u +%H:%M:%S)"
done
for b in dfg0 dfg1a dfg1b dfgs dfgdstrict dfgdmixed dfg0cnt dfg1acnt dfg1bcnt; do run continuous "scale100k_mixed" $b scale mixed 102 100000; echo "100k $b $(date -u +%H:%M:%S)"; done
echo DFG_VERIFY_DONE
touch /d/dfg_verify_done.flag
