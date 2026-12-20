# ASSAYER-LINEAGE-RECONCILIATION-V01

Successor: `genesis-foundry-i-b-assayer-return-20261205-v01` · Predecessor: `genesis-foundry-i-casting-20261205-v01` (CASTING_PARTIAL, preserved unmodified)
Machine-readable receipt: `receipts/ASSAYER-LINEAGE-RECEIPT-V01.json`

## 1. Result

| Item | Result |
|---|---|
| Protected Casting source copied into the successor | 50 of 50 workspace files byte-identical (SHA-256) |
| Parent source release manifest (Slipstream) | Identity verified: file SHA-256 `7cb07ee4…912ca2` equals the value cited by the Casting delta inventory |
| Polish release manifest (Slipstream's parent) | Located at `reference/parent-reports/POLISH-RELEASE-MANIFEST-V01.json`; SHA-256 `e063452…d4a7` equals the Slipstream manifest's `parent_release_manifest_sha256` |
| Parent source files | Slipstream workspace has 48 files; the Casting parent snapshot has 48 |
| Modified-file correspondence | 9 of 9 modified files: recorded parent SHA-256 equals the Slipstream workspace file |
| Cargo.lock | `1ea7a9a6…f146` in both the Slipstream workspace and the Casting parent |
| Candidate delta inventory (`2e32d069…4f6b`) | **Document not recovered.** The digest is asserted by the Slipstream release manifest and four Slipstream Library records. No file in the Slipstream folder hashes to it (477 files under 64 MB hashed). |

## 2. Classification (directive §6.1)

The missing item is **a missing inventory document**. The source snapshot is present and matches the recorded parent hashes, so this is not a missing snapshot, a genuinely different lineage, or a mismatched parent digest. A differently serialised inventory of equivalent source cannot be ruled in or out without the original generator, which is not in the local evidence.

I did not substitute another digest for `2e32d069…`. The Casting's original claim, that the candidate delta identity is verified, remains unestablished.

## 3. Consequence for C-G0

C-G0 cannot be closed by this evidence alone. The alternative correspondence basis is the file-level parent verification above. Under directive §6.1 that basis **requires owner adjudication** before C-G0 may be considered closed. C-G0 remains **PARTIAL** pending that decision.

## 4. Release and registration correspondence (directive §6.2)

Two Casting reports changed after `RELEASE-MANIFEST-V01.json` was generated and after their Library registration. Both edits were corrections, and both are recorded in `ASSAYER-RELEASE-CORRESPONDENCE-V01.md`. The other 276 manifest entries still match. The append-only supplement preserves both the pre-correction and current identities.

## 5. Not established

- The original inventory document and its generator.
- Any claim that the successor's candidate delta matches `2e32d069…`.
