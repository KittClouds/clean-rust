# Pass marks

Written on 2026-12-26 before any code of this package existed. No gate was given by the owner, so these are the builder's own.
If one is missed it stays here as missed, or its change is noted at the end with the reason.

Two libraries. `stab/`: exact stabilizer states of up to 1,024 qubits. `src/`: the rotated surface code with d x d data qubits
(d odd, 3 to 17) and its healers. "Union" is the union-find healer, "match" the healer that finds a lightest repair.

| Gate | Passes when |
| --- | --- |
| SY-G0 | receipts are 64 bytes; no heap use in 10,000 warm rounds; no leaks |
| SY-G1 | on 300 random circuits of 1 to 6 qubits, every measurement and every stabilizer of the engine agrees with an exact state vector in whole numbers |
| SY-G2 | at 1,024 qubits: a random Clifford circuit followed by its inverse gives back the zero state exactly; a GHZ state agrees in all 1,024 outcomes; a state teleported 511 times arrives unharmed for all six axis states |
| SY-G3 | for every d: d*d - 1 independent commuting checks, logical X and Z commute with them and not with each other, and the shortest undetected error has length d |
| SY-G4 | every error of up to (d-1)/2 flips is healed by both healers: exhaustive for d = 3, 5, 7. No repair ever leaves a check violated |
| SY-G5 | flips only, perfect checks: at 8 % a bigger sheet does better for both healers (5, 9, 13); at 12 % a bigger sheet does worse for both. Published crossing points: about 10.3 % (match) and 9.9 % (union) |
| SY-G6 | flips and misread checks at the same rate, d rounds: at 2 % bigger is better, at 4 % bigger is worse (5, 7, 9). Published: about 2.9 % and 2.6 % |
| SY-G7 | lost cells whose places are known: at 40 % bigger is better, at 60 % worse. Published: 50 %. Any lost square smaller than d x d in both directions is healed, at every place, for d = 5, 7, 9 |
| SY-G8 | on the full engine: a logical qubit in a sheet of d = 13 is teleported to another sheet while 3 % of all cells are hit by X, Y or Z. It arrives more often than a bare qubit, for all six axis states. A loop of any size around particles reads whether their number is odd |
| SY-G9 | sealed file: one flipped bit refused with exit code 4, sweep of all bytes with none missed; two runs byte-identical |
| SY-G10 | whispering: X, Y and Z equally likely, 15 % of cells hit in all. A cell that one healer flips counts as lost for the other. This must fail less often than two healers that do not talk, for d = 9 and 13 and both healers |

A checker in Python with its own engine recomputes the sampled shots, and finds lightest repairs by another method.

## Changes

- SY-G6, after the first run: at 2 % the union healer gave 229, 231 and 173 failures of 6,000 for d = 5, 7 and 9, so the mark was
  missed by two cases. That is within chance (about 21 either way). The 2 % trials now have 30,000 shots with new seeds. The mark itself is unchanged.
- SY-G1 failed at first because of an error in the comparison vector (a missing bracket), not in the engine.
- SY-G8 also compares every hop on the engine with a count of the errors alone.
