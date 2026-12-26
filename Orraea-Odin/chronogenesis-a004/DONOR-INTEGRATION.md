# ANAMORPHOSIS (`chronogenesis-a004`) · Real Donor Integration Specification

## 1. Inspected Frozen Donors (Zero Modifications to Any Donor)

| Donor | Exact Path | Verified Entrypoints Used in Stage A/E | Distinction Tested |
|---|---|---|---|
| `quantsugi-a003` | `Orraea-Odin/quantsugi-a003/src/qk3_perfected.odin` | `qk3_build_incidence`, `qk3_fano_seal`, `qk3_fano_heal_verified`, `qk3_fano_verify_seal` | Single/cluster erasure healing vs weight-5 legal codeword forgery (`WHOLE_FORGED_REFUSED` — false resurrection caught!). |
| `liquitsugi-a003` | `Orraea-Odin/liquitsugi-a003/src/lk3_hot.odin` | `lk3_hot_init`, `lk3_hot_load_crystal`, `lk3_observe_cell`, `lk3_heal_physical_damage` | Temporal change discrimination: legitimate repeated edits vs transient opposing glitches (SPRT hysteresis!). |
| `palindromia` | `Orraea-Odin/palindromia/src/pal_engine.odin` | `evolve_planes` / `run_reverse` (HPP/BBM/ROT90/FEISTEL2X2) | Exact bit-level reversible roundtrip (zero history buffer) vs irreversible fault injection. |
| `pal-mem-stack-a001` | `Orraea-Odin/pal-mem-stack-a001/src/pms_cpu_ref.odin` | `pms_run_episode_cpu` | Explicit separation of single-bank faults (recovered) vs simultaneous multi-bank faults (majority tyranny / failed vote). |
| `holotsugi` | `Orraea-Odin/holotsugi/src/{sheet,mend}.odin` | `sow`, `doubt`, `recognise`, `regrow` | 8 B `d=24` algebraic regeneration vs unrecoverable over-threshold corruption. |
| `holotsugi-qst` | `Orraea-Odin/holotsugi-qst/src/sheet.odin` | `word`, `tally` | 4 B `d=12` compact redundancy & syndrome localization. |
| `hepar` Cold-H | `Orraea-Odin/hepar/src/hpr_cold_h.odin` | `hpr_cold_write`, `hpr_cold_verify` | Durable external custody seal: separates tamper detection (`false` on flip) from recovery (requires intact backup). |
| `cbwa-v2` | `Orraea-Odin/cbwa-v2/src/provenance.odin` | Inspected `cond_bind_shared_origin` & `proposer_socket_intake` | Shared-origin duplicate inflation & spoof rejection contract (documented; not re-implemented). |

## 2. Floating Thinking Eye (`pal-mem-stack-a001`) Evaluation
Stage E compares `pal-mem-stack-a001`'s lean 3-bank reversible stack directly against `holotsugi`, `quantsugi-a003`, and `liquitsugi-a003` under identical single-bank, twin-strike, false-majority, and weight-5 forgery conditions, recording exact divergence between the reduced GPU model and native donor behavior in `NATIVE-PARITY-RECEIPT.json`.
