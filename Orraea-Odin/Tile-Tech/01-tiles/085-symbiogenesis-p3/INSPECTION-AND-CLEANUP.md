# `SYMBIOGENESIS-P3` — Inspection & Cleanup Receipt

## What Was Inspected
- **Live donors (read-only, untouched):**
  - `kintsugi-fano/src/{law,sheet,harm,heal}.odin`: verified `kf.Sheet` (`8,192 B`), `kf.hurt` (all 7 `Harm` modes including `COLOURS_ONLY`, `FOREIGN`, `SHIFTED`), `kf.heal` (`BARS={7,5,3,1}`, `ROUNDS=12`, exact `WHOLE` semantics warning), and `kf.lost_families`.
  - `qst-v3/src/{types,walsh,parity}.odin`: verified `q3.Receipt_64` (`64 B #align(64)`), `q3.walsh_code(key, 16, 1)`, `q3.PARITY_EITHER` sign-flip invariance, `WIN=24` fading average, and `K - 4d` skip bound (`d <= 3` holds current key).
  - `credit/src`: `crd.crd_clamp`.
- **Self-code (`symbiogenesis-p3/src/*.odin`, `cli/main.odin`, `oracles/verify_p3.py`):**
  - Confirmed zero peeking at `orig` / `pre_dig` inside `q3_alert` or `p3_sheet_sig16`.
  - Confirmed zero floats, zero `do`, zero `/` or `%` in `src/*.odin` (`STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`).
  - Confirmed `0` heap allocs, `0` leaks, `0` bad frees via `mem.Tracking_Allocator`.

## Defects Discovered & Repaired
1. **Compile fix (`cli/main.odin`):** `fmt.sbprintf(b, ...)` missed `&` on 3 lines (`107, 109, 111`) -> fixed to `&b`.
2. **Vacuous `0/0` false-heal test (adversarial self-review!):** Initial run stopped `FOREIGN` at `20×20`, producing `false_heal=0, q3_caught=0` (a vacuous pass!). Extended `FOREIGN` to `{24, 26, 28, 32}`, added non-foreign harms at `24×24`, added `HOLE 22×22`, added Experiment B2 scattered erasure/scribble sweep (`1/16..9/16`), added explicit `q3_ans_caught` (strict `q3.Tracker.answer`/`changed` detection separate from `post_sig != pre_sig`), added unit-test assertions on `FOREIGN 32×32`, and added non-vacuous oracle check `q3_false_heals_non_vacuous` (`total_fh > 0`).

## Reruns Executed
- Full `build.ps1` rerun after expansion:
  - `odin test`: `3/3` passed (`20.3167ms`), `0` allocs, `0` leaks.
  - Dual-pass determinism: `run1 == run2` SHA-256 `2f1506c84fa6cb7a7258c2e8e487e10303a7457cfb5f99fd089dd534301cc1fc` (`10,304 B`), `FINAL_RECEIPT_ROOT=0x4112dbc1b60c955d`.
  - Python 3 stdlib oracle: `P3_ORACLE_OK=True failed=[]` (`q3_false_heals=8, q3_caught=8, q3_ans_caught=8, q3_false_alarms=0`).

## Unresolved / Out-of-Scope
- Unkeyed `FOREIGN` sheet matching the same 16-bit Walsh parity (probability `1/65,536` random, higher for adversarial crafting targeting the 16 bank parities) would not be caught by `p3_sheet_sig16` alone; cryptographic MAC/hash witness is future work.
- Scattered erasure `>= 12.5%` leaves small residual errors (`2.4` B avg); multi-layer or higher-rate Fano/LDPC codes remain future work.
- `P3-4` draft prose mentioned tick `100` while executed code uses tick `60` over `120` ticks; explicitly documented rather than silently rewritten.
- Frozen/donor trees verified untouched; zero git commits/pushes; build outputs strictly under `C:\orraea-odin-target\symbiogenesis-p3\`.
