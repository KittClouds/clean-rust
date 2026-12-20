# SCIENTIST HANDOFF · MEMORPHOSIS M00

**Campaign:** `memorphosis-m00-memory-native-inference-v01`
**Disposition / Qualification:** **`HOLD`** (awaiting independent scientific review)

## 1. Executive Verdict
We built and evaluated a complete, standalone pure-Rust + NVRTC SM 8.6 + AVX2/F16C memory-native inference engine for `Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PTQ1_0-mtp.gguf` (`6,232,818,944 B`, SHA-256 `9b27a5d65c38ab6e2d0f8a16e04468ac1713176ee779d270dff33e4282d8c97f`) in `C:\code land\clean-rust\experiments\memorphosis-m00`.

- **Functional & Numerical Parity:** **`21/21`** live parity receipts passed across 64-layer trace checkpoints (`node_0` to `result_output` `-924026.36` vs `-924364.56`, `0.036%`), CUDA Graph decode vs eager, full & partial speculative DeltaNet rollback (`accept=0`, `accept=1`), live host RAM session snapshot/restore, `blk.64` Q4_0 MTP drafting (`15217 == 15217`), and Hybrid GPU-suffix + CPU-L3-prefix LSE attention.
- **Core Architectural Discoveries:**
1. Zero-overhead **`1.75 bpw` K-major SoA** repacking beats both native AoS (13.02x faster, 334.0 GB/s) and `+21.4%`-bloated `2.125 bpw` bit-sliced/dp4a planes while fitting cleanly alongside active desktop load (~4.37 GiB VRAM headroom).
2. Host-pinned `token_embd.weight` (`~6.6 us` p50 lookup) saves `265 MiB` VRAM with negligible latency.
3. Dynamic-position **immutable CUDA Graph** capture eliminates dispatch tax across all 64 layers (`83.0 us` vs `581.4 us`, reaching `47.15–50.35 tok/s` AR decode on `tg64`/code).
4. **Honest Negative Results:** CPU L3 prefix splitting loses while KV fits in VRAM (`29.89 vs 35.05 tok/s` at 1024 tok), sequential `k=1` MTP trails Graph AR without batched verification (`36.93 vs 46.97 tok/s` on prose despite 88% accept), and pure-NVRTC ternary unpacking trails PrismML's hand-tuned CUDA MMQ assembly (`86.33 tok/s`).
- **Held-Out Predictive Validation:** Mean model prediction error = **62.99%**, max policy selection regret = **14.73%** across `PREDICTION-ATLAS.json`.

## 2. Reproduce All Verification & Benchmarks
```powershell
Set-Location "C:\code land\clean-rust\experiments\memorphosis-m00"
cargo clippy --all-targets -- -D warnings
cargo test --release
cargo run --release -p memorphosis-cli -- anatomy
cargo run --release -p memorphosis-cli -- observatory --replicates 30
cargo run --release -p memorphosis-cli -- bench
cargo run --release -p memorphosis-cli -- finalize
```
