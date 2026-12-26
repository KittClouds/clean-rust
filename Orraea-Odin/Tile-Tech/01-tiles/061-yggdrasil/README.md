# yggdrasil-a001

A standalone integer library for 2-adic addresses in Odin: exact depth and ball algebra, a ball index, certified top-k search, unequal error protection, tree summaries, and radial convolution in linear work. `src/` uses only `core:*`, has no floating point and no division, and allocates nothing in steady use.

**Status: proposed, HOLD.** All gates pass and an independent Python oracle agrees. The review is AI-only: the same AI wrote the library, the gates and the oracle. Every data set is synthetic.

What does not work, or not as well as hoped, is in [LIMITS.md](LIMITS.md).

## Idea in one paragraph
Two addresses are as deep as the number of low bits they share. That depth is an ultrametric: of the three depths in any triple, the two smallest are equal. A "ball" is everything with the same k low bits, and two balls are either nested or disjoint. So depth is one XOR and one bit count, and sorting by reversed bits makes every ball one contiguous slice.

## What is in it
| Faculty | File | Main calls |
|---|---|---|
| Radicle, Rhizome: depth, balls, fixed and variable digits | `radicle.odin` | `depth_bin`, `ball_join`, `depth_radix`, `depth_var` |
| Seek: ball slices, nearest keys with their ties | `seek.odin` | `seek_build`, `ball_slice`, `nearest` |
| Morph, Ergod, Hensel: depth-keeping maps, coverage clock, inverse and square root modulo 2^64 | `morph.odin` | `tri_forward`, `ball_swap`, `ergod_step`, `inv64`, `sqrt64` |
| Genesis: addresses for points, by repeated 2-means splits | `genesis.odin` | `genesis_build` |
| Zoom, Rent: exact top-k, and the ledger that gives up a hierarchy that does not pay | `zoom.odin` | `forest_make`, `forest_query`, `flat_topk` |
| Grove, Witness: closure of observed pairs, with evidence | `grove.odin` | `grove_build`, `witness` |
| Aegis: 16-bit address in 43 bits | `aegis.odin` | `aegis_tables`, `aegis_encode`, `aegis_decode` |
| Spectral, Chorus: integer Haar lifting, radial convolution | `spectral.odin` | `haar_forward`, `haar_depth`, `chorus`, `radial_check` |
| Graft: seven summaries over 256 leaves, subtree exchange | `graft.odin` | `summary_edit`, `op_summary`, `op_graft` |
| Chronicle: receipts in one checked file | `cold/chronicle.odin` | `store`, `load` |

## Use
```odin
import ygg "yggdrasil/src"

c := ygg.chain_begin()
tree, built := ygg.genesis_build(&c, {coords, n, dim}) // coords: []i32, n * dim values from -32768 to 32767
front := make([]ygg.Front, len(tree.nodes))            // work space, reused by every query
forest := ygg.forest_make(tree)
hits: [10]ygg.Hit
found, receipt := ygg.forest_query(&c, &forest, query, 10, front, hits[:])
```

Every `op_*` call, `genesis_build` and `forest_query` returns a 64-byte `Ygg_Receipt_64`: result, status, relation, work done, and a root that chains it to the one before. Input outside the domain comes back as `REFUSED_DOMAIN` with an empty result. The plain calls without `op_` give just the number and leave checking the input to you.

## Results
Counts and errors are exact and the same in every run. The oracle computed them again from the definitions.

**Search.** 1,024 points, top 10, every answer equal to an exhaustive scan (624 of 624). Work counts one distance as 1 and one bound as 3.

| Points | Points skipped | Work against a flat scan | Hierarchy |
|---|---|---|---|
| 16 clusters, 8 / 32 / 64 dimensions | 93.8 / 93.8 / 93.8% | 0.108 / 0.104 / 0.104 | kept |
| 16 distinct points repeated | 93.8% | 0.090 – 0.093 | kept |
| Diffuse, 8 / 32 / 64 dimensions | 1.0 / 0 / 0% | 1.022 / 1.036 / 1.034 | given up after 8 queries |
| All identical | 0% | 1.001 | given up after 8 queries |

