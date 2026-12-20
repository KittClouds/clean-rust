# INFORMATION-ACCESS-MATRIX · `CLAUDIA-GF-A02`

| Component / Arm | Permitted Inputs | Forbidden Inputs | Training Population (When `OWNER:GO` Granted) | Privileged Supervision Disclosure |
|---|---|---|---|---|
| **Frozen Recipient `ORG-02->03`** | Public `g` (`nf [34]`, `e_ep [39]`) + donor `TPSeamOutput` + batch `b` | Target labels `y_*`, scorer metadata `b*_meta`, `DEV`/`TEST`/`TRANSFER`/`SEALED` | None (strictly frozen checkpoints) | `ORDINARY_PUBLIC_ONLY` |
| **Frozen Donors (`TPv2`, `TPv3`, `S3`)** | Public batch `b` (excluding `y_*`), shared ephemeral `ids` | `y_*`, target-mutated tensors, scorer hints | None (frozen checkpoints or deterministic `S3`) | `ORDINARY_PUBLIC_ONLY` |
| **Exp 01 Random & Ablation Arms (`S1..S6`)** | Public batch `b`, `ids` | Full oracle answer injection into seam (`oracle` answers blocked as features) | None | `ORDINARY_PUBLIC_ONLY` |
| **Exp 03 Label-Free Adapter (`I1..I5` Alignment)** | Donor `TPSeamOutput` + Native `E1` `ORG-01` `TPSeamOutput` on `TRAIN_fit` | Any `y_*` task target label, any `DEV` split | Family-disjoint `gf_curriculum:TRAIN` (`TRAIN_fit` / `TRAIN_val` only) | `TEACHER_SEAM_ALIGNMENT_TRAIN_ONLY` (explicitly separate from target-supervised) |
| **Exp 03 Target-Supervised Adapter / Local Adaptation (`I3..I7`)** | `TRAIN_fit` `b`, `ids`, `y_clause`/`y_q`/`y_perm`/`y_*_conflict` | Any `DEV` / `DEV_FRESH` split | `TRAIN_fit` -> `TRAIN_val`, `<= 25k` (`<= 50k` local), `<= 1,000` updates | `TRAIN_TARGET_SUPERVISED` (must be compared against random-donor & public-input-only controls) |
| **Exp 04 Fresh Structural Families (`DEV_FRESH`)** | Public schema `tok, c_type, c_role, c_ent, q, n_ent` matching `gf_abi.py` | Privileged hints or non-public generator shortcuts | Strictly separated `TRAIN` / `DEV_TUNE` / `DEV_FRESH`; exposure logged sequentially | `ORDINARY_PUBLIC_ONLY` (prospectively separated structural families) |
