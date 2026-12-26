# TUBULINA v2

Repairs and improvements for `tubulina` a001, found while building it. a001 stays as specified and is imported, not copied;
the build first checks that its files are the sealed ones.

Classical whole-number computation and models of published formulas. No claim about consciousness, biology or quantum
hardware. Status: **proposed / HOLD**, written and reviewed by one AI, nobody has verified it independently.

## What is better

| Weak point in a001 | v2 | a001 | v2 result |
|---|---|---|---|
| Finding a defect needs an undamaged copy | 2 bytes of notes per tick; run back, find, undo, run forward | not possible | 3,328 of 3,328 single flips; 500 of 500 runs with 2 to 16 flips |
| The local rule spreads defects slowly | `up ~ dn ~ (lt & rt)`, best of all 65,536 rules | 237 dimers after 16 ticks | 377 of 832 |
| Motors wait and block each other | Dyneins may change lanes, both kinds look ahead | 18,450 ticks waiting, 15 of 32,000 stuck | 646 waiting, none stuck |
| Motors ignore the shift at the seam | A sidestep across the seam moves 3 dimers | no | yes |
| Routing cannot tell a quarter turn from a lost phase | A second readout, a quarter turn later | 2 synapses | 4 synapses, and every lost phase is recognised |
| The walk ends after 61 steps | Norm in 128 bits, comparisons in 256 | 61 | 123 or 124, depending on the seam |
| The vote ignores that decay only clears bits | One set bit in any copy counts | 83.1 percent of values | 98.9 percent, 99.8 with a fourth ring |
| Rounding hides the weak condensation | The same rule with 20 binary places | 21.05 percent at pump 4 | 57.56 percent |
| The zero mode is given for one set of bonds | Built for any bonds, without a division | 1 ring | 1,000 of 1,000 random rings |
| Islands every 8 dimers | The best of all 15,504 layouts with five islands | mean tip 14.2 in storms of 1 to 50 ticks | 18.2, with all five near the tip |

Row 3 compares both rules on the new geometry. The figures of a001 for spread and recall come from the same new random
numbers as those of v2, so they differ a little from its own README.

## Use

```odin
import tb  "../tubulina/src"
import tb2 "../tubulina-v2/src"

notes := tb2.log_init(&lattice)
for _ in 0..<100 { _ = tb2.log_step(&notes, &lattice) }     // up to 256 ticks
receipt := tb2.op_repair(&ch, &notes, &lattice)             // OK_RESCUED when something was undone

receipt = tb2.op_traffic(&ch, &track, tb2.POLICY_BEST)
receipt = tb2.op_long_walk(&ch, &ring, 1, 120)
receipt = tb2.op_route(&ch, 3)                              // synapse at 40
```

`.\build-tubulina-v2.ps1` does everything, `-VerifyManifest` only compares files. The program goes to
`C:/orraea-odin-target/tubulina-v2/tubulina-v2.exe` and has the modes of a001.

## Limits worth knowing

- **Repair handles one flip per tick**, 16 in all. Two or three at the same tick were refused in 2,000 of 2,000 tries, never
  repaired wrongly. The notes themselves must be intact, and the notes are for the new rule only.
- **"Best rule" means best at spreading**, as a mean over ticks 8 to 24 on random states. Eight rules are equally good within
  the noise; this is the shortest. For another aim another rule may win. Complete mixing would be 416 dimers.
- **Most of the gain in traffic comes from letting Dyneins sidestep.** Looking two cells ahead adds little: 646 instead of 828
  ticks of waiting. Total travel time falls by only 0.9 percent, because motors rarely wait at all.
- **"Any copy" is only right when bits do not appear by themselves.** From 2 percent of false bits on, the vote is better
  (loss 15 percent, three copies). The table is in the raw output.
- **The 100 percent condensation at strong pumping remains.** It comes from the rule, which hands over everything once the
  lowest mode holds 1,024.
- **The zero mode hangs on the seam phase.** With exactly a quarter turn it exists for every choice of bonds; with any other
  phase that was tried it is gone.
- **The best islands are best for this storm test**: a tip at 42 and every storm length from 1 to 50 equally likely.
- **Speed of the new rule**: about half the time per tick of the old one on a quiet machine, see `receipts/FINAL-TIMING.json`.
- The walk stays exact but costs the same per step; the limit is again the size of the numbers.
- The Python check drives 150 of the 1,000 tracks again, and one of the repairs. The searches in `trials/` are not part of the
  build; the gates measure their winners on new random numbers.

## Files

`src/` the additions, `cli/` gates and timing, `tests/` unit tests and planted faults, `oracles/` the Python check, `trials/`
the searches for rule and traffic, `receipts/` results of the final run and the failed attempt, `INSPECTION-AND-CLEANUP.md`.
