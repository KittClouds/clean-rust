# GENESIS Camp IV · IG-01M Microanatomy

## Disposition

**Stopped at M-Q.** The measurement-completeness gate did not pass after the single permitted repair. No dependent developmental measurements ran. This is a preserved failed engineering attempt, not a result about QPS, P2, allocator behavior, restart access, or retrieval performance.

Attempt: `genesis-camp-iv-ig01m-20261204-a001`  
Status: `failed_stop` · authority: `proposed` · retention: `metadata_only`

## What happened

The two supervised qualification attempts compiled against an isolated source copy on the capped G: scratch volume and wrote their resource receipts to the capped H: output volume.

1. Attempt 1 stopped during library compilation. The new P2 access-trace wrapper used a closure that returned a slice borrowed from its captured mutable decode buffer. Rust rejected the escaping borrow. The bounded runner recorded exit 101 after 73.08 seconds; peak Job Object commit was 484,237,312 bytes.
2. One instrumentation-only repair moved the borrowed-slice work into a lifetime-preserving helper. Attempt 2 compiled the engine, then stopped while compiling the synthetic controls: the test imported private `DensePos` from the wrong module and required `Serialize` for `AccessEvent`, which has no serialization contract. The test body never ran. The runner recorded exit 101 after 11.25 seconds; peak Job Object commit was 313,114,624 bytes.

Both runs stayed within their Job Object limits. Cumulative supervised time was 84.33 seconds. The fixed-capacity VHDX volumes supplied the hard scratch/output boundaries; the runner's sampled disk monitor is reported only as an early-stop aid. Both failures are retained in the resource ledger.

## Gate result and stop consequence

M-Q **failed**. Zero synthetic controls qualified because the test body did not execute. The required stop was applied after the permitted repair. No corpus construction, native query, golden suite, census, trace, allocator experiment, or replay was started. The isolated diagnostic source is retained under `diagnostic-source/`; the frozen parent source, prior attempts, and production system were not edited.

## Measurement questions

1. Did every mandatory measurement pass synthetic qualification? **No.** M-Q failed at test-target compilation.
2. What exact posting and numerical information was retained? **None in this attempt.** Prior IG-01R aggregates remain prior evidence and are not reinterpreted.
3. What is the actual ordered occurrence and stream geometry? **Unevaluated.**
4. What operations account for P2 navigation amplification? **Unevaluated.**
5. Which observed navigation work is potentially avoidable? **Unevaluated.**
6. What additional state would lawful restart access require? **Unevaluated.**
7. What reuse opportunities exist within individual queries? **Unevaluated.**
8. What compatible allocator and component measurements exist? **No component or allocator test ran.** Job commit and sampled disk figures are execution-envelope measurements only.
9. Which treatment triggers are supported, unsupported, or unevaluable? **Unevaluable; no treatment was considered or launched.**
10. Which IV-G3 hypotheses are justified by recovered anatomy? **None from this attempt.**
11. Which responsibilities remain unresolved? **M-Q and all dependent M1–M5 responsibilities.**
12. What can CONFLUENCE inherit? **Only the stop disposition, the two preserved compile failures, and the requirement to repair and requalify M-Q in a new attempt.** No information-anatomy claim transfers.

## Preservation and limits

The previous IG-01R / IG-02A attempt remains unchanged. This closeout does not establish measurement completeness, retrieval fidelity, semantic quality, treatment benefit, or production readiness. Do not resume the dependent workload in this attempt. Any repaired qualification belongs in a new append-only attempt with a fresh run identity.

During Library registration validation, the server rejected the first manifest before writing because its inherited LONGPROSE query hash was malformed. The pinned file was re-hashed directly; an append-only erratum preserves the original value, and the corrected value is used only in the registration manifest. No Library node was created by the rejected call, and this metadata correction has no scientific effect.
