#!/bin/bash
cd "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine-scale-w1-c128"
CARGO_TARGET_DIR="C:/Users/shuga/AppData/Local/Temp/claude/b481879dcb68434f/f69225e4-8e9e-480e-a43d-bf44541425d3/scratchpad/addendum/golden/target-c128-w1h" cargo build --release --features w1_active --bin gen-golden > "C:/Users/shuga/AppData/Local/Temp/claude/b481879dcb68434f/f69225e4-8e9e-480e-a43d-bf44541425d3/scratchpad/addendum/golden/build_c128_w1h.log" 2>&1
echo "c128 build exit $?"
"C:/Users/shuga/AppData/Local/Temp/claude/b481879dcb68434f/f69225e4-8e9e-480e-a43d-bf44541425d3/scratchpad/addendum/golden/target-c128-w1h/release/gen-golden.exe" verify > "C:/Users/shuga/AppData/Local/Temp/claude/b481879dcb68434f/f69225e4-8e9e-480e-a43d-bf44541425d3/scratchpad/addendum/golden/verify_c128_w1h.json" 2> "C:/Users/shuga/AppData/Local/Temp/claude/b481879dcb68434f/f69225e4-8e9e-480e-a43d-bf44541425d3/scratchpad/addendum/golden/verify_c128_w1h.err"
echo "c128 verify exit $?"
cd "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine-scale-w1"
CARGO_TARGET_DIR="C:/Users/shuga/AppData/Local/Temp/claude/b481879dcb68434f/f69225e4-8e9e-480e-a43d-bf44541425d3/scratchpad/addendum/golden/target-p32-w1h" cargo build --release --features w1_active --bin gen-golden > "C:/Users/shuga/AppData/Local/Temp/claude/b481879dcb68434f/f69225e4-8e9e-480e-a43d-bf44541425d3/scratchpad/addendum/golden/build_p32_w1h.log" 2>&1
echo "p32 build exit $?"
"C:/Users/shuga/AppData/Local/Temp/claude/b481879dcb68434f/f69225e4-8e9e-480e-a43d-bf44541425d3/scratchpad/addendum/golden/target-p32-w1h/release/gen-golden.exe" verify > "C:/Users/shuga/AppData/Local/Temp/claude/b481879dcb68434f/f69225e4-8e9e-480e-a43d-bf44541425d3/scratchpad/addendum/golden/verify_p32_w1h.json" 2> "C:/Users/shuga/AppData/Local/Temp/claude/b481879dcb68434f/f69225e4-8e9e-480e-a43d-bf44541425d3/scratchpad/addendum/golden/verify_p32_w1h.err"
echo "p32 verify exit $?"
echo GOLDEN_DONE
