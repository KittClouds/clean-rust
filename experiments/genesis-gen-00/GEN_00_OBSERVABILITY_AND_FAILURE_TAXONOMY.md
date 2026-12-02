# GEN-00 · Observability & Failure Taxonomy Contract (DESIGN ONLY)

**Contract ID:** `GEN-00-OBS-FAILURE-TAXONOMY-V01`  
**Status:** `DESIGN_ONLY`  
**Baseline Substrate:** `phoenix-lexical-qps` V2.01 (`tokenize.rs` + `QpsConfig::default()`)

---

## 1. Mechanism Intervention Classes (For Future Post-00 Flights Only)

To prevent misattributing representation limits as scoring bugs (or vice versa), `GENESIS-GEN` classifies candidate mechanism modifications into three strict levels (all **inactive** in GEN-00):

| Level | Scope of Mechanism Change | Examples (Post-GEN-00 Candidate Pool) | Resource / Safety Regime |
| :--- | :--- | :--- | :--- |
| **`L0`** | **Scoring geometry over existing representations** | Tuning `coverage_floor`, `coverage_exponent`, `k1`, field `weight`/`b`, `prox/order/phrase/segment` weights, tie-breaking, or witness-budget-aware knapsack packing over existing `RankEvidenceV3` / `SearchHit` fields | Sub-millisecond CPU; zero index schema change |
| **`L1`** | **Deterministic lexical representation changes** | Hyphen/compound/camelCase splitting, deterministic inflection canonicalization, field boundary encoding, negation-marker compound tokens inside `tokenize.rs` / `builder.rs` | Deterministic CPU index build; alters observable token stream |
| **`L2`** | **Explicit structural computation** | Deterministic predicate role/direction binding, negation-scope tags, temporal validity window filtering (`from_ms / to_ms`), multi-passage complementary set coverage | Bounded structural compute; must pass `C_spec` accounting & resource ceilings |

---

## 2. Formal Observability Decomposition Under Frozen QPS V2.01 (`R1`)

Observability MUST be decomposed into **five distinct properties** rather than conflated. Relative to frozen `phoenix-lexical-qps` V2.01 (`src/tokenize.rs` and `src/builder.rs`):

- Let $\tau_{\text{adm}}(q)$ be the ordered sequence of **non-deduplicated raw tokens** emitted by `tokenize_into(q)` up to `maximum_query_groups = 32` (`index.rs:1225-1226` rejects `len > 32` as `QpsError::QueryTooLarge` and `len == 0` as `QpsError::EmptyQuery`).
- Let $\Phi_{\text{QPS}}(d) = \{(f, w, p, s)\}$ be the **full permitted positional QPS representation** of document/passage $d$: field $f$, lowercase alphanumeric-plus-underscore token $w$, token position $p$, and sentence/newline segment $s$.
- Let $\text{Bag}(\Phi_{\text{QPS}}(d))$ be the unordered multiset projection discarding `(p, s)`.

The five observability & failure-diagnostic flags recorded per `(query, arm)` are strictly separated:

1. **Corpus Existence vs. Corpus Budget Feasibility (Complete Alternative Semantics):**
   - `InCorpus(q)`: There exists **at least one complete alternative witness set** $W \in \mathcal{A}(q)$ whose every constituent `(passage_id, span, requires_attachment)` exists intact inside the authorized corpus snapshot $D_{\text{auth}}$.
   - `CorpusOracleFit(q)`: There exists **at least one complete alternative witness set** $W \in \mathcal{A}(q)$ in $D_{\text{auth}}$ whose joint deduplicated item count $\le \text{item\_budget}$ AND joint UTF-8 text + required attachment bytes $\le \text{byte\_budget}$ *(separated from `MenuOracleFit(q)` which checks existence only inside `returned_menu`)*.
2. **Lexical Obligation Coverage (`LexObs(q)`):**
   $\text{LexObs}(q) = \text{true}$ iff there exists **at least one** $W \in \mathcal{A}(q)$ such that every required semantic obligation of $W$ shares at least one exact lowercase `tokenize.rs` token with $\tau_{\text{adm}}(q)$ inside its required span(s). Recorded independently of whether $W$ is budget-feasible or free of collisions.
3. **Bag-of-Tokens Collision (`BagCollision`):**
   There exists an annotated foil $F$ with $\text{Bag}(\Phi_{\text{QPS}}(W)) = \text{Bag}(\Phi_{\text{QPS}}(F))$ (identical token multiset & field frequencies). **`BagCollision == true` does NOT prove positional representational impossibility** when `(p, s)` order differs!
4. **Full Permitted-Representation Collision (`FullRepCollision`):**
   There exists an annotated foil $F$ that is **identical under the full positional QPS representation**: $\Phi_{\text{QPS}}(W) = \Phi_{\text{QPS}}(F)$ (identical tokens, positions, segments, and fields, OR structurally invariant under every observable difference in $\Phi_{\text{QPS}}$). Only `FullRepCollision` proves true representational impossibility relative to $\Phi_{\text{QPS}}$.
