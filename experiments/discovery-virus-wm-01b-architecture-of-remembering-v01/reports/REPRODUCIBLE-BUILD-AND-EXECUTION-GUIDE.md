# Reproducible Build and Execution Guide (`DV-WM-01B · Phase B`)

- **Repository Root:** `C:\code land\clean-rust\experiments\discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Bulk Storage Root:** `D:\Kinetic-Kammi\Research-Banks\DV-WM-01B`
- **Rust Toolchain:** Native `cargo` (`edition = "2021"`, `opt-level = 3`, `lto = "thin"`, `codegen-units = 1`, zero external crates).

## 1. Prerequisites & Immutable Generation Pinning

Verify frozen parent generation & authorized views exist with exact SHA-256 digests (`manifests/SOURCE-AND-GENERATION-FREEZE.json`, `manifests/POPULATION-AND-EXPOSURE-MANIFEST.json`):
- `D:\Kinetic-Kammi\Research-Banks\DV-RV-01\frozen_rendezvous_gen_v2.bin` (`877,755` B, SHA-256 `91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`).
- `D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1\{da_reg_operational.jsonl, da_select_operational.jsonl}` and `evaluator_only\{da_reg_evaluator.jsonl, da_select_evaluator.jsonl}`.
- `D:\Kinetic-Kammi\Research-Banks\DV-WM-01A\manifests\bv2_nonfresh_da_reg_select_overlay.jsonl` (`696,521` B, SHA-256 `6eba71ac8c68aceca37b32700dba97e48500ae704891e891e67cc54508ee3740`).

## 2. Stage-by-Stage Execution Order (PowerShell)

```powershell
Set-Location 'C:\code land\clean-rust\experiments\discovery-virus-wm-01b-architecture-of-remembering-v01'

# Stage B0: Reconcile WM-01A W1-W2, k=1 curve, occurrence census, and B0.5 controlled feature twins
cargo run --release --bin wm01b_b0_reconcile

# Stage B1-B3 + B5 exact incumbent screening (--phase reg -> PROSPECTIVE-POLICY-FREEZE.json)
# followed by frozen prospective comparison on clean DA-SELECT (--phase select)
cargo run --release --bin wm01b_exact_run -- --phase reg
cargo run --release --bin wm01b_exact_run -- --phase select
# Or run both prospectively in sequence: cargo run --release --bin wm01b_exact_run -- --phase both

# Stage B4 Math: Controlled associative arithmetic & synthetic experiments AM-A..AM-E
cargo run --release --bin wm01b_b4_math

# Stage B4-Natural (AM-F, AM-G, AM-H) + Stage B5 (2x2 Entity x Regime & Section 21.3 transitions)
cargo run --release --bin wm01b_b4_b5_natural

# Stage B6 Economics: 19 workloads x 9 arms x 3 child processes (90 obs/cell) + byte ledgers
# Run sequentially when no competing builds are active (adaptive host isolation >=15% threshold)
cargo run --release --bin wm01b_b6_bench
```

## 3. Verification & Test Commands (Run `wm01b_b7_verify` Last)

> [!IMPORTANT]
> Run `wm01b_b7_verify` **after** `cargo test --lib`, because `cargo test --lib` runs the inherited `verification::tests::wave2_complete_verification_generates_all_receipts_and_report` unit test which writes DV-RV-01 receipts under `receipts/`. Running `wm01b_b7_verify` last writes WM-01B's 46-control `NEGATIVE-CONTROL-RECEIPT.json` and `INDEPENDENT-VERIFICATION-RECEIPT.json`.

```powershell
cargo test --lib                           # 71/71 unit & parity tests
cargo test --test associative_math_tests   # 9/9 clean-room associative operator math tests
cargo test --test wm01b_negative_controls  # 8/8 integration negative control tests
cargo run --release --bin wm01b_b7_verify  # Full 46/46 WB-NC01..46 verifier + source audit + SHA ledger
```
