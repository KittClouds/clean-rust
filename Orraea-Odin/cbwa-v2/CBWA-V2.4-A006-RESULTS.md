# CBWA v2.4 · A006 Results

**Attempt:** `cbwa-v2-a006`  
**Date:** 2026-12-18  
**Authority:** proposed research evidence  
**Qualification:** HOLD  
**Review:** AI-only implementation and test review

## Result

The learning and untrusted-intake path compiles under Odin `dev-2026-12` with `-o:speed -microarch:native -vet -vet-packages:cbwa_v2` and bounds checks enabled. The full package test suite passed **28/28** tests with Odin memory tracking active; the runner emitted no leak or bad-free diagnostic. The fixed-seed build also passed the rent regression bench and deterministic red-team bench.

The red-team bench used seed `20261218` and 256 cases:

| Check | Result |
| --- | ---: |
| Satisfiable tiny-world authorization cases exhaustively checked | 243 |
| Bounded model-count interval cases | 256 |
| Unrelated contradiction isolation checks | 64 |
| Relevant contradiction quarantine checks | 64 |
| Untrusted proposer packets | 256 |
| False `Auth_Proven` / false orphan / interval exclusion | 0 / 0 / 0 |
| Conflict-scope / quarantine failures | 0 / 0 |
| Proposer false authority / spoofed source acceptance | 0 / 0 |
| Duplicate replay / forged outcome acceptance | 0 / 0 |

The T10 regression bench reported stationary `Rent_Gated_CBWA=13,548`, 40 evictions; under the `t=250` regime shift it reported `12,884`, 44 evictions, 4 readmissions, and 0 stale active laws. These figures are retained as regression output, not a new rent-economics claim.

## Implemented behavior

- A contingent action can request a one-step question selected from supplied question metadata. Only certified world splits or threshold-resolving posterior splits qualify; ties prefer lower cost, then lower worst-branch mass, then stable question ID.
- A Servois counterexample first requires exact trusted execution-evidence receipts for all success rows and the counterexample. An unverified packet cannot retire a law. The loop then refutes the parent and either admits an empirical guarded rewrite, reports insufficient/unseparable observations, or emits a `Missing_Distinction` witness.
- The proposer intake binds claimed origins only through a trusted source mapping and transport-authenticated source ID. Exact packet retries return the prior receipt; changed content under the same `(source_id, proposal_id)` is rejected.
- Partial observations retain an explicit observed mask. A value outside that mask is rejected; missing values are never converted to false.
- Other-mind disclosure reveals only the requested bit if that event read it. Claim checking is limited to the same event or one direct causal-parent edge and current history generation.

## Limits and disposition

This is a research-kernel and adapter result. It does **not** show an actual language model or real Servois proposer learning from messy field data. The input trust registries are in-process control surfaces; caller authentication and verifier identity must be supplied by a trusted host integration. No cryptographic signature verification, durable network socket, bounded memory policy for long-lived receipts, or multi-process threat model was built in A006. Minimax planning is one-step over caller-provided question/cost metadata; it does not execute questions or establish that quoted costs match physical costs. The small SAT fuzzer is not a proof of solver soundness beyond checked cases. Depth-one other-mind accounting is not a general entropy measure.

**Disposition:** A006 engineering tests pass. Keep A005 immutable. Treat the result as exploratory and HOLD. The next useful engineering step is a host-boundary integration with authenticated source identity and independent execution receipts, followed by live noisy-proposer fixtures and an expanded red-team corpus. Do not promote the synthetic tests to a trust or security guarantee.
