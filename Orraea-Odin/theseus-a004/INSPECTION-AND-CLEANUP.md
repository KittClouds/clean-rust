# Inspection and cleanup, theseus-a004

By the author (Claude Code, Opus 5.6). AI-only; no human or independent review.

## Inspected before building

The rules, physics, damage, shortcut, judge, tests and Python check of theseus-a003, by reading the source. Its weak point is in
`rules/healer.rule`: the register `sick` holds one cell, so each new cell that disagrees pushes out the one before.

## Found and repaired

1. **Lab: shifts by a register.** The first new rule kept a set of bits and shifted by the content of a register. This physics shifts by a
   fixed number only, so the rule wrote rubbish and seemed to lose with one hand. Seen because it lost without any failures too.
2. **Lab: the enemy took the rule for its own kind.** The greedy cancer knows its kind by the first word, and a rearranged healing rule began
   with the same word. The cancer did nothing and the old rule looked unbeatable. Seen because one hand and eight gave identical figures.
   All cancers here begin with an instruction the healing rule does not begin with.
3. **The first good rule acted before it was sure.** It handed its body over while still counting. Cells with a good rule but lying values
   then won at 5% with four hands. The rule now counts first. A unit test and a planted fault guard it.
4. **The shortcut ignored the number of hands**, and **spent a hand on the cell itself**, which is one of the 32 it asks. Found by running
   both ways from the same state and comparing after every single waking, for all nine kinds of damage. Both are planted faults now.
5. **Cells fell asleep before they were done.** 40,000 instructions, and then 60,000, were not enough when neighbours cannot be reached: they
   disagree on every word and are given the body every time. At most 15 cells can disagree with a majority, on 40 words, at about 200
   instructions each: 120,000, and 40,000 for the votes. The limit is 200,000.
6. **"Clean" was not exact.** A cell counted as damaged after a single good word had been written into it, until the next look. Harmless for the outcome,
   but the count of broken rules could be too high. It is exact now and tested in different orders of arrival.
7. **Endless loops ate the time.** Broken cells often run round in circles for all 200,000 instructions. A cell that is back in the same state
   with nothing changed since is now taken to the end at once. Digests before and after are the same; two planted faults and a test
   cover loops that still count or still write.
8. **Bred for the wrong thing.** The first breeding rewarded damaged cells at a rate where no cancer could win and produced cancers that
   did more harm there and won less. They say nothing about the worst case. The breeding was repeated where winning is possible. One of the first
   kind is kept as `scribbler.rule`.
9. The bred cancer was better than all of mine. The tables that had been drafted with the greedy and the quiet one were thrown away and run
   again with it.
10. A bred file lost a line it jumps to when it was tidied. The assembler refused it.
11. **I had called it better with every number of hands.** That came from trials of 40 moments against a weaker cancer. Runs of 3,000 moments
    show that with one hand the old rule is better, and that the new one loses in the end at 2% on a larger machine (`hold`, cancer, wrong
    from moment 1,130). The planned gate "holds 4,000 moments at 2% with everything" **failed for cancer**. I did not hide it by
    lowering the rate: the trial stays in the results, the Python check expects the loss, and a trial at 1% was added, which holds.
12. **The meteor trials stopped four moments too early** for sums that end at moment 63, and showed healed machines as lost. Seen because the same damage
    was survived in the long trials.
13. **"31.5% of cells" was the end of my search, not a limit.** Nothing above was ever tried. The Python check, which asks for a failure one step
    above every limit, refused it. The search now goes to 80%.

## Tried and dropped

- A rule that never takes over another rule by itself, only by the hands of others: no better, four instructions longer.
- Mending everyone whose value belongs to another time as well: loses with one hand already.
- Cancers that reach any of the 256 cells around them, that spread to other sheets, or that copy their values too: not worse than the thrifty one.

These were lab trials with few seeds. Only what the README shows was run in the study.

## Removed

The register for one sick cell, the special case for words of other places, the dice in the healing rule (cancers still use them), the cancer of
a003 that struck once per waking, and all lab scripts.

## Checked

- 25 unit tests.
- 32 faults planted one at a time in copies, 32 caught.
- The study run twice, the 3 result files identical byte for byte; 32 of the 80 long lives run again, none different.
- Python replay of 11 small machines, every instruction carried out, and checks of the results: 1,829 checks, 0 mismatches.
- The shortcut and the instruction-by-instruction run compared after every waking for all nine kinds of damage, in the lab after the last change to it: no difference.
- The breeding of `bred.rule` repeated from its seed with the final code: same program.
- The page opened on a desktop and at phone width: no errors, nothing cut off.

## Unresolved

- **With one hand the rule is worse than that of a003.** The likely cause (the hand goes to the same unreachable cell every time) was tested only
  by leaving out dead cells or bad wires, in a lab run that is not sealed. No repair was tried.
- **AEGIS holds against these cancers where this rule does not.** Compared in the lab only, 54 trials, not sealed.
- `receipts/life.json` was run once in full; 32 of its 80 trials are repeated in each build, the 48 long ones were not.
- With sixteen hands the rule loses. The explanation in the README (watched by more cells than it can strike) is a reading of the
  table, not a proof, and the edge between eight and sixteen was not looked for.
- The breeding was short. `scribbler.rule` came from an earlier state of the breeding program and cannot be bred again exactly; `bred.rule` can.
- The comment at the top of `rules/scribbler.rule` says that it spoils more cells than any other cancer. That was so while it was bred, and is **not**
  so in the study. The file was sealed with the results and only the documents were corrected.
- Limits come from three seeds and a smaller sum (2^6) than those of a003 (2^12, two seeds), so the two tables cannot be compared
  figure by figure.
- All limits of the README. Nothing is committed.
