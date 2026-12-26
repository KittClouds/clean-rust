# act-law-a002

`act-law-a001` with one addition: when something is left over, it **searches for two laws at once**. Everything else is
a001, which stays sealed beside it in `../act_law` and describes the laws, the gate, the screening and their limits.

Status `proposed` / `HOLD`. Written and checked by one AI; no human review.

```powershell
powershell -ExecutionPolicy Bypass -File .\build-act-law.ps1
```

## What it does

Several laws of the kind "where this holds, add that" are added up, and only the sum is seen. a001 finds them one at a
time. The first law it finds comes out bent, because the second one acts on many of the same observations, and refitting
one at a time does not get out of that.

```odin
r := al.discover(c, &l)        // as in a001
r = al.refine_pairs(c, &l)     // refit one at a time, then two at once if something is left
changed := al.refit_pairs(c)   // only the search for two
```

1. **Look where the other law would be silent.** For each side of each threshold of `x0` and `x1`, and each half of each
   context parity, fit the best law on the observations in that part only. In the right part the first law is not bent.
2. Try the 12 firsts that leave the smallest share of their part. For each, look for a second in the same way (6 of
   them), let further laws join one at a time, and refit them all.
3. Take off laws that do not pay: each law must save more than about a 25th of what is left.
4. Keep each law of the best set in turn and search the rest again around it, while that helps.
5. The result replaces the old laws only if it leaves strictly less. Otherwise nothing changes. A residual that is already
   wrong is refused, not recomputed.

Every law kept still passes a001's gate on the held-out half.

## What was measured

"Exact" means equal to the hidden function on all 16,384 inputs, most of them never seen. *Original* cases are the ones
a001 was measured on. The source was fixed before they and the fresh ones were run (`9f145ebc…`, SHA-256 of `src/*.odin`
in name order), and was not changed afterwards.

| Drawn cases, no noise | One at a time | Two at once |
|---|---|---|
| **Two laws, original 200** | 161 | **199** |
| Two laws, fresh 200 | 149 | **199** |
| **Three laws, original 200** | 86 | **187** |
| Three laws, fresh 200 | 86 | **191** |
| One law, 200 | 200 | 200 |

No case in this table that was exact became wrong.

| With noise (±2 everywhere, ±50 on one in ten) | One at a time | Two at once |
|---|---|---|
| Two drawn laws, 60: exact | 37 | 48, **with one case made wrong** |
| One drawn law, 60: exact | 53 | 55 |
| a001's own noisy pair, 50: exact | 36 | 41 |
| Nothing but noise, 800: laws kept | 2 | 2 |

## Limits

- **It is slow.** One bent pair takes about 0.5 s on a quiet machine. On a busy one, two laws took 0.2 s on average, three
  laws 1.1 s (longest 12 s), and noisy data 4–5 s, because with noise something is always left and the search never stops
  early. One at a time takes 0.02–0.04 s.
- **With noise it can trade the truth for something that fits slightly better.** That happened once in 60 drawn pairs.
- **It explains things that are not made of such laws.** On a slanted ramp a001 kept a law in fewer than half the seeds;
  this keeps about 6 per seed. They lower the mean error over all inputs from 13.5 to 3.2, so they are a fair
  approximation, but they are not the rule behind the data.
- Three laws still fail in 13 and 9 of 200. There is no proof that a solution is found when one exists.
- Four or more hidden laws were not tried: a world here holds at most three.
- The settings (12 firsts, 6 seconds, the price of a law, when to give up) were chosen on other drawn cases, from the same
  generator. Laws of a different kind or width would give different figures.
- `refine` without pairs, and the shelter and table steps, work as in a001 and do not use the new search.

## Also changed

The one-at-a-time search is about twice as fast: observations are kept in order of each variable, and a candidate that
could not win even by removing everything it touches is skipped. Laws and residual are the same as a001's in 160 of 160
drawn cases (`trials/same_as_a001.odin`).

## Budget

The steps the a001 specification asks for stay within 300 CPU s and 600 s. The attacks and the planted faults do not, and
the Odin compiler uses more than 512 MiB. The receipt has both sets of figures.
