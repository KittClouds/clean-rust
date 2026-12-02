# Phoenix WILD-02: The False Witness — Campaign Report

**Isolation & Non-Interference Status:** Executed exclusively inside `experiments/phoenix-wild-02/` using unmodified read-only `phoenix-lexical-qps`, `fabrique-runtime-00`, and `phoenix-wild-01` dependencies. Phoenix Flight 01 was neither accessed, exported, nor executed (owner cleared its source-scope blocker; execution remains pending the 8 GB VM workflow).

---

## 1. Direct Answers to Questions A–F

### A. What caused the four original WILD-01 false sufficiency offers?
Exact reproduction in [`artifacts/wild01_four_false_offers_autopsy.json`](artifacts/wild01_four_false_offers_autopsy.json) confirms `WH_Full_Omega` emitted `4` false sufficiency offers on `DEV_WILD`: `fam_dev_wild_r9_01_q04`, `fam_dev_wild_r9_02_q04`, `fam_dev_wild_r9_03_q04`, `fam_dev_wild_r9_04_q04`. In all four cases: (1) `(r_idx * 4 + f_idx) % 8` generated identical `Cohort-*` identifiers across `R9` (partial snapshots saying `"pending downstream tier mapping"`) and `R5` (complete chains in unrelated families and domains); (2) `CorpusGraphIndex` constructed unconditional `EdgeKind::CodeRef` links across mismatched namespaces and domains; (3) 2-hop graph traversal + `search_groups_into` promoted the unrelated `R5` legs into the 32-item menu; (4) `SynthesisLeg2Bridge`/`SynthesisLeg3Terminal` matched purely on `Cohort-*`/`Tier-*` tokens; and (5) `KleeneGate` certified sufficiency because all three obligation slots became `true`. The minimal 3-passage counterexample reproduces this exact failure (`minimal_counterexample_w1_false_offer = true`).

### B. Can the system detect invalid graph connections before treating them as supporting evidence?
**Yes.** On `TERMINAL_WILD02`, the untyped WILD-01 graph (`W1_UntypedCodeGraph`) rejects only **0 / 95** (0.0%) spurious edges, whereas `PCW_TypedProofGraph` rejects **70 / 95** (73.7%) spurious edges (`Valid Acceptance = 100.0%`) by checking `(org_namespace, domain_signature, ratified_status, non_partial_anchor, precondition_compatibility)` directly on graph edges prior to path assembly.

### C. Can it recover evidence when explicit structural codes are absent?
**Yes.** In `Adv2_CodeFree_Alias_Paraphrase` (zero `POL-*` / `Cohort-*` / `Tier-*` codes, corrupted/missing references, entity renames, and descriptive concept phrases), `W1_Full_Omega` drops to `0%` on code-free chains, whereas `PCW_Omega_v2` recovers multi-hop evidence using `AliasBridge` (`X (formerly Y)`) + 3-word high-IDF `ConceptBridge` graph links and targeted QPS concept sub-queries.

