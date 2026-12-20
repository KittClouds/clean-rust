# GENESIS FOUNDRY I · The Casting · Developmental Release

Attempt `genesis-foundry-i-casting-20261205-v01` · Directive `GENESIS-FOUNDRY-I-CASTING-V01` · 2026-12-05

**Terminal disposition: `CASTING_PARTIAL`.** See `reports/CASTING-ENGINEERING-CLOSEOUT-V01.md`.

**Authority status: proposed developmental evidence only.** This release does not promote any candidate, does not replace GNRF v1 (which remains the canonical production format), does not make Slipstream the default, and does not authorize production use or live application integration.

## What this release contains

| Path | Contents |
|---|---|
| `VERSIONED-SOURCE/workspace/` | The isolated successor source: the GNRF v2 writer, owned decoder, native API and tests. 50 files, byte-identical to the attempt workspace. |
| `LOCKED-DEPENDENCIES/Cargo.lock` | The locked dependency file. SHA-256 `1ea7a9a6…f146`, equal to the inherited Slipstream lock. |
| `REPRESENTATIVE-ARTIFACTS/` | GNRF v1 and v2 artifacts for S01 (150 documents) and LONGPROSE (101 documents). The SCALE100K artifacts are not copied; their hashes are in `RELEASE-MANIFEST-V01.json`. |
| `VERIFICATION-TOOLS/` | The independent Python verifier and its controls, the economics and passport extractors, and the supervised execution wrapper. `reference/scripts/` holds the inherited v1 verifier the independent verifier imports. |
| `SUPPORTED-CONFIGURATIONS.md` | Profiles, formats and qualification status |
| `REPRODUCTION.md` | Steps to rebuild, re-verify and check the release |
| `RELEASE-MANIFEST-V01.json` | SHA-256 and byte length of every release file, report, receipt, inheritance file and measurement |

Reports, receipts and inheritance packages are in the attempt root: `reports/`, `receipts/`, `inheritance/`.

## What this release is not

- **Not a serving interface.** `genesis-refinery-golden` is a verification executable. It writes retained artifacts and checks them against the golden suite. It is not a production server, and it does not serve queries.
- **Not direct mapped serving.** No borrowed or memory-mapped execution is provided or qualified.
- **Not a complete SCALE100K verification.** The full independent validation at SCALE100K did not complete. The SCALE100K comparison was comparison-only.
- **Not a million-document result.** The 1M population was not executed.
- **Not a bounded-staging result.** C2 is not established.

## Known defects carried in this release

- `NativeIndex::capabilities()` reports format version 1 for v2-opened indexes (R-01).
- One new test is unstable under parallel Slipstream-feature execution (R-02).

The full list is in `reports/CASTING-NEGATIVE-AND-RESIDUAL-LEDGER-V01.md`.

## Identity

- Format: GNRF0002 (`GNRF0002` magic, version 2, 40-byte superheader, two 72-byte directory entries).
- Logical generation identity is unchanged from GNRF v1. Physical artifact digests differ by format (see `reports/CASTING-CANONICAL-LOGICAL-COMPARISON-V01.md` §3).
- Review label: AI-only. No human adjudication has occurred.
