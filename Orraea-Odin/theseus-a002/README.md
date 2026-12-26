# Theseus without cheats (theseus-a002)

[theseus-a001](../theseus/README.md) was a computer in which every part fails, the healing part included. But it had help: one
perfect clock, perfect wires, a program that could not be damaged, a perfect start, and me to stop it and read the answer. This
version gives all of that up.

It worked out **2^200** (61 digits) correctly while **5,251,847** cells were struck and **149,544,846** answers between cells
were lies, in a machine of 151,488 cells, with no clock, a start that was one tenth wrong, and a meteor every 50 moments.

Try it: open [demo/theseus.html](demo/theseus.html), drop meteors on it, and turn the damage up until it dies.

## What was a cheat, and what happens now

| Cheat in a001 | Now |
|---|---|
| All cells tick together | No clock. Cells wake at random, some three times as often as others |
| Wires never fail | Each question asked can come back as a lie. A waking cell asks 93, so asking many cells is no longer free |
| The program is built in | The program is data in every cell. It gets damaged and heals like everything else. Another program (times 3 instead of times 2) runs on the same machine |
| The start is perfect | One cell in ten is wrong at the start, value and program |
| I stop it after n ticks | It stops changing by itself when the sum is done, and must then keep the answer alive |
| A perfect reader | The reader asks one, nine or 99 random cells per digit over the same lying wires. The table below says how often that works |
| Failures are spread out evenly | Meteors destroy an 8 x 8 hole through every sheet at once, and some cells are dead for good |
| The two ends of the machine were wired together | They no longer are. Cells only ever ask near neighbours. (This one was not on my own list; I found it while building) |

## How it works

A number is a line of places. Each place is held by a square sheet of cells (24 x 24 here, edges joined). A cell holds its own
copy of the program (six tables of 64 bits), its last eight values, each marked if it is really known, and a step counter that
wraps at 64.

When a cell wakes it asks 31 near cells in its own sheet, 31 in the sheet before and 31 in the sheet after. It trusts nobody,
itself included:

1. **Program:** each bit by majority of its own sheet.
2. **Where are we:** the densest stretch of eight step counts in its own sheet, then the furthest step most of the group have
   reached. It does the same for the two neighbour sheets and takes the slowest. A neighbour more than seven steps behind is
   broken, not late, and is not waited for.
3. **Value:** the newest value that more than half of *everyone asked* stands behind. Those who don't know count against.
   If there is none, it takes the majority of those who know. If nobody knows, it changes nothing.
4. It runs its program on those values and moves one step on.

Then it may fail. A failed cell is right about nothing: random junk, all blank, or a liar with every bit wrong. Liars all agree
with each other, and may claim to be a step ahead or behind.

**Without failures no cell can hold a wrong value.** Every value taken is one that some cell really had, and if none is known
nothing changes. This needs that no cell sleeps through 56 steps, because the counter wraps. In the tests every cell of every
machine is looked at after every moment.

**The sum.** To multiply by 2 or 3, one token walks through the number from the lowest digit up, carrying. For 2^200, 200 tokens
wait in line. When the last one has passed, nothing changes any more.

## Results

"At 2%" means: a cell is struck with chance 2% each time its turn comes, an update goes wrong with chance 2%, each question
brings back a lie with chance 2%, and 2% of all cells never work.

### Big sums at 2%, 10% wrong at the start, a meteor every 50 moments

| Sum | Damage | Cells | Cells struck | Lies | Moments | Answer |
|---|---|---|---|---|---|---|
| 2^200 | liars | 151,488 | 5,251,847 | 149,544,846 | 1,003 | right |
| 3^120 | blank | 103,680 | 2,469,115 | 70,288,018 | 659 | right |
| 2^150 | liars a step ahead | 114,048 | 3,020,028 | 86,310,742 | 747 | right |
| 3^100 | liars a step behind | 86,400 | 1,780,266 | 50,556,435 | 557 | right |
| 2^150 | random junk | 114,048 | 3,002,644 | 85,621,968 | 741 | right |

In all five no place was ever mostly wrong at any look (every ten moments). Five more machines, one for each kind of damage,
held 2^12 = 4096 for 4,000 moments under the same treatment, 80 meteors each. Each has 10,368 cells and was struck 1.3 million times.

