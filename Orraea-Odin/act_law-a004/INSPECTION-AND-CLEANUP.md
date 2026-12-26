# Inspection and cleanup, act-law-a004

One AI (Claude, Opus 5.6 in Claude Code) built and reviewed this. No human and no second reviewer.

## Inspected first

- a003 unchanged, on eight kinds of noise it had never met. It was about as accurate as on its own noise and kept no law
  from noise alone, but searched for 3 to 14 s where the answer was already there. So the fault was in when it stops.
- With the true laws in place, its clump test took the noise for a hidden law in 100 of 100 cases of `BURST`, 37 of `GROWS`
  and 35 of `BELL`. Its rule "over half exact, so nothing is excused" did the same in every case of `RARE` and `OFTEN`.

## Found and repaired

1. The clump test asked where leftovers are large. Noise may be stronger in some places. The new test asks whether the
   leftovers at one value have a shape.
2. The first version of that test ("a shape takes a third off") was fooled by few points: 70 of 100 cases of `TINY`. The
   bar now in use was read off 400 cases of each kind with the truth in place and with one edge a step off.
3. Without the "over half exact" rule one noise-free triple was lost, 194 instead of 195. Two laws were stored as one and
   left 1s from rounding, all on one side. Leftovers on one side only no longer count as noise. The case is back.
4. **A version was fixed and measured, and it had lost triples**: 85 of 160 against a003's 89. The quick completion of a
   first law now runs before the search for a second. Its answer raised the bar for that search, which then gave up. The
   search no longer hears of it. That explains one of the five lost cases. Three were settled although a better answer
   existed, and one hangs on the path of the search in a way not worked out. The source was fixed again
   (`7bb06ad9`) and both versions measured on seeds 861 to 865, which nothing had seen.
5. My first test of the new rule failed three times through its own data: "noise" that alternated with `x0`, a shape on
   half a line, and a repeated sign pattern. In two runs of planted faults the clean control failed for that reason; those
   runs prove nothing and were repeated.
6. The trial program measured elapsed time while many ran at once. It now measures processor time of its own thread, for
   both versions.

7. The first sealing build (a001) passed every check, but another program held the machine at 80 to 100 %: no quiet timing,
   and 512 CPU s for the asked part. The new gate also put 32 records into the snapshot, which made the damage sweep longer
   for nothing. They are kept out now, and the build was repeated as a002.

## Tried and not kept

- A margin for replacing an answer that also weighs how even the gain is. Over 4,500 cases no such rule separated repairs
  from breaks better than a003's margin does.
- The luck rule for regions as well as lines: false alarms 11 to 9 of 100, no test needed it.

- Searching on although three laws have settled: 89 instead of 88 of 140 exact for 60 % more time. a003 had 90 in twice
  the time.

## Checked

- `src/law_ecology.odin` is a002's file and `src/nudge.odin` a003's; the build compares both.
- The search receives observations only, never the kind of noise. The Python checker recomputes 32 further drawn cases, four
  of each kind, and checks that the noise is what its name says.
- The bar of the new gate (18 of 32) was set before it was first run. It gave 20.
- a003 was measured on the same fresh cases with its own search files and this package's case generator.

## Not settled

- Stopping on a wrong answer that looks finished. It happened in 11 of 80 triples looked at one by one; a003 found the
  right answer in 3 of these.
- The shares and bars (a 128th, eight) were chosen on these kinds of noise. All noise here is independent from one
  observation to the next.
- What a001 to a003 list as not settled about the holdout half, the screening claims and the build budget still holds.
