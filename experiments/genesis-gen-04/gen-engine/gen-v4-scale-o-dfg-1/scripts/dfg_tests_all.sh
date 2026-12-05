#!/usr/bin/env bash
set -u
T="C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine-scale-o-dfg-1"
cd "$T"
run() { name=$1; feats=$2; tdir=$3
  if [ -n "$feats" ]; then CARGO_TARGET_DIR=$tdir cargo test --release --features "$feats" > /d/dfg_test_$name.log 2>&1; else CARGO_TARGET_DIR=$tdir cargo test --release > /d/dfg_test_$name.log 2>&1; fi
  echo "$name TEST_EXIT=$?" >> /d/dfg_tests_all.log; }
run default "" /d/dfg-test-default
run dfg1a "dfg_1a" /d/dfg-test-1a
run dfg1b "dfg_1b" /d/dfg-test-1b
run dfgshadow "dfg_shadow" /d/dfg-test-shadow
run dfgdstrict "dfg_shadow,dfg_defect_strict" /d/dfg-test-dstrict
run dfgdmixed "dfg_shadow,dfg_defect_mixed" /d/dfg-test-dmixed
echo ALL_TESTS_DONE >> /d/dfg_tests_all.log
touch /d/dfg_tests_done.flag
