# KAMMI FRONTIER · Package 02 Consolidated Closeout & Convergence Memo

**Directive:** Package 02 — Stage B3 (`FOB-01`) + `PHOENIX-INGEST-01`  
**Disposition:** `PACKAGE_02_DEV_WORKSTREAMS_COMPLETE_NO_PROMOTION`  
**B2 Reference Status:** Preserved immutable (`gen-0002-b2-binary`, `127.0.0.1:4196` gateway live with `HYBRID_RUNTIME_DISABLED`)  
**H1 Confirmatory Status:** `ON_HOLD_UNCONSUMED_72_QUERY_PACKET` (Zero confirmatory queries consumed)

---

## 1. Executive Summary Across Both Independent Workstreams

### Track B3 · Retrieval Intelligence (`AST` Baseline Held Constant)
- **B3.1 Revision Identity Repair (`gen-0003-b3-revfix`):** Eliminated all `8` audited cross-directory basename collisions (`0` accidental cross-dir merges), recovered and ordered the `Day 07` early/late pair (`2609261002 < 2609261004`), preserved all `9` dotted-version families, fixed the `horizon-1-reviewer-handoff` date+version ordering inversion (`2611121002 < 2611122002 < 2611123002`), and achieved **`1.0000` precision / `1.0000` recall** across audited clusters.
- **B3.2 Mode-Conditioned Retrieval:** **`R2a_rev_aware_acquisition`** (pre-RRF channel-level `top-48` mode conditioning) outperformed both `R0_b2_baseline` and `R2_rev_aware_fusion` (`nDCG@10`: `0.5062 -> 0.5468`; complete `1,500`-token delivery: `0.375 -> 0.500`; stale rate halved: `0.125 -> 0.0625`), reaching **`nDCG@10 = 0.7539`, `1.000` delivery (`4/4`), and `0` stale hits** on `implicit_current_state`.
- **B3.3 & B3.4 Attribution & Bounded Sufficiency:** `R3`/`R4` witness-aware packing showed mixed overall delta (`0.375 -> 0.3125` delivery due to diversity eviction, though `0.0 -> 1.0` on `sufficiency_and_defeater`); `R5` clause+entity+bidirectional NLI achieved **`false_sufficiency_rate = 0.000`** (`0/4`) and **`defeater_recall = 1.000`**, while conservative gating + `0/4` `multi_hop_obligation` budget fit produced `false_abstention_rate = 0.375`.

### Track I · `PHOENIX-INGEST-01` (B3 Features Held Constant, Real ONNX Ablation)
- **`I1_dynamic_chunker` (`phoenix-chunker` `500/100`):** Doubled `qps_l0` complete `1,500`-token witness delivery (`0.250 -> 0.625`) and lifted 3-way RRF (`0.375 -> 0.438` delivery, `0.4542 -> 0.5792` MRR@10), proving smaller spans substantially relieve the `1,500`-token packing bottleneck seen in B3. However, blind `500/100` windows broke boundaries (`1.000 -> 0.448–0.579` intact@85%), dropped standalone Gemma/Jina discovery (`0.438 -> 0.250`), and introduced `20.6–33.8` wasted duplicate tokens/query.
- **`I2`/`I3` Dynamic NER (`GlinerBiModel` ONNX):** Extracted `873` mentions (`364` unique entities across `402` docs). Inline `[NER: ...]` string concatenation gave slight NLI gap gain (`+0.2050 -> +0.2097` on `I2`), but was neutral-to-negative for dense retrieval.
- **`I4` & `CF-03` Bridge:** Verified legacy `CF-03` disconnection (`0` entities/edges) and bridged Stage 2 `PhoenixNerEngine` -> `phoenix-alex` -> `phoenix-graph-rebuild` into **`363` nodes and `157` candidate edges** (`9,215` lens chunks); within-doc co-occurrence re-scoring on already-retrieved pools gave `0` delta vs `I3` (`0.5680` MRR).

---

## 2. Package 03 Convergence Recommendation (Before Consuming H1)

Neither B3-alone nor blind `500/100` dynamic chunking alone resolves multi-hop delivery cleanly. Before authorizing H1 confirmation:

1. **Structure-Respecting Compact Sub-Chunking (`AST + Sentence-Bounded Split`):** Apply `phoenix-chunker` **strictly inside Markdown AST section boundaries** (no cross-heading slices, minimal overlap) targeting ~`95–120` tokens with parent heading prepended (`[heading_path]`), preserving `I0`'s heading coherence & `Gemma` dense accuracy while capturing `I1`'s `0.625` lexical delivery & `0.579` RRF MRR gain.
2. **Adopt `R2a` Pre-RRF Mode-Conditioned Acquisition:** Promote `R2a_rev_aware_acquisition` + `gen-0003-b3-revfix` directory-scoped revision families cleanly.
3. **Byte-Range De-Duplication + Less Aggressive Packing Diversity:** Deduplicate overlapping source byte ranges before `1,500`-token packing (`DupTok -> 0`) and replace `0.45` hard doc-diversity override with uncovered-clause + minimal-redundancy gain so same-doc sibling witnesses are preserved.
4. **Structured Query-Time `phoenix-alex` / `CF-03` Entity Bridge:** Keep `GlinerBiModel` entities out of dense chunk strings and use the bridged `364`-entity `phoenix-alex` lexicon for **cross-document `WILD-02` candidate expansion** (`entity -> linked docs`) rather than post-pool score nudging.
5. **Re-calibrate `R5` Clause Threshold Over Fixed Packing:** Re-check `R5` abstention/entailment calibration once structure-respecting sub-chunks raise `multi_hop_obligation` `1,500`-token delivery above `0.000`.

---

## 3. Deliverable Inventory

- B3 Report: [`FOB_01_B3_ENGINEERING_REPORT.md`](file:///C:/code%20land/clean-rust/docs/fob-01/FOB_01_B3_ENGINEERING_REPORT.md)
- B3 Attribution Receipt: [`FOB_01_B3_ATTRIBUTION_RECEIPT.json`](file:///C:/code%20land/clean-rust/docs/fob-01/FOB_01_B3_ATTRIBUTION_RECEIPT.json)
- B3 Per-Query Comparisons: [`FOB_01_B3_PER_QUERY_COMPARISONS.json`](file:///C:/code%20land/clean-rust/docs/fob-01/FOB_01_B3_PER_QUERY_COMPARISONS.json)
- B3 Execution Receipt: [`FOB_01_B3_EXECUTION_RECEIPT.json`](file:///C:/code%20land/clean-rust/docs/fob-01/FOB_01_B3_EXECUTION_RECEIPT.json)
- `PHOENIX-INGEST-01` Report: [`PHOENIX_INGEST_01_REPORT.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-ingest-01/reports/PHOENIX_INGEST_01_REPORT.md)
- `PHOENIX-INGEST-01` Receipt: [`PHOENIX_INGEST_01_RECEIPT.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-ingest-01/reports/PHOENIX_INGEST_01_RECEIPT.json)
