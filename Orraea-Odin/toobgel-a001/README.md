# Perfect ToobGel (toobgel-a001)

A child of Tubulina and Perfect Cell, built from their mathematics and not from their code. Tubulina gave the tube: thirteen strands, a seam of three, a law that
runs backwards. Perfect Cell gave the life: goo that goes where it is needed, tubes that harden with use and go when nobody uses them. ToobGel is one body in
which both happen at the same time.

Whole numbers only. Mathematics on a sheet: no claim about biology, consciousness or quantum hardware. Status: **proposed / HOLD**, built and reviewed by one AI
(Claude Code, Opus 5.6), nobody has verified it independently.

**Play with it:** [demo/toobgel.html](demo/toobgel.html)

## The idea

A tube is a line wound up into a helix. Number its places so that a step up is +13 and a step to the side is +3, and the seam is no special case any more: one
line of 4,095 places, the same law at every one. What the tube can do depends only on the kind of number:

| Numbers | What it becomes | What follows by itself |
|---|---|---|
| Bits | the wall, which remembers and mixes | a shadow of 12 bytes that knows who was hit, and when |
| Whole numbers modulo 2^61 - 1 | the wave, a quantum walk round the tube | half steps are turns of the bits, so it stays exact for ever |
| Amounts | the goo: 13 crumbs close a tube | nothing is ever made or lost |
| Waiting times | the scent: the call that comes first shows the way | tubes are quicker than goo, so ways grow together into trunks |

### The shadow

Put a number b of the field with 4,096 elements into the wall. That gives two numbers of 12 bits, and they follow the wall through time without looking at it.
b has order 4,095, the step has order 4,097, and 4,095 x 4,097 = 2^24 - 1 without a common factor. So **every one of the 16,777,215 possible differences between
wall and shadow belongs to exactly one place at exactly one of 4,097 moments.** Not one is left over, not one is double. Its direction says when, its size says
where, and both are read from a table. (All of them were gone through, in the unit tests.)

Four such shadows (12 bytes) heal two hits as well, and notice more. For hits at one moment all sets of up to five were gone through: none is invisible. So one or
two are always healed rightly, three are always noticed (`oracles/no_mistakes.py`).

### The body

Every habit is between neighbours only. A word that finds no tube wishes for one; the wish runs ahead along the scent. Where goo is missing, hunger is heard and gets
fainter with every step, and **goo flows towards the louder side**. Hunger also decides about luxury: only where it is heard do idle tubes melt, do ways rather
share a trunk, do scars wait, and are very long ways not begun. The words are written in the wall of one big tube, and its shadow heals them at every tick.

## Beside the parents

| | Tubulina a001 | v2 | ToobGel |
|---|---:|---:|---:|
| Places in the wall | 832 | 832 | 4,095, with two halves each |
| Find and undo a hit without a copy | no | 2 bytes for every tick, up to 256 ticks | 12 bytes in all, up to 4,096 ticks |
| Two hits at the same tick | no | refused | healed, 1,000 of 1,000 |
| May the notes themselves be hit | - | no | yes, one of the four at a time |
| Exact steps of the quantum walk | 61 | 123 or 124 | no end; 100,000 there and back for all 8 seams |
| Heal a hurt wave | no | no | 2,000 of 2,000 (one amplitude changed to anything) |
| Doors told apart, and a lost phase | 2 | 4 | 4 |
| Three copies that lose 15 % of their bits: errors when none appear by themselves, and when 5 % do | 6.1 %, 6.8 % | 0.3 %, 14.6 % | 0.3 %, 6.8 %: it works out which way of reading is best |
| Weak condensate, pump 4 | 21.1 % | 57.6 % | 57.3 %, and no energy goes missing |
| State at the seam | one ring | 13 places, any bonds | any odd ring, tried up to 4,095 |
| Traffic | waits and gets stuck | 646 ticks waiting for 32,000 | two crowds of 4,095 pass through each other, nobody waits |
| Carries, grows, melts, heals as one body | - | - | yes, below |

**Where a parent is better:** v2 spreads a hit faster (377 of 832 places after 16 ticks; here 169 of 8,190 halves, because a law that is a pure sum mixes more
slowly). The parents' walk can be read in percent; here only values such as nothing, all, a half and equal can be read. One tick costs 94 ns for 8,190 halves,
33 ns for the parent's 832.

