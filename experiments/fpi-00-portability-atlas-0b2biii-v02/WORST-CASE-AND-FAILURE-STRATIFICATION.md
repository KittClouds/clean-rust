# Worst-Case and Failure Stratification

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

## 1. Systematic Failure Classification (Section 27 Taxonomy)

| Arm(s) | Failure Classes Triggered | Worst-Case Metrics & Localization |
| :--- | :--- | :--- |
| `G01 Raw` | `Coordinate mismatch`, `Operator incompatibility`, `Reader incompatibility` | `0.3209 / 0.3272` `Pop_C_Gn` acc; `PK_Incompat` margin `-0.000889` (`04->05`); action err `0.909 / 0.961`. |
| `G02..G04` Partial / Perm | `Coordinate mismatch`, `Operator incompatibility`, `Reader incompatibility` | `0.315–0.397` acc; missing either input or output side collapses to chance (`G03`/`G04`). |
| `G05` & `G06` Orth / ALS | `Coordinate mismatch` (`Gram diff 0.714 / 0.699`), `Operator incompatibility`, `Reader incompatibility`, `Functional degradation` | Action RMS err `0.481–0.516` (`>0.10`), reader full rel_frob `1.241–1.376`, `04->05` TV `0.278` (`-19.2 pp`). |
| `G07 NonorthGL` | **`Numerical instability`** | Hard-rejected before eval: `cond_out = 3.47M` (`04->05`) and `6.42M` (`05->04`) vs `cond_cap = 100.0` driven by `E_post` `eff_rank = 3.8`. |
| `G08 VecRidge` | `Span limitation` (`eff_rank 26.4/27.0`), `Reader incompatibility`, `Norm infeasibility` (`3/89` `04->05` Gn) | `full_256_rel_frob = 15.830 / 13.397`! Misses `256`-dim reader subspace completely off-manifold. |
| `G09` & `G10` (`05->04`) | **`Norm infeasibility`** (`2/89` `Gn`, `1/216` `K`; `1/54–3/54` `Pop B`), plus `Operator/Commutator non-equivalence` | Rejected `Pop_C_Gn` norms `4.389233` & `4.061357 > 4.0`; accepted items hit `0.0` contrast error (`0.5323` vs donor `0.5428`). |
| `G12 Shuffled` | Destruction negative control | `in_chk = 0.965 / 0.928`, `0.337 / 0.347` acc (pure chance). |
| Donor `G14` itself | `Partial acquisition failure` (upstream of transport) | Native frozen seeds solve `44.4% / 33.3%` (`Pop_C_K`) and `42.7% / 30.3%` (`Pop_C_Gn`) of episodes cleanly (at 100% query accuracy), while hard supports limit native ceiling to `~0.54–0.62`. |
