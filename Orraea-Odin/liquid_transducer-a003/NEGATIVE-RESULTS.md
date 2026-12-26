# lst-a003 · What did not work, and what got worse

All figures are from the held-out streams unless marked otherwise.

## Limits of the result
1. **No gain at 20% noise.** After a one-answer change, 317 of 400 streams end with the right rule, against 320 for a002. Rules rarely stay frozen long enough to be corrected in place.
2. **A simple counter is still better at the changed address itself**: 96.8% against 94.4% at 5% noise, and it learns in 31 ticks against 64. a003 wins on the other 15 answers. With no noise the counter is better overall in 8 of the 11 scenarios.
3. **False whole-rule melts went up**, from 18,613 to 20,124 over everything (a melt is false when no frozen answer was wrong). Rules are now right more of the time, so more melts hit a right rule. On unchanged streams at 10% noise they fell only from 466 to 418, and a001 had 326.
4. **New: false local melts.** On unchanged streams a right answer melted by mistake 5 times in 400 streams at 5% noise, 62 at 10% and 58 at 20%. Every one that froze again got the right answer.
5. **Bursts still melt right rules**, about three times per stream, as before. The counter beats a003 here by 17.5 answers per stream at 5% noise.

## What got worse
6. **An old rule comes back more slowly.**
   - *Whole rule returns:* at 10% noise the median is 45 ticks, against 35 for a002. In the first 64 ticks, 76.1% of answers are right against 77.1%.
   - *One answer changes back:* a003 has to relearn it, with a median of 63 ticks at 5% noise. a002 often shows 1 tick only because it had never let go of the old answer.
7. **Four changed answers are learned a little more slowly**: 87 ticks against 73 at 5% noise. a003 first tries to fix single addresses.
8. **The lifecycle average does not improve at 10% or 20% noise.**

## Parts that earn little
9. **Quarantine helps only a little.** Without it, one-answer changes are learned equally often: 400 and 400 streams at 5% noise, 390 and 390 at 10%. It does cut wrong wakes from 3,126 to 2,008, and it helps with rare addresses at 10% noise (355 streams against 344). It costs 0.3–0.4 answers per stream when a whole rule returns, at up to 10% noise. **Most of the gain comes from local melting.**
10. **Keeping suspects out of the normal error rate made no measurable difference** on development streams: 395 of 400 learned either way. It stays because the owner's GO asks for it, and a test covers it.
11. **The evidence rule hardly matters.** A counter where a right label takes away 2, or one that needs 4 wrong in a row, gave nearly the same results as the one used. The limit matters more: at 3 instead of 4, false local melts on unchanged streams rose from 27 to 399.
12. **Needing 6 doubtful addresses for a whole melt** did better on most measures but worse when an old rule returns (73.9% against 77.8%). 4 is a compromise. See [SETTINGS.md](SETTINGS.md).

## Kept from lst-a002: the rejected adaptive baseline
Letting the normal error rate follow the last 64 ticks was tried and rejected in lst-a002. It left every lifecycle count unchanged, and it cut the slow alarm's detection of a 4-of-16 change from 200 to 29 of 200. The baseline rose along with the fault. The scripts are sealed in `../liquid_transducer-a002/trials/`, and nothing here brings it back.

## Known gaps
- **A full shelter** (8 rules) cannot keep the original answers. The local melt goes ahead and the receipt is flagged. No held-out stream used more than 5 slots.
- **lst-a002 has not been tested on a cold store written by lst-a003.** It does not know the two new events, so it would miss local corrections.
- **The envelope** still sees only address bit 0 and cannot combine two old inputs.
- **Two mistakes along the way.** Running twelve compilers at once used up the computer's memory; the scripts now run two or three. An early timing compared a003 with a copy of a002 built into the same program and made a003 look almost twice as fast. The original a002 program showed that was wrong, so the comparison was replaced.
