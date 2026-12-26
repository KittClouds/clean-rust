# Inspection and cleanup: theseus-a002

AI-only inspection by Claude Code (Opus 5.6), 2026-12-25. Proposed evidence, HOLD.

## What was inspected

- The donor theseus-a001: README, INSPECTION, `sheaf`, `harm`, `study`, the build script. It is sealed and was not changed. The
  vote shapes, the random numbers and the shape of the build script were taken over; everything else is new.
- Every line where the machine could learn what is true. `history` (the perfect line) is used by the judge, and by failures: a
  liar has to know the truth to say its opposite. `update` never reads it. `reached` is used by the judge and by liars only.
- The path of each claimed cheat removed: wires (`ask`), dead cells (`speed` 0), the spoiled start (`make_machine`), meteors
  (`meteor`), the program as data (`tally_add` over `load_cell`), the reader (`read_all`), sleep (`speed`).
- `answer`, the text the results quote, is taken from the cells alone, and Python compares it with its own m^n.

## Defects found and repaired while building

1. **Machines with small votes got stuck with nothing failing.** The first waiting rule let cells wait for each other in a
   circle. Replaced by "one past the slowest of three middles".
2. **Wrong values with nothing failing.** Four remembered values and a counter of 16 were too few: some cells were asked for
   values nobody remembered. Now eight and 64.
3. **The first place was wired to the last**, a cheat I had not listed. Removed; the ends ask their own sheet again.
4. **Blank cells stalled everything.** Their counter reads 0, and all waited for them. Neighbours more than seven steps behind
   are no longer waited for.
5. **A minority could decide the newest value**, because slow honest cells did not know it yet and damaged ones claimed to. A
   value now needs more than half of everyone asked. I first took this for the largest gain. A controlled comparison says
   otherwise: it matters only against liars a step ahead (see `receipts/silence.txt` and the README).
6. **The commonest single step was taken as the reference**, which cells that all lie alike win. Now the densest stretch of eight.
7. **Ties counted as yes** in the side-by-side count of values. Found by a unit test and by the Python replay.
8. **Values from before the start counted as remembered.** Each value now carries a mark that it is known.
9. **Cells that slept through more than 16 steps were read as being ahead**, by the judge and possibly by neighbours. Fixed with
   the counter of 64, and the judge now expects sleepers.
10. A cell that finds nobody who knows used to guess. It now changes nothing.

11. **The first sealed attempt (a001) claimed too much.** Its README said that five machines held their answer for 4,000 moments. A
    time limit of my own had stopped them at 340. Found when the text was compared with `trials.json` before registering. The
    limit now leaves room, the program and the Python check both insist on the full time, and everything was run again (a002).
    The same comparison showed that the 16 x 16 meteor does not kill the machine when the damage is random junk.

A rule that made cells hold still when a neighbour sheet looked broken was tried and removed: it did not help.

Results measured before these repairs were thrown away and are not quoted. They were development runs with changing code.

## Removed

The prototype program, the debugging counters and three superseded versions of the waiting rule.

## Adversarial pass

- *Is the damage real?* A unit test measures the rates of struck cells, lies, dead cells and a spoiled start. The counts are in
  `trials.json`, and Python checks that no big run was spared any kind of damage.
- *Can the judge say no?* Yes: tests with a machine that does not heal and with one overwhelmed; `limits.json` holds the failures
  as well as the passes; the meteor of 16 x 16 at 2% is recorded as lost.
- *Is the replay independent?* The Python is written with lists and sorting instead of side-by-side counting, and compares every
  cell through a digest. It has the same author as the Odin, so a shared misunderstanding is possible.
- *Do the checks notice mistakes?* Of 25 planted faults 24 were caught at first. Closing the line to a ring changed nothing in a
  normal sum, because the last place sends nothing. A test now covers it.
- *Is `finished` honest?* The judge only notes when all sheets have made the last step. The machine is not told and goes on.
- *Tuned on what it is judged by?* The waiting and voting rules were improved on 2^12 with seeds 1 and 2, which the limit table also
  uses. The big sums, the long holds and the single meteors use other sums or other seeds, and were first run in full after the
  rules were final.

## Unresolved

- The healing rule itself is fixed and cannot be damaged. This is the biggest cheat left. See the README.
- No proof that it heals; only measurements, at 2% for up to 4,000 moments and roughly for the limits (two seeds, one sheet size).
- What a cell remembers gets shorter when it has to look back; the lost end is marked unknown. The effect was not measured alone.
- 16 x 16 was the largest meteor tried without other failures; the true limit there is unknown.
- Published constructions were not searched for comparison.
- Work is uncommitted, as in the sibling packages.
