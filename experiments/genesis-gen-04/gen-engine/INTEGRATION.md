# GEN engine integration boundary

Status: isolated engineering candidate. This document is an adapter specification, not a
Phoenix production integration or serving authorization.

## Execution surface

The serving-shaped interface is a typed, deterministic call over immutable passages and a
caller-owned reusable workspace:

```rust
let engine = GenEngine::build(&passages, true, FrozenProfile::Gen);
let mut workspace = engine.workspace();
let result = engine.run(
    QueryPlan {
        query: question,
        pool: CandidatePoolPolicy::ExactLimit(candidate_cap),
        menu_depth,
        budget: DeliveryBudget { items, bytes, tokens },
    },
    &mut workspace,
    &witness_alternatives,
    &semantic_foils,
    &mut TelemetryOff,
)?;
```

The pipeline stages are independently addressable as `acquire_score`, `select_menu`, and
`pack`, allowing a caller to inspect the actual candidate/menu boundary or instrument a
particular stage. `run` is the compact path. Keep the frozen profile explicit; do not tune
profile fields at request time. Reuse the workspace across calls and keep immutable source
IDs and revision bindings with the passage records.

`DeliveryOutcome` reports selected menu IDs, packed IDs, and pack accounting. It does not
assert that the answer is sufficient, authoritative, current, or true. Those judgments
belong to the calling evidence/provenance layer.

## Observation surface

For compact counters, pass `StageTelemetry`. It reports mechanism evaluations, triggers,
and output changes separately, plus score deltas, pool/menu counts, evictions, score margin,
budget use, stage time, and scratch growth. A mechanism evaluated is not necessarily
triggered; a trigger does not necessarily change the observable output.

For detailed bounded traces, pass `TraceTelemetrySink` over a caller-owned
`&mut [TraceEvent]`. The sink does not grow its storage and records overflow explicitly.
Reset it between queries when the trace is intended to be per-query.

Allocator data must come from an external allocator counter. The engine deliberately does
not install a global allocator. A caller may attach the measured delta using
`record_allocation_delta(Some(stage), calls, bytes)` when it measured the whole stage, or
`record_allocation_delta(None, calls, bytes)` for a whole-query total. Do not label a
whole-query value as a per-stage measurement. Current query-path allocation counts include
inherited tokenization and alias parsing; the verified zero-allocation claim is limited to
the direct packing operation and to telemetry's own fixed-storage collection.

## Optional LAMPlight adapter

If separately approved for a future integration, an adapter should accept a bounded request
containing:

- query text and immutable query identity;
- source-generation identity and eligibility scope;
- one registered frozen profile;
- candidate-pool, menu, item, byte, and optional token limits;
- source/version-bound evidence IDs.

It should return:

- ranked menu IDs and the delivered evidence IDs with source/version references;
- measured item, byte, token, and attachment consumption;
- typed mechanism evaluation/trigger/output-change counts and score/order deltas;
- menu evictions, scratch growth, stage timings, and explicitly labeled allocator deltas;
- overflow, truncation, and incomplete-observation flags.

The controller may use this computational state to decide whether to request more evidence
or refine a query. It must not interpret high byte use, a filled menu, or zero mechanism
activity as a sufficiency verdict. No adapter should write to Phoenix memory, revise source
authority, or promote this experimental crate to a production default.

## Current limits

- No production QPS or Phoenix integration is included.
- The Library's live 3-way hybrid search has no corpus-scope parameter, so its global output
  is not a matched control for the local 150-document benchmark.
- The open benchmark reuses a previously exposed NEON S01 query/judgment set and is
  developmental evidence only.
- The session exposes read-only Library tools; ordinary run registration is therefore not
  represented as complete. Local receipts remain append-only and can be registered through
  the authorized Worker route when available.
