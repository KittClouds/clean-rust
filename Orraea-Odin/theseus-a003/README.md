# Theseus heals its own healer (theseus-a003)

[theseus-a002](../theseus-a002/README.md) was a computer without a clock in which cells, wires, program and start could all fail. One
big cheat was left: the healing rule itself was a law of its world. No cell could ever forget how to heal.

Here the healing rule is **data**. Every cell carries it in its own memory, as 95 small instructions. It breaks like everything
else, and a cell with a broken rule really runs the broken rule, whatever that does.

It worked out **2^200** (61 digits) correctly while **3,623,598** cells were struck by a cancer: a working program that writes itself
over its neighbours. 1.67 million wakings, mostly of cells with damaged bodies, were carried out instruction by instruction.

Try it: open [demo/theseus.html](demo/theseus.html). Untick "Cells mend each other" and watch it die.

## The main finding

**A cell cannot repair the rule it repairs with. Somebody else has to do it.**

The rule lets each cell do two things: hold a vote on every word of its own body, and write its whole body over *one neighbour* that
disagrees. The second is what counts. With one word of the rule changed, so that a cell writes over itself instead of over the
neighbour, and one cell in ten blank at the start and nothing else failing:

| | Cells blanked | Still broken 60 moments after the sum was done |
|---|---|---|
| Cells mend each other | 271 | 0 |
| Cells only mend themselves | 271 | **271** |

At 1% damage the machine without mending is lost, whatever the kind of damage, except the one that leaves the rule alone.

Mending each other also made the machine tougher than a002, whose rule could not be damaged at all. A cell in a002 had to wait until
most of its neighbours were healthy. Here one healthy neighbour can do it.

## The physics

This is all that is fixed ([physics.odin](src/physics.odin), 100 lines):

- A cell is 48 words of memory: 24 of instructions, 4 that list whom to ask, 8 for the table it computes with, 12 for values.
- When it wakes, its memory is carried out from word 0, up to 40,000 instructions. There are sixteen: rest, set, inc, get, put,
  byte, add, sub, and, or, xor, shr, shl, less, jz, jnz.
- It can read and write itself and cells up to eight away, in its own sheet and in the sheets of the places before and after.
- It has **one hand**: the first other cell it writes to is the only one it can write to before it sleeps again. That holds for
  cancers too.
- It gets one random number each time it wakes.

There is no instruction to vote, heal, copy, count steps or compute the sum. Put another text into the cells and they do something
else; a test does that.

## The rule

[healer.rule](rules/healer.rule) is the whole of it. A waking cell

1. asks 32 near cells for each of its 48 words, and takes the word that more than half of them agree on. If there is none it keeps
   its own, or, for something another place holds, notes that it does not know;
2. remembers one cell that disagreed: about the rule, or about a value for the same time;
3. computes one step if its own value and the one from the place before are there and the place after is not too far behind.
   Values carry their time, and the last four are kept, so no clock is needed;
4. writes its whole body over the cell that disagreed.

## Results

"At 2%" means: a cell is struck with chance 2% each time its turn comes, a waking ends in damage with chance 2%, each wire between two
cells brings only lies for a whole waking with chance 2% (also what is handed over), and 2% of the cells are dead for good. In
addition one cell in ten is damaged at the start and an 8 x 8 meteor goes through everything every 50 moments.

### Big sums at 2% with everything above

| Sum | Damage | Cells | Cells struck | Moments | Answer |
|---|---|---|---|---|---|
| 2^200 | cancer | 151,488 | 3,623,598 | 759 | right |
| 3^120 | liars that all agree, rule reversed bit by bit | 103,680 | 1,733,709 | 531 | right |
| 2^150 | good rule, lying values | 114,048 | 2,079,486 | 580 | right |
| 3^100 | blank | 86,400 | 1,257,798 | 462 | right |
| 2^150 | random junk | 114,048 | 2,142,297 | 598 | right |

No place was mostly wrong at any look (every ten moments). Seven more machines, one per kind of damage, held 4096 for 4,000 moments
under the same treatment, each struck 1.3 million times.

### How much it takes

