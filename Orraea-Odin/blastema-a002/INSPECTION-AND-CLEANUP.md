# Inspection and cleanup: blastema-a002

One author, an AI, inspected its own work.

## Inspected

- The first Blastema's sources, from which this package grew. That package is sealed and unchanged. Nemesis' sources are used unchanged.
- What a cell can see. `tissue_step` gets the genome, its own state, the inputs of the lanes and the pace. It uses the pace only for the cheat (`TOLD`). Key, mask and habitat go only to judges, to the told tiles and to the cheat that is told the habitat.
- Where each part's lives come from. Every use has a seed of its own, and round two uses none of round one's.

## Found and repaired

1. **The worlds had a beat.** Keys moved every so many ticks exactly, here and in the first Blastema. In round one the new cell learned the beat of ten and lost on the final worlds. `receipts/beat.csv` shows it: 99.8% at pace 10, 89.1% at 9 and 90.9% at 11. Round two has irregular stays and training worlds drawn at random. Round one stays in `receipts/round-one/`.
2. **Unequal tries in round one.** `moodymoved` had eleven climbs and `moodytold` seven, `stemmoved` four, the families with an early start seven. So its lead there proves nothing. In round two every kind has six climbs from the same start in its family.
3. **The first third feeling did not pay.** It listens to the loudest stranger. The stem cell gained nothing from it in either round, the lean one 0.02 points in round one. Six kinds of signal were then compared on training lives by how much of the pace they explain, and the cell's own settled moves were chosen before any final life was played. The scratch tool for that comparison is not kept; `receipts/blind.csv` repeats the measurement for the three kinds that are in the code.
4. **Evidence outside the package.** The beat was first seen with a scratch probe. It is now the command `beat`, with a receipt that the Python replay checks in part.
5. **A fault that nobody noticed.** The first full build caught 42 of 43 planted faults. The missed one touched "start again from nothing on a switch", a leftover that no cell here uses. It was removed from the code, the genome files and the page. Two climbs grown again afterwards gave the same genomes.
6. **Slowness counted as a catch.** In the second full build the unchanged copy was "caught" as well: the Python replay had grown longer than its time limit, and a timeout counted as a mismatch. A timeout now counts as a failure of the trial, and the replay uses several processes.
7. The hunt through all of Nemesis' machines and the crowd of programs were not needed again and were removed from this copy.
8. A test held keys to a longest stay that no longer applies without a beat. Its bound was corrected, and a new test checks both kinds of stay.

## Tried against the result

- A twin with the same table and a meaningless feeling: no gain.
- Six climbs against eighteen: every climb with the feeling is ahead of every one without it, with the fake or with the stranger, on the choosing lives.
- Paces that training never had (6 and 7 ticks) and worlds with a beat: gains without a peak at one pace.
- Python plays 32 final lives of each round tick by tick with all cells, written from the rules. The page's cell, a third implementation, plays 40.
- Round one judged again with the final code gives the same tables.

## Open

- The bar was set before round two, but by someone who had seen round one's final worlds. Round two's final lives are new, their noise and paces lie inside the range of training.
- With 25% lies the quick program is on 65% of the time at pace 10 and 70% at pace 200. A perfect sense would turn that round more.
- In 25 of the 64 worlds the new cell is behind, by 1.5 points at most.
- The cheat that is told the pace wins 0.30 points more. A better feeling may exist. That a move must hold for four ticks came from a comparison of 2 to 8 ticks, and what one move counts was set by hand.
- The errors in `versus.csv` cover the luck of the lives, not the luck of the climbs.
- The first Blastema's results stand for worlds with a beat. In the irregular worlds its cell gets 88.71%, still ahead of a single program without feelings.
