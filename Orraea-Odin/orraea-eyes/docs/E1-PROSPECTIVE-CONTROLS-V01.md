# E1 prospective controls amendment

Attempt `orraea-eyes-e1-a002` uses new deterministic local controls for the
cooperative bus, transcript guard, weighted refinement cut, Constellation
allocation, and selective-search path. All outputs use new artifact identities.

## Historical lineage boundary

The DE01 report records that the historical complementary-family archive was
never recovered or replayed. This is a permanent lineage note for this attempt.
No recovery work is required. E1-a002 does not reconstruct the archive, replace
it under the old identity, or claim to reproduce its reported 57/128 result.
The new 128-case bank tests the abstract cooperative-certification property
under a prospective fixture definition and a separately hashed output.

There is no incumbent timing comparison or bakeoff in E1. The E1 cut, search,
allocation, and zero-allocation checks are correctness and systems measurements
of this new implementation. They are not framed as a race against a historical
engine.

## Frozen prospective fixture definitions

The cooperative bank contains 128 cases, with case IDs 0–63 constructed as
complementary interval evidence and 64–127 as unresolved controls. Each case
contains two independent source headers and the same four candidate identities.
Each individual lane must fail to certify the top-2 set. The joint interval
intersection must certify all 64 complementary cases and none of the controls.
Candidate ID is the deterministic tie-break at an exactly touching interval
boundary. The fixture generator and reference checks are in `eye_bus/` and
`oracles/verify_e1.py`.

The cut bank contains 576 deterministic bipartite graphs up to 8×8. Its xorshift
seed is `0x9e3779b97f4a7c15`; the native fixed-storage Edmonds–Karp solver is
checked independently by enumerating all left-side subsets and deriving the
forced right-side cover. This tests exact minimum cost, cover validity, and
input-generator reproducibility.

The Constellation controls cover a cyclic three-lane complementarity matrix, a
redundant clone, and a two-lane restricted simplex. The independent oracle
checks analytic optima and leave-one-out deltas. The 50,000-item search control
is split across four lanes and uses unique IDs with deterministic integer-valued
scores. The independent full-sort oracle checks the merged top-10 and lane
provenance. A duplicate-entity control checks canonical deduplication while
retaining the best occurrence. Warm zero-allocation checks use 1,000
caller-owned four-lane workspace queries.

These synthetic controls establish only implementation behavior on their stated
fixtures. They do not restore the historical archive or qualify real retrieval
performance. No observer or external model contact is used.
