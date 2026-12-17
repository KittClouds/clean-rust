use crate::actor::ActorSession;
use crate::backends::HallLockDiscipline;
use crate::LoomBroker;
use loom_contracts::canonical_sha256_hex;
use loom_sandbox::{SandboxBudget, SandboxError};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;
use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::process::{Command, Stdio};
use std::sync::atomic::AtomicBool;
use std::sync::Arc;

pub const INVESTIGATION_SCHEMA: &str = "orraea/loom-investigation/v1";

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SavedInvestigation {
    pub schema: String,
    pub authority: String,
    pub investigation_id: String,
    pub creator_principal: String,
    pub code: String,
    pub program_sha256: String,
    pub inputs: Value,
    pub budget: SandboxBudget,
    pub authorized_schema_digest: String,
    pub pinned_generations: BTreeMap<String, String>,
    pub checkpoints: Vec<(String, Value)>,
    pub required_refs: Vec<Value>,
}

/// Write/read helper calling real `orraenix-workspace.exe` with explicit governed notebook write permission
/// ONLY when saving/proposing Notebook artifacts (never inside guest V8 execution).
pub fn native_governed_call(
    session: &ActorSession,
    allow_notebook_write: bool,
    tool: &str,
    args: &Value,
) -> Result<Value, SandboxError> {
    let cfg_dir = tempfile::tempdir().map_err(|e| SandboxError::WorkerSpawn(e.to_string()))?;
    let cfg_path = cfg_dir.path().join("governed.json");
    let writable: Vec<&str> = if allow_notebook_write && session.can_write_notebook() {
        vec!["notebook"]
    } else {
        vec![]
    };
    let cfg = json!({
        "database": session.database_path.to_string_lossy(),
        "principal": session.principal_id,
        "domains": session.domains.iter().collect::<Vec<_>>(),
        "writable": writable,
        "allow_functional_execution": false
    });
    fs::write(&cfg_path, serde_json::to_vec(&cfg).unwrap())
        .map_err(|e| SandboxError::WorkerSpawn(e.to_string()))?;

    let mut child = Command::new(&session.workspace_exe)
        .arg("serve")
        .arg(&cfg_path)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| SandboxError::WorkerSpawn(e.to_string()))?;

    let native_name = tool.strip_prefix("orraenix_").unwrap_or(tool);
    let m1 = serde_json::to_string(&json!({
        "jsonrpc": "2.0",
        "id": 1,
        "method": "initialize",
        "params": { "protocolVersion": "2024-11-05" }
    }))
    .unwrap();
    let m2 = serde_json::to_string(&json!({
        "jsonrpc": "2.0",
        "id": 2,
        "method": "tools/call",
        "params": { "name": native_name, "arguments": args }
    }))
    .unwrap();

    {
        let mut stdin = child.stdin.take().unwrap();
        stdin
            .write_all(format!("{m1}\n{m2}\n").as_bytes())
            .and_then(|_| stdin.flush())
            .map_err(|e| SandboxError::WorkerCrashed(e.to_string()))?;
    }

    let stdout = child.stdout.take().unwrap();
    let mut reader = BufReader::new(stdout);
    let mut line = String::new();
    let mut replies = Vec::new();
    while reader.read_line(&mut line).unwrap_or(0) > 0 {
        if !line.trim().is_empty() {
            if let Ok(v) = serde_json::from_str::<Value>(line.trim()) {
                replies.push(v);
            }
        }
        line.clear();
    }
    let _ = child.wait();

    let resp = replies
        .into_iter()
        .find(|r| r.get("id") == Some(&json!(2)))
        .ok_or_else(|| SandboxError::WorkerCrashed("missing governed native reply".into()))?;
    if let Some(err) = resp.get("error") {
        let msg = err.get("message").and_then(Value::as_str).unwrap_or("GovernedCallError");
        return Err(SandboxError::HostCallRejected(msg.to_string()));
    }
    let res = &resp["result"];
    if res.get("isError").and_then(Value::as_bool) == Some(true) {
        let msg = res["content"][0]["text"]
            .as_str()
            .unwrap_or("RESOURCE_UNAVAILABLE_OR_DENIED");
        return Err(SandboxError::HostCallRejected(msg.to_string()));
    }
    let txt = res["content"][0]["text"].as_str().unwrap_or("null");
    Ok(serde_json::from_str(txt).unwrap_or_else(|_| Value::String(txt.to_string())))
}

