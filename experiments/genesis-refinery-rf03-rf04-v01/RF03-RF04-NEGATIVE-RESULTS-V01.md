# GENESIS Refinery RF03/RF04 — Negative results and residuals

## Preserved implementation and execution failures

- Initial all-target compile reported four error-conversion diagnostics in the lifecycle example. A later isolated compile succeeded after ordinary adapter repair.
- Early lifecycle-example builds used the stale `open_compiled_bytes` signature and failed with E0599. They were superseded by the compiled-open interface repair; their logs remain in the resource ledger.
- One source-builder-call assertion was initially placed among parallel unit tests and raced with another builder call. It was moved unchanged into a dedicated integration-test executable; the final all-target run passes it independently. The expected behavior was not weakened.
- The first repeated parent lifecycle invocation omitted the documented `measure` subcommand and returned usage. Its correct retry is retained.
- The first workspace regression run exposed the same parallel global-counter race. The isolated integration control repaired the instrumentation placement; the final all-target run passes.
- The attempted broader workspace regression did not reach compilation: its copied workspace references the absent external `phoenix-analysis-contract` manifest at `experiments/phoenix-native/crates/phoenix-analysis-contract/Cargo.toml`. No external Phoenix tree was changed. The release-source package regression passed.
- The first final golden rerun selected an existing create-new output directory and failed with an already-exists error. It was rerun in a fresh directory and passed 7,120/7,120.

## Unresolved history and qualification limits

- The historical GE-03 V01 report of 98 tests versus GE-03C A004's 95 tests is still unexplained. The protected record does not provide enough per-test inventory to reconstruct the difference. It is not overwritten by the current 60-test isolated package receipt.
- The parent lineage includes different broader-workspace test counts (including 121 and 125) under different target/configuration snapshots. Those counts are retained as reported; they are not treated as a reconciled regression census.
- The candidate does not show an economic speed or memory win over RF0102 in the measured small S01 sample. Its compiled-open median is 327 µs slower. No causal interpretation is assigned to the small timing differences.
- GNRF v1 remains owned/deserialized. No zero-copy or mapping advance was attempted.
- Host interruption/recovery controls model incomplete records, corruption, stale competing publication and lost acknowledgment in a synthetic host fixture. They do not simulate OS process termination during every filesystem instruction, device failure or power loss.
- The core's caller limit protects parsing only after the host supplies a byte slice. A host must inspect file length before allocating or reading that slice.
- No large-population economics, production integration, publisher authentication, semantic correctness, live Memory Ascent, or durable operational authority is qualified.
