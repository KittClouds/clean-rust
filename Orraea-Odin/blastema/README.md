# Blastema

A stem cell Nemesis. A blastema is the lump of unspecialised cells from which a salamander grows a new leg.

[Nemesis](../nemesis) tries every short program and keeps the best one. This package asks whether a cell that carries two programs, feels its surroundings and switches on the one that fits can do better than any single program.

Open [demo/blastema.html](demo/blastema.html) to watch one hunt.

## The game

One of sixteen lanes holds a hidden key. On every tick each lane sees a small number, and some of what it sees is a lie. The cell answers with a lane. The key moves from time to time, and every 256 to 768 ticks the whole world changes: how much it lies, how fast the key moves, and whether the key is a hidden pattern or a flashing target. The cell is told none of this.

It has two feelings, common to all lanes:

- **Taste**: how much all lanes see together. It rises when a hidden pattern is noisy.
- **Trust**: how much of its last answer the world bears out on the next tick.

A table of 8 by 8 feelings says which program is on.

## Did it work?

All contenders had the same training lives and the same number of tries, and carry at most twelve steps of program. The figures are from 4,096 lives in 64 worlds that none of them had met, played once.

| Contender | Right answers | Steps run on a tick |
| --- | --- | --- |
| Nemesis's best all-rounder, four steps | 84.87% | 4 |
| One longer program | 85.52% | 11 |
| One program that can read the feelings | 86.21% | 11 |
| **Stem cell, two programs** | **86.27%** | 5.2 |
| Cheat that is told which world it is in | 86.94% | |

- The stem cell beats the best single program of its size by 0.75 points, and Nemesis's all-rounder by 1.40.
- It is level with a single program that can feel. The difference of 0.06 points is smaller than the difference between two climbs of the same contender. **At equal size, the feelings bring the gain and the switching does not.**
- Switching pays when work counts. With at most six steps on a tick, a stem cell with two programs gets 86.33% and a single program that can feel gets 85.64%.
- It needs both feelings. With taste alone it gets 85.59%, with trust alone 85.49%, about as much as with none.
- It must not start again from nothing. A cell that forgets its lanes on every switch gets 85.66%.
- Three or four programs are no better than two: 86.18% and 86.02%.

The whole gain comes from hidden patterns, 1.9 points over the program of the same size. With flashing targets the stem cell is 0.3 points behind, and it is ahead in only 28 of the 64 worlds.

It is not a cell that settles into a trade. In a noisy world it changes programs up to 19 times in 100 ticks.

## It mixes up lies and change

The owner saw on the page that the cell runs its patient program when the key moves often and its quick one when the key moves seldom, which is the wrong way round. That is so. With a hidden pattern and 25% lies:

| Key moves every | Taste | Trust | Quick program on | Patient alone | Quick alone | Stem cell |
| --- | --- | --- | --- | --- | --- | --- |
| 10 ticks | 24.2 | 3.0 | 32% | 57.5% | 77.9% | 70.8% |
| 50 ticks | 24.2 | 3.8 | 72% | 90.9% | 91.2% | 94.1% |
| 200 ticks | 24.2 | 3.9 | 79% | 97.7% | 93.9% | 97.4% |

The quick program finds a moved key in 1.7 ticks, the patient one in 4.2.

Taste hears lies only: it stays the same however fast the key moves. Trust falls for both reasons, and the cell reads low trust as lies. Nothing tells it that the rule itself has moved.

With no lies at all and a key that moves every 10 ticks, the quick program is never on. The cell gets 90.0% where its own quick program gets 100%. Here trust does fall, from 7.9 to 6.4, and the cell has nothing to do about it: a clean hidden pattern tastes exactly like a flashing target, and there the patient program is mostly right. All other contenders also get 90.0%. None ever trained in a world without lies.

So one feeling for lies and one for change should help. This package shows that the cell lacks the second. It does not show that adding it pays.

## Limits

- The contenders were climbed, not searched to the end. The stem cell's results differ by 0.4 points between climbs, those of the single program that feels by 0.1. Better ones may exist of any kind.
- The errors in `versus.csv` cover the luck of the lives, not the luck of the climbs.
- The tiles Nemesis was made for (QST-V2 and others) are in `final.csv` for scale. They were told which of the two games is on, but were not tuned for these lives.
- Only small games on a computer. One author, an AI, checked its own work.

## Files

- `src/world.odin`: the lives. `src/stem.odin`: the cell, once plainly and once for 32 lives at a time.
- `cli/`: the climb, the judge, the look inside, and the hunt through all 1,631,929 different machines for Nemesis's all-rounder.
- `genomes/`: the champions as plain numbers. `receipts/`: every climb and every result.
- `oracles/`: a replay in Python and one of the page. `trials/`: planted faults.

`build-blastema.ps1` builds and checks everything. `build-blastema.ps1 -VerifyManifest` only compares the files.
