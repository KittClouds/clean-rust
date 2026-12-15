# GENESIS Engineering III — REFINERY II closeout

**Attempt:** `genesis-refinery-rf03-rf04-v01`  
**Parent:** RF0102, W1-H / IDX-P1, GNRF v1  
**Disposition:** bounded synthetic lifecycle candidate ready for independent engineering review; broader workspace regression and economic superiority remain unestablished.

## Result

The isolated `genesis-core` / `genesis-types` release package now exposes a whole-artifact-pinned compiled-open path with a caller-selected size ceiling. It checks size before digesting or parsing, then verifies whole-file and section integrity plus generation/configuration bindings. The host must check the file length before allocating the input buffer. The GNRF format and native scoring remain unchanged.

A standalone release package was assembled with source, locked manifest, and three exact release executables: the W1-H/IDX-P1 golden runner, a synthetic host example and a lifecycle measurement example. Release identities and file hashes are in `release/rf03-rf04-v01/RELEASE-MANIFEST-V01.json`.

## Acceptance gates

| Responsibility | Result |
|---|---|
| Protected reference | 470/470 parent files match the preflight inventory. |
| Frozen computational modules | All 13 match the protected RF0102 release. Eleven also match the original freeze source. The two known additive snapshot-plumbing changes (`direct_runtime.rs`, `pipeline.rs`) are inherited unchanged. |
| Dependency boundary | Release lock matches parent byte-for-byte; no SQLite, ONNX or WGPU in normal/build closure. |
| Native identity and bounded open | Passed; whole-artifact root and caller byte ceiling are checked before parsing. |
| Synthetic host lifecycle | Passed: generation pinning, replacement/addition/withdrawal, source permission recheck, corrupt candidate refusal, stale competition and acknowledgment-loss recovery. |
| Current release-package tests | 60 passed, 0 failed across all targets with `refinery_diagnostics`. |
| W1-H / IDX-P1 compiled reopen | 7,120 checks, 0 mismatches. |
| W1-E / IDX-P1 | Reused the unchanged parent source-rebuild receipt (7,120/7,120); not rerun through compiled reopen. |
| Scoped Clippy | Exit 0. Inherited warnings remain; none were reported in the new bounded API, compiled-format code or RF03 host examples. |
| Owner-approved resource caps | Enforced by the supervised process group. Every ledger event reports matching Job Object limit readback; measured maxima are in the resource passport. |
| Broader copied-workspace regression | Could not start because an external Phoenix path dependency manifest is absent. No Phoenix source was changed. |

## Economics

The same 150-document S01 fixture produced identical 372,257-byte representation and exact Q01 result digest on the protected parent and successor. Each candidate open reported zero source-builder calls. Across three warm-cache repeats, the parent compiled-open median was 3,617 µs and the candidate median was 3,944 µs. This is not a speed win. The sample is too small and too cache-sensitive for a causal timing claim. The successor adds explicit artifact identity and caller admission, not demonstrated economic superiority.

## Qualification limits

The historical GE-03 V01 versus GE-03C A004 test-count difference (98 versus 95) remains unreconciled. The preserved records do not contain enough per-test detail to infer a cause. The present 60-test package result is separately reported and does not retroactively repair that history.

GNRF stays an owned/deserialized snapshot. Production, Memory Ascent, source authorization, publisher authentication, power-loss durability, physical artifact reclamation, large-corpus economics and semantic correctness remain open. This is not an install or promotion.

## Review questions answered

1. **Can a host reopen prepared state without rebuilding?** Yes; instrumented fresh-process opens report zero source-builder calls.
2. **Is native retrieval preserved?** Yes within the W1-H/IDX-P1 golden domain and the tested S01 Q01 projection.
3. **Are generation and source identities checked?** Yes; host resolution binds document, revision, digest and byte range, and the host pins a generation.
4. **Can readers safely span replacement?** Yes within the synthetic host fixture; old readers retain the prior generation and new readers match a separately built reference.
5. **Are source permissions checked before bytes are returned?** Yes in the synthetic host test, including a denial after revocation.
6. **Are incomplete, corrupt and competing publication states explicit?** Yes in the tested host fixture.
7. **Are outputs independently checkable?** The release has exact SHA-256 identities, unchanged golden references, a host-state test oracle and preserved execution logs.
8. **Were frozen modules modified?** No; all 13 equal the protected parent.
9. **Are regressions complete?** The isolated release package and W1-H golden passed; broad workspace regression remains blocked by the missing external manifest, and W1-E evidence is inherited rather than rerun.
10. **What remains before broader lifecycle qualification?** Larger/cold measurements, real host-specific publication and crash tests, persistence reclamation, and separately authorized integration.

## Next step

Return the source package, binaries, measurements, receipts and residuals for independent engineering review. Prepare the separate GE-05 proposal, but do not execute it here. Do not integrate this candidate into Memory Ascent without a separate commission.
