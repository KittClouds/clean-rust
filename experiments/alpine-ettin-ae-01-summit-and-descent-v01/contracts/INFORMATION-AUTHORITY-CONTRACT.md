# AE-01 Information, Authority, and Capsule Custody Contract

**Contracts:** `contracts/AE-CAPSULE-V1-ABI.md`, `contracts/RESOURCE-AND-CUSTODY-PLAN.json`  
**Implementation:** `src/capsule.rs`, `src/exact_s0.rs`, `src/bin/ae01_cli.rs`

## 1. Support Event Source Authorities (`SourceAuthority`)
- `LAWFUL_OBSERVED`: Ground-truth lawful transition (immediate if `feedback_delay == 0`, else queued in `pending_feedback` until delivered via `feedback_events`).
- `NOISY_OBS`: Transition observed under declared per-slot flip noise rate `eps_noise` (`0.10` in `AE-STRESS` `stress_noisy`); updates Bayesian posterior without hard-zeroing consistent structural hypotheses.
- `WITHHELD`: No final world state provided; recorded in `event_consumption_ledger` without narrowing version space.
- `SHAM`: Non-authoritative decoy observation; recorded in ledger and ignored by lawful learners (`ExactS0Machine`).
- `CONFLICT`: Contradictory lawful observations driving consistent hypothesis count to `0` and forcing abstention.

## 2. Replay & Conflict Deduplication (`event_consumption_ledger`)
- Every acquired event hashes `(seq_idx, source_authority, prompt_text, initial_obs, final_obs, feedback_delay)` with SHA-256.
- Re-seeing the same `event_id` with an identical `payload_hash` returns `AcquireOutcome::ReplayIgnored` (idempotent; zero double-counting).
- Re-seeing the same `event_id` with a changed `payload_hash` returns `AcquireOutcome::ReplayConflict` and aborts any state update.
- This ledger is persisted inside `AE_CAPSULE_V1`'s `DEVELOPMENT` section across cold process restarts.

## 3. `AE_CAPSULE_V1` Fail-Closed Binary ABI
- Fixed `120`-byte header (`magic = b"AECAPV01"`, `format_version = 1`, `verification_scope = 0` (`RESEARCH_HOLD`), 6 bounded ID lengths `<= 256`, bounded `EXECUTION <= 64 MiB`, `DEVELOPMENT <= 64 MiB`, `AUTHORITY <= 1 MiB`, zero-filled reserved bytes `[64..120]`).
- Exact file length verification **before** any large allocation (rejects truncated buffers and trailing garbage bytes).
- `SHA-256` + `HMAC-SHA256` verification over `[0 .. len - 64]` before JSON parsing.
- Finite-float enforcement (`is_finite()`, rejecting `NaN`/`Inf` literals and strings in `EXECUTION` and `DEVELOPMENT`).
- Strict `expected_parent_gen`, `schema_id`, and `generation_authority == "PROPOSED_RESEARCH_HOLD"` validation.
- `atomic_restore` commits state only after all checks succeed; any failure leaves active machine state untouched.

## 4. `AE-CONFIRM` Custody Isolation
- `AE-CONFIRM` (1,200 groups) is written exclusively to `D:\Kinetic-Kammi\Research-Banks\AE-01\populations\confirm_custody\ae_confirm.jsonl` and sealed by `manifests/CONFIRM-CUSTODY-LOCK.json`.
- `ae01_cli eval-s0` blocks evaluation of `confirm_custody` / `ae_confirm` unless `STATISTICAL-PRECOMMITMENT.json` and `SPECIMEN-FREEZE-MANIFEST.json` are both locked and `--allow-confirm` is explicitly supplied.
