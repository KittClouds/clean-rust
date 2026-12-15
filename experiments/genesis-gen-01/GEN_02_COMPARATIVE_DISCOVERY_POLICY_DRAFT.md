# GEN-02 · Comparative Discovery Policy & Experimental Governance Draft (`DESIGN_ONLY`)

**Policy ID:** `GEN-02-DISCOVERY-POLICY-DRAFT-V01`  
**Status:** `DESIGN_ONLY` (`execution_authorized: false`)  
**Central Research Question (White Whale III):** Does iterative selection of computational transformations under explicit generalization pressure (**`OPT-GEN`**) produce stronger transferable competence on genuinely unseen environments (`G-E` / `G-F` prospective qualification) than ordinary development-performance hill climbing (**`OPT-DEV`**), when both share the **identical candidate pool, supervision budget, and resource ceilings**?

---

## 1. Strict Symmetry Between `OPT-DEV` and `OPT-GEN` Arms

Both trajectories start from the exact frozen ancestor **`M00_IDENTITY_INCUMBENT`** (`QPS V2.01`, `4daf48d04c`) and execute identical outer optimization budgets:

| Symmetry Constraint | `OPT-DEV` (Incumbent Baseline Hill Climber) | `OPT-GEN` (Transfer-Aware Generalization Hill Climber) |
| :--- | :--- | :--- |
| **Permitted Transformation Pool** | Exact same `13` candidates in `GEN_01_CANDIDATE_TRANSFORMATION_POOL.json` (plus `M00_IDENTITY_INCUMBENT`) | Exact same `13` candidates in `GEN_01_CANDIDATE_TRANSFORMATION_POOL.json` (plus `M00_IDENTITY_INCUMBENT`) |
| **Iteration / Trajectory Horizon** | Bounded $T \le 5$ greedy composition rounds (`depth <= 5`) | Bounded $T \le 5$ greedy composition rounds (`depth <= 5`) |
| **Proposal Opportunities per Step** | Evaluates exact same candidate batch at round $t$ | Evaluates exact same candidate batch at round $t$ |
| **Unchanged-Parent Option (`M00`)** | Always legal; selected whenever no candidate clears net acceptance & regression gates | Always legal; selected whenever no candidate clears net acceptance & regression gates |
| **Compute & Latency Ceilings** | `p95 <= 3.0 * 29.6 us` (`88.8 us`), `IndexBytes <= 2.0x`, `0` warm alloc growth | `p95 <= 3.0 * 29.6 us` (`88.8 us`), `IndexBytes <= 2.0x`, `0` warm alloc growth |
| **Prospective Holdout Access** | **ZERO access** (`PROSPECTIVE_QUAL_FROZEN` untouched until terminal freeze!) | **ZERO access** (`PROSPECTIVE_QUAL_FROZEN` untouched until terminal freeze!) |

---

## 2. Asymmetric Supervision Surfaces & Anti-Leakage Rules

| Partition Role | `OPT-DEV` Sees? | `OPT-GEN` Sees? | Purpose |
| :--- | :---: | :---: | :--- |
| **`ORDINARY_DEV_V02` (`G-A`, `G-B`, `G-C`)** | **Yes (Selection Primary)** | **Yes (Ancestor Anchor Only)** | Checks in-distribution competence & prevents `G-A` collapse |
| **`TRANSFER_DEV_V02` (`G-C`, `G-D`, held-out structural/flood/draft families)** | **NO (Blinded)** | **Yes (Transfer Selection)** | Drives generalization selection (`OPT-GEN`) vs blind `OPT-DEV` |
| **Fresh `GEN-02` Held-Out Cleanroom `G-E` & Tier 2 `G-F` (`PROSPECTIVE_QUAL_FROZEN`)** | **NO (Terminal One-Shot)** | **NO (Terminal One-Shot)** | Unbiased single-use prospective qualification after BOTH freeze! |

*Mandatory Leakage Guard:* Any environment generator family placed in `TRANSFER_DEV` for `OPT-GEN` selection MUST be strictly family-disjoint and template-disjoint (`0` 5-gram query/passage overlap) from `ORDINARY_DEV` AND from `PROSPECTIVE_QUAL_FROZEN`. Neither trajectory ever views candidate receipts on `PROSPECTIVE_QUAL_FROZEN` before terminal freeze!

---

## 3. Experimental Selection Policy, Multi-Endpoint Visibility & Normalization

**Epistemic Disclaimer:** Any composite objective defined below is an **experimental selection policy** used strictly to rank candidate moves within `GEN-02` — NOT a claimed universal measure of generalization. Final scientific comparisons ALWAYS display all five primary endpoint dimensions separately alongside cluster-bootstrap CIs and Holm–Bonferroni `p`-values.

