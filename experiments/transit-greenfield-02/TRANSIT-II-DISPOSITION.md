# TRANSIT · GREENFIELD II · Terminal Scientific Disposition

**Disposition:** `TRANSIT_GREENFIELD_II_COMPLETE_SCOPED` (`proposed-evidence`, DEV-only, non-promoted; `GF-I`, `Orbital`, `Phoenix`, `ORRÆA`, and sealed `H1` untouched).

## Hypothesis Scorecard (`S01..S09`)

| ID | Verdict | Summary Evidence |
| --- | --- | --- |
| **S01** | **CONFIRMED** | `M3` lifts `Hit@1` `0.021 -> 0.500` (Gemma) & `0.021 -> 0.729` (Jina) vs global `M2`; `orthogonal_shared` reaches `1.000`. |
| **S02** | **CONFIRMED (REGIME-BOUND)** | Contractive Gemma `M4` lifts `0.500 -> 0.604` (broad feasible intervals `75%..90%`); `orthogonal_shared` already gets `1.000` at `kappa=1`. |
| **S03** | **CONFIRMED** | `SharedSubspacePath` matches sequential 4-hop to `< 1e-12` (`53.2 KiB` state, `31.3 us` M4 prep / `292.1 us` E2E TQ4). |
| **S04** | **CONFIRMED** | Disjoint `E1 / E2` breaks telescoping (`gap 0.043..0.079`) yet hits `0.604..1.000` (same-space) and lifts zero-shot heterogeneous `Gemma->Jina` (`R@10 0.375 -> 0.625`). |
| **S05** | **CONFIRMED** | Swapping 2-hop order drops `M4 Hit@1` `0.750 -> 0.500` (Gemma) and `0.812 -> 0.688` (Jina `rot2`). |
| **S06** | **STRONGLY CONFIRMED** | Single-vector `M5` achieves `1.000` 2-hop (`0.958` 3-hop Gemma) at `263.0 us` E2E TQ4, eliminating shortlist failure (`0.000`). |
| **S07** | **CONFIRMED WITH N~P BOUNDARY** | Rejects duplicates `0.00` vs `0.40..1.00` naive, cuts `emp_mse_L` `-36.8%` on `gf2_observatory` (`0.0452` vs `0.0561` indep), needs `N_cal > P` shrinkage when `N_cal` is small. |
| **S08** | **CONFIRMED** | Keeps `Hit@1 = 1.000` across `0%..100%` edge masking (`gf2_observatory`), lifts masked `kammi_produced` `R@10` `0.364 -> 0.614` (`Jina 0.545 -> 0.705`) & `ast_child_to_parent` `2.73x`. |
| **S09** | **CONFIRMED** | Both `M5` (`263.0 us`) and `M4` (`292.1 us`) run inside the unmodified `.b4.phxq1` `TQ4` substrate (`258.7 us` bare scan). |
