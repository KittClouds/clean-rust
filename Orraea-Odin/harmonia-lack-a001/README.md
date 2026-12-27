# harmonia-lack-a001: when nothing she can be is enough

[Harmonia](../harmonia/README.md) sits beside a tile she has never met and becomes one of six things it is missing. Here she learns to say: *something is wrong here, and nothing I can be
helps.* Then she may put together glasses from small pieces, and real, fresh ticks decide whether she wears them.

She sees wires, answers and the neighbour's own voice, never the truth. Everything was set on made-up toys. Then she met 15 tiles of the house in 21 worlds, 2,456 lives, once.
Standing: proposed, HOLD. Checked by the AI that wrote it, by nobody else.

## What she can tell from outside

**How often her neighbour is right**, without knowing a single answer. In calm, rain, heavy rain and three voices she is within 2 points of the truth, in gusts and with broken wires within 9.

**That something is missing.** She dreams of plain trouble as strong as the real one. If her neighbour understands far less than in all nine dreams, plain trouble is not the reason.

| | says "something is missing" |
|---|---|
| plain worlds without gusts (nothing is missing) | 4.0 % |
| gusts (nothing is missing) | 34 % |
| nobody speaks, or a new word every tick | 0 % (she says "I cannot tell") |
| a foreign tongue | 99 % |
| wires swapped, reversed, leaking, riffled or counting along, neighbour mostly wrong, **words not proper any more** | **81 %** |
| the same, but a tenth to six tenths of the words are again proper words | 13 % |
| the same, but at least six in ten words are **again proper words** | **0 %** |

That last line is the wall: if a wrong word is a proper word, it sounds right. Listening cannot find it. The wall was counted after the judgement, to explain a failed prediction.
Riffled wires she had never met before. Where they make no proper words she noticed every time.

## What she can build

Glasses of one or two pieces: swap wires, read from the other end, turn over by rhythm or by place, hold back, take the wire before away, count along.

| world | as she is | with her invention |
|---|---|---|
| wires swapped in pairs | 34.6 % | **60.5 %** |
| wires reversed | 34.6 % | **55.3 %** |
| wires leak | 14.5 % | **57.1 %** |
| running count (held back, a piece undoes it) | 17.2 % | **58.2 %** |
| riffled (held back, no piece undoes it) | 11.5 % | 11.1 % |
| every third tick turned over | 74.2 % | 70.8 % |
| half the wires late | 59.0 % | 59.0 % |

The pieces that undo swapped, reversed, rhythmic and leaking wires are in her box by design. What she does alone is notice, choose and check.
392 inventions were worn: 275 made things better by a point or more, 60 worse, 29 of these at the two lane tiles. For them any order of the wires is proper, so she cannot know which one is right.

## Dreams propose, reality decides

- **A cure she was talked into** was right 95 % of the time in its own dream, and 55 % in the calm world, where doing nothing gives 97 %. Fresh ticks allowed it in 0.9 % of all lives.
- **Every guess worn at once** pulls the plain worlds from 74.0 down to 63.9 %. Worn only when fresh ticks agree: 74.3 %.
- **Fresh ticks can be fooled by a slow clock.** On toys she built glasses that held all wires back: her neighbour understood beautifully, and too late. The check now counts in the world's time.
  False inventions in calm toy worlds went from 13 to 1 of 72.
- **The verdict is a voice, not a guard.** Fresh ticks alone protect as well (74.3 against 74.2 %), and asking for the verdict too costs help where help is needed (56.5 against 49.2 %).

## Two organs at once

Gains 1.2 points in turned rain and 4.1 with turned wires and three voices, and it does harm in swapped and reversed worlds (34.6 to about 24 %): something half right can also sound better. Not a success.

## Predictions

Held: 4 (wall never noticed), 5 (foreign tongue 99 %, 8 % inventions), 6 (two organs add little), 8 (riffled, running count, rolling plug), 9 (talked-into cure), 10 (no cost in plain worlds).

**Did not hold:** 1, turned wires: she thinks 96 %, it is 64 % (the wall again). 2, false alarms 8.3 % instead of 5 %, because of gusts. 3, noticed 59 % instead of 75 %, late wires 61 % instead of less than half.
7, inventions gain 21 points instead of 25.

## Limits

- "Something is missing" does not mean "I can fix it": a foreign tongue sounds the same as a riffled plug until she has tried.
- A gust hits all wires at once. Her dreams do not know that, so gusts look like a missing organ.
- With a rolling plug she hears nobody speak at all.
- The box of pieces was written by hand. Finding new *pieces* is not shown. One life, one unchanging damage, damage and pieces made by the same author.
- About 460 guesses a life, each rehearsed on 512 ticks. The judge's 3,072 ticks are far longer than her listening needs, but shorter ones were not tried.

## Use

```odin
f := lack.look(&heard, &spare, bed, seed)            // f.verdict, f.understood (of 1024, squared)
_, guess := lack.invent(&heard, f.shape, &spare, bed)
if lack.fresh_ticks_agree(&fresh, tick, f.shape, &guess, &spare, bed) { ... } // wear it
```

`build-lack.ps1` repeats everything (about five minutes) and compares it with `receipts/`. `-VerifyManifest` checks the files. All figures come from `oracles/tables.py`; see `receipts/tables.txt`.
