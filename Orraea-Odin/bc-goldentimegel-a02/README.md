# BC-GoldenTimeGel-a02, camp two: the gel that dreams

Letters run between lanterns, and golden roads grow where they run. At night some of the small gels forget everything: their picture, their past and their roads. New roads grow under the same letters. In the morning the others tell them how it was, and the cheaper body stays.

Watch it: [demo/the-gel-that-dreams.html](demo/the-gel-that-dreams.html).

Status: **proposed / HOLD**, built and reviewed by one AI. Whole numbers only. A model on a sheet, no claim about how brains sleep.

## The idea

The roads are written into the same cells as the picture, as its two lowest bits. So what the body is made of and what it remembers live in one nest of gels inside gels ([a01](../bc-goldentimegel-a01/README.md)). That makes a night possible:

1. **Dreaming.** The sleepers lose all of their memory, and their roads melt to goo. No matter is lost.
2. **Waking.** The others give them their memory back, the old roads included. Now both are known: how it was and how it is.
3. **Choosing.** If the new body is cheaper and its letters no slower, the new roads are written down. If not, the old ones are put back.

Nobody keeps a copy of the old roads. They come back only because the others remember. "The freedom to forget locally could emerge from the ability to remember collectively" was the sentence this was built from. The control shows it: when all 63 forget, nobody is ever told again (240 of 240 nights). By lot, about 42 of 63 can sleep at the same time (39 to 44); the gel tries the waking before anybody lies down.

**Homes.** The owner asked what one-byte TwinTsugis would do as homes, and what keeps them from storing old words. Each small gel has one. It knows a single word of three bits: how much road there is for every letter that comes by. A new word heard three times in a row replaces the old one, so there is no room for old words. The old words of the tissue are its roads, and the homes hand out the lottery tickets for the next dream.

## What came out

Marks were written first, after pilots with seed 1 ([PLAN.md](PLAN.md)). Then 30 fresh lives for every way of living, with the same letters. Four marks passed, one failed.

| Way of living | matter in roads | letters slower by | better / same / worse |
|---|---|---|---|
| 8 dream, by lot | -16.3 % | -0.1 % | 26 / 4 / 0 |
| 8 dream, the homes choose | -20.1 % | +0.1 % | 28 / 0 / 2 |
| 31 dream, by lot | -23.0 % | +0.1 % | 29 / 0 / 1 |
| 31 dream, every dream is kept | -24.9 % | +0.2 % | 30 / 0 / 0 |
| all forget, and nobody can tell them | -27.9 % | 0.0 % | 30 / 0 / 0 |
| **others begin to write:** 8 by lot | -24.8 % | -0.2 % | 30 / 0 / 0 |
| 8, the homes choose | -27.5 % | -0.3 % | 29 / 1 / 0 |
| 31 by lot | -29.1 % | -1.1 % | 29 / 1 / 0 |
| **a wound:** the detour stays | -5.5 % | +1.0 % | 19 / 3 / 8 |
| the old roads are put back | +1.9 % | +0.2 % | 5 / 6 / 19 |
| wound, then 31 dream | -24.1 % | +0.7 % | 29 / 1 / 0 |

Everything is compared with the same life that never dreams and was never hurt (for the middle block: where others begin to write too).

- **D1 cheaper: passed. D2 same memory, same letters, same matter: passed**, every one of 2,640 wakings but those of ALL_FORGET was whole and gave back every bit of the picture. **D3 without others nobody wakes: passed. D5 a scar can become better than what was there before: passed.**
- **D4 one byte knows who should dream: failed.** The mark was 5 points better than the lot. It was 2.7, and better in 14 lives against 12. In ten pilot lives it had looked like 16 points. That was luck.

## What this says, and what it does not

- **The forgetting helps, not the choosing.** To keep every dream is as good or a little better than to keep only the good ones. Choosing is an insurance here, and it was not needed. Roads that grow all at once find each other and are shared; roads that grew one after the other are not.
- Part of the gain is roads that nobody walked any more: 14 % of the matter in a steady life, 26 % when other pairs write. The rest is roads that became shared: about 12 % less road in use in the steady life with 31 dreamers.
- **Why did the homes help so little?** A guess, not measured: the worst roads are long detours, and seen from inside one small gel a detour looks as busy as any other road.
- A wound alone changes little. An earlier look with 120 lives on 32 x 32 (not registered, seeds not judged) said the same: a scar is a detour that stays, and melting everything was what made bodies cheaper.
- **The rule by which the gel is brought back never changes.** A dream changes *what* is brought back: from then on the others remember the new roads. So "the dream has changed the rules" is half true.
- "Same information, same letters, cheaper body" holds for the picture, bit for bit (for the past too, in the tests), and for the letters within about 1 % on average (worst single life 5 %, after a wound).

Limits: one kind of sheet (64 x 64, 8 stations, 8 pairs), 30 lives. On 128 x 128 six lives went the same way (11 to 56 % less). The world is quiet: one steady stream of letters, and nothing goes wrong while somebody sleeps. The homes' scale fits steady traffic. Dreams of the next level, where whole gels change places, are not built.

## Running it

`powershell -File build-dream.ps1` does everything again and compares the judging byte by byte. By hand: `dream sleep | wide <first life> <how many> <seed>`, `dream beds 0 <nights> <seed>`.
