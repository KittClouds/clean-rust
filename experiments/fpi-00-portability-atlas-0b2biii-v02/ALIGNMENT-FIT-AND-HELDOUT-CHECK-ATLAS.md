# Alignment Fit and Held-Out Check Atlas

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`  
**Receipts:** Volume III JSONs (`#21..#29`)

## 1. Bidirectional Alignment Calibration (`Pop A_Fit = 629`) & Held-Out Validation (`Pop A_Check = 120`)

Every fitted map is strictly fit-only on `ALIGN_FIT` (`3.671875 CPU-s` in `04->05`, similarly bounded in `05->04`) and checked out-of-sample on rule-disjoint `ALIGN_CHECK` (`27` TRAIN rules):

| Mechanism | Dir | Fit Residual (`in / out / P`) | Check Residual (`in / out / P`) | Admissibility / Notes |
| :--- | :--- | :--- | :--- | :--- |
| `G02 Signed Perm` | `04->05` | `0.606038 / 0.299011 / —` | `0.613450 / 0.307405 / —` | Admissible ($\det = 1.0, \text{orth\_err}=0.0$) |
| `G02 Signed Perm` | `05->04` | `0.606038 / 0.305225 / —` | `0.613450 / 0.317705 / —` | Admissible ($\det = 1.0$) |
| `G05 Orth Procrustes` | `04->05` | `0.338639 / 0.188010 / 0.369344` | `0.351659 / 0.199189 / 0.341370` | $\text{orth\_err} \le 4.52\times 10^{-15}$; generalizes cleanly from fit to check |
| `G05 Orth Procrustes` | `05->04` | `0.338639 / 0.191917 / 0.349374` | `0.351659 / 0.205863 / 0.327990` | $\text{orth\_err} \le 4.97\times 10^{-15}$ |
| `G06 Matrix ALS (20)` | `04->05` | `— / — / 0.358524` | `0.358023 / 0.202518 / 0.330279` | Slightly lower `P` residual than `G05`, slightly higher latent error |
| `G06 Matrix ALS (20)` | `05->04` | `— / — / 0.339140` | `0.358023 / 0.209304 / 0.317334` | $\text{orth\_err} \le 5\times 10^{-15}$ |
| `G07 Nonorth GL` | `04->05` | `cond_in=3162.732`, `cond_out=3470535.242` | `0.218324 / 0.129048 / —` | **REJECTED (`cond > 100.0`)** |
| `G07 Nonorth GL` | `05->04` | `cond_in=2209.223`, `cond_out=6421516.724` | `0.184770 / 0.106407 / —` | **REJECTED (`cond > 100.0`)** |
| `G08 Vec Ridge` | `04->05` | `— / — / 0.121083` | `— / — / 0.162982` | Admissible ($\lambda=0.01418$, `eff_rank=26.40`, `66,048` params) |
| `G08 Vec Ridge` | `05->04` | `— / — / 0.110778` | `— / — / 0.159632` | Admissible ($\lambda=0.01287$, `eff_rank=27.04`) |
| `G12 Shuffled Orth` | `04->05` | Shuffled pairs | `0.965254 / 0.974632 / —` | Destruction negative control |
| `G12 Shuffled Orth` | `05->04` | Shuffled pairs | `0.928155 / 0.648997 / —` | Destruction negative control |
