# PANTHEON-LACEY-a006 — MORPHOSIS: Evidence-Directed Structural Plasticity

- **Status:** `partial` (`G01–G06, G09–G10, G12–G13=PASS`, **`G07, G08, G11=PARTIAL`**, `0 MISS`) · **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`.
- **Incumbent Decision:** **`A003_ENZYME_INH_RES` RETAINED** as lifetime incumbent; delayed prospective queues (`Membrana_1Slot`, `Sparse_Rev_Delta_Q4`, `Bounded_Counterfact_Q4`) do **not** displace `Write_Rollback` under non-stationary streaming shifts.
- **Live Frozen Odin Donors:** **`18/18` verified** (`11` `lacey-a005` + `zeta-a001/zeta_tile`, `forage`, `chronocyte`, `chronospindle`, `spectre`, `phantomwing`, `axon_tile`); `0/138` locked files changed; zero bright-eye imports; zero `zeta-a002` imports; `float_hits=0 do_hits=0 src_div_hits=0`.
- **Output Root:** [runs/lacey-a006/](file:///C:/orraea-odin-target/pantheon/runs/lacey-a006/)
- **Manifest:** `ARTIFACT-MANIFEST.json` (`6,867` B, SHA-256 `fe7ec2eb6ffd397d790a797df0afd4bce4957a4397b82fce560e7590005de637`, `32` artifacts + `9` source files)

## Headlines (verbatim)
- **Scale:** **`4,194,304`** search eps (`262,144` cands, `65,536` exploratory = `25%`, **`362,645,502` live donor calls**, `38.24 s`) + **`65,536`** held-out terminal eps (`E32..E39`, `2.43 s`) + `1M/10M/100M` + **`8 × 1B`** tick histories (`117.35 s`, `CKPT_EXACT=true`, `ov=0`, `persist+temp+growth == total`).
- **`M01` Diagnosis (`2,816` paired trials):** `C00` `9.09%` → `C05` `90.91%` → `C06_Combined_Evidence` **`100.0%`** (`unknown_recall=100%`).
- **`M02` Reaction Equivalence:** `causal_id_minimax` cost `5.0` vs `rx_class_minimax` / `cost_aware_rx` lower cost; safety-footprint counterexample (`flip_bit_0` across `H03/H05/H07`) logged.
- **`M03` Structural Witnesses:** Exact 6-var SWAR ANF `deg>=2 + ham>=8` cuts random jitter FPs from `200/200` to **`0/200`**.
- **`M04` Contrafactum:** `Sparse_Rev_Delta_Q4` cuts `Membrana_1Slot_A005` `contention_drops` **`4,267 → 1,672` (`-60.8%`)** and `discarded` **`5,013 → 3,752` (`-25.2%`)** (`err: 7,680 → 7,489`, `8×` smaller `rev_info_bytes` than `Full_State_Copy`), **but still loses to `Write_Rollback_A003` (`5,294`)**.
- **`M07` Search Winner (`id=33`):** Converged on `Write_Rollback + FORAGE + AZOTH` (`TERM 65K`: **`398,332`**, `155,949` `fa` vs `A003` `397,118` / `158,397` `fa`, beating `A005` `439,959` and `CTRL_LOCAL_T2` `416,596`).
- **`M08` `1B` Ticks (`prop_2000`):** `A003=7,697,372` (`err_novel_late=72`) < `A006_SPARSE_Q4=9,691,624` (`-1.99%` vs `A005=9,888,338`, `-30.5%` vs `CTRL_LOCAL_T2=13,950,112`). `fixed_500`: `A003=10,001` < `A005=12,282` < `CTRL_LOCAL_T2=12,624` < `A006_SPARSE_Q4=12,646` (`discarded -45.1%` vs `A005`).
- **Honest Caveats:** `G07=PARTIAL` (`Chrono_Band/Random_8/Dep_Row_8` lacked `collat_forget` branches); `G08=PARTIAL` (`A_Central_Script 5,231` beat `D/E 7,181`, though `D/E` beat `F_Monolith 8,561`); `G11=PARTIAL` (`A006_SEARCH_WINNER` trails `A003` by `+0.31%`); `AZOTH-a004` erratum preserved (`2,796,417` vs `2,777,777`); `ACULEUS`/`CRYOSTASIS` `UNAVAILABLE_ON_DISK`.
