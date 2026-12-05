# Resource, Norm-Budget, Preservation & Lifecycle Economics Contract (`FPI-SEAM-00`)

> [!IMPORTANT]
> **Status:** `ARCHITECTURE_DESIGN_ONLY` · `execution_authorized: false` · `Qualification: HOLD`. Byte sizes below are prospective architectural estimates (`not` executed runtime measurements).

## 1. Independent Norm & Capacity Budgets (`||e|| <= C_e`, `||d|| <= C_d`)

In legacy `PlasticCTMFastPW64`, shared clipping `P^+ = min(1, 4 / ||P_tilde||_F) P_tilde` coupled preservation and development: `r^+ = s[(1-\lambda) A p + A \delta p] + c`. Under `FPI-SEAM`:
- Execution updates enforce `||e^+||_2 <= C_e` (or exact simplex/softmax normalization for categorical `e`) **independently** of `d`.
- Developmental updates enforce `||d^+||_2 <= C_d` **exclusively on `d`** (`d^+ = d_tilde * min(1, C_d / ||d_tilde||_2)`): zero global rescaling of `e` when `d` saturates!

## 2. Explicit Preservation Contract (Beyond Separate Budgets)

> **Critical Design Invariant:** Separating `||d|| <= C_d` from `||e|| <= C_e` eliminates spurious norm-clip shrinkage of settled `e`, **but does NOT automatically protect acquired functionality.** A misguided lawful update `(e^+, d^+) = U(e, d, xi)` can still overwrite resolved execution predictions directly via `\Delta e`!

Therefore, `FPI-SEAM` specifies an explicit two-tier preservation guard:
1. **Determined-Confidence Attenuation (`SEAM-01..04`):** `d` tracks excitation/certainty per canonical mode; when source-time certainty exceeds threshold or predicted update conflicts with previously high-confidence predictions inside invariant constraints, `U` routes residual adjustment into compatible free coordinates or down-weights `alpha`.
2. **Future Explicit Projection Guard (`SEAM-05 / H2` Deferred):** Project candidate `\Delta e` onto the tangent nullspace of locked protection queries `Q(e, x_prot)` ONLY when feasible (`||proj|| <= C_e`), reserving multi-function `H2` coexistence strictly for `SEAM-05`.

## 3. Complete Lifecycle Cost Accounting Schema (Refusing False `104 B` Organ Claims)

| Cost Component | `PlasticCTM` Native (`III-C`) | `C-PCA_k16` Dormant (`III-C` Measured) | `SEAM-A/B` (`40-60B e`, `d=16`) Prospective | `SEAM-C` (`243`-Joint `972B e`, `d=16`) Prospective |
|---|---:|---:|---:|---:|
| **Dormant Acquired Payload** (`coeff + header`) | `1,052–1,088 B` | `132 B` (`168 B` w/ G1) | `~132–156 B` (`e+d+meta`) | `~1,064–1,100 B` |
| **Active Acquired State in RAM** | `1,024 B` (`P`) | **`1,024 B`** (decoded `P`) | **`~104–124 B`** (`e+d` directly!) | **`~1,036 B`** |
| **Shared Basis / Projection Tables** | `0 B` | `16,384 B` (`U_16`) + `10,240 B` (`V`) | **`0 B`** (no PCA table!) | **`0 B`** |
| **Update Operator `U` + Core / Host Adapter** | `~193,088 B` frozen | `~193,088 B` frozen | Sized & capped matched (`<= ~200 KB` budget) | Sized & capped matched |
| **Temporary Scratch RAM during `U` / `Q`** | `h(256 B) + M(384 B)` | `h(256 B) + M(384 B)` | To be benchmarked directly in `SEAM-01` | To be benchmarked directly |
| **Exact `GF(3)` Incumbent (`30 B`)** | `30 B` + RREF loop (`0.02–0.06 s`) | Comparator only | Comparator only | Comparator only |

**Honest Accounting Rule:** Dormant payload compression (`104 B` in `III-C`) never excuses underbilling shared decoders, `U` operator weights, or active host adapter memory. Notice `SEAM-A/B` potentially reduces **active** working state from `1,024 B` -> `~104–124 B` **without a `16,384 B` shared basis**, pending empirical measurement in `SEAM-01`.
