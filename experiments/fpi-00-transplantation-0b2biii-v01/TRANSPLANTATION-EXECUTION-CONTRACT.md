# FPI-00 Stage 0B.2B-III-T0 — Transplantation Execution Contract (`FPI-00-0B2BIII-TRANSPLANT-V01`)

- **Campaign:** `fpi-00-transplantation-0b2biii-v01`
- **Run ID:** `FPI-00-0B2BIII-TRANSPLANT-V01`
- **Science Lead:** Scientist 1 | **Operator:** Antigravity
- **Authorization Executed:** `BOUNDED_SAME_CHECKPOINT_H0_FUNCTIONAL_TRANSPLANT_ONLY`
- **Qualification:** **`HOLD`** (Cross-checkpoint transfer, continued learning `H1+`, and `54`-rule `DEV_CONFIRM` remain held/unmaterialized)

## 1. Compatible Host, Pair Lock & Clean-Exchange ABI (`Gates 01–06`)

- **Same-Checkpoint Requirement:** Principal frozen specimens `K_M11_s20261204_u300` (`b51d7ff4...`) and `K_M11_s20261205_u300` (`87a5c6da...`) are evaluated strictly separately. Zero raw `P` transfer across checkpoints or differing coordinate frames ([COMPATIBLE-HOST-AND-FRAME-RECEIPTS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-transplantation-0b2biii-v01/COMPATIBLE-HOST-AND-FRAME-RECEIPTS.json)).
- **Constructed Pairs (Pre-Locked Before Any Forward Pass):** `216` authorized pairs (`432` independent instances) spanning `Pair_K_Compat` (`54`), `Pair_K_Incompat` (`54`), `Pair_G_Compat` (`54`, incl. `27` `G_Novel`), and `Pair_G_Incompat` (`54`, incl. `28` strict `G_Novel`), with `0` `DEV_CONFIRM` rules in original or `G1` frames ([DONOR-RECIPIENT-POPULATION-LOCK.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-transplantation-0b2biii-v01/DONOR-RECIPIENT-POPULATION-LOCK.json)).
- **Complete Recipient Reset Contract (`Gate 04`):** `h = 0.0`, `M_payload = 0.0`, **`M_meta = -1.0`**, `P_ctx0 = 0.0`, `P_ctx1 = 0.0`, `tick = 0`, `handle_ledger = {}`, `consumed_handles = set()`, `omega_cache = None`. `C_omega` is recomputed strictly from the post-install state.
- **Terminal Boundaries (`Gate 19`):** `H0` immediate execution only; zero weight optimization, zero cross-seed or cross-frame raw transfer, zero continued-learning `H1+` updates, zero protected evaluations.
