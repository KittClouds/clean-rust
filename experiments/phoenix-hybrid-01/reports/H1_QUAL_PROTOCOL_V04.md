# PHOENIX-HYBRID-01 · Pre-Freeze Scientific Qualification Protocol (`H1-QUAL-v04`)

**STATUS:** `PROPOSED_PRE_FREEZE_H1_QUAL_V04__ON_HOLD_UNCONSUMED_72_QUERY_PACKET`  
**Confirmatory Execution Gate:** **STRICTLY ON HOLD** — Separate Owner `GO` and independent blinded 72-query binding required before execution.  
**Supersedes / Evolves (Preserving Unmodified on Disk):**
- [`H1_QUAL_PROTOCOL_V03.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_QUAL_PROTOCOL_V03.md) (`22,116` B, `sha256: a347143f141d6ccc1b7650454005d255a37a6bd457b1403c1504fb89d256a665`)
- [`H1_QUAL_PROTOCOL_V03_CLARIFICATION_01.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_QUAL_PROTOCOL_V03_CLARIFICATION_01.md) (`6,871` B, `sha256: 26768cd1771ea875a54e8310fb953be16d5728ceb27faf94dadac42d748dea05`)
**Developmental Lineage:** Bound to Package 01–04 receipts including [`PACKAGE_03_CONVERGENCE_REPORT.md`](file:///C:/code%20land/clean-rust/docs/fob-01/PACKAGE_03_CONVERGENCE_REPORT.md) and [`PACKAGE_04_OPERATIONAL_READINESS_REPORT.md`](file:///C:/code%20land/clean-rust/docs/fob-01/PACKAGE_04_OPERATIONAL_READINESS_REPORT.md).

> [!IMPORTANT]
> `H1-QUAL-v04` is a **pre-freeze preparation contract**, NOT an executed confirmatory run. The 72-query confirmatory packet remains unconsumed and sealed from DEV. Prior DEV convergence cohorts (`N = 20` and `N = 24`) are regression diagnostics only and do not serve as independent generalization evidence for confirmatory sizing claims.

---

## 1. Proposed Primary Candidates (`H1-C1` & `H1-C2` Only)

Pursuant to Package 03 Clarification 01 and Package 04 operational readiness (`C2`), **no unqualified NLI adjudicator enters confirmatory H1 as a primary candidate**. Both primary candidates run concurrently over coherent `I0` AST sections with verified `B3` directory-scoped revision metadata (`gen-0004-p4-c2`), `acq_top_k = 48` per channel, P4.1 comparative-preserving revision weighting (`revision_multiplier_p4` + `infer_requested_revision_families_p4`), `k = 30.0` RRF (`1.0 / 1.25 / 0.85`), final fused pool `24`, fail-closed `AccessPolicy::revalidate_at_read`, and optimized `pack_evidence_p4` (`<= 1,500` actual serialized `[heading_path]\n{text}` tokens):

| Candidate ID | Architecture & Frozen Runtime Binding | DEV Regression Reference (`N=24` / `N=20` Only) | Pre-Confirmatory Freeze Binding |
|---|---|---|---|
| **`H1-C1`** | Polished exact-dense **`C2_ctrl_r2a_i0_revpack_exact`** (`qps_l0` \|\| `exact_gemma300_q4` \|\| `wild02`, `C2_ACQUISITION_TOP_K = 48`, `FUSED_CANDIDATE_POOL = 24`, `PackingMode::Revised`) | `Deliv@1500 = 0.778 / 0.562`, `MRR@10 = 0.8194 / 0.5417`, `Stale = 0`, `warm p95 = 78.4 / 74.5 ms` | Frozen code in [`p4_readiness.rs`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-hybrid-runtime/src/p4_readiness.rs) + `gen-0004-p4-c2` manifest SHA-256 `9497d05c5c12d902b849492c350914c5c3395826cb8bd5e2a3664fbc033b923a` |
| **`H1-C2`** | Identical `C2_ctrl_r2a_i0_revpack_tq4` architecture substituting **`tq4_rerank64_gemma300_q4`** (`.phxq1` 4-bit shortlist-64 + exact `.phxe1` rescore) for `exact_gemma300_q4` | `Deliv@1500 = 0.778 / 0.562`, `MRR@10 = 0.8194 / 0.5417`, `Stale = 0`, `warm p95 = 79.3 / 77.6 ms`; top-10 parity `1.000`, `fused-24` overlap `0.9991`, `nDCG@24 vs Exact = 0.9994` | Same `H1-C1` bindings plus `gemma300_q4.b4.phxq1` (`sha256: d972da15171264bf5da0fc468dfb61dfc33489f5f29b1ce6852451e1fa2f1c35`) |

- **Withheld / Excluded from Primary Nomination:**
  - `H1-C3` (`tau_ent = 0.10` max-entailment): formally disqualified in Clarification 01 (`false_sufficiency_rate = 0.444` on disjoint probes).
  - `P3_ADJ_subject_conditioned`: developmental diagnostic only (`1.45–1.61 s` warm mean CPU NLI, `0.643–0.857` packet-conditioned precision on exposed I0 DEV panels). Remains outside the retrieval hot path and excluded from primary H1 unless separately qualified.
  - `I5` disjoint leaf subdivision and `P3.4` CF-03 entity expansion: parked in Package 03.
  - `geom_hopf_v15cones`: parked (`0` hits in H0-SCALE).

---

## 2. Retained Comparator Matrix (Zero Self-Comparison)

`hybrid_rrf_3way` / `C2` are excluded from all comparator baselines below:

- **Lightweight Operating Sibling (`L0`):**
  - `C2_r2a_conc_i0` (`PackingMode::Ordinary` over coherent I0 AST sections + concurrent `k=48` / `fused=24` C2 acquisition) — tests incremental value of revised obligation-preserving packing (`pack_evidence_p4`) vs score-ordered serialized packing.
- **Tier 1 — Lexical & Standalone Dense Incumbents (`B0..B5`):**
  - `B0: qps_l0` (primary lexical co-comparator)
  - `B1: qps_revc_frozen_k8`, `B2: revc_unlocked_k0`
  - `B3: exact_gemma300_q4` (primary dense co-comparator)
  - `B4: exact_jina_v5_nano_q4f16`, plus diagnostic `B5: exact_bge_small_q`
- **Tier 2 — Historical Neural Reranker Comparator (`R0`):**
  - `R0: hybrid_nli_modernbert` (H0-SCALE top-20 `modernbert_nli_q4f16` over `hybrid_obligation_discovery`)
- **Tier 3 — Coherent AST Graph, Pairwise & Multi-Channel Hybrids (`S0..S5`):**
  - `S0: wild01`, `S1: wild02`, `S2: pair_qps_l0_plus_gemma_exact`, `S3: pair_qps_l0_plus_jina_exact`, `S4: hybrid_reciprocal_expansion`, `S5: hybrid_obligation_discovery`
- **Tier 4 — Quantization & Geometric Controls (`D0..D5` + Geometry Baseline):**
  - `D0: tq2_rerank64_gemma300_q4`, `D1: tq2_rerank32_gemma300_q4`, `D2: tq2_raw_gemma300_q4`, `D3: tq4_raw_gemma300_q4`, `D4: phxann2_sphere`, `D5: lsh_cpu_f64`
  - Mandatory Euclidean control: `geom_cos_plus_depth_ctrl` (`0.554` H0-SCALE `nDCG@10`).

---

## 3. Code, Model, Corpus, Generation & Scoring Bindings

| Binding Dimension | Locked Identity / Contract | Exact Digest / Path |
|---|---|---|
| **Runtime Crate & Revision** | `kammi-hybrid-runtime` (`0.1.0-dev`), core module [`p4_readiness.rs`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-hybrid-runtime/src/p4_readiness.rs) | Linked in-process with unmodified `phoenix-lexical-qps`, `phoenix-wild-02`, `kammi-embed`, `phoenix-memory-embeddings`, `phoenix-turboquant`, `kammi-link-library` |
| **Frozen Generation** | `gen-0004-p4-c2` (`fob01-p4`, coherent I0 AST sections + B3 dir-scoped revision repair) | Manifest `sha256: 9497d05c5c12d902b849492c350914c5c3395826cb8bd5e2a3664fbc033b923a`; Snapshot (`403` docs, `2,691` secs, `5,182` spans) `sha256: c8fe21889cb92999dd395a75761c41388165dba727840e9e959ba25d67620840` / `blake3: a7d12c1aaba59b1830fb35f3eaf535ababcbed0298776cfa69defeaf9070e376` |
| **Embedding Model Contract** | `gemma300_q4` (`embeddinggemma-300m-ONNX`, `768` dims, `PadFree`, `mean_l2_unit_f64`) | ONNX `sha256: ad1dfee81a70f7944b9b9d1cc6e48075b832881cf33fab2f2b248be78f3f0043`; Tokenizer `sha256: 4dda02faaf32bc91031dc8c88457ac272b00c1016cc679757d1c441b248b9c47` |
| **Index Slab Digests** | `.phxe1` exact FP32 / `.phxq1` TQ4 / QPS / WILD-02 | `phxe1 blake3: bd717efd8e2d7d4db175720b02864b6075338147b3ee2eafc32d9cc6fad28817`; `b4.phxq1 blake3: 51c31c20a06f66f98f9596eba3659ad87f1e4a5e64ad12c65199f6db512719a8`; `qps_feed blake3: 8a9059ea0dfe52361d5c5a203fa3fbed89340f37b6bc7428a29f8c07fa1a4ee4`; `wild02 blake3: 97033a676f8b830cf51398086075c080b438385feba84033a7c5a88616dfa611` |
| **Access Policy** | `fob01-b1-access-policy-v1` | `exclusions_sha256: a5a414479fbfd7feceb1521a7769ecb7983ca263851295dcc137b2d96839d397` (`0` sealed/custody/consumed leaks) |
| **Context Packing & Scoring** | Exact serialized `[heading_path]\n{text}` within `1,500` tokens (`pack_evidence_p4` for H1-C1/C2); `retrieve_packet_c2` (`acq_top_k=48`, `fused=24`, concurrent) | Never uses query IDs, evaluator labels, or gold IDs. Every comparator shares identical `1,500`-token serialized budget and `AccessPolicy::revalidate_at_read`. |

> **Freeze Note on New Documents:** Before H1 execution, any newly authored open documents up to the immutable H1 freeze cut-off MUST be snapshotted cleanly under `AccessPolicy::default()`, verified to have `0` overlap with the blinded 72-query packet construction sources or protected panels, and frozen into a pre-registered `H1` generation manifest hash prior to unblinding.

---

## 4. Formal Endpoints, Pooled Predicate, Multiplicity & Statistical Plan

### 4.1 Explicit Decoupling of `nDCG@10` and `MRR@10`
- **`nDCG@10` MUST be directly computed** on top-10 candidate IDs against curated binary/graded gold relevance (`dcg@10 / idcg@10`).
- **Strictly forbidden:** Inferring or substituting `nDCG@10` improvements from `MRR@10` alone (since Package 03/04 DEV regression runners tracked anchor MRR and witness completeness without computing graded top-10 `nDCG` on `N=20`/`N=24`). Both `nDCG@10` and `Recall@10` and `MRR@10` MUST be logged independently.

### 4.2 Co-Primary Conjunctive Predicate (Pooled Answerable `S1..S5`, `N = 60`)
To prevent partial-metric cherry-picking between ranking quality (Plane A) and packet-level witness sufficiency (Plane B):

1. **Co-Primary Endpoints per Comparator $c \in \{B0\text{ (`qps_l0`)}, B3\text{ (`exact_gemma300_q4`)}\}$:**
   - **Ranking Plane A:** `nDCG@10` (`E_rank`)
   - **Witness-Completeness Plane B:** `WitnessSetComplete@1500tok` (`E_suff`: binary `1` iff ALL curator-required witness spans appear inside admitted `1,500` serialized tokens)
2. **Comparator-Level Intersection-Union Test (IUT):**  
   Let $p_{c,\text{ndcg}}$ and $p_{c,\text{witness}}$ be one-sided family-stratified paired BCa bootstrap / sign-flip permutation $p$-values across answerable strata `S1..S5` (`N = 60`). Passing superiority against comparator $c$ requires BOTH endpoints simultaneously:
   $$p_{\text{conj}}(c) = \max\bigl(p_{c,\text{ndcg}},\, p_{c,\text{witness}}\bigr)$$
3. **Strict Multiplicity Control — Holm-Bonferroni Step-Down (`F1`, `k = 2`, $\alpha_{\text{FW}} = 0.05$):**
   - Order $p_{\text{conj}(1)} \le p_{\text{conj}(2)}$ across $\{B0, B3\}$.
   - Step 1 rejects iff $p_{\text{conj}(1)} \le 0.025$; Step 2 rejects iff Step 1 rejected AND $p_{\text{conj}(2)} \le 0.050$.
4. **Non-Inferiority (NI) Predicate & Explicit Margins (`CI_95_low > -Delta_NI`):**
   - Required check on exact identifier precision (`S1_exact_id_symbol`, `n = 12`, `H1-C1` vs `B0 qps_l0`):
     - `nDCG@10`: stratified 95% lower CI bound **`> -0.020`** AND point estimate `delta >= -0.020`.
     - `Recall@10`: stratified 95% lower CI bound **`> -0.030`** (point regression `< -0.030` triggers terminal `FAIL`).
   - Pooled hybrid NI guard (only if one leg vs `B0` is paired with strict superiority on the companion leg AND strict superiority over `B3`):
     - `nDCG@10` `Delta_NI = 0.015` (95% lower CI `> -0.015`); `WitnessSetComplete@1500tok` `Delta_NI = 0.030` (95% lower CI `> -0.030`).

### 4.3 Temporal & Revision Strata Disaggregation
`S5_revision_temporal` (`N >= 12` answerable, `4` `explicit_version` + `4` `historical_as_of` + `4` `implicit_current_state`, plus comparative multi-version diagnostics cleanly labeled) MUST report both pooled (`S5`) and per-sub-stratum:
- `nDCG@10`
- `WitnessSetComplete@1500tok`
- `DefeaterRecall@1500tok`
- `StaleEvidenceAdmissionRate` (`supTrap` / anachronism rate)
- Negative outcome on any temporal sub-mode cannot be masked behind aggregate gains.

### 4.4 Compression Equivalence (`F2`: `H1-C2` vs `H1-C1`, Hard Fail-Closed)
Across all `N = 60` answerable confirmatory queries:
1. `0` exact score inversions beyond `1e-6` among admitted candidates
2. `ShortlistRecall@10 vs Exact >= 0.980`
3. `nDCG@10 vs Exact >= 0.990` and `|mean delta nDCG@10(H1-C2 - H1-C1)| <= 0.005`
4. Channel `acq_depth = 48` overlap `>= 0.980` and `fused_depth = 24` overlap `>= 0.990`.

### 4.5 Secondary Families (`F3`, Holm-Bonferroni Adjusted) & Latency Telemetry (`E1`)
- `F3a`: `pack_evidence_p4` (`H1-C1`) vs `PackingMode::Ordinary` (`C2_r2a_conc_i0`) on `WitnessSetComplete@1500tok` & `DuplicateWastedTokens`.
- `F3b` (`k = 6`, Holm $\alpha_{\text{FW}} = 0.05$): `H1-C1` vs `S0..S5` (`wild01`, `wild02`, `pair_qps_l0_plus_gemma_exact`, `pair_qps_l0_plus_jina_exact`, `hybrid_reciprocal_expansion`, `hybrid_obligation_discovery`) reporting every adjusted $p$-value and stratified 95% CI without cherry-picking.
- `S6_abstention_negative_control` (`N = 12`): Diagnostic abstention/defeater probe tracking (exact Clopper-Pearson 95% CIs); retrieval-only `H1-C1/C2` reports pool/packet evidence metrics cleanly without fabricating NLI abstention verdicts unless a separately qualified adjudicator is frozen prior to unblinding.
- **Latency (`E1` Engineering Gate):** Direct single-timer sequential (`T_e2e_seq_measured`) and concurrent (`T_e2e_conc_measured`) warm distributions (`p50 / p95 / p99 / max`) validated for per-invocation timer containment. Target `T_e2e_conc_measured` warm `p95 <= 150 ms` (DEV `C2` achieved `77.6–79.3 ms`).

### 4.6 Statistical Planning & Underpowered Contingency
Retaining the empirical H0-SCALE variance audit (`SD_within ~ 0.258` vs `qps_l0`, `>= 99%` power vs `exact_gemma300_q4`, `80%` power for `Delta >= 0.044–0.055` vs correlated hybrids, and `~51–64%` power vs `qps_l0` if residual revision heterogeneity persists):
- **`PASS`:** `S3` integrity passes (`0` leaks / `0` inferred edges promoted), `F2` passes, `F1` clears `S1` non-inferiority AND beats both `B3` and `B0` under conjunctive IUT Holm-Bonferroni $\alpha_{\text{FW}} = 0.05$ without hidden stratum collapse.
- **`INCONCLUSIVE_UNDERPOWERED`:** `S3` & `F2` pass and point estimates favor `H1-C1`, but `F1` vs `B0` stratified 95% CI spans `0` due to `N = 60` heterogeneity; withholds promotion and authorizes sample expansion (`N_ans >= 120`, `24`/stratum) only upon separate Owner `GO`.
- **`FAIL`:** Any `S3` leak/integrity violation, `F2` compression failure, `S1 Recall@10` delta `< -0.030`, or clear inferiority to `B0` / `S0..S5`. Preserve receipts unmodified without post-hoc retuning.
