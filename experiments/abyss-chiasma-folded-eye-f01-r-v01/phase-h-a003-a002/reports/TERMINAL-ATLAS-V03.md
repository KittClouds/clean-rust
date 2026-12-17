# CHIASMA F01-R · Phase H A002 Terminal Atlas V03

Attempt: phase-h-a003-a002  
Disposition: F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER  
Scientific qualification: HOLD  
Build target: D:\abyss-chiasma-folded-eye-f01-r-target  
Candidate binary SHA-256: 2fba1dbefaf967615b1bf70713f44c09401b88b49af4b500dd383cee720c5060

## Gate result

- HG0 predecessor custody passes within the mutable-ledger boundary. Pinned manifest identities match. The custody receipt verifies 161 immutable V01 entries and 424 immutable V02 entries; two shared resource-accounting entries evolved and reconcile.
- HG1 passes: 5/5 malformed or stale receipt controls refused; signed-zero identity preserved.
- HG2 passes: 20 invalidations, 5 conflict refusals, 0 stale-summary leaks.
- HG3 controls pass for oscillation, 10x query-norm scaling, low/high rebase and binade-crossing translation.
- HG4 passes for revoked and score-only anchor refusal, clean readmission, and separate-process checkpoint recovery. The checkpoint is 209 bytes; the independent exact-rational verifier passes 7/7 checks.
- HG5 is blocked. The single timing preflight sampled 22.33%, 16.06%, and 15.95% background CPU against a 15% ceiling. It failed before candidate launch. No latency percentile, crossover or per-arm economics is reported.
- HG6 local evidence is sealed by manifest V03. The ORRAENIX proposed registration/readback is a post-seal excluded record.

## Frozen parity and regression

The final A002 binary passes six DEV/SELECT/STRESS by warm/file-backed-no-buffering parity batches: 1,728/1,728 outputs, zero mismatches, 288 per population/stratum. Current A002 release tests pass 3/3. The inherited A003 review recorded its 18/18 native tests separately; those are not counted as A002 tests.

## Lifecycle observations

The bounded overlap control created 5 generations and 4 receipts, with 4 Eyes per receipt and 24 arm/epoch outputs. Payload retention was 30,720 bytes before GC, 18,432 while pinned and 6,144 after release and GC. Allocator-live bytes changed from 49,873 to 24,657. This is a bounded lifecycle control, not the required six-arm economic matrix.

Source review found three implementation gaps: E2 is exact sparse-delta evaluation instead of the specified asynchronous bound and persistent summary; E4 lacks admitted multianchor lineage and uses exact fallback; E5 uses an operation-count branch and cannot show cost-aware selection. The serialized receipt uses a process-local synchronous channel and digest check. No inter-process delivery economics were measured.

## Scientific boundary

Warm/cold crossover, E5-versus-E0 advantage, break-even horizon, physical-device traffic and energy conclusions remain unavailable. The negative ledger separates unavailable measurements from adverse results. No promotion, F02 execution or production integration is authorized.
