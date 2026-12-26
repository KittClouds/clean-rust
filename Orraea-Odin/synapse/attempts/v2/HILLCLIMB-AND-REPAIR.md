# SYNAPSE-a001 & Ω-v2 · Repair, Rescue & Hill-Climb Lineage

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only_self_audit`.

| Lineage | Parent | Defect / Opportunity | Action | Result |
| --- | --- | --- | --- | --- |
| `SYN-A001-R01` | Initial `cli_a001/main.odin` | 3 unused loop variables `q` under `-vet -warnings-as-errors` | Renamed `q` → `_` | Build clean, `9/9` `verify_syn.py` PASS |
| `SYN-V2-R01` | Initial `v2/syn_v2.odin` (`Ω01`/`Ω05`) | Weights `v in [-7,+7]` × constant column scale quantized **losslessly** (`role_q_1p_bp = 0`) | Changed to realistic INT8-scale `v in [-127,+127]` producing nonzero residual `E != 0` | Exposed real NMSE (`50 bp → 7 bp`), revealed `col 7` overlap |
| `SYN-V2-R02` | `SYN-V2-R01` (`Ω01`) | Outlier index `7` lay inside high-scale column block `[0, 32)`, causing accidental `1/5` overlap for `weight_only_p2` | Moved outlier index `7 → 37` (matching comment & R2 disjoint design) and outlier amplitude `32 → 48` | **`weight_only_p2 = 21 bp (0/5)` vs `act_weighted_p2 = 12 bp (5/5)`** (`5/5` `verify_v2.py` PASS) |
| `SYN-V2-O06` | `SYN-V2-R02` (`Ω06`) | Hypothesis: NAF `-33%` bit sparsity also speeds early-exit pruning | Implemented exact `INT8` NAF recoding + `NAF_MAX[b]` bounds | Confirmed `-30.57%` active bits (`711/1024`), discovered symmetric-bound trade-off (`66,922` vs `60,799` planes) |
