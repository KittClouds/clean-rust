# lst-a001 · Liquid State Transducer (Tile 14)

A cell that learns a small rule from labelled ticks, freezes it once it is reliable, notices when it stops fitting, and remembers old rules so they can be woken when their regime returns. Integer-only Odin, 640 bytes per cell, no heap.

| Phase | What happens | Leaves when |
|---|---|---|
| `LIQUID` | learns fast; for 24 ticks after a melt, also tests every remembered rule | at most 10 errors in the last 64: `VISCOUS`. A remembered rule misses at most 3 of 24: `CRYSTAL` |
| `VISCOUS` | learns slowly | at most 6 errors in 64, not rising, every answer backed by more than one label: `CRYSTAL`. 24 or more errors: `LIQUID` |
| `CRYSTAL` | answers only; the rule is never written | the error alarm fires: the rule goes to the shelter, and back to `LIQUID` |

## What it is not
**It is not a drop-in for `kitsune-fst`.** A cell maps a 6-bit address to one bit. It has no arcs, weights, output strings or composition, and its only history is what the caller puts in the address. For graph search it could adapt a yes/no decision, such as whether to follow an edge in this context, inside a search that another component runs.

## Results
The charter's 2,560-tick lifecycle (A, B, ramp to C, C, A again, unseen D, with 5% wrong labels and three glitches) gives 2,478 correct answers. There were no glitch melts, mid-ramp locks or false wakes. A was woken once.

One stream proves little, so the same test also runs on 200 streams that were not used during development:

| 200 streams | |
|---|---|
| meet every G5 condition | 174 |
| lowest score (the gate asks for 2,350) | 2,399 |
| melts of a crystal that was still right | 21, of which 20 woke again |
| rules frozen with a wrong answer, outside the ramp | 35 of 807 |
| score, this cell | 95.90% |
| score, a two-label counter with no phases | 95.57% |
| first 64 ticks after A returns, this cell | 51.2 |
| the same, two-label counter | 47.9 |

**The gain over the simple counter is small on this test.** The counter also clears the 2,350 gate (2,456 on the charter's stream). What the phases add is a frozen rule that can be compiled, kept and restored, and a receipt for each change.

## Known limits
- **Small rule changes go unnoticed.** With 5% wrong labels, a crystal noticed within 512 ticks in 26 of 100 trials when 1 of 16 answers changed, 82 of 100 for 2, and every time for 3 or more. With no change, 4 of 100 melted anyway.
- **A near match wakes the old rule.** A rule 1 answer away from a sheltered one wakes it 74% of the time, 2 away 44%, 3 away 20%. Unrelated rules (6 or more away) wake one in 17 of 5,000 trials, and true returns in 4,845 of 5,000.
- **The liquid envelope does not affect any answer yet.** It runs, is receipted, and can be read by a caller. The learned rule does not use it.
- **`A → B → C` does not need a liquid.** A plain transducer that skips unknown symbols also scores 200/200. The rigid baseline fails because it has no arc for them.
- The shelter holds 8 rules and never overwrites. When it is full, a melted rule is lost and the receipt says `SHELTER_FULL`.
- E_8 repair covers any one latch off by up to 11, or several with a squared total below 128. Larger damage can look like a different legal pattern.
- The journal chain finds accidents, not attackers. The cold store adds SHA-256, but nothing is signed.

## Built clean from the charter
The starter zip was not on this machine, so only the charter and the Python crucible (recovered from the chat, matching its listed 23,864 B and `b7c18ba1` prefix) were used. The starter's Odin files and its 22-field oracle were not seen. The oracle here recomputes 88 fields.

Changes from the crucible, each with a test that fails without it:

| Problem | Now |
|---|---|
| Rules froze on a single noisy label: 186 of 830 crystals had a wrong answer | Waits up to 128 ticks for firm evidence; what is still weak is frozen as a flagged guess |
| Unknown tokens aged the `A → B → C` state: 157 of 200 with repeated insertions | They hold it: 200 of 200 |
| Damage of (16, 16) to the latches lands on another lattice point and passed as clean | Refused unless the result is a pattern that could have been written |
| Changing the leak rate injected up to 15 units into a resting lane | The residual is rescaled |
| A rule change during `VISCOUS` was relearned at the slow rate | Goes back to `LIQUID` |
| An address a remembered rule never saw could count as a match | Counts as a miss |
| A full shelter dropped rules silently | Flagged in the receipt |
| Untrained addresses gave a confident answer | Flagged `UNWITNESSED` |

Every tick writes a receipt, but only phase changes and latch repairs or refusals are sealed into the journal. `lst_restore` refills the shelter from a stored journal.

## Speed
Median per call: crystal tick 30 ns, liquid tick 33 ns, envelope alone 13 ns, E_8 repair 39 ns, a compiled crystal 36 ns for 64 addresses. The receipt holds this build's exact figures.

## Running it
`.\build-lst.ps1` runs every gate in about 25 seconds and writes `LST-A001-RECEIPT.json` and `LST-A001-MANIFEST.sha256`. Build output goes to `C:\orraea-odin-target\liquid_transducer`.

`src` reads `chronocyte` and `paladin`; `cold` reads `mnemosyne-bc01`. `chronocyte` itself brings in `mnemosyne-bc01`, so every build needs `-collection:kitsune=<lab>\kitsune-fst\src`. No sibling was edited.

Status: proposed, HOLD. AI-only review: the tile, its tests and the oracle were written by the same AI.
