# PH-00 · Owner decisions (append-only addendum)

**Campaign:** pharos-ph00-cartography-v01 · **Applies to:** `PHAROS-NATIVE-CONTRACT-V01.md` §13 and `PH00-CARTOGRAPHY-OF-IDENTITY-V01.md` §2.

This addendum records owner decisions taken after the PH-00 contract was frozen. The frozen contract and cartography are not edited. Their hashes remain those registered in the Library and listed in `PH00-SOURCE-INVENTORY-V01.json`.

## Decided

**O-5 · Which "Memory Ascent" (decided 2026-12-07).** "Memory Ascent" means the experiments line `experiments/memory-ascent-*`: the BC1 persistence and gateway line (BC1-01, BC1-02, BC1-03 and the numerical successor) and the II line (II-02A to II-02D, First Breath). The Phoenix V3 memory crates (`phoenix-memory-*`) are not part of Memory Ascent for Pharos PH-01 onward. They are a Phoenix-side consumer lineage, and Pharos meets them through the consumer requirements in contract §8 (C1 to C3).

Effect on the contract: Authority B (Memory Ascent store) is the Memory Ascent authority. Authority C (Phoenix V3 memory ledger) is a consumer authority, not part of the Memory Ascent boundary.

## Still open (not decided here)

- O-1 · Canonical merge path (registry folds versus coordinator decisions).
- O-2 · Envelope limits (256-byte surface key versus 512-byte registry limit; 64-alias cap).
- O-3 · Whether Memory Ascent gains merge and withdrawal representation.
- O-4 · Ownership of the F1 fix and its test in the Phoenix repository.
- O-6 · Whether occurrence views are persisted or derived.

## Status

PH-01 is not started. O-1 and O-2 remain open, and the PH-01 readiness note in the cartography (§10) names them as blocking.

No Library registration was made for this addendum. If it should be registered, that is a separate routine run.
