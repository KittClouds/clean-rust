#!/usr/bin/env bash
set -u
cd "/c/code land/clean-rust/experiments/genesis-gen-04/gen-engine-scale-o-sel-1-ref"
CARGO_TARGET_DIR=/d/osel-ref-target cargo build --release --bin osel_timing --bin gen-golden > /d/osel_build_ref.log 2>&1; echo "REF_EXIT=$?" >> /d/osel_build_ref.log
cd "/c/code land/clean-rust/experiments/genesis-gen-04/gen-engine-scale-o-sel-1"
CARGO_TARGET_DIR=/d/osel-new-target cargo build --release --bin osel_timing --bin gen-golden > /d/osel_build_new.log 2>&1; echo "NEW_EXIT=$?" >> /d/osel_build_new.log
CARGO_TARGET_DIR=/d/osel-cnt-target cargo build --release --features osel_counters --bin osel_timing > /d/osel_build_cnt.log 2>&1; echo "CNT_EXIT=$?" >> /d/osel_build_cnt.log
echo ALL_BUILDS_DONE > /d/osel_builds_done.flag
