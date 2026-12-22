# Project Nullarbor `NB-a04` (Camp 5 · First Light) — Honest Negative & Bounded Results

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `nullarbor-nb-a04`
- **Status / Authority / Qualification:** `completed` / `proposed` / `HOLD`

## 1. `NB5-Bet-08` (Constant-Shape Gaze Earns Its Cost) — `BOUNDED_MIXED`

- **Where `D_First_Light` WON:** On adversarial adaptive-observer strata:
  - Stratum 5 (`adaptive_gaze_branch_side_channel`): `D_First_Light` **`+16`** vs `C_Unchecked_Gaze` **`+2`** (`0` leaks vs `1`).
  - Stratum 6 (`joint_xor_and_optical_mask_trap`): `D_First_Light` **`+15`** vs `C_Unchecked_Gaze` **`+1`** (`0` leaks vs `1`).
- **Where `D_First_Light` LOST (honest negative result):** On open corridors with **no Spider #2** (Stratum 1 `open_corridor_no_spider2`), constant-shape masking pays an extra **`+3` optical probe_cost tax** (`+11` vs `+13` for `C_Unchecked_Gaze`, `+14` for `B_Naive_Sight`).
- **Verdict:** **`BOUNDED_MIXED`** — masking earns its cost strictly when an adaptive observer is possible or unresolved; in verified-empty corridors it is pure overhead.

## 2. Scope Boundaries

1. Host wall-clock timings are isolated in `NB-A04-TIMING-SIDECAR.json`.
2. `orraea-eyes/ocellus_abi/ocellus_abi.odin` was imported strictly read-only (unchanged SHA-256 `7b82d1728c725ad6e62cedcd62208454f14d751a07af3cc8766099a192a492c7`).
3. Qualification remains **`HOLD`** pending independent review.
