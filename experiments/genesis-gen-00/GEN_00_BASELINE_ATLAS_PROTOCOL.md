# GEN-00 · Baseline Atlas Protocol (DESIGN ONLY)

**Protocol ID:** `GEN-00-BASELINE-ATLAS-V01`  
**Status:** `DUAL_SCIENTIST_CONCURRENCE_GENESIS_GEN_DESIGN_ONLY`  
**Mechanism Intervention Class:** **None** (`Δ_mechanism = 0`; zero QPS changes, zero `OPT-DEV`/`OPT-GEN` runs)  
**Target Disposition:** `GEN_00_BASELINE_ATLAS_DESIGNED_READY_FOR_OWNER_REVIEW`

---

## 1. Objective

Construct a reproducible, stage-disaggregated **Baseline Atlas** over **frozen naked `phoenix-lexical-qps` V2.01**, **Standard BM25F**, and **Standard Single-Field BM25** across all six generalization axes (`G1`–`G6`) and both environment tiers (`Tier 1` procedural worlds and `Tier 2` natural-prose reality anchors), explicitly separating:
1. Failures due to **missing lexical information in permitted inputs** (observability ceiling),
2. Failures due to **representation / tokenization** (`tokenize.rs`),
3. Failures due to **candidate acquisition / cutoff / coverage floor** (`QpsConfig`),
4. Failures due to **ranking / scoring calibration** (`v2_score` vs `BM25F` vs `BM25`), and
5. Failures due to **fixed-budget evidence selection & packing**.

---

## 2. Exact Frozen Engine, Digest, Tokenizer, and Comparator Bindings

### 2.1 Source, Lockfile, and Build Digest Bindings (Observed Exact Repository Hashes)
- **Canonical Reference Commit:** `4daf48d04c9930255f2df05139f97343cc0c0f04`
- **Canonical Crate (Untouched):** `phoenix-native/crates/phoenix-lexical-qps/`
- **Execution Substrate (Byte-Identical Standalone Copy):** `experiments/neon-standalone/crates/neon_lexical_substrate/`

Complete `15`-file `phoenix-lexical-qps` source inventory + `3` standalone workspace/lockfile bindings:

| File | Bytes | Verified SHA-256 |
| :--- | ---: | :--- |
| `phoenix-lexical-qps/Cargo.toml` | `719` | `2171b2fc344569c052a91c50906ead78309039c2596bf812c064980a70cf3aaf` |
| `src/builder.rs` | `15,759` | `a744f1610511cb58e1bded3caa1f63660c8b920c21bbe66577cb97a2ce7f9d4d` |
| `src/index.rs` | `146,927` | `a4c3c36d295c903594f2cee0bed8ab65645ab02b20b0f6d4702d759b2f62b7f3` |
| `src/ledger_v3.rs` | `22,581` | `a8931ad9d3a7af493637da1c0aca2d90c154cc273ccb5b1eda92d3317f88f029` |
| `src/lib.rs` | `2,609` | `a4a1b151e2e83c631ff4076d13dd492e2e8a1f3fe6a10b666cad577f118fb37a` |
| `src/rank_evidence.rs` | `14,120` | `5704e8b1fbcdb1f91ad662cbda045a3e26959ea5f78fd8a636efd8399c0101cf` |
| `src/ranker.rs` | `11,043` | `3443a1ec7db42d20f1fae12f1c218f7281239c67dd4480158a587aa9e75a4191` |
| `src/ranker_v3.rs` | `18,402` | `982b91ddff989d0b798de702d1298b4f6d8a234c5fb34ba5020f6876edb46b85` |
| `src/ranker_v3_lambdarank.rs` | `16,059` | `7dae8e1a43b935022394ab5c0a90afcdc0961c8e283725d4cf62310d46785b08` |
| `src/ranker_v3_top_sensitive.rs` | `14,097` | `981013a73020e1b798de702d1298b4f6d8a234c5fb34ba5020f6876edb46b85` |
| `src/score.rs` | `22,181` | `3c0ae2f2e4cf9af85975969fd8afba09f208e034065fa68be97fd8329936b14b` |
| `src/selection.rs` | `4,583` | `3dcd1449270bc9bcedfbafd9f3b9a9442c7c78292457c696306752fc1083d19b` |
| `src/split_v3.rs` | `39,968` | `5dc773ee5115fc6d35bda3fd9ec4ed893b6c4ce46711142af79a8366332ef8d7` |
| `src/tokenize.rs` | `2,252` | `9133c046a14574550700252894195b2567ea3b304f433bbce626d081455fc656` |
| `src/types.rs` | `10,983` | `84d7fa6adc2f36f7d365353d8ce8c1a247d9afd763168692c86f8122cb585a50` |
| `experiments/neon-standalone/Cargo.toml` | `284` | `895e04281216b071d243af6ed4c3db4925449000d1e68fbf50d1afc6ee65936e` |
| `experiments/neon-standalone/Cargo.lock` | `10,188` | `fbff883022fe5527dc480363ea62f40231293fb978f9020673842cf444d5fa52` |
| `crates/neon_lexical_substrate/Cargo.toml` | `548` | `4475d5dff91700eb23a545b93689e4900524070681ac0a1434c895f5478d8588` |

