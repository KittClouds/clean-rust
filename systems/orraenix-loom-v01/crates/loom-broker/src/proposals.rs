use crate::actor::ActorSession;
use crate::investigations::native_governed_call;
use loom_sandbox::SandboxError;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::BTreeSet;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct NotebookProposalPreview {
    pub domain: String,
    pub local_id: String,
    pub title: String,
    pub prior_revision_id: Option<String>,
    pub prior_bytes: usize,
    pub proposed_bytes: usize,
    pub proposed_sha256: String,
    pub diff_summary: String,
    pub validated_evidence: Vec<Value>,
}

pub fn sha256_bytes_hex(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    loom_contracts::hex_lower(&h.finalize())
}

/// Build an explicit human/scope-gated Notebook proposal preview before committing any write.
/// Verifies caller has `notebook:write`, fetches current head revision, computes diff,
/// and validates every cited evidence ref under caller's read permissions.
pub fn preview_notebook_proposal(
    session: &ActorSession,
    local_id: &str,
    title: &str,
    proposed_text: &str,
    evidence_refs: &[Value],
) -> Result<NotebookProposalPreview, SandboxError> {
    if !session.can_write_notebook() {
        return Err(SandboxError::HostCallRejected(
            "WRITE_SCOPE_REQUIRED: missing notebook:write scope or writable domain".into(),
        ));
    }
    if proposed_text.as_bytes().len() > 16384 {
        return Err(SandboxError::BudgetExceeded(
            "Notebook proposal text exceeds 16384 UTF-8 bytes".into(),
        ));
    }

    // Revalidate every cited evidence reference before previewing.
    let mut validated = Vec::with_capacity(evidence_refs.len());
    for ev in evidence_refs {
        let dom = ev
            .get("key")
            .and_then(|k| k.get("domain_id"))
            .and_then(Value::as_str)
            .unwrap_or("library");
        let meta = native_governed_call(
            session,
            false,
            "orraenix_record_inspect",
            &json!({ "domain": dom, "reference": ev }),
        )?;
        if meta.get("access_tier").and_then(Value::as_str) != Some("domain_shared") {
            return Err(SandboxError::HostCallRejected(
                "RESOURCE_UNAVAILABLE_OR_DENIED: private evidence cannot be proposed".into(),
            ));
        }
        validated.push(ev.clone());
    }

    let (prior_rev, prior_text) = match native_governed_call(
        session,
        false,
        "orraenix_record_current",
        &json!({ "domain": "notebook", "local_id": local_id }),
    ) {
        Ok(cur) => {
            let rev = cur["current_revision_id"].as_str().map(str::to_string);
            let len = cur["payload_length"].as_u64().unwrap_or(0) as usize;
            let body = if let Some(ref r) = rev {
                native_governed_call(
                    session,
                    false,
                    "orraenix_source_read",
                    &json!({
                        "domain": "notebook",
                        "reference": { "key": { "domain_id": "notebook", "local_id": local_id }, "revision_id": r },
                        "offset": 0,
                        "length": len.min(16384),
                    }),
                )
                .ok()
                .and_then(|v| v["data"].as_str().map(str::to_string))
                .unwrap_or_default()
            } else {
                String::new()
            };
            (rev, body)
        }
        Err(_) => (None, String::new()),
    };

    let diff_summary = summarize_line_diff(&prior_text, proposed_text);
    Ok(NotebookProposalPreview {
        domain: "notebook".into(),
        local_id: local_id.into(),
        title: title.into(),
        prior_revision_id: prior_rev,
        prior_bytes: prior_text.len(),
        proposed_bytes: proposed_text.len(),
        proposed_sha256: sha256_bytes_hex(proposed_text.as_bytes()),
        diff_summary,
        validated_evidence: validated,
    })
}

fn summarize_line_diff(before: &str, after: &str) -> String {
    let b_lines: BTreeSet<&str> = before.lines().collect();
    let a_lines: BTreeSet<&str> = after.lines().collect();
    let added = a_lines.difference(&b_lines).count();
    let removed = b_lines.difference(&a_lines).count();
    format!("+{added} / -{removed} distinct lines")
}

/// Submit a previously previewed Notebook proposal using explicit CAS (`expected_revision`)
/// and idempotent `operation_id`. Safe to replay with the exact same arguments and `operation_id`.
pub fn submit_notebook_proposal(
    session: &ActorSession,
    preview: &NotebookProposalPreview,
    proposed_text: &str,
    operation_id: &str,
    shared: bool,
) -> Result<Value, SandboxError> {
    if !session.can_write_notebook() {
        return Err(SandboxError::HostCallRejected(
            "WRITE_SCOPE_REQUIRED: missing notebook:write scope or writable domain".into(),
        ));
    }
    let mut args = json!({
        "domain": "notebook",
        "local_id": preview.local_id,
        "title": preview.title,
        "operation_id": operation_id,
        "text": proposed_text,
        "shared": shared,
    });
    if let Some(ref expected) = preview.prior_revision_id {
        args.as_object_mut()
            .unwrap()
            .insert("expected_revision".into(), Value::String(expected.clone()));
    }
    native_governed_call(session, true, "orraenix_document_publish", &args)
}
