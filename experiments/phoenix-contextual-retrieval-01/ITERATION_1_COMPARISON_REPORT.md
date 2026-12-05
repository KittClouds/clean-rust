# Phoenix Contextual Retrieval & Frozen Intelligence — Iteration 1 Comparison Report

**Program:** Phoenix Contextual Retrieval & Frozen Intelligence (Workstream A: Pre-Retrieval Single-Token Contextual Transport Gating)  
**Date:** 2026-11-23  
**Partition Compliance:** Strictly `DEVELOPMENT` only (`swords-v1.1_dev.json.gz`, `coinco_dev.json.gz`, BEIR `DEVELOPMENT` 60% partition, and 36 Phoenix DEV adversarial cases). `VALIDATION` (20%), `HELD_OUT` (20%), `swords-v1.1_test*`, and `coinco_test` remain completely unopened.  
**Real Search Engine:** Unmodified `phoenix-lexical-qps` (QPS V2.01, commit `5954cb8604af44b94ac88e2e59035679e22ee4b4`) with fixed `ORIGINAL_WEIGHT = 1.0`, `EXPANSION_WEIGHT = 0.5`, single-token `QueryGroup` slots, and lexical protected-identifier bypass.

---

## 1. Executive Verdict

- **Primary Recommendation:** **Retire inline single-token neural transport gating (`L2_cheap`, `L3_ub`, `L4_lfm3`, and cascades).** Keep **QPS V2.01** unchanged as the production incumbent, and do **not** open `VALIDATION` or `HELD_OUT` partitions for single-token synonym transport.
- **Empirical Outcome at Matched Contamination:**
  - Across `10,363` BEIR `DEVELOPMENT` queries (`9,586` `L0_literal` relevant `@10` hits; `L5_oracle_dev_diag_at10 = +189` net `@10` over the shared `318,532`-pair candidate set, reconciled with Iteration 0's uncapped `+200` oracle in Section 4.3), `L4_lfm3` (`v3` and `v3b`) recovered slightly more relevant hits than `L2_cheap` and `L3_ub` at tight contamination budgets: **`L4_lfm3_v3b` achieved `+3` net `@10` (`+3` new / `-0` displaced) at `69` qrel-nonpositive `@10` pulls (`B <= 100`)**, versus `+0` (`L2_cheap_v3b`), `+0` (`L3_ub_v3b`), and `+0` (`L_cascade_ub_lfm3_v3b`) at `B <= 100`. Under `v3`, `L4_lfm3_v3` also led (`+1 / +2 / +3 / +3` across `B <= 100 / 250 / 500 / 1000` vs `+0 / +0 / +0 / +2` for `L2_cheap_v3` and `+0` for `L3_ub_v3`).
  - **Product Decision:** A peak gain of **`+3` net `@10` (`+0.031%` over `L0`'s `9,586` hits; `1.6%` of the `+189` capped DEV oracle ceiling)** matches `L2_cheap_v1`'s `17`-parameter CPU baseline (`+3` net `@10`, `118` qrel-nonpositive pulls `@10`), with all three net gains on Quora and zero net gain across ArguAna, SciDocs, and TREC-COVID. This cannot justify `40.8–91.6 ms` GPU encoding (plus RTX 3080 contention with JEV) or `102–4,980 ms` CPU encoding on the QPS critical path.
- **Program Boundary & Reusability:** This negative retrieval result reflects a **poor fit between inline `QueryGroup` synonym insertion and BM25F ranking** rather than failure of the underlying backbones. **UltraBERT** and **LFM3** are preserved as reusable frozen intelligence components across the Bonsai program. Following program boundaries, **Neon · QPS** focuses solely on source discovery (next exploring whether decoupled, bounded alternate-query discovery recovers authentic wording mismatches without polluting literal `L0` ranking), while post-retrieval claim support, authority, contradiction, and sufficiency remain under **Frizz · WITNESS** to avoid duplicate systems.

---

## 2. Experimental Hygiene, Partitions, and JEV GPU Window Receipts

### 2.1 Cohort & Supervision Partitions
From [`partition_manifest.json`](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/partition_manifest.json) and [`prep_summary.json`](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-01/cache/data/prep_summary.json):
- **BEIR `DEVELOPMENT` (`60%` hash partition, `0` normalized-query overlap across `DEV / VAL / HELD_OUT`):** `10,363` judged queries across `728,594` corpus documents (`32,995` positive qrel pairs; `fiqa`, `nfcorpus`, and `scifact` excluded). On `L0_literal` (`9,586` rel `@10`), `9,052` queries fire the frozen `6,978`-pair single-token proposal roster (`46,123` firing occurrences, `318,532` candidate pairs; `3,704` literal-miss `@10` opportunities across `930` queries).
  - `arguana`: `831` queries (`8,674` docs), `831` firing, `159,402` candidate pairs (`369` missed-`@10` opps).
  - `quora`: `8,884` queries (`522,931` docs), `7,693` firing, `153,547` candidate pairs (`472` missed-`@10` opps).
  - `trec-covid`: `30` queries (`171,332` docs), `20` firing, `196` candidate pairs (`2,491` missed-`@10` opps).
  - `scidocs`: `618` queries (`25,657` docs), `508` firing, `5,387` candidate pairs (`372` missed-`@10` opps).
- **Supervision (`swords-v1.1_dev.json.gz` + `coinco_dev.json.gz`):** Deduplicated on normalized passage text across both datasets to eliminate the `204` shared contexts from crossing splits: `1,743` unique contexts (`1,398 sup_train / 345 sup_dev`), `10,238` occurrences, `122,463` labeled pairs (`97,249 sup_train / 25,214 sup_dev`; `18,197 ALLOW / 48,754 ABSTAIN / 55,512 REJECT`; `27,176` in roster).

### 2.2 JEV GPU Sharing & Execution Receipts
Both frozen encoders ran **once per unique query/context** in sequential, isolated GPU windows and immediately freed CUDA memory; **all trainable head fitting (`v1–v2`), policy iteration (`v3–v3b`), and QPS evaluations ran strictly on CPU (`0 MiB` GPU VRAM)**.

| Step | Execution Device | Model / Dtype | Texts / Occs | Span Fallbacks | Wall Time | Peak CUDA Alloc / Reserved | Receipt |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| GPU Window 1 ([extract_ub.py](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-01/extract_ub.py)) | RTX 3080 (isolated) | `UltraBERT-150M` (`151.0M`, `bf16`) | `1,743` sup + `9,052` BEIR + `36` adv | `0` | `42.222s` (`2.195s` load) | `655.33 MiB` / `686.0 MiB` | [extract_receipt.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-01/cache/ub/extract_receipt.json) |
| GPU Window 2 ([extract_lfm3.py](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-01/extract_lfm3.py)) | RTX 3080 (isolated, after Window 1) | `LFM3-1.7B-Base` (`1.73B`, `bf16`, `L14+L15`) | `1,743` sup + `9,052` BEIR + `36` adv | `0` | `111.897s` (`9.670s` load) | `4,297.43 MiB` / `4,348.0 MiB` | [extract_receipt.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-01/cache/lfm3/extract_receipt.json) |
| Training & QPS Eval ([hillclimb_gates.py](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-01/hillclimb_gates.py)) | **CPU only** (`0 MiB` GPU VRAM) | `L2`, `L3`, `L4`, Cascades + `qps_transport_eval` | `10,363` queries / `318,532` pairs | `0` | `3.5s–62.7s` fit; QPS sweep CPU | `0.0 MiB` | [hillclimb_summary.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-01/results/hillclimb_summary.json) |

---

## 3. Hill-Climbing Trajectory (`v1 -> v2 -> v3 -> v3b`)

Each round kept the frozen proposal roster, QPS engine, and evaluation cohort identical and measured both **held-out supervision (`sup_dev`)** and **real QPS retrieval effects**.

| Round / Strategy | Arm | Trainable Params | `sup_dev` AUC | `swords_auc` | `sup_dev` F1@0.5 | QPS Best `B<=1000` `net@10` (`new/disp`, `qnp`) | QPS Best Any `B<=2500` `net@10` (`qnp`) |
| :--- | :--- | ---: | ---: | ---: | ---: | :--- | :--- |
| **v1:** Basic linear/1-layer heads, scalar cos + priors | `L2_cheap_v1` | `17` | `0.6940` | `0.6849` | `0.3512` | **`+3`** (`+3/-0`, `118`) | **`+3`** (`118`) |
| | `L3_ub_v1` | `98,696` | `0.7283` | `0.7617` | `0.2267` | `+2` (`+8/-6`, `422`) | `+4` (`+28/-24`, `2,009`) |
| | `L4_lfm3_v1` | `524,809` | `0.6996` | `0.7058` | `0.2519` | `+0` (`+0/-0`, `0`) | `+1` (`+26/-25`, `1,738`) |
| **v2:** MLM/LM log-probs + within-occ z/rank + soft BCE + pairwise occ margin | `L2_cheap_v2` | `11,521` | `0.7515` | `0.5732` | `0.4356` | `+1` (`+14/-13`, `958`) | `+4` (`+22/-18`, `1,166`) |
| | `L3_ub_v2` | `158,593` | **`0.7803`** | `0.8103` | **`0.4409`** | `+0` (`allow=0` — active pts `< 0`) | `+4` (`+39/-35`, `2,186`, `net@100=+5`) |
| | `L4_lfm3_v2` | `453,889` | `0.7570` | **`0.8194`** | `0.4158` | `+0` (`+11/-11`, `618`, `net@100=+9`) | `+1` (`+37/-36`, `2,294`) |
| **v3:** Label-blind corpus IDF blast-radius guard (`idf_src>=3.0`, `idf_dst>=4.0`, `idf_dst>=idf_src-0.5`), stopword/antonym/fanout hygiene | `L2_cheap_v3` | `11,521` | — | — | — | `+2` (`+11/-9`, `714`) | `+2` (`714`) |
| | `L3_ub_v3` | `158,593` | — | — | — | `+0` (`+2/-2`, `65`, `net@100=+1`) | `+0` (`65`) |
| | **`L4_lfm3_v3`** | `453,889` | — | — | — | **`+3`** (`+9/-6`, `498`, `net@100=+3`) | **`+3`** (`498`) |
| | `L_cascade_l2_ub` | blend (`26.4%` pass) | — | — | — | `+0` (`+2/-2`, `81`) | `+0` (`81`) |
| | `L_cascade_ub_lfm3` | blend (`36.8%` esc) | — | — | — | `+1` (`+2/-1`, `69`, `net@100=+2`) | `+1` (`69`) |
| **v3b:** Query-relative salience (`idf_src>=max(3.5, q_mean_idf)`), `idf_dst>=4.5`, `idf_dst>=idf_src`, vague conversational verb/modifier exclusion | `L2_cheap_v3b` | `11,521` | — | — | — | `+1` (`+4/-3`, `190`) | `+1` (`190`) |
| | `L3_ub_v3b` | `158,593` | — | — | — | `+1` (`+4/-3`, `218`, `net@100=+4`) | `+1` (`218`) |
| | **`L4_lfm3_v3b`** | `453,889` | — | — | — | **`+3`** (**`+3/-0`**, `69`, `allow=790`) | **`+3`** (`69`) |
| | `L_cascade_l2_ub_v3b` | blend | — | — | — | `+0` (`+2/-2`, `239`) | `+0` (`239`) |
| | `L_cascade_ub_lfm3_v3b` | blend | — | — | — | `+1` (`+4/-3`, `238`, `net@100=+2`) | `+1` (`238`) |

### Key Scientific Finding: Why `swords_auc = 0.819` Did Not Unlock QPS Retrieval
1. **SWORDS/CoInCo Optimization Misaligns with BM25F Retrieval:** Moving from `v1 -> v2` boosted `swords_auc` from `0.7617 -> 0.8103` (UB) and `0.7058 -> 0.8194` (LFM3) over `L2_cheap_v2` (`0.5732`), yet raw QPS `net@10` at `B <= 1000` dropped to `+0` because high-confidence lexical substitutions are disproportionately **high-DF conversational pivots** (`good->great`, `think->believe`, `want->desire`, `need->want`, `only->just`) and **rare-to-common expansions** (`create->make`, `public->people`, `other->different`). Expanding a query group with a common target word inflates QPS `coverage` for off-topic documents and displaces `L0` literal hits one-for-one (`disp ≈ new`).
2. **Label-Blind Bridge Diagnostic Exposes the Structural Ceiling:** Across all `318,532` BEIR DEV candidate pairs, `8,084` (`2.54%`) are retrieval bridge pairs (`dst` present in a judged relevant doc where `src` is absent). On predicting these bridges across the raw pool, `L2_v2` scored `0.5204` ROC-AUC, `L3_v2` `0.5644`, and `L4_v2` `0.5592` (`0.6287` / `0.6311` once conditioned on `idf_src >= 3.0 & idf_dst >= 4.0`). Meanwhile `-idf_dst` alone had **`0.8566` ROC-AUC**: relevant docs frequently contain lower-IDF bridge tokens (`bridge median idf_src = 3.19, idf_dst = 3.10` vs `non-bridge median idf_src = 4.34, idf_dst = 6.16`). Thus, blocking `idf_src < 3.0 / idf_dst < 4.0 / idf_dst < idf_src - 0.5` in `v3` prevented posting-list contamination but simultaneously filtered out **`6,641 / 8,084` (`82.1%`)** of bridge pairs, leaving only `+1` to `+3` net `@10` recoverable without blowing the qrel-nonpositive pull budget.
3. **Query-Relative Salience (`v3b`) Eliminates Displacements:** Excluding vague conversational fillers (`good`, `great`, `think`, `believe`, `want`, `get`, `work`) and requiring `idf_src >= max(3.5, query_mean_idf)` + `idf_dst >= max(4.5, idf_src)` kept `12.8%–23.1%` of pairs across all four corpora (`arguana 20,393`, `quora 21,265`, `scidocs 1,245`, `trec-covid 27`) and raised `L4_lfm3_v3b` to **`+3` net `@10` with zero displaced `L0` hits (`+3 / -0`, `69` qnp)** — proving genuine noise control, but confirming the bounded payoff of single-token expansion.

---

## 4. Matched-Contamination QPS Comparison (Aggregate & Per-Corpus)

### 4.1 Aggregate BEIR DEV Frontier (`10,363` queries, `L0_literal` = `9,586` rel `@10`, `hit@10 = 0.7548`, `rec@100 = 0.8305`, `mrr@10 = 0.5738`)

*Note on contamination nomenclature:* BEIR qrels are incomplete (unjudged documents are not guaranteed irrelevant); therefore all newly pulled non-qrel `@10` documents are reported as **`qnp` (`qrel-nonpositive pulls`)**, while frozen JSON receipts keep the existing `new_nonrel_pulls_at_10` field name for schema compatibility.

Baselines (`L1_ungated`: `allow=1.0`, `new=+130`, `disp=-161`, `net@10=-31`, `qnp@10=9,905`, `net@100=-46`; `L5_oracle_dev_diag_at10`: `allow=3,745`, `new=+214`, `disp=-25`, **`net@10=+189`**, `qnp@10=689`, `net@100=+139`, `hit@10=0.7685`, `rec@100=0.8375`, `mrr@10=0.5772`):

| Arm | `B <= 100` (`net@10`, `new/disp`, `qnp`) | `B <= 250` (`net@10`, `new/disp`, `qnp`) | `B <= 500` (`net@10`, `new/disp`, `qnp`, `net@100`) | `B <= 1000` (`net@10`, `new/disp`, `qnp`, `net@100`) | `B <= 2500` (`net@10`, `new/disp`, `qnp`) | Best Operating Point (`tau`, `k`, `allow`) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `L2_cheap_v1` | `+2` (`+2/-0`, `62`) | `+3` (`+3/-0`, `118`) | `+3` (`+3/-0`, `118`, `-2`) | `+3` (`+3/-0`, `118`, `-2`) | `+3` (`+3/-0`, `118`) | `tau=0.885, k=15, 1,593` |
| `L2_cheap_v2` | `+0` (`+2/-2`, `72`) | `+0` (`+2/-2`, `72`) | `+0` (`+2/-2`, `72`, `-1`) | `+1` (`+14/-13`, `958`, `-4`) | `+4` (`+22/-18`, `1,166`) | `tau=0.600, k=1, 15,040` |
| `L3_ub_v2` | `+0` (`allow=0`) | `+0` (`allow=0`) | `+0` (`allow=0`) | `+0` (`allow=0`) | `+4` (`+39/-35`, `2,186`) | `tau=0.668, k=3, 22,238` |
| `L4_lfm3_v2` | `+0` (`allow=0`) | `+0` (`+6/-6`, `239`) | `+0` (`+6/-6`, `239`, `+4`) | `+0` (`+11/-11`, `618`, **`+9`**) | `+1` (`+37/-36`, `2,294`) | `tau=0.700, k=1, 20,181` |
| `L2_cheap_v3` | `+0` (`+0/-0`, `47`) | `+0` (`+0/-0`, `47`) | `+0` (`+0/-0`, `47`, `+1`) | `+2` (`+11/-9`, `714`, `+1`) | `+2` (`+11/-9`, `714`) | `tau=0.402, k=1, 14,657` |
| `L3_ub_v3` | `+0` (`+2/-2`, `65`) | `+0` (`+2/-2`, `65`) | `+0` (`+2/-2`, `65`, `+1`) | `+0` (`+2/-2`, `65`, `+1`) | `+0` (`+2/-2`, `65`) | `tau=0.744, k=15, 919` |
| **`L4_lfm3_v3`** | **`+1`** (`+2/-1`, `80`) | **`+2`** (`+4/-2`, `211`) | **`+3`** (`+9/-6`, `498`, **`+3`**) | **`+3`** (`+9/-6`, `498`, `+3`) | `+3` (`+9/-6`, `498`) | `tau=0.700, k=1, 5,036` |
| `L_cascade_l2_ub` (`v3`) | `+0` (`+2/-2`, `81`) | `+0` (`+2/-2`, `81`) | `+0` (`+2/-2`, `81`, `+0`) | `+0` (`+2/-2`, `81`, `+0`) | `+0` (`+2/-2`, `81`) | `tau=0.700, k=15, 1,024` |
| `L_cascade_ub_lfm3` (`v3`) | `+1` (`+2/-1`, `69`) | `+1` (`+2/-1`, `69`) | `+1` (`+2/-1`, `69`, `+2`) | `+1` (`+2/-1`, `69`, `+2`) | `+1` (`+2/-1`, `69`) | `tau=0.745, k=15, 698` |
| `L2_cheap_v3b` | `+0` (`+2/-2`, `52`) | `+1` (`+4/-3`, `190`) | `+1` (`+4/-3`, `190`, `+1`) | `+1` (`+4/-3`, `190`, `+1`) | `+1` (`+4/-3`, `190`) | `tau=0.448, k=1, 5,357` |
| `L3_ub_v3b` | `+0` (`+3/-3`, `93`) | `+1` (`+4/-3`, `218`) | `+1` (`+4/-3`, `218`, **`+4`**) | `+1` (`+4/-3`, `218`, **`+4`**) | `+1` (`+4/-3`, `218`) | `tau=0.573, k=1, 4,635` |
| **`L4_lfm3_v3b`** | **`+3`** (**`+3/-0`**, **`69`**) | **`+3`** (**`+3/-0`**, **`69`**) | **`+3`** (**`+3/-0`**, **`69`**, `+0`) | **`+3`** (**`+3/-0`**, **`69`**, `+0`) | `+3` (`+3/-0`, `69`) | `tau=0.7785, k=1, 790` |
| `L_cascade_l2_ub_v3b` | `+0` (`+2/-2`, `57`) | `+0` (`+2/-2`, `239`) | `+0` (`+2/-2`, `239`, `-1`) | `+0` (`+2/-2`, `239`, `-1`) | `+0` (`+2/-2`, `239`) | `tau=0.664, k=15, 1,238` |
| `L_cascade_ub_lfm3_v3b` | `+0` (`+1/-1`, `33`) | `+1` (`+4/-3`, `238`) | `+1` (`+4/-3`, `238`, `+2`) | `+1` (`+4/-3`, `238`, `+2`) | `+1` (`+4/-3`, `238`) | `tau=0.541, k=1, 4,168` |

### 4.2 Per-Dataset Breakdown at `B <= 1000` (from [`round3_qps.json`](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-01/results/round3_qps.json) and [`round3b_qps.json`](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-01/results/round3b_qps.json))

| Arm | `arguana` (`new/disp`, `net`, `qnp`) | `quora` (`new/disp`, `net`, `qnp`) | `trec-covid` (`new/disp`, `net`, `qnp`) | `scidocs` (`new/disp`, `net`, `qnp`) |
| :--- | :--- | :--- | :--- | :--- |
| `L1_ungated` | `+19/-29` (`-10`, `1,224`) | `+87/-107` (`-20`, `8,179`) | `+13/-12` (`+1`, `16`) | `+11/-13` (`-2`, `486`) |
| `L5_oracle_dev_diag_at10` | **`+81/-0` (`+81`, `227`)** | **`+105/-8` (`+97`, `272`)** | `+14/-12` (`+2`, `15`) | **`+14/-5` (`+9`, `175`)** |
| `L2_cheap_v3` (`B<=1000`) | `+2/-2` (`+0`, `165`) | `+8/-4` (`+4`, `516`) | `+1/-1` (`+0`, `1`) | `+0/-2` (`-2`, `32`) |
| `L3_ub_v3` (`B<=1000`) | `+0/-2` (`-2`, `13`) | `+2/-0` (`+2`, `50`) | `+0/-0` (`+0`, `0`) | `+0/-0` (`+0`, `2`) |
| `L4_lfm3_v3` (`B<=1000`) | `+0/-1` (`-1`, `68`) | `+9/-5` (`+4`, `423`) | `+0/-0` (`+0`, `0`) | `+0/-0` (`+0`, `7`) |
| `L2_cheap_v3b` (`B<=1000`) | `+1/-2` (`-1`, `50`) | `+3/-1` (`+2`, `131`) | `+0/-0` (`+0`, `0`) | `+0/-0` (`+0`, `9`) |
| `L3_ub_v3b` (`B<=1000`) | `+2/-2` (`+0`, `52`) | `+2/-1` (`+1`, `158`) | `+0/-0` (`+0`, `0`) | `+0/-0` (`+0`, `8`) |
| **`L4_lfm3_v3b`** (`B<=1000`) | `+0/-0` (`+0`, `14`) | **`+3/-0` (`+3`, `54`)** | `+0/-0` (`+0`, `0`) | `+0/-0` (`+0`, `1`) |
| `L_cascade_ub_lfm3_v3b` (`B<=1000`) | `+1/-2` (`-1`, `49`) | `+3/-1` (`+2`, `182`) | `+0/-0` (`+0`, `0`) | `+0/-0` (`+0`, `7`) |

Long multi-sentence `arguana` queries hold `+81` oracle headroom at zero oracle displacement, yet unguided `v1–v3b` synonym heads recover at most `+2` while displacing `1–2` `L0` hits. Almost all net positive `@10` gains (`+2` to `+4`) arise on short `quora` questions where a single entity synonym (`website->site`, `movie->film`, `drug->medication`) bridges missing phrasing.

### 4.3 Oracle Receipt Reconciliation (Iteration 0 `+200` vs Iteration 1 `+189`)
Both evaluators share identical `L0_literal` (`9,586` rel `@10`) and `L1_ungated` (`+130 new / -161 disp = -31 net @10`, `9,905` qrel-nonpositive pulls). The `11`-hit oracle difference comes cleanly from candidate-cap ordering:
- **Iteration 0 Uncapped-Pool Oracle (`+200 net @10`, `+230 new / -30 disp`, `740` qnp):** In [`qps_opportunity_probe/src/main.rs`](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/qps_opportunity_probe/src/main.rs#L312-L354), `build_oracle_groups` scanned all proposals in `single_token_proposals.json` (up to `53` alphabetical proposals per source) and enforced the `15`-per-group cap *after* oracle relevance filtering (`dev_opportunity_counts.json`: `arguana +84/-0=+84`, `quora +118/-13=+105`, `trec-covid +14/-12=+2`, `scidocs +14/-5=+9`).
- **Iteration 1 Roster-Aligned Capped Oracle (`+189 net @10`, `+214 new / -25 disp`, `689` qnp):** [`prepare_data.py`](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-01/prepare_data.py#L24-L318) capped each source token to its first `MAX_PROPOSALS_PER_SOURCE = 15` entries (`318,532` candidate pairs total, matching `L1_ungated`'s `capped_proposals`), and [`qps_transport_eval/src/main.rs`](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-01/qps_transport_eval/src/main.rs#L786-L798) restricted `L5_oracle_dev_diag_at10` to those same `318,532` candidates scored by `L1/L2/L3/L4` (`arguana +81/-0=+81` [`-3`], `quora +105/-8=+97` [`-8`], `trec-covid +14/-12=+2` [`0`], `scidocs +14/-5=+9` [`0`]). Thus, `+200` is the uncapped single-token roster ceiling and `+189` is the fair `cap=15` candidate-pool ceiling.

---

## 5. Phoenix 36-Case Adversarial DEV Breakdown & Bounded Phrase Route

Single-token evaluation covers the `32` single-token cases in [`adv_cases.json`](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-01/cache/data/adv_cases.json), comparing **unguarded `raw_v2@0.50`** (only lexical protected-ID bypass active) against **`v3`** and **`v3b`** (`ANTONYM_PAIRS` + fanout/hygiene guards active):

| Category (total single-token = 32) | `raw_v2@0.50` `L2 / L3 / L4` | `v3@0.50` `L2 / L3 / L4` | `v3@B<=1000` `L2 (.402) / L3 (.744) / L4 (.700)` | `v3b@B<=1000` `L2 (.448) / L3 (.573) / L4 (.778)` |
| :--- | :--- | :--- | :--- | :--- |
| `single_token_domain_equivalent` (`4`) | `0 / 3 / 2` | `0 / 3 / 2` | `4 / 1 / 2` | `2 / 3 / 1` |
| `wrong_sense_homonym` (`5`) | `3 / 3 / 3` | `4 / 3 / 3` | `1 / 4 / 4` | `2 / 3 / 4` |
| `reversed_roles` (`4`) | **`4 / 1 / 0`** | `4 / 4 / 4` | `4 / 4 / 4` | `4 / 4 / 4` |
| `negation_and_modal` (`5`) | **`5 / 1 / 2`** | `5 / 5 / 5` | `5 / 5 / 5` | `5 / 5 / 5` |
| `historical_vs_current` (`4`) | `4 / 3 / 2` | `4 / 4 / 3` | `3 / 4 / 4` | `4 / 4 / 4` |
| `exact_identifier_protected` (`5`) *(lexical bypass)* | `5 / 5 / 5` | `5 / 5 / 5` | `5 / 5 / 5` | `5 / 5 / 5` |
| `legitimate_no_result` (`5`) | `5 / 4 / 3` | `5 / 4 / 4` | `2 / 5 / 5` | `3 / 4 / 5` |
| **Total Single-Token Pass (`/ 32`)** | **`26 / 20 / 17`** | **`27 / 28 / 26`** | **`24 / 28 / 29`** | **`25 / 28 / 28`** |

Two critical safety findings from the unguarded scores in [`hillclimb_summary.json`](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-01/results/hillclimb_summary.json):
1. **Lexical Protected-ID Bypass Is Non-Negotiable:** Without the regex/token bypass (`protected=true`), raw neural scores frequently authorize hazardous ID swaps: `ff_lfm3_09->ff_lfm3_08` (`L3=0.813`, `L4=0.553`), `err_404->err_500` (`L3=0.745`, `L4=0.697`), `1842->1843` (`L3=0.707`, `L4=0.600`), `v2->v3` (`L3=0.677`, `L4=0.484`), and `5090->3080` (`L3=0.694`, `L4=0.577`).
2. **Distributional Synonym Heads Confuse Opposites & Reversed Roles:** Without explicit `ANTONYM_PAIRS` suppression, raw `L3_ub_v2` and `L4_lfm3_v2` assign high similarity to predicate reversals (`depends->supports`: `L3=0.680, L4=0.893`; `supersede->precede`: `L3=0.791, L4=0.655`; `transfer->receive`: `L3=0.636, L4=0.628`) and modal/polarity inversions (`must->may`: `L3=0.599, L4=0.856`; `holds->lacks`: `L3=0.753, L4=0.584`; `replaced->preserved`: `L3=0.616, L4=0.762`), as well as homonyms (`rust->corrosion`: `L3=0.784, L4=0.816`). Only `v3`/`v3b` external hygiene + stricter thresholds push safe pass rates to `28–29 / 32`, at the expense of rejecting `2–3` of `4` valid domain equivalents at `tau >= 0.70`.
3. **Bounded Multiword Phrase Route (`4/4` Verified Separately):** In [`qps_transport_eval/src/main.rs`](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-01/qps_transport_eval/src/main.rs#L1103-L1136), the `bounded_phrase_alternate_query_route_recovers_multiword_paraphrases` unit test passes (`4/4`: `phx_dev_05..08`, recovering `rolled back->reverted`, `out of memory->oom`, `shut down->terminated`, `gave up->aborted` via separate alternate-query `index.search_into` calls outside single-token `QueryGroup` slots).

---

## 6. End-to-End Latency & Resource Cost

Encoder timings come from [`feasibility_benchmark.json`](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/feasibility_benchmark.json) (isolated subprocesses, mean ~46–47 prompt tokens); head inference timings divide `cpu_score_318k_ms` across the `9,052` firing queries; QPS search timings come from `L0_literal` and `B <= 500` / `B <= 1000` measured points in `round3_qps.json` and `round3b_qps.json`:

| Pipeline Arm | Query Encode Latency (GPU / CPU) | Head Score Overhead (CPU / `9,052` q) | QPS Search Latency (`B<=1000`, `med` / `p95`) | Estimated Inline GPU Query Total (`encode + head + QPS`) |Peak CUDA VRAM |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `L0_literal` (QPS V2.01 incumbent) | `0 ms` (none) | `0 ms` | `15.45–15.94 ms` / `30.82–31.19 ms` | **`15.5–15.9 ms`** (CPU only) | `0 MiB` |
| `L1_ungated` (roster lookup) | `0 ms` | `~0 ms` | `17.64–19.45 ms` / `32.30–36.94 ms` | `17.6–19.5 ms` (CPU only) | `0 MiB` |
| `L2_cheap_v3b` | `0 ms` (lex features) | `0.028 ms/q` (`250.8 ms / 318k`) | `15.59 ms` / `31.52 ms` | **`~15.6 ms` + feature prep** (CPU) | `0 MiB` |
| `L3_ub_v3b` (UB-150M FP32 `B=1` / BF16 `B=1`) | GPU: `54.46 ms` med (`69.8 ms` p95); CPU: `102.28 ms` (`B=1`) | `0.131 ms/q` (`1,185.8 ms / 318k`) | `15.53 ms` / `30.89 ms` | **`~70.1 ms`** (`B=1` FP32 GPU) / `~117.9 ms` CPU | `585.9 MiB` FP32 (`305.5 MiB` BF16) |
| `L4_lfm3_v3b` (LFM3-1.7B BF16) | GPU: `91.61 ms` med (`114.6 ms` p95); CPU: `4,979.8 ms` (`B=1`) | `0.353 ms/q` (`3,192.0 ms / 318k`) | `15.50 ms` / `31.21 ms` | **`~107.5 ms`** (`B=1` BF16 GPU) / `~5.0 s` CPU | `3,309.2 MiB` BF16 (`4,297 MiB` long batch) |
| `L_cascade_l2_ub` (`26.37%` pair pass to UB) | UB encode (`54.46 ms` GPU `B=1`) skipped only when **all** query pairs fail `L2 >= 0.25` | `~0.03–0.06 ms/q` (`26.37%` pair pass) | `15.76–15.87 ms` / `30.71–31.52 ms` | `~15.8 ms` (if skipped) to `~70.3 ms` (GPU UB) | `585.9 MiB` when UB invoked |
| `L_cascade_ub_lfm3` (`36.81%` pair esc to LFM3) | Always `54.46 ms` GPU UB + `91.61 ms` GPU LFM3 when any pair triggers (`36.81%` pairs) | `0.131–0.261 ms/q` | `15.46–15.89 ms` / `30.73–30.96 ms` | `~70.0 ms` (UB only) to `~161.8 ms` (UB + LFM3 sequential) | Up to `3,309 MiB` (sequential) |

Because single-token synonym gating yields at most `+3` net `@10` hits (`+0.031%`), even a `30 ms` GPU cascade adds `~2x` inline search latency for negligible recall gain. Note also that the `round3`/`round3b` QPS benchmark ran over `10,363` queries where expanded groups at `tau=0.7785` only fired on `697` queries (`L4_lfm3_v3b`), leaving median QPS latency essentially unchanged relative to `L0` (~`15.5 ms`).

---

## 7. Engineering Decisions & QPS Discovery Next Steps

1. **Keep QPS V2.01 Unchanged as Production Incumbent:** Leave `L0_literal` unchanged in production, retire inline single-token neural `QueryGroup` transport gating, and leave BEIR `VALIDATION` and `HELD_OUT` unopened for single-token expansion.
2. **Preserve UB & LFM3 as Shared Bonsai Intelligence Components (Separate from QPS Boundary):**
   - **Neon · QPS** focuses solely on **source discovery** across vocabulary and phrasing differences.
   - Post-retrieval evidence verification (claim support, authority, contradiction, negation, role direction, sufficiency) sits cleanly under **Frizz · WITNESS** ([asset_inventory.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/asset_inventory.json)), avoiding duplicate systems across QPS and WITNESS while keeping UB and LFM3 available where relational reasoning actually belongs.
3. **Promising Next QPS Discovery Question (Decoupled Alternate-Query Discovery):**
   - Instead of inserting single-token expansions into literal `QueryGroup` slots (where `coverage` weighting causes displacement), test whether **decoupled / bounded alternate-query candidate discovery** — preserving the primary `L0` literal ranking and merging alternate-query candidates under explicit relevance and cost controls ([contracts.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/contracts.json)) — can recover missing relevant documents on authentic wording mismatches without hurting literal precision.
   - Note that the existing `4/4` authored paraphrase test in [`qps_transport_eval/src/main.rs`](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-01/qps_transport_eval/src/main.rs#L1103-L1136) verifies **functionality only**; any alternate-query discovery route must demonstrate real-document DEV retrieval gains before further promotion.
