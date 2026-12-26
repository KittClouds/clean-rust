# act-law-a004

`act-law-a003` made **faster under noise of other kinds** than the one it was built on. The answers are as often right as
before. a001 describes the laws, the gate and the screening; a002 the search for two laws at once; a003 the steps that make
it safe under noise. All stay sealed beside this one, in `../act_law`, `../act_law-a002` and `../act_law-a003`.

Status `proposed` / `HOLD`. Written and checked by one AI; no human review.

```powershell
powershell -ExecutionPolicy Bypass -File .\build-act-law.ps1
```

```odin
r := al.discover(c, &l)        // as before
r = al.refine_pairs(c, &l)     // refit one at a time, then the pair search
changed := al.refit_pairs(c)   // only the pair search
```

## What is new

a003 stops when what is left looks like noise. It judged that by the one kind of noise it knew: leftovers may not be larger
in one place than in another, and if most observations are exact, nothing is excused. Other noise breaks both rules, so
a003 kept searching after it had the answer. Now what is left is noise if

1. **it has no shape.** At each value of `x0`, `x1` and the context, the best constant and the best multiple of `x0 x1` are
   taken off the leftovers. That is a hidden law only if the saving is large and *even*: its square is at least 8 times the
   sum of the squared savings. Luck rarely gives more than 6; an edge one step off typically 11 to 14. The test does not
   ask how strong the noise is, or where.
2. **it falls on both sides.** Two laws stored as one can leave only 1s from rounding, all on one side.
3. **no region hides a law**, as in a003.

The search also tries the cheap completion of a first law before the expensive search for a second.
The steps are in `src/pair_refit.odin`. Learning one law at a time is a002's file and nudging a003's, byte for byte.

## What was measured

"Exact" means equal to the hidden function on all 16,384 inputs. These seeds were first run after the source was fixed
(`7bb06ad9…`, SHA-256 of `src/*.odin` in name order). Seconds are processor time per case.

| Two drawn laws, 40 each | One at a time | a003 | **a004** | Time a003 | Time a004 |
|---|---|---|---|---|---|
| `TINY`: ±1 | 27 | 38 | 38 | 0.5 s | 0.5 s |
| `RARE`: ±50 on 10 %, the rest exact | 32 | 39 | 39 | 3.4 s | 0.4 s |
| `BURST`: ±25 in 4 of 16 contexts, else ±1 | 28 | 38 | 38 | 3.9 s | 0.6 s |
| `OFTEN`: ±50 on 30 %, the rest exact | 29 | 36 | 35 | 3.9 s | 0.6 s |
| `GROWS`: from 0 in the middle to ±8 at the ends | 20 | 34 | 34 | 2.3 s | 1.1 s |
| `BELL`: bell-shaped, deviation 3.5 | 16 | 30 | 30 | 2.1 s | 0.8 s |
| `WIDE`: ±8, all alike | 8 | 16 | 16 | 1.0 s | 1.1 s |
| `ONE_SIDE`: ±2, and +50 on 20 %, never −50 | 4 | 7 | 7 | 0.7 s | 0.8 s |
| **Together, 320** | 164 | 238 | 237 | 2.2 s | **0.7 s** |
| Three drawn laws, 20 of each kind, 160 | 48 | 101 | 101 | 3.8 s | **1.7 s** |
| a003's own noise: two laws, 50 | 23 | 41 | 41 | 0.8 s | 0.8 s |
| a003's own noise: three laws, 30 | 6 | 20 | 20 | 1.9 s | 2.0 s |

Right answers made wrong, of these 560: two by a003, two by a004. Nothing but noise, 40 of each kind: no law kept in 320
cases by either.

On cases seen before: a003's 450 noisy ones give 378 exact instead of 375, none made wrong. Without noise nothing changed:
199 + 199 of 400 with two laws, 189 + 195 of 400 with three. All of it is in `receipts/attacks.txt`.

## Limits

- **Faster, not more accurate.** On an earlier block of 160 triples a version close to this one had 85 right and a003 89.
  Stopping sooner can cost a right answer now and then.
- **`WIDE` and `ONE_SIDE` mostly stay wrong**, in both versions. In 15 of the 24 misses of `WIDE` and 23 of the 33 of
  `ONE_SIDE` with two laws, the wrong answer fits as well as the truth or better. No method that judges by the size of
  what is left can tell them apart. Noise that only ever adds shifts the answer itself.
- **a003's clean record does not hold on more data.** It made none of 620 wrong; here both versions make a few wrong.
- Noise that depends on its neighbours or on the size of the answer was not tried. Nor were four or more hidden laws,
  or data that was not drawn by this program.
- Three laws still take up to 9 s in single cases.
- What a003 lists still holds: weak laws stay hidden, and the slanted ramp is patched, not understood.

## Budget

The receipt has the figures for the steps the a001 specification asks for, and for the attacks and planted faults, which do
not fit into it. The Odin compiler uses more than 512 MiB.
