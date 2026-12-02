# Phoenix Contextual Retrieval & Frozen Intelligence — Comparison Readiness Record (Iteration 0)

**Program:** Phoenix Search and Evidence Engine (Engineering Plan v0.1, Sections 7–8)  
**Date:** 2026-11-22  
**Status:** Iteration 0 complete — assets verified, `DEVELOPMENT` cohort bound, real QPS V2.01 literal-miss opportunities counted, RTX 3080/CPU feasibility measured, **zero models trained, zero serving changes, `VALIDATION` & `HELD_OUT` unopened**.  
**Workspace root:** [experiments/phoenix-contextual-retrieval-00/](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/)

---

## 1. Exact Reusable Asset Inventory

All assets were verified in-place with live SHA-256 digests and unmodified test executions recorded in [asset_inventory.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/asset_inventory.json) by [verify_assets.py](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/verify_assets.py).

### 1.1 QPS V2.01 Incumbent (`phoenix-lexical-qps`)

- **Git HEAD:** `5954cb8604af44b94ac88e2e59035679e22ee4b4`
- **Cargo Test Verification (`--offline`):** **45 / 45 passed** (`31` unit tests in `src/lib.rs`, `1` `redline_freeze`, `1` `redline_lazy`, `12` `relevance`; `0` failed; `51.086 s` on cached build).
- **Verified Source Digests:**
  - [lib.rs](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/lib.rs): `a4a1b151e2e83c631ff4076d13dd492e2e8a1f3fe6a10b666cad577f118fb37a` (`2,609` bytes)
  - [index.rs](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs): `a4c3c36d295c903594f2cee0bed8ab5645ab02b20b0f6d4702d759b2f62b7f3` (`146,927` bytes)
  - [types.rs](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/types.rs): `84d7fa6adc2f36f7d365353d8ce8c1a247d9afd763168692c86f8122cb585a50` (`10,983` bytes)
  - [builder.rs](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/builder.rs): `a744f1610511cb58e1bded3caa1f63660c8b920c21bbe66577cb97a2ce7f9d4d` (`15,759` bytes)
  - [score.rs](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/score.rs): `3c0ae2f2e4cf9af85975969fd8afba09f208e034065fa68be97fd8329936b14b` (`22,181` bytes)

### 1.2 UltraBERT-150M & FF-UB Frozen Readouts

