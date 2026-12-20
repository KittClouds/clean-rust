# GENESIS GE-02 parity expansion · R02

Status: passed bounded representation and decoder cross-checks on the owner-selected r05 entity-v2 fixture. Development evidence only.

This is a follow-up to `genesis-standalone-ge01-ge02-ge04-r01`. It preserves that run and strengthens its GE-02 evidence without changing the selected fixture or production systems.

## Frozen input

`C:\phoenix-data\phoenix-library-shell-integrated-20261203-r05\graph-authority-v2\generations\0000000000000007-r1-rr2-g2-3b481353738b15c8-a1-n2-entity-v2.pgg2`

- SHA-256: `7a20f66d38de186dd37a9a2e210428189d71e2cbf207069d9495ec8b9a3d6b6b`
- Phoenix generation hash: `b36c5c8c4d393a9b3302961f9366a51f0916ef2646d977b77916d47af999dde5`
- Node mapping SHA-256: `82290f09a2bcbfe868102f2876153266861c75f4166ca18ff899c1d2d16d32a0`
- Review authority snapshot BLAKE3: `f5ea5fd17ee96822e203e7575021a1e12377e7430f534b8b76c084db29e09dce`
- 6,689 nodes; 3,790 structural edges; 642,880 source bytes.

## Expanded traversal parity

The run compares `GlobalEdgeScan`, transient CSR, and the immutable mmap sidecar. Each row compares the full status, edge count, discovered product-state count, and ordered-visit digest.

| Case | Starts | Edge budget | Edges examined | States discovered | Result |
| --- | ---: | ---: | ---: | ---: | --- |
| Single-root full traversal | 1 | 3,791 | 3,790 | 3,791 | Exact parity; exhausted |
| Multiple-start, four-state full traversal | 3,788 | 20,000 | 15,160 | 15,164 | Exact parity; exhausted |
| Multiple-start edge cutoff | 3,788 | 1 | 1 | 3,789 | Exact parity; edge budget |
| Multiple-start edge cutoff | 3,788 | 37 | 37 | 3,825 | Exact parity; edge budget |
| Multiple-start edge cutoff | 3,788 | 379 | 379 | 4,167 | Exact parity; edge budget |
| Multiple-start edge cutoff | 3,788 | 1,895 | 1,895 | 5,391 | Exact parity; edge budget |
| Multiple-start edge cutoff | 3,788 | 7,580 | 7,580 | 9,528 | Exact parity; edge budget |
| Multiple-start edge cutoff | 3,788 | 15,000 | 15,000 | 15,135 | Exact parity; edge budget |
| Frontier cutoff | 1 | 100 | 5 | 4 | Exact parity; frontier budget |

The multiple-start set includes each of the fixture's 947 structural source nodes with initial automaton states 0, 1, 2, and 3. `RotatingAutomaton` changes state based on the structural relation type. These cases now exercise meaningful partial traversal and the `(node, automaton_state)` visited key.

## Separate structural-page decoder cross-check

`Pgg2Fixture::open` now reads the pinned file bytes through a second, narrow wire decoder. It does not use Phoenix's `GenerationHeader`, `PageDescriptor`, `bytemuck`, or `VerifiedGraphGenerationV2` for this decode. It independently checks the pinned whole-file SHA-256, fixed v2 header fields, structural-page descriptor, bounds, record width, and payload BLAKE3; then it decodes the structural edge IDs, endpoints, and relation tags from little-endian bytes. The sorted result must exactly match Phoenix's typed-page decode or the adapter fails closed.

- Raw structural-page BLAKE3: `c6c92ae77c24a21b801d21f7a5c038caaa0b721a25bdd67e2ca312c8a2844522`
- Raw decoder vs Phoenix typed decoder: exact edge-list agreement.
- Unit checks: valid raw-page decode and rejection of a page digest mismatch.

This is independent implementation of one page decode against the same frozen v2 wire contract. It is not an independent source of graph truth, does not independently validate all 28 pages, and does not qualify semantic graph meaning. Global scan and CSR still share the validated edge set; the raw-page cross-check separately tests how that edge set was decoded.

## Measurement and verification

One release run used five warmups and 75 alternating rounds. Median full single-root traversal was 6,281 µs for global scanning, 1,344 µs for transient CSR, and 1,631 µs for the mmap sidecar. This is a directional single-fixture observation, not a broad performance claim.

- Full workspace tests: 95 passed, 0 failed.
- Frozen source modules: 13/13 byte-identical.
- W1-H / IDX-P1: 7,120 checked, 0 mismatches.
- W1-E / IDX-P1: 7,120 checked, 0 mismatches.
- Scoped Clippy for `genesis-coordinates`, `genesis-phoenix-adapter`, and `living-tms`: passed with warnings denied.
- Generated sidecar: 183,040 bytes; verified during the run, then removed. Only its digest remains in the earlier R01 receipt.

## Boundary

This expands the bounded GE-02 qualification and checks one structural-page decoder seam. It does not promote the adapter, establish semantic correctness, prove source completeness, change the frozen `genesis-core` API, or switch any production path. The `.pgg2` payload and generated sidecar are not retained or uploaded.
