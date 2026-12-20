# II-02B · Access Anatomy

## What the code does

P0 opens the pinned PHXEM001 and PHXTQ001 files through their validated mapped readers. P1 reads complete SQLite revisions, verifies their stored SHA-256 values, validates the exact-page header/rows, decodes the full f32 slab, and activates quantized bytes in aligned owned memory. The aligned adapter avoids interpreting SQLite's `Vec<u8>` address as a typed aligned array.

P2 reads the exact-page metadata prefix with `read_verified_blob_ranges`, validates the header and row records, then obtains the 64 exact candidates for each query using checked byte offsets. Candidate rows are sorted into original row order for the batch read; the exact reranker receives a temporary dense slab plus local IDs. Results are mapped back to original row identities. The numeric scoring/reranking kernel is unchanged.

For the P2 phase, the fixture retains only the exact-vector count and SHA-256, not a second full vector slab. The P0 mappings are dropped before P1; P1's full exact revision bytes, decoded f32 vector slab, rows, and quantized input bytes are dropped before P2. P2 retains its owned quantized index and 393,600 bytes of exact-page metadata. The maximum exact numeric batch is 64 × 768 × 4 = 196,608 bytes; across 16 queries the returned total is 3,145,728 bytes.

## Integrity and the cost of selective reads

BC1's verified BLOB operation opens one SQLite read transaction, hashes the complete BLOB in 64 KiB chunks, checks the stored digest and length, then reads requested ranges under that same snapshot. It performs this full verification for every batch. Per width, P2 used one metadata batch plus 16 query batches: 17 complete 12,976,512-byte hashes, or 220,600,704 logical bytes hashed, and 1,025 requested ranges. This is not a measurement of physical disk I/O.

Thus P2 reduces exact numeric data materialized from 12,582,912 bytes to 3,145,728 bytes (75% fewer bytes returned), but each shortlist batch pays for full-payload verification. The exact acquisition median was about 19–21 ms, far above the sub-millisecond packed search. The integrity contract was preserved; the current selective mechanism is not a speed optimization.

## Matched results · 16 queries per width

All times are microseconds. Search/rerank figures are p50/p95; activation is one observed duration per arm. Small-sample tails vary and are descriptive.

| Width | Arm | Activation | Search p50/p95 | Exact rerank p50/p95 |
|---|---|---:|---:|---:|
| 2-bit | P0 mapped | 16,906 | 282.2 / 295.3 | 15.5 / 29.1 |
| 2-bit | P1 SQLite owned | 34,748 | 275.4 / 289.9 | 10.9 / 11.9 |
| 2-bit | P2 selective exact | 25,297 metadata | 177.4 / 281.6 | 20,917.8 / 25,235.5 batch |
| 4-bit | P0 mapped | 14,905 | 265.4 / 331.7 | 20.4 / 55.1 |
| 4-bit | P1 SQLite owned | 28,850 | 212.2 / 292.7 | 11.1 / 12.6 |
| 4-bit | P2 selective exact | 19,398 metadata | 260.0 / 533.3 | 19,039.9 / 21,743.6 batch |

P0/P1 candidate identities and exact reranks matched bit-for-bit. P0/P2 exact reranks also matched bit-for-bit for all 16 queries at each width. P2's exact rerank comparison is conditional on the same approximate top-64 candidate menu; it does not claim the shortlist contains every full-scan exact neighbor.

## Source identity of the kernel

The isolated adapter is at `vendor/phoenix-turboquant-owned`. Hash comparison found 11/12 Rust source files identical to `rust-native/phoenix-spikes/phoenix-turboquant/src`; only `index.rs` differs, adding validated aligned owned-byte activation and abstracting mapped versus owned byte storage. The exact upstream and adapter hashes are in `II-02B-EVIDENCE-MANIFEST.json`.
