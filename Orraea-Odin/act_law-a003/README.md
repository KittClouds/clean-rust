# act-law-a003

`act-law-a002` made **faster and safer when the observations are noisy**. a001 describes the laws, the gate and the
screening; a002 the search for two laws at once. Both stay sealed beside this one, in `../act_law` and `../act_law-a002`.

Status `proposed` / `HOLD`. Written and checked by one AI; no human review.

```powershell
powershell -ExecutionPolicy Bypass -File .\build-act-law.ps1
```

```odin
r := al.discover(c, &l)        // as before
r = al.refine_pairs(c, &l)     // refit one at a time, then the steps below
changed := al.refit_pairs(c)   // only the steps below
```

## What is new

a002 stopped early only when nothing at all was left. With noise something always is, so it always searched to the end,
4–5 s for two laws, and sometimes swapped a right answer for one that fits a hair better. Now:

1. **Nudge** (`src/nudge.odin`). Two laws often settle a step apart from the truth, one up and one down; moving either alone
   makes things worse. All small moves of two laws together are tried. A few milliseconds.
2. **Shorten.** One law can sit there as two. Each law in turn is left out and the others refitted.
3. **Stop when what is left looks like noise.** It does if no law in any of 147 regions would take a 128th off it, and the
   large leftovers do not gather on one value of `x0`, `x1` or the context. This is asked before the search and after each
   improvement. If more than half of the observations are exact, there is no noise everywhere, and leftovers are not excused.
4. **Do not move for a trifle.** An answer is replaced only for a gain larger than the mean leftover of one observation.

Learning one law at a time is a002's file, byte for byte.

## What was measured

"Exact" means equal to the hidden function on all 16,384 inputs. Noise is ±2 on every observation and ±50 more on one in
ten. These seeds were first run after the source was fixed (`53c1bb20…`, SHA-256 of `src/*.odin` in name order).

| Fresh noisy cases | One at a time | a002 | **a003** | Time a002 | Time a003 |
|---|---|---|---|---|---|
| One drawn law, 100 | 89 | 92 | **95** | 2.3 s | 0.4 s |
| Two drawn laws, 150 | 69 | 120 | **125** | 5.1 s | 0.9 s |
| Three drawn laws, 100 | 27 | 62 | **70** | 7.2 s | 2.2 s |
| a001's own pair, 100 | 76 | 74 | **85** | 4.4 s | 0.4 s |
| **Right answers made wrong** | | **4** | **0** | | |

Times are means per case with ten running at once.

| a002's own cases | a002 | a003 |
|---|---|---|
| Noisy: one law, 60 / two laws, 60 / a001's pair, 50 | 55 / 48 / 41 | 57 / 51 / 43 |
| Right answers made wrong, of these 170 | 1 | 0 |
| No noise: two laws, 200 + 200 | 199 + 199 | 199 + 199 |
| No noise: three laws, 200 + 200 | 187 + 191 | 189 + 195 |
| Nothing but noise, 800: laws kept | 2 | 2 |

An earlier version of a003 had already been run on the noisy cases of this second table, so they are not unseen; see
`INSPECTION-AND-CLEANUP.md`.

## Limits

- **Some truths cannot be read from the data.** A neighbour of the truth can fit as well or better by chance, often one
  that differs by one unit at one input. 15 of 100 of a001's pair stay wrong this way, by 0.01 on average over all inputs.
- **Weak laws stay hidden.** A law worth 2 to 4 under this noise does not pass the gate.
- **"None made wrong" is a count, not a guarantee**: none in 620 cases. In exploration, before the last rule was fixed on
  them, the nudge broke 4 of about 1,950 right answers even above the margin.
- **Three noisy laws are still slow**: 2.2 s on average, up to 9 s. A search that finds nothing better runs to its end.
- The slanted ramp is still patched with about 5 laws, which approximate it (mean error 13.5 to 3.2) and are not its rule.
- One kind of noise was used throughout. The 128th, the five standard deviations of a clump and the margin suit it; other
  noise was not tried.
- A shorter set of laws is preferred at the price a002 set, so the leftover can grow a little when a law is dropped.
- Four or more hidden laws were not tried.

## Budget

The steps the a001 specification asks for stay within 300 CPU s and 600 s. The attacks and planted faults do not, and the
Odin compiler uses more than 512 MiB. The receipt has both sets of figures.
