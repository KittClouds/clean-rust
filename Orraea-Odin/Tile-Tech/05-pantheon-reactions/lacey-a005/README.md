# PANTHEON-LACEY-a005 — MEMBRANA: Selective Permeability of Computational Plasticity

- **Status:** `partial` (`G2,G4,G5,G6,G7,G8,G9=PASS`, **`G1=PARTIAL`**, **`G3=PARTIAL`**; `ACULEUS` & `CRYOSTASIS` `UNAVAILABLE_ON_DISK`) · **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** AI-only self-audit (zero creatures, zero `CRYOMORPHIA` edits).
- **Incumbent Rule:** `A003_ENZYME_INH_RES` retained as lifetime incumbent; `A004_MORPHO_IMMUNIS` & `A005_SELECTIVE_PERM` NOT promoted.
- **Predecessors (immutable):** `a001` (`5edbb3a15a1171538e33`), `a002` (`0f48135f879272051fbc`), `a003` (`1c16f47106ccd075d50c`), `a004` (`3c904e8413485b85a884`).
- **Charter:** [PANTHEON-LACEY-a005.md](../../charters/PANTHEON-LACEY-a005.md) · **Output Root:** [runs/lacey-a005/](file:///C:/orraea-odin-target/pantheon/runs/lacey-a005/)
- **Manifest:** `ARTIFACT-MANIFEST.json` (`7,805` B, SHA-256 `2a16aafb27d0d6c0f6a0faaeace4063928877b448e8538620166d4bd3a29ff9c`, `37` artifacts + `10` source files)
- **Hygiene:** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `DONORS_LIVE_11_OF_11=true`, `123` locked donor files + `a001..a004` manifests immutable.

## Headlines (verbatim)

- **Scale:** **`11,893,928` real-donor episodes · `55,046,516,032` ticks (`55.05B` ticks!)** in **`313.654 s`** (`W1`: `99.433 s`, `141,607 eps/s` @ `12T`, `det=true`; `E61 WITNESS`: `214.221 s`, `50.432B` ticks).
- **`4.19M`-eval Search:** `1,048,576` cands (`25%` exploratory = `262,144`) in `18.134 s`; `best_s=36`, `best_e=36` (`Write_Rollback`).
- **`E55 PERMEABILITY` (`G1=PARTIAL`, `CE-26`):** Prospective 1-slot membranes eliminated rollbacks (`rev: 1,801 -> 0`) and smashed `-50%` `false_auth` vs Shelter (`PERM_READONLY_OVERLAY`: **`-74.50%`**, `PERM_SELECTIVE_PERM`: **`-76.78%`**, `PERM_SEL_TIGHT_N3`: **`-83.33%`**), **but** paid `+12.9%` to `+15.7%` `err_post` (violating `Δ_eq = ±1.0%`) due to `96.8%` discard rate (`249,986/258,177`) under 1-slot contention + instant `disagree >= 1` kill.
- **`E56 SOMATICS` (`G2=PASS`, `CE-29`):** Collateral exposure dropped `602,182` (`n=1`) → `46,913` (`n=8`) → **`0`** (`n=64`, `8,168 B`), with `128/256` adding memory only (`8,232/8,360 B`). (`Adaptive_P` `r0<8` mask limitation preserved as `CE-29`.)
- **`E57 SOLVENT` (`G3=PARTIAL`, `CE-30`):** Zero hidden env IDs; causal observable features improved `LOCO` `R²` in **`5/8`** held-out regimes (`E30`: `-0.907 → +0.514`, joint `-0.968 → +0.477`; `E35` `nmae`: `0.339 → 0.095`). `E13/E00` are variance-degenerate (`ss_tot==0`).
- **`E58 SYNTACTICA` (`G4=PASS`):** Fresh-seed `8! = 40,320` orderings (`[550000001, 550000002]`, `9.566 s`) reproduced best `[1,2,3,4,5,6,0,7]` (`232` vs worst `287`). `L4` compressed `48.0×`; `L2` (`THAW < PROB`) drove mean `err` `260.17 → 234.17` (`-10.0%`, `fm` `-61.7%`).
- **`E59 ECONOMIA` (`G5=PASS`, `CE-31`):** `1,024`-seed `cap=50` replication split cleanly by mechanism — `RANDOM_ALLOC` beats `HARD_FIXED` under `WRITE_ROLLBACK` (`-0.396%`, `508,855` vs `510,877`) **but reverses** under `SELECTIVE_PERM` (`+0.177%`, `443,500` vs `442,716`), where membrane filtering halves the saturation knee (`cap=150 → 75`) and `MIN_INT_UTILITY` leads `cap=25..75`.
- **`E60 BIFURCATION` (`G6=PASS`):** `84` runs (`7` modes × `4` transplants × `3` horizons); `DUPLICATED_CTRL` billed exact `2×` persistent state (`12,432` vs `6,216 B`) with zero gain over `FIXED_ACQ`.
- **`TERM 65,536` (`CE-28`):** `CTRL_LOCAL_T3` (`17.24M`, `fa=773,869`, `1,904 B`) strictly 5D-dominates 1-slot `A005_SELECTIVE_PERM` (`19.09M`, `fa=2.30M`, `8,104 B`).
- **`E61 WITNESS` (`G7/G8=PASS`, `50.432B` ticks):** Bit-exact 3-chunk checkpoint/restart (incl. `mid_ckpt_pend=true`), `ov=0`, exact `persist + temp + growth == total` (`8,104 B`). At **`4×1B`**:
  - `fixed_500` (`1,900` shifts): `A003=40,189` (`21.15 err/shift`) < `A002=44,378` < `CTRL_LOCAL_T2=57,328` < `A005=69,547`.
  - `prop_2000` (`1,899,996` shifts, constant `shift_period=2,000`): **`A003=38,241,240`** (`[8.98M..10.27M]`, `20.13 err/shift`, `err_novel=482`) < `A002=43,323,772` (`err_novel=231`) < `A005=53,937,890` (`err_novel=3,927`) < `CTRL_LOCAL_T2=56,050,448` (`[12.83M..15.68M]`).
