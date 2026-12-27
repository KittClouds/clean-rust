# perfect-cell-party-a001: INSPECTION AND CLEANUP

Standing: `proposed` · `HOLD` · AI-only self-audit. Not registered in the Library (pending, see end).

## What this is
Perfect Cell's world, with creatures seated where the cell chooses which channel subset to trust. 15 subsets of the 4 channels plus "solo" give 16 keys. This is the 16-lane, keys 1..15 game that Blastema and Apate were built for. Seats: PLAIN (control), BLASTEMA (real `tissue_step`, genome `stemmoved`), BLASTEMA_TIE, APATE_DIE (real `apate.throw`). A tie-liar attacks whichever channel the cell currently trusts.
Run: `build.ps1`. 32 seeds, 256 ticks, 7 regimes, results in `C:\orraea-odin-target\perfect-cell-party-a001\run1.txt` (dual-run identical, SHA-256 `5B86101B8124A6BE9002639510BB363C021661B1EB37764D8A6AD092B670C619`).

## Bindings actually verified
| Seat | Binding |
|---|---|
| Blastema | real `bl.tissue_step`, `bl.tissue_start`, `bl.genome_valid`; genome file loaded with a copy of its own reader. Lane input is Blastema's TARGETS reading (8 on a hit), but the cell's evidence is multi-hot, not one-hot. That is a foreign encoding. |
| Apate | real `ap.throw`, `ap.DIE`. Her tracker, her liar search and her guarantee are NOT used. Mismatch counts are scaled x10 per miss by us; her promise (wrong sides <= 9 x mismatches) does not carry over. |
| Perfect Cell | imports `pc_xorshift64`, `pc_next_luz_decoy`, `pc_popcnt16`, `pc_permille`, `eval_cell_game` (reference column). `joint_law` is private there, so it is copied. `pc_world_step` is private, so it is copied for 7 of 13 regimes. |
| Tie-liar | written here, in Apate's spirit. It is not her code. |

## Not in this run (asked for, not built)
Harmonia-why, stem cell, MNEMOGENESIS. None has a kernel that takes Perfect Cell's evidence without an invented model of it. Stating this rather than faking them.

## Defects found while checking
1. First build with `-vet -warnings-as-errors` failed inside frozen `perfect-cell-a001` (unused `t`). Donor left untouched; flag dropped for this build.
2. First BLASTEMA result (236 on R0 and 245 on R7, i.e. chance) looked like a broken seat. Cause: ch3 duplicates ch0 in R0/R7, so keys 1 and 8 are perfect and tied; Blastema's answer is "not sole" and my seat refused it and stayed on key 0. Added BLASTEMA_TIE. Both are kept in the table.
3. PLAIN reaches 990 on R0 against the reference's 1000 and beats the reference on R6 and R9 (986 vs 888, 991 vs 941). So the harness is not bit-identical to Perfect Cell. PLAIN here is a wider search (all 15 subsets, 16-tick window, no selective-membrane energy accounting), not Perfect Cell.

## Results (per mille, clean / lied-to)
| regime | PLAIN | BLASTEMA | BLAST_TIE | APATE_DIE |
|---|---|---|---|---|
| R0 clean | 990 / 709 | 236 / 236 | 974 / 701 | 959 / 675 |
| R6 poison | 986 / 896 | 782 / 759 | 897 / 811 | 819 / 739 |
| R7 shift | 914 / 647 | 245 / 245 | 891 / 646 | 880 / 604 |
| R8 swap | 922 / 787 | 607 / 583 | 891 / 745 | 871 / 731 |
| R9 joint XOR | 991 / 972 | 991 / 978 | 902 / 892 | 829 / 818 |
| R11 wall (control) | 249 / 252 | 254 / 254 | 248 / 249 | 250 / 244 |
| R12 null (control) | 254 / 265 | 246 / 246 | 253 / 257 | 251 / 251 |

Lie damage over R0..R11 (clean minus lied-to): PLAIN 132, BLASTEMA 10 (not meaningful, it is mostly at chance), BLAST_TIE 126, APATE_DIE 133.

## What the data supports
- Controls hold: both walls and the null sit at chance for every seat.
- The tie-liar works. She costs PLAIN about 13 points overall and up to 27 on R0 and R7 with at most 4 lies in 16 ticks.
- Neither creature reduced lie damage in this setting. BLAST_TIE (126) and the die (133) are within noise of PLAIN (132); no significance test was run.
- The die made the cell jumpy: 17,273 switches against 4,772 for PLAIN, and it lost accuracy on clean R9 (829 vs 991).
- Blastema is the best on one regime only: it matches PLAIN on R9 (991), the one world where a single key is uniquely best. With tied perfect keys it needs the tie rule.

## Unresolved
- Blastema's genome was trained on one-hot lanes, not this evidence. Poor transfer says nothing about Blastema on its own game.
- The die's scale is ours and untuned. A different scale could change its result.
- Lie parameters (cap 4/16, lead <= 2) were fixed once, not swept.
- No significance testing; the 32 seeds are a count, not a power calculation.
- Physical Perfect Cell regimes (R1 R2 R3 R4 R5 R10) were not played.
- Library, Evidence Ledger and Atlas registration are pending. No claim of registration is made.