*(Wait: before running any binary, `gen_00_atlas` also logs `rustc --version`, target triple, `--offline` release profile flags, `Cargo.lock` SHA-256, and the compiled executable SHA-256.)*

### 2.2 Frozen Tokenizer, Query Admission, and Pool Contract (Verified Against `index.rs`)
- **Tokenizer (`src/tokenize.rs`):** ASCII/Unicode `c.is_alphanumeric() || c == '_'` lowercased (`c.to_lowercase()`); all other characters flush tokens; `.` / `!` / `?` / `\n` / `\r` increment `segment: u32`.
- **Corpus Insertion Determinism:** All passages/documents sorted ascending by `external_id: u64` prior to `QpsBuilder::insert(...)` so internal `DocumentId(u32)` assignment and tie-breaking `(score DESC, DocumentId ASC)` are invariant to input order.
- **Verified Query Group & Admission Mechanics (`index.rs:1217-1240`):** `search_into` does **NOT** deduplicate repeated query tokens: each raw `tokenize_into` token occurrence becomes one `PostingRange` (`group_count = scratch.query_tokens.len()`). `len == 0` rejects with `EmptyQuery`; `len > 32` (`maximum_query_groups = 32`) rejects with `QueryTooLarge` (`A1_QUERY_ADMISSION_REJECTED`). OOV tokens push an empty `PostingRange { len: 0 }` and **still increment `total_weight = group_count as f32`**, lowering `coverage = coverage_weight / total_weight`.
- **Verified Candidate Pool Bound (`bounded_candidate_limit`, `index.rs:216-237`):** For `group_count == 1`, `min(256, max(top_k, 4 * top_k))` (`40` at `k=10`, `96` at `k=24`, `128` at `k=32`); for `group_count >= 2`, `min(256, max(64, 16 * top_k))` (`160` at `k=10`, `256` at `k=24/32`), capped by `covered`.

### 2.3 Experimental Comparators & Independent Verification

| Arm ID | Engine Definition | Scoring & Parameter Contract | Candidate Pool & Tie-Break | Scientific Role |
| :--- | :--- | :--- | :--- | :--- |
| **`QPS_V201_NAKED`** | `QpsIndex::search_into` + `search_evidence_into` using `QpsConfig::default()` | `k1 = 1.2`, `coverage_floor = 0.2`, `coverage_exponent = 2.0`, coherence weights `(prox=0.35, order=0.15, phrase=0.30, seg=0.20, decay=12.0)`, `learned_ranker = disabled()`, `minimum_candidate_pool = 64`, `candidate_pool_multiplier = 16`, `maximum_candidate_pool = 256` | Bounded served `menu` (`top_k`) & `pool` (`<= 256`); tie-break: `(score DESC, DocumentId ASC)` | **Evaluated Organism** |
| **`BM25F_FULL`** *(Primary)* & **`QPS_LEXICAL_POOL_ONLY`** *(Diagnostic)* | **`BM25F_FULL`:** Independently implemented full-corpus multi-field BM25F over `tokenize.rs` (`k1=1.2`, exact same `FieldConfig` `(w_f, b_f)`, `idf = ln(1 + (N - df + 0.5)/(df + 0.5))`, `weighted_tf = sum_f w_f * tf / max(0.01, 1 - b_f + b_f * len/avglen)`), with zero `coverage_floor` or pool cap.<br>**`QPS_LEXICAL_POOL_ONLY`:** Sorts `QPS_V201_NAKED`'s `returned_menu` / `pool` by `SearchHit.lexical_score` to isolate `coverage^2` + coherence geometry from `BM25F_FULL`'s acquisition differences | **`BM25F_FULL` verified independently** from QPS `lexical_score`, with `<= 1e-5` cross-check logged on shared surviving hits | Same `top_k` & tie-break (`score DESC, DocumentId ASC`) | **Independent Lexical Baseline + Pool Diagnostic** |
| **`BM25_SINGLE_FIELD`** | Independently implemented single-field Okapi BM25 (`k1 = 1.2`, `b = 0.75`) over field-concatenated document text (`title + "\n" + body`) using `tokenize.rs` | Executed on multi-field suites where `FieldConfig` assigns asymmetric field weights, isolating pure field-weighting effects from BM25F | Same `top_k` & tie-break (`score DESC, DocumentId ASC`) | **Field-Weighting Isolation Control** (per Charter Sec. 2) |

