# Architectural Candidate Comparison (`SEAM-A`, `SEAM-B`, `SEAM-C`)

> [!IMPORTANT]
> **Status:** `ARCHITECTURE_DESIGN_ONLY` · `execution_authorized: false` · `Qualification: HOLD`.

Three prospective architectural families test orthogonal scientific hypotheses without bundling every feature at once:

| Property | `SEAM-A` (Separated Host-Conditioned) | `SEAM-B` (Canonical Shared Learner) | `SEAM-C` (Information-Aware Joint / Constraint) |
|---|---|---|---|
| **Primary Scientific Question** | Does decoupling `(e, d)` + separate resource budgets solve `III-DYN`'s clipping/read-out interference *within/across* host-conditioned learners? | Can a shared deterministic canonical update `U(e, d, xi)` execute portably across heterogeneous host adapters? | Do coupled rank-deficient hypotheses require joint/constraint `e` (`SEAM-C`) beyond factorized `5 x 3` beliefs? |
| **Execution `e`** | Canonical `10` contrasts (`40 B`) or `5 x 3` factorized log-probs (`60 B`) decoded cleanly to `Q(e, x)`. | Canonical `40 B` / `60 B` modular beliefs with `conv3` readout. | **Option C1:** `243`-way canonical joint logits/probs (`972 B`), **OR Option C2:** low-dim factorized beliefs + compact pairwise/linear constraint factors (`d` + parity constraints). |
| **Developmental `d`** | Dedicated `d_dim in {0, 4, 8, 16, 32}` (`0–128 B`) vector encoding adaptive headroom/residual sensitivity. | Canonical `d_dim in {0, 4, 8, 16, 32}` tracking excitation / unresolved span / prior confidence. | Tracks constraint tightness / hypothesis ambiguity / preservation masks separately from belief probabilities. |
| **Update Operator `U`** | Host-conditioned learned neural operator `U_H(e, d, xi)` (with optional `III-DYN`-like `A` projection avoided because `e` & `d` are explicit!). | Shared frozen/pre-trained neural operator `U(e, d, xi)` acting purely on canonical `(e, d, xi)` decoupled from host wrapper `H`. | Learnable differentiable belief/factor updater **benchmarked directly** against Exact `GF(3)` Bayes & `30 B` RREF. |
| **Host Adapter** | Bridges host sensory encoding `x_H` & host readout framing to `(e, d)`. | Lightweight stateless `(B, t)` public frame normalizer + host sensory interface. | Explicit `(B, t)` frame canonicalizer (`w' = B^T w, b' = b + w^T t`). |
| **Target Advancement Scope** | `SEAM-01`, `SEAM-02`, `SEAM-04` (independent `U_R != U_D` test!). | `SEAM-01`, `SEAM-02`, `SEAM-03` (shared-`U` portability proof!). | Rank-deficient coupled posteriors (`I-S` Witnesses A/B) without misbranding exact algebra as learned weights. |

## Explicit Design Safeguards

1. **No False Equivalence:** Moving a frozen shared `U` (`SEAM-B` / `SEAM-03`) proves architectural modularity (`host independence of U`), **NOT** cross-seed convergence between independently trained learners (`SEAM-04`).
2. **Exact Comparator Discipline (`SEAM-C`):** Exact `GF(3)` RREF (`30 B`) and exact Bayesian `243`-hypothesis enumeration remain explicit non-neural mathematical comparators; `SEAM-C` must never wrap deterministic `GF(3)` Gauss-Jordan elimination inside a neural module name.
3. **Host Capacity Matching:** Any parameter count added in separated `(e, d)` heads or `U` modules must match `PlasticCTMFastPW64` (`~193 KB`) within declared matched-parameter bounds (`<= +-5%` active trainable parameters during `SEAM-01` fits).