The highest rate, in steps of half a percent, at which it came through (2^12, two seeds). Each row keeps the damage of the rows above.
The last column is theseus-a002, against its own worst.

| | Junk | Blank | Liars | Good rule, lying values | Cancer | a002, worst |
|---|---|---|---|---|---|---|
| Only cells fail | 25% | 25.5% | 25.5% | 29.5% | **20.5%** | 9% |
| and wires lie | 12% | 9.5% | 10% | 7.5% | **6%** | 7% |
| and cells are dead | 8% | 6.5% | 7% | 4.5% | **4.5%** | 5.5% |
| and the start is a tenth wrong | 5.5% | 6.5% | 7% | 6.5% | **4.5%** | 5.5% |
| and meteors | 5.5% | 5% | 6.5% | 5.5% | **3.5%** | 2.75% |

Two seeds make this rough. That a row can be better than the one above it is chance. Liars who claim to be ahead or behind gave the
same figures as plain ones. a002 had no cancer to face, and its wires failed question by question, so the comparison is only a guide.

With ten fresh seeds each (3^12, all of the above): at 2%, 3%, 4% and 5% the six kinds other than cancer came through **240 of 240**.
Cancer: 10 of 10 at 2%, 9 of 10 at 3%, 0 of 10 at 4%.

### One meteor

A single square hole through every sheet, everything else failing at 2%:

| Hole | Share of the machine | |
|---|---|---|
| 12 x 12 | 25% | heals, all kinds |
| 14 x 14 | 34% | heals, except cancer |
| 16 x 16 | 44% | heals, except cancer and good rule with lying values. This killed a002 |
| 18 x 18 | **56%** | junk, blank and liars still heal |
| 20 x 20 | 69% | only junk heals |

More than half of all copies of the rule can go at once. My reading: damaged cells that do nothing useful do not defend themselves, so
the edge of the hole is mended from outside faster than it can pull healthy cells in.

### Every possible slip

Each of the 2,304 bits of the rule, the list and the table was flipped in turn, the same slip in every cell that failed, at 3% of
everything with a tenth wrong at the start and meteors. **2,304 of 2,304 healed.** No single slip makes a cancer that wins.

### Changing the law while it runs

The same rule, written in other words, is put into a share of the cells at the start. Nothing else fails.

| Share with the new wording | What the whole machine carries in the end | The sum |
|---|---|---|
| 45% and less | the old one | right |
| 50% | four places the new one, three the old one | right |
| 55% and more | the new one | right |

So the machine can be given another healing rule while it computes, and does not lose the sum. Less than half counts as an illness
and is cured.

## What cannot be taken away, and what still is a cheat

- **There is always a bottom.** Something has to carry out the instructions. Making that data too only puts another such layer
  under it. What could be done is to make the bottom know nothing about healing, and that is done here.
- **One hand matters.** If the physics gives every cell more hands, and a greedy cancer uses them while the rule goes on using one, then
  with two hands it wins at 2%, and with three at 0.5%. A rule that uses all hands was not tried.
- **The dice are honest** and an instruction is never carried out wrongly half way: a waking that goes wrong ends in a wholly damaged
  cell instead.
- Someone has to look at the answer, and any finite machine dies some day.

## Limits

- Exploratory, AI-only review, nobody else has checked it. Healing is measured, not proved.
- Only one cancer was used for the tables, the worst of three I tried. A better one may exist.
- A strike damages a whole cell. Damage to single bits was tried one bit at a time.
- Sheets of 24 x 24 with joined edges. Cells differ in speed by at most three times.
- Bodies of healthy cells are worked out by a shortcut that gives the same result as running them. Tests compare the two for every kind
  of damage, and the Python replay runs everything.
- I did not search for published work. Voting on a sheet is Toom's idea, machines that keep themselves alive in noise are Gács's, and
  programs that fight over a memory are known from Core War.

## Running it

`build-theseus-a003.ps1` builds, runs the tests and the study twice, replays small machines in Python and plants 26 faults (about half
an hour). `-VerifyManifest` checks the files. The study alone: `theseus.exe outdir [full|quick|replay] [threads] [part]`.