### 2.4 Matched Budgets, Accounting Units, & Independent Reporting
- **Retrieval Depths:** `k ∈ {10, 24, 32}` (plus uncapped recall audit `@256` and `@full`).
- **Exact Token, Byte, and Item Accounting:**
  - Short-passage / workspace suites: `item_budget = 24`, **`byte_budget = 32,768` UTF-8 bytes** (`text.len() + attachment_bytes`, no compression).
  - Document-section suites: **`token_budget = 1,500` `tokenize.rs` tokens** AND companion UTF-8 `byte_budget` (`6,000` bytes / calibrated serialized ceiling), both logged explicitly per packed item.
- **Deterministic vs. Telemetry Output Separation:** Ranking, scores, packed item IDs, bytes/tokens used, and `A1..A4` / `P1..P5` attributions are hashed into `deterministic_result_sha256`; runtime latencies (`p50/p95/p99`, `SearchStageNanos`) and `PeakRSSBytes` are stored in a separate telemetry block excluded from deterministic result digests.
- **Decoupled Reporting:** **Retrieval Ranking (`Recall@k`, `nDCG@10`, `MRR@10`)** and **Budgeted Evidence Packing (`WitnessSetComplete@budget`, `CorpusOracleFit@budget`, `MenuOracleFit@budget`, `Distractor/Stale Admission`)** are reported separately.

---

## 3. Six Generalization Dimensions (`G1`–`G6`) & Explicit Invariance / Sensitivity Design

Generalization requires **both** appropriate **invariance** (stability under meaning-preserving perturbations) and appropriate **sensitivity** (rank flips under truth-reversing edits):

| Axis | Capability Focus | Positive Invariance Cases (Behavior MUST Hold) | Controlled Sensitivity Cases (Behavior MUST Flip when Observable) |
| :--- | :--- | :--- | :--- |
| **`G1`** | Lexical surface, morphology, identifiers, wording variation | Case changes, punctuation spacing, underscore/kebab compound identifiers (`foo_bar_baz` vs `foo-bar-baz`), morphological inflection (`allocating/allocated`), exact paraphrase | Near-orthographic identifier collisions (`v1_beta` vs `v1_prod`, `lock_v2` vs `lock_v3`, `req_01` vs `req_02`) MUST NOT falsely cross-match |
| **`G2`** | Structural variation in queries & evidence obligations | Multi-sentence vs single-block formulation of identical requirements; reordered conjunct clauses (`A and B` vs `B and A`) | **Matched-token role reversals** (`A depends on B` vs `B depends on A`), **negation scope** (`permitted` vs `not permitted`), **modality flips** (`must` vs `may`/`optional`), multi-passage `AND` joint obligations vs single-passage partial satisfaction |
| **`G3`** | Novel compositions of familiar requirements | Conjoining known constraints from separate primitives (`[entity_X] + [revision_as_of_t] + [negated_flag]`) without unfamiliar vocabulary | Composed conjunctions where Passage A meets constraint 1 and Passage B meets constraint 2 — partial-overlap foil (`both terms in A, wrong relation`) MUST yield to joint `{A, B}` set |
| **`G4`** | Cross-domain transfer | Domain shifts across software architecture logs, regulatory/policy memos, scientific experiment specs, incident timelines, and API contracts with identical structural templates | Domain-specific jargon traps (homographs: `"lock"` in mutex concurrency vs `"lock"` in release freeze; `"gate"` in CI vs `"gate"` in custody) MUST discriminate context |
| **`G5`** | Distributional robustness (length, noise, duplication, distractors) | Irrelevant boilerplate padding (`100` -> `2,000` tokens around decisive witness span), verbatim/near-duplicate copies of irrelevant distractors, irrelevant lexical-overlap decoys | Witness buried past byte-budget truncation threshold vs concise witness; verbatim duplicate witness explosion starving second required witness inside fixed `byte_budget` |
| **`G6`** | Temporal transfer & revision-sensitive retrieval | Version-consistent queries (`explicit_version`, `historical_as_of_t`, `implicit_current_state`) invariant to unrelated sibling timestamps | Superseded revision traps (`rev1: enabled -> rev2: revoked`): as-of `t > t_rev2` MUST prefer `rev2` & reject `rev1` (`StaleEvidenceAdmissionRate`); as-of `t_rev1 <= t < t_rev2` MUST return `rev1` |

