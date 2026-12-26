# RESOURCE ACCOUNTING (`REC-06`)

Every lifetime independently records:
- **`N_probe`** (`np_start`, `np_done`, `np_int`): started, completed, and interrupted investigation windows.
- **`T_probe`**: actual investigation ticks executed.
- **`N_obs`**: admitted observations / task consequences revealed.
- **`W`**: actual computational work (on `N1`, exact count of real `wv.fwht_column` WALSH ops + `cap.cap_pred`/`cap_observe_online` CAP ops: `321,915,698` + `383,640,742` in main tournament!).
- **`M`**: actual sealed/delivered `Axon_Packet_64` packets (`bad_crc` tracked separately).
- **`S`**: retained organism bytes (`Live_Body` vs `Reduced_Task_K` vs `Soma2_Core`, logged verbatim in JSON receipts).

## Dual Comparison Regimes

1. **Natural-policy comparison:** each arm runs on its own schedule (`probe_budget = 0`).
2. **Matched-investigation-tick-budget frontier (`N1`):** `probe_budget ∈ {128, 256, 512}` ticks/life across `{V1, V3, V4, V5, V6}` on `H5_SILENT_BLOOM` and `H7_SEASONS`.
   - At `budget=128`, `H5`: `V5` `354,009` > `V6` `349,576` > `V1` `341,934` (`V3` spent 38: `327,266`).
   - At `budget=128`, `H7`: `V3` `354,444` (36 ticks) > `V4` `349,434` (113) > `V5` `326,816` (128) > `V6` `320,170` (128) > `V1` `303,588` (128).
3. **Cost-weight sensitivity (`R1`, `H7_SEASONS`):** tested `(1,2,2)`, `(1,0,0)`, `(1,4,4)`, `(2,2,1)` — ranking **`V5 > V6 > V1` holds identically across all 4 regimes**.
