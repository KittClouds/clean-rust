# Inspection and cleanup: blastema-a001

One author, an AI, inspected its own work.

## Inspected

- Nemesis' sources, reused unchanged for the language, the random numbers, the census and the target tiles. A unit test holds one program to the same score here and in Nemesis' own arena.
- What a cell can see. `tissue_step` gets the genome, its own state and the inputs of the lanes. Key, mask and habitat go only to judges, to the told tiles and to the cheat, which are named as such.
- The parts: training, choice, final, homes, the cheat's lessons and the look inside have seeds of their own. The final habitats share no noise level and no pace with the training ones.

## Found and repaired

1. **Shared lives.** `mix(h, w)` starts with `h ^ w`, so small seeds beside small counters gave the same lives: the choice lives contained all the training lives, and climbers with different seeds were the same climbers. It showed because two seeds gave equal results to the last digit. Seeds now go into the upper half. All earlier figures were thrown away.
2. **Unfair rivals.** The first stem cell led by one point over Nemesis' all-rounder of four steps. A single program of twelve steps took most of that lead, so all contenders now have the same room, the same climb and the same number of tries.
3. **A weak climber.** The first climb differed more between seeds than between contenders. The climbers now drop hopeless tries early, share the best find and can change a whole patch of the table. Each contender had three climbs and then two more from its best.
4. **Names before measurement.** The page called the programs patient and quick before anyone had measured that. `senses.csv` now shows it: 4.2 against 1.7 ticks to find a moved key.
5. **A moment for a habit.** The page showed only the program that is on now, which changes up to 19 times in 100 ticks. It now also gives the share of time.
6. The look inside used the same random draws for both games at 25% noise. Each game has its own now.
7. One planted fault went unseen in the first full build: a judge that leaves out 32 of the lives. The Python replay had looked at the first 32 lives only. It now takes lives from all over and refuses a life without any right answer.
8. The first prototypes (a pool of specialists, a second arena, a table for each program) were removed.

## Tried against the result

- Without either feeling, with forgetting, with three and four programs, with all programs at work at once, with half the work on a tick, with a cheat that knows the world.
- The page's cell, a third implementation, against the sealed lives.
- Climbing again with the same seed gives the same genome, tried for two of the sixty climbs.

## Open

- The lead of the stem cell over a single program that feels, 0.06 points, is within the luck of the climbs. They count as level.
- "Lies and change are mixed up" rests on the readings of taste and trust and on each program alone. Whether a third feeling helps has not been tried.
- No contender trained without lies, so the behaviour at 0% is also a matter of training, not only of feeling. The two causes have not been separated.
- `play_crowd` uses the stem cell's programs, which grew up sharing their lanes. Programs grown for a crowd might do better.
- The cheat chooses among a list of 40 programs, so it is not an upper limit.
