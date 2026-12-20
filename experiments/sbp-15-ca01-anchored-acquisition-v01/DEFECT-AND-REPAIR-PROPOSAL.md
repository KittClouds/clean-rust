# DEFECT AND REPAIR PROPOSAL (`Stage P4 Transport Recurrence · FIREFLY XVII CA-1`)

- **Campaign:** `sbp-15-ca01-anchored-acquisition-v01`
- **Status:** Affected `P4` transported-audit lane **HALTED**; original freeze and EVAL outputs **100% PRESERVED**. No unapproved rerun executed (per Section 7 Exposure & Repair Discipline).

## 1. Root Cause (`src/stage_p4_dim3.py` Lines 108–110)
In `_run_d3_episode_chain`:
```python
    for i in range(1, K):
        Ls.append(ref_b_matmul(Ps[i], ref_b_inv(Rs[-1], 3), 3))
        Rs.append(ref_b_inv(Ls[-1], 3))
```
Appending `Ls.append(...)` **before** computing `Rs.append(ref_b_inv(Ls[-1], 3))` evaluated `R_i = inv(L_i)` instead of the required recurrence `R_i = inv(L_{i-1})` (compare `src/stage_p3_correction.py` line 29, which correctly indexed `Ls[i - 1]` and achieved `0` disagreements across all `15,552` singles + `85,536` pairs).

## 2. Exact Blast Radius
- **Unaffected Stages (100% Preserved & Valid):**
  - `Stage P0` (`Ref A == Ref B == Ref C`, `GL(2,2)=6`, `GL(3,2)=168`, isolation, `60 DEV`): `0` disagreements (`Gate_CA1_A = True`).
  - `Stage P1` (`1,296` `d=2` reciprocal chains, `R0..R8`, donor-off): `1,296/1,296` exact (`Gate_CA1_B_d2 = True`, `Gate_CA1_C = True`, `Gate_CA1_D = True`).
  - `Stage P2` (`216` classes, partial rank `N(d,r)`, cut edges, `60` singular): `100%` exact (`Gate_CA1_E = True`).
  - `Stage P3` (`6,480` wrong anchors, `15,552` singles, `85,536` pairs, `Tick 0-9`, `C0-C4`, `P3.8` missing archive): `0` audit set disagreements, `0` integrity violations (`Gate_CA1_F = True`, `Gate_CA1_G_d2 = True`, `Gate_CA1_H = True`).
  - `Stage P4` Non-Transport Metrics (`120/120` `core` + `120/120` `K=8` reciprocal exact, centralized exact, donor-off exact, wrong-anchor propagation & correction, partial ranks `[168, 24, 4, 1]`): all `120/120` exact!
- **Affected Metric:**
  - `Stage P4` `audit_sets_ok`: **`2 / 120`** episodes passed (accidentally only when `L_1 == P_1 == I`), leaving `118 / 120` failing `surv_red_world == surv_red_trans` -> **`Gate_CA1_G_Collective_Correction = False`**.

## 3. Proposed Amended Repair (`Pending Owner Authorization`)
1. Fix lines 108–110 in an amended branch (`sbp-15-ca01-anchored-acquisition-v02` or owner-authorized fresh `d=3` evaluation):
   ```python
   for i in range(1, K):
       Li = ref_b_matmul(Ps[i], ref_b_inv(Rs[i - 1], 3), 3)
       Ri = ref_b_inv(Ls[i - 1], 3)
       Ls.append(Li)
       Rs.append(Ri)
   ```
2. Generate completely fresh independent `d=3` EVAL streams (`world="p4_core_v2"`, `world="p4_depth8_v2"` or amended seeds) without touching the preserved `v01` freeze or `P0–P3` exhaustive tables.