## A life

Eight stations on a sheet of 24 x 24 want to talk for 2,048 ticks. A word counts when it arrives right and in time. 40 lives in each of nine worlds, new dice,
plan and predictions written before. In percent:

| World | ToobGel | plain tubes | no pull of hunger | no scent | no melting | no shadow | everything for nothing |
|---|---:|---:|---:|---:|---:|---:|---:|
| Calm | 99.9 | 100.0 | 99.9 | 100.0 | 99.9 | 99.9 | 100.0 |
| Storms in the same places | 99.3 | 33.4 | 58.8 | 99.1 | 99.7 | 99.3 | 100.0 |
| Holes open and close | 99.6 | 84.7 | 99.7 | 85.0 | 99.7 | 99.6 | 99.8 |
| Friends change, little goo | 95.5 | 0.6 | 56.2 | 23.8 | 18.4 | 95.5 | 100.0 |
| Words get hurt | 99.9 | 99.9 | 100.0 | 100.0 | 100.0 | 73.9 | 100.0 |
| Famine | 56.4 | 0.1 | 4.6 | 3.7 | 19.1 | 56.4 | 100.0 |
| Everybody at once | 92.4 | 92.7 | 92.4 | 93.6 | 92.5 | 92.4 | 93.1 |
| Long silence, then talk | 90.6 | 2.1 | 15.2 | 35.7 | 78.3 | 90.6 | 100.0 |
| All of it at once | 79.3 | 0.1 | 5.4 | 8.8 | 21.5 | 75.4 | 99.9 |
| **mean** | **90.3** | **46.0** | **59.1** | **61.1** | **69.9** | **87.0** | **99.2** |

What each organ is worth, in points over all worlds: hunger's pull 31, scent 29, melting 20, sharing 14, wishes that run ahead 4, shadow 3 (26 where words get hurt),
feeding through tubes 1.3, scars that wait 1.0, patience 0.7, more than one lane 0.6, **scars nothing at all**. All tables: `receipts/tables.txt`.

No crumb was lost or made in any of the 4,680 lives in which tubes cost something. With the shadow no word arrived changed; without it 3,839 did.

## Limits worth knowing

- **Famine stays hard.** 56 %. There is goo for 44 tubes, and in the calm ToobGel uses about 60 for the same four pairs. Nobody knows here how much of it could be done at all.
- **Where nothing is scarce, thrift gains nothing.** In the calm and in the rush plain tubes are as good, or better by a hair.
- **Scars did not pay.** They are here because the parents have them. New goo is there within a few ticks, so a thicker wall saves nothing.
- "Plain tubes" is my own picture of straight tubes that stay. It is not a program of the parents, which have no sheet.
- The shadow heals two hits. For hits at *different* moments (up to 64 ticks back) that was drawn by lot, not gone through: 1,000 of 1,000 healed, and 3,000 sets of
  three to five refused. One set of four at one moment was healed as well, probably because two of them hit the same place. An enemy who knows the eyes can build a set that fools it.
- A wave with mirrors in it has no shadow: the shadow needs the same law everywhere.
- A word may arrive twice when it is asked for again while it is still under way.

## Use

```odin
import tg "../toobgel-a001/src"

s := tg.shadow_of(&wall)                      // once
tg.tick(&wall); tg.shadow_tick(&s)            // 94 ns and 7 ns
found := tg.heal(&wall, &s)                   // .WELL .ONE .TWO .THE_SHADOW .LOST, with place and time

tg.start(&sheet, tg.BEST, stations, 8)        // the body
tg.say(&sheet, 0, 3, 0xBEEF, 1)
tg.step(&sheet)                               // sheet.arrived[:sheet.n_arrived]
```

`build-toobgel-a001.ps1` builds, tests, lives all judged lives again and seals. `-VerifyManifest` only compares the files.

`src/` wall, shadow, wave, models, goo. `cli/` worlds, judging, instruments. `tests/`, `trials/` planted faults, `oracles/` checks that do not use the library,
`receipts/` raw results, the first judging too. [PLAN.md](PLAN.md), [INSPECTION-AND-CLEANUP.md](INSPECTION-AND-CLEANUP.md).
