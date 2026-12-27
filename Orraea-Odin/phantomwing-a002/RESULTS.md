# `PHANTOMWING-A002` (V3) · Results Summary

- **Binary:** `C:\orraea-odin-target\phantomwing-a002\phantomwing_a002.exe` (`627,200 B`, SHA-256 `9b313d797f181fab1d39579c86e6583881bb95a5fb6b9858053c2002ae6ea64a`)
- **Dual-Run Determinism (`RUN-01 == RUN-02`, `963.62 ms`):**
  - `origin_root`: `0xab7b90e9f1d37e41`
  - `PW-A002-RECEIPT.json`: SHA-256 `7ef74a4c500928c0daae0f315d61d5a479d6b7fbd11e2d6f936501afade6ae65`
  - `PW-A002-5WIRE.csv`: SHA-256 `ed8f282100ee8a78b72ff82c140e1042b01717b155d28073a625441592e405ac`
  - `PW-A002-6WIRE.csv`: SHA-256 `df7d044e1fcc9b686a4fdd788e9d3ebc9f96a6e378e39a216c35ed114c0c387d`
- **Oracle Status:** `14/19` PASS, `5/19` FAIL (`PARTIAL` — preserved honestly for `phantomwing-a003` hillclimb).

## 1. Major Breakthroughs Over Frozen `a001` & `v2`
- **`w6_xor_peel` (6-var quadratic bent function):** `v2` `0/256` exact (`10,531` gates, `193` false ghost alarms) → **`a002` `256/256` EXACT (`4,096/4,096 = 100.00%`) in `392` gates (`26.9×` cheaper), `0` false ghost alarms!**
- **`w6_maj3_mux`:** `v2` `231/256` (`3,370` gates) → **`a002` `255/256` EXACT (`4,090/4,096 = 99.85%`) in `2,494` gates.**
- **`w6_mux_comp`:** `v2` `0/256` (`3,091` hits, `11,245` gates) → **`a002` `170/256` EXACT (`3,821/4,096 = 93.29%`, `+730` hits) in `4,389` gates.**
- **5-Wire `sealed_mux_or` (`a001` lost `-2.47 pp`):** `a001` `1/512` (`2,749` hits, `2,441` gates) → **`a002` `453/512` EXACT (`3,946/4,096 = 96.34%`) in `445` gates (`5.5×` cheaper).**
- **5-Wire `mux` & `pair`:** **`512/512` EXACT (`100.00%`) in `156` gates** (vs `a001` `405/512` & `443/512`, `843` gates).
- **5-Wire `sealed_chain_xor`:** `a001` `0/512` (`3,390` hits, `1,251` gates) → **`a002` `291/512` EXACT (`3,660/4,096`) in `270` gates.**
- **5-Wire `sealed_maj3_gated`:** `a001` `0/512` (`3,248` hits) → **`a002` `213/512` EXACT (`3,622/4,096`) in `446` gates** (below `400` target — see `NEGATIVE-RESULTS.md`).
- **C4 Autonomous Wake-Sleep Macro Forge (ZERO hard-coded `MUX`):** **`64/64` (`100.0%`) autonomous discovery**, lifting transfer exact recovery **`0/512 → 361/512` (`70.51%`)** with **`64/64` zero negative transfer**.
- **C5 Adaptive-Horizon Archive:** Fixed `d3_abrupt` (`a001_ut = 9,726 → v3_adap = 11,915`, **`+2,189` hits**) while beating `recency` on both `d5_drift16` (`6,827` vs `6,501`) and `d8_drift16` (`4,640` vs `4,586`).
- **C3 Witness:** `0` false promos on `shared_source` & `closed`; cut `independent` FP `18 → 12` and `noisy_10` FP `13 → 3` (with higher abstention — see `NEGATIVE-RESULTS.md`).
- **C6 Lag-Tap & Wide-32 Bent:** `W1_TIME_GHOST` jumped **`4,097 → 7,703/8,192` (`94.03%`)**; Wide-32 `wide_bent` hit **`4,072/4,096` (`99.41%`)**.