### What each cheat was worth

The highest rate, in steps of a quarter percent, at which the machine came through against the worst of the five kinds of
damage (2^12, then holding it for 200 moments, two seeds). Each row keeps the damage of the rows above.

| | 31 asked | 9 asked | 5 asked | 3 asked |
|---|---|---|---|---|
| Only cells fail (no clock already) | 9% | 2.25% | 1.5% | 1% |
| and wires lie | 7% | 2% | 1.25% | 0.5% |
| and cells are dead | 5.5% | 1.5% | 0.5% | 0% |
| and the start is a tenth wrong | 5.5% | 1.25% | 0.5% | 0% |
| and meteors | **2.75%** | never | 0% | 0% |

Asking many still wins, although each question can now go wrong. "Never" means that not even 0% worked: the meteors alone
killed it. Two seeds make these figures rough by about a quarter percent.

Closer to the limit, with ten fresh seeds for each kind of damage (3^12, with everything in the table above): at 2.5% and at 3%
it came through **100 of 100**, at 3.5% 25 of 50.

### Silence counts against

Rule 3 above asks for more than half of everyone asked, not of those who know. The same 150 trials without that rule:

| | with it | without it |
|---|---|---|
| Liars a step ahead, 2.5% | 10 of 10 | 5 of 10 |
| Liars a step ahead, 3% | 10 of 10 | 0 of 10 |
| All other kinds, 2.5% and 3% | 80 of 80 | 80 of 80 |
| Other liars, 3.5% | 4 of 20 | 9 of 20 |

A cell that is slow does not know the newest value yet. A liar who claims to be ahead claims to know it. If only those who know
may vote, the liars soon have the majority. Against liars who don't pretend to be ahead the rule costs a little.

### What kills it

One meteor on a machine already failing at 2%: a hole of 15 x 15 through every sheet (39% of the machine) heals. 16 x 16 (44%)
kills it for good, unless the damage is random junk: then most of a sheet goes wrong for a while and it recovers. With nothing else failing, 16 x 16 heals too; larger was not tried.

### Reading the answer

Chance that all four digits of 4096 come out right, at 2%, out of 1,000 readings:

| Cells asked per digit | Right |
|---|---|
| 1 | 645 to 757 |
| 9 | 996 to 1,000 |
| 99 | 1,000 |

For the 61 digits of 2^200, one cell per digit never worked, nine worked in 754 of 1,000 readings and 99 in all of them.

## What cannot be taken away

- **Someone has to look.** Any reader can be wrong. Asking more cells makes that rare, never impossible.
- **It will die some day.** With a finite number of cells there is always a tiny chance that too many fail at once. A larger
  sheet pushes that further off. No finite machine gets rid of it.
- **An enemy who may destroy enough wins.** The table above says how much is enough for one square hole.
- **The healing rule is a law here, not a part.** Carrying it out fails all the time. The rule itself (whom to ask, how to vote)
  is the same in every cell and is not stored anywhere it could be damaged. The sum is data; the healing is not. Storing the
  healing rule as data too, in a machine that then heals its own healing rule, is a far harder problem. This is the biggest cheat
  left.

## Limits

- Exploratory, AI-only review, nobody else has checked it.
- A failed cell costs the same however much it holds (57 bytes), and one wire carries a whole cell's worth in one question.
- Cells differ in speed by at most three times. The counter fails if a cell sleeps through 56 steps.
- Sheet edges are joined. In a flat sheet that means folding it.
- Rates were found with small sums on 24 x 24 sheets. Only 2% was run for long.
- Healing from failures is measured, not proved. The proof above covers only a machine without failures.
- The idea of computing with noisy votes on a sheet is Toom's and Gács and Reif's, and computing without a clock in noise has
  also been studied by Gács. I did not search for how this construction relates to published ones.

## Running it

`build-theseus-a002.ps1` builds, runs the tests and the study twice, replays small machines in Python and plants 25 faults (about
eight minutes). `-VerifyManifest` checks the files. The study alone: `theseus.exe outdir [full|quick|replay] [threads]`.
