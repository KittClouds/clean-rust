# THESEUS-AEGIS-A001 — Inspection and Cleanup Receipt

## 1. Preflight Inspection

- Read `Orraea-Odin/theseus-a003/` source in full: `README.md`, `src/physics.odin`, `src/machine.odin`, `src/rule.odin`, `src/shortcut.odin`, `src/study.odin`, `cli/main.odin`, `rules/healer.rule`, `rules/cancer.rule`, `rules/greedy.rule`, `tests/theseus_a003_test.odin`, and `oracles/check_theseus_a003.py`.
- Verified the three exact architectural bottlenecks in `healer.rule` under `theseus-a003`'s unmodified physics:
  1. Voting on DNA words `0..35` (`17/32` majority) causes healthy cells to self-convert into cancer on meteor boundaries.
  2. Writing all 48 words without a 1-word echo check lets healthy cells turn healthy neighbors into working cancer over lying wires (because `wire_fails(m, to, key)` uses the same `key` for `heard` and `deliver` within a wake).
  3. Healing only a single `sick` cell per wake fails against multi-hand `greedy.rule`, and hunting only inside local `ASKS` (`[-4..+4]`) forfeits half of `physics.odin`'s documented `[-8..+7] × [-8..+7]` reach.
- Confirmed `Orraea-Odin/theseus-a003/` remained **100% untouched** (`THESEUS_A003_UNTOUCHED ok=24 bad=0` against `THESEUS-A003-MANIFEST.sha256`).

## 2. Post-Implementation Inspection & Defects Discovered

### Defect 1 (`AEGIS-V1` → `V2`): `wchk` Dilution, Missing Canary Abort & Missing Traitor Check
- **Discovered:** V1 scored `0/6` on `1H Cancer @ 3%` and `0/4` on `Traitor @ 4–5%`.
- **Repaired:** Added word-0 Canary Abort and word-36 same-clock Traitor check in `V2`.

### Defect 2 (`AEGIS-V3` → `V4`): Stealth `word-0`-Intact Broken Cells Under `Noise` and `1..35` `Slip`s
- **Discovered:** Full `V3` suite exposed `big Noise` stalling at `fin = 0` (`broken = 6,623`) and `390 / 2,304` 1-bit `Slip` failures concentrated in words `1..23, 29`. Root cause: `1/64` random word checking let cells with intact `word 0` and corrupted `word 1..23` spread faster than they were inspected.
- **Repaired:** Replaced random word sampling with a 7-instruction full-36-word DNA verifier (`35..0` on every wake) and Exact-Witness Canary Abort (`AEGIS-V4`, `94 / 96` instructions). Re-ran full suite: `7 / 7` big sums (including `big Noise`, `fin = 650, right = true`) and **`2,304 / 2,304` slips healed (`100%`)**.

### Defect 3 (Upstream `theseus-a003` `deliver()` `m.clean` Cache Quirk Caught by Independent Python Oracle)
- **Discovered:** On `run1`, `oracles/check_aegis.py` passed `1,333 / 1,334` checks — including **`11 / 11` exact 64-bit FNV-1a cell digests** — and flagged a single discrepancy: `replay aegis Traitor broken` (Odin reported `broken = 7` while `turned = 324/324` and Python independently computed `broken = 0` from exact cell memory).
- **Root Cause:** In frozen `theseus-a003/src/machine.odin:157`, `deliver(m, to, w, x, key)` sets `m.clean[to] = false` unconditionally even when `w >= RING (36..47)` (value words, not DNA!) and only calls `look_over(m, to)` when `w == 0`. `healer.rule` never triggered this because it always wrote `47..0` ending at `w == 0`; `AEGIS-V4`'s Exact-Witness Traitor Canary writes only `w = 36` and aborts on a Traitor lying wire without touching `w = 0`, leaving `m.clean[to]` stale `false` even though all 36 DNA words are intact.
- **Repaired (without modifying `theseus-a003`):** Added `for idx in 0 ..< len(m.cells) do th.look_over(&m, idx)` at the end of `run_trial_aegis` in `src/aegis_fast.odin` before reading `th.broken_rules(&m)`. Verified zero effect on simulation state or digests, and re-verified `replay_verify` with `oracles/check_aegis.py`: **`AEGIS_PYTHON_CHECKS=123 MISMATCHES=0`**.

### Defect 4 (Test Allocator Leak in Initial `aegis_test.odin`)
- **Discovered:** Initial `odin test` flagged `36 × 8B = 288B` leaked `Outcome.answer` strings in the test harness.
- **Repaired:** Added `defer delete(o.answer)` on all trial calls in `tests/aegis_test.odin`; re-ran `odin test`: `5 / 5` passed, `0` leaks.

## 3. Verification & Cleanup Performed

- **Shortcut Equivalence Proof:** `tests/aegis_test.odin::aegis_v3_shortcut_bit_exact_all_harms` verified `aegis_v4_shortcut` produces **identical 64-bit FNV-1a digests** to `th.run_body` (`slow = true`) across all `9` `th.Harm` modes × `{1, 3}` hands (`18 / 18`), and never runs on broken cells (`!m.clean[i]`).
- **Instruction Cycle Budget Audit:** Worst-case `AEGIS-V4` wake executes `~14,790` cycles (`< 37%` of `BUDGET = 40,000`), never truncating.
- **Dual-Run Determinism:** `285 / 285` overlapping trials between `run1` and `run2` matched exact 64-bit digests.
- **Temporary Files Removed:** Deleted disposable scratch scripts (`cli/probe.odin`, `cli/diag.odin`, `cli/ablate_mech.odin`, `cli/ablate_v3.odin`, `v4_check/`). Kept clean standalone tree under `Orraea-Odin/theseus-aegis-a001/` and build/outputs under `C:/orraea-odin-target/theseus-aegis-a001/`.

## 4. Unresolved / Open Items

- `Traitor +Cells` alone (`24.0%` vs `HEALER 29.5%`) and `swap` stochastic per-sheet fixation (`45%`: `1/7`, `55%`: `6/7`) remain documented design trade-offs in `NEGATIVE-RESULTS.md`.
- No custom long-range `[-8..+7] × [-8..+7]` enemy cancer was tested; all tests used `theseus-a003`'s exact unmodified `cancer.rule` and `greedy.rule`.
- Scientific qualification remains **HOLD** (`proposed` / `ai_only_self_audit`).
