# DV-WM-01D-R Native Consumer Interface Specification

1. **Generation Artifact & Lifecycle (`src/wm01dr_generation.rs`):**
   - Binary container `.wm01drgen` (`WM1R`, v1, SHA-256 payload digest, pinned `DVRVGEN2` parent binding).
   - `Wm01drGenerationManager::{new, load_and_verify, bind_active, rollback}` enforces fail-closed load, checksum validation, atomic binding, and instant parent rollback.
   - `Wm01drLearnedGeneration::{active_weights_bytes, diagnostic_weights_bytes, capability_descriptor_json}` keeps active inference weights (`6,752 B`) segregated from retained diagnostic metadata (`12,736 B`).
2. **Primary Native Entrypoint (`execute_wm01dr_native_prepared`):**
   - Operates directly on `&DemandDocWorkspace<'_>`, `&ComposedCapsule`, `&Wm01drLearnedGeneration`, `ExecutionMode`, `mask_zero_evidence`, `disabled_base`, `&mut DemandScratchArena`, and `&mut Wm01drNativeLedger`.
   - Zero `OperationalDocument` copies, zero `Vec<String>`, zero per-candidate heap churn on arena reuse.
3. **Invariant Guarantees:**
   - `disabled_base == true` or `mask_zero_evidence == true` returns exact `DVRVGEN2` frozen dispositions with `0` diffs.
   - `ExecutionMode::CausalPrefixOnly` processes candidates `0..M` strictly left-to-right (`STOP_CERTIFIED` / `Consequence` / `READ(0..i)` / `EI5` / `Scalar L4` -> `write_candidate_causal_slabs`), preserving Pass-1 continuation writes on `STOP_CERTIFIED` candidates (`0` diffs vs full evaluation).
   - Also exports parity harness `verify_op_doc_parity_against_d8` (`src/wm01dr_r1_native.rs`), 4-world evaluator `evaluate_ri_corruption_suite` (`src/wm01dr_r2_integrity.rs`), and consequence/certificate audit `run_certified_stopping_audit` (`src/wm01dr_r3_counterfactual.rs`).
