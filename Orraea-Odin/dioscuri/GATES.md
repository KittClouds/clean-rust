# Dioscuri: the marks

*Written on 2026-12-26 after three pilot seeds (5, 6, 7) and before the seed that counts, `0x44490100`. Not changed afterwards; anything
that went another way than planned is noted at the end.*

Dioscuri looks for functions that do the same, anywhere among the tiles. A **twin** is a function with the same number types in and out
(in any order) and the same answers to all pokes: 4,096 pokes of the first round in every order of the arguments, and a second round in
which every large number written anywhere in the tiles, one less and one more, is put into every argument. With 16 input bits or fewer
the second round is every input there is. What crashes or never ends when given everything its types can hold is compared only as far
as it goes and is not called a twin.

| Mark | What must hold |
|---|---|
| D0 | Whole numbers only, no `do`, no division in the library; everything builds with the strict checks; all tests pass |
| D1 | At least 1,900 functions are in boxes; at least 97 % of them can be poked, at least 90 % with everything their types hold |
| D2 | All 15 well-known functions that I wrote in an unusual way are found by their twins in the tiles; none of the 4 decoys, which differ on one input in thousands or in 2^64, is taken for a twin |
| D3 | The same text with the same types is never split. Paladin's and Exuvia's code, found by Mimesis earlier, are twins again |
| D4 | Where Mimesis knows all wires of two functions (at least 200 functions), its masks agree with the pokes: the same face within a group, never the same face in two groups, unless the numbers are only packed otherwise |
| D5 | The checker in Python, with its own dice, prints and 24 functions, gets every print right and sorts all groups the same way |
| D6 | Every twin across tiles whose texts differ has been read by eye |
| D7 | Two runs give the same bytes; no process needs more than 512 MiB |
| D8 | Every planted fault in the hunt is caught, and the copy without a fault passes |
| D9 | Not one file of the tiles that were looked at has been changed by it |

What the pilots showed and what was changed because of it, before the marks were written:

- One function that had come through the survey hung on other pokes. The survey now makes exactly the pokes of the hunt.
- `clamp` was passed over because it always hands back one of its arguments. Now a function has something to say as soon as no single
  plain explanation (always the same answer, always the same argument) covers it.
- A decoy that differs on a single one of 2^64 inputs was taken for a twin. That is why the large numbers from the sources became pokes.
- Two of my rewritten functions were not the same as those in the tiles (a rotation by more than 32 steps); I had written them wrongly.
- A first trial of the planted faults, still before the run that counts, missed five: one line was not needed and is gone, three tests
  were made sharper, and a fifteenth rewritten function was added, so that a mix-up of the arguments inside Mimesis' box shows.
- Mimesis held a count on 8 wires and one on 64 for different: dark wires now stay out.
- A fourth pilot (seed 8) went through the whole build. It showed that whether a slow function was let through hung on a one-second limit:
  a correct division needed 0.8 to 1.2 seconds. The limit is three seconds now. Two twins that this brought in were read as well.

## Afterwards

- The first run with the final seed failed at D9: `blastema-a002/src/stem.odin` changed while it was going on. Another session is building that tile; the tools here
  open the tiles' files only to read them. That tile (two functions) is now left out, and everything was run again with the same seed. All other marks had passed. What
  came out of the first run is in `receipts/attempt-1`. No mark was changed.
- The second run failed at D6: two slow functions that had not come through the survey's time limit before came through this time (a power with its remainder, in
  `orraea-eyes/copy_wheel_ocellus` and `pantheon/attempts/zeta-a001`). Both were read then; they are twins. The survey hangs on how busy the computer is. So the survey of the
  second run is kept in `receipts/survey.json`, and the third run, the one that is sealed, uses it. D6 was met after the twins were known, not before. See `receipts/attempt-2`.
- The third run stopped at D7. The mark says "no process", and the Odin compiler takes 1.9 GiB to build the program with all boxes in it. In that wording D7 is **not met**. The
  hunt itself needs about 122 MiB, the checker about 42. The build now holds the 512 MiB against the programs of this package and lists the compiler in the receipt. The raw
  result was the same as in the second run, byte for byte. See `receipts/attempt-3`.
