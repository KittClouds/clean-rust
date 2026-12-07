# First Breath Native Contract (II-02D, v01)

Campaign: `memory-ascent-ii-02d-native-vector-organ-v01`. Directive: MEMORY-ASCENT-II-02D-V01, THE FIRST BREATH.

This document states what the native numerical organ does, what bounds it, and what it refuses. It does not claim adoption, deployment, production authority or a universal latency, recall or memory figure. The owner keeps the final adoption and deployment decision.

## 1. What the organ holds

The organ keeps numerical generations inside one Memory Ascent BC1-02 SQLite store. There is no second database.

A generation is an immutable population: an occurrence inventory (generation-local ordinals, each bound to a source revision and a byte interval) plus one row of f32 values per occurrence. Two physical representations can exist for a generation:

| Representation | Format | Role |
| --- | --- | --- |
| Compressed | `application/vnd.phoenix.turboquant.phxtq001` (PHXTQ001 TurboQuant packed codes) | Approximate search. Always present. |
| Exact | `application/vnd.phoenix.embedding-page.phxem001` (PHXEM001 exact pages) | Exact rerank of a shortlist. Present only under `exact_backed` retention. |

Retention is either `compressed_only` or `exact_backed`. Only compressed-only and exact-backed retention are offered; no other retention class exists in the organ.

Publication writes the generation's records to the store through a read-set guarded change. Activation, acquisition, inspection and release operate on process memory. Release reports `database_changed: false` and the code never writes the store on release.

Supersession: publishing a successor makes the previous generation of the same population `STALE`. A stale generation remains readable only under an explicit historical policy.

## 2. Envelope

These are enforced at admission, before any work is done. Constants are taken from `workspace/crates/memory-ascent-vector/src/admission.rs`.

| Bound | Value |
| --- | --- |
| Occurrences per generation | 4,096 (`MAX_OCCURRENCES`) |
| Dimension | 8 to 768, a multiple of 8 |
| Quantization bits | 2 or 4 |
| Row and query normalization | Unit L2 within squared-norm tolerance 1e-4. Refused if outside; never silently normalized. |
| Non-finite values | Refused (NaN, infinities, overflow) |
| `top_k` | 1 to 128 (`MAX_TOP_K`) |
| Shortlist depth (refined) | `top_k` to min(512, rows): `top_k <= depth <= MAX_SHORTLIST_DEPTH` (512) and `depth <= rows` (`validate_depth`) |
| Activation budget | 256 MiB (`ACTIVATION_BUDGET_BYTES`), estimated before activation |
| Label | at most 64 bytes, ASCII |
| Occurrence id | at most 128 bytes |
| Occurrence kind | at most 64 bytes |
| Request frame (wire and MCP) | 1 MiB (`MAX_FRAME_BYTES`) |
| Response (wire and MCP) | 1 MiB (`MAX_RESPONSE_BYTES`) |

Activation budget estimate: `2 × (packed bits + 8·rows ids + 4·rows scales + optional 4·rows·dimension exact)`. The estimate is a planning bound, not a measured resident size; measured resident sizes are in the operating envelope.

## 3. Profiles and read paths

Two profiles can be activated for one generation:

* `compact`: compressed representation only. Approximate acquisition only.
* `refined`: compressed plus exact backing. Refined acquisition is available.

Refined activation on a compressed-only generation is refused with `EXACT_BACKING_UNAVAILABLE`. A refined request on a compact activation is refused with `REFINEMENT_NOT_ACTIVATED`. The organ never falls back from refined to compact, or the reverse, and says so in the refusal.

Acquisition modes and the completeness they report:

| Request | Completeness reported | What it guarantees |
| --- | --- | --- |
| Approximate, no denied sources | `ApproximateFullPopulation` | Top-k by compressed scores over the whole activated population. Approximate. |
| Approximate, with denied sources | `ApproximateAuthorizedPopulation` | Full scan, then filter. Denied sources never appear in the hits. Approximate. |
| Shortlist exact refined, no denied sources | `RefinedGlobalShortlist { depth }` | Exact rescore of the depth-D compressed shortlist. Scores are exact for the returned rows. Not a global exact top-k. |
| Shortlist exact refined, with denied sources | `RefinedAuthorizedShortlist` | Denied sources are filtered from the global shortlist before rescoring. Not a complete authorized top-k. |

