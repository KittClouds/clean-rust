# Results

Per-gate verdicts and figures: `GATE-RECEIPT.json`. Review so far is by the AI that built it, plus its own independent
checker. No quantum advantage and no production use is claimed.

## The inherited Pass II figures

The script runs unchanged, and the native code reproduces its figures from the same random inputs.

| | Inherited | Native |
|---|---|---|
| Isolation error on RMSNorm (L1) | 1,682,890 | 1,682,890 |
| Walsh error on RMSNorm | 0 | 0 |
| Channels matched | 16 of 16 | 16 of 16 |
| Energy, zero channel / the rest | 3,150,714,996 / 52,431,936,336 | same |
| King's graph, 64 blocks | 4 colours, 4 calls, 0 mismatches | same |
| Entries hit by one undeclared edge | 4 | 4 |
| Cancelling sets of 3, 4, 5, 6: counting labels | 35, 140, 273, 448 | same |
| ... odd labels | 0, 140, 0, 448 | same |
| ... EBCH16 | 0, 0, 0, 48 | same |
| Coded items / plain bundle, wrong bits of 2,048 | 0 / 822 | 0 / 822 |

Sixteen times fewer calls is a count of calls. In time the king's graph gained 14 to 16 times over isolation (below).
Pass I files were not found.

## What is new

- **Isolation can be rescued too.** Dividing the gain back out makes isolation exact on RMSNorm with the same 16 calls,
  if the gain can be read. If it cannot, k + 1 calls with one negated block each do it.
- **LayerNorm** fails, as expected, but is exact when every block sums to zero, because then no sign pattern moves the mean.
- **EBCH64** was checked in full: no cancelling set among all 8,303,632 of up to five blocks, 20,160 of six. The table
  equals the field construction and paladin's copy.
- **The audit** needs 24 calls for 64 blocks in 4 colours, 28 with the coloured run. It located all 40 single undeclared
  edges. Two sources in a row are noticed. Three can hide, and there is a test that shows it.
- **Repair of a damaged row** depends on which labels are spare, not only on how many.

## Time

From the second tuning round, while other work was running, so indicative. The final population is in
`benchmarks/final.json`; WV-G32 says whether the host was quiet.

| | |
|---|---|
| Work around one call | 1.6 ns per number |
| Transform, 64 probes of 256 numbers | 11.5 µs |
| King's graph, 11 µs operator: isolation / coloured / audited | 717 / 51 / 569 µs |
| King's graph, 723 µs operator: isolation / coloured / audited | 46.5 / 2.9 / 20.3 ms |
| 16 blocks of one, free operator: counting labels / odd / EBCH16 / EBCH64 | 2.7 / 8.4 / 70 / 1,512 µs |
| One of 16 coded items of 128 / all of them | 0.47 / 1.3 µs |
| One dispatch decision | 0.11 µs |

## Memory

Receipt 64 bytes, epoch slot 64, schedule 960, partition 1,040, running schedule 320 plus three rows of the input's
length, stored state 661 bytes for 10 blocks of 3. The EBCH64 table is 104 bytes. Keeping all answers takes 2^m rows;
the block projection alone needs one.

## Checks

- Gates: 137,947 checks, run twice with identical bytes.
- An independent Python checker recomputes 1,312 results from their inputs.
- 62 deliberate single-line faults, each built and run. The first round missed 5; see `NEGATIVE-RESULTS.json`.
- 2,529 damaged copies of the stored files, all refused. Exit code 4.
- More than 15,000 kernel operations without an allocation.
