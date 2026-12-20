# BC1-03 Scientific Closeout — The Economics of Computational Access

**Disposition:** `BC1_03_NATIVE_GATEWAY_ESTABLISHED__BASE_CAMP_I_COMPLETE__READY_FOR_CAMP_II_REVIEW`  
**Candidate:** `BC1-03-RELEASE-QUALIFICATION-v04`  
**Authority boundary:** Local synthetic qualification only; no automatic advancement or deployment.

## Finding

A synchronous, native Rust MCP stdio gateway over the five-table SQLite substrate can expose resource, revision, payload, relationship, generation, coordinate, bounded mutation and status operations without hosting a model runtime or retaining full payload snapshots. The implementation held the application queue at zero, applied transport/admission limits, kept the default policy read-only, and supported scope-bound idempotent publication.

Across three fresh v04 gateway processes, initialized idle working set was about 6 MiB; conservative whole-run lifetime peak working set was about 40.2 MiB; private commit peak about 36.3 MiB; retained increase about 2.2–2.4 MiB. Each stayed below its registered limits. The hard 256 MiB Job Object commit cap was enforced with no tolerance. No memory decision relied on margin of error.

Latency and native-to-wire deltas are descriptive. The matched harness includes different serialization/transport boundaries, and no speed pass threshold was registered. Following the owner's instruction, small speed or size differences inside measurement noise are not treated as failures. Correctness, authorization, exact bytes, protocol bounds, recovery and the hard cap remain exact gates.

## What the result does and does not establish

It establishes a bounded local access surface over synthetic BC1 data, not that future computational organs are cheap to construct. The allocator probe measured a 17.09 MiB peak requested-live allocation during a 64-coordinate resolution over the 16 MiB source, even though the returned live allocation was only ~22 KiB. Camp II must include loading, validation, hashing, reconstruction, query workspace and post-query retention in each organ's memory passport.

The gateway's low resting footprint is independent of model assets because no model/runtime is loaded or delegated. Exact native/wire equivalence was tested on six operations. Malformed inputs and unauthorized writes were refused. Atomic interruption/retry and external backup restoration passed. The only noted diagnostic limitation is misleading `NOT_FOUND` wording for a missing payload row under existing revision metadata.

## Final gate summary

G0–G8: PASS within stated scope. 25 release tests passed; format and Clippy passed; parent manifest remained 28/28 valid. v01/v02 failures and the complete-but-superseded v03 data are preserved. v04 is the only final measured candidate.

**Next decision:** review the package before separately authorizing Camp II. No Camp II work was started by this closeout.


## Artifact retention note

At closeout, all 24 frozen source hashes and all 28 BC1-02 parent files verify. The measured v04 executable hashes remain recorded in the freeze, PE/module census, and run package. However, final regression checks rebuilt the shared target outputs; the exact measured executable files are no longer retained, and the current no-test-feature rebuilds have different hashes. Those rebuilds are unmeasured. The results remain tied to the recorded v04 binary identity, but byte-for-byte replay from the retained executable is unavailable. This is a reproducibility/retention caveat, not a runtime result or memory-budget failure.
