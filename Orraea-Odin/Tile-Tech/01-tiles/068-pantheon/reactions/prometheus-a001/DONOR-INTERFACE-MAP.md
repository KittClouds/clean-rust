# PROMETHEUS-a001 · Layer I Donor Interface Map

Inspected directly from disk prior to implementation (zero donor edits):

| Donor | Exact Disk Path | Key #assert ABI / Contract | Role in Layer I |
|---|---|---|---|
| `axon_tile` | `Orraea-Odin/axon_tile/src/axon_tile_types.odin` | `Axon_Event_64` (`64 B`, `#align(64)`), `Axon_Window_16` (`16 B`), `Axon_Lineage_16` (`16 B`), 3-VC + Belnap 4-valued tags | Event-driven ring transport & sequence windowing (`P02`) |
| `dendrite_axon` | `Orraea-Odin/dendrite_axon/src/da_types.odin` | `Axon_Event_64` (`64 B`), `DA_SIG_*` (`PULSE/RESIDUAL/GRAFT/QUIESCE/WAKE/FENCE`), `DA_VC_DATA/CTRL/ESC` | Selective reception & Belnap convergence (`P01`, `P03`, `P05`) |
| `qst` | `Orraea-Odin/qst/src/types.odin` | `Qst_Receipt_64` (`64 B`), `Qst_State` (`re/im: [16]i64`, `suspicion_u4`, `win_streak`, `prev_best`) | Observation & bounded suspicion accumulation (`P01`, `P03`) |
| `nemesis` | `Orraea-Odin/nemesis/src/types.odin` | `Nemesis_Receipt_64` (`64 B`), `Request`, `LEVELS = [0..45]` noise % | Bounded program-mutation adversarial search (`P06`) |
| `walshveil` | `Orraea-Odin/walshveil/src/` | FWHT spectral & parallax/pinch integer kernels | Parallel spectral/parity observer (`P03`) |
| `prismatic` | `Orraea-Odin/prismatic/src/` | Unresolved/abstention & Belnap triage | Ambiguity/conflict gating (`P01`, `P03`, `P04`) |
| `allostery-a020-r2` | `pantheon/reactions/alkahest-allostery-a020-r2/` | `Regulator` (`32 B`), bounded saturating regret | Adaptive response & reception gating (`P04`, `P05`) |

All donor trees remain read-only and verified via `CUSTODY-RECEIPT.json` (`0/0/0`). Note: `GENOTYPE-a019` remains absent on disk and is not touched or reconstructed.
