# Proposed Next Expedition (`DESIGN_ONLY`)

**Proposed Candidate:** `FPI-00-0B2BIII-DYNBRIDGE-OR-H2-DESIGN-V01` (`DESIGN_ONLY`, `execution_authorized: false`, `Qualification: HOLD`)

## Why III-H1 Reframes the Upstream Target

In **Camp III (`H0`)**, exact reader compilation (`G09`/`G10`) succeeded (`0.607 / 0.529`), leading naturally to asking whether **`G10` (`Hybrid`)** suffices for post-transplant **`H1`** continuation.  
**Stage `III-H1` has now answered that cleanly:**
- On the **same host (`H01`, `H02`)**, clean `P` (even `p_vis` alone!) continues learning strongly (`+22–32 pp` gain), with `H01`'s true nullspace offering `+0.02–0.03` nat proper-loss calibration edge.
- Across **independently trained seeds (`X01`–`X04`)**, **static H0 reader compilation (`X01`/`X02`) suffers catastrophic closed-loop interference (`acc 0.21–0.29 < Frozen/Empty`)** because `P` must sit inside the recipient's **recurrent core-to-update manifold (`proj_z -> P z -> gru_obs -> out_head -> w_e`)**, NOT merely satisfy `A_R p + c_R`! Even `X02` Hybrid's `-0.125` nat improvement over `X01`/`X03` cannot overcome incompatible `proj_z -> P z` closed-loop feedback — whereas `X04 (G05)` reaches `0.427–0.456`.

## Three Prospective Options Subject to Owner Commission (`DESIGN_ONLY`)

1. **Option 1 — Core-Coupled Dynamical Alignment + Dual Constraint (`H0 + H1` Joint Program):** Seek constrained maps preserving BOTH `A_R P = A_D P_D` (immediate execution) AND recipient core-readout compatibility `W_{obs,P} (P z) \approx W_{obs,P} (G_{out} P_D z_D)` — without weight fine-tuning!
2. **Option 2 — Stage `III-C` Minimal Adaptive State (Same-Host Only first):** Investigate `p_adaptive = p_vis + Pi_future p_null` inside single frozen checkpoints where `Class P1` continuation already succeeds.
3. **Option 3 — Stage `III-H2` Revision / Coexistence (`Separate Branch`):** Deferred independently.
