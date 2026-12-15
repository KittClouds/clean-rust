# Slipstream negative and residual ledger V01

## Preserved failures and repairs

| Event | Result and handling |
|---|---|
| Initial copy attempt | Wildcard was not expanded by PowerShell LiteralPath; preserved `receipts/SETUP-COPY-FAILURE-V01.json`; corrected the copy into the isolated C: attempt. Parent stayed untouched. |
| Runner argument preflight | Initial wrapper argument validation failed; preserved `receipts/SLIPSTREAM-RUNNER-ARGUMENT-PREFLIGHT-FAILURE-V01.json`; corrected wrapper invocation. |
| Early measurement harness checks | Compiler errors were preserved in the resource logs. Repaired the measurement adapter and lifetime handling within the copied workspace. |
| Windowed parity test fixture | Test helper initially failed to compile because `Observation` needed `Clone`; fixed the isolated test fixture and retained the failing log. |
| Window-local stamp reuse | The first runtime parity control found that a reused stamp slot could treat later-window documents as already initialized. Added a per-window epoch advance. Preserved the failed control and then passed workspace, A1-P/counter, and golden verification on final source. |
| Scoped Clippy | Final scoped Clippy returned failure due inherited library warnings in existing code, including the counter loop in direct_runtime. The frozen parent kernel and unrelated warnings were not modified. The diagnostic source for Slipstream did not receive a clean isolated lint result because the library target fails first. |

## Unresolved historical and scope limits

- The inherited parent test-count discrepancy of 98 versus 95 remains unresolved; the current test identities/configuration do not reconstruct that historical difference.
- The parent release-manifest label mismatch and unresolved protocol placeholders remain recorded in `SLIPSTREAM-PARENT-CORRECTIONS-V01.md`; no historical hashes were silently substituted.
- W1-E golden evidence is inherited and was not rerun. The final W1-H / IDX-P1 compiled-reopen goldens passed at all three window widths.
- Long-prose and operational corpus economics were not measured. The present scale results use deterministic synthetic populations.
- Query latency has 21 repeated samples for the specified synthetic schedule. No throughput, simultaneous reader execution, hardware cache counters, fresh storage-cold activation, serialized artifact sizing, or generation lifecycle measurements were obtained.
- Four-reader and eight-reader figures describe separately or jointly allocated workspaces, not simultaneous execution.
- Complete touched-inventory diagnostics use population-proportional memory and are not part of default windowed execution. Default inventory completeness is explicitly false.
- The total workspace still grows with population. This flight bounds winner rows and document stamps, not all scratch state.
- A1-P interaction has targeted exactness/counter controls, but not a separate full compiled-reopen golden suite.
- Conditional survivor reconstruction was not implemented. Full-row windowing remains the only primary treatment.
- No new persistent format, serving installation, Memory Ascent integration, or production cutover was performed.
- Scoped Clippy remains failed as described above. Existing lint debt was preserved rather than hidden.

## Disposition boundary

Retain Slipstream as an opt-in workspace-specialized candidate for the exercised synthetic and W1-H / IDX-P1 domain. Do not claim general-purpose superiority, total O(window) memory, complete diagnostics by default, or lifecycle qualification.