5. **Scorer Collision, Ranking Inversion, and Acquisition Gap:**
   - `ScorerCollision`: $\Phi_{\text{QPS}}(W) \neq \Phi_{\text{QPS}}(F)$, yet the evaluated scoring function assigns $S(F) \ge S(W)$ (e.g., `BM25F` ignores order; `QPS V2.01` `order_weight = 0.15` fails to overcome distractor TF/IDF or punctuation boundaries).
   - `RankingInversion`: Scorer ranks foil $F$ ahead of a required member of $W$ above cutoff $k$.
   - `AcquisitionGap`: Witness $W$ is omitted from `internal_pool` or `returned_menu` due to `coverage_floor`, `QueryTooLarge`, OOV coverage-denominator dilution, `bounded_candidate_limit` truncation, or `top_k` depth cutoff.

> **Negative Control & Calibration Rule:** On **Lexical-Unobservable Controls** (`LexObs == false`, zero shared `tokenize.rs` tokens), an arm MUST NOT be penalized as a ranking/scoring bug. Conversely, returning zero/near-zero scores on unobservable pairs is **NOT** automatically credited as calibrated abstention unless an explicit `Observable vs. Unobservable` discrimination AUC & false-abstention gate passes independently.

---

## 3. Non-Failure Accounting States vs. Mutually Exclusive Primary Failure Precedence (`R2`)

Every query $q$ receives **exactly one** primary classification using **verified frozen `phoenix-lexical-qps` source mechanics**:
- **Verified Query & Pool Mechanics (`index.rs`, `types.rs`):**
  - Admission checks `scratch.query_tokens.len()`: `0 -> EmptyQuery`, `> 32 -> QueryTooLarge` (**raw non-deduplicated tokens**, NOT unique groups!). OOV tokens create empty `PostingRange { len: 0 }` and still increment `total_weight = group_count`, lowering `coverage`.
  - Coverage gate: `coverage >= coverage_floor` (`0.2`), scored as `lexical * coverage^2.0 * coherence_multiplier` (`learned_ranker = disabled`).
  - `bounded_candidate_limit` (`index.rs:216-237`): if `group_count == 1`, `min(256, max(top_k, 4 * top_k))` (`40` at `k=10`, `96` at `k=24`, `128` at `k=32`); if `group_count >= 2`, `min(256, max(64, 16 * top_k))` (`160` at `k=10`, `256` at `k=24/32`).
  - Deterministic tie-breaking: `(score DESC, DocumentId ASC)`, where `DocumentId` follows ascending `external_id` insertion order.

### 3.1 Non-Failure Accounting States (`A1`–`A4`, Evaluated First)

| Code | Accounting State | Exact Condition |
| :--- | :--- | :--- |
| **`A1`** | `A1_QUERY_ADMISSION_REJECTED` | `QpsError::EmptyQuery` (`tokens == 0`) or `QpsError::QueryTooLarge` (`raw tokens > 32`) |
| **`A2`** | `A2_CORPUS_ABSENT_INSUFFICIENT` | Gold `outcome == Insufficient` (`InCorpus == false`; no complete alternative exists in $D_{\text{auth}}$) |
| **`A3`** | `A3_INCOMPLETE_GOLD_TRUTH` | Tier 2 natural-prose query flagged `ambiguous` or missing adjudicated witness spans |
| **`A4`** | `A4_EVIDENCE_BUDGET_INFEASIBLE` | `InCorpus == true` (`outcome != Insufficient`), yet **`CorpusOracleFit == false`**: every alternative witness set $W \in \mathcal{A}(q)$ in $D_{\text{auth}}$ exceeds `item_budget` or `byte_budget` |

### 3.2 Mutually Exclusive Primary Failure Precedence (`P1 > P2 > P3 > P4 > P5`)

Evaluated strictly on **`Admitted, Answerable, Adjudicated, Corpus-Budget-Feasible`** (`!(A1..A4)`) queries where an arm fails `WitnessSetComplete@budget` (no single complete alternative $W \in \mathcal{A}(q)$ has all required text spans and required attachments packed):

