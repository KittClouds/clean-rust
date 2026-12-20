# Frozen predictions: cross-environment acquisition

Written before any arm was run on the fresh populations below, and before those populations were
generated. Development only; no terminal seed.

## Fresh populations

| Set | Source | Seed | Tasks |
|---|---|---|---|
| `b` | environment B generator (`independent/generate.py`, unchanged) | 7300117 | 192 |
| `b-composed` | `populations/compositions_b.py`: B's families and computations, one literal added | 7300118 | 64 |
| `familiar` | fresh seeds of A's generators | 7300211 | 158 |
| `compositions` | compositions of A's templates | 7300212 | 64 |

## Acquisition, held fixed

- A: history `0x6704_8001`, 24 programs, as in the forge and transfer studies.
- B: the 192 target programs of generator seed 7300001 (`populations/history-b-7300001.jsonl`), all
  strata, no filtering. Seed 7300003 is used only for the 384-program curve point.
- Both: GR-04's anti-unification and relevance filter; `f` arms keep every candidate; `m` arms keep
  what greedy description-length selection accepts before it stops by itself.
- `Bfa` (no definition above four parameters) was chosen from the development curves and is not part
  of the inherited configuration.

## Already observed (not predictions)

Acquisition counts from `receipts/cross-build-a001`: `Am` 4 definitions, `Bm` 16, `Bf` 1,218; selection
given `Am` keeps 12 new B definitions instead of 16. Development curves (`receipts/cross-curves-a001`,
B seed 7300002 and familiar seed 7300201): `B192m` 0.87 on B tasks, `B192f` 5.7; `A24f` 0.44 and
`A4` 0.81 on familiar.

## Predictions

Ratios are time against `S0`; below 1 is faster.

1. **The method finds useful B definitions.** `Bm` on `b` is between 0.78 and 0.95.
2. **Content, not enrichment.** `Bm` / `RPbm` on `b` is at most 0.95, interval below 1.
3. **Recurrence decides.** On `b`, `Bm` is at most 0.85 on the `families` and `computation` strata and
   at least 0.93 on `shallow`, `deep` and `evidence`.
4. **Composition.** `Bm` on `b-composed` is at most 0.80, and `Bm` / `RPbm` at most 0.85.
5. **Full B is too expensive.** `Bf` on `b` is above 1.5; `Bfa` is below `Bf` and above 1.
6. **No A-to-B transfer for compact A.** `Am` on `b` is at least 1.0; `Af` on `b` is 0.9 to 1.15.
7. **No B-to-A transfer for compact B.** `Bm` on `familiar` and on `compositions` is 0.95 to 1.25.
8. **Answers.** On `b`, `Bm` has at least `S0`'s correct count minus 3, and at most 4 single wrong
   answers where `S0` still holds the hidden meaning.
9. **Own solutions suffice.** `Sm` on `b` is within 0.05 of `Bm`.
10. **Exact reuse does not help.** `Ax` and `Bx` are at least 1.0 on all four sets.
11. **Compact accumulation keeps A.** On `familiar` and `compositions`, `ABm` and `ABu` are within
    0.10 of `Am`. On `b`, `ABm` is within 0.08 of `Bm`.
12. **Full accumulation interferes.** `ABf` is at least 1.5 times `Af` on `familiar`.
13. **Gating helps.** Using `Bm` only at size bound 7 is at least as good on `b` as always using it.
14. **Unrelated experience.** `U0` and `U1` are at least 1.0 on `b`.
