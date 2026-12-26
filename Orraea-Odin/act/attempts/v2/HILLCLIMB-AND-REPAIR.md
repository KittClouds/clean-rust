# ACT-a001 & Ω-v2 · Repair, Rescue & Hill-Climb Lineage

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only_self_audit`.

| Lineage | Parent | Defect / Opportunity | Action | Result |
| --- | --- | --- | --- | --- |
| `ACT-A001-R01` | Initial `cli_a001/main.odin` | `sobol64_max_err = 4,032` (missing `× 64` rescale from `popcount [0..64]` back to `a*b [0..4096]`) | Rescaled `sp * 64` and `cp * 64` | **`sobol64_max_err = 135 (3.296%)`** vs correlated **`1,024 (25.0%)`**; `9/9` `verify_act.py` PASS |
| `ACT-V2-R01` | Initial `v2/act_v2.odin` (`Ω05`) | Group-scale check divided by `64×64` instead of `64` (`global=8,318` vs `group=10,439`) | Corrected inverse scale `pop * S^2 / 64` | **`global=132,810 → group_scaled=214` (`620.6×` improvement)**; `6/6` `verify_v2.py` PASS |
| `ACT-V2-O01` | Sobol 6-bit Van der Corput base (`8,975`) | 4,000-swap native Odin PDS hill-climb (`51` accepted) | Minimized `D_8+D_16+D_32+D_64` | **`[746, 448, 320, 135]` (`sum = 1,649`, `5.44×` better!)** |
| `ACT-V2-O04` | Pass II `uniform_stage` (`36.00%` / `0%` random) | Implemented single-branch `oda_marginal_gain` backward controller | Exact 1-step certified shrinkage lookahead | **`62.05%` large_margin, `38.02%` near_boundary, `15.33%` random** (`0` mm), controller wall logged (`7,109 vs 923 us`) |
