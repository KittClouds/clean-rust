# mimesis-a001: inspection and cleanup

Review: the author's own (AI). No human and no second agent has looked. Checker and library have the same author.

## Inspected before building

- The source of every tile that was put in a box, to find a function with bits in and bits out. Their hashes are in the receipt. None was changed.
- `proteus-a001` and `-a002`: this tile was first to be called Proteus. That name is taken by something else, blank slabs that grow into organs. Nothing shared.
- `act_law-a004`: used as it is, as the learner of number laws. It is the only tile the library itself imports.
- `ariadne`: sealed file, command line and build script were taken over from there.

## Found and repaired

- Sure and wrong in the pilots: the bit counter's top wire, the microtubule tip with its length, one number tile in 200. What changed is in `GATES.md`.
- The checker, which draws the random tiles again, disagreed about 297 of 1,000. A loop that takes its length from the dice asked for it again at every pass (this is
  how Odin reads a range), and sums of a few wires could lose their longest term. The library had learned those tiles correctly; they were not the tiles described.
- With pilot seed 79 a number tile had two faces, because laws can be worded in more than one way. The face now comes from all 16,384 answers.
- Planted faults, first round: 50 of 62 caught, one did not compile. Most of the eleven others were made good by a second check of the learner itself. Tests were
  added for a long echo, a tile that lies near its own last answer, a tile that lies a single time, a wire that is mostly lit, and masks written by hand. One
  test in the learner of adding memories did only what the walks at its end do anyway; it is gone.
- The game could prove a difference with a poke for which it has no button. It only uses its own buttons now. The sealed run was stopped for this and started again;
  library, seed and marks did not change.

## Attempts to break it

- Does the learner see anything but answers? `src` gets a `Box`: numbers of wires, two functions and a pointer it only hands back. It imports no tile that is ever in
  a box except `act_law`, whose random worlds are in two boxes; its learner is given 512 answers and not the world.
- A hint it does get: the number of wires. Boxes with 14 wires in are tried as two numbers and a context. This is said in `README.md`.
- "The letter reader needs only four of its eight states" was my first wording. It holds for the counting step that is in the box. The tile's other table, which bytes
  are allowed next, needs all eight. The claim now names the box.
- The same tile twice, in paladin and exuvia: both sources were read. The 13 constants and the loop are the same. That is a copy, not a coincidence. Two other
  functions of these tiles were not compared.
- The inspector's kinship with the sheets has a small margin: 64 wires silent, and 58 at the plainest things. What it means is certain, though: it was built to be silent there.
- Kinship by laws uses 1,024 samples. The checker works the same numbers out exactly for the largest one.
- The tables it is sure of were followed beside the tile through every state both can reach, not sampled.
- The page's learner is written separately, pokes in another order, and arrives at the same faces for all four learnable tiles.
- Planted faults: `trials/mutants.py` and the receipt. A copy without a fault goes through the same course first and must pass.
- Every byte of the sealed file changed in turn, and every shorter length: none missed.

## Unresolved

- The limits in `README.md`.
- The checker does not draw the 200 random number tiles again. The gate compares them with the tile on all 16,384 inputs.
- For the real tiles the checker has versions of its own for all but the menders, readers and a few checkers; for those it compares recorded answers.
- "Sure" is wrong for rare lies, and it was built to show how rare. It should not be read as a proof.

Removed: pilot output, pilot programs, copies for planted faults.
