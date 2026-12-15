# GE-03I execution contract v1

## What this executable does

`genesis-inspect inspect --request <file>` runs the existing synthetic GENESIS path in order: pinned input verification, native lexical search, frozen source-coordinate replay, typed Phoenix correspondence, independent topology comparison, bounded graph traversal, and optional reverse source resolution. It is a narrow read-only vertical slice, not a new retrieval engine.

## Required inputs

The request schema is `schemas/GENESIS-INSPECT-REQUEST-v01.schema.json`. Requests pin the fixture manifest, source namespace/document/revision/content digest/byte length, retrieval index and query limits, structural artifact, `.pgg2` generation, node mapping, topology revision, provider, typed region, and graph limits. The local v0 binary is confined to the paired synthetic R04 fixture. Live R05 and operational corpus paths are not accepted.

## Permission

Source bytes are omitted by default. Returning them requires both request opt-in and `--allow-source-bytes`; `--deny-source-bytes` exercises a revoked permission. Permission is rechecked immediately before reverse source bytes are returned. A graph traversal or a previous permission result does not grant source access.

## Bounds and deadlines

The request validator enforces at most 128 hits, 4,096 anchors, 4,096 graph edges/states/frontier entries, depth 16, 1 MiB admitted source, and 1 MiB receipt. Request files are limited to 64 KiB and confined to `requests/ge03i-a002`; receipt output is bounded during serialization and confined to `receipts/ge03i-a002`. The operation uses a cooperative 5-second deadline. The external Windows job runner supplies a 10-second hard deadline and process-memory cap.

## Exit codes

- `0`: completed operation or valid empty result
- `2`: invalid request or input
- `3`: unsupported operation
- `4`: access refused
- `5`: incomplete or budget-limited result
- `6`: internal failure or receipt serialization/write failure

A valid empty result is not an execution error. Incomplete search is never reported as exhaustive. Successful earlier stages remain in the receipt when a later stage fails.

## Limits of the implementation

The executable currently exposes only the combined `inspect` operation. It does not add separate `search`, `trace`, `resolve`, `verify`, or continuity commands because the A002 binary does not wire those as standalone operations. Evidence compatibility and living-TMS simulation remain unexposed in this CLI. NER, NLI, review authority, semantic entailment, live-corpus use, production integration, and lifecycle qualification are not performed.
