# ORRÆA · Acquisition Organ Map

**Implementation:** [organs.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/organs.rs)

| `AcquisitionOrgan` Variant | Backing Mechanism / Source | Activation Condition | Fallback / Unavailable Contract |
|---|---|---|---|
| `DirectRecord` | `db.read_record` / `db.read_current` | `exact_refs` or `exact_keys` non-empty (short-circuits full scans when `direct_fast_path == true`) | Missing/denied keys omitted without leak |
| `ContextualLexical` | Schema v4 `contextual_entry` BM25F (title/ctx weight `2x`, body `1x`, zero per-doc string allocs) | `budgets.enable_lexical` and an `Active` `LexicalContext` generation exists | Falls back to `RawSourceFallback` if generation missing, `Stale`/`Failed`, or misses newly committed records |
| `RawSourceFallback` | Live ACL-checked `db.list_record_revisions_for_recall` + `db.history` scan | Active lexical index absent, stale, or returns empty while `allow_raw_fallback == true` | Emits `OrganExecutionStatus::FallbackRaw` (`PartialStaleFallback` if stale) |
| `NumericalPlug` | External `phoenix-embedd.exe` via `phoenix-embed-wire` + SQLite `numerical_vector_entry` (`tq4_codes` scan + `shortlist_depth` `exact_f32` refinement) | `budgets.enable_numerical`, active `NumericalTq4` generation matching `space_id`, and live `PlugConnection` | Emits `OrganExecutionStatus::Unavailable` (`PartialOrganUnavailable`); deterministic recall continues |
| `TemporalIndex` | `db.foxglove_perspective` + `contextual_entry` temporal interval queries | `budgets.enable_temporal` with Foxglove profile or explicit/parsed date bounds | Omitted cleanly when no date/perspective constraints apply |
| `RegisteredGraph` | `db.relations_from_record` & `db.relations_to_record` (bounded `max_graph_hops`) | `budgets.enable_graph` after seed candidates exist | Expands typed neighbors up to `max_graph_hops` |
| `LifeboatCapsule` | `db.capsule_read` over `OutputProfile::LifeboatResume { capsule }` | `OutputProfile::LifeboatResume` | Attaches `StoredCapsule` continuity + active items into candidate stream |
| `PharosExact` | Optional stdio MCP bridge to `the-joining-gateway.exe --reality` (`pharos_activate`, `reality_build`, `pharos_acquire`) | `budgets.enable_pharos_organ` and `Some(PharosBridgeConfig)` | Emits `OrganExecutionStatus::Unavailable` on process/config absence without failing native recall |

All organs preserve independent `OrganTraceEntry` timing (`elapsed_micros`), `OrganExecutionStatus`, candidate counts, and per-organ rank/generation attribution inside `RecallPacket::acquisition_trace`.
