# PHOENIX-HYBRID-01 · Final Pre-Freeze Qualification Protocol Clarification 01 (`H1-QUAL-v04`)

**STATUS:** `FINAL_PRE_FREEZE_CLARIFICATION_V04__H1_CONFIRMATORY_ON_HOLD`  
**Confirmatory Execution Gate:** **STRICTLY ON HOLD** — Separate Owner `GO` required prior to unblinding or executing the `72`-query confirmatory panel.  
**Bound Parent Protocol (Preserved Unmodified on Disk):** [`H1_QUAL_PROTOCOL_V04.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_QUAL_PROTOCOL_V04.md) (`13,805` B, `sha256: 5ff422088507cec9afe9654dc14a3180a84bf782f0b237bcdb5a7fa7260bf715`)

> [!IMPORTANT]
> This clarification locks the final statistical decision rule, non-inferiority role, candidate/corpus/code bindings, and evaluation isolation before any confirmatory H1 freeze. It supersedes any permissive ambiguity regarding pooled non-inferiority as an alternate F1 pass route.

---

## 1. Strict Conjunctive Superiority as Sole Primary `F1` PASS Route

1. **Sole `F1` PASS Route (Superiority on Both Endpoints Against Both Primary Comparators):**  
   To pass primary confirmatory family `F1` across answerable strata `S1..S5` (`N = 60`), **`H1-C1` MUST demonstrate statistically significant superiority on BOTH `nDCG@10` (`E_rank`) AND `WitnessSetComplete@1500tok` (`E_suff`) against BOTH primary comparators `B0 (qps_l0)` AND `B3 (exact_gemma300_q4)`**:
   $$p_{\text{conj}}(c) = \max\bigl(p_{c,\text{ndcg}},\, p_{c,\text{witness}}\bigr), \quad c \in \{B0,\, B3\}$$
   where each component $p$-value is one-sided ($H_1: \mu_{\text{H1-C1}} > \mu_c$).
2. **Holm-Bonferroni Step-Down Across `F1` (`k = 2`, $\alpha_{\text{FW}} = 0.05$):**  
   Order $p_{\text{conj}(1)} \le p_{\text{conj}(2)}$ over $\{B0, B3\}$. `F1` passes **if and only if BOTH** $p_{\text{conj}(1)} \le 0.025$ **and** $p_{\text{conj}(2)} \le 0.050$. Passing only one comparator or only one endpoint (`nDCG@10` without `WitnessSetComplete@1500tok`, or vice versa) does **not** qualify `F1` for `PASS`.
3. **Pooled Non-Inferiority Demoted Strictly to Secondary Characterization:**  
   Pooled non-inferiority (`Delta_NI = 0.015` on `nDCG@10`, `Delta_NI = 0.030` on `WitnessSetComplete@1500tok`) is retained **strictly as secondary descriptive characterization** alongside point estimates and 95% confidence intervals — **NEVER as an alternate `F1` PASS route**. If `F1` fails conjunctive superiority vs `B0` while clearing `B3`, the outcome MUST be adjudicated as **`INCONCLUSIVE_UNDERPOWERED`** (when CIs favor `H1-C1` and cross zero) or **`FAIL`** (otherwise), never rounded to `PASS`.
4. **Mandatory Exact-Identifier Non-Inferiority Protection (`S1_exact_id_symbol`, `n = 12`):**  
   Independently of pooled superiority, `H1-C1` vs `B0 (qps_l0)` on `S1_exact_id_symbol` MUST satisfy BOTH:
   - `nDCG@10`: stratified 95% BCa lower CI bound **`> -0.020`** AND point estimate `delta >= -0.020`.
   - `Recall@10`: stratified 95% BCa lower CI bound **`> -0.030`** (point regression `< -0.030` triggers immediate terminal `FAIL`).

---

## 2. Pre-Registered Paired Statistical Tests, CIs & Multiplicity Treatment

| Hypothesis Family | Scope | Test Procedure | Confidence Interval | Multiplicity Adjustment |
|---|---|---|---|---|
| **Primary `F1`** (`k = 2`) | `S1..S5` (`N = 60`), `H1-C1` vs `{B0, B3}` | Family-stratified exact/Monte-Carlo paired sign-flip permutation (`10,000` within-stratum permutations) paired with comparator IUT $p_{\text{conj}} = \max(p_{\text{ndcg}}, p_{\text{witness}})$ | Two-sided 95% family-stratified BCa bootstrap (`10,000` resamples stratified within `S1..S5`, fixed seed logged pre-unblinding) | Holm-Bonferroni step-down ($\alpha_{\text{FW}} = 0.05$: thresholds `0.025`, `0.050`) |
| **Compression `F2`** (Hard Gate) | `S1..S5` (`N = 60`), `H1-C2 (TQ4-64)` vs `H1-C1 (Exact)` | Exact paired difference & agreement checks at `top-10`, `acq_depth = 48`, and `fused_depth = 24` | Two-sided 95% stratified BCa CI on `delta nDCG@10` | No relaxation (`100%` fail-closed: `0` inversions `> 1e-6`, `ShortlistRecall@10 >= 0.980`, `nDCG@10 vs Exact >= 0.990`, `|mean delta| <= 0.005`, `acq-48 >= 0.980`, `fused-24 >= 0.990`) |
| **Secondary `F3a`** (`k = 1`) | `S1..S5` (`N = 60`), `H1-C1 (Revised Pack)` vs `C2_r2a_conc_i0 (Ordinary Pack)` | Exact paired McNemar (`WitnessSetComplete@1500tok`) + paired permutation (`DuplicateWastedTokens`) | Exact paired difference 95% BCa CI | Unadjusted secondary report (paired alongside `F3b` exploratory table) |
| **Secondary `F3b`** (`k = 6`) | `S1..S5` (`N = 60`), `H1-C1` vs `S0..S5` | Family-stratified paired sign-flip permutation (`10,000` resamples) | Stratified 95% BCa CI per comparator | Holm-Bonferroni step-down across `k = 6` ($\alpha_{\text{FW}} = 0.05$) |
| **Temporal `S5` Sub-Strata** | `explicit_version`, `historical_as_of`, `implicit_current_state` | Raw numerator/denominator counts + paired delta vs `B0` & `B3` | Within-sub-stratum 95% BCa / Wilson CIs | Mandatory disaggregation (hidden sub-stratum collapse blocks `PASS`) |
| **Controls `S6`** (`N = 12`) | Missing witness / out-of-scope / false premise | Pool & packet evidence diagnostics | Exact Clopper-Pearson 95% binomial CIs | Descriptive/diagnostic only (no unqualified NLI verdict) |

> **No Proxy Inference:** Improvements in `MRR@10` NEVER substitute for or infer `nDCG@10`. Every endpoint (`nDCG@10`, `Recall@10`, `MRR@10`, `WitnessSetComplete@1500tok`, `DefeaterRecall@1500tok`, `StaleRate`) is computed directly on the primary `1,500`-token serialized packets.

---

## 3. Frozen Executable, Source, Model, Corpus & Scoring Bindings

| Binding Component | Authoritative Lock | Verified Identity / Location |
|---|---|---|
| **H1 Primary Candidates** | `H1-C1`: `C2_ctrl_r2a_i0_revpack_exact`; `H1-C2`: `C2_ctrl_r2a_i0_revpack_tq4` | Zero unqualified NLI / `P3_ADJ` / `I5` / `CF-03` / `v15cones` |
| **Source Implementation** | [`p4_readiness.rs`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-hybrid-runtime/src/p4_readiness.rs), [`b3_intelligence.rs`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-hybrid-runtime/src/b3_intelligence.rs), [`retrieval.rs`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-hybrid-runtime/src/retrieval.rs), [`policy.rs`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-hybrid-runtime/src/policy.rs), [`service.rs`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-hybrid-runtime/src/service.rs) | In-process linked against unmodified `phoenix-lexical-qps`, `phoenix-wild-02`, `kammi-embed`, `phoenix-memory-embeddings`, `phoenix-turboquant`, `kammi-link-library` |
| **Gateway & Policy Enforcement** | `kammi-link-gateway.exe` fail-closed `RevocationList::load_or_empty` (`ACCESS_POLICY_REVISION = fob01-b1-access-policy-v1`) | Exact executable SHA-256 bound in activation/freeze ledger prior to confirmatory unblinding |
| **Model & Quantization Contract** | `embeddinggemma-300m-ONNX` (`gemma300_q4`, `768` dims, `PadFree`, `mean_l2_unit_f64`) | ONNX `sha256: ad1dfee81a70f7944b9b9d1cc6e48075b832881cf33fab2f2b248be78f3f0043`; Tokenizer `sha256: 4dda02faaf32bc91031dc8c88457ac272b00c1016cc679757d1c441b248b9c47` |
| **Generation & Corpus Snapshot** | `gen-0004-p4-c2` (or frozen pre-H1 incremental cutoff snapshot derived strictly before query blinding) | Baseline P4 lock: `403` docs, `5,182` spans, `manifest sha256: 9497d05c5c12d902b849492c350914c5c3395826cb8bd5e2a3664fbc033b923a`; `snapshot sha256: c8fe21889cb92999dd395a75761c41388165dba727840e9e959ba25d67620840` |
| **Scoring & Budget Contract** | `acq_top_k = 48`, `FUSED_CANDIDATE_POOL = 24`, RRF `k = 30.0` (`1.0 / 1.25 / 0.85`), `pack_evidence_p4` `<= 1,500` serialized tokens `[heading_path]\n{text}` | Equal `1,500`-token budget across every evaluated system; zero query-ID or gold-span branching |

---

## 4. Corpus Cutoff Freeze & Independent Evaluation Isolation Gate

Prior to unblinding any confirmatory run (on separate Owner `GO`):
1. **Immutable Corpus Cutoff:** Freeze `corpus_snapshot.json`, `exclusions.json`, `.phxe1`, `.phxq1`, `qps_feed.phxqps`, `wild02_graph.phxw2`, and `manifest.json` (`sha256` + `blake3`) **before** mounting or validating the `72`-query packet. Any document authored *after* the corpus freeze timestamp (including confirmatory execution logs) is excluded.
2. **Independent Zero-Overlap Isolation Audit:** Automated pre-inference check (`PRE_INFERENCE_INTEGRITY_STOP` if violated) must establish:
   - `0` overlapping `(query_text, gold_span_id)` against `dev_queries_h0.json` (`20`), `dev_queries_h0_scale.json` (`28`), `dev_probes_h1_c3_calibration.json` (`16`), `dev_queries_b3_fresh_dev.json` (`20`), and `dev_queries_p3_fresh_dev.json` (`24`).
   - `0` matches against `Custody V02`, `128-JEV`, `Stage B`, `R3`, or sealed/credential exclusion tokens (`BLOCKED_SECURITY_PATH_TOKENS`, `PROTECTED_EVAL_PATH_TOKENS`).
   - Independent SHA-256 verification of candidate source/binary hashes (`<=` frozen manifest) before running any query.
3. **Hard Execution Lock:** `H1` confirmatory evaluation remains **`ON_HOLD_UNCONSUMED_72_QUERY_PACKET`** until explicit separate Owner `GO`.
