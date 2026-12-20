# GEN-01 · Frozen QPS V2.01 Mathematical Operator Map (`DESIGN_ONLY`)

**Document ID:** `GEN-01-OPERATOR-MAP-V01`  
**Status:** `DESIGN_ONLY` (`execution_authorized: false`)  
**Substrate Reference:** Canonical `phoenix-lexical-qps` V2.01 (`git HEAD 4daf48d04c9930255f2df05139f97343cc0c0f04`)  
**Calibrated Baseline Binding:** `research:genesis-gen-00-tier1-calibration-v02` (`art_fc344156029acc49`, `sha256=f93a1e75dc2850fd398cc4b2158d1951527fb234fe2d88658f6242473eadd543`)

---

## 1. Tokenizer & Query Representation Boundaries (Prerequisite Input Layer)

Before any scoring operator runs, [`tokenize.rs:17-48`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/tokenize.rs#L17-L48) converts UTF-8 text into a deterministic positional stream `(token, position, segment)`:
- **Character acceptance rule:** `ch.is_alphanumeric() || ch == '_'` (`tokenize.rs:24`), lowercased via `ch.to_lowercase()`. Thus `snake_case` stays one atomic token, while `-` (`kebab-case`) splits and `CamelCase` stays fused lowercased (`camelCase -> camelcase`).
- **Segment counter:** `segment` increments on `.`, `!`, `?`, `\n`, `\r` (`tokenize.rs:30-32`).
- **Query group cap:** Queries emit non-deduplicated literal single-expansion groups up to `QpsConfig::default().maximum_query_groups = 32` (`types.rs:89`; `index.rs` rejects `0` as `EmptyQuery` and `> 32` as `QueryTooLarge`).

Thus the full permitted representation exposed inside frozen V2.01 is:
$$\Phi_{\text{QPS}}(d) = \{(f, w, p, s)\}, \qquad \text{Bag}(\Phi_{\text{QPS}}(d)) = \text{multiset}(\{(f, w)\})$$

---

## 2. Exact Operator-by-Operator Audit

### OP-01 · Exact-Field Contribution & BM25F Per-Term Document Impact
- **Mathematical definition:**
  For term $t$ in document $d$ and field $f \in \{0, \dots, F-1\}$ with config `(weight w_f, length_normalization b_f, exact_match_bonus)`:
  $$\text{norm}_f(d) = \max\!\left(0.01,\; 1 - b_f + b_f \frac{|d_f|}{\bar{L}_f}\right), \qquad \widetilde{\text{tf}}_f(t, d) = \frac{w_f \cdot \text{tf}_f(t, d)}{\text{norm}_f(d)}$$
  $$\widetilde{\text{tf}}(t, d) = \sum_{f=0}^{F-1} \widetilde{\text{tf}}_f(t, d), \qquad \text{IDF}(t) = \ln\!\left(1 + \frac{N - \text{df}(t) + 0.5}{\text{df}(t) + 0.5}\right)$$
  $$\text{Impact}(t, d) = \text{IDF}(t) \cdot \frac{(k_1 + 1)\,\widetilde{\text{tf}}(t, d)}{k_1 + \widetilde{\text{tf}}(t, d)}$$
  *(Defaults: $k_1 = 1.2$; Atlas multi-field: `title w=2.0, b=0.75`, `body w=1.0, b=0.75, exact_match_bonus=0.0`.)*
- **Source & Provenance:** [`builder.rs:181-206`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/builder.rs#L181-L206), IDF at [`builder.rs:312-316`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/builder.rs#L312-L316). Recovered July 31 foundation matches standard Robertson BM25F saturating field-weighted TF across fields.
- **Input information:** Document field token counts $|d_f|$, corpus average field lengths $\bar{L}_f$, term counts $\text{tf}_f(t, d)$, document frequency $\text{df}(t)$, $N$.
- **Output range & normalization:** $\text{Impact}(t, d) \in [0, \text{IDF}(t)(k_1+1))$; bounded and monotone in $\widetilde{\text{tf}}(t, d)$. Zero length normalization across fields if $b_f = 0$.
- **Complexity:** $O(\text{postings\_len}(t))$ at index build; $O(1)$ lookup per posting row during search.
- **Stage placement:** Index construction (`QpsBuilder::build`), consumed at Stage 1 (`Accumulation`).
- **Invariances & sensitivities:** Invariant to within-field token order/positions; sensitive to cross-field placement ($w_f$) and per-field length ratios $|d_f|/\bar{L}_f$.
- **Interactions & empirical discrepancy:** When $w_{\text{title}} = 2.0$ and $b_{\text{title}} = 0.75$, short titles preserve witness relevance in `G5_BOILERPLATE_LENGTH_SHIFT` (`16/16` vs `0/16` for `BM25_SINGLE_FIELD`), **but** when long flood distractors echo rare tokens in short titles (`G5_FEASIBLE_FLOOD_PRESSURE`), the `2.0x` title term bypasses whole-document length damping (`0/24` under BM25F vs `24/24` under `BM25_SINGLE_FIELD`).

---

### OP-02 · Concept-Group Maximum Pooling
- **Mathematical definition:**
  For query group $g \in \{0, \dots, G-1\}$ with candidate term expansions $e \in E_g$ (`quality` $q_e \in (0, 1]$; literal single-term queries have $|E_g|=1, q_e=1.0$):
  $$G_g(d) = \max_{e \in E_g} \; q_e \cdot \text{Impact}(e, d)$$
  with winning expansion $e^*(g, d) = \arg\max_{e \in E_g} q_e \cdot \text{Impact}(e, d)$ and winning quality $q^*_g(d) = q_{e^*(g, d)}$ (or $0$ if un-hit).
- **Source & Provenance:** Multi-expansion path in [`index.rs:1671-1692`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs#L1671-L1692) & [`score_expansion` (`index.rs:2921-2949`)](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs#L2921-L2949); literal fast path in [`score_exact_group` (`index.rs:2550-2570`)](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs#L2550-L2570). Matches Owner's recovered concept-group max-pooling operator directly.
- **Input information:** Per-document impacts of terms within group $E_g$ and scalar $q_e$.
- **Output range & normalization:** Non-negative $G_g(d) \ge 0$, single winner per `(document, group)` recorded in `scratch.choices`.
- **Complexity:** $O(\sum_{e \in E_g} \text{df}(e))$ accumulation. Notice literal groups bypass max-pooling overhead entirely; multi-expansion groups maintain a per-group stamp array (`document_stamp` / `group_stamp`).
- **Stage placement:** Stage 1 (`Accumulation`).
- **Invariances & sensitivities:** Invariant to duplicate synonyms within the same concept group (prevents expansion-fanout double-counting). Strictly **document-local**: if group $g_1$ is satisfied by $d_1$ and $g_2$ by $d_2$, document-local pooling never rewards $\{d_1, d_2\}$ jointly.

---

### OP-03 · Lexical Evidence Accumulation
- **Mathematical definition:**
  $$L(d, q) = \sum_{g=0}^{G-1} G_g(d)$$
  (Matches `BM25F_FULL` independently to `0.00` max absolute float discrepancy across `49,305` GEN-00 v02 hits.)
- **Source & Provenance:** [`index.rs:1688`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs#L1688) and [`index.rs:2563`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs#L2563).
- **Input information:** Sum of per-group pooled scores over $d$.
- **Output range & normalization:** $L(d, q) \in [0, \infty)$, linear sum across groups.
- **Complexity:** $O(1)$ addition per touched `(document, group)`.
- **Stage placement:** Stage 1 (`Accumulation`), evaluated identically across classic, sparse, and block-max WAND paths.
- **Invariances & sensitivities:** Pure bag-of-groups sum (linear in repeated query tokens if un-deduplicated). Cannot distinguish multi-passage dispersion from missing-half partial echoes with duplicated high-IDF terms (`G3` / `G5`).

---

### OP-04 · Query-Group Coverage
- **Mathematical definition:**
  $$C(d, q) = \frac{1}{G} \sum_{g : e^*(g, d) \text{ matched}} q^*_g(d)$$
  *(For literal queries where $q_e = 1.0$, $C(d, q) = |\text{matched\_groups}(d)| / G$.)*
- **Source & Provenance:** [`index.rs:1717`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs#L1717), accumulated via `coverage_weight[index]`. Notice the denominator `total_weight = group_count as f32` ([`index.rs:1604`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs#L1604)) counts **ALL** raw admitted query groups, including OOV tokens with empty postings.
- **Input information:** Per-document winning group qualities and total query group count $G$.
- **Output range & normalization:** $C(d, q) \in [0, 1]$.
- **Complexity:** $O(1)$ division per touched document.
- **Stage placement:** End of Stage 1 (`Accumulation`), pre-selection gate.
- **Interactions & empirical discrepancy:** Document-local denominator $G$ includes OOV/compound-split tokens (`G3` `CtrlRoute0N0` -> lowers max achievable coverage on valid partial passages) and unmentioned complementary halves (`G3` `0.4` vs stale `0.8`).

---

### OP-05 · Coverage Exponent & Admission Floor
- **Mathematical definition:**
  $$\text{CandidateScore}(d, q) = \begin{cases} L(d, q) \cdot C(d, q)^p & \text{if } C(d, q) \ge c_{\text{floor}} \\ 0 & \text{otherwise} \end{cases}$$
  *(Frozen defaults: $c_{\text{floor}} = 0.20$, $p = 2.0$; implemented in [`coverage_factor` (`index.rs:194-204`)](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs#L194-L204) and [`index.rs:1718-1724`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs#L1718-L1724).)*
- **Source & Provenance:** [`index.rs:194-204`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs#L194-L204), [`types.rs:78-79`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/types.rs#L78-L79).
- **Stage placement:** Candidate scoring & hard admission filter between Stage 1 (`Accumulation`) and Stage 2 (`Candidate Selection`: sparse heap or dense SIMD `select_nth_unstable_by` keeping top $K_{\text{pool}} \le 256$, [`bounded_candidate_limit` (`index.rs:216-237`)](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs#L216-L237)).
- **Original intent vs empirical reality:** Intended to suppress single-term distractions (validated cleanly on `G5_BOILERPLATE_LENGTH`, where `10264` at $C=1.0$ outscores `0.25`-coverage foils by `16x` via $0.25^2 = 0.0625$). However, on `G3` (`40/40` queries), $C(d,q)^2$ penalizes complementary sub-passages ($0.4^2 = 0.16$) relative to partial stale drafts ($0.8^2 = 0.64$) **inside** `bounded_candidate_limit -> top_k`, causing `40/40` witness sets to die between `internal_pool` (`256`) and `returned_menu` (`24`) with **zero** `c_floor` deaths (`0/416`)!

---

### OP-06 · Positional Proximity (`proximity`)
- **Mathematical definition (per field $f$ containing $\ge 1$ matched group):**
  Let $M_f$ be distinct matched groups occurring in field $f$, $M_{\text{doc}}$ total distinct groups matched anywhere in $d$, $\text{fcov}_f = |M_f| / \max(1, M_{\text{doc}})$, and $\text{span}_{\min}(f)$ be the shortest token window `[left..right]` in $f$ covering all groups in $M_f$ (`1` if $|M_f| \le 1$). With `proximity_decay = 12.0`:
  $$\text{excess}_f = \max(0,\; \text{span}_{\min}(f) - |M_f|), \qquad \text{prox}_f = \frac{\text{fcov}_f}{1 + \text{excess}_f / \max(1,\; \text{proximity\_decay})}$$
- **Source & Provenance:** [`score.rs:111-137`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/score.rs#L111-L137), sliding-window [`minimum_covering_span` (`score.rs:186-219`)](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/score.rs#L186-L219). Notice the July 31 recovered skeleton omitted exact sub-equations for coherence; this is the exact implemented formula.
- **Output range:** $[0, 1]$; maximum when all doc-matched groups appear tightly adjacent inside a single field. **Symmetric (order-invariant)** under token swaps inside the same span.
- **Complexity:** $O(|P_f|)$ sliding window per field of each candidate entering Stage 3 (`Coherence`).
- **Role in GEN-00 v02:** Explains `G5_FEASIBLE_FLOOD_PRESSURE` ranking gains over `BM25F` when witnesses group query terms closer than scattered decoys, while staying strictly invariant across `true_bag_identical` role reversals (same window span!).

---

### OP-07 · Query-Order Coherence (`order`)
- **Mathematical definition (per field $f$):**
  Greedy single-pass monotonic subsequence over query groups $g = 0, \dots, G-1$ restricted to groups present in $d$:
  Start `cursor = 0`. For each matched group $g$ in ascending query order, advance `cursor` past the first occurrence of $g$ in field $f$ at index $\ge \text{cursor}$ and increment `ordered`.
  $$\text{order}_f = \begin{cases} 1.0 \cdot \text{fcov}_f & \text{if } M_{\text{doc}} \le 1 \\ \frac{\text{ordered}}{M_{\text{doc}}} \cdot \text{fcov}_f & \text{otherwise} \end{cases}$$
- **Source & Provenance:** [`score.rs:138-144`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/score.rs#L138-L144), [`score.rs:253-273`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/score.rs#L253-L273), optimized posting path at [`index.rs:3253-3275`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs#L3253-L3275). Frozen weight: $w_{\text{order}} = 0.15$.
- **Stage placement:** Stage 3 (`Coherence`) on top-$K_{\text{pool}}$ candidates only.
- **Empirical Behavior (Dual Role!):**
  1. **Sole tie-breaker resolving 32/40 `true_bag_identical` minimal pairs** (`adj_ctrl`, `nonadj_mod`, `clause_cond`, `negscope`): exact trace confirms `lex`, `cov`, `prox`, `phrase`, and `segment` are bit-identical between witness and foil (`49.8617` vs `47.5202` on `nonadj_mod`), and `order_f = 1.0` vs `0.5` separates them cleanly!
  2. **Root mechanism of all `8/8` passive-voice ranking inversions:** Because `ordered_fraction` checks literal left-to-right SVO query sequence (`agent_a approved target_b`), passive witness (`target_b is approved by agent_a`) scores `order = 0.5` (`49.3497`) while passive foil (`agent_a is approved by target_b`) scores `order = 1.0` (**`51.7299`**), inverting rank (`MRR = 0.50`, `nDCG@10 = 0.6309`). **Important non-trivial caveat:** Zeroing $w_{\text{order}}$ would NOT fix passive voice — it would collapse `32/40` sensitivity to a `0/40` tie!

---

### OP-08 · Exact Phrase Coherence (`phrase`)
- **Mathematical definition (per field $f$):**
  $$\text{phrase}_f = \begin{cases} 1.0 & \text{if } M_{\text{doc}} = G \text{ and } \exists p_0 : \forall g \in \{0..G-1\},\; (p_0 + g) \text{ matches group } g \text{ in field } f \\ 0.0 & \text{otherwise} \end{cases}$$
- **Source & Provenance:** [`score.rs:145-151`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/score.rs#L145-L151), [`exact_phrase` (`score.rs:275-300`)](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/score.rs#L275-L300). Frozen weight: $w_{\text{phrase}} = 0.30$.
- **Output range:** Binary $\{0.0, 1.0\}$; brittle to ANY single intervening word or punctuation interruption across query terms. Notice in `G6_IMPLICIT_CURRENT_VS_DRAFTS` (`fam_v2_g6_imp_tx_0_q0`), superseded draft text `"quorum retry delay interval"` matches exact phrase (`phrase=1.0, mult=2.0 -> 58.0082`), whereas the adopted policy `"sets quorum retry delay interval"` ALSO got `mult=1.6731` vs `2.0` (`"policy_imp_tx_0_0 sets"` broke adjacency between token `0` and token `1`!), inadvertently boosting stale drafts **ahead** of the adopted specification (`MRR@10 = 0.33, nDCG@10 = 0.50`)!

---

### OP-09 · Segment Concentration (`segment`)
- **Mathematical definition (per field $f$):**
  Partition field $f$'s matched positions by `segment` ID (`tokenize.rs:30-32`):
  $$\text{segment}_f = \frac{\max_{s} \; |\{\text{matched groups in segment } s\}|}{\max(1, M_{\text{doc}})}$$
- **Source & Provenance:** [`score.rs:152-156`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/score.rs#L152-L156), [`segment_concentration` (`score.rs:303-316`)](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/score.rs#L303-L316). Frozen weight: $w_{\text{segment}} = 0.20$.
- **Interactions:** Operates *jointly* with `prox/order/phrase/exact_field` via **best-single-field pooling** (`index.rs:3175-3217`):
  $$\text{Coh}(d, q) = \max_{f : |P_f| > 0} \Big( 0.35\,\text{prox}_f + 0.15\,\text{order}_f + 0.30\,\text{phrase}_f + 0.20\,\text{segment}_f + \text{exact\_field}_f \Big)$$
  $$\text{FinalScore}_{\text{V2.01}}(d, q) = L(d, q)\, C(d, q)^p \, (1 + \text{Coh}(d, q))$$
- **Exact-Field Bonus (`exact_field`):** `score.rs:157-158` sets `exact_field = field.exact_match_bonus` iff `field_len == group_count && exact_phrase == true`. Inactive (`0.0`) under GEN-00 default `FieldConfig`.

---

## 3. Reconciliation Summary: Original Mathematical Sketch vs. Actual Source
1. **Verified Exact Match:** `QpsIndex::lexical_score` matches Owner's July 31 max-pooled concept-group + BM25F + $C(d,q)^p$ floor/exponent skeleton (`0.00` diff vs `BM25F_FULL` across `49,305` hits).
2. **Exact Source Clarifications Beyond July 31 Summary:**
   - Positional coherence (`prox`, `order`, `phrase`, `segment`, `exact_field`) is NOT summed across fields; it takes the **maximum field total** across fields ([`index.rs:3214-3217`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs#L3214-L3217)) and multiplies candidate score by $(1 + \text{Coh}) \in [1, 2]$.
   - `CandidatePoolLimit` (`256` cap for $G \ge 2$ at depth $k \ge 16$; `max(k, 4k)` cap up to `256` for $G = 1$) bounds which documents ever open positional payloads, unless exhaustive diagnostic mode runs (`search_exhaustive_into`).
   - Greedy left-to-right monotonic subsequence in `ordered_fraction` is *positionally asymmetric* and conflates active syntactic agent-patient direction with passive constructions.
