# Inspection and cleanup, tubulina-v2

Done by the same AI that built the package. No human or second reviewer has looked at it.

## Inspected

- a001 with all its stated limits. Each addition answers one of them.
- Choice and judgement are kept apart: rule and traffic policy were picked on some random numbers and measured in the gates on
  others. The layouts of islands were all tried, so nothing had to be picked.
- Repair: it knows the notes and the fingerprint of the start, not where the flips are. The gates compare its answer with the
  flips afterwards.
- Every comparison with a001 calls the code of a001, or its rule on the same input.

## Found and repaired

| Defect | Repair |
|---|---|
| Looking ahead counted cells beyond the tip and below the ground as free; found by the Python check | Only existing cells count; the search was run again and picked the same policy |
| A Kinesin at the seam waited for ever when its left cell would lie below the ground | A missing dimer counts as closed; it unloads |
| Two planted faults were missed: a shorter range of the walk, and a norm check without its sqrt(2) part | Exact number of steps and a state with that part are tested now |
| A third one (no early exit for two flips at once) changes nothing, because the fingerprint refuses the same cases | Replaced by a fault that matters |
| The first version of the bit error formula had a third mode that nothing used | Removed |
| The new rule took twice as long as the old one, although it is shorter; seen in the timing of the first full build | Words are handed on instead of loaded again; now it takes half as long |
| The README of a001 explained the wrong end of the condensation by rounding | Corrected in a001 |

## Removed

Trial output. The two search programs stay, because they are the evidence for the chosen rule and policy.

## Run again

Everything, by `build-tubulina-v2.ps1`, after the last change to code or text, with a001 sealed before it.

## Open

- Two flips at the same tick could be found by trying pairs. Not built.
- The rule was judged by spread alone. Cycle lengths and other qualities were not looked at.
- The traffic policy was searched in one small family, on one kind of traffic without collapses of the tip.
- Models remain models: nothing here was compared with measurements.
