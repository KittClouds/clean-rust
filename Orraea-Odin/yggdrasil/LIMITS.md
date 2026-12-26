# Limits and negative results

Numbers come from `LIMITS.json` (20 fresh seeds per row, 64 queries each) unless noted. All searches in it were exact.

## Search
**Building costs more than the 64 gate queries save.** The work figures in the README leave out building. It costs about 61 to 66 flat scans for clustered points, so it pays back only after about 66 queries (61 to 71 at 64 dimensions). The rent ledger ignores this cost, because it is already spent when the ledger has to decide. `net_rent_delta` in the build receipt and `build` in the raw results show it.

**The gain depends on how separate the clusters are.** Work against a flat scan, median, with the number of 20 hierarchies still standing:

| Points and queries | 2D | 8D | 32D | 64D | 128D |
|---|---|---|---|---|---|
| Clusters, spread 12 (as in the gate) | 0.10 (20) | 0.11 (20) | 0.10 (20) | 0.10 (20) | 0.10 (20) |
| Spread 24 | 0.12 (20) | 0.25 (20) | 0.28 (20) | 0.30 (20) | 0.32 (20) |
| Spread 48 | 0.12 (20) | 0.78 (20) | 1.01 (0) | 1.03 (0) | 1.03 (0) |
| Spread 12, queries near no cluster | 0.10 (20) | 0.25 (20) | 0.59 (20) | 0.88 (16) | 1.01 (0) |
| Diffuse | 0.13 (20) | 1.02 (0) | 1.03 (0) | 1.03 (0) | 1.04 (0) |

In high dimensions without clusters, no bound can exclude anything. Then the hierarchy only costs, and it is given up.

**Counted work is not time.** At 64 dimensions the count is about 10 times lower and the measured time about 6 times.

**Opening the deeper node first made no difference.** The rule is in place as specified. Reversing it changed no work count in any of the 12 gate scenes, nor any figure in the 30 rows of `LIMITS.json`. The jump from 38% to 94% in the design notes came from correcting the query generator, which had drawn each coordinate from a different cluster.

**Only 1,024 points were tested**, with leaves of at most 32 and depth 8. Points are limited to 2^20, dimensions to 4,096 and coordinates to 16 bits, so that the split stays exact in 128 bits.

## Error protection
**Above roughly 19% bit errors, three plain copies are better** (from the exact expectation at 17% and 20%). At 15% the 43-bit code still has 1.2 times less distortion; at 20% slightly more (0.98), at 30% clearly more (0.87).

**Repairs can be silently wrong.** `CERTIFIED_EXACT` from `op_recover` means the damage looked repairable. With more flips than the code promises to repair, it can turn one valid word into another. Of all 12,341 ways to flip 3 of the 43 bits, 804 give a wrong address, and 664 of those carry no warning. None of them touches the root. Three copies in 48 bits give a wrong address for 2,176 of 17,296, always without warning, and 680 hit the root.

**The burst gate compares two different attacks**: any 3 flips in the root block against 3 flips aimed at the copies of one bit. The exhaustive counts above are the fairer comparison. A burst of 4 can break the root of the 43-bit code (945 of 123,410 patterns), and 3 flips can break the middle bits.

**Decoding is slower than a majority vote**, about 16 ns against 2 ns.

## Mathematics
- **Haar lifting is not an average.** Each step rounds down, so after several levels the top value is generally not the rounded mean. It is lossless, also when values wrap around. Use `SUM` for means.
- **The convolution is radial only.** The kernel may depend on the depth of x and y and nothing else. `radial_check` finds two entries that prove a dense kernel is not radial; x·y is the test case.
- **The clock is not random.** It visits every residue once per cycle and is fully predictable.
- **Closure is an inference.** Single linkage chains: in a line of 32 objects, all 465 pairs that were never observed come out at depth 8. They are marked `CLOSURE`, and the path is the evidence.
- **Swapping balls that are not siblings changes depths.** 1 and 5 go from depth 2 to 0. `op_sibling_swap` refuses it; `op_graft` allows it and reports whether the balls were siblings.
- **Square roots modulo 2^64** exist only for numbers that are 1 modulo 8 among odd numbers. Even squares are refused too, although some have roots.

## Receipts and the snapshot
- Changing any one of the eight words of a receipt always breaks the chain. Changing several at once is caught with overwhelming likelihood, not certainty; the chain is not a cryptographic hash.
- The snapshot is protected by SHA-256 against damage, not against forgery: whoever can rewrite the file can compute a new digest. Keep the digest elsewhere if that matters.
- A handle holds an epoch but not which tree it belongs to. A handle from another tree at the same epoch is accepted.
- Edits do not start a new epoch. A handle reads the ball as it is now.

## Checks
- The gate seeds were fixed before the first run. After it, the closure test's random graphs changed once, because of a fault in the generator that the oracle exposed: Odin evaluates the end of a range again on every pass.
- The first mutation run missed 7 of 39 faults. One was dead code, now removed. One was a missing test of the three leaf copies. The rest gave correct answers by another route and are now pinned by values the oracle confirms. All 40 current faults are caught.
- The oracle shares no code with the library, but the same AI wrote both.
