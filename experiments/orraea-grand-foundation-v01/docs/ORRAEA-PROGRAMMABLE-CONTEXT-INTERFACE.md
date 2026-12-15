# ORRÆA · Programmable Context Environment (`RLM`-Style Interface)

**Implementation:** [environment.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/environment.rs)

## 1. Bounded Read-Only External Context Handles

Instead of stuffing unbounded corpus payloads into a model prompt, `ContextEnvironment<'a>` provides a strictly read-only, domain-bound handle (`db`, `actor`, `domain_id`, optional `bridge_cfg`) enforcing ACLs on every operation:

| Method | Signature | Security & Execution Guarantee |
|---|---|---|
| `search` | `(req: RecallRequest, plug)` -> `RecallPacket` | Clamps `req.domain_id` to `self.domain_id` and executes unified `execute_recall` |
| `continue_search` | `(req, token: ContinuationToken, plug)` -> `RecallPacket` | Rejects cross-domain tokens (`RecallError::InvalidRequest`) and resumes exact ranked cursor |
| `slice_bytes` | `(&RecordRef, offset, length)` -> `Vec<u8>` | Re-authenticates via `db.read_record` before reading immutable Bedrock bytes |
| `slice_utf8` | `(&RecordRef, offset, length)` -> `String` | Enforces `read_record` ACL + valid UTF-8 slice boundaries |
| `inspect_record` | `(&RecordRef)` -> `RecordInspection` | Returns metadata, digest, authority history, currentness flag, and counts |
| `traverse_outgoing` | `(&RecordRef)` -> `Vec<StoredMemoryRelation>` | Inspects typed relations originating from the authorized record |
| `compare_revisions` | `(older: &RecordRef, newer: &RecordRef)` -> `(RecordInspection, RecordInspection, bool)` | Compares two ACL-checked revisions and reports `digest_changed` |

Verified end-to-end in `tour_5_programmable_context_environment` and `context_weaver_budget_pagination_and_programmable_environment`.
