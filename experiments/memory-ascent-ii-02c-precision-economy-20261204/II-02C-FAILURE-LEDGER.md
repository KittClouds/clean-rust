# II-02C · Failure and Deviation Ledger

All attempts have distinct run identities. The measured v04 candidate does not overwrite earlier failed candidates or receipts.

| Attempt | Classification | Failure or result | Repair and preserved evidence |
|---|---|---|---|
| v01 | Pre-existing workspace state | An earlier v01 directory was present and left untouched. | No files overwritten; v02 used for the first new attempt. |
| v02 | Implementation defect | C0 publication reused `exact-v1`; BC1 correctly rejected the globally unique revision identity. | Revision identities were made generation/geometry-specific. Frozen executable, partial SQLite, candidate traces and failure receipt preserved. Failure receipt SHA-256: `98cfb0d7736f203e48b88c4444afa5bc5b4edba7740c7f57fe9b3d33675bd04c`. |
| v03 | Instrumentation/assertion defect | Replay validation incorrectly expected the API to return a zero-count original receipt on idempotent retry. The API returned the original committed receipt, consistent with its contract. | Read-only post-run database inspection showed 9 resources, 9 revisions, 8 relations and one commit. The corrected check compares committed counts before and after replay. Failure receipt SHA-256: `53ad8389944c643471a92b4bd717ce5b6834783f9af40474660391f6500cfce7`. |
| v04 | Bounded development completion | Frozen candidate executed; C0 7/7 controls passed; compressed-only retention and numerical replays passed. | Complete immutable run outputs and synthetic databases retained under `runs/ii-02c-dev-v04`. |

## Scope-preserving repairs

- v02 and v03 failures were repaired in new candidate versions; neither frozen attempt was edited to appear successful.
- The idempotency repair changed only the test assertion to match the existing persistence API behavior. It did not relax database semantics.
- C0 corruption controls operate only on disposable SQLite copies and restore the payload immutability trigger after controlled mutation.
- The integrity directory remained an optional work package; it did not gate precision or retention work.

## Resource and custody notes

- Compilation used one Cargo job and the experiment target on `G:`. The shared build target was not cleaned.
- No production data, live gateway, external service, model runtime, or owner-held GENESIS material was accessed.
- Synthetic SQLite and vector payloads remain local. The evidence manifest registers metadata and hashes only.
