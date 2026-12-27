# angelia-a001: pass marks

Written before any code. Request: owner, 2026-12-26: "Teleportation and superdense coding ... the two classics themselves", first, before the
Synodia and Theseus mix. There was no specification; the marks are the builder's own.

One library, `src/`: states of up to 6 qubits in exact numbers (a + b w + c w^2 + d w^3) / sqrt(2)^k with w = e^(i pi/4).

Words: the *pair* is shared beforehand by you and a friend. The *note* is two plain bits. A *worn* pair was hit by nothing, X, Z or both, with four
whole-number weights.

| Gate | Passes when |
| --- | --- |
| AN-G0 | receipts are 64 bytes; no heap use in 10,000 warm rounds; no leaks |
| AN-G1 | teleportation: the message arrives exactly after each of the four notes, for a message fully entangled with a third qubit (which covers every message) and for 2,000 random entangled ones; each note has chance exactly 1/4 |
| AN-G2 | nothing early, nothing left: until the note comes, the friend's qubit shows nothing in any direction, whatever a third qubit entangled with the message shows; afterwards the sender's two qubits hold the note and nothing else |
| AN-G3 | superdense coding: all four messages arrive with certainty through one qubit; that qubit alone looks the same for all four. A thief who looks at it in any of 26 directions learns nothing, and the friend is then right exactly half the time |
| AN-G4 | worn pairs: for all 969 weights of sum 16, the errors of superdense coding and those of teleportation are both exactly the weights of the pair |
| AN-G5 | without an entangled pair: over all ways with 26 directions, the best teleportation is right 2/3 on average and the best coding of two bits in a qubit 1/2. A worn pair beats each of them exactly when its largest weight is above one half |
| AN-G6 | half a note: with only one of the two bits the friend reaches exactly 2/3 on average, without any 1/2 |
| AN-G7 | an operation sent ahead: a T turn done on the pair before the message exists arrives on the message, after a repair that needs no T; without the note it is right with chance exactly 1/4. And a note sent by superdense coding still teleports exactly |
| AN-G8 | two worn pairs made into one better: for pairs with three equal faults, the merged pair is above one half exactly when the two were, the same point as in AN-G5, and between one half and one it is better than they were |
| AN-G9 | sealed file: one flipped bit refused with exit code 4, sweep of all bytes with none missed; two runs byte-identical |

A checker in Python recomputes the values by another method: density matrices, in arithmetic modulo a prime in which w exists.

Without entanglement the limits hold for every strategy, not only the tried ones. Teleportation: for an effect E and an answer s the mean score is
(tr E + tr E s) / 6, at most tr E / 3, and the effects sum to trace 2. Coding: the four chances of a right reading sum to at most tr I = 2, of 4.

## Changes

- AN-G8 first said "this helps exactly when the weight of nothing is above one half". The first run showed four more cases, all with a weight
  below 1/4. That is right and the mark was wrong: a pair worse than pure luck is pulled up towards 1/4, which is pure luck and of no
  use. The mark now says where the point really is, and the gate checks both sides.
