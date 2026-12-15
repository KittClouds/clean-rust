# PHOENIX-HYBRID-01 · Qualification Protocol Clarification 01 (`H1-QUAL-v03`)

**Status:** `APPEND_ONLY_CLARIFICATION__H1_CONFIRMATORY_REMAINS_ON_HOLD`  
**Disposition Bound:** `H1_C3_DEV_CALIBRATION_COMPLETE_NO_CONFIRMATION`  
**Bound Parent Protocol (Unmodified):** [`H1_QUAL_PROTOCOL_V03.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_QUAL_PROTOCOL_V03.md) (`22,116` B, `sha256: a347143f141d6ccc1b7650454005d255a37a6bd457b1403c1504fb89d256a665`)

> [!IMPORTANT]
> This clarification is strictly **append-only**. [`H1_QUAL_PROTOCOL_V03.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_QUAL_PROTOCOL_V03.md), [`H0_SCALE_ERRATUM_01.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H0_SCALE_ERRATUM_01.md), `H0_SCALE_*`, and all frozen H0 artifacts remain untouched on disk. The 72-query confirmatory H1 evaluation remains **strictly on HOLD** and unconsumed.

---

## 1. Conjunctive Primary Endpoints & Holm-Bonferroni IUT Rule (Clarifying Section 7.3 `F1`)

[`H1_QUAL_PROTOCOL_V03.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_QUAL_PROTOCOL_V03.md#L160-L163) pairs `nDCG@10` (`E_rank`) and `WitnessSetComplete@1500tok` (`E_suff`) for each comparator in primary family `F1` (`k = 2`: `Test 1` = `H1-C1` vs `B0 (qps_l0)`; `Test 2` = `H1-C1` vs `B3 (exact_gemma300_q4)` across answerable strata `S1..S5`, `N = 60`). To prevent partial-metric cherry-picking:

1. **Comparator-Level Intersection-Union Test (IUT):**  
   For comparator $c \in \{B0, B3\}$, let $p_{c,\text{ndcg}}$ and $p_{c,\text{witness}}$ denote the one-sided family-stratified paired bootstrap / sign-flip permutation $p$-values for `nDCG@10` and `WitnessSetComplete@1500tok`, respectively. Both hypotheses must hold simultaneously to reject for comparator $c$:
   $$p_{\text{conj}}(c) = \max\bigl(p_{c,\text{ndcg}},\, p_{c,\text{witness}}\bigr)$$
2. **Holm-Bonferroni Step-Down Across `k = 2` Comparators ($\alpha_{\text{FW}} = 0.05$):**  
   Sort $p_{\text{conj}(1)} \le p_{\text{conj}(2)}$ across $\{B0, B3\}$. Reject step $j \in \{1, 2\}$ only if all steps $1 \dots j$ satisfy $p_{\text{conj}(m)} \le \frac{0.05}{2 - m + 1}$ (`0.025` for step 1, `0.050` for step 2).

---

## 2. Explicit Non-Inferiority & Equivalence Margins (`CI_95_low > -Delta_NI`)

Wherever non-inferiority (NI) or equivalence is tested under Section 7.3, passing requires the **stratified paired 95% confidence bound** to clear the margin — never a bare point estimate:

| Scope & Contrast | Endpoint | Pre-Declared Margin | Formal Bound & Rule |
|---|---|---|---|
| `S1_exact_id_symbol` (`n = 12`): `H1-C1` vs `B0 (qps_l0)` | `nDCG@10` | `Delta_NI = 0.020` | Stratified 95% lower CI bound `> -0.020` AND observed point `delta >= -0.020`. |
| `S1_exact_id_symbol` (`n = 12`): `H1-C1` vs `B0 (qps_l0)` | `Recall@10` | `Delta_NI = 0.030` | Stratified 95% lower CI bound `> -0.030`; observed regression `< -0.030` triggers `FAIL`. |
| Pooled `S1..S5` (`N = 60`) if NI invoked on one `F1` leg vs `B0` | `nDCG@10` | `Delta_NI = 0.015` | Stratified 95% lower CI bound `> -0.015` (paired with strict superiority on the companion leg & vs `B3`). |
| Pooled `S1..S5` (`N = 60`) if NI invoked on one `F1` leg vs `B0` | `WitnessSetComplete@1500tok` | `Delta_NI = 0.030` | Stratified 95% lower CI bound `> -0.030` (paired with strict superiority on the companion leg & vs `B3`). |
| `F2` Compression Equivalence: `H1-C2` vs `H1-C1` (`N = 60`) | `nDCG@10` | Symmetric `[-0.005, +0.005]` | `|mean delta| <= 0.005`, `ShortlistRecall@10 vs Exact >= 0.980`, `nDCG@10 vs Exact >= 0.990`, and `0` score inversions `> 1e-6`. |

---

## 3. Reconciled `H1-C3` DEV Calibration Gate Record & Rejection of Confirmation Readiness

Pursuant to Section 1.3 of [`H1_QUAL_PROTOCOL_V03.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_QUAL_PROTOCOL_V03.md#L38-L45), isolated DEV-only calibration of bounded post-packing `modernbert_nli_q4f16` adjudication (`H1-C3`, strict `<= 1,500`-token packed span budget) was executed without touching any confirmatory or sealed panel:

- **Disjoint Calibration Probes (`N = 16`, `PC01..PC16`):** [`dev_probes_h1_c3_calibration.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/queries/dev_probes_h1_c3_calibration.json) (`7,425` B, `sha256: 07fe8aa69ec973b275da8e3b54f8c8634397e9f75f3cd08d7d6b2d93d0944a20`), verified `0` span overlap and `0` doc overlap with `dev_queries_h0.json` and `dev_queries_h0_scale.json`.
- **Immutable Calibration Receipt:** [`H1_C3_DEV_CALIBRATION_RECEIPT.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_C3_DEV_CALIBRATION_RECEIPT.json) (`113,766` B, `sha256: 730b8fc957ee84d41e565cbe3c0fe711353df220c6784903a5fffc4cab45050d`).

### Empirical Fit vs. Out-of-Sample Disqualification

1. **In-Sample Cohort A Fit (`N = 28` frozen `H0-SCALE` queries):**  
   Grid fit selected `tau_abstain = 0.10` (`tau_ent = 0.10`, `tau_con = 0.50`, `max(entailment) >= tau_abstain`), yielding in-sample `youden_j = 0.958`, `accuracy = 0.964`, `correct_abstention = 1.000`, `false_abstention_rate = 0.042`, `false_sufficiency_rate = 0.000`.
2. **Independent Cohort B Out-of-Sample Evaluation (`N = 16` disjoint probes):**  
   - `accuracy = 0.750`, `false_abstention_rate = 0.000` (`0/7` answerable probes)
   - `correct_abstention = 0.556` (`5/9`), **`false_sufficiency_rate = 0.444` (`4/9` negative controls fooled `tau_abstain = 0.10`)**, `youden_j = 0.556`
   - Failing probes: `PC05 (max_ent = 0.397)`, `PC08 (max_ent = 0.167)`, `PC10 (max_ent = 0.143)`, `PC16 (max_ent = 0.452)`.
   - `defeater_flag_recall = 1.000`, `defeater_retention_rate = 1.000`; threshold scan showed `tau_ent = 0.20` lifts Cohort B `youden_j` to `0.778` (`false_sufficiency_rate = 0.222`), whereas `tau_ent = 0.30` breaks positive recall (`false_abstention_rate = 0.571`).
3. **Combined LOQO (`N = 44`):** `tau_mean = 0.0998` (range `[0.09, 0.10]`), `accuracy = 0.864`, `TPR = 0.968`, `TNR = 0.615`.
4. **Measured `H1-C3` Resource Cost:** Packed batch `6–13` spans (`median = 8`); NLI warm `p50 = 1,416.8 ms` / `p95 = 2,093.8 ms`; total `H1-C3` E2E cold `1,748.6 ms`, warm `p50 = 1,511.1 ms` / `p95 = 2,163.2 ms`.

### Formal `H1-C3` Protocol Disposition

- `calibration_stable = false`
- `h1_c3_ready_for_confirmation = false`
- **Rule:** Single-span `max(entailment)` aggregation is empirically fragile against multi-clause and false-premise negatives and therefore **fails** the Section 1.3 pre-freeze DEV calibration gate. **`H1-C3` is withheld from confirmatory H1 co-nomination** (`H1-C1` and `H1-C2` remain the sole primary candidates pending Owner authorization; `H1-C3` requires an independent DEV feature/aggregation redesign such as premise-clause coverage + defeater-veto scoring before re-submission).
