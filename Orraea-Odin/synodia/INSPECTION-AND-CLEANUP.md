# synodia-a001: inspection and cleanup

Review: the author's own (AI). No human and no second agent has looked. Checker and library have the same author.

## Inspected before building

- A search of `Orraea-Odin` for the names of the effect: no surface code, and a stabilizer engine only up to 8 qubits
  (`orraea-eyes/quantum_mind_ocellus`). That one keeps its bits by row; nothing was taken from it.
- Pass marks were written before any code: `GATES.md`. Its last section lists what changed.

## Found and repaired

- SY-G1 failed in the first run. The fault was in the exact vector it is compared with: a missing bracket in the CZ gate.
- SY-G6 missed its mark by two cases of 6,000, within chance. It now has 30,000 tries with new seeds. Same mark.
- The teleport test drew its damage from the same numbers as the outcomes of its measurements. They are separate now.
- 13 of 3,000 protected qubits were lost in a longer trial, where about 8 were expected. Every hop is now compared with a count of
  the errors alone, made without the engine. All 1,200 agree, so it was luck.

- The first round of planted faults never ended: some make the matcher or the union healer loop for ever. Each program now has a time
  limit, and running past it counts as noticed.
- The second round caught 43 of 47. What the other four showed:
  - No test had two rows of the engine 16 to 31 places apart act on each other. `signs_of_long_products` now does.
  - Damage to the file's digest itself was only seen by the sweep. `sealed_file` now tests it.
  - Nothing showed that the judge can say "a particle is left". `the_judge_can_refuse` now does.
  - One fault only made the union healer slower and never wrong. It is no fault and was taken off the list.
- The page said "leave by the right edge", which reads like a direction. It now names the edges.

## Attempts to break it

- The matching was compared with every possible repair of a 3 x 3 sheet through time, with and without lost cells, and with the
  checker's own search on larger ones. The checker proved each kept healing with up to 12 particles to be lightest.
- The 20,000 tries at d = 5 were repeated in Python, one by one, for all seven rates.
- The rule inside the page gives the same repairs as the library.
- Planted faults: see `trials/mutants.py` and the receipt.
- Every byte of the sealed file changed in turn, and every shorter length: none missed.

## Unresolved

- The limits in `README.md`, above all: no noise in the circuits that read the checks.
- Trials larger than d = 5 are checked by their first 40 healings and by the count's order, not one by one.
- The published values were not looked up again.

Removed: the program for the separate error count, trial output, copies for planted faults.