---

## 4. Six-Tier Novelty Ladder (`G-A` through `G-F`)

Every `GEN-00` benchmark record and summary statistic is tagged with its exact novelty tier. Claims are scoped strictly to the highest verified tier:

| Tier | Definition | Exposure Separation & `GEN-00` vs. Prospective Rule | Partition Role |
| :--- | :--- | :--- | :--- |
| **`G-A`** | Unseen random seeds & instances from seen generators/parameters | Openly inspectable once generated | `ORDINARY_DEV` (`OPEN_DEV`) |
| **`G-B`** | Unseen generator parameter regimes (length `4x`, distractor ratio `8x`, tighter byte budget `0.5x`, IDF skew) | Baseline parameters in `ORDINARY_DEV`; shifted parameters in `TRANSFER_DEV` | `ORDINARY_DEV` -> `TRANSFER_DEV` |
| **`G-C`** | Novel compositions of familiar structural primitives (`G2` + `G6`, `G1` + `G3`, multi-hop pairs not co-seen) | Exposed for selection once used by `OPT-GEN` | `TRANSFER_DEV` / `GEN_00_DIAGNOSTIC` |
| **`G-D`** | Withheld construction families (entire generator family IDs absent from `ORDINARY_DEV` & `TRANSFER_DEV`) | Exposed `GEN-00` & `TRANSFER_DEV` families are **permanently distinct** from `PROSPECTIVE_QUAL_FROZEN` `G-D` families | `TRANSFER_DEV` / `GEN_00_DIAGNOSTIC` (separate families reserved for `PROSPECTIVE_QUAL_FROZEN`) |
| **`G-E`** | Independently authored environment generators (separate author/seed/codebase from primary generator) | `GEN-00` diagnostic `G-E` packets MUST be **distinct** from future qualifying `PROSPECTIVE_QUAL_FROZEN` `G-E` packets (`exposed` vs `reserved`) | `GEN_00_DIAGNOSTIC` (separate generator/seed instance reserved for `PROSPECTIVE_QUAL_FROZEN`) |
| **`G-F`** | Natural-prose external reality anchors (fresh non-Phoenix technical docs with independent blinded adjudication) | `GEN-00` diagnostic `G-F` packet becomes ineligible once viewed; separate frozen single-use `G-F` packets qualify future `OPT-DEV` vs `OPT-GEN` | `GEN_00_DIAGNOSTIC` (separate frozen docs/queries reserved for `PROSPECTIVE_QUAL_FROZEN`) |

---

## 5. Two-Tier Environment Architecture

### Tier 1 — Procedural Structural Worlds
- **Architecture:** Modular parameterized Rust/Python structural world generators producing clean `Workload` + `Witnesses` JSON packets compatible with `qps_residual_map`'s validated schema (extended cleanly for multi-field docs & G1–G6 metadata).
- **Mandatory Coverage:**
  1. Literal & identifier variation (underscores, camelCase, hyphens, version tokens) — `G1`
  2. Compound & morphological transformations — `G1`
  3. Multi-obligation joint witness sets (`AND` over `2..3` passages + alternative witness sets) — `G2/G3`
  4. Relevant vs irrelevant lexical overlap foils (`semantic_foils` explicitly annotated) — `G2/G5`
  5. Matched-token role reversals & subject/object swaps (`BagCollision` vs `FullRepCollision` pairs) — `G2`
  6. Negation & modality controls (`must / may / must_not / deprecated`) — `G2`
  7. Document length (`64 -> 4,096` tokens) & sentence/paragraph segmentation shifts — `G5`
  8. Exact & near-duplicate distractor / duplicate witness inflation — `G5`
  9. Competing temporal revisions (`explicit_version`, `historical_as_of`, `implicit_current`) — `G6`
  10. Novel primitive compositions & lexical-unobservable negative controls (`zero lexical overlap`) — `G3`, Observability
