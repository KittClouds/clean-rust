# Inspection and cleanup, harmonia-trio-a001

Review: by the AI that wrote it, nobody else.

## What was inspected

- `harmonia/src`, `harmonia-invents-a001/src`, `ferryman/src`, `prismatic/src` are imported, not copied and not changed. One exception: `feel` is private in harmonia-invents-a001 and was written down again.
- **Does any truth reach them?** Only through `Asking.answer`, called in one place in `question`. Every call is counted, and a unit test compares the count with the speaker's own. `told` and `count_right` belong to the judge.
- **Can an answer speak for an idea that was made from it?** No: every idea carries `since`, and `score` reads only later answers.
- **Which live tiles really work here?** Ferryman by `op_lapjv` (687 calls in a life), Prismatic by `static_greedy` (once for each question). In the way P (Prismatic without ideas) there is nothing to choose, so nobody asks, and it equals her
  organs. That row is empty by construction.
- **Were the worlds chosen to suit the friends?** They were fingerprinted before the friends were wired up, and the build checks it. But one maker chose worlds and friends, and knew the edges of Harmonia. It proves the order, not a clean head.
- Practice was on made-up toys, in 8 of the 20 worlds. Of the double harms, leaking and rolling were practised. The others: running count 79, adding up 58, checkered 20 %.

## What was found and repaired, before the judging

1. The first trio dropped "no glasses at all" from the places behind which Ferryman sorts, and was worse than a pair for plugs by lot (45 against 94 %).
2. The hearing through a muddle was fooled by recipes that show one lamp everywhere: all distances 0, all proper. Now distances must also be as frequent as between two words by lot.
3. It then preferred recipes that darken everything, because only the gain over the crumpled world counted. Now her world's own closeness ranks.
4. The ten best rules were often one rule in many orders. Equal distances are now one entry.

## Found after the judging, habits unchanged

5. The page rolled one die too many (a harm of the older package that does not exist here), so its mixed worlds differed from the library's. Found by the replay: 480 of 960 lives differed. Repaired: 0 of 960.
6. My test asked that she hears every leak through every muddle. She does not with 64 words on 15 wires. The test now holds for at most 16 words, and the limit stands in the README.
7. The first audition gave Glasswing its lessons in order and with its built-in defaults, which was unfair to it. Now mixed up, and with the settings of its own program. `receipts/audition.txt` was printed again with the judged program.

## Tried and dropped, all on toys

- Patience behind two rules instead of one: 91.0 against 91.3 %.
- An order costs as much as 8 or 24 signs instead of 16: 90.7 and 89.7 against 91.3 %.
- 3 or 5 right answers to be sure instead of 4: 91.3 and 91.6 against 91.6 %, with 4.1 and 4.9 questions instead of 4.5. Three answers must speak for her instead of two: 90.4 %.

## Checks

- 8 unit tests, 26 planted faults (`receipts/faults.json`; the first run caught 25, a wrong tick went unnoticed, and the eighth test was written for it), and the page's own rules in another language against every judged life with a tile that the page knows.
- All results are the same when run again; the build demands it.

## Open

- What Glasswing does between 256 and 512 answers is not understood.
- **She stops asking too early.** As soon as an idea is two answers ahead of who she is, she asks no more. Beside a tile that is silent when it is unsure (LATTICE_BOOK) a half-sorted order gets there quickly, then the fresh world says no,
  and the other questions stay unused. Questions by lot part ideas worse, so there she goes on asking and Ferryman finishes: 62 against 47 %. In 84 of 1,760 lives she ended that way, with an idea in hand, turned down, questions left
  and much still to win. Found after the judging by following four lives step by step. It is a habit, not a slip in the code. Changing it now would be tuning on the judged lives, so it stays and is the first thing for a successor.
- Three plugs-and-rule worlds were never practised; "checkered" is weak and the cause is not known.
- Nearly right ideas can win with four answers.
- About half of the planted faults are noticed only by a short practice run whose result is sealed. Such a run says that something changed, not what is right.
- The code is not independent of `harmonia-friends-a001`; the second judging confirms the figures, not the design.
- No search of the literature was made.
