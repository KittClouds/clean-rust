# LAMPlight Rescue Registry · Initial

| Rescue | Triggering failure | Mechanism | Current status |
|---|---|---|---|
| R-00-01 · Read-only tool allowlist | Integration safety requirement | Host exposes only tools from the scoped Reader catalog and requires each `readOnlyHint` | Active baseline control; not credited as an agency improvement |
| R-00-02 · Temporary evidence handles | Opaque Library identifiers are easy for a small model to mistype | Host maps returned research/artifact IDs to run-local `D#` handles and resolves only observed handles | Active baseline control; effectiveness not yet measured |
| R-00-03 · Repeated-action guard | Model may repeat an identical MCP call | Host blocks duplicate `(tool, arguments)` fingerprints and returns a recovery hint | Active baseline control; trigger rate pending |
| R-00-04 · Bounded execution | Small-model loops can run without progress | Maximum steps, calls, result bytes, context and output tokens | Active baseline control; cost/quality tradeoff pending |
| R-00-05 · Deterministic query broadening | The unchanged literal question missed a record that `QPS` found | Separate comparator tries the original query, then distinctive uppercase terms, then reads the first returned record; no model synthesis | Live identifier case passed; conceptual case abstained; heuristic remains limited and unchanged |
| R-00-06 · Recoverable tool-error handoff | A read-only MCP tool error terminated the agent before it could recover or abstain | Return bounded error text as explicitly labeled operation state; hash it in metadata and mark `tool_error` | Unit-tested and live-tested after a successful read; no artifact content returned |
| R-00-07 · Empty direct-search abstention | The one-shot baseline spent its full token budget after an explicit zero-hit result | Host returns a short no-evidence result without starting the model | Live-tested; zero model calls and no runtime process |
| R-00-08 · Concise final response | Direct baseline used all 384 completion tokens and narrated an inaccurate tool history | A shorter evidence-bound system instruction and smaller output cap could reduce verbosity | Proposed only; not in the built candidate and not measured |

R0 receipts use the unchanged baseline executable and preserve the native failure distribution. Host-side controls are separately measured in the post-baseline section of `FAILURE-ATLAS.md`. Model prompt and output-cap changes remain deferred so they can be tested as a separate intervention.
