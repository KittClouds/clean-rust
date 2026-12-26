# Inspection and cleanup, act-law-a003

One AI (Claude, Opus 5.6 in Claude Code) built and reviewed this. No human and no second reviewer.

## Inspected first

- a002's sources and its two open items: seconds per noisy case, and a right answer made wrong.
- 48 newly drawn noisy pairs, starting from the truth: it is at rest in 47. So most misses are the search's, not the data's.
- In about half of them the answer was already right before a002 spent 4 to 5 s searching.

## Found and repaired

1. The first stopping rule looked only at regions. It stopped with one law stored as two, and with damage confined to one or
   two columns. Shortening and the clump test were added. Over 60 drawn pairs and 60 triples the clump test gave 2 more exact in each.
2. The nudge moved only pairs, so a law alone stayed a step off.
3. **A version was fixed and measured, and it was not safe**: it made 4 of 50 of a001's noisy pair and 6 of 400 fresh drawn cases wrong.
   Over 3,200 further cases, total gains of 5 or less broke 96 right answers and repaired 33; larger gains broke 4 and
   repaired hundreds. A replacement must now gain more than one observation's mean leftover. The source was fixed again and
   measured on seeds 821 to 824, which nothing had seen. a002's noisy cases had been seen once by the earlier version.
4. A results file from a stopped run was briefly read as the current one. The figures here are from the current source.
5. A test demanded that an answer be replaced for a gain of 1, which is what item 3 forbids. It now tests both sides.

## Checked

- `src/law_ecology.odin` is a002's file; the build compares them.
- The search receives observations only. Hidden laws are compared afterwards, by the program and by the Python checker,
  which recomputes 32 drawn cases of the gate, 12 of them noisy, with its own evaluator.
- The bar for the noisy gate (8 of 12) was set before it was first run. It gave 9.
- 82 planted faults, 21 of them new. The first run missed five: the order of the starts, clumps in the context, both uses
  of shortening, and the gate after a nudge had no test that needed them. Tests were added and all five are caught. Taking
  shortening after the search out over 50 noisy triples left 30 exact instead of 37.

## Removed

- The trial comparing the one-at-a-time search with a001: that file did not change.
- A switch used to compare versions with and without the clump test, and scratch programs.

## Not settled

- 75 of 450 fresh noisy cases are not exact. How many of them no method could get from this data was not worked out.
- Only one kind of noise. Three noisy laws take seconds.
- What a001 and a002 list as not settled about the holdout half, the screening claims and the build budget still holds.
