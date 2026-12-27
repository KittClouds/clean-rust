# `fano-surprises-a001` · INSPECTION AND CLEANUP

- **Standing:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Package:** `Orraea-Odin/fano-surprises-a001/`
- **Run Command:** `build.ps1` (`STATIC_SCAN float_hits=0 do_hits=0`)
- **Dual-Run Determinism:** `DUAL_RUN_IDENTICAL=True` · SHA-256 `0AD53AFF85509842549E7063271423D3CBDEE849F2E80893AF9BD671BE6FE202`
- **Output Artifact:** `C:\orraea-odin-target\fano-surprises-a001\run1.txt`

## 1. Real Donor Bindings (Zero Edits to Frozen Packages)
- `glasswing-phoenix-a001/src` (`PHX_Poly_Escalator_V3`)
- `phantomwing-a003/src` (`pw4_build_rm2_basis`, `pw4_solve_rm2`, `pw4_solve_rm2_noisy1`)
- `credit_law/src` (`shapley_credit_exact_int`)
- `homeo_law/src` (`Schmitt`, `start`, `schmitt_step`)
- `forage_law/src` (`Monitor`, `step`)
- `perfect-cell-a001/src` (`pc_xorshift64`, `pc_popcnt16`, `pc_permille`)

## 2. Four Genuine Surprising Findings
1. **`S3` — Additive-Residual Shapley Overshoot Trap (MAJOR MATHEMATICAL FINDING):**
   - `FLAT_MAJORITY = 752 pm` vs `SHAPLEY_VOTE = 521 pm`; mean `phi`: `gang_each = -957`, **`genius = -198` (NEGATIVE for a 100%-exact organ!)**.
   - Root cause verified directly in `credit_law/src/shapley.odin`: `values[mask]` scores `|y| - |y - sum(preds)|`. For `k >= 2` agreeing `±1` classifiers, their sum overshoots `|y| = 1`, so adding even a 100%-exact organ increases overshoot `|1 - 4| > |1 - 3|` and makes `phi[genius] < 0`. While `phi[genius] (-198) >> phi[gang] (-957)` still ranks the genius #1, thresholding at `phi[j] > 0` wipes out the entire council!
2. **`S1A / S1B` — Split-Brain Symmetry Wall & Strict Order Non-Commutativity:**
   - `S1A` (`MAJ5 ⊕ BENT6`, exact 50/50 marginals): total symmetry deadlock (`499–521 pm`) across all 5 modes.
   - `S1B` (`MAJ5 ⊕ (b8 & b9)`, 75/25 split): **`RESID_GW->PW` (`728` late, `7/16` PW solves)** strictly beats **`RESID_PW->GW` (`503` late, `0/16` solves)** by **`+225 pm`** — live order non-commutativity!
3. **`S2` — Razor-Sharp 50% Disagreement Gaslighting Phase Transition:**
   - `0%` lies: `late = 1000` (`pw_crowned = 896 / gw = 0`).
   - `25%` surgical lies (`3,598` lies): **`late = 998` (`pw_crowned = 895 / gw = 1`)** — essentially immune!
   - `50%` lies (`7,202` lies): exact critical flip-flop (`gw = 430` vs `pw = 416`, `late = 749`).
   - `75%`–`100%` lies: complete capture (`gw = 879–887`, `late = 504–500`).
4. **`S4` — Boiling Frog Escape & `forage_law.step` Cold-Start Calibration Limit:**
   - `NO_RESET` boiled at `745 pm`. Both `STREAK_3` (`960 / 1000`) and **`HOMEO_SCHMITT` (`954 / 1000`)** escaped with **exact `16` resets (`1.0`/seed, `0` false resets)**.
   - `FORAGE_CUSUM` (`forage_law.step(&fmon, 16)`) collapsed to `0 pm` (`926` resets, `356` false resets) because `r = 16` exceeds `forage_law`'s internal fast threshold (`6`) in a single tick when `mu = 0` — an honest scale-mismatch boundary.

## 3. Unresolved / Follow-Up Opportunities
- Replace `phi[j] > 0` with `argmax` or mean-centered Shapley (`phi[j] - min(phi)`) on `S3` to verify whether relative Shapley rescues the lone genius to `1000 pm`.
- Library registration is pending.
