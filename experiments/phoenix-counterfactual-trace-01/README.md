# Phoenix 5-Stage Counterfactual Trace Investigation (`phoenix-counterfactual-trace-01`)

Isolated, strictly diagnostic (no-repair) counterfactual tracing harness evaluating **Phoenix** across Stages 1 through 4c (`phoenix-alex`, `phoenix-dynamic-ner`, `phoenix-chunker`, `phoenix-graph-rebuild`), plus a **Stage 5 shadow diagnostic** (`NOT_EXERCISED_SHADOW_DIAGNOSTIC_ONLY`) using `BANK_V5_INQUIRY_V1` (`bank-v5-engine.exe` + `ff-s15-bank-05/reference.py`).

## Read-Only & Isolation Policy

- **Zero modifications** to `rust-native/phoenix/**`, `docs/**`, `experiments/ff-s15-bank-01..05/**`, or `C:/phoenix-data/banks/**`.
- All Cargo compilation targets reside under `D:/cargo-targets/phoenix-cf-trace-01` (with `--target-dir D:/cargo-targets/phoenix-cf-trace-01-native-check` for isolated native `--locked` crate tests).
- All Python runs use `python -B` (`sys.dont_write_bytecode = True`).

## Reproduction Commands

```powershell
# 1. Native crate unit & integration tests (--locked --lib --tests in isolated target-dir)
cargo test --manifest-path "c:/code land/clean-rust/rust-native/phoenix/Cargo.toml" `
  -p phoenix-alex -p phoenix-dynamic-ner -p phoenix-chunker -p phoenix-graph-rebuild `
  --locked --lib --tests --target-dir D:/cargo-targets/phoenix-cf-trace-01-native-check

# 2. Run Rust counterfactual trace binary across all frozen fixtures + CF-03 saturation probe
cargo run --manifest-path "c:/code land/clean-rust/experiments/phoenix-counterfactual-trace-01/Cargo.toml" `
  --target-dir D:/cargo-targets/phoenix-cf-trace-01 -- `
  --fixtures "c:/code land/clean-rust/experiments/phoenix-counterfactual-trace-01/FROZEN-FIXTURES.json" `
  --out "c:/code land/clean-rust/experiments/phoenix-counterfactual-trace-01/rust_traces.json"

# 3. Analyze traces, verify Stage 5 shadow parity, and emit TRACE-MATRIX.json + MINIMIZED-COUNTEREXAMPLES.json
python -B "c:/code land/clean-rust/experiments/phoenix-counterfactual-trace-01/run_traces.py"
```

## Artifacts

- [FROZEN-CONTRACT.json](file:///c:/code land/clean-rust/experiments/phoenix-counterfactual-trace-01/FROZEN-CONTRACT.json) — Frozen stage boundary definitions, classification labels, and document SHA-256 digests (`contract_sha256 = 48b1799776fbaf4f84756c04a647da8d86032d773bb599cbe9a32caac9b541c5`).
- [FROZEN-FIXTURES.json](file:///c:/code land/clean-rust/experiments/phoenix-counterfactual-trace-01/FROZEN-FIXTURES.json) — Frozen 21 counterfactual fixtures across `CF-01`..`CF-04` (`fixtures_sha256 = 9671009ee3b3fec791f56a8b60949fbbaf65bae54efb521a00263f959ce8968b`).
- [NATIVE-TEST-RECEIPT.json](file:///c:/code land/clean-rust/experiments/phoenix-counterfactual-trace-01/NATIVE-TEST-RECEIPT.json) — Native `cargo test --lib --tests` results (`243 passed; 1 failed; 0 ignored`).
- [src/main.rs](file:///c:/code land/clean-rust/experiments/phoenix-counterfactual-trace-01/src/main.rs) — Rust trace harness calling `phoenix-alex`, `phoenix-dynamic-ner`, `phoenix-chunker`, and `phoenix-graph-rebuild` directly.
- [run_traces.py](file:///c:/code land/clean-rust/experiments/phoenix-counterfactual-trace-01/run_traces.py) — Counterfactual analyzer, divergence localizer, and Stage 5 shadow diagnostic runner.
- [TRACE-MATRIX.json](file:///c:/code land/clean-rust/experiments/phoenix-counterfactual-trace-01/TRACE-MATRIX.json) — Complete trace matrix across all 21 frozen fixtures, the auxiliary `cf03_budget_saturation_21plus_probe`, and Stage 5 shadow cases.
- [MINIMIZED-COUNTEREXAMPLES.json](file:///c:/code land/clean-rust/experiments/phoenix-counterfactual-trace-01/MINIMIZED-COUNTEREXAMPLES.json) — Minimal failing inputs, verified evidence, and localized root causes.
- [REPORT.md](file:///c:/code land/clean-rust/experiments/phoenix-counterfactual-trace-01/REPORT.md) — Executive findings, stage-by-stage attribution, and negative/positive controls.