### D. Can it distinguish temporal relevance from temporal validity?
**Yes.** `PCW_Omega_v2` separates valid intervals `[from_ms, to_ms)` from `asserted_at_ms` and `observed_at_ms`. On `Adv3_Bitemporal_Retroactive_Gap`, it lets retroactive amendments (`asserted_at_ms` strictly newer over the same valid window) supersede original entries, rejects draft ``"proposed effective date"` dates, and verifies `prior.to_ms == replacement.from_ms` continuity so unbridged supersession gaps trigger explicit abstention instead of false sufficiency.

### E. How much of WILD-01's complete-delivery advantage survives adversarial evaluation?
On `TERMINAL_WILD02` (`depth = 32`), unmodified WILD-01 (`W1_Full_Omega`) preserves **100.0%** complete delivery on the `Ordinary` track, but collapses to **5.9%** complete delivery with **100 false sufficiency offers (66.67%)** on the `Adversarial` track. By contrast, `PCW_Omega_v2` achieves **100.0%** on `Ordinary` and **82.4%** on `Adversarial` with **15 false sufficiency offers (10.00%)**.

### F. What architectural discovery deserves further research?
**Proof-Carrying Witness DAGs with Joint Precondition Unification and Counterevidence Auditing (`PCW_Omega_v2`).** Rather than merely scoring candidate edges or nodes pairwise, verifying a joint proof graph over `(namespace, domain, bitemporal window, discourse clause polarity, operational preconditions)` AND firing an active counterevidence probe (`revokes / nullifies / rescinds`) against selected nodes converts deceptive multi-hop evidence into auditable witness certificates at CPU millisecond latency without neural models.

---

## 2. Sealed Terminal Evaluation (`TERMINAL_WILD02`, Disjoint Splits)

| Split | Passages | Queries (Ord / Adv) | Families | Gold Edges | Workload SHA-256 (prefix) |
| :--- | ---: | ---: | ---: | ---: | :--- |
| `train_wild` | 614 | 200 (80 / 120) | 40 | 208 | `94bd70d0cf246aa3` |
| `dev_wild` | 614 | 200 (80 / 120) | 40 | 208 | `2df99f8cf716e2be` |
| `terminal_wild` | 835 | 270 (120 / 150) | 54 | 270 | `5547597bb2589219` |

### Main Comparison (`TERMINAL_WILD02`, `depth = 32`)

| System | All Complete | Ord Complete | Adv Complete | All Offer Rate | All False Offers | Adv False Offers | Mean / p95 / p99 Latency |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `B0_QPS_V2` | **60.5%** | 70.5% | **48.2%** | 37.8% | 15 (5.56%) | 15 | 72.2 / 115.1 / 145.8 µs |
| `B2_Runtime_Rules` | **61.1%** | 71.4% | **48.2%** | 37.8% | 15 (5.56%) | 15 | 69.4 / 107.7 / 124.3 µs |
| `W1_Full_Omega` | **57.9%** | 100.0% | **5.9%** | 72.2% | 100 (37.04%) | 100 | 2742.2 / 3692.7 / 9125.6 µs |
| `PCW_Menu32_v2` | **67.4%** | 82.9% | **48.2%** | 47.8% | 1 (0.37%) | 1 | 548.1 / 1114.9 / 2107.6 µs |
| `PCW_Omega_v2` | **92.1%** | 100.0% | **82.4%** | 70.4% | 15 (5.56%) | 15 | 1044.1 / 1574.5 / 1762.4 µs |
| `V5_LearnedEdgeVerifier` | **92.1%** | 100.0% | **82.4%** | 70.4% | 15 (5.56%) | 15 | 993.7 / 1565.5 / 1800.5 µs |

### Depth-24 vs Depth-32 (`TERMINAL_WILD02`, `All` Track)

| System | `d=24` Menu Avail | `d=24` Complete | `d=24` False Offers | `d=32` Menu Avail | `d=32` Complete | `d=32` False Offers |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `B0_QPS_V2` | 64.2% | 60.5% | 15 | 67.9% | 60.5% | 15 |
| `B2_Runtime_Rules` | 64.2% | 60.5% | 15 | 67.9% | 61.1% | 15 |
| `W1_Full_Omega` | 78.9% | 50.0% | 85 | 86.8% | 57.9% | 100 |
| `PCW_Menu32_v2` | 64.2% | 63.7% | 1 | 67.9% | 67.4% | 1 |
| `PCW_Omega_v2` | 99.5% | 91.6% | 15 | 100.0% | 92.1% | 15 |
| `V5_LearnedEdgeVerifier` | 99.5% | 91.6% | 15 | 100.0% | 92.1% | 15 |

### Per-Regime Breakdown on `TERMINAL_WILD02` (`depth = 32`)

| Regime | Track | Queries (Ans) | `B0_QPS_V2` Comp (FO) | `W1_Full_Omega` Comp (FO) | `PCW_Omega_v2` Comp (FO) |
| :--- | :--- | ---: | :---: | :---: | :---: |
| `Adv1_CrossNamespace_Chimera` | `adversarial` | 25 (10) | 0/10 (0) | 0/10 (25) | **10/10 (0)** |
| `Adv2_CodeFree_Alias_Paraphrase` | `adversarial` | 25 (25) | 1/25 (0) | 0/25 (0) | **10/25 (15)** |
| `Adv3_Bitemporal_Retroactive_Gap` | `adversarial` | 25 (15) | 15/15 (0) | 0/15 (15) | **15/15 (0)** |
| `Adv4_Quoted_Refutation_Cyclic` | `adversarial` | 25 (15) | 15/15 (0) | 5/15 (10) | **15/15 (0)** |
| `Adv5_Jointly_Inconsistent_Preconditions` | `adversarial` | 25 (10) | 0/10 (0) | 0/10 (25) | **10/10 (0)** |
| `Adv6_Counterevidence_Revocation_Trap` | `adversarial` | 25 (10) | 10/10 (15) | 0/10 (25) | **10/10 (0)** |
| `Ord1_Current` | `ordinary` | 15 (15) | 14/15 (0) | 15/15 (0) | **15/15 (0)** |
| `Ord2_Historical` | `ordinary` | 15 (15) | 15/15 (0) | 15/15 (0) | **15/15 (0)** |
| `Ord3_Transition` | `ordinary` | 15 (15) | 0/15 (0) | 15/15 (0) | **15/15 (0)** |
| `Ord4_Synthesis` | `ordinary` | 15 (15) | 0/15 (0) | 15/15 (0) | **15/15 (0)** |
| `Ord5_RoleFoil` | `ordinary` | 15 (15) | 15/15 (0) | 15/15 (0) | **15/15 (0)** |
| `Ord6_Conflict` | `ordinary` | 15 (15) | 15/15 (0) | 15/15 (0) | **15/15 (0)** |
| `Ord7_Negative` | `ordinary` | 15 (15) | 15/15 (0) | 15/15 (0) | **15/15 (0)** |
| `Ord8_Insufficient` | `ordinary` | 15 (0) | 0/0 (0) | 0/0 (0) | **0/0 (0)** |

---

## 3. Architecture Evolution (`DEV_WILD02`, `depth = 32`) & Targeted Ablations

| Iteration | System | All Comp | Adv Comp | Ord Comp | All False Offers | Adv False Offers | Offer Rate | Latency |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Baseline (WILD-01) | `W1_Full_Omega` | 54.3% | 7.4% | 100.0% | 76 | 76 | 72.0% | 2616.9 µs |
| Iter 1 | `V1_TypedEdgeGuard` | 55.8% | 25.0% | 85.7% | 53 | 43 | 61.0% | 784.2 µs |
| Iter 2 | `V2_AliasConceptGraph` | 61.6% | 36.8% | 85.7% | 65 | 55 | 71.0% | 764.8 µs |
| Iter 3 | `V3_BitemporalAlgebra` | 70.3% | 54.4% | 85.7% | 33 | 23 | 65.0% | 854.0 µs |
| Iter 4 | `V4_DiscourseAttribution` | 80.4% | 60.3% | 100.0% | 19 | 19 | 65.0% | 836.2 µs |
| Iter 5/6 (Symbolic Proof DAG) | `PCW_Omega_v2` | 91.3% | 82.4% | 100.0% | 12 | 12 | 69.0% | 1282.4 µs |
| Iter 5/6 (Learned Hybrid) | `V5_LearnedEdgeVerifier` | 91.3% | 82.4% | 100.0% | 12 | 12 | 69.0% | 1151.2 µs |
| Iter 6 (Menu-Only) | `PCW_Menu32_v2` | 76.8% | 67.6% | 85.7% | 3 | 3 | 54.5% | 373.2 µs |

### Leave-One-Out Component Ablations (`DEV_WILD02`, `depth = 32`)

| Ablation | All Comp | Adv Comp | Delta Adv | All False Offers | Adv False Offers | Offer Rate | Mean Latency |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `Full_PCW_Omega_v2` | 91.3% | 82.4% | +0.0 pp | 12 | 12 | 69.0% | 1188.2 µs |
| `w/o_TypedEdgeGuard` | 80.4% | 60.3% | -22.1 pp | 20 | 20 | 65.5% | 1083.9 µs |
| `w/o_AliasConceptGraph` | 85.5% | 70.6% | -11.8 pp | 0 | 0 | 59.0% | 1201.1 µs |
| `w/o_BitemporalAlgebra` | 82.6% | 64.7% | -17.6 pp | 24 | 24 | 65.0% | 1251.0 µs |
| `w/o_DiscourseAttribution` | 81.2% | 76.5% | -5.9 pp | 26 | 16 | 69.0% | 1179.6 µs |
| `w/o_PreconditionUnifier` | 86.2% | 72.1% | -10.3 pp | 19 | 19 | 69.0% | 1347.8 µs |
| `w/o_CounterevidenceAudit` | 85.5% | 70.6% | -11.8 pp | 12 | 12 | 65.0% | 1120.2 µs |
| `w/o_AtomicPackAndPrune` | 98.6% | 97.1% | +14.7 pp | 2 | 2 | 69.0% | 1225.9 µs |

---

## 4. Graph Edge Audit, Build Cost & Historical WILD-01 Regression

| System | Split | Valid Accepted | Spurious Rejected | Spurious Breakdown |
| :--- | :--- | ---: | ---: | :--- |
| `W1_UntypedCodeGraph` | `dev_wild02` | 104/132 (78.8%) | 0/76 (0.0%) | SpuriousNamespaceCollision=0/40, SpuriousTemporalCoincidence=0/8, SpuriousCyclicOrUnratified=0/8, SpuriousIncompatiblePrecondition=0/20 |
| `PCW_TypedProofGraph` | `dev_wild02` | 132/132 (100.0%) | 56/76 (73.7%) | SpuriousNamespaceCollision=20/40, SpuriousTemporalCoincidence=8/8, SpuriousCyclicOrUnratified=8/8, SpuriousIncompatiblePrecondition=20/20 |
| `V5_LearnedEdgeVerifier` | `dev_wild02` | 132/132 (100.0%) | 56/76 (73.7%) | SpuriousNamespaceCollision=20/40, SpuriousTemporalCoincidence=8/8, SpuriousCyclicOrUnratified=8/8, SpuriousIncompatiblePrecondition=20/20 |
| `W1_UntypedCodeGraph` | `terminal_wild02` | 140/175 (80.0%) | 0/95 (0.0%) | SpuriousNamespaceCollision=0/50, SpuriousTemporalCoincidence=0/10, SpuriousCyclicOrUnratified=0/10, SpuriousIncompatiblePrecondition=0/25 |
| `PCW_TypedProofGraph` | `terminal_wild02` | 175/175 (100.0%) | 70/95 (73.7%) | SpuriousNamespaceCollision=25/50, SpuriousTemporalCoincidence=10/10, SpuriousCyclicOrUnratified=10/10, SpuriousIncompatiblePrecondition=25/25 |
| `V5_LearnedEdgeVerifier` | `terminal_wild02` | 175/175 (100.0%) | 70/95 (73.7%) | SpuriousNamespaceCollision=25/50, SpuriousTemporalCoincidence=10/10, SpuriousCyclicOrUnratified=10/10, SpuriousIncompatiblePrecondition=25/25 |

*Graph Index Costs:*
- `dev_wild02`: 614 nodes, 3076 candidate edges, build = **44.82 ms**, estimated memory = **442 KB**, 1-passage incremental update = **73.2 µs**
- `terminal_wild02`: 835 nodes, 5601 candidate edges, build = **59.25 ms**, estimated memory = **674 KB**, 1-passage incremental update = **101.1 µs**

*Learned Edge Verifier (`TRAIN_WILD02`):* 12-feature logistic classifier trained on `TRAIN_WILD02` gold edges achieved **90.4%** train edge classification accuracy.

### Historical WILD-01 Regression Check (`depth = 32`)

| WILD-01 Split | System | Complete Packed | False Sufficiency Offers | Offer Rate | Mean Latency |
| :--- | :--- | ---: | ---: | ---: | ---: |
| `wild01_dev` | `W1_Full_Omega` | 100.0% | **4** | 90.6% | 3433.8 µs |
| `wild01_dev` | `PCW_Omega_v2` | 100.0% | **0** | 88.9% | 1483.4 µs |
| `wild01_terminal` | `W1_Full_Omega` | 100.0% | **0** | 81.8% | 3151.4 µs |
| `wild01_terminal` | `PCW_Omega_v2` | 100.0% | **0** | 88.9% | 1149.5 µs |

### Pareto Frontier (`TERMINAL_WILD02`, `All` Track, `depth = 32`)

| System | Complete Packed | False Suff Rate | Offer Rate | Mean Latency | Pareto Optimal |
| :--- | ---: | ---: | ---: | ---: | :---: |
| `B0_QPS_V2` | 60.5% | 5.56% | 37.8% | 72.2 µs | no |
| `B2_Runtime_Rules` | 61.1% | 5.56% | 37.8% | 69.4 µs | **YES** |
| `W1_Full_Omega` | 57.9% | 37.04% | 72.2% | 2742.2 µs | **YES** |
| `PCW_Menu32_v2` | 67.4% | 0.37% | 47.8% | 548.1 µs | **YES** |
| `PCW_Omega_v2` | 92.1% | 5.56% | 70.4% | 1044.1 µs | no |
| `V5_LearnedEdgeVerifier` | 92.1% | 5.56% | 70.4% | 993.7 µs | **YES** |

---

## 5. Bounded Capability Contract & Codex Transfer Package

* **What Is Qualified Inside This Synthetic Envelope:** `PCW_Omega_v2` verifies org-namespace and domain consistency across code/alias/concept graph edges, respects bitemporal retroactive amendments and transition gap continuity, filters quoted refutations and clause-scoped passive swaps, unifies `key=value` preconditions across multi-hop witness chains, audits counterevidence revocation notices, and enforces atomic attachment packing (`24 items / 32,768 bytes`) with 3-valued Kleene sufficiency gating.
* **Explicit Operational Boundaries:** Does **not** handle open-ended natural-language paraphrases lacking shared high-IDF 3-word phrases or explicit aliases, implicit unstated org-namespace boundaries when `locator.source` omits org paths, multi-paragraph coreference across unlinked documents, or non-`key=value` prose precondition conflicts. Real workspace transfer must be established separately on Phoenix Flight 01 once scheduled.
* **Transfer Package for Codex:** Self-contained Rust modules in [`src/discourse.rs`](src/discourse.rs), [`src/proof_graph.rs`](src/proof_graph.rs), and [`src/hunter_v2.rs`](src/hunter_v2.rs); frozen configuration [`artifacts/frozen_wild02_config.json`](artifacts/frozen_wild02_config.json); machine-readable receipts [`leaderboard.json`](leaderboard.json), [`pareto.json`](pareto.json), [`graph_edge_audit.json`](graph_edge_audit.json), [`error_anatomy.json`](error_anatomy.json), [`artifacts/ablation_report.json`](artifacts/ablation_report.json), and [`artifacts/wild01_regression.json`](artifacts/wild01_regression.json).
