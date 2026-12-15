# GENESIS Engineering · GE-03 Composition Spine · V01

**Disposition:** `GE03_BOUNDED_COMPOSITION_PROTOTYPE_ESTABLISHED__CROSS_SUBSTRATE_LINK_AND_SEMANTIC_QUALIFICATION_OPEN`

**Scope:** standalone engineering prototype. Synthetic retrieval and witness fixtures, one pinned
R05 `.pgg2` structural traversal, no production modifications, no learning, no persistent semantic
payloads.

## Result

Added `genesis-compose` as a standalone workspace crate. It assembles four existing mechanisms
without replacing their contracts:

1. `genesis-core` produces its normal ranked search response.
2. The caller supplies only selected source bodies and existing Phoenix structural records.
   Bounded frozen-tokenizer replay emits exact byte anchors; `PhoenixSourceMap` validates each
   source/revision/hash binding and maps anchors into sentence, paragraph and chapter coordinates.
3. A caller-selected immutable graph provider runs the existing canonical BFS. Composition requires
   the provider to report its pinned topology and authority snapshot together.
4. Caller-supplied typed observations are checked against exact inspected source bindings and
   evidence-span IDs, then passed through the unchanged ROB-02A local evaluator and bundle reducer.
   A separate opt-in function runs an in-memory `living-tms` retraction simulation.

The composition record holds retrieval/source inspection and graph traversal together, while
keeping their identity systems separate. It does not infer that a retrieved document is a PGG2 node
or that a structural path supports a typed relationship. A future cross-substrate link must arrive
as an explicit, provenance-bearing and governed mapping.

ROB-02A `Support`, `Oppose` and `Conflict` remain compatibility/bearing results for supplied typed
observations. They do not establish extraction accuracy, source entailment, truth or authority. The
retraction simulation uses an internal compatibility claim ID and persists nothing.

## Bounds and data handling

- At most 4,096 retrieval hits, 65,536 retained anchors, 4,096 supplied observations, and 64
  provenance references or source bindings per observation.
- Anchor overflow fails without returning a partial inspection result.
- Graph execution keeps the existing explicit edge, frontier, state and depth budgets; its provider
  must supply a pinned topology/authority pair.
- Source bodies are borrowed for the operation. Outputs contain only source bindings, offsets,
  compact structural coordinates, scores, assessment receipts and traversal data.
- The smoke command prints graph/file metadata only. No source text, extracted payload or raw
  semantic content is written.

## Verification receipts

- `cargo test --workspace`: passed, **98 tests**, 0 failures.
- `ci/verify-source-freeze.ps1`: **13/13** copied kernel modules byte-identical.
- `ci/verify-goldens.ps1`: W1-H/P1 **7,120/7,120**, 0 mismatches; W1-E/P1 **7,120/7,120**,
  0 mismatches.
- `cargo clippy -p genesis-compose --all-targets --no-deps -- -D warnings`: passed.
- The broader `cargo clippy -p genesis-compose --all-targets -- -D warnings` attempt failed on
  pre-existing lints in byte-frozen `genesis-core` modules. Those kernel sources were not changed.
- Synthetic vertical slice: 1 ranked hit, 4 exact replay anchors, source-map checks passed, pinned
  BFS exhausted its three-state fixture, and two supplied positive observations reduced to one
  compatible binding. Retracting one evidence input left the alternate support active and marked
  the directly consuming artifact `NeedsRefresh`.
- Binding misuse control: a supplied observation with a different source span was rejected before
  ROB-02A evaluation.
- `cargo run -p genesis-compose --example ge03_pgg2_smoke`: opened the pinned R05 entity-v2
  generation and completed the bounded transient-CSR traversal. PGG2 SHA-256
  `7a20f66d38de186dd37a9a2e210428189d71e2cbf207069d9495ec8b9a3d6b6b`; 6,689 nodes, 3,790
  structural edges, 947 structural source nodes; 3,790 edges examined, 1,035 product states,
  `Exhausted`; pinned topology revision 3 and authority revision 2.

The actual PGG2 traversal and synthetic retrieval/witness fixture are intentionally separate. This
is not yet a data-connected Phoenix integration receipt, semantic qualification, end-to-end
benchmark, production readiness result, or authority promotion.

## Files

- `crates/genesis-compose/`: public composition API, inspection, graph trace, retraction simulation,
  synthetic integration tests and pinned PGG2 smoke example.
- `crates/genesis-coordinates/src/lib.rs`: additive bounded replay entry point; existing unbounded
  replay behavior and tokenizer are unchanged.
- `README.md`: workspace map and current GE-03 boundary.

## Next engineering seam

Build a source adapter that can supply the same pinned Phoenix document revision to both retrieval
and the structural substrate, then establish an explicit namespace-aware mapping into the chosen
PGG2 graph generation. Keep that mapping independently auditable. Only after it exists should the
Evidence & Continuity Inspector show a connected document-to-graph path. Semantic adjudication and
production integration remain separate work.
