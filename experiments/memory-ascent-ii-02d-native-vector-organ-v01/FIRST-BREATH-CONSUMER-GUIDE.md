# First Breath Consumer Guide (II-02D, v01)

This guide is for an engineer who wants to use the native numerical organ, either inside Rust or through one of the two bounded surfaces. It says what each entry point does, what it refuses, and what a consumer must not assume.

Read the native contract (`FIRST-BREATH-NATIVE-CONTRACT.md`) for bounds and error codes. Read the identity contract for what identifies a generation.

## 1. Choose a surface

| Surface | Use when | Can build and publish? | Can search? |
| --- | --- | --- | --- |
| Rust library (`memory_ascent_vector::NativeVectorOrgan`) | You are in Rust and own the store | Yes | Yes |
| Line gateway (`first-breath-gateway --store <path>`) | A process needs the wire operations over stdin and stdout | No | Yes |
| MCP server (`first-breath-mcp --store <path>`) | An MCP client needs the six vector tools | No | Yes |

The line gateway and the MCP server both require the store to exist. Neither creates a store, and neither builds or publishes a generation. A generation must be built and published first, through the Rust library, or by one of the exercise binaries.

## 2. Build, publish and activate (Rust)

```rust
use memory_ascent_vector::{
    build_generation, publish_generation, AcquisitionMode, AcquisitionRequest,
    GenerationInput, NativeVectorOrgan, Profile, ReadPolicy, Retention,
};

let mut organ = NativeVectorOrgan::open(&store_path)?;

// Sources and occurrences are stored first, through the BC1-02 change API.
// The population is the occurrence inventory plus one unit row per occurrence.
let input = GenerationInput {
    label: "my-population".into(),       // at most 64 ASCII bytes
    space,                               // NumericalSpace: producer, configuration digest, dimension, metric, normalization, role
    bits: 4,                             // 2 or 4
    retention: Retention::ExactBacked,   // or Retention::CompressedOnly
    occurrences,                         // at most 4,096 OccurrenceInput values
    vectors,                             // row-major f32, rows × dimension, unit L2 within tolerance
};

let built = build_generation(organ.database(), &input, &scratch_dir)?;
let receipt = publish_generation(organ.database_mut(), &built)?;
let generation = receipt.generation.clone();

organ.activate(&generation, Profile::Refined, ReadPolicy::RequireCurrent)?;
```

Use `Profile::Compact` for a compressed-only generation. `Profile::Refined` requires `Retention::ExactBacked`; on a compressed-only generation it is refused with `EXACT_BACKING_UNAVAILABLE`.

Publishing the same built generation twice is safe. The second call returns the original receipt with `replayed: true`, the same generation and the same commit id.

## 3. Search and resolve (Rust)

```rust
use std::collections::HashSet;

let request = AcquisitionRequest {
    space: space_id,                                   // NumericalSpaceId of the active generation
    query: query_vector,                               // unit L2, length equal to the dimension
    top_k: 10,                                         // 1..=128
    mode: AcquisitionMode::ShortlistExactRefined { depth: 64 }, // or AcquisitionMode::Approximate
    policy: ReadPolicy::RequireCurrent,
    denied_sources: denied_revisions,                  // HashSet<RevisionRef>; empty for no restriction
};
let response = organ.acquire(&request)?;

for hit in &response.hits {
    // hit.ordinal is generation-local. Join to other organs through hit.source and the byte interval.
    let resolved = organ.resolve(&generation, hit.ordinal, ReadPolicy::RequireCurrent, &denied_revisions)?;
    // resolved.evidence is the stored interval, verified against the source digest.
}
```

Read `response.completeness` before you rely on the result:

| Completeness | Meaning for your code |
| --- | --- |
| `ApproximateFullPopulation` | Approximate top-k over the full activated population. No recall guarantee. |
| `ApproximateAuthorizedPopulation` | Approximate top-k over the population after removing denied sources. No recall guarantee. |
| `RefinedGlobalShortlist { depth }` | Scores are exact for the returned rows. Only the depth-D compressed shortlist was considered. Not a global exact top-k. |
| `RefinedAuthorizedShortlist` | As above, with denied sources removed from the shortlist before rescoring. Not a complete authorized top-k. |

Check `response.currentness.state` and `response.historical_read`. A `historical_read: true` response came from a stale generation and only happens under `ReadPolicy::AllowHistorical`.

