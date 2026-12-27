# ariadne-a001: pass marks

Request: owner, 2026-12-26: "Bring them together", for Synodia (a sheet of cells that stores one qubit) and Theseus (a computer without any protected part).
There was no specification; the marks are the builder's own. They were written after pilots with other seeds and before any run with the final ones.

A *tile* is one of the d*d - 1 small computers between the cells. It has 128 words of memory of 16 bits, and what it does is written there. It sees
whether its own cells are odd, and the memory of the eight tiles around it. In one waking it can turn one cell and write to one neighbour. In one
*moment* every tile wakes once on average, in random order.

Four things break: *cells* (X, Y or Z), *looks* (odd read as even, or the reverse), *tiles* (the whole memory is replaced), *wires* (lies in place of what a
neighbour holds, and garbled writing). A rate is the chance at each waking. What replaces the memory: *blank* is zeros, *junk* is random, *mad*
is a program that turns a cell at every waking, *cancer* does that and also writes itself over a neighbour.

*Lost* means: after the trial the tiles finish in peace, and the stored value has changed or lights remain after 1,000 moments. No central healer is used
anywhere, there neither.

| Gate | Passes when |
| --- | --- |
| AR-G0 | no heap use in 1,000 warm moments; no leaks |
| AR-G1 | instruction by instruction, or with a shortcut for whole tiles among whole neighbours: the same worlds, bit for bit, for all four enemies |
| AR-G2 | d = 7: every single damaged cell is healed; at most one of twenty pairs of damaged cells is lost; every single tile, struck by each enemy, is whole again, and blank or junk ones cost nothing |
| AR-G3 | flips once, then peace: at 3 % d = 17 loses less than 9 and 9 less than 5; at 10 % the other way round |
| AR-G4 | all four at 0.03 % for 3,000 moments: for each enemy 9 loses less than 5; for mad and cancer 13 and 17 less than 9; for all enemies together each step in size helps; under one tile of a hundred is broken at the end |
| AR-G5 | the same at d = 9 with a part taken out. Healing only at the end, nobody mending a neighbour, or no patience: each loses at least a third. With nobody mending, nine rules of ten are gone. With rules that never break at most a tenth is lost |
| AR-G6 | size stops helping: over 300 moments at 0.1 % d = 17 loses less than half of what 9 loses, at 0.3 % more than two thirds of it |
| AR-G7 | only tiles break, d = 13: at 5 % of all wakings, and at 10 % except for cancer, under a tenth is broken at the end. A blank square of 8 by 8 tiles comes back |
| AR-G8 | sealed file: one flipped bit refused with exit code 4, sweep of all bytes with none missed; two runs byte-identical |

A checker in Python with its own assembler, its own machine and its own description of a healthy waking lives through some of the worlds from their seeds.

## What the pilots changed

- The first rule waited half as long before a step, showed a light only when seen twice, and lost more. Waiting twice the distance and showing it
  at once were best among the ten tried.
- New tiles started with distance 0, which means a light. Every new sheet was full of false lights. They now start as far. Losses at 4 % fell by half.
- AR-G2 first allowed one lost pair of a hundred. The rule loses about one of forty.
- AR-G4 first asked for 13 and 17 better than 9 with every enemy. With blank and junk 9 itself loses hardly any, so chance would decide.
- AR-G5 first asked for half; without patience about 60 % are lost, too near to half for 32 trials.
