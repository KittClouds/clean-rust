# FROZEN EXPERIMENTAL DESIGN (`FIREFLY XV · SBP-13`)

- **Campaign:** `sbp-13-memory-of-learning-v01`
- **Status:** `UNEXPOSED_PRE_EVAL` (All simulation and deliverable-compiler scripts hashed prior to EVAL execution)
- **Frozen At (UTC):** `2026-12-03T06:42:52Z`
- **Primary Vault Cap:** `4096 B` persistent / `8192 B` peak (`E7` stress `2048 B / 4096 B`)
- **Statistical Contract:** `df=4`, `t_two=2.776445`, `t_one=2.131847`

## DEV-Selected Stage E Configurations

| Arm | Selected Config | DEV Joint Success | DEV Mean MSE | DEV Persist B | DEV Peak B |
|---|---|---:|---:|---:|---:|
| continuity_capsule | `{"alpha": 0.01}` | 1.0000 | 0.00000 | 3700 | 5748 |
| ctx_packed_ridge_fp32 | `{"alpha": 0.01}` | 1.0000 | 0.00000 | 3700 | 5748 |
| ctx_packed_ridge_fp64 | `{"alpha": 0.01}` | 0.0000 | 0.60000 | 2928 | 7024 |
| ctx_map_nlms_bank | `{"eta": 1.0}` | 0.0000 | 0.14151 | 640 | 640 |
| replay_bank | `{"eta": 1.0, "replay_cap": 8}` | 0.7500 | 0.03276 | 3680 | 3680 |
| stats_plus_receipts | `{"alpha": 0.01}` | 0.0000 | 0.80000 | 4008 | 5348 |
| shared_nlms | `{"eta": 0.1}` | 0.0000 | 0.85677 | 256 | 256 |
| frozen | `{}` | 0.0000 | 1.00000 | 160 | 160 |
| joint_full_history_diag | `{"alpha": 0.01}` | 1.0000 | 0.00000 | 3700 | 5748 |

## Frozen Source SHA-256 Registry

| Script | SHA-256 |
|---|---|
| `build_sbp13_deliverables.py` | `ce4ad20385abe894d7bc614775f04345afc915c780ecd226550d260f41eec905` |
| `calibrate_and_freeze.py` | `8516c2fee3ee2d167f8de69353000092c91efa6738a8fb9880512e7960f1e438` |
| `sbp13_common.py` | `438d1707cf913a19bae7fef0f6ad5741c51f86974f940a61e5618aa2b2064597` |
| `stage0_sbp13.py` | `41d07997ffb613d642ddafebe2b8a54863f7984d39a6520d649c0c8b5cb55753` |
| `stage_a_adaptive_potential.py` | `2b913f232e504e605165a8761937819c9900390e1896c46ed79af70ed7b490fe` |
| `stage_b_survival_and_age.py` | `a8c527c9fdffd90be0a9651f8e9805a646ed34abb2b627e655af64c186c34614` |
| `stage_c_geometry_continuity.py` | `d874d8943472ac634440593f7c36323685f793265c92ab12c44418bc7a278e4d` |
| `stage_d_evidence_authority.py` | `31b6eb1531cf27b84115880e3ba691258bedd0a1e0e139dbd997d1caeec09d80` |
| `stage_e_continuity_vault.py` | `f5113cc9962a52f2b29c0107366e0680c96608a1c5bec3ba89345b1173f438d9` |
