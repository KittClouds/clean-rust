# GE-03I negative data and residual ledger v1

## Preserved failures and repairs

- Early Inspector tests exposed source-binding and ambiguity fixture defects. The initial controls are preserved; the ambiguous case was corrected to use an actual overlapping source span and passed in the final run.
- Early release controls used PowerShell shallow copies; nested namespace edits leaked into sibling requests and produced `source_namespace_mismatch`. Those receipts remain preserved. The request writer was changed to deep JSON copies; four R02 controls then produced the intended permission-refused, ambiguous, edge-budget-incomplete, and valid-empty outcomes.
- Compilation/lint repairs were confined to the additive Inspector crate. Scoped Clippy passed after two repair cycles. Frozen kernel sources were not changed.

## Qualification limits and blockers

- The Inspector child-process count exceeded the owner limit of 128. A conservative lower bound is 138. Cargo tests had been tallied as test commands without counting every Inspector process spawned inside their integration tests. The final tests and golden runs passed, but A002 cannot receive a positive qualification under its resource contract. No further Inspector execution was performed after discovering the overrun.
- The historical workspace test reports of 98 (GE-03 V01) and 95 (GE-03C A004) remain unreconciled. A002 lists and passes 121 current identities (109 inherited plus 12 Inspector controls); that does not explain the earlier difference.
- The read-only test compares the paired synthetic fixture's file names, sizes, timestamps, and hashes before and after. It does not claim a separate post-run audit of every external index/sidecar path.
- The CLI currently has one `inspect` operation. Separate `search`, `trace`, `resolve`, `verify`, and continuity commands are not wired.
- The paired fixture is structural only: NER and NLI were not run; review authority is unavailable; no semantic entailment or truth qualification exists.
- No live R05, production, concurrent, crash/restart, lifecycle, or scale qualification was performed. GE-05 remains open.

## Valid negative and incomplete results

The final synthetic controls distinguish an empty retrieval from an invalid request, preserve ambiguity as incomplete, preserve graph budget exhaustion as incomplete, refuse source bytes when permission is denied, and reject mismatched namespace/revision/digest/generation bindings. These are bounded control results, not evidence about production sources.