### 3.1 Normalized Objective Vectors (Never Collapsed Permanently)
At step $t$, let $S_{\text{eval}}$ be the arm's authorized selection split (`ORDINARY_DEV_V02` for `OPT-DEV`; `ORDINARY_DEV_V02 ∪ TRANSFER_DEV_V02` with explicit `min(G-A)` floor for `OPT-GEN`). Compute family-macro means across five normalized components $\in [0, 1]$:
1. $E_{\text{comp}}$: Family-macro `WitnessSetComplete@budget`
2. $E_{\text{rank}}$: Family-macro `nDCG@10`
3. $E_{\text{sens}}$: `true_bag_identical` structural sensitivity `both_top1_rate`
4. $E_{\text{excl}}$: `0.5 * stale_evidence_exclusion_rate + 0.5 * (1 - SemanticFoilTopKRate@budget)`
5. $E_{\text{cost}}$: Resource penalty $\max\!\big(0,\; \frac{\text{p95}}{\text{3.0}\cdot \text{p95}_0} - 0.33\big) + \max\!\big(0,\; \frac{\text{IndexBytes}}{\text{2.0}\cdot \text{IndexBytes}_0} - 0.50\big) + \lambda_k \cdot |\text{active\_edits}|$

**`OPT-DEV` Selection Objective (Experimental):**
$$J_{\text{DEV}}(c) = 0.40\, E^{\text{ord}}_{\text{comp}}(c) + 0.30\, E^{\text{ord}}_{\text{rank}}(c) + 0.15\, E^{\text{ord}}_{\text{sens}}(c) + 0.15\, E^{\text{ord}}_{\text{excl}}(c) - E_{\text{cost}}(c)$$
*(Optimizes in-distribution development competence on `ORDINARY_DEV_V02`, penalized by edit complexity $\lambda_k = 0.01$ per candidate.)*

**`OPT-GEN` Selection Objective (Experimental):**
$$J_{\text{GEN}}(c) = 0.35\, E^{\text{tx}}_{\text{comp}}(c) + 0.25\, E^{\text{tx}}_{\text{rank}}(c) + 0.20\, E^{\text{tx}}_{\text{sens}}(c) + 0.20\, E^{\text{tx}}_{\text{excl}}(c) - 0.50\, \max_{T} \text{GenGap}^+(T) - E_{\text{cost}}(c)$$
where $\text{GenGap}^+(T) = \max(0,\; M(G\text{-}A) - M(T))$ penalizes severe performance drop-offs relative to baseline `G-A`, **ONLY** subject to passing the ancestor & parent floors below (`0` credit for narrowing `GenGap` by degrading `M(G-A)`!).

---

## 4. Parent Retention, Ancestor Floors, and Stopping Rules

A candidate $c$ at round $t$ with parent $p_{t-1}$ and frozen ancestor $M_{00}$ is **DISQUALIFIED** (reverting to `M00_IDENTITY_INCUMBENT` parent retention) if ANY holds:
1. **Competence Preservation Violation:** Violates any floor in `GEN_01_COMPETENCE_PRESERVATION_CONTRACT.md` relative to $M_{00}$ (including `G1` ID specificity, `G4`, `G5_BOILERPLATE_LENGTH`, invariance flip $> 0$, or `G2` adjacent/nonadj/cond/negscope sensitivity loss).
2. **Parent-Relative Non-Collapse Violation (`R6`):**
   - $E^{\text{ord}}_{\text{comp}}(c) < E^{\text{ord}}_{\text{comp}}(M_{00}) - 0.02$ OR $E^{\text{ord}}_{\text{rank}}(c) < E^{\text{ord}}_{\text{rank}}(M_{00}) - 0.02$ (`G-A` anchor must hold!).
   - Worst-family / $\text{CVaR}_{0.20}$ tail drops $> 0.05$ relative to parent $p_{t-1}$ without offsetting cross-axis gain cleared by `M01`–`M06` gate.
3. **Observability Boundary Hygiene Gate:** `L2` observability-extended candidate `M06.1` (which requires validity metadata) is evaluated in a **declared extended bracket** and NEVER allowed to masquerade as a metadata-free `L0/L1` win against metadata-blind baselines.
4. **Resource Ceiling Violation:** Any packet violates `p95_us > 88.8 us` (`3.0x` GEN-00 v02 `29.6 us` baseline), `IndexBytes > 2.0x` parent index bytes, or `warm_allocations_grew_count > 0`.
5. **Deterministic Early Stopping Rules:**
   - Stop immediately if best net marginal improvement $\Delta J < 0.005$ over retained parent `p_{t-1}` (selecting unchanged-parent `M00`).
   - Stop at horizon $T = 5$ edits max.

---

## 5. Resource Reference Baseline & Scaling Discipline (`GEN-00 v02`)

Measured developmental reference from `research:genesis-gen-00-tier1-calibration-v02` (`art_fc344156029acc49`):
- **Latency (`486` admitted queries):** `p50 = 4.7 µs`, `p95 = 29.6 µs`, `p99 = 43.7 µs` (`0` warm allocations grew across `19,440`+ warm search calls).
- **Index Footprints (`IndexBytes`):** `266,200` B (`ORDINARY_DEV_V02`, `456` docs), `656,940` B (`TRANSFER_DEV_V02`, `968` docs), `1,120,847` B (`DIAGNOSTIC_G_E_V02`, `472` docs).
- **Peak RSS:** `9.31 MB`..`13.59 MB`.
- **Scaling Guard (`GEN-01 §8`):** All timings reflect `500–1,000`-passage procedural corpora with cache-warm RAM arrays (`<= 1.12 MB`). `GEN-02` MUST benchmark candidate-depth scaling (`k in {10, 24, 32}`), tail `p99` jitter, warm allocation invariance, and posting-list `IndexBytes` growth (`M04` compound/morph fanout) separately on larger stress fixtures (`>= 10k` passages) before making any industrial-scale latency claims!
