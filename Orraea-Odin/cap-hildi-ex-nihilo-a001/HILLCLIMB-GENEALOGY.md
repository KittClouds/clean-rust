# CAP-HILDI-EX-NIHILO-a001 · Engineering & Evolutionary Genealogy

**Campaign:** `cap-hildi-ex-nihilo-a001`  
**Policy:** All preflight repairs (`EX-HC0`–`EX-HC3`) were verified on preflight gates before launching the 600-second Open Evolutionary Reactor; all genome evolution occurred strictly on DEV Phases I–III (`500e9..799e9`) prior to freezing the 8-genome roster (`digest = 24f430eaebe24d13`) for blind Phase IV holdout (`950e9..999e9`).

---

## Engineering & Evolutionary Genealogy Table

| Iteration | Key Changes Made | Preflight Score | Headline Measurement | Disposition |
|---|---|---:|---|---|
| **EX-HC0** (Initial 6-Grammar Build) | Authored `ex_types/worlds/grammars/evolution.odin` (6 conservative grammars `G0..G5`, live `credit` & `cbwa-v2`, 18 habitats) | 8 / 10 | `E05` `0/8` false births across S2/H23/EX8; `E07` Walsh **`0 vs 1,261`**; `E08` Toeplitz **`32 vs 160`**. Exposed `E06` (`G0` hijacking `EX1`) & `E09` (`G4` hijacking `EX6`, plus single-component `G5` propagation bug) | Superseded by EX-HC1 |
| **EX-HC1** (Exact Median `G1` + Dual-Component `G5`) | Replaced outlier-sensitive mean in `ex_propose_g1_additive` with exact integer median; seeded BOTH disconnected GF(2) parity components (`comp 0 & 1`) in `ex_propose_g5_modgate` | 8 / 10 | Isolated `g1_only` dropped `EX1` to **`52 vs 112`**; isolated `g5_only` dropped `EX6` to **`24 vs 114`**! Exposed premature early-pass hijacking (`min_obs = 48`) by `G0` and `G4` | Superseded by EX-HC2 |
| **EX-HC2** (Honest Shannon MDL + Out-of-Sample $\Omega_B$ Scoring) | Calibrated exact MDL lengths (`G1: 6N+24`, `G5: 2N+24`); switched tournament score from in-sample+OOS to pure OOS $\Omega_B$ (`8*l1b - 4*mdl_bits`); added post-certification full-$\Omega$ polish for `G5`; raised `min_obs = N^2 / 2` | 9 / 10 | **`E06` PASS (`ex_un = 52 vs 130`, `g1_births = 1`)**; full-$\Omega$ diagnostic showed **`G5` scored `2,512` vs `G4` `1,040`** (`2.4×` higher!), proving `G4` was still hijacking at `k = 144` (`50%`) | Superseded by EX-HC3 |
| **EX-HC3** (Balanced Multi-Grammar Readiness Gate) | Set `min_obs = (5/8) * N^2` (~5 obs/row in $\Omega_A$) so all 6 grammars compete on a level playing field before first crystallization | **10 / 10** | **`E06`: `0 vs 108`**, **`E07`: `0 vs 1,261`**, **`E08`: `21 vs 160`**, **`E09`: `0 vs 114`**, **`E05`: `0/8, 0/8, 0/8`**, **6/6 bit-exact Python world parity** | **LOCKED FOR 600s EVOLUTIONARY REACTOR** |
| **Principal 600s Evolutionary Reactor** | Locked `EX-HC3` binary (`46164af9...`); `600,112 ms`, `1,019,900` trials, `1.189B` obs, `110` genomes (48 Gen-1 + 62 Gen-2 crossover/mutants) | **10 / 10** | Evolved `Gen2_Evolved_42` (`[+12,0,0,0,0,0]`) hit `0.366` blind holdout MAE (`7,587` exact, **`0` false births**, **`0` drifts**), sweeping `Rank1_Only` **`6,480W/1,630T/10L`** on beyond-CAP and **`2,196W/7,741T/227L`** on common CAP! | **FINAL EX-NIHILO EVIDENCE (HOLD)** |
