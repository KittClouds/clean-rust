# Memory Ascent II-01 inheritance — RF03/RF04

## Reusable native capability

The RF0102 W1-H / IDX-P1 source package and GNRF v1 compiled representation remain the incumbent. RF03/RF04 adds a caller-pinned byte open with an expected whole-artifact SHA-256 and caller-selected maximum artifact size, checked before hashing or parsing. The host remains responsible for checking file size before allocating its input buffer, source permission, current-head selection, durable publication and retention.

The synthetic host adapter demonstrates: exact generation/configuration and artifact identity, independent reader workspaces, generation pinning across replacement, revision-bound source resolution, permission recheck before returning a slice, refusal of corrupt artifacts before publication, stale competing-publisher rejection and recovery after an acknowledgment-loss simulation.

## Adoption guidance

Treat the release as a local engineering candidate. A Memory Ascent adapter may borrow these boundaries only after its own host contract supplies an authorized immutable source revision, expected artifact digest, artifact-size budget, exact generation/configuration identity and permission gate. Keep generation publication, current-resource selection, access revocation and garbage collection outside `genesis-core`.

Do not use the local synthetic `HostCatalog` as an operational catalog. Do not infer source authority from the artifact digest. Do not select a historical generation in a way that bypasses current source permissions.

## Still required before integration

- Independent engineering review of the RF03/RF04 release and its host contract.
- Larger representative population and cold/warm activation economics.
- Explicit filesystem durability and crash-recovery qualification if the host depends on it.
- Memory Ascent-specific identity mapping, resource admission and permission tests.
- Separately authorized integration work and operational release process.

This handoff prepares inheritance only; it does not authorize or perform Memory Ascent integration.
