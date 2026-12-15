use crate::actor::ActorSession;
use crate::{serialize_report_within_budget, LoomBroker};
use loom_contracts::{
    authorized_guest_tools, generate_typescript_dts, search_tools_catalog, ToolContractEntry,
};
use loom_sandbox::job_object::RunCancellation;
use loom_sandbox::SandboxBudget;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::sync::Mutex;

pub const MAX_CODE_BYTES: usize = 65_536;
pub const MAX_INPUTS_BYTES: usize = 65_536;

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub enum CancelKey {
    Explicit(String),
    JsonRpcNum(i64),
    JsonRpcStr(String),
}

impl CancelKey {
    pub fn from_jsonrpc_id(id: &Value) -> Option<Self> {
        if let Some(n) = id.as_i64() {
            Some(Self::JsonRpcNum(n))
        } else if let Some(s) = id.as_str() {
            Some(Self::JsonRpcStr(s.to_string()))
        } else {
            None
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct McpToolDescriptor {
    pub name: String,
    pub description: String,
    #[serde(rename = "inputSchema")]
    pub input_schema: Value,
    pub annotations: Value,
}

/// Generates the 4 read-only Loom discovery, execution & cancellation MCP descriptors cleanly.
pub fn loom_mcp_descriptors() -> Vec<McpToolDescriptor> {
    vec![
        McpToolDescriptor {
            name: "orraenix_tools_search".into(),
            description: "Search caller-authorized read-only ORRÆNIX capabilities with compact metadata and no full-schema bloat.".into(),
            input_schema: json!({
                "type": "object",
                "properties": {
                    "query": { "type": "string", "maxLength": 256 },
                    "limit": { "type": "integer", "minimum": 1, "maximum": 50 }
                },
                "required": ["query"],
                "additionalProperties": false
            }),
            annotations: json!({ "readOnlyHint": true, "destructiveHint": false, "openWorldHint": false }),
        },
        McpToolDescriptor {
            name: "orraenix_tools_describe".into(),
            description: "Emit exact JSON schemas and TypeScript .d.ts ambient declarations scoped strictly to caller-authorized read tools.".into(),
            input_schema: json!({
                "type": "object",
                "properties": {
                    "tools": { "type": "array", "items": { "type": "string" }, "maxItems": 64 },
                    "format": { "type": "string", "enum": ["dts", "json", "both"] }
                },
                "additionalProperties": false
            }),
            annotations: json!({ "readOnlyHint": true, "destructiveHint": false, "openWorldHint": false }),
        },
        McpToolDescriptor {
            name: "orraenix_program_run".into(),
            description: "Execute a plain JavaScript read-only investigation inside an isolated OS-confined V8 worker against authorized ORRÆNIX tools and population handles.".into(),
            input_schema: json!({
                "type": "object",
                "properties": {
                    "code": { "type": "string", "minLength": 1, "maxLength": 65536 },
                    "inputs": { "type": "object" },
                    "cancel_id": { "type": "string", "maxLength": 128 },
                    "budget": {
                        "type": "object",
                        "properties": {
                            "wall_ms": { "type": "integer", "minimum": 50, "maximum": 30000 },
                            "native_calls": { "type": "integer", "minimum": 1, "maximum": 128 },
                            "bytes_read": { "type": "integer", "minimum": 256, "maximum": 4194304 },
                            "output_bytes": { "type": "integer", "minimum": 64, "maximum": 131072 }
                        }
                    },
                    "explicit_pin": {
                        "type": "object",
                        "properties": { "key": { "type": "string" }, "value": { "type": "string" } },
                        "required": ["key", "value"]
                    }
                },
                "required": ["code"],
                "additionalProperties": false
            }),
            annotations: json!({ "readOnlyHint": true, "destructiveHint": false, "openWorldHint": false }),
        },
        McpToolDescriptor {
            name: "orraenix_program_cancel".into(),
            description: "Cancel a specific in-flight or queued Loom program by explicit cancel_id without disturbing other runs.".into(),
            input_schema: json!({
                "type": "object",
                "properties": {
                    "cancel_id": { "type": "string", "minLength": 1, "maxLength": 128 }
                },
                "required": ["cancel_id"],
                "additionalProperties": false
            }),
            annotations: json!({ "readOnlyHint": true, "destructiveHint": false, "openWorldHint": false }),
        },
    ]
}

pub fn trigger_cancel_key(
    active_cancels: &Mutex<BTreeMap<CancelKey, RunCancellation>>,
    key: &CancelKey,
) -> bool {
    if let Ok(guard) = active_cancels.lock() {
        if let Some(entry) = guard.get(key) {
            entry.trigger();
            return true;
        }
    }
    false
}

/// Strictly clamps any caller-requested budget to `<= session.max_budget` (callers may narrow, never inflate!).
pub fn clamp_caller_budget(session_max: &SandboxBudget, args: &Value) -> SandboxBudget {
    let mut b = session_max.clone();
    if let Some(req) = args.get("budget").and_then(Value::as_object) {
        if let Some(w) = req.get("wall_ms").and_then(Value::as_u64) {
            b.wall_ms = w.min(session_max.wall_ms).max(50);
        }
        if let Some(nc) = req.get("native_calls").and_then(Value::as_u64) {
            b.native_calls = (nc as usize).min(session_max.native_calls).max(1);
        }
        if let Some(br) = req.get("bytes_read").and_then(Value::as_u64) {
            b.bytes_read = (br as usize).min(session_max.bytes_read).max(256);
        }
        if let Some(ob) = req.get("output_bytes").and_then(Value::as_u64) {
            b.output_bytes = (ob as usize).min(session_max.output_bytes).max(64);
        }
    }
    b
}

pub fn dispatch_loom_mcp(
    broker: &mut LoomBroker,
    session: &ActorSession,
    method: &str,
    params: &Value,
    active_cancels: &Mutex<BTreeMap<CancelKey, RunCancellation>>,
    preregistered_cancel: Option<RunCancellation>,
) -> Value {
    match method {
        "tools/list" => {
            if !session.can_read() {
                return json!({ "result": { "tools": [] } });
            }
            json!({ "result": { "tools": loom_mcp_descriptors() } })
        }
        "tools/call" => {
            if !session.can_read() {
                return json!({
                    "result": {
                        "isError": true,
                        "content": [{ "type": "text", "text": "RESOURCE_UNAVAILABLE_OR_DENIED" }]
                    }
                });
            }
            let name = params.get("name").and_then(Value::as_str).unwrap_or_default();
            let args = params.get("arguments").cloned().unwrap_or_else(|| json!({}));
            let authorized: Vec<&ToolContractEntry> = authorized_guest_tools(
                &broker.matrix,
                session.channel,
                session.allow_disposable_foundry,
            );

            match name {
                "orraenix_tools_search" => {
                    let query = args.get("query").and_then(Value::as_str).unwrap_or_default();
                    let limit = args.get("limit").and_then(Value::as_u64).unwrap_or(10) as usize;
                    let matches = search_tools_catalog(&authorized, query, limit);
                    let summaries: Vec<Value> = matches
                        .into_iter()
                        .map(|t| {
                            json!({
                                "name": t.name,
                                "js_method": loom_contracts::js_method_name(&t.name),
                                "surface_group": t.surface_group,
                                "domains": t.domains_supported,
                                "max_result_bytes": t.max_result_bytes,
                                "revision_pin_behavior": t.revision_pin_behavior,
                                "summary": t.description.chars().take(120).collect::<String>(),
                            })
                        })
                        .collect();
                    let out = json!({
                        "channel": format!("{:?}", session.channel),
                        "authorized_total": authorized.len(),
                        "matches": summaries,
                    });
                    json!({
                        "result": {
                            "isError": false,
                            "content": [{ "type": "text", "text": serde_json::to_string(&out).unwrap() }]
                        }
                    })
                }
                "orraenix_tools_describe" => {
                    let filter_names: Option<Vec<String>> = args
                        .get("tools")
                        .and_then(Value::as_array)
                        .map(|arr| arr.iter().filter_map(Value::as_str).map(str::to_string).collect());
                    let filtered: Vec<&ToolContractEntry> = match filter_names {
                        Some(ref wanted) if !wanted.is_empty() => authorized
                            .iter()
                            .copied()
                            .filter(|t| wanted.contains(&t.name))
                            .collect(),
                        _ => authorized.clone(),
                    };
                    let fmt = args.get("format").and_then(Value::as_str).unwrap_or("both");
                    let channel_label = format!("{:?}", session.channel);
                    let dts = if fmt == "json" {
                        Value::Null
                    } else {
                        Value::String(generate_typescript_dts(&filtered, &channel_label))
                    };
                    let schemas = if fmt == "dts" {
                        Value::Null
                    } else {
                        Value::Array(
                            filtered
                                .iter()
                                .map(|t| {
                                    json!({
                                        "name": t.name,
                                        "js_method": loom_contracts::js_method_name(&t.name),
                                        "input_schema": t.input_schema,
                                        "max_result_bytes": t.max_result_bytes,
                                        "paging_contract": t.paging_contract,
                                    })
                                })
                                .collect(),
                        )
                    };
                    let payload = json!({
                        "channel": channel_label,
                        "count": filtered.len(),
                        "dts": dts,
                        "schemas": schemas,
                    });
                    json!({
                        "result": {
                            "isError": false,
                            "content": [{ "type": "text", "text": serde_json::to_string(&payload).unwrap() }]
                        }
                    })
                }
                "orraenix_program_run" => {
                    let Some(code) = args.get("code").and_then(Value::as_str) else {
                        return json!({ "error": { "code": -32602, "message": "missing code" } });
                    };
                    if code.len() > MAX_CODE_BYTES {
                        return json!({ "error": { "code": -32602, "message": "code exceeds 65536 byte limit" } });
                    }
                    let inputs = args.get("inputs").cloned().unwrap_or_else(|| json!({}));
                    if serde_json::to_vec(&inputs).map(|v| v.len()).unwrap_or(usize::MAX) > MAX_INPUTS_BYTES {
                        return json!({ "error": { "code": -32602, "message": "inputs exceed 65536 byte limit" } });
                    }
                    let budget = clamp_caller_budget(&session.max_budget, &args);
                    let explicit_pin = args.get("explicit_pin").and_then(|p| {
                        Some((p.get("key")?.as_str()?, p.get("value")?.as_str()?))
                    });
                    let cancel = preregistered_cancel.unwrap_or_else(|| RunCancellation::new(0));
                    let mut report = broker.run_program_with_cancel(
                        session,
                        code,
                        inputs,
                        budget,
                        &cancel,
                        explicit_pin,
                    );
                    let serialized = serialize_report_within_budget(&mut report);
                    json!({
                        "result": {
                            "isError": !report.ok,
                            "content": [{ "type": "text", "text": serialized }]
                        }
                    })
                }
                "orraenix_program_cancel" => {
                    let cid = args.get("cancel_id").and_then(Value::as_str).unwrap_or_default();
                    let found = trigger_cancel_key(active_cancels, &CancelKey::Explicit(cid.to_string()));
                    json!({
                        "result": {
                            "isError": false,
                            "content": [{ "type": "text", "text": serde_json::to_string(&json!({"cancelled": found})).unwrap() }]
                        }
                    })
                }
                _ => json!({ "error": { "code": -32602, "message": "Unknown tool or invalid arguments" } }),
            }
        }
        _ => json!({ "error": { "code": -32601, "message": "Method not found" } }),
    }
}
