# angelia-a001: inspection and cleanup

Review: the author's own (AI). No human and no second agent has looked. Checker and library have the same author.

## Inspected before building

- A search of `Orraea-Odin` found no tile for either trick. `epr` has entanglement swapping; `synodia` teleports, but only as one of its
  tests and without T turns.
- `epr/src/octava.odin` holds the same numbers, for 4 qubits. Six are needed here, so the arithmetic is written again, shorter. `epr` was not changed.
- The pass marks were written before any code: `GATES.md`, with its changes.

## Found and repaired

- AN-G8 failed in the first run and the mark was wrong, not the library. See `GATES.md`.
- Page and library disagreed in 256 of 1,032 values: the table in the gates counted the colours from another direction. The table was corrected.
- Planted faults, first round: 38 of 43 caught. Three did not compile and were planted again.
  - Nothing tested CZ on its own. `cz_is_a_turned_cx` now does.
  - `teleport_score` let the friend guess missing bits of the note. That can never matter, since each bit is a fair coin. The option is gone; the
    checker still tries every guess.

## Attempts to break it

- The checker uses density matrices, never reads a note, and counts modulo a prime. It recomputes every value written by the gates.
- The page's rule is compared for every colour, damage, note and thief, with all ways its coins can fall.
- Planted faults: `trials/mutants.py` and the receipt.
- Every byte of the sealed file changed in turn, and every shorter length: none missed.

## Unresolved

- The limits in `README.md`.
- The page's own coins are drawn by the browser; only their chances were checked.

Removed: the guessing option, trial output, copies for planted faults.
