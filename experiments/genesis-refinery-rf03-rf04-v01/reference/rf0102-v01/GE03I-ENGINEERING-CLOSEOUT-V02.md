# GE-03I · Final engineering closure

**Attempt:** `genesis-standalone-ge03i-20261204-a002`  
**Disposition:** `ACCEPTED_WITHIN_TESTED_SYNTHETIC_SCOPE`  
**Release:** GENESIS Inspector 0.1.0, machine-local package  
**Authority:** proposed engineering evidence; no production authority

The owner accepted A002's demonstrated functional results and retired the former 128-invocation stop for this continuation. The final read-only check passed for both graph providers. This closes the engineering release within the tested fixture and adapter scope. It does not erase A002's earlier resource-accounting violation or incomplete Library registration; those records remain unchanged.

## Owner questions

1. **One executable:** Yes. `genesis-inspect` exposes one connected `inspect` operation over the existing GENESIS pipeline.
2. **Retrieval and coordinates:** Preserved within the paired R04 synthetic fixture. Native ordering and score bits are retained; GE-01 returns exact half-open UTF-8 byte anchors.
3. **Typed correspondence:** Passed within the fixture, with revision, namespace, generation, region kind and producer identity kept distinct.
4. **Graph providers:** Transient CSR and parent-bound mmap sidecar agree on ordered visits and completion; the independent raw-page topology oracle matched.
5. **Permissions:** Source bytes require explicit local fixture permission. Final denied-source runs through both providers returned `refused_access`, `permission_revoked`, and zero bytes.
6. **Failure states:** Ambiguous, unresolved, refused, invalid and budget-incomplete outcomes stay explicit. NER/NLI are `NotRun`; review authority is unavailable.
7. **Bounded output:** The request and receipt schemas, input caps, receipt cap and supervised ten-second hard deadline are in force through the package runner.
8. **Frozen kernel:** Thirteen frozen modules remained byte-identical. The identity verification covered 309 pinned files and the release binary with zero failures.
9. **Regression:** Reused A002 evidence: 121/121 workspace tests, scoped Inspector Clippy pass, and two IDX-P1 golden runs at 7,120/7,120 each. No source or computational implementation changed after those checks, so the suites were not repeated. The historical 98-versus-95 test-count difference remains unresolved; no explanation is inferred.
10. **Next work:** General source adapters, live permissions, semantic assessment, concurrent lifecycle and scale qualification remain outside this release. GE-05 is not executed here.

## Resource and history record

The original A002 resource receipt remains `partial_limit_exceeded`: its conservative lower bound was 138 Inspector process launches against the then-active 128 limit because test-spawned children were omitted from the live tally. The new owner directive retired that invocation cap; the two final supervised denial checks are recorded, bringing the measured lower bound to at least 140. Invocation count is diagnostic for this continuation, not a release blocker.

The updated ledger records 39 supervised events plus its baseline record, 888.371 seconds of event time, 1,505,894,400 bytes peak process-group commit, 3,395,342,336 bytes peak D: growth, and 924,365 bytes summed from event-local diagnostic counters. These are within the remaining ceilings of 5,400 seconds, 4 GiB, 8 GiB and 1 GiB respectively. The diagnostic byte total is a conservative sum of recorded counters, not a deduplicated file census; the previous summary's 112,591-byte figure did not include all nested CLI output.

The A002 Library record remains failed/incomplete as registered. A separate final-closure registration links back to it and carries this accepted bounded disposition; no record is overwritten or promoted.

## Release use

Use `release/ge03i-a002/Run-GenesisInspect.ps1`. It defaults to denying source bytes and calls the retained, hash-verified executable under Windows Job Object supervision. Keep the A002 workspace and fixture at their current machine-local paths.