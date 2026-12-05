# GE-03I Negative Data and Residual Ledger v01

| Item | State | Interpretation / next boundary |
|---|---|---|
| Historical GE-03 98 vs GE-03C 95 workspace tests | Unresolved | No causal explanation is established; final test inventory must be captured. |
| First Inspector locked dependency-tree command | Failed before lock update | The new member had no lock entry. Failure is preserved; final tree captured after offline lock update. |
| Live R05 source lease | Not accessed | GE-03C preflight stop remains preserved; no live qualification claim. |
| Source NER | NotRun | Not negative semantic evidence. |
| Source NLI | NotRun | Not negative semantic evidence. |
| Review authority | Unavailable | Producer publication does not grant review authority. |
| Semantic relation extraction | Unsupported | Structural graph traversal does not generate typed claims. |
| Separate search/trace/resolve/verify commands | Not implemented in v0 | Only the connected inspect operation is exposed; unsupported commands must fail explicitly. |
| Continuity simulation command | Not implemented in v0 | Existing `living-tms` remains separately usable; no persistent mutation occurs. |
| Hard deadline when executable is launched directly | Not independently enforced by the binary | A one-second timeout smoke passed, but the supervisor is not fully qualified because its memory cap control failed. |
| Memory/resource ceiling | Not qualified | External process-group receipt required; GE-05 lifecycle remains open. |
| G: build capacity | Blocked | Latest read: 0.915 GiB free on a 6.48 GiB volume, below the 4 GiB first-build gate and 1 GiB reserve. No files were reclaimed or created on G:. |
| Supervisor hard commit cap | Failed control | The requested 128 MiB Job Object limit read back correctly, but the allocation test reported a 325,513,216-byte peak. Do not use the supervisor for Cargo until repaired and requalified. |
| Cargo workspace tests, CLI controls and goldens | NotRun | No build or test invocation was launched. Golden preflight describes two suites and 14,240 checks; it is not a result. |
| Source entailment or truth | Not assessed | Compatibility, provenance existence, or graph adjacency is not entailment. |
| Production authorization/integration | Excluded | No installation or operational mutation. |

Append execution results and failed attempts. Do not replace this ledger with only successful controls.
