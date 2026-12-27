# harmonia-invents-a001: she makes her own pieces

[Harmonia](../harmonia/README.md) sits between damaged wires and a tile she has never met. [Her sister](../harmonia-lack-a001/README.md) put glasses together from pieces that a person had made: swap, reverse, count along.
Here nobody hands her pieces. She gets parts that mean nothing yet, makes up her own recipes from them, and the real world decides which she wears. What helped her often as a child goes into a
notebook, and later she builds on it.

She sees wires, answers and the neighbour's own voice, never the truth. Everything was set on made-up toys. Then she met 22 tiles in 29 worlds, 2,552 lives.
Standing: proposed, HOLD. Checked by the AI that wrote it, by nobody else.

**To play:** open `demo/harmonia-invents.html`. Plug the wires in wrong, and watch her invent.

## The parts

Which wire is this (`i`), which tick (`t`), how many wires (`w`), 1, 2. Plus, minus, times, divided by, left over, exclusive or. The lamp at a place now (`n`), a moment ago (`b`), or already filled in by herself
(`m`). Is a number odd (`o`). One lamp or the other (`x`), both (`&`). About 7,000 recipes of up to seven signs do something of their own.

## Results (percent of answers right)

| worlds | with her six organs only | sister's ready-made box | parts only | **parts and notebook** | harm taken away |
|---|---|---|---|---|---|
| nothing broken that she could mend | 74.0 | 73.8 | 73.8 | **73.6** | 74.0 |
| harms known from childhood | 29.1 | 73.2 | 67.8 | **71.9** | 95.1 |
| two of these at once | 12.5 | 52.6 | 38.4 | **67.2** | 95.6 |
| ten new harms | 21.5 | 27.4 | 52.6 | **51.5** | 94.8 |
| an old and a new one at once | 2.6 | 7.4 | 10.4 | **46.5** | 95.3 |
| no rule, or no way to know | 23.2 | 23.0 | 23.3 | **22.9** | 93.9 |

Both of her versions look through the same number of recipes, about 67,000 in a life.

**What she wrote** (none of it was given to her, and a person put the names to it afterwards):

| harm | her recipe | what it is |
|---|---|---|
| plugged in from the other end | `wi-1-n` | lamp[w - i - 1] |
| swapped in pairs | `1i^n` | lamp[1 xor i] |
| running count | `i1-ninx` | this lamp without the one before |
| leaking | `i1-minx` | this lamp without the one she has just cleaned |
| **leaking two wires on** | `i1-minx`, twice | exactly right: leaking twice is leaking two wires on |
| fours reversed | `1i^n`, then `2i^n` | swap neighbours, then swap pairs |
| rolling plug | `it-n` | follow the plug |
| adding up in time | `ibinx` | this lamp without itself a moment ago |
| pair sums | `1i^minx` | clean the first of each pair, then the second with it. Her maker had predicted she could not do this one |
| rolling, then leaking | `i1-minx`, then `it-n` | a page from the notebook and something new |

**The notebook** has four pages, for four of her five childhood harms. With it she solves two harms at once that she otherwise cannot: 67 against 38 %, and 47 against 10 % if one of them is new.
For a single new harm it is no help, and even costs a little (51.5 against 52.6 %): old tricks take the seats of new ideas.

## Painted glasses

A recipe can show words that nobody said. So everything is also held up to a crumpled world, where each wire comes from another time and nobody speaks. Without this question she falls from 57.9 to 45.8 % over all
worlds, and on new harms from 51.5 to 28.7 %: the painted glasses crowd out the real ones.

Then 1,024 fresh ticks decide. Where nothing is broken that she could mend this saves 10.8 points (73.6 instead of 62.9 %). Where something is, it costs 3.5, because she also turns down glasses that were right.
Of 984 pairs she wore, 837 helped by a point or more and 45 did harm.

## The wall

Some harms turn a word into another proper word of the same neighbour. Then it sounds right and is wrong. Where at most a tenth of the hurt words are proper words, she reaches **75.2 %** (5.6 % with organs only,
42.2 % with the box). Where more than half are, 47.2 %. In 124 of 1,760 harmed lives she held glasses that would have been right 85 % of the time or more, and put them down again.

## Predictions, written before

Held: 1 (known harms +42.9), 2 (two at once +28.8), 4 (notebook and single new harms), 5 (plain worlds -0.4), 6 (no rule), 7 (painted -12.1), 8 (box wins on its own ground, parts on new ground).

**Did not hold:** 3. Pair sums were meant to be too long for her and gained 42.5 points. Riffled gained 5.1 instead of less than 5.

## What she cannot do

- Anything whose recipe is longer than seven signs, or two times seven. Riffled cards 13.7 %, odd wires from the other end 0 gain, mirrored every other tick +2.5. One direction of "in steps" is short, the other is not: +13.5.
- "Every third tick turned over" was in her childhood, and she never found a cure. She measures everything against the first wire instead (`wminx`), which helps when she wears it (80 to 90 %), but she does so in 43 % of lives.
- Plugged in without any rule: nothing.
- One maker chose the harms and the parts. The harms were fingerprinted first, but the maker had both in mind. Whether the parts suit harms from somewhere else is not shown.
- The harm stays the same for the whole life, and she hunts once. A life is 3,072 ticks.
- A comparison with the literature on program search and library learning was not made.

## A mistake that was found after the judging

The shelf had lost every recipe that joins "now" with "already filled in", so for leaks she wore glasses that were one tick late. It was found by checking her recipes with a second program. It was repaired and
everything was run again with the same dice. All figures here are from after the repair. Before it: 55.9 instead of 57.9 % over all worlds, with the same predictions held (`receipts/before-the-repair/`).

## Use

```odin
shelf := invents.make_shelf(wires)                                   // once for so many wires
idea  := invents.invent(bed, shelf, &notebook, shape, &spare)        // bed.world holds 1,024 ticks
if invents.world_agrees(bed, &fresh, tick, shape, &idea, &spare) { invents.wear(&idea.glasses, x[:], tick, wires) }
```

`build-harmonia-invents-a001.ps1` repeats everything and compares it with `receipts/`. `-VerifyManifest` checks the files. All figures come from `oracles/tables.py`; see `receipts/tables.txt`.
