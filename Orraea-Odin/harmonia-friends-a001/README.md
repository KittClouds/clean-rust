# harmonia-friends-a001: Harmonia, Ferryman and Prismatic

*No organ is perfect alone.*

[Harmonia](../harmonia/README.md) adapts to damaged wires using six small organs. [Harmonia Invents](../harmonia-invents-a001/README.md) searches short arithmetic recipes (`<= 7` signs) from meaningless parts and a 4-page childhood notebook. Where she hits a wall — arbitrary plug permutations with no short rule, repeated-word tiles that fit multiple wrong hypotheses, or a random permutation stacked underneath a rule — two live house tiles step in through clean imports:

- **Ferryman** (`ferryman/src`, `op_lapjv`): solves exact linear assignment to sort arbitrary plug permutations, seeded by Hamming-distance chains (`CHAIN=10`) and iteratively refined over `ROUNDS=12` rounds with `PIN=24` answer weighting.
- **Prismatic** (`prismatic/src`, `static_greedy`): chooses the single live moment (up to `ALLOWED=8` out of `MOMENTS=64`) that best separates surviving competing hypotheses (`pr.WORLDS`), penalizing unsteady transition moments.
- **Rule-before-plugs listener** (`src/blind.odin`): evaluates pairwise Hamming-distance distributions (permutation-invariant!) against the neighbour's voice *before* Ferryman sorts plugs, handing Ferryman `BASES=10` recipe candidates to sort behind.

Nothing is cloned; all three house tiles (`harmonia`, `harmonia-invents-a001`, `ferryman`, `prismatic`) are imported live. `src/` contains **zero floating-point types**, **zero `do` keywords**, and **zero foreign imports**. `cli/worlds.odin` is sealed to its pre-wiring fingerprint (`a80ec545e65899654da951b38eb38c4a7f4fc23ac081f3e1f6b7a23783a560ea`).

**Standing:** `proposed` · **`HOLD`** · Review: `ai_only_self_audit` · Novelty: `unassessed`.

## Evaluation Setup

- **22 real house tiles:** 15 met by Harmonia-1 (`harmonia/boxes`) + 7 met by Harmonia-2 (`harmonia-a002/boxes`).
- **20 worlds (`WORLDS`):** `WELL` (3), `SHORT` (4), `LONG` (3), `LOT` (2), `LOT_AND_RULE` (5), `BEYOND` (3).
- **4 lives per pair (`SEED=71_000_000`):** **`1,760` lives** × `10` arms (`INVENTS`, `F`, `P`, `R`, `RF`, `RP`, `FP`, `RFP`, `BY_CHANCE`, `LESSON`).
- **Anti-leakage rule:** `Asking.answer` is the only path to ground truth, capped at `ALLOWED=8` questions. For any Ferryman-fitted idea created when `z.asked` answers were known, `score(z, &f, f.since)` only counts answers received *after* `f.since`.
- **Two-tier gate (`world_says`):** `SOUNDS_BETTER` accepts on `new.right >= was.right`; `SOUNDS_RIGHT` (real words, not clearly louder than `organs`) requires `new.right >= was.right + AHEAD_BY` (`2` later answers). `NO` never accepts.

## Headline Results (`1,760` lives, % right out of `1,024` ticks)

| Kind | Lives | `alone` | `organs` | `INVENTS` | `F` | `P` | `R` | `RF` | `RP` | `FP` | **`RFP`** | `BY_CHANCE` | `LESSON` | `told` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **ALL** | 1,760 | 27.3 | 28.2 | 38.0 | 25.9 | 28.2 | 37.3 | 36.5 | 43.4 | 47.3 | **68.9** | 66.2 | 29.8 | 92.5 |
| `WELL` | 264 | 67.7 | 78.4 | 78.2 | 78.4 | 78.4 | 78.4 | 78.4 | 78.9 | 79.1 | **79.1** | 79.1 | 26.2 | 78.4 |
| `SHORT` | 352 | 26.1 | 21.3 | 63.6 | 13.0 | 21.3 | 59.5 | 58.1 | 84.2 | 45.8 | **86.5** | 82.4 | 26.3 | 94.8 |
| `LONG` | 264 | 20.9 | 20.2 | 26.8 | 20.6 | 20.2 | 27.4 | 27.3 | 33.5 | 79.2 | **81.8** | 76.1 | 59.8 | 94.3 |
| `LOT` | 176 | 38.5 | 41.7 | 41.7 | 34.4 | 41.7 | 41.7 | 35.6 | 42.7 | 81.4 | **82.2** | 80.5 | 55.7 | 94.2 |
| **`LOT_AND_RULE`** | 440 | 5.8 | 5.8 | 6.6 | 5.9 | 5.8 | 6.5 | 7.7 | 6.8 | 10.6 | **59.6** | 57.0 | 14.0 | 96.0 |
| `BEYOND` | 264 | 23.3 | 23.6 | 24.8 | 23.7 | 23.6 | 24.7 | 23.3 | 25.2 | 24.0 | **29.0** | 27.4 | 17.3 | 94.9 |

Mean questions asked: `RFP = 5.48`, `BY_CHANCE = 6.14`, `FP = 4.81`, `RP = 4.68`, `P = 0.00`. Mean Ferryman calls (`RFP`): `874.1`/life.

## Key Discoveries