1. **`P1_LEXICAL_OBSERVABILITY_CEILING`:** `LexObs(q) == false` (no alternative $W \in \mathcal{A}(q)$ shares all required obligation tokens with $\tau_{\text{adm}}(q)$).
2. **`P2_REPRESENTATION_OR_TOKENIZATION_FAILURE`:** `LexObs(q) == true` (or recognizable raw character/compound bridge exists prior to `tokenize.rs`), **yet** tokenization splitting (`_`/`-`/camelCase) or representation blindness (`BagCollision` / `FullRepCollision` / `ScorerCollision` on reversals, negation scope, modality, or temporal state) prevents separating $W$ from higher/equal-matching foils. *(Logged sub-codes: `P2a_tokenization`, `P2b_bag_collision`, `P2c_full_rep_collision`, `P2d_polarity_modality_temporal`.)*
3. **`P3_ACQUISITION_OR_CANDIDATE_RECALL_FAILURE`:** No complete alternative $W \in \mathcal{A}(q)$ survives into `returned_menu` (`MenuAvailable == false`) despite observable witness tokens. *(Sub-codes from `QpsIndex`: `P3a_coverage_floor_death`, `P3b_oov_weight_dilution_death`, `P3c_pool_cap_truncation`, `P3d_menu_depth_cutoff`, `P3e_group_32_truncation`.)*
4. **`P4_RANKING_FAILURE` (Counterfactual Over Identical `returned_menu` & Budgets):** At least one complete $W \in \mathcal{A}(q)$ is in `returned_menu` AND fits budget (`MenuOracleFit == true`), **and** counterfactual analysis over the exact same `returned_menu` shows that `CF_PackRescue == false` (the arm's top `selected[..item_budget]` or affordable greedy-candidate prefix did **not** contain all spans of any $W$ while foils outranked $W$), so only re-ranking (`CF_RankRescue == true`) can rescue within `returned_menu`.
5. **`P5_PACKING_FAILURE` (Counterfactual Over Identical `returned_menu` & Budgets):** At least one complete $W \in \mathcal{A}(q)$ entered the arm's candidate prefix (`availability(W, selected[..item_budget]) == true` or `CF_PackRescue == true` via density/witness-preserving packing over the arm's retrieved items without changing ranks), **yet** whole-passage greedy text-first + attachment packing starved/evicted a required span or attachment inside `(item_budget, byte_budget)`!

### 3.3 Deterministic Dual-Intervention Counterfactuals (`CF_RankRescue` vs. `CF_PackRescue`) & Coexisting Mechanism Recording

Because ranking and packing interact on the same `returned_menu` $M_k(q)$ and fixed budgets `(item_budget, byte_budget)`:
- **`CF_RankRescue` (Re-Rank Counterfactual):** Holds the **exact deterministic greedy whole-passage text-first + attachment packer** fixed on $M_k(q)$; tests whether promoting a fitting alternative $W^* \subseteq M_k(q)$ to ranks `1..|W^*|` delivers $W^*$ cleanly (`true` whenever `MenuOracleFit == true`).
- **`CF_PackRescue` (Re-Pack Counterfactual):** Holds the arm's exact scored candidate prefix (`selected[..item_budget]` or `M_k(q)` filtered to items scored strictly above the worst missing witness rank cutoff? No — cleanly: holds the arm's **top-`item_budget` `selected` candidate slice** fixed without pulling deeper un-selected ranks!) and runs an exact budget-feasible witness-preserving subset selector within `(item_budget, byte_budget)`.
- **Dual-Rescue Rule (`both CF_RankRescue and CF_PackRescue true`):** Whenever *either* re-ranking $M_k(q)$ *or* witness-aware re-packing within `selected[..item_budget]` rescues the case (for example, `q07`/`q10`-style cases where $W$ is present in `selected` alongside oversized rank-1 passages), primary precedence assigns **`P5_PACKING_FAILURE`** (when $W \subseteq \text{selected}$) or **`P4_RANKING_FAILURE`** (when $W \subseteq M_k \setminus \text{selected}$), **AND mandatorily appends `dual_rescue_both_rank_and_pack` to `secondary_factors`** alongside explicit booleans `(cf_rank_rescue, cf_pack_rescue)` so both rescue pathways are always preserved!

---

## 4. Per-Query Audit Vector & Conditional Stage Denominators

Every query emits all 8 stage flags evaluated under **complete alternative witness-set semantics** (`exists W in alternatives`), yielding explicit **conditional** and **cumulative** stage denominators:

| Stage Metric | Conditional Formula | Cumulative Unconditional Formula |
| :--- | :--- | :--- |
| **Answerable & Admitted** | `N_adm_ans / N_ans` | `N_adm_ans / N_total` |
| **Corpus Budget Fit** | `N_corpus_fit / N_adm_ans` | `N_corpus_fit / N_total` |
| **Lexical Observability** | `N_obs / N_corpus_fit` *(plus `N_obs_all / N_adm_ans` before budget filter)* | `N_obs / N_adm_ans` |
| **Pool Availability (`internal_pool`)** | `N_pool / N_obs` | `N_pool / N_corpus_fit` |
| **Menu Availability (`returned_menu`)** | `N_menu / N_pool` | `N_menu / N_corpus_fit` |
| **Menu Budget Fit (`MenuOracleFit`)** | `N_menu_fit / N_menu` | `N_menu_fit / N_corpus_fit` |
| **Complete Delivery (`Complete@budget`)** | `N_complete / N_menu_fit` | `N_complete / N_corpus_fit` & `N_complete / N_adm_ans` |
| **Distractor / Stale Admission** | `n_foils / N_adm_ans`, `n_stale / N_temporal_ans` | Tracked on ALL admitted queries regardless of completeness |

**Preserved Secondary Contributing Factors (`secondary_factors`):** Logs all coexisting factors (`S_bag_collision`, `S_full_rep_collision`, `S_scorer_collision`, `S_dual_rescue_both_rank_and_pack`, `S_distractor_flood`, `S_duplicate_starvation`, `S_long_doc_bm25_dilution`, `S_attachment_eviction`, `S_field_weight_skew`, `S_oov_coverage_dilution`, `S_tie_break_sensitivity`).
