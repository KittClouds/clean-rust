# PANTHEON-LACEY-a008 · CRYODYNAMICA

**Campaign:** `pantheon-lacey` · **Attempt:** `a008` · **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
**Status:** `partial` (`15 PASS / 2 PARTIAL / 0 MISS` + `G18` R02 verified) · **Incumbent:** **`A003_ENZYME_INH_RES` RETAINED**

## Summary
- **Donors:** `23/23` live frozen Odin donors verified (**`liquid_transducer-a003` `Lst_Cell_640`**, `walshveil`, `paladin`, `hepar`, + all `19` `a007` donors; `LST-A003-MANIFEST.sha256` `29/29` intact; zero bright-eye deps).
- **Custody, Hygiene & Verification:** `176/176` locked files unchanged (`0` modified), `float=do=src_div=0`, `3/3` Odin tests (`708.9 µs`, 0 leaks), exact Python integer/`Fraction` refs `0` mismatches, `CKPT_4STATE_EXACT=true`, byte-exact replay on `C01/C02/C04`, Cold-H `CBWA_ABI_V2_5` (`0x00020500`) verified byte-exact Odin↔Python.
- **Scale:**
  - `C10 GRAND CRUCIBLE`: **`4,194,304`** cands (`1,048,576` = `25%` exploratory), **`67,108,864`** real eps (`3.43 s`), **`1,048,576`** confirm/arm (`127 ms`), **`262,144`** sealed terminal/arm (`39 ms`).
  - `C11 ÆTERNUM II`: actual tick-by-tick ladder `1M×256`, `10M×128`, `100M×32`, `1B×16`, `10B×4` × `3` arms (`313.55 s`).
- **Key Findings & Honest Negatives:**
  - `C01` holdout phase map splits across 5 regimes (`Always_Plastic=18`, `Sparse_Rev_Q4=11`, `Always_Frozen=9`, `Err_Thresh=8`, `Conseq_Aware=2`).
  - `C04`: **continuous viscosity (`Visc_4Bit__None`, `2,810`) did NOT beat discrete 3-state `LST-a003` (`Discrete_LST3__None`, `2,810`)**.
  - `C06` (25 repeated freeze/thaw cycles): `Sparse_Rev_Q4` crushed `Direct_Remelt`/`Probationary` (`3,133, fa=1, tail=0` vs `7,024/7,030, fa=1,158/1,165, tail=32`).
  - `C08` (`G11 PARTIAL`, `G17 PARTIAL`): fine-grained Q10 `pairwise_o2` hit **`R²=+0.9343`** on held-out donor combos, yet **`R²=-5.3474`** on the unseen family (joint `-5.4951`); `gw/frg/wv/hpr` showed `0.0` marginal error delta vs `hm=+1,563.67`.
  - `C09`: `E_Coop_Local_Cost` beat `A_Central_ENZYME_A003` (`loss=14,181 < 15,219`, `err=11,617 < 14,085`, `cf=0`, `abstentions=47`).
  - `C10`/`C11` inversion: `C10_WINNER` (`use_q=true`) cut noisy `67M` err **`-55.86%`** and sealed-terminal `fa` **`5,529×`**, yet starved across `1M..10B` ticks (`10B`: `18.35B` vs **`A003 1.91B`**, `9.6×` worse err). **`A003_ENZYME_INH_RES` retained.**

## Paths
- Source: [attempts/lacey-a008/](file:///C:/code%20land/clean-rust/Orraea-Odin/pantheon/attempts/lacey-a008/)
- Outputs & Manifest: [runs/lacey-a008/](file:///C:/orraea-odin-target/pantheon/runs/lacey-a008/)
- Results: [RESULTS.md](file:///C:/orraea-odin-target/pantheon/runs/lacey-a008/RESULTS.md) · [COUNTEREXAMPLES.md](file:///C:/orraea-odin-target/pantheon/runs/lacey-a008/COUNTEREXAMPLES.md)
