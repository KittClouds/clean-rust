# Cross-organ graph exercise, G0-G5 · v01

Lab: `genesis-confluence-physical-v01` · Stage plan: II-04 "The Cartography of Memory" (G0 to G5) · Status: engineering complete, synthetic corpus, AI-only review.

## 1. Core replacement

The graph stack now runs on the Confluence physical GENESIS core (`workspace/crates/genesis-core`, the release-candidate core). The incumbent Frozen GENESIS (`experiments/genesis-standalone-v01/crates/genesis-core`) is untouched and is not a dependency of anything in this workspace.

Crates brought into the workspace from the standalone tree, with no source change:

| Crate | Depends on core | Source identity | Tests |
|---|---|---|---|
| `genesis-graph` | no (types only) | 5 files, SHA-256 identical to standalone | 17 pass (5 unit, 2 oracle, 10 contract) |
| `genesis-binding` | no | 2 files, copied as-is | 3 pass |
| `genesis-verify` | no | 6 files, copied as-is | 7 pass (6 unit, 1 ROB-02A conformance) |
| `genesis-coordinates` | yes, via `../genesis-core` (now the Confluence core) | 2 files, copied as-is | 5 pass |

`genesis-types` is byte-identical between the two trees (no diff). The Memory Ascent adapter baseline still passes (lifecycle 2, preview 1).

Not ported, because the first exercise does not need them: `genesis-selection`, `genesis-compose`, `genesis-phoenix-adapter`, `living-tms`.

## 2. New crate: `memory-ascent-graph`

- `MaProvider` implements `ReadOnlyGraphProvider` over a pinned Memory Ascent database. It streams outgoing edges in canonical `(relation, target, edge_id)` order, and checks for duplicate keys.
- `Universe` assigns generation-local node ordinals in sorted `(resource, revision)` order. The stable identity is the resource and revision pair.
- Digests: a topology digest covers every pinned revision's content and every relation leaving them. An authority digest covers the denied-resource set and the registered identity overlay.
- `LineageAutomaton` accepts `depends_on` and `supersedes`. It accepts registered `same_entity` only when identity is enabled. It rejects everything else, including the Memory Ascent `supports` and `contradicts` relations, which enter as explicit unknown tags.
- `LexicalLayer` builds the Confluence GENESIS core over the pinned revisions and returns lexical hits as source bindings. Resolution goes through `resolve_source_slice`, with a permission gate and a live database read.

## 3. Results (synthetic corpus, 12 topics, 60 revisions, 36 relations)

Each topic has one lexical revision `a`, a two-hop `depends_on` chain `b` then `c`, an alias-only revision `e` linked by an identity candidate, and a decoy `x` linked by `contradicts`. The truth set per topic is `{a, b, c, e}`.

| Arm | Truth recall | Acquired outside lexical | Decoy reached | Cross-topic leaks | Resolution failures |
|---|---:|---:|---:|---:|---:|
| Lexical only | 12 / 48 (0.25) | 0 | 0 | 0 | n/a |
| Lexical plus lineage | 36 / 48 (0.75) | 24 | 0 | 0 | 0 (24 resolved) |
| Lexical plus lineage plus registered identity | 42 / 48 (0.875) | 30 | 0 | 0 | 0 (30 resolved) |

Identity gate: the 6 registered candidates are reachable (6 of 6). The 6 proposed candidates are never reachable (0 of 6). Every lexical seed is the `a` revision, so the lexical arm has no other route to the rest of the truth set.

Budget: 10,000 edges, 1,000 frontier, 10,000 states, depth 8. Every traversal finished `Exhausted`.

## 4. Lifecycle and permissions (topic 0)

- **Denied target** (`c` denied): the traversal reports `Incomplete(ProviderTruncated)`. The denied revision is absent from the visited set. A silently partial result is not possible.
- **Denied source** (`a` denied): the query fails with `Provider(AccessDenied)`.
- **Gate on evidence read** (`c` denied): resolution fails with `PermissionDenied`.
- **Supersession** (`b` superseded by `b-r2`): the topology digest changes. A result pinned to the old environment is flagged stale. The old revision stays readable with an unchanged payload. The resource head moves to `r2`.
- **Forward discovery**: the superseding revision is not reached from the old pointer. The provider traverses outgoing edges only, so discovering a successor needs an incoming index, which this provider does not have.
- **Restoration**: a backup taken before the supersession was reopened and rebuilt. Its topology digest, authority digest and traversal result all match the pre-change values.

## 5. What this does and does not show

It shows that the traversal machine, run over Memory Ascent relations and the Confluence core, acquires evidence that lexical retrieval alone cannot reach. It shows that identity candidates are gated by registration, that typed rejection works, that denial is explicit, and that supersession and restoration are detectable and reproducible.

It does not show retrieval quality on real material. The corpus, relations and candidates are constructed by `exercise.rs`, so the recall figures describe the mechanism. They are not a claim about performance.

Other limits:

- Alex identity candidates are synthetic. The real Phoenix identity page (1 candidate in run-002) was not used.
- Restoration is a reopened backup of the same database. It is not a generation activation or a rollback through the adapter.
- Confluence-versus-Frozen parity of the core is taken from the existing Confluence receipts (100% score-bit parity). It was not re-run in this exercise.
- Node ordinals change when the pinned set changes. Only the resource and revision pair is stable.
- Windows only, debug build for the tests.

## 6. Receipts

- `receipts/g0/genesis-graph-pinned-test.log`
- `receipts/g0/genesis-binding-verify-coordinates-test.log`
- `receipts/g0/memory-ascent-adapter-baseline-test.log`
- `receipts/g1-g5/cross-organ-exercise-v01.json`
- `receipts/g1-g5/memory-ascent-graph-test.log`
- `receipts/g1-g5/FAILURE-LEDGER.md`
