# PANTHEON-LACEY-a003 — ENZYME: From Chemistry to Biochemistry

- **Status:** `partial` (`11/11` admitted live frozen zero-float donors; `ACULEUS` & `CRYOSTASIS` `UNAVAILABLE_ON_DISK`) · **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** AI-only self-audit (zero creatures, zero `CRYOMORPHIA` edits).
- **Predecessors (immutable):** [lacey-a001](../lacey-a001/README.md) (`research:run:pantheon-lacey:a001:5edbb3a15a1171538e33`), [lacey-a002](../lacey-a002/README.md) (`research:run:pantheon-lacey:a002:0f48135f879272051fbc`).
- **Charter:** [PANTHEON-LACEY-a003.md](../../charters/PANTHEON-LACEY-a003.md) · **Output Root:** [runs/lacey-a003/](file:///C:/orraea-odin-target/pantheon/runs/lacey-a003/)
- **Manifest:** `ARTIFACT-MANIFEST.json` (`6,805` B, SHA-256 `7cc4d76d22fe4f362d4f13377380c8f0fae79a83bb61be9769be41ea7130e0f1`, `33` artifacts + `8` source files)
- **Hygiene:** `float_hits=0`, `do_hits=0`, `src_div_hits=0` (`/` and `%` banned in `src/*.odin`), `12/12` verifier PASS, `123` donor files + `a001`/`a002` manifests immutable.

## Headlines (verbatim)

- **Scale:** `1,418,584` real-donor episodes · **`6,046,333,952` ticks (`6.05B`)** in **`58.11 s`** (`149,467 eps/s` / `57.4M ticks/s` peak @ `12T`, `det=true`). Search: `262,144` cands (`25%` exploratory) = **`1,048,576` evals** (`3.603 s`).
- **`E40` Predictive Chemistry (`2,048` subsets, `613` held-out):** `err_post` `R^2`: `0.63458 → 0.877331` (`MAE 128.5 → 76.54`); `false_mods` `R^2`: `0.673281 → 0.920901` (`MAE 69.64 → 35.85`).
- **`E41/E42` Catalysis & Inhibition:** `ENZ_COMPETITIVE` cuts `fm` `20,735→13,600` (`-34.4%`) and boosts transports **`18→69` (`3.8×`)**. `ENZ_ALLOSTERIC` cuts `err` `49,042→48,336` & `unres` `11,718→10,306`. `INH_COMBINED_P8_R8` cuts `fm` `-29.9%` (`20,981→14,708`).
- **`E44` `E30` Cracked:** `DUAL_OP_PLUS_ENZ` cuts `E30` error **`5,275→2,955` (`-44.0%`, `tr: 0→54`, beats `CTRL_LOCAL_T2=3,904`)**.
- **`E46` Immortality (`1M → 10M → 100M → 1B` ticks):** `A003_ENZYME_INH_RES` ranks **`#1` at ALL four horizons** (`80,457` / `38,643` / `19,720` / **`10,589`** @ `1B` ticks, `late/early ∈ [0.99, 1.05]`, `repr_g=256 B`), vs `CONV_BERNOULLI_CUSUM` (`7,713,626` @ `100M`).
- **Preserved Negatives (`CE-12..CE-19`):** Short-horizon `TERM 2,048` inversion (`A003` `851,869` vs `A002_G8_SHELTER_HM` `790,619` vs `CTRL_LOCAL_T1` `690,686`), `INH_COMB_PLUS_ALLOST` backfire (`fm=27,212`), `E43` tight-cap equivalence, `E45` right-censoring, missing `ACULEUS`/`CRYOSTASIS`.
