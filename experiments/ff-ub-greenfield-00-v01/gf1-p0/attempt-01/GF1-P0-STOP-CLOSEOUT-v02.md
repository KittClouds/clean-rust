# GF1-P0 First Light · Corrected Stop Closeout v02

**Run:** `GF1-P0-FIRST-LIGHT-20261203-01`  
**Disposition:** `PRESERVED_STOP_INFORMATION_BOUNDARY_AND_RESOURCE_GATE`  
**Qualification:** HOLD

The v01 contract sealed and passed its pre-model audit. The 32-state DEV-A population passed its integrity audit. A later source review found that both `prepare_population()` and `audit_population()` read the full escrowed `DEV-A-TRUTH.jsonl` before a prediction commit. This violates v01's `prediction_commit_before_truth_open=true` rule. The audit uses construction cells, valid action IDs and hidden graph edges. The values did not enter model runtime, but the escrow artifact was read before the contract allowed it.

The independent population audit's row-integrity findings remain useful, but its PASS cannot qualify the run's truth-access boundary. Earlier v01 closeout statements that said no DEV-A truth was opened are superseded by the correction receipt; earlier files remain preserved unchanged.

The model phase also stopped before tokenizer/model/CUDA contact because `GlobalMemoryStatusEx` reported 34,239,672,320 bytes against a 34,359,738,368-byte floor. No parity, feature extraction, prediction commit, task scoring or qualification result exists.

This run is closed. Do not retry or reinterpret it. A fresh authorization and versioned contract are required before another model-facing attempt.
