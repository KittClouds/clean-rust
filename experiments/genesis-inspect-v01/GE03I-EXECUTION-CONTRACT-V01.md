# GE-03I Execution Contract v01

## Attempt and scope

Attempt: `genesis-standalone-ge03i-20261204-a001`  
Parent: `genesis-standalone-v01` plus the successful GE-03C Option A R04 synthetic fixture.  
Disposition target: bounded engineering qualification only.

The executable is a thin orchestration layer over the existing frozen retrieval, coordinate replay, Phoenix structural producer/adapter, correspondence, graph traversal and topology-oracle APIs. It does not add retrieval mathematics, semantic extraction, authority, or persistent state.

## Input and identity

The v1 request schema is `schemas/GENESIS-INSPECT-REQUEST-v01.schema.json`. A request pins its request ID, operation, fixture manifest digest, source namespace/document/revision/BLAKE3/byte length, index digest and query, structural artifact digest, graph namespace, PGG2 digest/generation/node-map/topology revision, provider and sidecar digest when applicable, typed region kind and optional producer region ID, explicit authority unavailability, permission context, and all execution limits.

Fixture IDs are relative names confined beneath the local `fixtures` directory. Every manifest path is reduced to a safe basename and every resolved file is canonicalized beneath its fixture root. No live R05 or operational workspace path is accepted. The selected source identity and all requested graph pins must match the fixture manifest and verified artifacts.

The paired R04 manifest is the sole v0 fixture. It contains documents 6 and 7 at revision 1. Their UTF-8 content and byte length (9,747 bytes) are identical, while their source identity, PGG2 identity, graph generation, node mapping, and sidecars remain distinct. Fixture manifest SHA-256: `bae89bd9a7efa2a07f68db843cb9b6e60a5fbd0aa35bb3b205d9eb5aafb10845`.

## Operation

`inspect` performs, in order: pinned-input verification; native lexical retrieval; exact frozen coordinate replay over retrieved candidates; typed source-region correspondence; the independent structural topology oracle; canonical bounded traversal using the requested provider; and optional permission-checked reverse source resolution. The CLI exposes the combined connected operation only. `search`, `trace`, `resolve`, `verify`, and continuity are not separate v0 commands; they are not advertised as implemented.

Traversal is structural only. The fixture's NER and NLI states remain `NotRun`; review authority remains `Unavailable`. Structural adjacency is not semantic evidence.

## Limits and completion

Requests are at most 64 KiB; hits 128; anchors 4,096; graph edges, states, and frontier each 4,096; depth 16; aggregate admitted UTF-8 source 1 MiB; receipt 1 MiB. Inputs additionally have per-file ceilings enforced before allocation. The implementation uses a cooperative five-second deadline. The supported invocation path must also use the external ten-second supervisor in `scripts/Invoke-GenesisInspect.ps1`; the executable alone cannot enforce an independent OS hard deadline.

The receipt is bounded during serialization, writes are create-new and restricted to the attempt receipt directory, and raw source bytes are absent unless the request opts in and the caller separately supplies `--allow-source-bytes`. `--deny-source-bytes` exercises a revoked permission. Conflicting or repeated permission flags are invalid. `input_file_bytes` sums the request file and unique verified fixture file lengths; `input_file_measurement_scope` says repeated hashing, opening or mapped page reads are not included as cumulative physical I/O.

Exit codes: 0 completed or valid empty; 2 invalid request/input; 3 unsupported operation; 4 refused access; 5 incomplete/budget/deadline; 6 internal or receipt failure. Deterministic result fields are separate from execution timing and byte/resource observations. Failed-stage receipts identify the failed stage and reason; completed earlier-stage detail is retained in successful/partial operational result receipts.

## Qualification status

This document describes the intended implementation contract. Build, test, CLI, golden, resource and Library-registration outcomes must be reported only from their executed receipts. The R04 synthetic demonstration does not qualify semantic correctness, general graph transfer, live R05 operation, production authority, performance/memory lifecycle, or GE-05 behavior.
