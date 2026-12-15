# REFINERY RF0102 · GE-05 inheritance

RF0102 establishes a useful compiled acquisition candidate, not the complete lifecycle contract. GE-05 should measure and design the remaining lifecycle responsibilities without treating this note as implementation authority.

## Observed in RF0102

- Source build and compiled reopen return matching Q01 result digests on the synthetic 150-document fixture.
- The source builder is invoked once during construction and zero times during compiled open.
- Median warm-cache compiled open was 3.455 ms; median build 7.176 ms; median snapshot write 9.430 ms.
- The file is mapped read-only for checking and then decoded into owned structures.
- Open rejects malformed framing and tested structural corruption. The writer uses a new path and `sync_all`.

## Still to qualify

- Whole-artifact identity binding or authenticated integrity, if required by the deployment threat model.
- Cold-cache and large-corpus activation, parsing allocation peaks, page faults and resident-set behavior.
- Construction/write/open break-even across repeated generations and realistic source refresh frequency.
- Parallel readers, workspace ownership under concurrency, generation pinning and release/reclamation.
- Crash/interruption behavior for file creation and host-level atomic publication.
- Stale or revoked source handling during provider reads and permission changes.
- Complete bytes-read, bytes-written, temporary memory, retained memory and process commit accounting.
- Cross-platform compiler/runtime compatibility and version migration policy.

No GE-05 code or production lifecycle architecture was implemented in RF0102. No Memory Ascent service was contacted.
