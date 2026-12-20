# Memory Ascent II-02A · Vector Anatomy

**Identity:** `MEMORY-ASCENT-II-02A-V01`  
**Execution:** `II-02A-DEV-V03`  
**Date:** 2026-12-04  
**Disposition:** `II_02A_VECTOR_ANATOMY_COMPLETE__READY_FOR_PERSISTENT_GEOMETRY`

## Scope and source identity

The current implementation is the local clean-room crate at `rust-native/phoenix-spikes/phoenix-turboquant`, paired with `phoenix-native/crates/phoenix-memory-embeddings`. The source files and dependency manifests are individually SHA-256 pinned in `II-02A-EVIDENCE-MANIFEST.json`. The relevant tracked source directories had no local modifications during this investigation. The experiment workspace is isolated at this directory; its Cargo target is a junction to `G:\memory-ascent-ii-02a-target`. No model or inference runtime was loaded, no legacy data was ingested, and no parent or production path was modified.

The default TurboQuant feature set is model-free. Embedding-runner, embedding-qualification, frozen-gate, and corpus-census are opt-in features; the runner and gate features can bring in model/chunker dependencies, but were not enabled. This probe used precomputed deterministic vectors.

## Actual numerical mechanism

This is a bounded TurboQuant-style implementation, not the paper's `TurboQuant_prod` construction. Its present path is:

1. Validate finite `f32` input, then normalize each source vector internally while retaining a per-vector scale.
2. Apply a deterministic two-round signed permutation and block Walsh–Hadamard mixing transform. No dense rotation matrix is stored. For dimension 768 the transform block is 256.
3. Quantize transformed coordinates with a generated Lloyd–Max scalar codebook based on the high-dimensional normal approximation. The codebook is regenerated from bit width and dimension; its contract hash is checked on open.
4. Pack 2-bit or 4-bit coordinates, transposed in blocks of eight vectors; store IDs and one `f32` scale per row.
5. Rotate/prepare each query, scan packed codes through the scalar or AVX2 lookup/accumulate kernel, apply row scales, and select top-k using reusable scratch. At the tested host `Auto` resolved to AVX2. Rayon policy is selected by the implementation's population/format dispatch.
6. Optionally rerank candidates against exact `f32` vectors. Exact reranking indexes the dense slab by candidate row; it does not read a sparse set of exact rows through a provider API.

The scale correction is a repository-specific RaBitQ-style length correction, not the residual-norm construction in the paper's product variant. The README itself characterizes the method as closest to the paper's MSE path plus practical implementation ideas. No new quantizer or scoring mode was introduced.

The tested scoring contract is dot product over normalized source vectors and normalized precomputed queries. The underlying exact reference in this probe uses independent `f64` dot products; the crate's exact comparator and reranker use `f32` scalar/AVX2 arithmetic. A cosine interpretation is equivalent here because the tested query and source vectors were normalized. These tests say nothing about embedding semantic quality.

## Physical representation and open path

### Exact embedding page (`.phxe1`)

`PHXEM001`, version 1, stores a header, fixed-layout row records, and a dense `f32` vector slab in 64-byte aligned sections. Row records include subject/source IDs, source content hash, vector start, source byte start/end, ordinal, dimension, kind fields, and flags. The reader maps the file read-only, checks structural bounds and expected metadata, hashes the full row and vector sections, casts validated bytes to borrowed typed slices, and validates row layout and normalization. It does not reconstruct a second vector slab, but opening verifies by traversing the full sections.

### Quantized sidecar (`.phxq1`)

`PHXTQ001`, version 1, uses a 512-byte header and 64-byte aligned ID, packed-code and scale sections. The header binds the sidecar to source-artifact, generation, source-set, model identity, model asset and embedding-configuration hashes, and records quantizer/rotation/codebook and section digests. The writer uses a create-new temporary file, syncs it, then renames into place. Reopening maps the sidecar read-only; validates header, bounds, expected authority hashes, regenerated quantizer contracts, section digests, IDs, scales and padding; then exposes borrowed views into mapped codes/IDs/scales. Search scores directly from those packed mapped bytes.

The codebook and rotation arrays are not saved as full arrays in `.phxq1`; they are regenerated on open and checked against hashes. Reopen therefore incurs small owned transform state and a full content verification pass. Mmap avoids a full application-level sidecar copy; it does not mean lazy, unchecked, or zero-I/O activation.

### Format portability

The quantized header fields are explicitly little-endian, but the scale array is currently written/read by casting native `f32` bytes. The exact embedding page stores `repr(C)` POD headers/rows and vector bytes through native casts. The verified implementation therefore has a little-endian x86_64 execution record here, but the two formats do not establish a portable cross-endian serialization contract. Keep this explicit when defining long-lived Memory Ascent artifacts; do not imply the current format is architecture-neutral.

## Supported limits and controls observed

- Quantized format: 2 and 4 bits only; dimension must be nonzero and divisible by 8. Quantized implementation limit is 16,384; paired `.phxe1` writer/reader limit is 4,096, so the current combined path is bounded by 4,096 dimensions.
- The numerical probe used 768 dimensions, 256 and 4,096 rows, four deterministic vector geometries, two bit widths, 32 queries per case and top-64 candidate generation.
- Probe integrity controls rejected an invalid dimension, a non-finite vector, a mismatched authority binding and a modified code section. Repeated within-process output was deterministic.
- The fresh-process receipt opened all 8 exact pages and 16 quantized artifacts and matched 16/16 output digests.
- The current exact page and quantized artifact are separate files in the historical implementation. No SQLite or Memory Ascent persistence integration was exercised.

## Historical evidence kept distinct

Earlier Phoenix-HYBRID-01 evidence is useful but is not the result of this probe. `FROZEN-GATE-2026-08-10.md` reports a frozen 5,037-row, 1,751-query, three-dataset reviewed benchmark: 2-bit top-10 recall@64 99.9943%, 4-bit 100%, exact top-1 after rerank 100%, and p95 0.3119/0.3388 ms versus 0.4493 ms exact. Deployment remained blocked because audited production query-log rows were zero. The later H0-SCALE DEV report evaluated 5,040 spans and 28 development queries; 2-bit/4-bit rerank-64 recovered all exact top-10s and reported p50 0.253/0.330 ms versus 0.405 ms exact. Those are source-reported historical benchmark results, not fresh confirmation of the present crate source or real production retrieval.
