# CAP-EX-NIHILO-GOO-SWEEP-A001 · Results Receipt
## Exhaustive Interaction Sweep: Live Frozen CAP Ex-Nihilo (`G0..G5`) × 2D & 3D GOO / PHYSIS

**Campaign:** `physis-mycelium-v01`  
**Attempt:** `cap-ex-nihilo-goo-sweep-a001` (standalone under `Orraea-Odin/cap-ex-nihilo-goo-sweep-a001/`; live-imports unmodified `cap-hildi-ex-nihilo-a001/src`; all prior/frozen labs untouched)  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`  
**Unit Test:** `1/1 PASS` (`376.88 ms`, `0` memory leaks)  
**Verification:** `det_exact_match=true`, `origin_root=0xb75f2e91f56b8596`, `max_lerr=0`, `neg_clamps=0`, `total_cap_drifts=0`, `noise_false_births=0`, `rehydration_2d_3d_ok=true`, `elapsed=74 ms`, `ops=3,922,864`, `CGS_A001_ORACLE_OK=True`

---

## 1. `I1`–`I3` · `GOO → CAP` (75% Observed / 25% Blind Holdout, Live `G0..G5` vs `Rank-1 G0`)

Four distinct Ex-Nihilo grammars (`G0` Rank-1, `G1` Additive, `G3` Toeplitz Shift, `G5` Modulated Gate) fire spontaneously on real 1D/2D/3D goo data with **`0` conservation drift** and **`0` false noise births**:

| Block / Target | Raw Err | **Ex-Nihilo Err** | ExN Grammars `[G0..G5]` | ExN Bytes | Rank-1 Err | R1 Bytes | Key Finding |
|---|---:|---:|---|---:|---:|---:|---|
| `I1 F0_HORIZ_LANES` | `228` | **`60`** | `[1,0,0,0,0,0]` | `85` | `60` | `85` | 4-lane 2D bus crystallizes cleanly in `G0` |
| `I1 F1_LIVE_COLLISION` | `338` | `220` | `[1,0,0,0,0,0]` | `565` | `220` | `565` | Live `PHYSIS` `A→B` collision partially captured |
| `I1 F2_CHECKER_CLAD` | `192` | `84` | `[1,0,0,0,0,0]` | `221` | `84` | `221` | Strided clad fabric |
| **`I1 F3_ADDITIVE_POT`** | `153` | **`0`** | **`[0,1,0,0,0,0]`** | **`47`** | `153` (`b=0`) | `1,064` | **`G1` hits exact `0` error, `22.6×` compression!** |
| **`I1 F4_3D_CUBE_UNFOLD`** | `427` | **`171`** | **`[0,1,0,0,0,0]`** | `821` | `318` | `691` | **Live `4×4×4` 3D `HYBRID` cube: `-46.2%` error vs `R1`** |
| `I1 F5_NOISE_CTRL` | `229` | `229` | `[0,0,0,0,0,0]` | `1,166` | `229` | `1,166` | **`0` false births** |
| **`I2 G0_1D_CHAIN`** | `301` | **`147`** | **`[0,0,0,0,0,1]`** | `861` | `159` | `804` | `G5` beats `R1` on 1D chain Green's function |
| **`I2 G1_1D_RING`** | `379` | `177` | **`[0,0,0,1,0,0]`** | **`431`** | `123` (`b=3`) | `839` | **`G3` Toeplitz discovers shift physics (`1.95×` smaller)** |
| `I2 G2_2D_CLAD_4x4` | `449` | `449` | `[0,0,0,0,0,0]` | `332` | `449` | `332` | Sparse 2-lane `4×4` stays in exact `E` (`b=0`) |
| **`I2 G3_3D_POOL_64`** | `147` | **`69`** | **`[0,0,0,0,0,2]`** | `724` | `147` (`b=0`) | `818` | **`G5` halves 3D pool blind error while `R1` fails (`b=0`)** |
| `I3 W0_IMPULSE` | `447` | `292` | `[1,0,0,0,0,0]` | `499` | `292` | `499` | Impulse space-time wave |
| `I3 W1_STEALTH_FLAT` | `365` | `282` | `[1,0,0,0,0,0]` | `421` | `282` | `421` | Stealth flat-top wave |
| **`I3 W2_DUAL_COLLIDE`** | `662` | **`213`** | **`[1,1,0,0,0,0]`** | `907` | `329` | `867` | **`G0+G1` compose additively (`-35.3%` error vs `R1`)** |
| `I3 W3_NOISE_CTRL` | `250` | `250` | `[0,0,0,0,0,0]` | `1,154` | `250` | `1,154` | **`0` false births** |

---

## 2. `I4` · `CAP → GOO` Grammar-Guided Cladding Synthesis (`2D 12×12` & `3D 4×4×4`, `E = 2,048`)

| Dim / Builder | `rx` | `out` | `xtalk` | `scar` | `arr` | `cap_b` | `drift` |
|---|---:|---:|---:|---:|---:|---:|---:|
| `2D UNCLAD_K104` | `0` | `1,812` | `0` | `0` | `0` | `0` | `0` |
| `2D SELF_PHYSIS` | `0` | `1,729` | `0` | `4,274` | `0` | `0` | `0` |
| `2D RANK1_CAP_CLAD` | **`338`** | `600` | `0` | `0` | `15` | `1` | `0` |
| `2D EXNIHILO_CAP_CLAD` | **`338`** | `600` | `0` | `0` | `15` | `1` | `0` |
| `3D UNCLAD_K104` | `0` | `0` | `0` | `0` | `0` | `0` | `0` |
| `3D SELF_PHYSIS` | `0` | `0` | `0` | `6,615` | `0` | `0` | `0` |
| `3D RANK1_CAP_CLAD` | `0` | `0` | `0` | `0` | `0` | `0` | `0` |
| **`3D EXNIHILO_CAP_CLAD`** | **`332`** | `0` | `0` | **`0`** | **`34`** | **`1`** | **`0`** |

**Breakthrough for 3D GMN:** On a 3D `4×4×4` diagonal staircase, `UNCLAD`, `SELF_PHYSIS`, AND `RANK1_CAP` all deliver **`0`**; only **Ex-Nihilo (`G3` Toeplitz)** crystallizes the 3D shift law and synthesizes `K = 2` 3D cladding delivering **`rx = 332` with `0` scars**.

---

## 3. `I5` · `CAP → GOO` Predictive-Coding Residual Router (`d = 6`, `G = 200 + E_nov`)

| `E_nov` | `RAW_GOO_FULL` (`tx` / `rx` / `scar`) | `CAP_G_GOO_E_RAW` (`tx` / `rx` / `det`) | **`CAP_G_GOO_E_BOOST`** (`tx` / `rx` / `scar` / `det`) |
|---:|---|---|---|
| `4` | `816 / 331 / 0` (`det=true`) | `16 / 0 / false` (**FLOOR-EATEN!**) | **`512 / 155 / 0 / true`** (`-37.3%` E) |
| `16` | `864 / 366 / 0` (`det=true`) | `64 / 0 / false` (**FLOOR-EATEN!**) | **`512 / 155 / 0 / true`** (`-40.7%` E) |
| `64` | `1,056 / 515 / 4` (`det=true`) | **`256 / 10 / true`** (`-75.8%` E, `0` scar) | `512 / 155 / 0 / true` |
| `252` | `1,808 / 1,067 / 8` (`det=true`) | `1,008 / 477 / true` (`0` scar) | **`512 / 155 / 0 / true`** (`-71.7%` E) |
| `512` | `2,848 / 1,832 / 12` (`det=true`) | `2,048 / 1,245 / true` (`8` scar) | **`512 / 155 / 0 / true`** (`-82.0%` E) |

---

## 4. `I6` · `CAP ↔ GOO` Sleep/Wake Rehydration (`2,000`-Tick Total Famine) & 3D Z-Bridge

| Scenario | `E_in` | `rx` | `pk` | `arr` | `k_end` | `drift` |
|---|---:|---:|---:|---:|---:|---:|
| `2D_PRE_SLEEP` | `2,048` | `496` | `5` | `18` | `104` | `0` |
| `2D_SLEEP_NO_CAP` | `507` | **`0`** | `0` | `0` | **`2`** | `0` |
| **`2D_SLEEP_REHYD`** (`C=G+E`) | `2,048` | **`496`** | **`5`** | **`18`** | **`104`** | **`0`** |
| `3D_PRE_SLEEP` | `2,048` | `332` | `4` | `34` | `104` | `0` |
| `3D_SLEEP_NO_CAP` | `2,048` | **`0`** | `0` | `0` | **`2`** | `0` |
| **`3D_SLEEP_REHYD`** (pure `G3`) | `2,048` | **`332`** | **`4`** | **`34`** | **`104`** | **`0`** |
| **`3D_PERP_ZBRIDGE`** (conserved) | `2,048` | **`1,344` (`65.6%`)** | **`23`** | **`4`** | `104` | **`0`** |

---

## 5. `I7` · Adversarial `90°` Regime Flip (`H → V → H`: Stiff CAP vs Lifecycle CAP vs GOO)

| Policy | `ph0_H` | `ph1_V` | `ph1_stale` | `ph2_H` | `reversals` | `wakes` | `drift` |
|---|---:|---:|---:|---:|---:|---:|---:|
| `GOO_ONLY` | `0` | `0` | `0` | `0` | `0` | `0` | `0` |
| `CAP_STIFF_NOLIFE` | `576` | **`0`** (locked!) | `0` | `576` | `0` | `0` | `0` |
| **`CAP_LIFECYCLE_ON`** | **`576`** | **`338`** | **`0`** | **`576`** | **`2`** | **`1`** | **`0`** |