93.75% is the most that is possible here: the right cluster holds 64 of the 1,024 points and all of them are opened.

**Error protection.** Expected distortion (2^-depth of the first wrong bit), computed exactly over all damage patterns:

| Bit error rate | 43-bit code | Three copies, 48 bits | Ratio |
|---|---|---|---|
| 2% | 0.000120 | 0.002365 | 19.7 |
| 5% | 0.003022 | 0.014395 | 4.8 |
| 8% | 0.014590 | 0.035703 | 2.4 |

No 3 flips inside the root block lose the root (all 560 patterns, 32 messages each). Three copies lose it to 2 flips on the same bit.

**Convolution.** 5n - 4 operations: 5,116 for 1,024 values, against 2,097,152 for the dense sum, with identical results.

**Speed** (rounded; the measured values and the state of the host are in `YGGDRASIL-A001-RECEIPT.json`):

| Operation | Time | Plain way to the same answer |
|---|---|---|
| Nearest of 4,096 keys, with ties | about 70 ns | 2.8 µs, scan |
| Top 10 of 1,024 points in 64 dimensions, with receipt | about 2.2 µs | 14 µs, flat scan |
| Radial convolution, 1,024 values | about 0.8 µs | 600 µs, dense |
| Square root / inverse modulo 2^64 | about 9 / 6 ns | 130 / 110 ns, bit by bit |
| Repairing a 43-bit code word | about 16 ns | 130 ns, nearest code word; three plain copies take 2 ns |

## Changes to the specification's method
- **Three index reversals removed.** With the ball (k, prefix) stored at `2^k + prefix`, the Haar transform, the convolution and the summaries need no bit reversal, and the first two run over consecutive memory. Same balls, same values, different order of the Haar details.
- **Root table.** 2,048 error patterns of 16 bits would take 4 KiB. The table stores the 5 message bits to flip instead, which gives the 2 KiB asked for.
- **Beyond the guarantee** the decoder picks, among equally likely repairs, the one with the smallest expected distortion, and says so in the status. That lowers expected distortion by 5–6% at 2–8% errors compared with taking the first.
- **Rent** never carries more credit than one flat scan. After 640 good queries, a workload where nothing can be skipped ends the hierarchy in 4 queries.
- **Radix digits must fill the width.** Otherwise a difference in a cut-off last digit reads as equality, so such widths are refused. `log2_b` is the logarithm of the digit size in bits, so the radix is 4, 16, 256 and so on; use `depth_var` for others.
- **Square root.** The sign step for the canonical root is not needed: starting from 1, the result is always 1 modulo 4.
- **Closure.** A pair observed at depth 0 although the closure implies 8 stays `DIRECT` at 0, with a conflict flag and the closure depth next to it.

## Folders
| Folder | Contents |
|---|---|
| `src/` | the library and 10 unit tests for refusals and extremes |
| `cold/` | the snapshot file |
| `gates/` | YG-G1 to YG-G6 against slower definitions, the receipt tour, the limits |
| `cli/` | command line and benchmark |
| `oracles/` | independent check in plain Python |
| `trials/` | 40 single faults, each of which the tests must catch |

## Run it
```powershell
.\build-yggdrasil.ps1
```

Under three minutes. Writes `LIMITS.json`, `YGGDRASIL-A001-RECEIPT.json` and `YGGDRASIL-A001-MANIFEST.sha256`; build output goes to `C:\orraea-odin-target\yggdrasil`. The program itself: no argument runs the gates (exit 3 if one fails), `--timing`, `--byte-flip` (exits 4 when the damage is refused, as it must be), `--tamper-sweep`, `--limits`, and `--out-dir FOLDER` for any of them.