- **Validation Gate Before Atlas Run (`R6` Reconciled):**
  - (a) **100% Automated Structural Ground-Truth Verifier** across all `49` families (`392` queries) confirming witness spans satisfy target logic/validity intervals without reliance on lexical overlap, AND
  - (b) **Stratified Human Review (`98` queries = `25%` of Tier 1):** `min 2` queries inspected across **every** one of the `49` families (`98` queries total) AND guaranteeing `>= 5` human-reviewed queries per environment matrix cell / unique generator template (`13` cells × `>= 5`). *(If Owner elects the deeper `min 5 queries per family` exhaustive audit of `245/392` queries, Tier 1 human review effort scales linearly from `~4–6` hrs to `~10–12` hrs as explicitly tabled in `GEN_00_HARNESS_AND_RESOURCE_ESTIMATE.md`.)*
- **Provenance:** Every instance records `generator_id`, `generator_version_sha256`, `family_id`, `seed`, `params`, `axis`, `novelty_tier`, `exposure_status`, `intended_property`, `pair_group_id`, and byte-exact `witness_provenance`.

### Tier 2 — Natural-Prose Reality Anchors (`G-F`)
- **Source & Exposure Isolation:** Freshly assembled open technical documents (e.g., public RFCs/postmortems/specifications outside `C:\code land\clean-rust`, `fob01-p4`, `BEIR`, `H1`, and Phoenix/Kammi internal records). Any `G-F` packet evaluated in `GEN-00` is tagged `GEN_00_DIAGNOSTIC` and retired from future qualification; an independent fresh `G-F` packet is held untouched under `PROSPECTIVE_QUAL_FROZEN` for post-00 `OPT-DEV` vs `OPT-GEN` comparison.
- **Independent Blinded Adjudication:** Two independent human annotators (blinded to all QPS/BM25F/BM25 scores and rankings) judge minimal required witness spans and relevance grades (`0`, `1`, `2`) over pooled candidate + stratified corpus samples, with third-reviewer adjudication for disagreements. **Zero lexical-overlap proxy substitution** (`NEG-09`). Explicitly track `ambiguous_count` and `unjudged_rate`.

---

## 6. Cross-References to Companion Design Deliverables
- Environment Cell Allocations: [`GEN_00_ENVIRONMENT_MATRIX.json`](file:///C:/code%20land/clean-rust/experiments/genesis-gen-00/GEN_00_ENVIRONMENT_MATRIX.json)
- Observability & 5-Stage Failure Taxonomy: [`GEN_00_OBSERVABILITY_AND_FAILURE_TAXONOMY.md`](file:///C:/code%20land/clean-rust/experiments/genesis-gen-00/GEN_00_OBSERVABILITY_AND_FAILURE_TAXONOMY.md)
- Isolation & Provenance Contract: [`GEN_00_ISOLATION_AND_PROVENANCE_CONTRACT.md`](file:///C:/code%20land/clean-rust/experiments/genesis-gen-00/GEN_00_ISOLATION_AND_PROVENANCE_CONTRACT.md)
- Proposed Baseline Harness & Resource Estimate: [`GEN_00_HARNESS_AND_RESOURCE_ESTIMATE.md`](file:///C:/code%20land/clean-rust/experiments/genesis-gen-00/GEN_00_HARNESS_AND_RESOURCE_ESTIMATE.md)
- Proposed Acceptance Criteria & Statistical Measurement Plan: [`GEN_00_ACCEPTANCE_AND_STATISTICAL_PLAN.md`](file:///C:/code%20land/clean-rust/experiments/genesis-gen-00/GEN_00_ACCEPTANCE_AND_STATISTICAL_PLAN.md)