pub fn save_investigation_to_notebook(
    session: &ActorSession,
    inv: &SavedInvestigation,
    operation_id: &str,
    expected_revision: Option<&str>,
    shared: bool,
) -> Result<Value, SandboxError> {
    if !session.can_write_notebook() {
        return Err(SandboxError::HostCallRejected(
            "WRITE_SCOPE_REQUIRED: session lacks notebook:write".into(),
        ));
    }
    assert_eq!(inv.schema, INVESTIGATION_SCHEMA);
    assert_eq!(inv.authority, "proposed");
    let text = serde_json::to_string_pretty(inv).map_err(|e| SandboxError::GuestRuntime(e.to_string()))?;
    let mut args = json!({
        "domain": "notebook",
        "local_id": inv.investigation_id,
        "title": format!("Loom Investigation: {}", inv.investigation_id),
        "operation_id": operation_id,
        "text": text,
        "shared": shared,
    });
    if let Some(rev) = expected_revision {
        args.as_object_mut()
            .unwrap()
            .insert("expected_revision".into(), Value::String(rev.to_string()));
    }
    native_governed_call(session, true, "orraenix_document_publish", &args)
}

pub fn inspect_saved_investigation(
    session: &ActorSession,
    local_id: &str,
) -> Result<(Value, SavedInvestigation), SandboxError> {
    let cur = native_governed_call(
        session,
        false,
        "orraenix_record_current",
        &json!({ "domain": "notebook", "local_id": local_id }),
    )?;
    let rev_id = cur["current_revision_id"]
        .as_str()
        .ok_or_else(|| SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()))?;
    let payload_len = cur["payload_length"].as_u64().unwrap_or(0) as usize;
    let slice = native_governed_call(
        session,
        false,
        "orraenix_source_read",
        &json!({
            "domain": "notebook",
            "reference": { "key": { "domain_id": "notebook", "local_id": local_id }, "revision_id": rev_id },
            "offset": 0,
            "length": payload_len.min(16384),
        }),
    )?;
    let raw_txt = slice["data"].as_str().unwrap_or_default();
    let inv: SavedInvestigation = serde_json::from_str(raw_txt)
        .map_err(|_| SandboxError::HostCallRejected("INVALID_INVESTIGATION_SCHEMA".into()))?;
    if inv.schema != INVESTIGATION_SCHEMA {
        return Err(SandboxError::HostCallRejected("UNSUPPORTED_INVESTIGATION_SCHEMA".into()));
    }
    Ok((cur, inv))
}

pub fn current_schema_digest_for_session(broker: &LoomBroker, session: &ActorSession) -> String {
    let names = broker.authorized_tool_names(session);
    canonical_sha256_hex(&json!(names))
}

pub fn sha256_str(s: &str) -> String {
    let mut h = Sha256::new();
    h.update(s.as_bytes());
    loom_contracts::hex_lower(&h.finalize())
}

/// Resume a previously saved investigation under the resuming actor's attenuated privileges,
/// checking program integrity, schema currency, pinned generations, and dependent source ACLs.
pub fn resume_investigation(
    broker: &mut LoomBroker,
    resumer: &ActorSession,
    local_id: &str,
    enforce_schema_pin: bool,
    cancel_flag: &Arc<AtomicBool>,
) -> Result<crate::ProgramRunReport, SandboxError> {
    let _hall_unused: Option<&HallLockDiscipline> = None;
    let (_cur_meta, inv) = inspect_saved_investigation(resumer, local_id)?;

    // Verify stored code digest integrity
    if sha256_str(&inv.code) != inv.program_sha256 {
        return Err(SandboxError::HostCallRejected("INVESTIGATION_DIGEST_MISMATCH".into()));
    }

    // Schema staleness check when pinned across clients
    if enforce_schema_pin {
        let cur_digest = current_schema_digest_for_session(broker, resumer);
        if cur_digest != inv.authorized_schema_digest {
            return Err(SandboxError::HostCallRejected("SCHEMA_STALE: authorized tool surface changed for resuming actor".into()));
        }
    }

    // Revalidate all declared dependent source references under the resumer's ACL BEFORE executing
    for rref in &inv.required_refs {
        let dom = rref
            .get("key")
            .and_then(|k| k.get("domain_id"))
            .and_then(Value::as_str)
            .unwrap_or("library");
        native_governed_call(
            resumer,
            false,
            "orraenix_record_inspect",
            &json!({ "domain": dom, "reference": rref }),
        )?;
    }

    // Carry explicit pin forward if present cleanly
    let explicit_pin = inv
        .pinned_generations
        .iter()
        .next()
        .map(|(k, v)| (k.as_str(), v.as_str()));

    let mut merged_inputs = inv.inputs.as_object().cloned().unwrap_or_default();
    merged_inputs.insert("resumed_checkpoints".into(), json!(inv.checkpoints));
    // Resuming acquires brand-new handles inside run_program (old handles from previous client never reused!)
    Ok(broker.run_program(
        resumer,
        &inv.code,
        Value::Object(merged_inputs),
        inv.budget,
        cancel_flag,
        explicit_pin,
    ))
}
