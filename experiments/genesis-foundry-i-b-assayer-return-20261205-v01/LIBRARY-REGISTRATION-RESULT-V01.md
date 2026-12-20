# LIBRARY-REGISTRATION-RESULT-V01

Written after the Library registration. This file is not in the registered artifact set. `reports/ENGINEERING-CLOSEOUT-V01.md` is unchanged, so its registered hash (6df10bb5...) still holds. Its section 7 "pending" line describes the state at registration; this file records the outcome.

Registered disposition (in the run summary): CASTING_ASSAYER_PARTIAL. Review: AI-only. Retention: metadata-only. Evidence is proposed; registration does not verify, promote or authorise use.

## Successful run (a002)

| Field | Value |
|---|---|
| Run key | research:run:genesis-standalone:casting-assayer-return-v01-20261205:a002 |
| Status | succeeded (status history: planned, then succeeded) |
| Attempt | 2, retry_of a001 |
| Authority status | proposed |
| Artifacts submitted | 57 manifest entries, 56 distinct content hashes |
| Artifacts read back | 56; every read-back sha256 equals the local file hash (56 of 56) |
| Write receipts | run registration at graph_revision 8796; status transition at graph_revision 8859 |

Not linked under its own label: `receipts/economics/ps-economics-run2.done`. It is 9 bytes, sha256 8947c53e84b1a1da9634cf352398722dbcf2c19b269af4411fdeababcfd57293, byte-identical to `receipts/economics/ps-economics.done`, which is linked. The Library deduplicates artifacts by content hash.

## Incomplete earlier record (a001)

Run key `research:run:genesis-standalone:casting-assayer-return-v01-20261205:a001` was created with status `planned` (written_ms 1796515391494) and never moved to a terminal status. The CLI has no status-transition command. It holds 50 linked artifacts. It was not overwritten or deleted.

The six artifacts missing from a001 are the code files (`scripts/assayer_verifier_v02.py`, `scripts/Invoke-CastingBoundedCargo.ps1`, and four `workspace/crates/genesis-core/src` files). The stored a001 submission carried them with artifact_class `source`. a002 registers them as `artifact` and links them. The cause of a001's incomplete status is not confirmed. a002 is linked to a001 by retry_of, not by status.

## Earlier attempts (registered in the prior session, unchanged)

- `casting-assayer-return-v01-failed-prefix-stress:a001`: failed
- `casting-assayer-return-v01-failed-default-build-cfg:a001`: failed
- `casting-assayer-return-v01-aborted-dense-golden:a001`: aborted

## Notes on the Library's behaviour

- A shared-content artifact keeps the `source_uri` of the first registration. The empty `receipts/stress/cr03b-diagnostics-stress-v01-after.log` shows an unrelated empty file's path as its `source_uri`. Its `canonical_path` is correct.
- The run's read-back object has no top-level status field. Status is at `metadata.status`, with `metadata.status_history`.

## Open items

As listed in `reports/ENGINEERING-CLOSEOUT-V01.md` section 8, unchanged by registration.