1. **Irreducible 3-way synergy on `LOT_AND_RULE` (`n = 440`):** Every single organ and every pair fails (`organs 5.8%`, `F 5.9%`, `P 5.8%`, `R 6.5%`, `RP 6.8%`, `RF 7.7%`, `FP 10.6%`). Only all three together break through (**`RFP 59.6%`**, `I3 = RFP - RF - RP - FP + R + F + P - organs = +46.85 ± 1.97 pp`, `23.8 SE`):
   - `by lot then running count`: `82.2%` (`i1-ninx sorted` × 65)
   - `by lot then leaking`: `80.2%` (`i1-minx sorted` × 60)
   - `by lot then rolling`: `59.9%` (`it-n sorted` × 35, `it-b sorted` × 14)
   - `by lot then adding up in time`: `56.3%` (`ibinx sorted` × 42)
   - `by lot then checkered`: `19.4%` (`toinx sorted` × 9; hardest of the five)
2. **Ferryman alone hurts (`F = 25.9%` vs `organs = 28.2%`):** Without live questions from Prismatic, exact assignment locks onto wrong plug permutations (`SHORT -8.31 pp`, `LOT -7.28 pp`). Pairing Ferryman + Prismatic (`FP`) drives massive 2-way synergy on `LONG` (`FP_int = +58.59 pp`) and `LOT` (`FP_int = +47.00 pp`).
3. **Prismatic breaks Harmonia's `SHORT` repeated-word wall (`RP = 84.2%` vs `R = 59.5%`, `RP_int = +24.72 pp`):** On `leaking`, `R = 68.1%` jumps to `RP = 94.7%` and `RFP = 95.3%`.
4. **Prismatic beats random questioning (`BY_CHANCE`):** Overall **`+2.73 ± 0.42 pp` (`t = +6.49`, `241` wins / `145` losses)** while saving **`0.66 ± 0.04` questions (`t = +14.97`)**. Accuracy wins hold on `SHORT` (`+4.09 pp`), `LONG` (`+5.72 pp`), `LOT_AND_RULE` (`+2.60 pp`), and `BEYOND` (`+1.65 pp`); question savings hold in every single `Kind` (`t = +4.99` to `+8.32`).
5. **Listening matters (`RFP - LESSON = +39.10 ± 0.95 pp`):** Pure supervised plug-sorting on the same answers only reaches `29.8%` overall (and `14.0%` on `LOT_AND_RULE`).
6. **`SOUNDS_RIGHT` gate safety:** Of `597` `SOUNDS_RIGHT` verdicts, `275` passed the `AHEAD_BY = 2` live-answer test — **`272/275` helped by `>1 pt`, `0/275` harmed by `>1 pt`, mean `+66.83 pp`**. On `WELL` worlds (`n = 264`), `RFP` accepted `6/264` (all in `broken wires`), harmed `0/264` by `>1 pt`, mean `+0.61 ± 0.36 pp`.

## Honest Limits & Hard Failures

- **`QST_V3_LANES` (`23.2%` vs `77.7%` `told`) and `TWO_STRIKES` (`24.9%` vs `87.8%` `told`):** On `10/17` harmed worlds, `still_words = 256/256` (every word maps to another valid word under wire permutation). Eight answers do not uniquely identify the permutation.
- **`PALADIN` (`34.6%` vs `78.7%` `told`) and `LATTICE_BOOK` (`52.3%` vs `91.5%` `told`):** Large gaps remain relative to `told`.
- **`by lot then checkered` (`19.4%`):** Only `16/88` lives reach `>= 50%`.
- **`BEYOND` (`29.0%` vs `94.9%` `told`):** `a foreign tongue` stays near baseline (`8.3%`); `mirrored every other tick` (`65.2%` vs `61.3%` `organs`) gains little; `leaking then by lot` (`13.6%`, `7/88 >= 50%`) achieves partial recovery with `i1-minx sorted` / `sorted` despite reversed operator order.
- **`R` vs `INVENTS` bookkeeping gap (`-0.77 ± 0.23 pp`):** `R` re-scores `harmonia-invents` candidates via `feel_idea` and `world_says` (with `asked = 0`, so `SOUNDS_RIGHT` is never accepted).
- **`SOUNDS_BETTER` rare regressions:** `8/706` accepted `SOUNDS_BETTER` lives dropped by `>1 pt` relative to `organs` (all on high-baseline lives).
- **Compute cost:** `874.1` Ferryman calls/life; `1,760` lives ran in `574 s` on `8` threads.

## Reproducibility

- Build/test/verify: `build-harmonia-friends-a001.ps1` (`-VerifyManifest`, `-FullJudge`).
- Receipts: [lives.csv](receipts/lives.csv) (`1,760` rows), [tables.txt](receipts/tables.txt), [synergy.txt](receipts/synergy.txt), [practice.txt](receipts/practice.txt), [worlds-before-her-friends.sha256](receipts/worlds-before-her-friends.sha256).
- Unit tests: [friends_test.odin](tests/friends_test.odin) (`5/5` pass, `0` leaks).
- Independent Python checks: [tables.py](oracles/tables.py), [check_synergy_and_parity.py](trials/check_synergy_and_parity.py).
- Determinism: `PRACTICE_DETERMINISM=True` (`aa42227a...`), `DUAL_RUN_PARITY checked=440 mismatches=0` against the independent 1-life probe.
