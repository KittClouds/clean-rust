# Proposed Qualification Protocol · Flight H1 (Draft — Requires Owner Authorization)

**Scope:** Qualification design to confirm or falsify the strongest H0 developmental candidates (`hybrid_obligation_discovery`, `hybrid_rrf_v3graph`, `hybrid_nli_modernbert`, `tq4_rerank32`, and `HybridPointMetric`) before any promotion discussion. **H0 results DO NOT constitute H1 evidence.**

---

## 1. Contamination Firewall & Corpus Eligibility

1. **Zero Overlap with H0 Development Queries:** All `20` H0 dev queries (`dev_queries_h0.json`) are frozen as DEV-ONLY diagnostics and MUST NOT appear in H1 scoring.
2. **Consumed Panel Quarantine:** Do not reuse any query, qrel, or test partition from `BEIR`, `WILD`, `Flight 01`, `E012`, `FF`, `FAS`, `JEV`, or `WTNS-004..008`.
3. **Independent Blinded Query Authoring:** Assign a curator blind to H0 channel weights/reranker errors to write at least `40–60` fresh H1 queries over either:
   - newly added authorized non-custody markdown/graph snapshots recorded after H0 freeze, **or**
   - held-out authentic multi-hop questions across existing authorized specs where spans were NOT inspected during H0 query construction.
4. **Custody Exclusion Gate (Fail-Closed):** Automated hash check rejecting any `custody` namespace node, `.kammi-dev`, `D:\kammi-preservation`, or credential pattern before index build.

---

## 2. Pre-Registered H1 Hypotheses & Locked Configurations

Lock exact hyperparameters before running H1 (no tuning during qualification):

1. **Primary Candidate (`H1-C1`):** `hybrid_obligation_discovery` (`RRF k=30`, `revc_unlocked_k0` + `exact_gemma300` + `jina_v5_nano` + `wild02` + `wild01` + `1-hop kammi_v3` authoritative boost + sub-obligation clause search).
2. **Fast Rerank Compression Candidate (`H1-C2`):** Same stack using `tq4_rerank32_gemma300` (`.phxq1` 4-bit + exact `.phxe1` top-32 rerank) to confirm `>= 0.99` fidelity vs exact `H1-C1`.
3. **Optional NLI Precision Gate (`H1-C3`):** Bounded top-20 `modernbert_nli_q4f16` reranker (`0.62 * rrf_norm + 0.38 * (entailment - 0.30 * contradiction)`), measured separately for tail latency and contradiction rejection.
4. **Frozen Baseline Comparators (`B0..B2`):** `qps_l0`, `qps_revc_frozen_k8`, and standalone `exact_gemma300_q4`.

---

## 3. Acceptance Gates (Pass Requires All Gates Simultaneously)

- **Gate 1 (Primary Effectiveness):** `H1-C1` `nDCG@10 >= max(B0, B2) + 0.05` and `Recall@10 >= 0.85` across balanced H1 regimes, with non-inferiority on `exact_keyword_and_id` and `adversarial_precision` (`delta nDCG@10 >= -0.02` vs `qps_l0`).
- **Gate 2 (ANNS Fidelity Separation):** `H1-C2` (`tq4_rerank32`) achieves `Recall@10 vs Exact >= 0.98`, `top1 agreement >= 0.95`, and zero unexplained ranking inversions outside tolerance ties.
- **Gate 3 (Provenance Integrity):** `100%` of emitted candidates carry unambiguous provenance tags (`authoritative_corpus_or_v3_graph` vs `experimental_inferred_only`); `0` inferred edges promoted to authoritative truth.
- **Gate 4 (Runtime & Budget Discipline):**
  - `H1-C1` / `H1-C2` non-NLI fusion warm p95 `<= 25 ms` (excluding ORT query embed) and end-to-end CPU warm p95 `<= 150 ms` on single-GPU-less laptop CPU.
  - Common evidence budget (`1,500` tokens) strictly enforced across all arms (`H1-C1/C2/C3` vs `B0..B2`).
- **Gate 5 (Reproducibility & Honest Accounting):** Bit-for-bit identical `blake3` index manifests and deterministic reruns, with explicit documentation of unbuilt components (`mdbr-leaf-mt`, `vector-wgpu-kernel`, `PHXANN2` non-Vamana status).

---

## 4. Explicit Stop / Failure Conditions

H1 FAILS immediately (withhold any Stage-2/production integration) if:
- Any `custody` namespace node or secret enters any index or trace;
- An inferred `wild02` / sibling link is mislabeled as authoritative;
- Unlocked RevC (`k_lock=0`) degrades exact identifier precision (`adversarial_precision R@10` drops `> 0.03` vs `qps_l0`); or
- `H1-C1` underperforms standalone `wild01` or `pair_qps_l0_plus_jina_exact` without statistically justified multi-hop gains.
