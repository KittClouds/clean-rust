# ferryman-a001

A standalone integer library for exact optimal transport in Odin: assignment from cold and from the last answer, auction, partial matching, whole-mass flow, and transport on trees, each with a proof of its answer. `src/` uses only `core:*`, has no floating point and no division, and allocates nothing.

**Status: proposed, HOLD.** All gates pass and an independent Python oracle agrees. The review is AI-only: the same AI wrote the library, the gates and the oracle. Every data set is synthetic.

What does not work, or not as well as hoped, is in [LIMITS.md](LIMITS.md).

## Which call to use
| Problem | Call | File |
|---|---|---|
| Assign n rows to n columns, n up to 64 | `op_lapjv` | `lapjv.odin` |
| The same again after costs changed a little | `op_current_jv` | `current_rent.odin` |
| Rows may stay unmatched, for a price | `op_partial` | `partial.odin` |
| Move whole masses between up to 64 sources and 64 sinks | `op_estuary` | `estuary.odin` |
| Masses on a binary tree of up to 1,024 leaves, moving around | `op_tide_init`, `op_relocate`, `op_plan` | `tree_transport.odin` |
| Who does this row belong to, if that is certain? | `op_partner` | `lapjv.odin` |
| Auction, one bid at a time or all at once | `op_auction` | `auction.odin` |
| Auction repair with a debt check first | `op_rent_auction_repair` | `current_rent.odin` |

The auctions are exact but slower than the first two calls in everything measured here.

## Use
```odin
import fm "ferryman/src"

c := fm.chain_begin()
s: fm.State
ok := fm.state_init(&s, n)                    // or with one mask of forbidden columns per row
r := fm.op_lapjv(&c, &s, cost)                // []i32, n * n values, row by row
r = fm.op_current_jv(&c, &s, cost)            // next tick, new costs
column := s.row_assign[0]
column_if_certain, _ := fm.op_partner(&c, &s, 0)
```

Every call returns a 64-byte `Ferryman_Receipt_64` with the objective, the work done and a root that chains it to the one before. A refusal leaves the state as it was.

| Status | Meaning |
|---|---|
| `OK_EXACT` | proven optimal, and the only optimum |
| `OK_EXACT_MULTIPLE_OPTIMA` | proven optimal; the rows set in `ambiguous_mask_u64` differ between optimal answers. Pass `other` to an assignment call to get a second one |
| `REFUSED_INFEASIBLE` | the rows in the left mask have only the columns in the right mask, which are fewer |
| `REFUSED_UNBALANCED`, `_CAPACITY`, `_OVERFLOW`, `_BUDGET` | masses do not add up; a size or mass outside the domain; numbers might not fit; out of bids |
| `UNRESOLVED_CORRESPONDENCE` | no single partner can be named, or the proof of an answer failed |

Tree receipts do not look for other optima: there `OK_EXACT` only means that the cost is the least possible.

## How answers are proven
Each assignment is checked against the costs alone before it is returned: a permutation over allowed edges, dual prices below every cost, and both sums equal. Flows are checked the same way, and in the gates also by a search for negative cycles. Auction prices are turned into exact duals first. Second optima come from cycles of edges that cost nothing extra.

## Results
Answers and error counts are the same in every run. The oracle solved every problem again with other methods.

**Correctness**, no errors in any of these:
- 408 problems with n from 4 to 64, solved by LAPJV, both auctions and a dense Hungarian method
- all 65,536 cost matrices of 0 and 1 with n = 4, and all 65,536 sets of allowed edges, against every permutation
- 768 ticks of 12 moving worlds, with a shock halfway
- 200 infeasible graphs, 200 problems against all 720 permutations, 100 partial matchings, 520 flows, 4,000 tree moves

**Work**, in costs read:

| 16 problems with n = 64 | LAPJV | Hungarian, dense | Auction |
|---|---|---|---|
| Random | 195,935 | 271,101 | 932,224 |
| Grid, many ties | 284,928 | 373,417 | 1,593,920 |
| Sparse, about 8 columns per row | 24,722 | 292,798 | 110,523 |

| Moving worlds, n = 32 | 8 worlds | 4 fresh worlds |
|---|---|---|
| Warm start, `op_current_jv` | 1,118,113 | 561,233 |
| Cold LAPJV | 2,027,051 (warm reads 45% fewer) | 1,036,705 (46% fewer) |
| Cold auction | 9,672,736 (8.7 times as many) | 5,071,520 (9.0 times) |

With 64 equal rows, spreading tied bids takes 64 bids instead of 4,974. Flows of 43 million units and more between 16 and 16 sites took at most 57 steps.

**Speed**, proof and receipt included, rounded. The measured values and the state of the host are in `FERRYMAN-A001-RECEIPT.json`.

| Operation | Time |
|---|---|
| Warm start, n = 32 | about 6 µs |
| Cold LAPJV, n = 32 / 64 / 64 sparse | about 9 / 40 / 9 µs |
| Dense Hungarian without proof, n = 32 / 64 | about 11 / 120 µs |
| Auction, n = 32 | about 25 µs |
| Flow, 16 by 16 sites, 6 million units | about 9 µs |
| Tree move / full plan, 1,024 leaves | under 0.1 / about 11 µs |

## Changes to the specification's method
- **Overflow bound of the auction.** Admission uses `4n + 4` instead of `2n + 2`, because prices carry over from stage to stage. It still admits every i32 cost at n = 64 and refuses 2^50.
- **Row reduction.** A row that loses its column waits for the next pass instead of bidding again at once. That read 12 to 20% fewer costs on random, sparse and moving problems.
- **Auction stages keep** the rows that already satisfy the next stage, start at 1/32 of the largest cost and shrink by 8. That cut the reads of the cold auction by 6 to 39%, depending on the problem, so the comparisons above are against a good auction.
- **No cost shift in the flow solver.** Its first dual prices are the smallest costs, which handles negative costs without one.
- **Partial matching** gives each row its own way out rather than sharing them, so the ambiguity mask speaks about real choices only.
- **Added:** second optima of flows, `op_partner`, and i64 costs for the auction, without which the 2^50 refusal could not be tested.

## Folders
| Folder | Contents |
|---|---|
| `src/` | the library and 13 unit tests |
| `cold/` | the snapshot file: receipts, chain and SHA-256 |
| `gates/` | FM-G1 to FM-G6, the sample receipts, the measurements behind `LIMITS.json` |
| `cli/` | command line and benchmark |
| `oracles/` | independent check in plain Python |
| `trials/` | 58 single faults, each of which the tests must catch |

## Run it
```powershell
.\build-ferryman.ps1
```

About a minute. Writes `LIMITS.json`, `FERRYMAN-A001-RECEIPT.json` and `FERRYMAN-A001-MANIFEST.sha256`; build output goes to `C:\orraea-odin-target\ferryman`. The program itself: no argument runs the gates (exit 3 if one fails), `--timing`, `--byte-flip` (exits 4 when the damage is refused, as it must be), `--tamper-sweep`, `--limits`, and `--out-dir FOLDER` for any of them.
