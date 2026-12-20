# TR01-GF03-SCIENTIFIC-HANDOFF-V01 · Terminal handoff, Greenfield III

Campaign: thist-tr01-gf-03-moving-forest-v01 (Greenfield III, The Moving Forest). Scientific base: f307b8d4e780568a1b9c48a97723da12ff8633cf.

Status: closed as an evidence package; no promotion. Lifecycle: proposed. Qualification: HOLD. Review: AI-only exploratory evidence, not human-adjudicated, not independently verified.


## Findings (within the stated scope)
1. Frame contracts: the GF02 edge is an O+ reflection on the 6,637 non-e1 edges and SO+ on the 1,850 e1 edges. The sign gauge makes all 8,487 edges SO+ with no measured pair-distance change.
2. Collinear composition: the rapidity compile passes every collinear case (max relative error 4.40e-08 at q = 0.5); the p-chart compile fails from n = 16.
3. Enclosures: outward-rounded FP64 intervals never excluded the exact value (0 and 0 failures).
4. Adaptive precision: the naive rule is unsound (3 silent wrong results); the conditioning-aware rule had 0.
5. Real tree: the GF02 aggregate distortion is reproduced to 1.11e-15; pairwise parity is not established.
6. Mutation: 500 accepted moves and 3,000 refused attempts with 0 violations; rollback exact; no dependency-rule violation.

## Mechanisms: supported, rejected, unresolved
- Supported: rapidity-space collinear composition; sign gauge to SO+; transactional relocation with dependency invalidation; conditioning-aware precision escalation (within its stated limits).
- Rejected: the p-chart merge for collinear composition; the naive two-precision rule as a certificate; the naive norm for distances above about 355.
- Unresolved: the scientist's reference values (archive not admitted); pairwise parity with GF02 on real trees; the general rigid-isometry clause; the scientist's invalidator counts.

## Violations and deviations
Recorded in `TR01-R02-NEGATIVE-RESULTS-LEDGER-V01.md`. No protected evaluation, production change, promotion, remote push or merge occurred.

## Resource totals (wall-clock, one machine)
13 steps; total 149.3 s; all exit codes zero: True. Details in `receipts/RESOURCE-RECEIPTS.json`. Peak memory is recorded per step there.

## Preservation and custody
- Branch: `thist-tr01-gf03-snapshot-2026-12-13` (local only; not pushed; not merged).
- Base: `f307b8d4e780568a1b9c48a97723da12ff8633cf`.
- Scientific commit: `33b8aa3b87e9a2f425cf2f5756126c133f95ad3a`; tree `cb72cde86b5654f60060978e497c370a4686135e`.
- Preservation manifest SHA-256: `68a576981c693bebb8d649f48bde3b416b7052b55d2247b35d2c72f018fa0a55`.
- Base clarification: `receipts/BASE-CLARIFICATION.md` (the isolation receipt's sentence about checkout HEAD is superseded; the base is an ancestor of HEAD, not HEAD).
- External data custody: `manifests/EXTERNAL-DATA-CUSTODY.json` (D: root, not in git).
- Blocker: the scientist archive is not on this machine (see the exact-reference deliverable).

## Library registrations (ORRAENIX Workbench R02, metadata only)
- a001: revision `r-orraenix-a94c01997f3be2d5f239d93b30397482d243dd084675426f5b42c0f8f688f25a`; digest `84f0ac9b3ef6a39919019bbd3dbecdc7088c77561976a8657f0e617cb4f60c9b`; readback equal: True; digest equal: True
- a002: revision `r-orraenix-185e0535c779aeed0ebf3448a02e3bf035b06ca9b7fc6bd5c5f9dee767fda43f`; digest `823b74d2738d7881cdb292a69122e59652504907e65d91aa21f1ba3d9bce0dbf`; readback equal: True; digest equal: True
- closeout_a003: revision `r-orraenix-b6f62443f4351bd36c251835bf66775a14647ec7e0bc1054e6b32a97f88df49c`; digest `12837e8b44fd9029ec9432cadedf9668eef668eaac34a9dcbaa7738b1b5811ec`; readback equal: True; digest equal: True

## Disposition
Closed as an evidence package. Qualification HOLD. This handoff authorises no successor campaign. Independent scientific verification is outstanding. Promotion, production use, remote push, merge or a successor run need separate authority.
