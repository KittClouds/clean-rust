# REFINERY RF0102 · Memory Ascent II-01 inheritance note

**State:** prepared for a later host integration review; no Memory Ascent code was changed or contacted.

## What can be inherited

The `genesis-core` library exposes caller-supplied source revisions, an explicit generation/configuration identity, native search with a reusable caller-owned workspace, compiled write/open, capability reporting, and host-mediated permission-aware source resolution. The `genesis-types` coordinate and source-binding crate is dependency-free apart from the Rust standard library.

The W1-H / IDX-P1 GNRF v1 artifact can be built offline from the local Rust inputs and reopened without re-running the source-to-index builder. The format stores selected source identities and query state, but not source bodies or an authority catalog.

## Host responsibilities

Memory Ascent must select and pin exact source revisions before calling the builder. The host must provide the permission gate and a source provider that returns the requested revision, preserve the generation and artifact identities, and decide how readers pin and release generations. The host remains responsible for secure output handling and any audit trail after a permitted byte slice is returned.

One compiled generation permits one selected revision for each document ID. To select another historical revision, the host must build a distinct generation. No identity may be inferred from matching text or content hash alone.

## Limits before adoption

- Obtain independent engineering-scientist review of RF0102.
- Establish whole-artifact identity/authentication requirements and bind the expected snapshot identity appropriately for the host threat model.
- Measure cold and warm activation, memory, disk and repeated-generation economics at the intended scale.
- Define atomic artifact publication, interruption recovery, reader pinning and reclamation in a separate lifecycle qualification.
- Verify target-platform compatibility and host permission behavior in a synthetic adapter before any operational source is connected.
- Keep W1-E, live Memory Ascent integration, production installation and authority publication out of this RF0102 release.

This note is an engineering handoff, not an authorization, readiness finding or integration claim.
