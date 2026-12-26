# Inspection and cleanup: theseus-a003

AI-only inspection by Claude Code (Opus 5.6), 2026-12-25. Proposed evidence, HOLD.

## What was inspected

- The donor theseus-a002: `cell`, `machine`, `study`, the command line, tests, replay, planted faults, build script, README. It is
  sealed and was not changed. The random numbers, the multiplying table, 31 of the 32 cells asked and the shape of the build script
  were taken over. The healing law of a002 was not ported; the new rule is shorter and works differently.
- Whether the physics knows anything it should not. `run_body` reads the cell's memory, the dice and what the wires bring.
  `history`, `reached`, `dna` and `clean` belong to the judge and to the damage; no instruction reaches them.
- Whether a broken rule is really what runs. A planted fault that always runs the right rule is caught.
- The path of every kind of damage: `strike`, `lie`, `heard`, `deliver`, `meteor`, dead cells.
- The shortcut in `shortcut.odin`, which works out directly what the healing rule comes to in a healthy cell among mostly healthy
  neighbours. It is an advantage in time only. Tests compare digests with and without it for every kind of damage, and the Python
  replay never uses it.

## Defects found and repaired while building

1. **Cells computed from before the start.** The three values from before time 0 were made up, and a cell could compute the start
   line again from them, wrongly. Machines in which nothing failed held wrong values. One of the four slots now starts empty.
2. **The judge lost count** of a sheet that moved on by more than one step between two looks. Results before this fix were thrown
   away.
3. **Cells kept what they had once heard about other places** when no majority was to be had, and computed with it. Now such a value
   becomes "not known". Doing the same with a cell's own values was tried and froze the machine, because a sheet that has only just
   agreed forgets again.
4. **Nobody suspected a cell whose rule was good but whose values were wrong.** From 2% on that kind of damage won. Now a different
   value for the same time makes a cell suspect too.
5. **The first control was not a control.** The machine without mending did as well as the real one, because the shortcut silently
   did what the real rule does, and because the command line had not even passed the other rule on. The shortcut is now refused for
   any other text, a test and the Python check insist on it, and both mistakes are among the planted faults or tests.
6. **One neighbour voted twice.** The 32nd cell to ask was one of the 31 already asked. Found by a unit test. Nine other places were
   compared; the differences were no larger than chance, so the choice of (1, 2) claims nothing.

7. **The table of single meteors could not succeed.** Its time limit ended before the answer had been held long enough, so every line
   said lost. Seen when the draft was read; the Python check now insists that such machines had the time.
8. **The README said "0 stay broken" before the study had measured it.** The machine without mending had no counterpart with it. Added.
9. **Five planted faults were first reported as missed.** The Python check had run out of time on a busy machine and that was counted as
   "missed"; time-outs are now named as such. Three unit tests were added and one tightened, so that quick checks catch these too.
10. "One hand per waking" was only an assumption at first. It is now measured what more hands do (see the README): it matters.

## Removed

Two instructions of the rule that did nothing, the prototype programs, and the JavaScript copy of the machine that a002's page had: the
page now runs the compiled source.

## Adversarial pass

- *Does the physics help?* It has no instruction to vote, copy, heal or count. A test runs another rule on it (take the largest
  number near you) that does something else entirely.
- *Is mending by others what does it?* Yes: with one word of the rule changed, so that a cell writes over itself instead of over
  its neighbour, not one broken rule comes back, and the machine dies at 1%.
- *Is the enemy a straw man?* A cancer that also spreads to other places and one that leaves values alone were tried. Both did less
  harm than the one used. A better one may exist.
- *Can the judge say no?* `limits.json` and `trials.json` hold failures as well as passes, and tests feed it a machine that does nothing
  and one that is overwhelmed.
- *Is the replay independent?* It has its own assembler and its own physics and compares every word of every cell. It has the same
  author, and it reads the same text of the rule, so it checks the physics, the damage and the judge, not whether the rule is wise.
- *Tuned on what it is judged by?* The rule was improved on 2^12 with seed 1. The limit table uses seeds 1 and 2 of the same sum. The
  fresh seeds, the big sums and the long holds were not used for tuning.

## Unresolved

- The physics is still a law: the sixteen instructions, who can reach whom, one hand per waking, honest dice. See the README.
- One hand per waking is a law of this physics that matters. With more, a greedy cancer wins. A rule that uses all its hands was not
  tried.
- In a sheet overrun by a greedy cancer the reader can still find the right digits in the one slot it reads, because a value reversed
  twice is right again. The judge looks at the newest values and calls such a machine lost.
- An instruction is never carried out wrongly half way; a waking that goes wrong ends in a wholly damaged cell.
- No proof that it heals. A bit slip was tried one bit at a time, not two at once.
- Published work was not searched.
- Work is uncommitted, as in the sibling packages.
