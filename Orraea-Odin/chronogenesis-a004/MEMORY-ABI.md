# ANAMORPHOSIS (`chronogenesis-a004`) · Memory ABI & Evidence Separation

## 1. Operation Roster (`P0..P10`)

| ID | Operation | Native Donor (Stage A/E) | Reduced GPU Model (Stage B–D, F) | Billed Subledger |
|---|---|---|---|---|
| `P0` | Unprotected retention | Raw byte | `tier 0` (1 B, 0 `C_S`, 100% loss on fault) | `C_S = 0` |
| `P1` | Detect and discard | Parity / seal check | Corrupt check → drop to reacquire | `C_V` |
| `P2` | Compact redundancy | `holotsugi-qst` (4 B, d=12) | `tier 1` (4 B TMR/4B code, cheap `C_S`, catches single faults) | `C_S, C_V, C_H` |
| `P3` | Multi-PAL | `pal-mem-stack-a001` + `palindromia` | `tier 2` (3-bank reversible vote; survives single-bank, fails twin-strike & false-majority!) | `C_S, C_R, C_V, C_H` |
| `P4` | HOLOTSUGI | `holotsugi` (8 B, d=24) | `tier 3` (8 B d=24, strong fault recovery, higher `C_S`) | `C_S, C_V, C_H` |
| `P5` | QUANTSUGI | `quantsugi-a003` (`qk3_fano_heal_verified`) | Modeled in Stage E native crucible (NOT claimed equivalent to reduced tier!) | `C_S, C_V, C_H` |
| `P6` | LIQUITSUGI | `liquitsugi-a003` (`lk3_observe_cell` / SPRT) | Modeled via change-vs-corruption discriminator in `tier 4` + real donor in Stage E | `C_S, C_V, C_H` |
| `P7` | Cold-H | `hepar/src/hpr_cold_h.odin` | Modeled via durable custody check in Stage E (detection vs recovery explicitly separated!) | `C_S, C_V` |
| `P8` | Reacquire | Grounded environment re-learning | Discard & reacquire at habitat-authentic `C_Q` + absence loss | `C_Q` *(single bucket!)* |
| `P9` | Regenerate | `holotsugi::regrow` / `qk3_fano_mend` | Neighbor/parity reconstruction (`C_H`) | `C_H` |
| `P10` | Selective inheritance | `Ana_Task_64` `tx_*` empirical words | Layer-selective `T0..T13` transplant crucible | — |

> **Evidence Labeling Rule:** All Stage B–D and Stage F Vulkan results represent the **reduced pure-integer mathematical model** verified `0/4,096` bit-exact against `src/ana_cpu_ref.odin`. All Stage A/E results execute the **actual unmodified frozen donor Odin packages** directly. Never equate reduced-model parity with full-donor parity.

## 2. Binary Struct Layouts (`std430`, exact 64 B each)

- **`Ana_Task_64`** (binding 0, 64 B): `graph_idx`, `arch_kind`, `res_regime`, `habitat`, `seed_env`, `seed_lrn`, `ticks` *(never read by physiology!)*, `sub_mode`, `tx_theta`, `tx_q_val`, `tx_recon`, `tx_policy`, `tx_meta`, `tx_prog`, `rsv0`, `rsv1`.
- **`Ana_Result_64`** (binding 2, 64 B): `utility_score`, `total_queries`, `correct_queries`, `absence_losses`, `sub_sr` (`C_S | C_R<<16`), `sub_vh` (`C_V | C_H<<16`), `sub_q_ax` (`C_Q | (C_A+C_X)<<16`), `work_ops`, `byte_ret_ok_tot`, `obj_prot_rates` (`Obj0|Obj1|Obj2|Obj3` % packed in 4 bytes!), `regret_sum`, `legit_kept_err` (legitimate edits preserved vs false resurrections), `out_policy_pk`, `out_recon_pk`, `out_prog_pk`, `cons_viol_dig` (bit 31 = ANY conservation/isolation violation!).
