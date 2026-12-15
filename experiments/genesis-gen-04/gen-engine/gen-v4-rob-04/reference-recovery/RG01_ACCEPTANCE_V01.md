# RG01 reference acceptance · ROB04-NATIVE-W1H32-R0-RG01

Status: **ACCEPTED** by owner directive (Round 3 RG01 decision). Bounded functional reference. Not historical byte identity.

Bound to (sha256):
- `reference-recovery/REBUILD_RECEIPT_V01.json`: adb1563e158817a0d7b8a70704175be57c54dd321bee6777ddc53dd51c4f0a88
- `reference-recovery/OBSERVED_SOURCE_MANIFEST_42.json`: f3986b4bf40f8b7c1070e9840a16759dee3c225690262149c008f1b0ec9fc442
- `reference-recovery/OBSERVED_IDENTITIES_PRE_REBUILD.json`: 0b0e00f5e6f91b83b4aac8ae41b22263d3b3913daece4df61dd6f15e7fe8ea73
- rebuilt `gen-golden.exe`: 13a09b2219417d2ef1dc976611ad47cca831f51cd98f9c32b6a306aecac33647
- `Cargo.lock` (parent, unchanged): d5b9e16816c2a5949c0e669e78690d950b936d53a6badfc5a7897d00aabd75a0
- Feature configuration: `w1_active` (implies `o1_compact`); no `idx_p*`; no default features.
- Index format: IDX-R0 (`NestedIdx`).

Accepted: bounded functional parity on the golden population, 7,120 of 7,120, zero mismatches.

Not claimed: historical byte identity of the source tree; historical executable identity (G0 record `99b9a286…` not matched); ROB-03A trace replay (unavailable).

Preserved unresolved: historical source-tree identity `eaff24f1…`; executable discrepancy; ROB-03A replay.

Historical hash-recovery investigation: closed. Record: `reference-recovery/PROCEDURE_RECOVERY_RECORD_V01.md`.

The G0 record is unchanged. The parent is not modified.
