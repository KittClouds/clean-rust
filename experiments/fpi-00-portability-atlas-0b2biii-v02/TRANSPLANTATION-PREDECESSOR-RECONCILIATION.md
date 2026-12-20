# Transplantation Predecessor Reconciliation

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`  
**Predecessor Run:** `FPI-00-0B2BIII-TRANSPLANT-V01` (`Stage 0B.2B-III-T0`)

## 1. Reconciliation of `Stage III-T0` Baseline Findings

- `III-T0` established exact H0 same-checkpoint transplantation across `216` locked donor-recipient pairs (`PK_Compat`, `PK_Incompat`, `PG_Compat`, `PG_Incompat` — `54` pairs each, `27` undirected rule dyads in incompat splits).
- In `III-T0`, raw cross-seed transfer failed (`Pop B` stayed at chance), leaving open whether failure stemmed from: (a) a benign orthogonal basis rotation $O(16)$, (b) invertible coordinate skew $GL(16)$, or (c) fundamental non-isometric divergence in the learned update laws and reader maps.

## 2. How Camp III Resolves the `III-T0` Open Questions

| Open Question from `III-T0` | Camp III Resolution |
| :--- | :--- |
| Are `20261204` and `20261205` related by an orthogonal coordinate change on $(z, e_{\text{post}})$? | **No.** Exact sample Gram matrices fail orthogonal invariance by `71.38%` (`Z`) and `69.88%` (`E_post`), leaving `~48%–52%` held-out action RMS error under best `O(16)` Procrustes (`G05`). |
| Can an invertible nonorthogonal map (`GL(16)`) or empirical matrix map (`Ridge`) rescue operator alignment? | **No.** `G07` GL blows up numerically (`cond_in = 3,163 / 2,209`, `cond_out = 3.47M / 6.42M > 100` $\to$ rejected). `G08` Ridge (`66,048` params) hits only `0.421–0.474` acc and fails reader compat (`15.83 / 13.40`). |
| Can `Pop B` incompatible-operation controls be ported across seeds via reader compilation? | **Yes.** `G09` achieves `+0.2859` (`PK_Incompat`) / `+0.1378` (`PG_Incompat_Novel`) on `04->05`, and `+0.2108` / `+0.2713` on `05->04`, with `94.4%–98.1%` admissible coverage. |
| Did `Pop B` remain bit-exact and free of re-fitting leakage? | **Yes.** Identical `tp_pair_bundle.pkl` reused read-only; all `54 DEV_CONFIRM` rules remain untouched; strictly new unseen novel `G1` subset (`Pop_C_G_Novel_89`) added independently. |