Release the activation when you are done:

```rust
let released = organ.release();   // released.database_changed is always false
```

## 4. Search and resolve (MCP)

Start the server with a store that already exists:

```powershell
first-breath-mcp.exe --store C:\path\to\store.sqlite
```

The server reads one JSON-RPC message per line on standard input. Every request must follow the handshake: `initialize` with protocol version `2025-11-25`, then the notification `notifications/initialized`, and only then `tools/list` or `tools/call`.

Example client configuration (JSON), using the built binary:

```json
{
  "mcpServers": {
    "memory-ascent-first-breath-native": {
      "command": "C:\\path\\to\\first-breath-mcp.exe",
      "args": ["--store", "C:\\path\\to\\store.sqlite"]
    }
  }
}
```

A sequence the client sends, with the arguments that matter:

1. `initialize`: `{"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {...}}`
2. `notifications/initialized`: no id, no reply.
3. `tools/call` with `name: "vector_activate"` and `arguments: {"generation": {"resource_id": "...", "revision_id": "..."}, "profile": "refined", "policy": "require_current"}`.
4. `tools/call` with `name: "vector_search"` and `arguments: {"space_id": "<64 lowercase hex>", "query": [...], "top_k": 5, "mode": "shortlist_exact_refined", "depth": 32}`.
5. `tools/call` with `name: "vector_resolve"` and `arguments: {"generation": {...}, "ordinal": 2}`.
6. `tools/call` with `name: "vector_release"` and `arguments: {}`.

A tool result has `content`, `structuredContent` and `isError`. On success, `structuredContent.data` holds the organ's answer. On failure, `isError` is `true` and `structuredContent.error` has `code` and `message`. Read the code, not the message.

The `generation` value is the `RevisionRef` of the published generation: an object with `resource_id` and `revision_id`. The `generation` returned by `publish_generation` serializes to this shape.

## 5. Permission

Pass the revisions to exclude as `denied_sources` on `vector_search` and `vector_resolve`, or as `denied_revisions` in Rust. The organ never returns a hit from a denied source and never resolves one. The lexical organ has no permission filter of its own. A consumer that uses lexical candidates must filter them itself before reading evidence, as the evidence consumer does.

## 6. The three-organ evidence consumer

`memory_ascent_first_breath::consumer::EvidenceConsumer::answer(word, query, top_k, denied_resources)` answers one evidence question from three sources:

* lexical candidates from the GENESIS lexical layer, filtered for permission before any evidence line is read;
* numerical hits from the organ, with denied sources removed inside the organ;
* structural lineage neighbours of the lexical seeds, which carry lineage and never evidence bytes.

Each returned item records which organ supplied it (`evidence_resolved_by`), whether the lexical and numerical byte views agree (`lexical_and_numerical_bytes_agree`), and the SHA-256 of the evidence text. `withheld_by_consumer` counts candidates removed by the permission filter.

## 7. The standalone consumer

`first-breath-consumer --work <scratch-dir> --out <receipt.json>` runs the standalone consumer over a small synthetic population. It depends only on the organ and the BC1 store, and does not need the lexical or structural organs. It records one entry per behaviour, and exits with 0 only if every behaviour passed.

Behaviours recorded: construction and publication, compact activation, approximate acquisition, source resolution (compact), typed refusal without exact backing, refinement refusal without refined activation, explicit release, generation inspection and supersession, exact-backed activation, shortlist refinement against brute force, source resolution (exact), and restoration from a backup with bitwise-identical hits.

## 8. What a consumer must not assume

* Do not use a generation-local `ordinal` as an identity. Use the source revision and interval. See the identity contract.
* Do not treat `ApproximateFullPopulation` results as a recall guarantee.
* Do not treat `RefinedGlobalShortlist` results as a global exact top-k. Only the shortlist was rescored.
* Do not treat a `STALE` generation as current. Under `allow_historical` it is readable and reports `historical_read: true`.
* Do not treat `activation_id` as durable. It is a process-local counter.
* Do not expect a build or publish operation through MCP or the line gateway. Neither exposes one.
* Do not rely on latency, recall or memory figures from the synthetic runs. They are single-machine measurements on synthetic data. See the operating envelope.
* Do not treat registration of a result as authority. Evidence is proposed, not promoted.
