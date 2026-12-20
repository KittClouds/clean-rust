# GF-05 Structural Repair Atlas v01

## Contract and result

V03 covers 18 directed weighted graph fixtures over six families and three roles, with 288 mutations. The reference is exact reachability plus nonnegative shortest distance; distances use checked u64 and explicit infinity. Candidate and reference were compared across 7,962,624 reachability pairs and 7,962,624 distance pairs. Independent Python BFS and heap Dijkstra report zero mismatches.

The dynamic graph uses a fixed vertex universe and exact mutation order. It is not typed-relationship entailment, evidence validity, or unrestricted semantic connectivity. The largest tested graph has 256 vertices and 1,039 edges.

## Implemented repair

- Insertion and weight decrease use exact Boolean/min-plus affected-region updates.
- Reachability deletion/increase uses complete reconstruction.
- For distance deletion/increase, tight-edge survival discovers affected source rows and exact Dijkstra reconstructs those rows.
- Candidate maintained output is checked against the exact reference; changed answers require no approximation.
- 141 deletion/increase steps repaired 5,942 rows out of 20,512 rows. Tightness discovery made 999,470 checks.

The per-generation all-pairs table is 1,114,112 bytes. The 256-vertex admission ceiling reflects the dense pair-state footprint and measured guard; it is not a general graph limit. Unknown or changed mappings require refusal or full rebuild.

## Economics

One-run aggregate candidate maintenance: 80,677,800 ns; reference reconstruction: 141,252,200 ns; witness validation: 5,263,200 ns. This excludes a full production publication, I/O, broad timing distributions and external source resolution. Treat it as a synthetic observation, not an admission guarantee.

See the raw receipt for per-edit timings, hashes, affected pairs, and exact witnesses. Failed attempts and corrected lineages remain in GF05-FAILED-ATTEMPTS-V01.
