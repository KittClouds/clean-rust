# harmonia-back-a001: the way back to her own idea

Harmonia sits between damaged wires and a neighbour who hears only clean words. She may ask the speaker "what did you say just then?", at most 16 times. In `harmonia-why-a001` she learned to call friends. But whoever came took her place: her own idea was
forgotten, also where it had been the better one. Now she keeps it.

**A friend is a try, not a move.** Status: **proposed / HOLD**, built and reviewed by one AI (Claude Code, Opus 5.6), nobody has verified it independently.

**Play with it:** [demo/harmonia-back.html](demo/harmonia-back.html). The first scene shows it: Tick-Tock comes and foresees nothing, her own idea foresees the next four answers, she goes back to it. 1,021 of 1,024 words right instead of 63.

## How it works

1. When Tick-Tock comes, a second line of thought begins in the world he evens out. Her own goes on. Every answer is heard by both, so nothing is asked twice.
2. A line is judged by the answers it foresaw before they were given, over the same answers for both.
3. If one is sure and the other says something else and is not two answers behind, the next question is put exactly where they differ.
4. Doubt calls a friend, but does not end the asking. She stops for lack of words only when nothing of hers sounds right any more.
5. Snapshot comes only if the names she can still afford would cover a quarter of what is said, and a name has to foresee answers too.
6. At the end the most promising is held against a fresh stretch of the world, then the next. If none agrees she is herself. A tie goes to her own idea.

No truth, no judge: all of it is seen by herself.

## What came out

1,760 new lives beside the 22 real tiles in 20 worlds, plan and predictions written before (9 of 11 held). Percent right:

| | asks on (sure) | calls friends (why) | **keeps her idea (back)** | the better of the first two in every life | without damage |
|---|---:|---:|---:|---:|---:|
| **All** | 70.5 | 73.6 | **79.2** | 79.3 | 92.7 |
| By lot, then adding up in time | 59.3 | 5.1 | **57.7** | 59.3 | 96.2 |
| By lot, then checkered | 22.2 | 82.5 | **91.1** | 83.8 | 96.2 |
| By lot, then running count | 79.4 | 77.8 | **82.9** | 83.3 | 96.3 |
| A foreign tongue | 8.2 | 52.9 | **52.9** | 52.9 | 94.2 |
| Leaking, then by lot | 18.4 | 42.7 | **38.8** | 42.8 | 96.3 |
| Questions, mean | 9.66 | 7.39 | **9.00** | | |

- The fourth column is something only the judge can do, because it knows how both lives ended. She gets there alone.
- **The way back alone is worth 2.9 points** (the same Harmonia, but her line is forgotten when Tick-Tock comes: 76.3). It made 59 lives better by ten points or more and none worse, not even by one point.
- Tick-Tock came in 226 lives. In 52 she went back to her own idea, and was right to do so in all 52.
- With 8 questions she is better (75.3) than the old one with 16 (73.6). One wrong answer in eight costs 5 points.

## Limits worth knowing

- **Two predictions failed.** Where nothing was wrong she is 1.6 points *better* than asking on, not within 1: behind broken wires Snapshot can name words that the neighbour no longer hears. And in the four worlds beyond her she is 1.3 points behind the old one, not within 1:
  behind leaking and the lot her own half-right idea is preferred to the better names now and then.
- **She asks more** than `harmonia-why-a001` (9.0 instead of 7.4). If a question costs as much as 40 words, the old one is as good, and she herself with 8 questions is better.
- That a tie goes to her own idea looks right, but in the few lives where it decided something it was wrong (INSPECTION, what stays open).
- The tiles and the kinds of worlds were known from practice, only the lives are new. So this says nothing about a sort of damage nobody thought of.
- Still lost: 13.5 points against undamaged wires, most of it in the worlds *leaking, then by lot*, *a foreign tongue*, *by lot, then rolling* and *by lot, then adding up in time*. Two tiles whose words resemble each other (TWO_STRIKES, QST_V3_LANES) and PALADIN with 256 words stay hard.
- She can be sure and wrong: in 11 of the 1,159 lives in which she was sure, less than half of what was possible came out right. All figures: `receipts/tables.txt`.

## Use

```odin
import hb "../harmonia-back-a001/src"

hb.wake_up(mind, &world, shelf, &album, &spare, seed)
r := hb.live(mind, &fresh, 1024, shelf, &album, &spare, seed, ask, {.BEAT, .PICTURES})   // r.who: .HERSELF .OWN .GUEST .NAMES
hb.wear(mind, &r, words[:], from, &spare)
hb.forget_all(mind)                                                                       // gives the memory back
```
Copy a mind only with `hb.copy_mind`: it has paper on the heap.

`build-harmonia-back-a001.ps1` builds, tests, lives all judged lives again, plants faults and seals. `-VerifyManifest` only compares the files.
`src/back.odin` is new, `src/race.odin` is taken over unchanged from `harmonia-why-a001` (private there). [PLAN.md](PLAN.md), [INSPECTION-AND-CLEANUP.md](INSPECTION-AND-CLEANUP.md).
