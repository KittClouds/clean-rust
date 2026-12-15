# Hotspot 06 — Query-time response copies and optional shadow verification

## Evidence

The hybrid path maps admitted packed hits into owned `SafeHybridHit` values, cloning identifiers, paths, heading metadata, traces, and text. The response is bounded by the requested `limit`. When `shadow_verify` is requested, it also runs an exact retrieval against the same loaded generation and constructs temporary top-10 identity sets. This is a request-path multiplier, not a likely idle-memory cause.

Relevant code: `program-infrastructure/kammi-hybrid-runtime/src/service.rs:52, 72-85, 960-1002, 1063-1090`.

## Current shape

```rust
let hits: Vec<SafeHybridHit> = packed_evidence
    .iter()
    .take(limit)
    .map(|h| SafeHybridHit {
        artifact_id: h.artifact_id.clone(),
        rel_path: h.source_uri.clone(),
        span_id: h.span_id.clone(),
        heading_path: h.heading_path.clone(),
        channel_traces: h.channel_traces.clone(),
        text: h.text.clone(),
        // scalar metadata copied by value
    })
    .collect();
```

## Lower-memory direction

Keep response limits explicit. Where serialization permits, move owned strings out of a request-local packet or serialize borrowed views so text is copied once at the boundary. Avoid cloning `channel_traces` if the public response only needs a compact channel summary. Keep shadow verification opt-in and report its extra latency/allocation separately.

```rust
#[derive(Serialize)]
struct SafeHybridHitRef<'a> {
    artifact_id: Option<&'a str>,
    rel_path: &'a str,
    span_id: &'a str,
    text: &'a str,
}

// Use only if the transport serializer supports borrowing for the full response lifetime.
```

Do not claim this improves process baseline until an allocation profile shows the request conversion is material.
