#!/usr/bin/env bash
set -u
T="C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine-scale-o-mdf-1"
cd "$T"
build() { name=$1; feats=$2; tdir=$3; shift 3
  if [ -n "$feats" ]; then CARGO_TARGET_DIR=$tdir cargo build --release --features "$feats" "$@" > /d/mdf_build_$name.log 2>&1; else CARGO_TARGET_DIR=$tdir cargo build --release "$@" > /d/mdf_build_$name.log 2>&1; fi
  echo "$name EXIT=$?" >> /d/mdf_build_all.log; }
build mdf0 "" /d/mdf-0-target --bin osel_timing --bin osel_alloc --bin gen-golden
build mdf1 "mdf_fold" /d/mdf-1-target --bin osel_timing --bin osel_alloc --bin gen-golden
build mdfs "mdf_shadow" /d/mdf-s-target --bin osel_timing
build mdfdef "mdf_shadow,mdf_defect_transient" /d/mdf-def-target --bin osel_timing
build mdfcnt0 "mdf_counters" /d/mdf-cnt0-target --bin osel_timing
build mdfcnt1 "mdf_fold,mdf_counters" /d/mdf-cnt1-target --bin osel_timing --bin osel_alloc
echo ALL_MDF_BUILDS_DONE >> /d/mdf_build_all.log
touch /d/mdf_builds_done.flag
