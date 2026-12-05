# IG-01 Access Anatomy V01

## Evidence separation

This atlas separates source-derived access behavior, old measured counters, and the failed new diagnostic attempt. No causal latency explanation is inferred from a counter on a different workload.

## Current access behavior from source

- Lexical acquisition traverses term-major postings after dictionary resolution; scoring combines contributions into query-local workspace.
- Structural scoring obtains positional spans/occurrences through `PosLayout` and uses field, segment, position and query-group relations. Multiple channel-specific lookups can occur.
- Menu selection is bounded by the query plan and profile, then packing scans selected items against item/byte/token budgets and source-side cost metadata.
- R0 and P0/P1/P2 navigate positional records differently. P2 `walk_block` walks stream headers; `for_each_span` constructs temporary `(term,start,end)` descriptors before invoking consumers. This suggests a possible navigation/allocation cost, but no new timing attribution is available.
- P2 `span_count` currently converts a failed stream walk to zero, while `for_each_span` can report an error. This is a correctness/observability inconsistency to retain as an engineering risk, not evidence of a workload failure in this flight.

## Historical counter evidence (100K mixed)

| Layout | spans materialized | occurrences materialized | encoded payload bytes read | directory probes | scratch bytes |
|---|---:|---:|---:|---:|---:|
| R0 | 106.6 | 178.1 | 1,425 | 640 | 0 |
| P0 | 106.6 | 178.1 | 1,425 | 640 | 0 |
| P1 | 106.6 | 178.1 | 513 | 640 | 128 |
| P2 | 106.6 | 178.1 | 513 | 2,003 | 128 |

These counts are historical mixed-workload counters, not per-query counts and not LONGPROSE traces. P2 made the encoded payload smaller than R0/P0 and equal to P1 in this report while taking more directory probes. They do not establish that directory traversal caused the LONGPROSE latency regression.

The historical LONGPROSE result reported resolved P2 latency regression: p50 +83.8%, p95 +88%, p99 +80% relative to the stated comparator. The exact underlying binary/workload binding is limited by the historical record; retain it as a historical finding, not a current measurement. The causal decomposition remains open.

## Current diagnostic attempt

The only started arm was R0 × LONGPROSE. The harness loop is followed by final output-directory creation and JSON write. The captured stderr reports Windows OS error 123 (“The filename, directory name, or volume label syntax is incorrect”); stdout is empty; there is no output JSON. The launch failed at the final persistence step after the loop, so the static workload length is 36 invocations. However, no per-query rows, refusal count, counter totals, or timing values are durably available. This arm is classified as `failed_output_persistence_no_usable_observations`; it is not a successful result. One-pass/no-rerun and parity-stop rules were honored: no other layout or SCALE arm was launched.

## Access work still to measure

Not available from this flight: exact posting records examined by query; P2 header scan distribution specifically on LONGPROSE; repeated directory probes per requested term; decode bytes produced; allocations within `for_each_span`; query scratch growth; exact invocation timing; per-query counters. Do not replace these with estimates or with the historical mixed counter values.

## IV-G2 handoff

An IV-G2 rescue should start from a corrected output destination validated before execution (without changing the frozen harness semantics), then run only the explicitly approved single-pass comparison. It should instrument header visits, span requests, decoded bytes and allocations at the navigation boundary, and report timings as diagnostic only unless independently repeated/qualified by its contract. Preserve the no-result failure as its own Library run. Investigate `span_count` error masking separately from performance. No codec or successor representation is authorized by this handoff.
