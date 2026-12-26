# TUBULINA a001

A microtubule as a data structure: 13 protofilaments of 64 dimers in 13 words, with a seam that shifts by 3. On it run a
reversible cellular automaton, growth and collapse of the tip, motors that carry cargo, and an exactly simulated quantum
walk around the ring. Five published ideas about microtubules are included as whole-number models.

This is classical whole-number computation. It says what the formulas do, not what cells do. It makes no claim about
consciousness, about Orch-OR, or about quantum hardware. Status: **proposed / HOLD**, written and reviewed by one AI, nobody
has verified it independently.

## Use

```odin
import tb "../tubulina/src"

ch := tb.chain_init()
lattice: tb.Lattice                                  // [13]u64
_ = tb.op_lattice(&ch, &lattice, 64)                 // -64 runs it back

tip := tb.tip_init()
command := tb.axon_event_to_tubulin_cmd(.GRAFT, .TRUE)
receipt := tb.op_instability(&ch, &tip, command)     // 64 bytes, chained to the receipt before

track, _ := tb.track_init(48)
_ = tb.motor_add(&track, .KINESIN, 6, 0)             // false when the cell is taken
_ = tb.op_motors(&ch, &track, 100)

ring := tb.ring_even(6)
_ = tb.op_waveguide(&ch, &ring, 1, 16)               // seam phase 1, 16 steps
```

Always look at the status. A refused call leaves its state unchanged, except that a refused walk keeps its last safe step.

```powershell
.\build-tubulina.ps1                    # everything
.\build-tubulina.ps1 -VerifyManifest    # compare the files with the manifest
```

The program goes to `C:/orraea-odin-target/tubulina/tubulina.exe`: no argument runs the gates, `--timing` measures,
`--byte-flip` must end with exit code 4, `--tamper-sweep` changes every byte of the snapshot. `--out DIR` sets the folder.

## What the gates show

| Gate | Result |
|---|---|
| TB-G1 | 13 steps raise z by 3, without seam by 0; 64 ticks back restore every dimer; 315 of 832 after 16 ticks; cones 5 to 7 and 99 to 123 |
| TB-G2 | after a 20-tick storm 16 with islands, 2 without; 17 against 24 growth ticks back to 50; hunger ends at 2, then 63 again |
| TB-G3 | 26 motors: 16 delivered, 10 detached, none stranded, 23 sidesteps; no collision, also on 300 random tracks |
| TB-G4 | exponent 15 and coefficient 100 after 16 steps, exact way back; step 62 refused; nothing leaves the cavity; cargo at 15, 31, 48 |
| TB-G5 | 24 separate dimers; vote beats the single copy; kink moves 40 dimers; condensation 21.05, 80.53, 98.68, 100, 100 percent |
| TB-G6 | one mode with rate 16, fifteen with 0; seam state gives 0 on all 13 sites; determinants 0, 4097, 128 |

TB-G0 (hygiene, memory, equal runs) and TB-G7 (refusals, Python check, damage, timing, manifest) are in
`TUBULINA-A001-RECEIPT.json`, with all counts.

## How the specification was read

It gives results without some of the rules behind them. These readings reproduce every figure:

- **Starting state of the lattice.** 315, 109, 123 and 99 depend on it, and none is given. `trials/find_state` searched for one
  that shows all of them. It is not typical: of 1,000 random states none reached 315 (mean 232, highest 313).
- **Fresh cones of 5 to 7** hold for dimers that the first half-step reads. For the other half they are always 3.
- **Layout of the 26 motors.** Picked from a small family of regular layouts because it leads to the stated outcome.
- **17 against 24 ticks** are growth ticks. One more goes by first, because new credit only caps a shrinking tip.
- **74.04 percent** is the share *outside* the cavity region when there are no walls. 25.96 percent stay inside.
- **Exponent limit 61** means below 61. That makes step 62 the first one refused.
- **Condensate.** All modes start at 16; the lowest loses an eighth per tick, the others a quarter.
- **Bus commands.** FENCE acts like QUIESCE, WAKE like DATA; evidence that is UNKNOWN or FALSE does nothing.

## Limits worth knowing

- **Finding a defect is easy here.** The automaton is reversible, so two different states never become equal. "13 of 13
  detected" follows from that, but it needs an undamaged copy to compare with.
- **The routing cannot tell a lost phase from a quarter turn.** Seam phase 1 and full decoherence both give 2/4 and 2/4 and
  both end at 48.
- **The low end of the condensation is rounding.** With pump 4 no energy is ever passed on, and 21.05 percent comes from the
  slower loss alone. With 20 binary places the same rule gives 57.56 percent (v2). The 100 percent are not rounding: once
  the lowest mode holds 1,024 the rule takes everything from the others.
- **Two different measures for light.** 88.28 percent is an overlap; 0 percent for GHZ is its coherence. Measured as an
  overlap too, GHZ keeps 50 percent after a hit. The warm-bath rate 1/2^18 is taken over, not derived.
- **The kink is a moving border**, one dimer wide by construction. No wave equation is solved.
- **The zero mode needs a seam phase of exactly a quarter turn.** The bonds 2 and 1 are chosen, not measured.
- **The vote is not the best readout.** Decay only clears bits here, so a set bit in any copy is proof. See v2.
- Motors ignore the shift of 3 at the seam. They move in a fixed order, not at random.
- Snapshots show damage, not forgery: the digest has no key. "No divide" is checked in the source, not in the machine code.

## Files

`src/` library, `cold/` snapshot format, `cli/` gates, starting points and timing, `tests/` unit tests and planted faults,
`oracles/` the Python check, `trials/` the search for the starting state (not part of the build), `receipts/` results of the
final run and the failed attempts, `INSPECTION-AND-CLEANUP.md` what was inspected and repaired. Exact arithmetic, chain and
snapshot code started as a copy of ANAMNESIS-KODI a001; nothing is imported.
