# mimesis-a001: pass marks

Request: owner, 2026-12-26: "how would you make a tile that replicate other tiles but never being any of them", then "Bring it to life" for the design
described in that conversation. There was no other specification; the marks are the builder's own. They were written after pilots with seeds 77 to 82 and
before any run with the final seed.

A *box* has wires in, wires out and a button that wakes the tile up as new. A *poke* is one input. Mimesis sees nothing else. What it keeps is a *mask*: a
copy that says for every wire out whether it is *sure*, *guesses* or *gives up*. A mask's *face* is one number for everything it is sure of.

| Gate | Passes when |
| --- | --- |
| MI-G0 | no heap use while meeting five tiles; no leaks |
| MI-G1 | 38 boxes with tiles of this house, 5 plain ones: on at most 65,536 fresh pokes (all inputs, if there are at most 16 wires in and no memory) no sure wire is ever wrong. A table it is sure of is followed beside the tile through every state both can reach |
| MI-G2 | the seven tiles that were built a second time in another way get the same face as the first; eight learners with other dice arrive at the same face for every box, except the one tile whose table it calls a guess |
| MI-G3 | 200 random tiles of each of seven sorts. No wire is sure and wrong. At least 98 % are learned whole, of number laws 75 %. No wire of a scrambler is sure |
| MI-G4 | a tile that lies on one input in 2^k: it is never fooled up to k = 7, and is fooled at least nine times in ten at k = 16. The second half is not a success; it shows what "sure" cannot mean. It is never sure of a wire on which it saw a mistake |
| MI-G5 | a child that shares at least 12 of 16 formulas with a tile it knows is learned with a third fewer pokes; masks of strangers cost at most 5 % more. Of relatives at least 98 % are recognised, of strangers at most 2 % taken for one, by formulas and by the laws of the answers |
| MI-G6 | among the tiles of the house at least one relation is left after leaving out everything in which six plain things (wires passed on, copies, neighbours added, a counter) are as close |
| MI-G8 | sealed file: one flipped bit refused with exit code 4, sweep of all bytes with none missed; two runs byte-identical |

A checker in Python makes the masks again without a single poke, from its own versions of the tiles and from the seeds of the random ones, and compares them bit
for bit. The page has a learner of its own, which must arrive at the same faces.

## What the pilots changed

- The bit counter's top wire is lit for one input of 65,536: all lit. It was sure of that wire, and wrong. The doubter now also pokes with everything dark, all
  lit or nearly all lit, and the wire became a guess.
- The microtubule tip that shows its length was sure with about 400 states and wrong; it has 956. Half of the walks now start deep inside, and a
  table is only sure if it passed a check that would find any tile with one state more.
- The listener made with two clocks counted for ever, so it had no smallest table. Its clocks now stop at 5.
- One number tile in 200 was sure on five wires and wrong. With at most 14 wires in and no memory every input is now tried.
- MI-G5 first asked for half the pokes; a parent saves about 45 %.
- "Eight copies of a byte" looked like a close relative of the healing sheet. That is why plain things are the yardstick in MI-G6.
- With seed 79 a number tile got two faces: the same answers, but the laws worded differently. The face of a number tile now comes from all its answers.
- The checker found that a loop in the dice asked for its length again at every pass, so the random tiles were not drawn as described. Repaired in the
  library and in the drawing.
- The checker also found that a formula with several wires sometimes lost its longest term again while it was drawn, so that fewer wires mattered than announced.
