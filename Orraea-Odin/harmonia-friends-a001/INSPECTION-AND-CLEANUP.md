# INSPECTION-AND-CLEANUP — `harmonia-friends-a001`

**Standing:** `proposed` · **`HOLD`** · Review: `ai_only_self_audit` · Novelty: `unassessed`

## What Was Inspected

- **Pre-wiring worlds lock:** Verified `cli/worlds.odin` SHA-256 (`a80ec545e65899654da951b38eb38c4a7f4fc23ac081f3e1f6b7a23783a560ea`) matches `receipts/worlds-before-her-friends.sha256` before and after all edits. Zero bytes modified.
- **Core source (`src/blind.odin`, `src/friends.odin`, `src/sorter.odin`, `src/together.odin`):**
  - Verified live imports only (`harmonia/src`, `harmonia-invents-a001/src`, `ferryman/src`, `prismatic/src`), zero cloned donor code.
  - Verified zero floating-point types (`f16/f32/f64`) and zero `do` keywords in non-comment code.
  - Traced `Asking.answer` call sites: called solely inside `question()` when `.PRISMATIC in who`, strictly capped at `min(ask.allowed, QUESTIONS) = 8`.
  - Traced `Idea.since` anti-leakage boundary: every Ferryman-fitted order stores `since = z.asked`, and `score(z, &f, f.since)` reads only `z.pins[f.since:z.asked]`.
  - Traced `dress()` offset arguments (`0` in `feel_idea`, `LISTEN` in `decide`, `2 * LISTEN` in `judge_it`), matching `way.t`.
  - Traced `think()` `z.from_ferryman` scratch save/restore (`was := z.n_ferryman`, reset from `0`).
  - Traced `decide()` empty-list guard (`best_of(z.world[1:z.n]) + 1 == 0` when `z.n == 1`).
  - Traced `LESSON` ordering in `cli/main.odin`: runs immediately after `.RFP` in `Way_To_Live` enum order whenever all arms run (`~{}`).
- **Sealed donor directories:** Untouched (`harmonia`, `harmonia-a002`, `harmonia-invents-a001`, `harmonia-lack-a001`, `ferryman`, `prismatic`, `kitsune-fst`).

## Defects Discovered & Repaired

1. **Initial build missing `-collection:kitsune`:** Resolved by matching house build flags from `harmonia-invents-a001/build-harmonia-invents-a001.ps1`.
2. **Missing `judge` harness & diagnostics:** Added `cli/judge.odin` and `judge` subcommand + `says`/`was`/`is` telemetry in `cli/main.odin` to evaluate all `22` house tiles × `20` worlds × `4` lives (`1,760` lives) across all `10` arms.
3. **Unit-test stack-escape & leak cleanup (`tests/friends_test.odin`):** Passed `toy: ^toys.Toy` from caller, used distinct toys per stream in `test_world_says_distinguishes_clean_and_harmed`, freed `hi.View.row` dynamic arrays so `tests.exe` passes `5/5` with `0` leaks.
4. **Unit-test threshold correction:** On toy seed `2026` with `LEAK`, `world_says` returned `SOUNDS_RIGHT` (`was=655, is=777`), not `SOUNDS_BETTER`, confirming the two-tier acceptance design; added a `REVERSED` fixture (seed `3030`) verifying `SOUNDS_BETTER` directly.

## Verification Executed

- **Build:** `-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -vet-packages:main,harmonia_friends,friends_test -warnings-as-errors -collection:kitsune=.../kitsune-fst/src` — exit `0`.
- **Unit tests (`tests/friends_test.odin`):** `5/5` pass (`1.27 s`, `0` leaks).
- **Practice determinism (`practice 4` × 2):** `PRACTICE_DETERMINISM=True`, SHA-256 `aa42227a58483ca499680f413148dadfec8a098265df277c282dee6c90a052f2`.
- **Full judge (`1,760` lives, `574 s`):** exit `0`; `receipts/lives.csv` (`1,761` lines).
- **Dual-run life-0 parity (`trials/check_synergy_and_parity.py`):** `DUAL_RUN_PARITY checked=440 mismatches=0` against independent 1-life probe.
- **Independent Python oracle (`oracles/tables.py`):** `HARMONIA_FRIENDS_ORACLE_OK=true rows=1760` (bounds, `P == organs`, `NO => new == 0`, `new == 0 => arm == organs`, `asked <= 8`, `0` asked on non-Prismatic arms).

## Adversarial Self-Review & Remaining Unresolved Limits

- **Attempted to disprove 3-way synergy:** Checked `RFP` vs `FP`, `RF`, `RP`, `R`, `F`, `P`, `INVENTS`, `BY_CHANCE`, and `LESSON`. On `LOT_AND_RULE` (`n = 440`), `I3 = +46.85 ± 1.97 pp` (`23.8 SE`); `RFP - LESSON = +45.6 pp` (`59.6%` vs `14.0%`). Not an artifact of 8 supervised labels or any 2-organ subset.
- **Attempted to disprove Prismatic:** Paired against `BY_CHANCE`, `RFP` still leads `+2.73 ± 0.42 pp` (`t = +6.49`) and saves `0.66 ± 0.04` questions (`t = +14.97`). Note: on `LOT` alone accuracy gain is within noise (`+1.70 ± 1.55 pp`, `t = +1.10`), though question savings are strong (`+1.26 ± 0.15`, `t = +8.32`).
- **Unresolved limits (documented honestly, NOT closed):**
  1. `QST_V3_LANES` (`23.2%`) and `TWO_STRIKES` (`24.9%`) have `256/256` still words across `10/17` harmed worlds; 8 live answers do not resolve permutation ambiguity.
  2. `by lot then checkered` achieves only `19.4%` (`16/88 >= 50%`).
  3. `SOUNDS_BETTER` caused `8/706` regressions `>1 pt` relative to `organs` (none on `WELL` worlds; `0/264` harmed there).
  4. `R` trails `INVENTS` by `-0.77 ± 0.23 pp` due to `feel_idea` re-scoring differences in `harmonia-friends-a001/src/together.odin`.
  5. `leaking then by lot` (`BEYOND`) achieves `13.6%` (`7/88 >= 50%`) via partial overlap with `i1-minx sorted` / `sorted`; `a foreign tongue` remains near baseline (`8.3%`).
  6. `cli/main.odin` relies on `.RFP` running before `.LESSON` in `Way_To_Live` enum order when invoking `LESSON`; passing `{.LESSON}` alone would leave `z.asked == 0` and skip `LESSON`.
  7. No independent human review, no Lean formalization, and no literature benchmark comparison performed (`HOLD`).
