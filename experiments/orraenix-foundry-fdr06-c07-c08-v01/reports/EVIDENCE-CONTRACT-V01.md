# ORRÆNIX · THE FOUNDRY — Evidence Contract (`EVIDENCE-CONTRACT-V01`)

**Commission:** `orraenix-foundry-fdr06-c07-c08-v01`  
**Receipt:** [EXACT-WITNESS-PARITY-V01.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr06-c07-c08-v01/receipts/EXACT-WITNESS-PARITY-V01.json)  
**Implementation:** [evidence.rs](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr06-c07-c08-v01/crates/foundry-governed/src/evidence.rs)

---

## 1. Multi-Witness Evidence Model (07-A)

`LogicalMultiWitnessEdge` groups edges by `(src_node, dst_node, relation_kind, resolution)` while retaining `witness_ids: Vec<u32>`. Each witness is lazily materialized via `GovernedGraph::witness_v2(wid)` into `EvidenceWitnessV2` carrying:
- `source_symbol`, `target_symbol` (`StableSymbolId`),
- `relation_kind` (`CodeEdgeKind`), `resolution` (`ResolutionStatus`),
- `repository`, `worktree` (`WorktreeId`), `revision` (`RevisionId`),
- `content_blake3`, `byte_start`, `byte_end`,
- `env_digest`, `structural_generation`, `graph_generation`, `resolver_version`, `occurrence_ord`, `reason`.

Source snippets and SHA-256 digests (`line_start`, `line_end`, `text`, `sha256`) are fetched lazily on demand through FDR-02 `CatalogStore::read_span(SpanRequest { verify_content_integrity: true, .. })`.

---

## 2. Preserved Epistemic Authority Classes (07-C)

`ResolutionStatus` strictly preserves all 7 classes with `GovernedGraph::validate_no_unbacked_promotion`:
`SyntaxObserved`, `StructurallyResolved`, `Candidate`, `CompilerResolved`, `RuntimeObserved`, `AgentProposed`, `Unresolved`.
Zero automatic promotion from `Candidate`/`Unresolved` to `StructurallyResolved` or `CompilerResolved`/`RuntimeObserved` is permitted (`incorrect_certainty_promotions: 0`).

---

## 3. Bounded Operations & Receipts (07-B, 07-E)

Implemented operations returning compact `EvidenceReceipt` (`graph_generation`, `source_generation`, `completeness`, `authorization`, `checkpoints_passed: [bool; 6]`, `permission_epoch_at_start`, `permission_epoch_at_delivery`):
- `resolve_node_evidence()`
- `resolve_edge_evidence()`
- `resolve_path_evidence()`
- `trace_supporting_witnesses()`

**Measured Latency (`EXACT-WITNESS-PARITY-V01.json` & `ACTUAL-SOURCE-RESULTS-V01.json`):**
- Warm single-witness resolution: **`0.19 ms` p50 / `0.40 ms` p95** synthetic multi-witness; **`0.17 ms` p50 / `0.26 ms` p95** across actual Foundry estate (`<= 5 ms` target).
- Warm 16-witness packet resolution: **`3.73 ms` p50 / `8.72 ms` p95** synthetic; **`2.12 ms` p50 / `2.50 ms` p95** actual Foundry estate (`<= 25 ms` target).
- Seam C multi-occurrence witness count: **`20 / 20`** distinct byte spans bound cleanly in one hub function (`leaf_target(0..19)`).
