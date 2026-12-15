//! Durable, scoped P0 investigation queue. This is deliberately separate from
//! the synthetic L0 board: task state, ownership, and worker leases are private.

mod queue;
mod scope;
mod worker;

pub use queue::{
    InvestigationDraft, InvestigationReceipt, InvestigationRecord, InvestigationRequest,
    InvestigationStatus, PagerError, PagerStore, SourceEvidence, TaskLease,
};
pub use scope::{
    LocalSourceScope, SnapshotError, SnapshotLimits, SourceManifest, SourceManifestEntry,
    SourceScopeRegistry,
};
pub use worker::{run_worker, WorkerOptions};

pub use kammi_link_core::{
    SCOPE_PAGER_CANCEL, SCOPE_PAGER_READ, SCOPE_PAGER_REQUEST, SCOPE_PAGER_WORKER,
};

pub const PAGER_TOOL_NAMES: &[&str] =
    &["pager_request", "pager_query", "pager_read", "pager_cancel"];

/// The researcher-facing tool contract. It deliberately exposes no command,
/// path, environment, operation-class, or authorization fields.
pub fn scientist_tool_definitions() -> Vec<serde_json::Value> {
    use serde_json::json;
    vec![
        json!({
            "name": "pager_request",
            "description": "Request a bounded P0 read-only investigation over an owner-configured source scope. The request is queued; this does not imply a worker has started.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "source_scope_id": {"type": "string", "minLength": 1, "maxLength": 96},
                    "question": {"type": "string", "minLength": 1, "maxLength": 10000},
                    "required_evidence": {"type": "array", "items": {"type": "string", "maxLength": 500}, "maxItems": 20},
                    "idempotency_key": {"type": "string", "minLength": 8, "maxLength": 128}
                },
                "required": ["source_scope_id", "question", "required_evidence", "idempotency_key"],
                "additionalProperties": false
            },
            "annotations": {"readOnlyHint": false, "destructiveHint": false, "openWorldHint": false}
        }),
        json!({
            "name": "pager_query",
            "description": "List your own recent investigation requests and their status.",
            "inputSchema": {"type":"object","properties":{"limit":{"type":"integer","minimum":1,"maximum":50}},"additionalProperties":false},
            "annotations": {"readOnlyHint": true, "openWorldHint": false}
        }),
        json!({
            "name": "pager_read",
            "description": "Read one of your investigation requests and its immutable receipt if complete.",
            "inputSchema": {"type":"object","properties":{"request_id":{"type":"string","minLength":1,"maxLength":64}},"required":["request_id"],"additionalProperties":false},
            "annotations": {"readOnlyHint": true, "openWorldHint": false}
        }),
        json!({
            "name": "pager_cancel",
            "description": "Cancel your queued investigation, or request cancellation of a running one. Running cancellation is not complete until the worker confirms termination.",
            "inputSchema": {"type":"object","properties":{"request_id":{"type":"string","minLength":1,"maxLength":64}},"required":["request_id"],"additionalProperties":false},
            "annotations": {"readOnlyHint": false, "destructiveHint": false, "openWorldHint": false}
        }),
    ]
}

/// Operations allowed in this first cut. Kept in code, not caller-controlled.
pub const OPERATION_CLASS: &str = "p0_inspect";
pub const DEFAULT_TARGET_WORKER: &str = "codex_pager_worker";
