# CAP-POLYGENESIS-a001 · Negative Results, Failure Modes & Boundaries

**Campaign:** `cap-polygenesis-a001`  
**Standing:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

In full compliance with the commission charter, every negative result, ablation loss, worst-performing habitat, and structural boundary is recorded first-class below.

---

## NR-01 · Fundamental Unidentifiability Extrapolation Bias (`H26_Unidentifiable_Equiv`)

- **Measurement:** `Direct_Sparse = 0.000` MAE vs `Champ0 = 3.733`, `Greedy = 3.716`, `Coop = 3.450`.
- **Mechanism:** In `H26`, two disjoint $8\times 8$ diagonal blocks are observed while the off-diagonal quadrants are 100% held-out (`is_test`). Because both a global rank-1 law and a block-diagonal law match the observed quadrants identically, any factor learner extrapolating full support assigns nonzero predictions to the unobserved zero cross-quadrants.
- **Boundary:** Observational equivalence classes cannot be disambiguated without cross-quadrant probes; future organisms require explicit abstention or uncertainty-gated extrapolation on unobserved off-diagonal blocks.

## NR-02 · Weak Secondary Scale-1 Sensitivity vs Zero-False-Birth Safety (`H00_S1` & `H03_S4`)

- **Measurement:** On `H00_S1_Shared_Law_Exc`, `Champ0` (`Clipped_Huber`) achieved `0.859` MAE vs `Lifecycle_No_Coop 0.547`, `Greedy 0.551`, and live `cap-frozen 0.000`. Similarly on `H03_S4`, `Champ0 = 0.789` vs `Greedy = 0.504`.
- **Mechanism:** Two compounding causes:
  1. The hardened out-of-sample binomial coherence gate (`d^2 >= 15*tot_b` + `MDL margin >= 16`) eliminated all false births on `S2` and `H23` (`0 / 3,413` holdout trials), but rejected weak `scale = 1` secondary factors when obscured by `±9` sparse exceptions on `Omega_B`.
  2. The DEV-selected generalist (`P3_Hillclimb_42`) evolved `Clipped_Huber` because Huber minimized global MAE across extreme-scale (`H14`, `scale = 37`) and clustered-corruption (`H11`) habitats, trading away quadratic sensitivity on weak `scale = 1` laws.

## NR-03 · Negative Interaction Between `CAP-POLY` Pair Coalitions and `CAP-TOPO` on Localizable Worlds (`H19`, `H07`, `H16`)

- **Measurement:**
  - `H19_Opposing_Cancel_Coop`: `Greedy_Single` (with `CAP-TOPO` local morphogenesis) achieved **`0.000` MAE** (`16/16` exact!), whereas `Champ0` (`CAP-POLY + CAP-TOPO`) achieved `0.612` MAE (`8/16` exact).
  - `H07_N64_Rank6_Local_Glob`: `Greedy = 0.444` vs `Champ0 = 1.119`.
  - `H16_Equal_Strength_Comp`: `Greedy = 0.075` vs `Champ0 = 0.462`.
- **Mechanism:** In Preflight **G11** (where `CAP-TOPO` was disabled to test pure global rank-1), `CAP-POLY` crushed global greedy (`16` vs `200`, 12.5× better). When `CAP-TOPO` IS enabled, however, `H19`'s cancelling pair $f_0 + f_1$ is equivalently two disjoint $8\times 8$ local blocks that `CAP-TOPO` extracts cleanly to `0.000` MAE! On 8/16 seeds, `CAP-POLY` committed a full-support cancelling pair with 1–2 noisy bits in $\Omega_A$ *before* `CAP-TOPO` could extract the cleaner disjoint local blocks. Similarly on `H07` (6 overlapping factors), premature pair commitment introduced partial cross-talk relative to sequential extraction.
- **Lesson:** Cooperative pair admission should only preempt single-factor extraction when the pair achieves strictly superior **out-of-sample $\Omega_B$ MDL** over *both* global AND local-morphed (`CAP-TOPO`) singletons — not merely over global singles!

## NR-04 · Severe Observational Sparsity & Missing Subspaces (`H09_Low_Obs_10pct`, `H21_Missing_Rows_Cols`)

- **Measurement:** `H09` (90% unobserved): `Champ0 = 3.914` vs `Direct = 4.991` (best arm, but still high residual error). `H21` (entire rows 14–15 and cols 14–15 unobserved): `Champ0 = 2.904` vs `Direct = 4.052`.
- **Boundary:** Under 10% sampling on $N=32$ ($\approx 3.2$ obs/row total, $\approx 1.6$ in $\Omega_A$), ternary rank-1 sign recovery approaches the information-theoretic percolation threshold; completely unobserved rows/columns are fundamentally unidentifiable from matrix entries alone.

## NR-05 · Over-Capacity Slot Contention (`H24_Over_Capacity_Slots`) & Extended-Absence Pressure (`H25`)

- **Measurement:** `H24` (8 planted laws under tight slot caps): `Champ0 = 3.043` vs `Lifecycle_No_Coop = 2.626`. `H25` (recurrence after 2 intervening regimes): `Champ0 = 1.204` vs `Lifecycle_No_Coop = 0.567` (and `Coop_No_Lifecycle = 3.809`).
- **Mechanism:** While `CAP-CUSTOS` shelving/waking delivered a 3.16× win over `Coop_No_Lifecycle` on `H25` (`1.204` vs `3.809`), LRU sheltered eviction under heavy multi-factor turnover (`H24`, `H25`) still evicts useful historical factors when active + sheltered slots saturate `POLY_MAX_F = 16`.

## NR-06 · Large Irregular Scales (`H14_Irregular_Scales`)

- **Measurement:** `Champ0 = 8.030` MAE (4.68× better than `Direct 37.584` and 2.12× better than `Joint_LR 17.051`), but still leaves `8.030` MAE due to the `±95` sparse exceptions interfering with the tertiary `scale = 7` local block.

## NR-07 · Missing Donor Archive (CAP V4)

- Pylara's CAP V4 dual-pool source file does not exist on disk or in ORRÆNIX R02; all dual-pool behavior reported here is newly implemented in `cap-polygenesis-a001` and must not be attributed to an external V4 file.
