# ROB-00B · Causal recovery of missing relevant evidence on S01 (findings, V01)

**Status:** exploratory, single developmental population (S01), AI-only review. No canonical promotion, no deployment, no protected evaluation access, no fresh population.
**Question:** how much missing relevant evidence can evaluator-only interventions recover at each native boundary, with the W1-H V3-AB mathematics preserved?
**Companion documents:** `ROB00B_INTERVENTION_CONTRACTS_V01.md` (deliverable 2), `ROB00B_HYPOTHESIS_PRUNING_LEDGER_V01.md` (deliverable 7 ledger).
**Raw outputs:** `raw/rob00b/native_residual_ledger.json` (deliverable 1, per pair and per query), `raw/rob00b/flight_rows_v01.json` (all 15 arms), `raw/rob00b/arm_results.json` (deliverables 3, 4 and 6), `raw/rob00b/a_boundary_discovery.json`, `raw/rob00b/q29_reconciliation.json`.

## 0. Decision

1. **The native baseline reproduces exactly.** 130 of 166 relevant pairs are delivered (71 strong, 59 contextual), as in ROB-00A D8. Menu, delivered, scored and inventory agree with the ROB-00A census on 0 of 6,000 pairs. The historical golden set (7,120 digests) also matches, 0 mismatches, on the isolated build.
2. **The 36 native failures split into three boundaries.** Accessibility (no lexical touch): 15 (3 strong, 12 contextual). Eligibility (touched, failing the tier gates): 16 (3 strong, 13 contextual). Structural depth (eligible, rank ≥ 24): 5 (1 strong, 4 contextual). Acquisition capacity K_A binds on no query, and no relevant pair is lost at menu or packing.
3. **Under oracle eligibility, depth and packing together, 21 of 21 non-accessibility failures are recovered with 0 losses** (151 of 166 delivered). The 15 untouched pairs are the only residual. Under the oracle ceiling, the residual is acquisition alone.
4. **The feasible headroom is small.** Opening the eligibility gates without gold recovers 2 pairs (both contextual) and displaces 34 native candidates, none relevant. No feasible depth-ordering signal was tested in this flight, so the feasible joint headroom is not established.
5. **Eligibility and depth interact positively, not additively.** Interaction I = +9 (oracle E) and +14 (open E). Eligibility alone is capped by K_R: 9 of the 16 newly admitted gold pairs still fall beyond rank 24.
6. **Packing headroom exists only after depth is opened.** One strong pair (Q10 / P46) is scored but excluded by the density packer. Gold-first packing recovers it (`DO` → `DO_P`, +1 strong).
7. **Controls behave as required.** Wrong-direction depth ordering loses 93 relevant pairs. Wrong-direction eligibility admission recovers none.
8. **Q29 reconciles with V4-07R-T2a.** The six named historical witnesses are all accessibility failures in the native path (same result as T2a's POSTING_UNREACHABLE). T2a's accessibility result is therefore an observation result: the pairs become visible but have no scoring path. Three further Q29 failures (DOC-006, DOC-012, DOC-036) are touched but ineligible and were not discussed by T2a. The oracle eligibility arm recovers all three.

## 1. Deliverable 1 · Stage residual ledger (native, S01)

Pipeline order, as established from source (`direct_runtime.rs`, `pipeline.rs`, `profile.rs`, `acq_v01.rs`):

| Stage | Native rule | Observed on S01 |
|---|---|---|
| Query preparation | Tokenise (`tokenize_qps_exact`); `EmptyQuery` and `QueryTooLarge` are typed refusals in `search_into_impl`. | All 40 queries produced observations; no refusal. |
| Lexical touch | Posting traversal; per-document coverage `cov_weight`; visible coverage. | 119 touched pairs per query at most. |
| Tier eligibility (`v3_build_pool`) | Tier 0 if cov ≥ 0.2. Tier 1 if cov > 0, min-df ratio ≤ θ_df and visible cov ≥ minimum. Otherwise ineligible. | Max eligible per query 61; mean 29.0. |
| Admission score | `lex × (γ + (1−γ)·cov²)`, γ = 0.25. | Native order. |
| K_A | Exact prefix of eligible inventory, ExactLimit 150. | Never binds (0 queries). |
| K_R | Truncate the admitted prefix to 24, then structural scoring. | 25 queries have more than 24 eligible; mean scored 22.0. |
| Menu | M01 marginal selection over the scored pool (λ = 0.25). With pool ≤ 24 the menu is the full scored set. | Menu = scored on all 6,000 pairs. |
| Delivery (Original) | M01 cost-normalised density greedy (α = 0.10, β = 0.25) under 24 items, 32,768 bytes, 1,500 tokens. | Relevant loss at packing: 0. Menu items dropped (non-relevant only): 10 queries. |

Relevant-pair ledger (166 pairs):

| First failing boundary | All relevant | Strong | Contextual |
|---|---:|---:|---:|
| Delivered | 130 | 71 | 59 |
| A · untouched (no lexical touch) | 15 | 3 | 12 |
| E · touched, tier-ineligible | 16 | 3 | 13 |
| R · eligible, rank ≥ K_R | 5 | 1 | 4 |
| K_A · admission cut | 0 | 0 | 0 |
| M / S / P · menu, selection, packing | 0 | 0 | 0 |

Consistency checks (all true): scored ⇔ rank < 24; menu ⇔ scored; selected ⇔ menu; delivered ⊆ menu; eligible ⇒ touched; every touched-ineligible pair has coverage below the floor.

Queries: 19 of 40 contain at least one relevant failure. Per-pair and per-query detail: `raw/rob00b/native_residual_ledger.json`.

## 2. Deliverable 3 · Individual and joint results

Relevant pairs delivered out of 166 (strong out of 78; contextual out of 88). Full contracts: `ROB00B_INTERVENTION_CONTRACTS_V01.md`.

| Arm | Strong | Contextual | Relevant | Recovered (strong / contextual) | Lost | Native pairs displaced (total) | Native relevant displaced |
|---|---:|---:|---:|---|---:|---:|---:|
| N (native) | 71 | 59 | 130 | — | — | — | — |
| N_EMPTY (plumbing control) | 71 | 59 | 130 | 0 | 0 | 0 | 0 |
| EO_OPEN (E, feasible) | 71 | 61 | 132 | 2 (0 / 2) | 0 | 34 | 0 |
| EO_ORACLE (E ceiling) | 72 | 65 | 137 | 7 (1 / 6) | 0 | 0 | 0 |
| EO_ORACLE_STRONG | 72 | 59 | 131 | 1 (1 / 0) | 0 | 0 | 0 |
| EO_ANTI (control) | 71 | 59 | 130 | 0 | 0 | 33 | 0 |
| DO (D ceiling, no packing oracle) | 71 | 63 | 134 | 4 (0 / 4) | 0 | 5 | 0 |
| DO_STRONG | 71 | 59 | 130 | 0 | 0 | 1 | 0 |
| DO_ANTI (control) | 28 | 9 | 37 | 0 | 93 | 93 | 93 |
| P_ORACLE (P headroom probe) | 71 | 59 | 130 | 0 | 0 | 0 | 0 |
| DO_P (D + P) | 72 | 63 | 135 | 5 (1 / 4) | 0 | 5 | 0 |
| EO_ORACLE_DO (E + D) | 74 | 74 | 148 | 19 (3 / 16) | 1 | 14 | 0 |
| EO_ORACLE_DO_P (E + D + P) | 75 | 76 | 151 | **21 (4 / 17)** | 0 | 14 | 0 |
| EO_OPEN_DO (E open + D) | 74 | 75 | 149 | 20 (3 / 17) | 1 | 50 | 0 |
| EO_OPEN_DO_P (E open + D + P) | 75 | 76 | 151 | 21 (4 / 17) | 0 | 50 | 0 |

Joint interaction, I(i,j) = V(i,j) − V(i) − V(j) + V(native), relevant pairs delivered:

| Pair | Strong | Contextual | Relevant |
|---|---:|---:|---:|
| E oracle × D (with P) | +2 | +7 | **+9** |
| E open × D (with P) | +3 | +11 | **+14** |
| D × P | +1 | 0 | +1 |

Recovered pairs under the joint oracle (E + D + P), for each of the 21: Q01/P82, Q04/P26, Q05/P0, Q10/P46, Q11/P42, Q11/P93, Q18/P23, Q19/P124, Q19/P39, Q20/P27, Q22/P39, Q26/P29, Q29/P5, Q29/P11, Q29/P35, Q30/P127, Q32/P101, Q33/P72, Q33/P101, Q37/P142, Q39/P141. The lone remaining losses in the non-packing joint arms are removed by the packing oracle.

Reading the table:
- **E alone is capped by K_R.** Of the 16 gold pairs admitted by the oracle eligibility arm, 7 enter the top 24 and are delivered. The other 9 fall beyond rank 24, and opening depth for them is what converts them.
- **D alone reaches only eligible pairs.** Its 5 recoveries are the R boundary pairs, one of which needs the packing order.
- **Feasible headroom is 2.** `EO_OPEN` with no gold recovers Q19/P124 and Q26/P29. Its 34 displacements include no relevant pair.

## 3. Deliverable 4 · Recovery and displacement matrix

| Boundary | Pairs | Oracle recovery (arm) | Feasible recovery (arm) | Displacement cost | Losses |
|---|---:|---|---|---|---|
| A · untouched | 15 (3 / 12) | 0 (not executed; ceiling 15) | 0 | not applicable | none |
| E · ineligible | 16 (3 / 13) | 7 (`EO_ORACLE`) in isolation; 16 admitted, 9 beyond K_R | 2 (`EO_OPEN`) | 34 native pairs (`EO_OPEN`), 0 relevant | none |
| R · beyond K_R | 5 (1 / 4) | 5 (`DO_P`); 4 without packing order (`DO`) | not tested | 5 native pairs (`DO`), 0 relevant | none |
| K_A | 0 | null (K_A non-binding) | null | none | none |
| M / S / P | 0 | 0 (no headroom alone) | not applicable | none | 1 (`EO_ORACLE_DO`, contextual; removed by P) |

Strong and contextual recoveries are reported separately throughout. The strong recoveries are Q10/P46 (via depth and packing), Q37/P142, Q05/P0 and Q11/P42.

## 4. Deliverable 5 · Q29 historical reconciliation

Query: *Which crate implements positional BM25F version V2-01 in commit 5954cb86?* (14 relevant pairs; 9 native failures.)

| Doc | Grade | Relation | Native boundary | Coverage bits | V4-07R-T2a status | Oracle E / D / P |
|---|---:|---|---|---|---|---|
| DOC-001 | 1 | alias | A · untouched | — | observed (postings), not delivered | not recovered |
| DOC-016 | 1 | alias | A · untouched | — | observed, not delivered | not recovered |
| DOC-021 | 2 | alias | A · untouched | — | observed, not delivered | not recovered |
| DOC-022 | 2 | alias | A · untouched | — | observed, not delivered | not recovered |
| DOC-026 | 1 | alias | A · untouched | — | observed, not delivered | not recovered |
| DOC-031 | 1 | alias | A · untouched | — | observed, not delivered | not recovered |
| DOC-006 | 1 | alias | E · ineligible | 0.0456 | not discussed (already touched) | recovered |
| DOC-012 | 1 | alias | E · ineligible | 0.0456 | not discussed | recovered |
| DOC-036 | 1 | alias | E · ineligible | 0.0456 | not discussed | recovered |

Interpretation:
- **Consistency with T2a.** The six named witnesses are untouched in the native path, which agrees with T2a's POSTING_UNREACHABLE classification. T2a's observation route makes them visible. It does not make them scoreable, so no recovery follows without a new touch-and-score operator. T2a's own "no retrieval improvement" conclusion stands.
- **What T2a did not cover.** DOC-006, DOC-012 and DOC-036 are touched (ordinary tokens such as `v2` and `01` match) but fail the tier gate. They have identical coverage bits. Opening the gate for them recovers all three under the oracle, but they need depth (K_R) as well, which is the joint result above.
- **Relevance of the notation signal.** T2a's notation-contiguous pattern is present in the six named witnesses. ROB-00B adds one descriptive check on the whole untouched set (§6). It is post hoc on the same population and is not validation.
- **Strong witnesses.** DOC-021 and DOC-022 are strong (grade 2). Together with Q34/DOC-059 they make up the three strong pairs in the accessibility residual.

## 5. Deliverable 6 · Computational-work and delivery-budget ledger

Budgets are the registered harness values: 24 items, 32,768 bytes, 1,500 tokens, candidate limit 150, K_R = 24.

| Measure | Native (N) | Notes |
|---|---|---|
| Queries × arms × pairs | 40 × 15 × 6,000 | 15 arms, 600 query-arm runs. |
| Eligible inventory, mean / max | 29.0 / 61 | EO_OPEN mean 70.4; EO_ORACLE mean 29.4. |
| Structural evaluations, mean per query | 22.0 | Capped at K_R = 24. EO_OPEN and EO_ANTI 23.75; DO_P 22.0. |
| Items delivered, mean per query | 21.6 | Full 24 on 16 queries. |
| Bytes used, mean / max | 9,042 / 11,588 | Bytes never reach the budget (max 35%). |
| Tokens used, mean / max | 1,289 / 1,499 | 12 queries use at least 1,450 of 1,500 tokens (near the limit). |
| Queries where packing drops a menu item | 10 | All dropped items are non-relevant natively. |
| Posting visits, positional reads | not instrumented | Reported as NA, not estimated. |
| Oracle overhead | none on the native path | Overlay empty ⇒ identical result. |

Flight run time was under a second for 600 query-arm runs on this host. This is not a latency measurement and makes no latency claim.

Budget assertions across all arms: max items 24, max bytes 11,588, max tokens 1,499. No violation.

## 6. Deliverable 7 · Scientific findings (summary; full ledger in `ROB00B_HYPOTHESIS_PRUNING_LEDGER_V01.md`)

1. **Accessibility is the binding residual, and under oracle eligibility and depth it is the only one.** Acquisition, not scoring, limits 15 of 166 relevant pairs on S01.
2. **Eligibility and depth are complementary.** The E and D gates interact positively (I = +9 to +14). Neither can be tested alone without the other's cap.
3. **Depth ordering is the main lever among the feasible-looking options.** Its wrong-direction control loses 93 relevant pairs, so the ordering signal carries most of the weight. No feasible ordering signal was tested here.
4. **Packing matters only after depth.** The packer's density objective excluded one gold candidate once depth was opened. The effect is one pair.
5. **Notation-compact matching separates relevant from non-relevant among untouched pairs, post hoc.** Among the 3,184 untouched pairs, a compact match with a query span occurs in 7 of 15 relevant pairs and in 1 of 3,169 grade-0 pairs. This is the same population T2a and ROB-00B both used to see it. It is a candidate for pre-registration, not a finding.

Limits on these findings: one population (S01), developmental and already used for T2a; oracle arms are greedy overlays, not optimal menu selection; the exact optimum is not established; no fresh population; the notation signal is post hoc.

## 7. Deliverable 8 · Recommended ROB-00C targets (justified)

Each target needs its own owner decision. None was started.

1. **Feasible depth ordering within K_R.** Justification: depth ordering carries most of the joint headroom (DO_ANTI −93 against DO +4 to +5), and no non-gold ordering has been tested. Test a non-oracle ordering signal inside K_R on a fresh sealed population with the wrong-direction control. Gate: no change to K_R, admission or identity credit.
2. **Pre-registered notation-compact acquisition for untouched pairs.** Justification: 7 of 15 accessibility pairs (2 of 3 strong) carry a compact span match, against 1 of 3,169 untouched grade-0 pairs (post hoc). This is the T2b design already named in V4-07R-T2a §8, with its stop rule. It needs fresh material, identity-credit gates, and the controls (decimal, partial, incompatible release, adjacent identifier).
3. **Not recommended now:** capacity (K_A is non-binding on S01, so C is null); packing order alone (+1 pair, only after depth); eligibility relaxation alone (+2 feasible, 34 displacements).

## 8. Protected access, promotion and retention

- **Gold use.** S01 grades were read by the flight harness only to build oracle overlays. The native path never reads them. There was no protected evaluation access and no fresh population.
- **Promotion.** None. The engine change is an isolated overlay in `gen-engine-rob-00b`. The canonical W1 source is unchanged (diff in `ROB00B_ENGINE_PATCH_V01.diff`).
- **Retention.** The Library records metadata only (paths, hashes, sizes, labels). No source text, parsed payloads or model outputs are uploaded. The residual ledger contains passage titles from the S01 corpus; they are not uploaded.

## 9. Corrections and superseded attempts (disclosed)

- **Native identity correction.** The first draft of the ledger recorded the native menu and packer as off (λ and α unset). The W1-H base is the GEN profile, so the menu uses λ = 0.25 and the packer uses the M01 density branch with α = 0.10, β = 0.25. The ledger now records this (`native_identity` in `native_residual_ledger.json`). The ROB-00A conclusions are unaffected: its census harness used the same native path.
- **Superseded first flight.** The first flight implemented the P arms as a stable sort of the selected set. The native packer is the density greedy, so the sort was inert. `P_ORACLE` and `DO_P` were identical to `N` and `DO` on all 40 queries. Tracing pid 46 (Q10) found the cause. The packer now takes the class as its primary key. The first flight's output was overwritten by the corrected run. It is registered as a superseded attempt (A001) with this note, and its results are not used.
- **Debug instrumentation.** Temporary `ROB00B_DEBUG` prints were removed before the final build. The final patch contains none.
- **Line endings.** Edited files were normalised to the W1 LF convention. The patch is clean (2 removed lines, both comparator lines replaced by the class key).

## 10. Not done

- Exact optimum over menus under the budgets: not established.
- Native scoring replay for untouched pairs: not executed (no winner state; new operator).
- Feasible depth-ordering arm: not tested (the only ordering arms use gold).
- Posting visits and positional reads: not instrumented.
- Repeated timings: none.
- Fresh population or sealed evaluation: none.
