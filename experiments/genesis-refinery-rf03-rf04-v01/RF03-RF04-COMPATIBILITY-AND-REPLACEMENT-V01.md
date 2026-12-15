# GENESIS Refinery RF03/RF04 — compatibility and replacement contract

## Incumbent preservation

RF0102 remains intact under `reference/rf0102-v01`, with a separately retained measured executable and GNRF sample. The successor is an isolated two-crate copy and a separate release package. It does not replace the parent, alter production, or publish any current-generation state.

## Format and compatibility

GNRF v1 remains unchanged. The new open entry point adds the caller's expected whole-file SHA-256 and a mandatory byte ceiling. Existing generation ID, configuration ID, generation manifest digest, internal section digests, logical records, source bindings, scores and result order remain checked. The W1-H/IDX-P1 frozen suite passed through the new byte-open route with zero mismatches.

The release source lock matches RF0102 exactly. No new crates were added. The candidate builds offline with the inherited locked graph.

## Host replacement rule

The host owns expected generation, source-head and population identities. It may offer a candidate generation to readers only after bounded byte admission, exact artifact identity validation, format/configuration validation and comparison against the host's expected state. A failed or incomplete candidate leaves the incumbent current. Readers pin one immutable opened generation and use their own mutable workspace. A successor publication does not redirect existing readers.

The synthetic host fixture exercised revision replacement, document addition and withdrawal, old-reader pinning, fresh-reader parity, corrupt candidate refusal, competing stale publication, incomplete temporary record recovery and acknowledgment-loss recovery. It does not qualify a production catalog or all operating-system crash points.

## Retirement and reclamation

Dropping a reader releases its in-memory `Arc` pin. Retirement of a generation, deletion of its persistent bytes and host garbage collection remain separate host responsibilities and are not implemented by `genesis-core`. No automatic artifact deletion is included in the release.

## Non-equivalences

An artifact digest is not source permission, publisher authentication or authority. Successful query execution is not a semantic claim. Historical generation selection must continue to obey the host's current source-read permission checks.
