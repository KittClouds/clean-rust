# FDR-04/05 Frozen Unified Code Retrieval Contract

**Campaign:** `orraenix-foundry-fdr04-05-v01`
**Authority:** `proposed` (`Qualification: HOLD`)
**Predecessor Dependencies:** Frozen FDR-02 (`../orraenix-foundry-fdr02-v01`), Frozen FDR-03 (`../orraenix-foundry-fdr03-v01`)
**Inherited Native Crates:** `incremental-fst`, `dragonfly-lev`, `dragonfly-lev-chrysalis`, `phoenix-embed-wire`

---

## 1. Composable Query Request & Provenance Receipt (`foundry-retrieval`)

### Request (`CodeSearchRequest`)
- `query`: Natural language, exact identifier, qualified path (`Container::method`), partial prefix, or typo-perturbed identifier.
- `actor`: `ActorContext { principal_id, tier }` evaluated live on FDR-02 `CatalogStore` before delivering any snippet.
- `scope`: `{ repositories, worktrees, languages, include_uncommitted, revision_mode: Current | Pinned(GenerationId) }`.
- `lanes`: Optional override `[Exact, Approximate, Lexical, Semantic]`; default driven by `PolicyArm::R7Adaptive`.
- `symbol_kinds`, `limit`, `max_bytes` (`2048` discovery default / `8192` context default), `include_trace`.

### Result Obligations (`CodeSearchHit` + `RetrievalTrace`)
Every hit guarantees:
- Exact provenance: `repository_id`, `worktree_id`, `revision_id`, `generation_id`, `file_path`, `symbol_name`, `qualified_name`, `kind`, `signature`, `[start_byte..end_byte]`, `content_blake3`, `working_state`.
- Execution transparency: `contributing_lanes`, per-lane raw `lane_scores`, `fused_score`, `freshness` (`current` | `pinned`), `completeness` (`Exact` | `UnavailableOffline`), and bounded Weaver `snippet`.
- Authorization & revision invariants: `0` unauthorized source deliveries and `0` stale revision substitutions.

---

## 2. Winning Subsystem Configurations

| Organ / Lane | Frozen Winning Configuration | Qualified Envelope & Key Contract |
|---|---|---|
| **Chrysalis** (`foundry-chrysalis`) | Sharded `IncrementalFstMap` (`SHARD_MAX_KEYS = 180_000`, `<= 256 B/key`) + `SymbolPosting` offset slices (`(off << 32) \| len`) | Normalized keys: exact qualified, short, lowercase, snake_case, stripped alphanumeric |
| **Dragonfly** (`foundry-chrysalis`) | `dragonfly-lev-chrysalis::ApproximateDictionary` (`Policy::Osa`, `Radius::ONE / TWO`, `Limits::ENVELOPE`) | Bounded work automaton with explicit `Complete`/`Incomplete` status |
| **GENESIS** (`foundry-genesis`) | Tokenizer `bm25f-code-v1` (underscore + hyphen + camelCase/PascalCase splits) + field weights `(4.5 / 4.0 / 2.5 / 2.2 / 1.6 / 1.0)` | `RawExact` (`<= 20K` docs) / `PackedPruned` (`> 20K` docs); `0` model residency |
| **First Breath** (`foundry-first-breath`) | Live `PlugClient` (`orraenix-r03-first-breath-v01`, `jina-embeddings-v5-text-nano-retrieval`, `768-d`, `unit_l2`) + **E1 (`E1_sig_and_doc`)** + **TQ4 (`388 B/vec`)** | `VectorCache` keyed by `BLAKE3(input \0 config_sha256 \0 space_id \0 dim \0 preproc \0 arm \0 role)` |
| **Fusion & Routing** (`foundry-retrieval`) | **`R7Adaptive`**: Chrysalis Exact/Prefix -> escalate to Dragonfly + GENESIS on miss -> escalate to Semantic on NL/low lexical confidence | **65.3% neural avoidance** across mixed 1,000-query workload |
