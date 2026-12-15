# CASTING-STAGING-ANATOMY-V01

Stage C-02 secondary experiment (bounded writing) · Attempt `genesis-foundry-i-casting-20261205-v01`

Question: does the GNRF v2 writer avoid unnecessary transient materialization, relative to the v1 writer, on the same logical state?

## 1. Measured write-stage allocation (staging run)

Measured with the allocator accounting in `workspace/crates/genesis-core/examples/polish_measure.rs` (`snapshot_write_allocator`), which records the gross allocation requests and peak live bytes above the pre-write baseline during the complete write call, including encoding, file writes and synchronization.

| Population | Format | Gross allocation calls | Gross requested bytes | Peak live bytes above baseline | Artifact bytes |
|---|---|---:|---:|---:|---:|
| S01 | v1 | 5,930 | 1,574,437 | 978,209 | 374,065 |
| S01 | v2 | 5,632 | 937,458 | 648,471 | 264,004 |
| LONGPROSE | v1 | 9,336 | 5,434,903 | 3,298,567 | 1,726,237 |
| LONGPROSE | v2 | 9,136 | 3,280,903 | 2,213,914 | 967,752 |
| SCALE100K | v1 | 312,006 | 763,987,182 | 461,990,878 | 282,103,911 |
| SCALE100K | v2 | 112,009 | 704,534,201 | 424,819,658 | 148,063,221 |

Changes, v2 relative to v1:

| Population | Gross requested bytes | Peak transient bytes | Gross calls |
|---|---:|---:|---:|
| S01 | −40.5% | −33.7% | −5.0% |
| LONGPROSE | −39.6% | −32.9% | −2.1% |
| SCALE100K | −7.8% | −8.0% | −64.1% |

The S01 and LONGPROSE staging artifacts carry the `-staging` population label (8 bytes longer), so their artifact sizes differ slightly from the economics set. The SCALE100K staging artifacts are byte-identical to the economics artifacts: SHA-256 `d18490…` for v1 and `48a695…` for v2.

## 2. Where the SCALE100K v2 transient memory comes from

The v2 writer reaches a 425 MB peak for a 137.6 MB state payload and a 10.5 MB metadata payload. The code path explains the peak:

1. `kernel/direct_runtime/refinery_snapshot.rs` converts the owned index into a `DenseState` value by cloning or collecting every persisted vector. This is a complete second copy of the state, separate from the index. Its largest members are the positional directory (`(u32, u32, u32)` records), the positional encoded bytes, and the posting lists.
2. `kernel/direct_runtime/binary_v2.rs::encode` writes into an `Encoder` whose buffer starts empty and grows by doubling. The peak includes both the old and the new buffer during each growth step.
3. `compiled_format/v2.rs::write_new` writes the buffers to the file. `native.rs::write_compiled_v2` then re-reads the complete file to compute its SHA-256 (`sha256_file`).

So the transient peak consists of the secondary `DenseState` copy and the growing encoder buffer. The directive's bounded-staging mechanisms (incremental section encoding, precomputed layout, bounded writer buffers, incremental hashing, direct materialization into final allocations) would address the second item and, if the state were streamed from the index, the first.

## 3. What this establishes

- The v2 writer allocates fewer gross bytes than v1 at all three populations.
- At SCALE100K, the reduction in peak transient memory is 8%. This is not a material bounded-staging result.
- The v2 writer still materializes the whole state as one owned buffer before any byte reaches the file. It is not a streaming writer.
- The v2 writer rereads the whole artifact after writing to hash it. This extra read pass is not a transient allocation, but it is a storage cost. It is part of the written-artifact digest, and it is documented here so that it is not omitted from the economic comparison.

## 4. Disposition

`C2 bounded-staging`: not established.

Reason: the writer does not avoid a complete secondary serialized or decoded representation (directive section 16.2: "allocations merely move elsewhere" is not a bounded-staging result). The measured peak reduction (8% at SCALE100K) is too small to support a staging claim. C1 (the owned binary persistence candidate) remains the result.

## 5. Next measurable step (not executed)

A follow-up would need, at minimum: (a) an encoder that writes each section directly from the index, without `DenseState`; (b) pre-sized section buffers from the layout model in `CASTING-V2-SIZE-MODEL`; (c) incremental hashing during the write, so that the final digest is computed from the bytes written, without rereading the file. Success criterion: identical artifact bytes (the same `48a695…` SHA-256), and a peak transient allocation that falls materially below the `DenseState` plus buffer lower bound. That experiment belongs in a successor flight.

## 6. Timing note

Write synchronization times in the two runs differ by up to 45% at SCALE100K (1,330 ms and 1,949 ms for v1; 794 ms and 1,077 ms for v2). They are not interpreted as a staging effect.