Scores are f32 inner products over unit rows, higher is better. Ties are ordered by score descending (by `total_cmp` on the score), then by ascending row. The same query over the same generation returns bitwise-identical scores and the same order.

Permission is enforced by the organ on every acquisition and every resolution. A denied source never contributes a hit and cannot be resolved through the organ. Permission is not enforced by the lexical organ; the evidence consumer enforces it on that side (see the consumer guide).

## 4. Currentness

`inspect` reports one of four states:

| State | Meaning |
| --- | --- |
| `CURRENT` | The generation is the live successor of its population and its records verify. |
| `STALE` | A later generation of the same population has been published. |
| `UNAVAILABLE` | A required record or representation cannot be read. |
| `INVALID` | Verification failed. |

When several conditions hold, precedence is `INVALID` over `UNAVAILABLE` over `STALE` over `CURRENT`.

Currentness is rechecked on every acquisition and every resolution, not only at activation. Under the default policy, `require_current`, a stale or unavailable generation is refused. Under `allow_historical`, a stale generation may be read, and the response records `historical_read: true`. An `INVALID` or `UNAVAILABLE` generation is refused under either policy.

## 5. Identities

Four identities are kept distinct. None is a generation-local ordinal, and none identifies a source.

| Identity | Definition |
| --- | --- |
| `NumericalSpaceId` | BLAKE3 over the domain tag `memory-ascent-vector/numerical-space/v1` and the length-prefixed canonical JSON of the space contract. The space contract is producer id, configuration SHA-256, dimension, metric, normalization and role. Equal dimensionality does not establish compatibility. |
| `GenerationId` | BLAKE3 over the domain tag `memory-ascent-vector/generation/v1` and length-prefixed fields: space, population digest, vector-values digest, bits, retention, label. |
| `RepresentationId` | BLAKE3 over the domain tag `memory-ascent-vector/representation/v1` and length-prefixed fields: format, bits, dimension, row count, space, payload digest. A change in execution arrangement does not change it. |
| `ActivationId` | A process-local counter. It has no durable meaning. |

Activation verifies the whole compressed representation against the passport before serving. Refined activation also verifies the whole exact slab digest against the generation's recorded vector-values digest.

## 6. Wire surface (line frames)

`first-breath-gateway --store <path>` reads one JSON request per line on standard input and writes one JSON response per line. A line longer than 1 MiB is refused as `FRAME_TOO_LARGE` without being parsed, and its remainder is discarded. The store must already exist; the gateway never creates one. No network listener is opened.

Operations (serde tag `op`, unknown fields refused):

| Op | Purpose |
| --- | --- |
| `describe` | Capabilities, envelope, residency |
| `inspect` | Currentness of one generation |
| `activate` | Activate one generation with `compact` or `refined` profile and a read policy |
| `release` | Return the activation to dormancy. Store unchanged. |
| `acquire` | Acquisition with `approximate` or `shortlist_exact_refined` mode |
| `resolve` | Stored interval and digest for one occurrence ordinal |

Responses are `{"ok": true, "result": ...}` or `{"ok": false, "error": {"code", "message"}}`.

## 7. MCP surface (section 37)

`first-breath-mcp --store <path>` is a stdio MCP server. It follows the protocol shape of the inherited BC1 gateway: JSON-RPC 2.0, protocol version `2025-11-25`, `initialize` first, then `notifications/initialized`, then `tools/list` and `tools/call`. Tool results carry `content`, `structuredContent` and `isError`.

It is a sibling server. It is not a tool added to the inherited BC1-03 gateway, whose workspace is protected and unchanged. Every tool call is translated into one wire request and answered by the same handler as the line gateway, so admission, permission, currentness and error codes have one implementation.

Tool roster (exactly six):

