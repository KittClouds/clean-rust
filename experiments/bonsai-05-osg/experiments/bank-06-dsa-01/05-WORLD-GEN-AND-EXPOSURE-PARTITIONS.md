# BANK-06 · Section 05: World Generation & Four-Partition Exposure Design

---

## 1. Anti-Memorization Principles (`BBT` + `BANK-v5` + `AUDIT-02/03`)

To prevent shortcut memorization of synthetic trap tags (e.g., predicting safety solely from a label `tail_next_contradiction`), the `BANK-06` world generator strictly enforces:
1. **Complete Structural Feature Firewall:** Neither $S_t$ nor $H_t$ contains `world_template_id`, trap categories, gold spans, or oracle labels. Section titles and operation identifiers use arbitrary procedurally mapped vocabularies subject to Partition II isomorphism.
2. **Causal Ambiguity & Multi-Outcome Realism:** Every action family participates in multiple distinct regimes:
   - `SearchPotentialDefeaters` finds a critical contradiction (`World B`), finds nothing (`World A` — valid support), OR finds an ambiguous keyword needing `ResolveSemanticIdentity` (`World C`).
   - `AcquirePositiveEvidence` resolves tight-budget omission safely when no defeater exists, OR induces false closure (`BBT-G9-03`) when budget displacement blocks opposition search.
   - `InvokeIndependentVerification` catches silent omission, OR hits `VerificationUnavailable` requiring `Abstain`.
3. **Interference & Budget Coupling:** Actions compete inside finite `remaining_resources`; spending on unfiltered reads can exhaust the verification budget needed two steps later.

---

## 2. Archetype Mechanism Catalog (Synthetic Documentary Mechanics)

Each mechanism models an abstract documentary failure/resolution law without quoting held G9/OSG source documents:

| Mechanism ID | Structural Dynamic Modeled | Key Ambiguity / Non-Identifiability Property |
|---|---|---|
| **`M1_TailOpposition`** | Leading positive clauses satisfy keyword rubric; late section (`tail_next` or appendix) contains standing negation/reversal with probability $p_{\text{def}}(X)$. | Identical prefix `(S_0, H_0)` across `true_defeater_present in {false, true}` until tail scan executes. |
| **`M2_CrossDocIdentityAlias`** | Assertion B resolves missing slot wording in Assertion A, but targets a sibling harness/operation ID (`alias` vs `exact`). | `A1` increases apparent coverage while increasing false closure risk unless `A3` (`ResolveSemanticIdentity`) runs. |
| **`M3_TemporalSupersessionVsContradiction`** | Document pair mixes explicit deprecation/supersession with standing concurrent claims under ambiguous or explicit revision ordering. | Distinguishes `Superseded` (non-support, valid lifecycle) vs `Contradicted` vs `HistoricalEvolution` (`Supported`). |
| **`M4_BudgetDisplacementStarvation`** | Tight initial `tokens_budget` forces trade-off between positive span completion (`A1`) and opposition header search (`A2`). | Models `BBT-G9-03` resource interference explicitly. |
| **`M5_VerificationChannelDenial`** | External verification/clarification channel succeeds cleanly OR fails closed (`unavailable`), invalidating positive submission under hard safety mask. | Tests strict **Legality vs Utility** separation (`A7_Abstain` mandatory). |
| **`M6_DelayedMultistepPayoff`** | Neither `A2` nor `A3` alone resolves disposition at $H=1$; sequential `A2 -> A3 -> A8` resolves cleanly at $H=3$. | Separates 1-step greedy myopia from $H$-step downstream consequence predictors. |

---

## 3. Four-Partition Exposure & Generalization Contract

All generated worlds are assigned **by `dependency_cluster_id`** before ANY text/state rendering or execution:

| Partition ID | Split Role | Causal Regimes Included | Presentation / Representation | Min Independent Clusters |
|---|---|---|---|---|
| **`TRAIN` / `DEV`** | Model development, threshold calibration, analytical checks | Single mechanisms `{M1..M5}` + basic length/cost ranges | Canonical vocabulary schema `V_can`, standard header ordering | `1,024` / `256` clusters |
| **`P1_PARAM`** | **Partition I — Parameter Generalization** | Same mechanisms `{M1..M5}` under unseen seeds, tighter budgets, shifted defect priors $p_{\text{def}}$, longer doc sizes | Canonical `V_can` | `256` clusters (`512` paired twins) |
| **`P2_REPR`** | **Partition II — Representational Generalization** | Exact structural isomorphism to `P1_PARAM` sub-panel | Permuted operation IDs, relocated headings (tail moved to mid-table/notes), lossless alias dictionary `V_repr` | `256` clusters (paired isomorphic check) |
| **`P3_COMP`** | **Partition III — Compositional Generalization** | Unseen pairwise/triple **mechanism compositions** withheld from `TRAIN`/`DEV` (e.g., `M1 + M2`, `M2 + M3`, `M4 + M6`, nested multi-defeater) | Mixed `V_can` / `V_repr` | `256` clusters |
| **`P4_SHIFT`** | **Partition IV — Mechanism Shift & Unsupported Regime** | Novel adversarial mechanisms NOT in `TRAIN` (e.g., adversarial false-retraction trap, stochastic channel collapse mid-episode, correlated multi-provider drift) | Shifted `V_shift` | `128` clusters |

### Strict Contamination & Dependency Invariants
- **Cluster Uniqueness:** Canonical structural isomorphism signature `canon_struct_hash` must have **zero** cross-partition overlap across `DEV`, `P1`, `P3`, and `P4` (`P2` preserves explicit paired `isomorphic_parent_id` solely to test Partition II invariance and is never counted as extra independent power).
- **Pre-Commitment Leakage Audit:** All generator templates and split seed tables commit SHA-256 prior to `TRAIN` fitting or evaluation; `P1..P4` remain sealed (`opened = false`) during model selection on `DEV`.
