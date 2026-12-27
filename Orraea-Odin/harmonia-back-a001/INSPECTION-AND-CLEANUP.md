# Inspection and clean-up

Built, tested and reviewed by one AI (Claude Code, Opus 5.6). No human and no second model has checked it.

## What was looked at
- The sources of `harmonia-why-a001` (all of it), `harmonia-sure-a001`, `harmonia-trio-a001`, `harmonia-invents-a001` where they are called, and the judged lives of `harmonia-why-a001`, to find where the losses come from.
- The path of every claim. *Her own idea is kept*: `live` keeps `own` and `guest` apart, `hear` is called for both with the same answer, `every_answer_is_heard_by_both` compares all answers. *She goes back*: `the_way_back`, two worlds, 1,000 of 1,024 right, and lost without it.
  *No hidden truth*: `live` gets the world, a fresh stretch, a spare neighbour and `ask`. The truth of a moment reaches her only through `ask`, and the tests count the calls at the far end.
- All ways of living get the same world, the same stretches and the same dice in each life. SURE_16 and WHY are the sealed packages themselves.

## Defects found and repaired
1. **Both lines drew on the same paper.** A line holds buffers on the heap, and a plain copy shared them. They are drawn anew before every use, so no result was wrong, but it was safe by luck only. Now each has its own (`copy_line`, `copy_mind`, `forget_all`).
2. **Things of an earlier life lay on the table** in the practice and judging program. Not seen to matter, but not excluded either. Now everything is cleared before a life; the results are the same with 5 and with 8 threads.
3. **The first duel made her worse** (78.3 -> 76.4 in practice). It compared the two leading ideas, and both change after nearly every answer, so the comparison began at nothing again and again. Now the lines are compared, by what they foresaw at the time.
4. **A dial with the name of an older dial.** `AHEAD` and `WORTH` exist in older packages too, so two practice variants changed those as well. Their results were thrown away; the dials here are called `BACK_...` now. The default build was never touched by it.
5. **She gave up while Ferryman was still getting better.** Now an idea that sounds right is a reason to go on.
6. "I changed nothing" was reported as "my own idea" when her first idea led. Now it is called herself.
7. Page: two functions had the same name and nothing ran. Found by opening it.
8. **Tests that did not notice enough.** The first round caught 32 of 36 planted faults. Four small stages were built in which the missing four matter (the one for Snapshot only at the second attempt: the first was not held against the fault itself). `src` and `cli` are as they were judged. One of them is worth telling: without the look at the beat of the fresh world she would
   mend a healthy one and halve it (1,024 -> 512 right).

## Kept out or thrown away
Refusing names after failed tests, other weights for names and answers, other values for the end of asking and for a guest's first questions: no gain in practice. The dials stay in the source with the values that were judged.

## Checks
16 unit tests, 36 planted faults in copies (`receipts/faults.json`), all judged lives lived again byte for byte, the page's rules against the library in four ways of living (`oracles/page_replay.js`), the page opened and looked at in a wide and a narrow window.

## What stays open
- The two failed predictions (README, limits). Nothing was changed after the judging.
- **Careful rules may be too careful.** A tie goes to her own idea, and names must promise more than she understands anyway. In 440 practice lives with real tiles each decided one life, on the test stages one and two more, and in all five the other way would have been better
  (for example 197 against 806 right). Five lives found by looking for them prove nothing yet, and nothing is changed after the judging. The rule that Snapshot must be able to pay cost something on the stages as well: with 6 questions, 197 right words were given away. The next version should try all three with new dice.
- One further run of 440 lives (dice 95,200,000), started before the freeze only to try out `oracles/tables.py`. Nothing was changed because of it.
- `race.odin` is a copy of the private file in `harmonia-why-a001`, because sealed packages are not edited. Only its first comment differs.
- Practice used the real tiles. Only the lives of the judging are new.
- Without Tick-Tock's permission Snapshot is not considered in a world with a beat, as before.
- At most three stand beside each other: she herself, Tick-Tock's line and Snapshot's names. What happens with more friends is not known.
