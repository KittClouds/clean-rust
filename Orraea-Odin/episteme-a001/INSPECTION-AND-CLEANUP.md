# EPISTEME-A001 · Mandatory Inspection & Cleanup Receipt

- **Date:** 2026-12-26
- **Scope:** Standalone package `Orraea-Odin/episteme-a001/` (`src/`, `cli/`, `py_oracle/`)
- **Standing:** `proposed` · `HOLD` · `ai_only_self_audit`

---

## 1. What Was Inspected

1. **Preflight source inspection of all 16 live donor families (18 packages):** Read live `.odin` source definitions (never READMEs alone) for `qst-v3`, `apate`, `jester_v2`, `jester_echo_v2`, `jesternomics-a002`, `anamnesis_kodi`, `anyonica-a001`, `holonomia-a001`, `homeo_law`, `mahoraga-wheel-a001`, `forage_law/v02`, `act_law-a004`, `credit_law`, `cbwa-v2`, `glasswing-phoenix-a001`, `glasswing-tempest-a002`, and `mimesis`.
2. **Post-implementation adversarial audit of `episteme-a001/src/*.odin`:** Traced every live decision branch in `E01`–`E08` to hunt for oracle leakage, hardcoded constraints, tautological rollbacks, scripted phase tags, and static-hygiene violations.
3. **Independent pure-Python verification:** Executed `py_oracle/verify_episteme_a001.py` verifying dual-run JSON SHA-256 identity, `Q_8` non-Abelian multiplication, 16-sign Walsh `four_ways` 4-way tie and GF(2) invariant subspace rank, exact 180-tick `E07` 3-regime utilities, `E08` `N2 > N1` inequalities across World L1 and World L2, and zero git modifications to any of the 18 imported frozen donor packages.

---

## 2. Defects Discovered & Repaired

| # | Defect Discovered During Build / Adversarial Audit | Root Cause | Repair Applied |
| --- | --- | --- | --- |
| 1 | **Oracle leakage in initial `E02` draft:** Echo's shadow check initially called `e02_eval_gw_clean(w_shadow)`, which read ground-truth XOR bits during live rollback decisions | Convenience helper reused inside live decision branch | Replaced with `eval_self_witness(w, &wit_x24, &wit_pred)` built strictly from the organism's own pre-shock calm predictions (`0` ground-truth bits accessed during live decisions) |
| 2 | **Tautological rollback shortcut in `E02` (`\|\| local_shock`) and unchecked rollback in `E08`:** Echo rolled back on `local_shock` without checking whether the counterfactual shadow actually degraded | Single-step `PHX_WingV3` majority bit doesn't flip on step 1 | Replaced BOTH with genuine **32-step counterfactual shadow rollouts** (`w_shadow^ = w_live^; for sc in 0..<32 { phx_w3_step(w_shadow, ...) }`) checking strictly `eval_self_witness(w_shadow) < eval_self_witness(w_live)` |
| 3 | **Hardcoded CBWA constraints in initial `E04` and `E08` L2:** Initial draft added fixed masks `0x01, 0x08` instead of deriving them from the live tied keys | Hardcoded prior assumption about tied key set | Replaced in BOTH `E04` and `E08` with live data-driven **GF(2) invariant parity extraction** scanning all 15 non-zero 4-bit masks over `{k : dists[k] == min_d}` -> CBWA dynamically computes exact `#SAT = 4` (`rank = 2`, keys `{4, 5, 10, 11}`) |
| 4 | **`Mahoraga Wheel` `ctx3` out-of-range index (`3` in `0..<3`)** | Passed `t & 3` into 3-branch `mw_step_stream` | Clamped caller input to `t & 1` (`0..2`) |
| 5 | **`FORAGE-LAW` duplicate coords & disabled flags (`E07`, `E08`)** | Missing `use_costs = true`, `allow_quarantine = true`, and duplicate `(x0, x1, ctx)` tuples | Constructed strictly unique `(x0, x1, ctx)` probe pools, enabled flags, and read live `frame.quar` |
| 6 | **`ANAMNESIS-KODI` `ERASED_MAX = 12` overflow (`E03`, `E08`)** | Initial masks had `> 12` erased bits | Used 3-bit vault erasure `0x0301` at `steps = 1`, producing exact 8-origin open fiber |
| 7 | **`ACT-LAW` single-law greedy bending on V-shaped `x1` law (`E01`)** | Called 1-at-a-time `al.refine` instead of simultaneous `al.refine_pairs` | Switched to native `al.refine_pairs(eco_a, &led_a)` -> residual `224 → 0` exact |
| 8 | **`APATE` `suffer` denominator bug in `E08`** | Divided by `40` instead of `40 * ap.DIE` (`7,680` die-sides) | Corrected denominator to `u64(40 * ap.DIE)` -> `500pm` (`N1`) vs `547pm` (`N2`) |

---

## 3. Rerun & Verification After Final Cleanup

- **Static scan (`src/*.odin`):** `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`
- **Odin test suite:** `2/2` PASS (`572.87 ms`, `0` memory leaks)
- **Release CLI (`-o:speed`):** `8/8` PASS, exit code `0`, `origin_root = 0x87c5027d3d6eabfe`
- **Python oracle (`verify_episteme_a001.py`):** `EPISTEME_A001_ORACLE_OK = true`, dual-run JSON SHA-256 `07693651ca5b3e437e7622582a0b3ad4b833707c561b11a5f272170852934e44`
- **Frozen donor integrity:** Verified via `git status` — `0` modified/deleted/renamed files across all 18 imported donor packages.
- **Disposable artifacts:** Build outputs stay isolated in `C:\orraea-odin-target\episteme-a001\`, leaving `Orraea-Odin/episteme-a001/` clean of binaries and temporary files.

---

## 4. What Remains Unresolved

- Pure self-witness Echo (`E02`/`E08`) vs legitimate persistent regime shift on the same input space requires integrated Echo+Jurisdiction arbitration in a future campaign (`EPISTEME-A002`).
- Unifying all 5 world modalities (spatial pins, Boolean stream, scalar temporal stream, Walsh signs, 8×8 reversible lattice) into one shared physical sensor substrate remains open work.
- All results stand at `proposed` · `HOLD` · `ai_only_self_audit`.