- **Backbone:** `dmis-lab/UltraBERT-150M` (`151,032,576` encoder parameters, pinned revision `f821af159246ab4ac84669d42533281366bc55ab`) at [ff-ub-01 model](file:///C:/phoenix-target-overgraph/ff-ub-01-20261014-v01/model/).
  - `config.json`: `fa964fef36aad5866bcbb9393a26644a9ab9403aeec8a76b8cf0803be93c59dc` (matches [RELEASE-INSPECTION.json](file:///C:/phoenix-target-overgraph/ultrabert-inspection-20261014-v01/RELEASE-INSPECTION.json))
  - `configuration_ultrabert.py`: `823d10bda19f5164da4f79f8f9c01e5ebd7a75569abce78c0a26b7674fc78cd9` (verified)
  - `modeling_ultrabert.py`: `bfca1bd08af72cd170e58b5a048c67b52bc9d06a2a42847c7a387751f527f333` (verified)
  - `model.safetensors`: `cade6bc9f5a0e7430a323fa2a0065a7d851b1751fa55b3df5a56212b6e084f44` (`759,869,312` bytes)
  - `tokenizer.json`: `38734bb17ef19f84c67b5eb5692bea19801ffd02cb5c5ffc11429e76b0242e08` (`3,523,470` bytes)
- **Frozen FF-UB Lineage Artifacts:**
  - **FF-UB-40 (Canonical Research Reference):** [TEACHING-head.pt](file:///C:/phoenix-target-overgraph/ff-ub-40-20261017-v01/TEACHING-head.pt) (`c0d626904a5443c497acd7292bba476bc241926376d8018518de0069220d2acf`, `98,434`-param head), [SELECTOR-SCALER.npz](file:///C:/phoenix-target-overgraph/ff-ub-40-20261017-v01/SELECTOR-SCALER.npz) (`eaec6e806b074ed2b970a893204f14c0ac38f5bd692e25fd276c27de6acdcf95`), [RUN-MANIFEST.json](file:///C:/phoenix-target-overgraph/ff-ub-40-20261017-v01/RUN-MANIFEST.json) (`8b9e5a97...`).
  - **FF-UB-44 (Shape-Aware G Runtime):** [RUN-MANIFEST.json](file:///C:/phoenix-target-overgraph/ff-ub-44-20261018-v01/RUN-MANIFEST.json) (`d6a695b4e9adaacf23d76d469f79ab9c84968284bd1e5c56a5e5e15221f8d206`, `COMPLETE_AND_REPLAYED`, `2.066x` cold 36-menu speedup).
  - **FF-UB-48 v02 (Moving-Current Head):** [MOVING-head.pt](file:///C:/phoenix-target-overgraph/ff-ub-48-20261018-v02/MOVING-head.pt) (`221713a6e0ea5c4109980d0124669ee2cb5ef90cb00dadfe09323c39a370ed9b`), [RUN-MANIFEST.json](file:///C:/phoenix-target-overgraph/ff-ub-48-20261018-v02/RUN-MANIFEST.json) (`ab378899...`). Strongest head-only Current transfer (`60/60` Entity17 & Entity90; `4,320/4,320` historical preserved; `3` later STOP errors).
  - **FF-UB-53 v02 (Experimental Neutral-Goal Interface):** [RUN-MANIFEST.json](file:///C:/phoenix-target-overgraph/ff-ub-53-20261018-v02/RUN-MANIFEST.json) (`bd2c9779...`), [MOVING-head.pt](file:///C:/phoenix-target-overgraph/ff-ub-53-20261018-v02/MOVING-head.pt) (`221713a6...`). Experimental only: `16,780/16,800` fresh initial decisions but **failed historical preservation (`166/4,320` errors)**.

### 1.3 LFM3-1.7B-Base, FF-LFM3-09, and Fabrique Runtime 00

- **Backbone:** `LiquidAI/LFM3-1.7B-Base` (`1,728,801,536` backbone parameters) at [ff-lfm3-00/model](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-00/model/).
  - `model.safetensors`: `61a3f541d65b03a2180d08964bf0d55e349463a2706032814d455ae046bc8b59` (`3,457,635,448` bytes)
  - `config.json`: `8c6ae8b8f6d88c87cfb98cf4b5e34e943d0ee07e24215c4121b3159a46e1399d`
  - `modeling_lfm3.py`: `e8cd5254ea99ce6bd731b57b10908c2e8b5010ce8315341f895a38484885eeab`
  - `lfm3_conv.py`: `80d4a985382a22774212759248a6b4c737bfbf9c2a47b3dd7f797dda748e4bb4`
  - `tokenizer.json`: `7e226e34bface23ccf6e495d157bf77186c1c30a7659880e1a8994db528c3701` (`17,908,635` bytes)
- **FF-LFM3-09 Checkpoints (verified against [frozen_config.json](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/frozen_config.json)):**
  - [ckpt_Iter2_DualDepth_D2Plus.pt](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/ckpt_Iter2_DualDepth_D2Plus.pt): `6d75a8b98d6c98b427447b609968eee4d060370e0d485f80574594cf8d01141d`
  - [ckpt_Iter3_QueryAnchored_Antisym.pt](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/ckpt_Iter3_QueryAnchored_Antisym.pt): `33f89ba165b9eb9bd07362a6823107ea6364e260a42168da582cdb0ca89df86b` (`285,940` params)
  - [ckpt_Iter4_OrderedPredVoice.pt](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/ckpt_Iter4_OrderedPredVoice.pt): `a4bc8300de63e9efd4407bdd5199a53f3bb6f967b6e31a2e72c626d413b7c1f9` (`167,045` params)
  - [terminal09_manifest.json](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-09/artifacts/terminal09_manifest.json): file SHA-256 `db0fa57b38c1f41fed446a93466a246b0d274bf968a01a142219421732a4019b`; internal sealed episode payload `sha256` `7c2749662057510a50c008ac524b199ea49bf28c251ca41d94b7e355fa7c92ab` (`TERMINAL_09` was **not** re-evaluated or retuned).
  - **FF-LFM3-09 Unit Tests:** **6 / 6 passed** (`11.258 s` test runner).
- **Fabrique Runtime 00 Twin Artifacts:**
  - [runtime00_weights.bin](file:///c:/code%20land/clean-rust/experiments/fabrique-runtime-00/artifacts/runtime00_weights.bin): `4fbaba81399beb51d39c0a023e07aa626d326212a2e32d695a51435194e473c1` (`1,945,557` bytes)
  - [runtime00_manifest.json](file:///c:/code%20land/clean-rust/experiments/fabrique-runtime-00/artifacts/runtime00_manifest.json): `28e46c07fee0a113944bf9e9ae5a5933bf6164d436ad9e202557e1fe9e6dd5e5`
  - [twin_parity_report.json](file:///c:/code%20land/clean-rust/experiments/fabrique-runtime-00/artifacts/twin_parity_report.json): `ab247e880d15533ad0b2e9cdb9ffd17470559e1fd86c3e9da6190f1644c57ca1`
  - [fabrique-runtime-00.exe](file:///c:/code%20land/clean-rust/experiments/fabrique-runtime-00/target/release/fabrique-runtime-00.exe): `8d46880e33b6016b6acfb95d276382e82dc46cdd808a86ea706de1aa41de4279`
  - **Fabrique Runtime 00 Unit Tests:** **2 / 2 passed** (`0.001 s`).

---

## 2. Fresh Development Cohort & Measured Lexical-Gap Opportunities

### 2.1 Partitioning & Lineage Discipline

Generated by [build_proposals_and_partitions.py](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/build_proposals_and_partitions.py) and bound in [partition_manifest.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/partition_manifest.json):

- **Selected corpora:** `arguana`, `quora`, `trec-covid`, `scidocs` (`728,594` total documents).
- **Explicitly excluded historical corpora:** `nfcorpus` (QPS V3 August held-out graded suite), `fiqa` and `scifact` (prior REDLINE / P1P3E1 probe surfaces).
- **Partition rule (applied BEFORE any qrels inspection):** `int.from_bytes(sha256("PHOENIX-CTX-RET-00|Q|<dataset>|<normalized_query_text>")[:8], "big") % 100` → `0..59` (`DEVELOPMENT`), `60..79` (`VALIDATION`, sealed), `80..99` (`HELD_OUT`, unopened).
- **Zero leakage:** `0` query-ID overlap and `0` normalized-query-text overlap across `DEVELOPMENT`, `VALIDATION`, and `HELD_OUT` (both within every dataset and cross-dataset). Only `DEVELOPMENT` queries and qrels were materialized into [dev_queries_and_qrels.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/dev_queries_and_qrels.json).

| Corpus | Docs | Total Queries | `DEVELOPMENT` | `VALIDATION` (sealed) | `HELD_OUT` (unopened) | DEV Positive Qrel Pairs |
|---|---:|---:|---:|---:|---:|---:|
| `arguana` | 8,674 | 1,406 | 831 | 295 | 280 | 831 |
| `quora` | 522,931 | 15,000 | 8,884 | 3,059 | 3,057 | 13,363 |
| `trec-covid` | 171,332 | 50 | 30 | 9 | 11 | 15,760 |
| `scidocs` | 25,657 | 1,000 | 618 | 191 | 191 | 3,041 |
| **Total** | **728,594** | **17,456** | **10,363** | **3,554** | **3,539** | **32,995** |

- **Eligible contextual-substitution supervision (Iteration 1 DEV training):**
  - `swords-v1.1_dev.json.gz`: SHA-256 `bc3570786455a05f11fcb4fc7f54e117642d5fb5e98f19355028c5c7ee00c954` (`1,475,021` bytes)
  - `coinco_dev.json.gz`: SHA-256 `02180be2bf9e3b528682c659c5b410f3baa130dbc19a29be8755a0aae0d9cc5f` (`28,733,115` bytes)
  - `swords-v1.1_test*.json.gz` and `coinco_test.json.gz` remain **unopened held-out**.

### 2.2 Measured Real QPS V2.01 Literal-Miss Opportunities & Ungated Contamination (`DEVELOPMENT` Only)

Measured with the standalone Rust probe [qps_opportunity_probe/src/main.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/qps_opportunity_probe/src/main.rs) (`cargo test --offline`: **2 / 2 unit tests passed**) and saved in [dev_opportunity_counts.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/dev_opportunity_counts.json).  
Engine configuration: real `phoenix-lexical-qps` (`title` weight `2.0`, `len_norm=0.35`, `exact=0.35`; `body` weight `1.0`, `len_norm=0.75`, `exact=0.10`; `QpsConfig::default()` with `maximum_query_groups = 128`, `maximum_expansions_per_group = 16`, original token `1.0`, expansion `0.5`). Note: in `arguana`, all `831` queries exceed 32 tokens and `647` exceed 128 tokens (truncated to `128`).

#### Opportunity & Proposal Firing Counts

| Corpus | Queries w/ >=1 Single-Token Proposal | Queries w/ >=1 Phrase Proposal | Literal-Miss Opp @10 (Cap 15 / All) | Literal-Miss Opp @100 (Cap 15 / All) | Queries w/ Opp @10 (Cap 15) | Queries w/ Opp @100 (Cap 15) |
|---|---:|---:|---:|---:|---:|---:|
| `arguana` | 831 | 11 | 369 / 371 | 131 / 131 | 369 | 131 |
| `quora` | 7,693 | 4 | 472 / 546 | 260 / 305 | 323 | 175 |
| `trec-covid` | 20 | 0 | 2,491 / 2,543 | 2,316 / 2,366 | 19 | 19 |
| `scidocs` | 508 | 0 | 372 / 384 | 303 / 315 | 219 | 192 |
| **Total** | **9,052** | **15** | **3,704 / 3,844** | **3,010 / 3,117** | **930** | **517** |

**Key takeaway:** Unlike the earlier P1P3E1 slice (only 2 opportunities), this fresh `DEVELOPMENT` workload has **`3,704` genuine literal-miss opportunities at `@10`** (`930` distinct queries) and **`3,010` at `@100`** (`517` distinct queries), and the QPS 15-expansion cap retains **`96.4%`** (`3,704 / 3,844`) of uncapped `@10` opportunities.

#### Retrieval Comparison: `L0_literal` vs `L1_ungated` vs `L_oracle_dev_diag` (`DEV_DIAGNOSTIC_ORACLE_ONLY`)

| Corpus | Lane | Hit@10 | Recall@10 | Recall@100 | MRR@10 | Rel Hits @10 | New Rel @10 | Displaced L0 @10 | New Non-Rel Pulls @10 | Median / p95 (µs) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `arguana` | `L0_literal` | 0.5439 | 0.5439 | 0.8363 | 0.1675 | 452 | 0 | 0 | 0 | 4,990.7 / 5,892.7 |
| `arguana` | `L1_ungated` | 0.5319 | 0.5319 | 0.8087 | 0.1638 | 442 | +19 | -29 | 1,224 | 7,118.6 / 8,594.6 |
| `arguana` | `L_oracle_at10` *(diag)* | **0.6450** | **0.6450** | **0.8833** | **0.1863** | **536** | **+84** | **0** | 237 | — |
| `quora` | `L0_literal` | 0.7949 | 0.7384 | 0.8683 | 0.6334 | 8,535 | 0 | 0 | 0 | 15,192.7 / 27,421.7 |
| `quora` | `L1_ungated` | 0.7941 | 0.7369 | 0.8651 | 0.6316 | 8,515 | +87 | -107 | 8,179 | 18,667.9 / 31,800.2 |
| `quora` | `L_oracle_at10` *(diag)* | **0.8018** | **0.7457** | **0.8723** | **0.6358** | **8,640** | **+118** | **-13** | 305 | — |
| `trec-covid` | `L0_literal` | 1.0000 | 0.0123 | 0.0758 | 0.8087 | 181 | 0 | 0 | 0 | 11,065.3 / 19,164.5 |
| `trec-covid` | `L1_ungated` | 1.0000 | 0.0125 | 0.0767 | **0.8409** | 182 | +13 | -12 | 16 | 11,226.1 / 19,772.2 |
| `trec-covid` | `L_oracle_at10` *(diag)* | 1.0000 | **0.0127** | **0.0771** | 0.8353 | **183** | **+14** | **-12** | 15 | — |
| `scidocs` | `L0_literal` | 0.4498 | 0.1373 | 0.3152 | 0.2510 | 418 | 0 | 0 | 0 | 1,152.5 / 1,849.2 |
| `scidocs` | `L1_ungated` | 0.4450 | 0.1367 | 0.3148 | 0.2478 | 416 | +11 | -13 | 486 | 1,277.5 / 2,133.3 |
| `scidocs` | `L_oracle_at10` *(diag)* | **0.4579** | **0.1403** | **0.3233** | **0.2519** | **427** | **+14** | **-5** | 183 | — |

- **Aggregate across all 10,363 DEV queries:**
  - `L0_literal`: `9,586` relevant hits `@10` (`12,489` `@100`).
  - `L1_ungated`: `+130` recovered `@10`, **`-161` displaced `L0` hits `@10`** (net `-31`), plus **`9,905` new non-relevant `@10` pulls** (`131,643` `@100`) — confirming that ungated expansion degrades QPS precision and latency.
  - `L_oracle_dev_diag_at10`: **`+230` recovered `@10`**, only `-30` displaced (net `+200`), and `740` non-relevant `@10` pulls (`13.4x` lower contamination than `L1_ungated`).
  - `L_oracle_dev_diag_at100`: **`+217` newly recovered relevant docs `@100`** (`arguana` +39, `quora` +77, `trec-covid` +68, `scidocs` +33).

### 2.3 Phoenix Adversarial DEV Micro-Suite

Written to [phoenix_dev_adversarial_suite.jsonl](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/phoenix_dev_adversarial_suite.jsonl): **`36` curated DEV cases** covering all 8 Workstream A1 categories (`single_token_domain_equivalent`: 4, `multiword_phrase_paraphrase`: 4, `wrong_sense_homonym`: 5, `reversed_roles`: 4, `negation_and_modal`: 5, `historical_vs_current`: 4, `exact_identifier_protected`: 5, `legitimate_no_result`: 5).

---

## 3. Common Label-Blind Proposed-Alternative Set

Extracted strictly from `source_lemma` and `target_lemma` of [transport-pairs.jsonl.gz](file:///D:/phoenix-evals/p1p3e2-synthetic-transport-bank-20260928/bank-v3/transport-pairs.jsonl.gz) (verified SHA-256 `67036e6a7fca2cdde143c52c90b62280591eb96c5b68af1fec727db4200e527e`; `151,736` rows read; `0` empty, `0` identity rows skipped; zero labels/contexts/splits inspected):

- **Single-token roster ([single_token_proposals.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/single_token_proposals.json)):** **`6,978`** directed `(src -> dst)` single-token pairs across **`1,790`** unique QPS source tokens (`max_proposals_per_source = 53`; deterministic sorted order, capped at `15` proposals per `QueryGroup` at fixed expansion quality `0.5`, original token `1.0`).
- **Phrase-level roster ([phrase_proposals.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/phrase_proposals.json)):** **`6`** directed multi-token pairs (`after tax <-> net`, `e commerce <-> e trade`, `no one <-> none`). Only `15 / 10,363` BEIR DEV queries matched a `>= 2`-token source phrase from this synthetic roster, so Iteration 1 phrase routing will keep the separate bounded alternate-query route while pairing it with Workstream A1 phrase examples (and optional DEV paraphrase expansion candidates) rather than passing multi-token expansions into `QueryGroup`.

---

## 4. Transport & Phrase-Routing Input Contracts

Machine-readable schemas live in [contracts.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/contracts.json):

1. **Single-Token Transport Gate Contract:**
   - **Pre-retrieval inputs only:** `query_id`, `query_text`, `focal_span` (`char_start`, `char_end`, `surface`), `focal_token` (1 QPS token), `proposed_token` (1 QPS token), `domain_or_field`, `protected_id_flag`.
   - **Forbidden inputs:** gold relevant document IDs, gold document text, qrels labels, and post-retrieval ranks/scores.
   - **Output:** `decision` in `{ALLOW, REJECT, ABSTAIN}`, `score`, `latency_us`. Both `ABSTAIN` and `REJECT` leave the literal QPS `QueryGroup` unexpanded (`1.0` only); `ALLOW` attaches the candidate at fixed weight `0.5` subject to `maximum_expansions_per_group = 16`.
   - **Exact-identifier bypass:** Tokens containing digits or `_`, or all-uppercase tokens inside digit/underscore-marked code spans (e.g. `FF-LFM3-09`, `QPS-V2.01`, `ERR_404`, `UB-44`, `PR-1842`), bypass expansion (`protected_id_flag = true`). Verified in `qps_opportunity_probe` unit tests.
2. **Bounded Phrase-Routing Alternate-Query Contract:**
   - Separate from `phoenix-lexical-qps` single-token `QueryGroup` validation ([index.rs:1525](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs#L1525)). Takes `query_id`, `query_text`, `matched_src_tokens`, `proposed_dst_tokens`, `max_alternate_queries_per_query = 2`, `alternate_query_score_scale = 0.5` and emits `decision` + optional `alternate_query_text`.

---

## 5. Available Frozen Readouts & Required Small New Heads

| Component | Frozen / Existing Asset | Role in Workstream A (Transport) | Role in Workstream B (Relational Evidence) |
|---|---|---|---|
| **QPS V2.01** | `phoenix-lexical-qps` (`45/45` tests) | Literal fast path + `QueryGroup` executor (`1.0` / `0.5` weights) | Produces candidate pool / shortlist (`<= 256` docs) |
| **UltraBERT-150M** | Frozen `151,032,576`-param backbone (`rev f821af15`); `FF-UB-40` (`98,434`-param head), `FF-UB-48` Moving-Current (`221713a6`), `FF-UB-44` G runtime | **Requires small new transport head** (`ALLOW / REJECT / ABSTAIN`) trained ONLY on eligible DEV data (`swords-v1.1_dev` + `coinco_dev`). Do **not** repurpose the FF-UB premise head as a synonym gate; keep `FF-UB-53` (`166/4,320` failure) experimental only. | Reuse frozen joint-input feature pipeline (`1,536` dims) + `FF-UB-40`/`FF-UB-48` readouts (plus small DEV adapter only if needed) |
| **LFM3-1.7B-Base / FF-LFM3-09** | Frozen `1.73B` backbone + dual-depth `L14_conv + L15_global` + `compile_negation_and_modality` + `Iter3` (`285,940` params) & `Iter4_OrderedPredVoice` (`167,045` params) + Fabrique Runtime 00 Rust/Py twins | **Requires small new transport head** (`ALLOW / REJECT / ABSTAIN`) over frozen `L14+L15` focal/context features on eligible DEV data | **Directly reuse** frozen `FF09` (`voice`, `hybrid_full`, `hybrid_checked`) on ordinary Phoenix text before fitting any transfer head |

---

## 6. Measured RTX 3080 & CPU Feasibility Plan

Measured via subprocess-isolated probes in [bench_feasibility.py](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/bench_feasibility.py) ([feasibility_benchmark.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/feasibility_benchmark.json)) across 16 realistic ~41–52 token transport-gate prompts (`12 GB` RTX 3080; `6,750–6,874 MiB` free VRAM before each subprocess; 2 warmups + 10 timed reps):

| Engine / Lane | Device / Dtype | Load (s) | Batch | Median e2e (ms) | p95 e2e (ms) | Median ms / cand | Peak CUDA Alloc / Res (MiB) | Feasibility & Path Guidance |
|---|---|---:|---:|---:|---:|---:|---:|---|
| **QPS V2.01** (`scidocs`..`quora`) | CPU Rust | — | 1 query | 1.15–15.19 | 1.85–27.42 | — | 0 / 0 | Blocking fast lexical baseline |
| **UltraBERT-150M** | RTX 3080 FP32 (no TF32) | 2.796 | 1 | 54.455 | 69.817 | 54.455 | 585.9 / 646.0 | Fits resident (`~650 MiB`); viable selective GPU gate |
| **UltraBERT-150M** | RTX 3080 FP32 (no TF32) | 2.796 | 8 | 40.788 | 58.985 | 5.098 | 606.6 / 652.0 | **`5.1 ms/cand`**; 1 batch fits under ~60 ms p95 |
| **UltraBERT-150M** | RTX 3080 FP32 (no TF32) | 2.796 | 16 | 52.464 | 63.658 | **3.279** | 611.6 / 672.0 | **`3.3 ms/cand`**; optimal batched GPU transport |
| **UltraBERT-150M** | RTX 3080 BF16 *(eng. lane)* | 1.753 | 16 | 54.970 | 69.076 | 3.436 | **318.5 / 340.0** | Halves VRAM (`340 MiB`); launch-bound at seq 52 |
| **UltraBERT-150M** | CPU FP32 (4 threads) | 1.434 | 1 / 8 | 102.28 / 409.89 | 114.33 / 443.60 | 102.28 / 51.24 | 0 / 0 | `~102 ms` single / `~410 ms` B=8; viable async or low-rate CPU |
| **LFM3-1.7B** (`L14+L15`) | RTX 3080 BF16 | 8.668 | 1 | 91.613 | 114.613 | 91.613 | 3,309.2 / 3,338.0 | Fits in `6,755 MiB` free VRAM (`~3.4 GiB` margin) |
| **LFM3-1.7B** (`L14+L15`) | RTX 3080 BF16 | 8.668 | 4 | 80.445 | 126.631 | 20.111 | 3,320.3 / 3,344.0 | Selective GPU escalation (`~80–127 ms`) |
| **LFM3-1.7B** (`L14+L15`) | RTX 3080 BF16 | 8.668 | 8 | 76.177 | 95.787 | **9.522** | 3,335.5 / 3,364.0 | **`9.5 ms/cand`** (`< 96 ms` p95); viable GPU specialist |
| **LFM3-1.7B** (`L14+L15`) | CPU BF16 (4 threads) | 6.307 | 1 | **4,979.80** | 5,064.55 | 4,979.80 | 0 / 0 | **Not viable on blocking CPU** (`~5.0 s/cand`) |
| **Fabrique Runtime 00** *(readout only)* | CPU Rust (`twin_parity_report`) | — | 1 prem | 1.168 (`voice`) / 1.659 (`checked`) | — | 1.17–1.66 | 0 / 0 | Negligible readout cost once `L14+L15` cached/extracted |

**Architectural implication:** Keep QPS V2.01 as the blocking CPU lexical path (`1–15 ms`), keep UltraBERT-150M (`340–672 MiB` VRAM, `3.3 ms/cand` @ `B=16`) as the cheap resident GPU contextual gate (or `102 ms` B=1 CPU fallback), and invoke LFM3-1.7B-Base (`3.36 GiB` VRAM, `9.5 ms/cand` @ `B=8` GPU BF16) selectively on GPU only for gated escalations / Workstream B relational verification (never blocking CPU). Note that running UB-150M and LFM3-1.7B simultaneously resident on this `12 GB` GPU with `6.75 GiB` currently free requires `~4.0 GiB` combined (`~2.7 GiB` headroom), which fits only in BF16 or with UB on CPU / sequential scheduling.

---

## 7. Compact Iteration 1 Execution Plan

Run the first real **Contextual Transport Comparison** on the frozen `DEVELOPMENT` cohort (`10,363` queries across `arguana`, `quora`, `trec-covid`, `scidocs` + `36` Phoenix adversarial cases) with **one common proposal list** ([single_token_proposals.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/single_token_proposals.json)) and **fixed weights** (`1.0` original, `0.5` expanded):

1. **Trainable transport heads (strictly on eligible DEV supervision only):**
   - Fit small, separately versioned `ALLOW / REJECT / ABSTAIN` heads using `swords-v1.1_dev.json.gz` + `coinco_dev.json.gz` (plus query-level negative/exact-ID/polarity calibration splits disjoint from BEIR `VALIDATION`/`HELD_OUT`):
     - **Arm `L2_cheap_gate`:** Deterministic/linear lexical-context + POS/collocation/antonym-blacklist gate (CPU `< 50 µs/cand`).
     - **Arm `L3_ub_gate`:** Small linear/MLP head over frozen `UltraBERT-150M` focal+query pooled representations (`1,536` dims).
     - **Arm `L4_lfm3_gate`:** Small linear/MLP head over frozen `LFM3-1.7B-Base` dual-depth `L14_conv + L15_global` focal+query representations (`4,096` dims) + `compile_negation_and_modality`.
   - Separately evaluate **bounded phrase routing** (`L_phrase`) via alternate-query search on the multiword phrase subset and the 4 `multiword_phrase_paraphrase` Phoenix adversarial cases.
2. **Fair Comparison Board (`L0..L5`):**
   - `L0_literal` (incumbent)
   - `L1_ungated` (upper-contamination reference)
   - `L2_cheap_gate`
   - `L3_ub_gate`
   - `L4_lfm3_gate`
   - `L5_oracle_dev_diag` (DEV diagnostic ceiling only)
3. **Evaluation Metrics (Engineering Plan v0.1 Section 3 A3) & Decision Criteria:**
   - **Matched-contamination sweep:** Calibrate `ALLOW` vs `ABSTAIN` thresholds on DEV to compare `L2`, `L3`, `L4` at matched top-10 non-relevant pull budgets (e.g. `<= 250`, `<= 500`, `<= 1,000` extra non-relevant `@10` pulls vs `L1`'s `9,905`).
   - **Primary metrics:** Newly recovered relevant `@10` & `@100`, Hit@10, Recall@10/100, MRR@10, displaced `L0` `@10` hits, and new non-relevant pulls.
   - **Secondary metrics:** `36`-case Phoenix adversarial DEV pass rate (zero protected-ID expansions, zero negation/role-reversal/historical false pulls), abstention rate, and full end-to-end latency (proposal + encode + gate + QPS search).
   - **Go/No-Go rule:** Retain a learned model (`L3` UB or `L4` LFM3) for Iteration 2+ **only if** it recovers more independently judged DEV relevant sources than `L2_cheap_gate` at the same false-pull budget with zero exact-ID regressions and acceptable added p95 latency (`< 100 ms`). Otherwise keep `L2` or `L0` for transport and proceed directly to **Iteration 2 (Workstream B: LFM3/FF09 relational capability transfer)** where LFM3's role-binding and polarity strength is directly targeted.
