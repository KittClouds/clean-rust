# GF0-A Execution Contract

**Campaign:** ff-ub-greenfield-00-v01  
**Stage:** GF0-A  
**Status:** OWNER:GO received; implementation and synthetic tests authorized  
**Classification:** Pure computational composition engineering  
**Qualification:** HOLD  
**Date:** 2026-12-03

## Objective and boundary

Implement the action-level composition of synthetic Q and N observer outputs, with a legacy binary adapter and a typed uncertainty-preserving adapter. Compare production functions with an independent deterministic reference over a finite synthetic domain.

This stage does not run the historical R/Q/N policies. It does not use examples from historical populations, labels, oracle files, or model outputs. Correct composition over the synthetic interface establishes software semantics only; it does not establish relational understanding or task capability.

## Inputs and inherited identity

The source identity verification receipt records the FF-UB-53 v02 release manifest, recovered native contract, source files, model-head/scaler hashes, and inherited FF-UB-25/26 source identities. Verification is by byte length and SHA-256 only; no checkpoint was loaded and no historical scoring or replay was run.

R1 is inherited as completed retrospective developmental analysis with qualification HOLD. Its prior truth authorization is consumed and is not reused. No historical oracle or local decision ledger is opened by GF0-A.

## Authorized outputs

- Canonical observer-action interface.
- GF-C0-Legacy: return CONTINUE(p) only when Q and N both select the same valid non-STOP premise p; return legacy STOP otherwise.
- GF-C0-Typed: represent CONTINUE, COMPLETE, BLOCKED, and UNKNOWN distinctly. COMPLETE requires explicit GoalReached evidence. Two observer STOPs without external terminal evidence are UNKNOWN, not COMPLETE. A verified absence of applicable continuation is BLOCKED.
- Independent reference implementation with a separate decision path.
- Synthetic action-level tests, exhaustive finite-domain comparison, metamorphic controls, and the declared legacy Q-first equivalence check. Q-first equivalence assumes N is well-formed and in-menu; a skipped N call cannot validate N output.
- A one-thread, diagnostic microbenchmark of the composition calls. Timing is descriptive only; no performance threshold or relational-capability claim is attached.
- Execution identity, resource and negative-data records, test results, and scientist handoff.

No additional behavior beyond this composition contract is implemented.

## Resource envelope and preflight

Proposed envelope: CPU only, at most two execution threads, at most 300 cumulative CPU seconds, incremental memory target below 64 MiB, no GPU allocation, no dependency installation, isolated workspace.

Preflight on 2026-12-03 found:

- Cargo 1.96.0 and rustc 1.96.0 already installed.
- 16 logical processors visible; builds use one Cargo job plus rustc codegen-units=1, and tests use at most two threads with the runner restricted to two processors.
- Approximately 10.0 GB free physical memory at check time.
- C: had approximately 228.2 GB free; D: had approximately 384.8 GB free.
- Only C: and D: were mounted. D:\phoenix-target-overgraph exists and is used as the configured build-target root; source and copied test runner remain under the isolated C: workspace.
- The Rust crate uses only the standard library; Cargo is invoked offline.

The unit is intentionally small and uses borrowed slices without heap allocation in composition calls. Build/test peak process memory and CPU are recorded in RESOURCE-LEDGER.jsonl. If the measured work exceeds the authorization envelope, stop and preserve the receipt.

## Execution order

1. Hash-check inherited identity inputs and record SOURCE-IDENTITY-VERIFICATION-v01.json.
2. Freeze these action semantics and interface docs for GF0-A.
3. Compile the dependency-free crate into the D: target directory with one build job.
4. Copy the integration-test executable to the C: workspace and run it there with a maximum of two test threads.
5. Record test outcomes and resource receipts. Correct only GF0-A implementation defects, preserving every failed attempt and rerunning only synthetic tests within the same envelope.
6. Stop at GF0-A closeout. GF1 is not authorized.

## Explicit exclusions

No R1 truth ledger or other oracle access; no historical policy replay; no population-scale evaluation; no encoder extraction; no tokenizer/model/CUDA contact; no fitting; no protected or terminal evaluation; no deployment; no canonical promotion; no routing by gold labels or hidden family membership.
