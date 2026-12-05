#!/usr/bin/env bash
set -u
T="C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine-scale-o-dfg-1"
cd "$T"
build() { name=$1; feats=$2; tdir=$3; shift 3
  if [ -n "$feats" ]; then CARGO_TARGET_DIR=$tdir cargo build --release --features "$feats" "$@" > /d/dfg_build_$name.log 2>&1; else CARGO_TARGET_DIR=$tdir cargo build --release "$@" > /d/dfg_build_$name.log 2>&1; fi
  echo "$name EXIT=$?" >> /d/dfg_build_all.log; }
build dfg0 "" /d/dfg-0-target --bin osel_timing --bin osel_alloc --bin gen-golden
build dfg1a "dfg_1a" /d/dfg-1a-target --bin osel_timing --bin osel_alloc
build dfg1b "dfg_1b" /d/dfg-1b-target --bin osel_timing --bin osel_alloc
build dfgs "dfg_shadow" /d/dfg-s-target --bin osel_timing
build dfgdstrict "dfg_shadow,dfg_defect_strict" /d/dfg-dstrict-target --bin osel_timing
build dfgdmixed "dfg_shadow,dfg_defect_mixed" /d/dfg-dmixed-target --bin osel_timing
build dfg0cnt "dfg_counters" /d/dfg-0cnt-target --bin osel_timing
build dfg1acnt "dfg_1a,dfg_counters" /d/dfg-1acnt-target --bin osel_timing
build dfg1bcnt "dfg_1b,dfg_counters" /d/dfg-1bcnt-target --bin osel_timing
echo ALL_DFG_BUILDS_DONE >> /d/dfg_build_all.log
touch /d/dfg_builds_done.flag
