# Stage 0 · Open-generation allocation check

**Disposition:** `OPEN_GENERATION_ALLOCATOR_CHECK_COMPLETE__FULL_FILE_HASH_BUFFER_REMOVED__PEAK_UNCHANGED`

This isolated check compared the existing `fs::read` integrity-hash path with a temporary 64 KiB streaming SHA-256/BLAKE3 implementation. It opened the same scratch generation in a small probe process, verified the generation manifest, held the loaded generation briefly, then dropped it. The live gateway, Library queue, and production binaries were not used or changed.

## Scope and method

- Generation: `live-20261202T085007880Z`, 10,002 spans; scratch store `refresh-store-v2`.
- Current-pointer manifest SHA-256: `d82137e36d49a4f66659dd8c7125ec4978a366db7ee37cf0049b8342d86aa1d1`.
- The allocator wrapper counted requested Rust global-allocator bytes. A separate sampler captured process Private Bytes and Working Set at 25 ms intervals.
- Probe build: Cargo `dev` profile, unoptimized, using the existing external target at `D:\phoenix-target-overgraph\debug`. This is an allocation diagnostic, not a release performance benchmark. No ONNX model or embedder was loaded, and no retrieval queries were run.
- The original and streaming runs both opened and verified every artifact against the manifest's SHA-256 and BLAKE3 values.

## Results

| Measurement | Original `fs::read` | 64 KiB streaming | Change |
|---|---:|---:|---:|
| Cumulative requested Rust allocation during open | 486,408,064 B | 328,736,142 B | **−157,671,922 B** |
| Live requested Rust allocation after open | 174,772,676 B | 174,772,681 B | +5 B |
| Peak requested Rust allocation during open | 259,681,014 B | 259,681,019 B | +5 B |
| Peak process Private Bytes | 293,466,112 B | 292,843,520 B | −622,592 B |
| Private Bytes while generation was held | 224,002,048 B | 223,383,552 B | −618,496 B |

The generation contains 11 files totaling **157,677,985 B**. The reduction in cumulative allocations is only **6,063 B** below that total, consistent with eliminating the temporary full-file buffer for each hashed artifact. The largest file is `wild02_graph.phxw2` at **67,961,766 B**.

Streaming hashing therefore removed about **150.4 MiB of cumulative allocation churn**, while the observed loaded-generation size and open-time peak were unchanged within a few bytes at the allocator counter and about 0.6 MiB at the process sampler. It is a useful churn reduction, but it did **not** lower the memory peak in this isolated open-generation test.

During the original run, peak requested heap was about **247.6 MiB**, versus **166.6 MiB** still requested after open: roughly **80.9 MiB** of temporary requested allocations were gone by the time the generation was fully loaded. The process Private Bytes peak was about **279.8 MiB** and fell to about **213.6 MiB** while the generation was held. After dropping the generation, requested live heap returned to its pre-open baseline within 684 B, and process Private Bytes settled near 4–5 MiB in the standalone helper.

## What this establishes

The earlier **103.64 MiB** owned-capacity inventory was measured on a different 9,957-span generation and used structural estimates. The new allocator count of **166.6 MiB** on this 10,002-span generation indicates that the old estimate does not account for all requested Rust heap; it does not by itself identify which field or allocator layer owns the difference. The roughly **47 MiB** between held-process Private Bytes and requested Rust heap also remains unattributed and includes process/allocator state outside the wrapper's requested-byte count.

The streaming-hash candidate passed the generation's exact SHA-256/BLAKE3 manifest verification. It did not alter retrieval or query semantics, but no query-parity run was performed because this probe only opened `LoadedGeneration` directly. The original source was restored byte-for-byte after the candidate run.

The unchanged peak means full-file hash buffers were not the dominant open-generation peak for this test. The remaining peak is somewhere inside the broader load interval. `open_generation` verifies files first, then loads the snapshot and starts the embedding/TQ, QPS, and WILD-02 loaders concurrently. The current measurement did not attribute peak bytes to those sub-stages, so concurrent reconstruction is a candidate for the next isolated measurement, not a confirmed cause.

## Code seam tested

Before, hashing allocated a buffer equal to the file size:

```rust
let bytes = fs::read(path)?;
let sha256 = sha256_hex(&bytes);
let blake3 = blake3::hash(&bytes);
```

The temporary candidate fed both hashers from one fixed-size buffer:

```rust
let mut buffer = [0u8; 64 * 1024];
loop {
    let read = file.read(&mut buffer)?;
    if read == 0 { break; }
    sha256.update(&buffer[..read]);
    blake3.update(&buffer[..read]);
}
```

The full candidate patch is preserved at [streaming-digest-entry.patch](diagnostics/streaming-digest-entry.patch). The allocation probe source is preserved at [stage0_open_alloc.rs](diagnostics/stage0_open_alloc.rs).

## Attempt record and boundary

- An initial launcher attempt used the wrong Cargo output path and did not start a process. It read no generation data. The corrected probe path was `D:\phoenix-target-overgraph\debug\debug\examples\stage0_open_alloc.exe`.
- The first valid baseline had one process sample classified at the drop boundary; allocator totals were retained. A second baseline corrected phase labeling and produced the same allocator totals.
- The streaming candidate was run once after that baseline. Its manifest checks all passed.
- No allocator change, source optimization, query behavior change, or live service change was retained.
- The stale Library queue was not investigated or modified. The separate Stage 0 scratch-folder cleanup remains blocked by the execution tool policy; the 1.37 GB scratch directory still exists.

## Next measurement

Measure peak allocations by the existing snapshot, embedding/TQ, QPS, and WILD-02 open sub-stages, including their overlap. Then compare the isolated concurrent loader path with a sequential diagnostic path while checking the same manifest and retrieval output. Do not spend a change on small lookup maps or the 1.94 MiB TQ2 mapping based on this evidence.
