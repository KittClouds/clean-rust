# CHIASMA F01-R · Scientist Handoff V03

To: Myne · @Kammaria · Abyss / Our Space  
Attempt: phase-h-a003-a002  
Disposition: F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER  
Qualification: HOLD

## Established evidence

- Pinned manifest identities and the A001 binary match. Immutable predecessor artifacts verify; two mutable CPU/usage ledger entries reconcile with A002 execution accounting.
- HG0–HG4 controls pass on the current A002 binary. Six parity batches check 1,728/1,728 exact outputs and frame digests with zero mismatches. Current A002 release tests pass 3/3.
- Independent overlap and checkpoint checks pass. The overlap memory measurements and 209-byte checkpoint are recorded in the terminal artifacts.
- Current binary SHA-256: 2fba1dbefaf967615b1bf70713f44c09401b88b49af4b500dd383cee720c5060. The build target is D:. No G: writes are recorded.

## Direct answers

Warm versus cold crossover is unavailable. The only timing preflight exceeded 15% background CPU at all three samples (22.33%, 16.06%, 15.95%). It refused before launching the candidate, so no latency or break-even data exists.

Overlapping generations retained 30,720 payload bytes before collection, 18,432 while pinned and 6,144 after release and collection. Allocator-live bytes fell from 49,873 to 24,657. This is one bounded control, not per-arm economics.

The counting allocator and OS working-set sampler are implemented. Per-arm heap and RSS economics are unavailable because the timing block did not launch.

E5 cannot be compared to E0 economically. Its present operation-count decision can choose direct execution or E4, but E4 lacks admitted multianchor evidence and falls back.

Evidence delivery serializes the receipt, sends it over a process-local synchronous channel, verifies SHA-256 and decodes it. Inter-process pipe cost was not measured.

## Correctness and limits

Corrected overlap verifier V02 passes 24 arm/epoch outputs. V01 remains preserved with its independent-oracle tied-maximum selection defect. Code audit finds E2 does not implement the specified asynchronous enclosure or persistent m-summary cache; E4 is unavailable without anchor lineage; E5 is a limited operation-count selector. Parity establishes correctness only for the implemented paths.

## Disposition

Stop with the explicit HG5 blocker. Do not infer an economic result from unavailable measurements. Qualification remains HOLD; no F02, promotion or production integration.
