# PHYSIS-A003 · ANISOTROPIA · Results Receipt
## Acquired Directional Orientation & Fano Monotonicity Audit

**Campaign:** `ginger-kitsune-odin-lab-v01`  
**Attempt:** `physis-a003` (distinct follow-up; `071-physis` `a001` and `physis-a002` preserved 100% untouched)  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`  
**Verification:** `det_ok=true`, `origin_root=0x7a5e6e1346c9db5f`, `elapsed=2.53 ms`, `PHYSIS_A003_ORACLE_OK=True`

---

## 1. Pre-Registered Prediction Scoreboard (All 5 Verified + 1 Unexpected Law)

| # | Pre-Registered Prediction | Measured Outcome | Verdict |
| --- | --- | --- | --- |
| 1 | **Corrected Fano-21 monotonicity** ($\max_i \sum_{e \ni i} K_e / 2^{s_K} \le 1$) | `deg = 6`, `s_k = 10`, `k_max = 112` → `6 × 112 / 1024 = 0.65625 <= 1`; `neg_clamps = 0`; monotone decay to `wave_sum = 0` in `45` ticks. | **PASS** |
| 2 | **Warm vs. cold facilitation survives** | Cold `8×8` baseline = `7` pulses; conditioned corner = `5` pulses after `wave_sum == 0`. | **PASS** |
| 3 | **`G4b_SYM` negative control ($P S_t = S_t$):** `A == B < C` | `rest = 42t (u = 0)`, `sym_defects = 0`, `K_h = 803 == K_v = 803 (dK = 0)` → **`A = 5 == B = 5 < C = 7`**. | **PASS (Exact)** |
| 4 | **`G4b_PLANE_H` asymmetric horizontal wavefront:** `A < B < C` | `rest = 57t (u = 0)`, `K_h = 1,792 > K_v = 1,003 (dK = +789)` → **`A(hor) = 5 < B(ver) = 6 < C(dst) = 7`**. At `+32t` extra rest (`89t`), **`A = 6 < B = 7 == C = 7`** (vertical forgotten while horizontal remembers!). | **PASS** |
| 5 | **`G4b_PLANE_V` exact transpose mirror ($P$):** `B < A < C` | `rest = 57t (u = 0)`, `K_h = 1,003 < K_v = 1,792 (dK = -789)` → **`B(ver) = 5 < A(hor) = 6 < C(dst) = 7`** (exact mirror swap, zero code bias). | **PASS (Exact)** |
| + | **Bonus Discovery (`G4b_STRIPE_H`):** narrow 1-row horizontal line | Exciting a 1-row stripe `(0,0..3)` creates a larger *perpendicular* gradient into cold row `1` than along row `0` → **`K_v = 1,331 > K_h = 971 (dK = -360)`** (transverse leakage cancels longitudinal speedup: `A = 6 == B = 6 < C = 7`). | **DISCOVERED** |

---

## 2. Full `G4b` Same-Tissue Spatial Memory & Decay Table (`8×8` Isotropic Gel, `wave_sum == 0`)

| Condition | Cold | Rest (`u == 0`) | Sym Defects | $\sum K_h$ | $\sum K_v$ | $\Delta K = K_h - K_v$ | `A` (Horiz) | `B` (Vert) | `C` (Distant) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `G4b_SYM` (point `(0,0)`) | `7` | `42t` (`u=0`) | **`0`** | `803` | `803` | **`0`** | **`5`** | **`5`** | `7` |
| `G4b_STRIPE_H` (1-row line) | `7` | `49t` (`u=0`) | `27` | `971` | `1,331` | **`-360`** | `6` | `6` | `7` |
| **`G4b_PLANE_H` (`+0t` rest)** | `7` | `57t` (`u=0`) | `34` | `1,792` | `1,003` | **`+789`** | **`5`** | `6` | `7` |
| **`G4b_PLANE_V` ($P$ mirror)** | `7` | `57t` (`u=0`) | `34` | `1,003` | `1,792` | **`-789`** | `6` | **`5`** | `7` |
| `PLANE_H` `+32t` extra rest | `7` | `89t` (`u=0`) | `27` | `840` | `528` | `+312` | **`6`** | `7` | `7` |
| `PLANE_H` `+96t` extra rest | `7` | `153t` (`u=0`) | `0` | `224` | `224` | `0` | `7` | `7` | `7` |
| `PLANE_H` `+256t` extra rest | `7` | `313t` (`u=0`) | `0` | `224` | `224` | `0` | `7` | `7` | `7` |

---

## 3. Artifact Integrity (Client-Computed SHA-256)

| Artifact | Bytes | Client-Computed SHA-256 |
| --- | ---: | --- |
| `Orraea-Odin/physis-a003/src/ph3_anisotropia.odin` | `14,061` | `ead24d30e3ba855dacce2c7597f9627ed4172748766116d308ea280162ba33a6` |
| `Orraea-Odin/physis-a003/cli/main.odin` | `3,930` | `1b890b39aaac9ddcb7872ee1b40326d3296893a5a0a668055dcd85043ae75322` |
| `Orraea-Odin/physis-a003/oracles/verify_ph3.py` | `3,409` | `8751c7e30b141d27f10285a4b1f480314f325cd7029aeba7176e498c57032a3e` |
| `Orraea-Odin/physis-a003/build_and_run.ps1` | `1,816` | `0dc713c316b6b59fd2e0f52722c94fc29f143001e72113d523329a839c367ddd` |
| `C:/orraea-odin-target/physis-a003/physis_a003_results.json` | `1,345` | `1c27e18ecdb91ce2bf3eb09d55f680f7a27fc50e493d343b1ae65cf41d0b6bd8` |
