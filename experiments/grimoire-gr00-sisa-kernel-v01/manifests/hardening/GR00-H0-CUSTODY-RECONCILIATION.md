# GR-00 SISA-K0 · H0 custody reconciliation

Authorization: `OWNER_GO__GRIMOIRE__GR00__PRETERMINAL_HARDENING`
Scope of this note: the state of the experiment before any hardening code change. It records what is
verified, what is historical, and what custody limits remain. Nothing here is a terminal result.

## 1. Commits verified

| Commit | Content | Check |
|---|---|---|
| `12afd463` | GR-00 SISA-K0 v02 development checkpoint (HOLD) | present on `lab-snapshot-2026-12-06` |
| `c4e86049` | GR-00 v02: record checkpoint commit in matrix CT-01 | present; HEAD at the start of H0 |

Baseline: `runs/h00-a001` runs the workspace test suite at the H0 starting tree and exits 0.

## 2. Historical records (preserved, not regenerated)

| Record | Status |
|---|---|
| `manifests/GR00-V02-SOURCE-MANIFEST.json` | Historical v02 manifest (64 files at regeneration). Not modified by H0. Excludes matrix, readiness and manifests by design. |
| `manifests/GR00-V02-SOURCE-MANIFEST-VERIFY.json` | Working-tree copy now holds the output of attempt `runs/h00-a003` (`pass: false`, 9 files outside the old manifest). The HEAD version is the prior record and remains in git history. Both are kept; neither is replaced. |
| `manifests/GR00-V02-FIXTURE-MANIFEST.json` | Historical. Unchanged. |
| `GR00-K0-COMPLETENESS-MATRIX-V01.json` | Matrix with v02 fields and CT-01 correction (`c4e86049`). Outside the v02 manifest scope by design. |

## 3. Hardening snapshot (new)

- Generator: `scripts/hardening_manifest.py make`, run as attempt `runs/h00-a004`.
- Output: `manifests/hardening/GR00-H0-SOURCE-MANIFEST.json`, 91 files.
- Scope: contracts, reference, scripts, receipts, fixtures, workspace (excluding `target/`), `runs/`, and root `GR00-*` files (including the matrix, readiness note and `GR00-PRETERMINAL-HARDENING-CONTRACT.md`). `manifests/` is excluded because it holds this snapshot.
- Verification: attempt `runs/h00-a005`, output `manifests/hardening/GR00-H0-SOURCE-MANIFEST-VERIFY.json`, `pass: true`, 0 hash mismatches, 0 missing files. Four files were added after the snapshot (the `runs/h00-a004` outputs). They are reported as `files_added_since_snapshot` and do not fail the check, because attempt directories are append-only.
- Why a new generator: the v02 generator writes to fixed v02 paths. The hardening snapshot must not overwrite them.

## 4. Library record reconciliation (six GRIMOIRE research-run records)

| Record | Local source | Status |
|---|---|---|
| v01-era differential attempt 1 | `manifests/library/LIBRARY-MANIFEST-A001-FAILED.json` | failed (reference CRLF line endings) |
| v01-era differential attempt 2 | `manifests/library/LIBRARY-MANIFEST-A002-SUCCEEDED.json` | succeeded, dev scope, HOLD |
| v02 defect injection attempt 1 | `manifests/library/LIBRARY-MANIFEST-V02-DEFECT-A001-FAILED.json` | failed |
| v02 defect injection attempt 2 | `manifests/library/LIBRARY-MANIFEST-V02-DEFECT-A002-FAILED.json` | failed |
| v02 development gate attempt 1 | `manifests/library/LIBRARY-MANIFEST-V02-GATE-E-A001-SUCCEEDED.json` | recorded as incomplete in the sanitized record (`attempt_status: incomplete`); the Library title still says SUCCEEDED. The record cannot be edited through the CLI and is retained. |
| v02 development gate attempt 2 | `manifests/library/LIBRARY-MANIFEST-V02-GATE-E-A001-SUCCEEDED.json` (retry) | succeeded, complete retry of attempt 1 |

The sanitized registration record is `manifests/library/LIBRARY-REGISTRATION-SANITIZED-V02.json`. It covers the four v02 records. The two v01-era records are reconciled here from their own manifests.

Known inconsistency to carry forward: gate attempt 1's Library title says SUCCEEDED, but the attempt was incomplete. This is retained as an uncorrected historical fact. Future records must not repeat it.

## 5. Custody limitations (stated, not repaired)

1. **Overwritten defect-injection receipts.** The first two defect-injection receipt files were replaced in the working tree by a later passing run. Their bytes are not reconstructed and must not be presented as originals. The only surviving evidence of their content is the SHA-256 and metadata in the two failed Library records.
2. **Matrix copy in the Library.** The matrix registered with the gate attempt predates the CT-01 correction (`c4e86049`). The corrected matrix is the working-tree file and is in the H0 snapshot. The Library copy is not updated.
3. **Ledger registered before its own update.** The exposure ledger registered as an artifact of gate attempt 2 is the pre-registration version (its `library_writes` reads pending). The on-disk ledger was updated afterward. Recorded in the sanitized record's `ledger_note`.
4. **No credential or machine identity.** No credential was read, printed or stored. Machine and user fields are excluded from manifests and attempts by the runner (`<home>`, `<experiment>` substitution).
5. **Scratch outputs are not evidence.** Scratch outputs under the session scratchpad (replay logs, identity-bearing CLI output) are not repository content and are not copied into it.

## 6. Disposition

H0 custody is reconciled to the limits above. The hardening scope is snapshotted and verified. No push, merge or tag has been performed. No K1, K2, GR-01 or cross-project change is part of this note.