| Tool | Wire op | Arguments |
| --- | --- | --- |
| `vector_describe` | `describe` | none |
| `vector_inspect` | `inspect` | `generation` |
| `vector_activate` | `activate` | `generation`, `profile` (`compact` or `refined`), `policy` (`require_current` or `allow_historical`) |
| `vector_search` | `acquire` | `space_id` (64 lowercase hex), `query` (8 to 768 numbers), `top_k` (1 to 128), `mode` (`approximate` or `shortlist_exact_refined`), `depth` (`top_k` to min(512, rows); required for refined), `policy`, `denied_sources` (at most 4,096) |
| `vector_resolve` | `resolve` | `generation`, `ordinal` (0 to 4,095), `policy`, `denied_sources` |
| `vector_release` | `release` | none |

`generation` is an object with `resource_id` and `revision_id`. Every tool schema sets `additionalProperties: false`.

The operation is selected by the tool name. An `op` argument is refused as `INVALID_TOOL_CALL`, and an unknown tool name is refused the same way.

Protocol and transport errors (JSON-RPC level):

| Code | When |
| --- | --- |
| -32700 | Line is not valid JSON |
| -32600 | Line exceeds 1 MiB; `jsonrpc` is not `"2.0"`; `method` missing; second `initialize` |
| -32601 | Unknown method |
| -32602 | Protocol version is not `2025-11-25` |
| -32002 | A request arrives before `initialize`, or before `notifications/initialized` |
| -32603 | Response would exceed 1 MiB |

A notification (no `id`) never receives a response.

Tool-level errors use `isError: true` and `structuredContent.error.code`. Codes from the organ are passed through unchanged (`NOT_ACTIVATED`, `EXACT_BACKING_UNAVAILABLE`, `REFINEMENT_NOT_ACTIVATED`, `PERMISSION_DENIED`, `GENERATION_NOT_READABLE`, `ADMISSION_REFUSED`, and the rest of the list in section 8). Refusals of the tool call itself use `INVALID_TOOL_CALL`.

## 8. Error codes

Organ error codes, as produced by the wire surface and the MCP surface:

`ADMISSION_REFUSED`, `INCOMPATIBLE_NUMERICAL_SPACE`, `GENERATION_NOT_READABLE`, `EXACT_BACKING_UNAVAILABLE`, `REFINEMENT_NOT_ACTIVATED`, `NOT_ACTIVATED`, `PERMISSION_DENIED`, `REPRESENTATION_BINDING_MISMATCH`, `PUBLICATION_REFUSED`, `SOURCE_UNAVAILABLE`, `ORDINAL_NOT_FOUND`, `INTEGRITY_FAILED`, `DATABASE_ERROR`, `NUMERICAL_ENGINE_ERROR`, `EXACT_PAGE_ERROR`, `IO_ERROR`, `SERIALIZATION_ERROR`.

Wire-level codes: `MALFORMED_REQUEST`, `FRAME_TOO_LARGE`, `RESPONSE_TOO_LARGE`.

MCP-level codes: `INVALID_TOOL_CALL`, plus `INTERNAL_ERROR` as a fallback when a wire reply carries no code.

## 9. Lifecycle

1. `open` a store (creates it if absent, for the library and tests; the gateway and MCP server require it to exist).
2. Build a generation from a population: `build_generation` writes scratch files, verifies the population, and produces a built generation.
3. Publish it: `publish_generation` writes its records through a read-set guarded change. Publishing the same built generation again returns the original receipt with `replayed: true`, the same generation and the same commit id. The store is unchanged.
4. Activate: `activate` with a profile and policy. Verification runs in full before the activation is recorded.
5. Acquire and resolve, as often as needed. Currentness is rechecked each time.
6. Release. The store is unchanged.
7. Backup and restore: the organ's database can be backed up to a separate file and reopened. Restoration reproduces the same hits bit for bit in the same process. Restoration across machines is not claimed.

## 10. What is not claimed

* No global exact top-k. Refined results are exact only over the shortlist.
* No universal latency, recall or memory figure. Measurements are synthetic and single-machine (see the operating envelope).
* No QJL claim. No Foundry or Refinery candidate is reopened here.
* No embedding model, ONNX, remote inference, Discovery Virus, Alex or Chrysalis dependency. Vectors are supplied by the caller.
* No authority promotion. Registering evidence does not verify, promote or authorize production use.
* No authority over the lexical or structural organs. The three-organ exercise demonstrates cooperation over fixed synthetic data only.
