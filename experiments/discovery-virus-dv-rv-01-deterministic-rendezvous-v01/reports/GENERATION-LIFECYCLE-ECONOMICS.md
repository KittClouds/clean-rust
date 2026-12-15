# GENERATION-LIFECYCLE-ECONOMICS · Atomic Lifecycle Timing & Reconciliation

- **Frozen `DV7CAP01` Path:** `C:\code land\clean-rust\experiments\discovery-virus-dv-00a-03b-composition-v01\artifacts\DV7-FROZEN-GENERATION.dv7cap` (`877512` bytes, SHA-256 `4c5ae2d2d9e1cd5f6ad3945892b9097e812480f0ec79912a02b9cd832cced61a`)
- **Ledger Reconciliation:** `877,512` actual vs `878,112` nominal (`-600` B exact delta: `w_u -8` B, `boundary_cal -152` B, `provenance -440` B)
- **Portable `DVRVGEN2` Path:** `D:\Kinetic-Kammi\Research-Banks\DV-RV-01\frozen_rendezvous_gen_v2.bin` (`877755` bytes, SHA-256 `91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`)

| Stage | Source | Elapsed (ms) | Alloc Calls | Alloc Bytes | Peak Live Delta (B) | Detail |
|---|---|---:|---:|---:|---:|---|
| `LOCATE` | `DV7CAP01` | 7.450 | 40 | 878752 | 878260 | 877512 bytes |
| `VALIDATE` | `DV7CAP01` | 17.913 | 195 | 3014956 | 2731985 | 35123 total keys |
| `MATERIALIZE` | `DV7CAP01` | 1.221 | 0 | 0 | 2057024 | OpenHash total 2057024 bytes |
| `VERIFY` | `DV7CAP01` | 3.838 | 0 | 0 | 0 | ref=REF_HASHMAP_SCALAR_F64_PROBE_V1 probes=64 |
| `ACTIVATE` | `DV7CAP01` | 0.005 | 0 | 0 | 0 | DV7CAP01:4c5ae2d2d9e1cd5f |
| `LOAD_AND_ACTIVATE` | `DVRVGEN2` | 27.252 | 410 | 6130919 | 4385758 | DVRVGEN2:4c5ae2d2d9e1cd5f (877755 bytes) |
| `LOAD_AND_ACTIVATE` | `DVEKGEN1` | 21.810 | 0 | 0 | 945948 | DVEKGEN1:875f8916534eafac |
| `RETIRE` | `ACTIVE` | 0.001 | 0 | 0 | 0 | DVEKGEN1:875f8916534eafac |
| `RESTORE` | `RETIRED_STACK` | 0.003 | 0 | 0 | 0 | DVEKGEN1:875f8916534eafac |
