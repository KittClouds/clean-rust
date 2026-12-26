# Inspection and cleanup, tubulina-a001

Done by the same AI that built the package. No human or second reviewer has looked at it.

## Inspected

- `axon_tile` (types only, read, not changed): values of the bus commands. `anamnesis_kodi`: arithmetic, chain, snapshot, build.
- Every figure of the specification: which rule and which start produce it. Rules that the text leaves open were found by
  trying the small number of natural readings, and are listed in the README.
- The way of each reported number: gates compute it, the raw file carries it, the Python check recomputes it differently
  (lattice cell by cell, walk without cancelling, determinants by elimination, motors with a dictionary).
- Whether a result was put in by hand. Three were chosen to fit and say so: the starting state of the lattice, the layout of
  26 motors, and the hopping ring with its seam state, which the specification gives.

## Found and repaired

| Defect | Repair |
|---|---|
| The 200-tick schedule asked for an island at the clamped height 63 | Only heights divisible by 8 |
| No test had two islands in reach of one step; "lowest instead of highest" went unnoticed | Test added |
| The Python check had one matrix entry with the wrong sign | Corrected, both entries of the seam are checked |
| A comment explained the seam rule of the automaton wrongly | Rewritten |
| Planted faults took minutes: each copy ran the slow sweep over all bytes | The sweep runs only when no faster check noticed the fault |
| Lookup tables could be written to | Read-only |
| The README blamed the 100 percent condensation on rounding; v2 showed that it is the 21.05 percent that is rounding | Text corrected, built again |

## Removed

Everything specific to the codes of the donor (state vectors of 7 qubits, gates, Pauli tables). Trial scripts for the open
rules were not kept; the search for the starting state was.

## Run again

Everything, by `build-tubulina.ps1`, after the last change to code or text.

## Open

- The state, the motor layout and the seam bonds are fitted or given. Nothing here shows that they are special in nature.
- The author of the specification may have had other rules in mind that give the same figures.
- Weak points that are not faults against the specification went to v2: vote, routing, range of the walk, motors at the seam,
  rounding in the condensate, defects without an undamaged copy.
