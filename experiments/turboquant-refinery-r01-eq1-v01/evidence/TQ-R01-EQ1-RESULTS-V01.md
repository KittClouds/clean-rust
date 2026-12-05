# TQ-R01-EQ1 · Engineering results (V03 attempt)

**Disposition:** complete engineering artifact; **non-promotable** because a bound candidate package file changed after the premeasurement freeze. No integration or production authority was granted.

## Question and implementation

The candidate writes each eight-row block directly into the final packed serving layout, while preserving the incumbent row arithmetic, normalization, rotation, quantization, serialization format, and reader behavior. The implementation allocates the final code and scale buffers, then encodes into disjoint block slices:

```rust
let mut codes = vec![0u8; padded_count * groups];
let mut scales = vec![0.0f32; row_count];
let block_bytes = groups * BLOCK_VECTORS;

codes
    .par_chunks_mut(block_bytes)
    .zip(scales.par_chunks_mut(BLOCK_VECTORS))
    .enumerate()
    .for_each_init(
        || (vec![0.0f32; dimension], vec![0.0f32; dimension]),
        |(rotated, scratch), (block, (output, block_scales))| {
            let first_row = block * BLOCK_VECTORS;
            for (lane, scale) in block_scales.iter_mut().enumerate() {
                let row = first_row + lane;
                encode_row_to_block(
                    &vectors[row * dimension..(row + 1) * dimension],
                    output,
                    lane,
                    bits,
                    groups,
                    &rotation,
                    &codebook,
                    rotated,
                    scratch,
                    scale,
                );
            }
        },
    );
```

The measured function is in `candidate/phoenix-turboquant-candidate/src/eq1.rs` (the frozen run used the pre-lock-drift build recorded below).

## Results

- **Correctness:** 336 fixture comparisons, 48 numeric-boundary checks, and 6 invalid-input cases; zero mismatches. The exact comparisons include encoded bytes, scale bits, metadata, and codebook/rotation fingerprints.
- **Clean timing:** 684 measured calls covering 50 cells (48 cells with 7 paired repetitions; 2 extension cells with 3), plus 100 frozen warmups not emitted in the measurement file. All 342 baseline/direct pairs had identical output fingerprints. The median cell-level direct/baseline ratio was **1.0334**: direct construction was **3.34% slower** at the median; 43 cell medians were slower and 7 faster. Aggregate observed time was 21.913 s baseline versus 22.398 s direct (**+2.22%**). This does not support a speed claim.
- **Call-scoped allocation census:** 84 records, 42 paired observations across 14 cells. Requested allocation bytes fell in all 14 cells; median reduction was **49.26%**. Median peak live-allocation increment fell **48.72%**. Retained output allocation was unchanged. These allocator counters are not process RSS or physical memory traffic.
- **Lifecycle:** 24 records / 12 pairs. All cross-open checks passed and paired artifact hashes and lengths matched. Four 4,096-row artifacts were preserved. The lifecycle timing does not establish physical device-I/O performance.
- **Process memory:** 8 coarse samples. Sampling was insufficient to claim a general working-set or private-byte reduction; treat the allocator census as the stronger memory result.
- **Tests:** release contract suites passed 11/11 for each treatment; release allocation suites passed 1/1 each; harness correctness passed 3/3. The debug allocation test intermittently stack-overflowed on both sides: 4 failures in 10 repeated attempts, plus one initial candidate attempt (5/11 total). The release tests passed. Original test files were exercised through test-only package-name adapters; encoder source was not changed for the adapters.

## Integrity exception and promotion lock

The premeasurement binding froze the candidate `Cargo.lock` at 58,486 bytes, SHA-256 `2b102e614fdeae268c1ef63996ad426df898faaceaff047faf078f6c175911a7`. The observed file is 58,496 bytes, SHA-256 `92184e378ea725522f183ee266fe9b14d5472aa9d9d7a55375a479eb8752bba5`. Its timestamp is 2026-12-05 04:18:45 UTC, after the 04:11:52 UTC freeze and 04:12:16 UTC runner build, but before the first timing output at 04:33:27 UTC. A text diff shows only the root package name changed from `phoenix-turboquant` to `phoenix-turboquant-candidate`; the cause of the write was not independently established.

The execution contract forbids package-source writes. Therefore the source tree is not identical to the frozen treatment binding (87 of 88 package/harness file checks match; the sole mismatch is the candidate lockfile). The measurements and binaries remain preserved and internally parity-checked, but the attempt is **not promoted**, regardless of the small textual difference.

## Evidence index

- Finalizer: `evidence/execution-finalizer-v03.json`
- Frozen parents: `evidence/treatment-manifest-v03.json`, `evidence/domain-manifest-v03.json`, `evidence/premeasurement-bindings-v03.json`
- Correctness: `evidence/receipts/verification-v03.json`
- Timing: `evidence/raw/timing-v03.jsonl`
- Allocations: `evidence/raw/allocations-v03.jsonl`
- Lifecycle: `evidence/raw/lifecycle-v03.jsonl` and `evidence/artifacts/lifecycle-v03/`
- Phase diagnostic: `evidence/raw/phases-v03.jsonl`
- Process memory: `evidence/raw/memory-v03.json`
- Release tests: `evidence/receipts/test-run-release-candidate-reference-v01.json`
- Debug allocation attempts: `evidence/receipts/allocation-repeat-v01.json`

**Next clean-run requirement:** use a fresh run identity, freeze the corrected candidate lockfile before any build or test, then build with `--locked` on the declared D: target and write measurements to new immutable paths. Do not reuse or relabel this V03 attempt as a promotable run.
