# Chimera First Light v08

**Status:** `SMOKE_COMPLETE` · **Qualification:** HOLD · **Device:** CPU

The native Rust GLiNER runner's saved query occurrence was admitted as the query-to-graph start evidence for the existing Qwen3 + G-reasoner pipeline. The same native extraction artifact was compared with the saved Python JointIE output on the same synthetic document. Exact byte-span/type overlap was 5/5 for document mentions and 1/1 for the query. This is implementation agreement on one synthetic fixture, not correctness evidence.

The integrated graph had five nodes, two relation claims admitted by the fixed 0.5 graph-inclusion cutoff, and four directed edges including synthetic inverses. G-reasoner ranked Alice first and Acme second; the exact public `organization` type filter placed Acme first. Request classification remained diagnostic and was not used for routing. v08's graph, raw ranking, start candidates, filtered candidates, request classification and direct-reference parity were exactly equal to v07 on this input.

The direct G-reasoner adapter again matched the separately assembled reference bitwise (`max_abs_deviation=0`). This checks adapter wiring. It does not validate the model's answer. Duplicate Acme mentions remain distinct identity candidates; no identity was resolved. Native GLiNER is entity-only, so relation claims were not compared across runners. Graph-conditioned feedback from G-reasoner into a later perception pass remains unimplemented.

Measured once: 45.31 seconds total; 3.49 GB peak working set; 27.92 CPU user seconds and 11.28 CPU system seconds. This is a single smoke execution, not a throughput estimate. Full measurements are in `RESOURCE-LEDGER.jsonl`.

Inputs and code identity, including the native extraction artifact and attempt receipt, are bound in `EXECUTION-IDENTITY.json`. The full machine output is `result.json`; the per-check disposition is in `TEST-RESULTS.json`.
