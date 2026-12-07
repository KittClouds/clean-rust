//! Bounded MCP stdio surface for the native numerical organ.
//!
//! The surface follows the historical gateway's protocol shape: JSON-RPC 2.0, protocol version
//! 2025-11-25, `initialize` before anything else, `tools/list`, and `tools/call` answered with
//! `content`, `structuredContent` and `isError`. It is a sibling server. It is not a tool inside the
//! historical BC1 gateway, whose workspace is protected and unchanged. Each tool call becomes one
//! wire request and is answered by the same bounded handler as the line gateway, so admission,
//! permission, currentness and error codes have a single implementation.

use memory_ascent_vector::wire::{handle_frame, MAX_FRAME_BYTES, MAX_RESPONSE_BYTES};
use memory_ascent_vector::NativeVectorOrgan;
use serde_json::{json, Map, Value};

pub const PROTOCOL_VERSION: &str = "2025-11-25";
pub const SERVER_NAME: &str = "memory-ascent-first-breath-native";
pub const SERVER_VERSION: &str = "0.1.0";

/// The complete tool roster. Each tool maps to one wire operation.
pub const TOOL_NAMES: [&str; 6] = [
    "vector_describe",
    "vector_inspect",
    "vector_activate",
    "vector_search",
    "vector_resolve",
    "vector_release",
];

pub struct McpServer {
    organ: NativeVectorOrgan,
    initialize_replied: bool,
    initialized: bool,
}

impl McpServer {
    pub fn new(organ: NativeVectorOrgan) -> Self {
        Self {
            organ,
            initialize_replied: false,
            initialized: false,
        }
    }

    /// Handles one message. Returns the serialized response, or `None` for a notification.
    pub fn process_frame(&mut self, frame: &[u8]) -> Option<Vec<u8>> {
        if frame.len() > MAX_FRAME_BYTES {
            return Some(rpc_error(
                Value::Null,
                -32600,
                "request exceeds the 1 MiB frame limit",
            ));
        }
        let request: Value = match serde_json::from_slice(frame) {
            Ok(value) => value,
            Err(_) => return Some(rpc_error(Value::Null, -32700, "request is not valid JSON")),
        };
        let id = request.get("id").cloned();
        if request.get("jsonrpc").and_then(Value::as_str) != Some("2.0") {
            return Some(rpc_error(
                id.unwrap_or(Value::Null),
                -32600,
                "jsonrpc must be \"2.0\"",
            ));
        }
        let Some(method) = request.get("method").and_then(Value::as_str) else {
            return Some(rpc_error(
                id.unwrap_or(Value::Null),
                -32600,
                "method must be a string",
            ));
        };
        let params = request.get("params").cloned().unwrap_or_else(|| json!({}));
        let outcome = self.handle(method, params);
        // A notification carries no id and receives no response, whatever its outcome.
        let id = id?;
        let bytes = match outcome {
            Ok(result) => {
                serde_json::to_vec(&json!({"jsonrpc": "2.0", "id": id, "result": result}))
                    .unwrap_or_default()
            }
            Err((code, message)) => rpc_error(id.clone(), code, &message),
        };
        if bytes.len() > MAX_RESPONSE_BYTES {
            return Some(rpc_error(
                id,
                -32603,
                "response exceeds the 1 MiB response limit",
            ));
        }
        Some(bytes)
    }

    fn handle(&mut self, method: &str, params: Value) -> Result<Value, (i64, String)> {
        match method {
            "initialize" => self.initialize(&params),
            "notifications/initialized" => {
                if !self.initialize_replied {
                    return Err((
                        -32002,
                        "initialize must complete before the initialized notification".into(),
                    ));
                }
                self.initialized = true;
                Ok(Value::Null)
            }
            "ping" => {
                if !self.initialize_replied {
                    return Err((-32002, "initialize must complete before ping".into()));
                }
                Ok(json!({}))
            }
            "tools/list" => {
                self.require_initialized()?;
                Ok(json!({"tools": tool_definitions()}))
            }
            "tools/call" => {
                self.require_initialized()?;
                Ok(self.call_tool(&params))
            }
            other => Err((-32601, format!("method not found: {other}"))),
        }
    }

    fn initialize(&mut self, params: &Value) -> Result<Value, (i64, String)> {
        if self.initialize_replied {
            return Err((-32600, "initialize may be called only once".into()));
        }
        let version = params
            .get("protocolVersion")
            .and_then(Value::as_str)
            .unwrap_or("");
        if version != PROTOCOL_VERSION {
            return Err((
                -32602,
                format!("unsupported protocol version; this server speaks {PROTOCOL_VERSION}"),
            ));
        }
        self.initialize_replied = true;
        Ok(json!({
            "protocolVersion": PROTOCOL_VERSION,
            "capabilities": {"tools": {"listChanged": false}},
            "serverInfo": {"name": SERVER_NAME, "version": SERVER_VERSION},
            "instructions": "Synchronous local numerical gateway. Activate one generation, then search. One request at a time."
        }))
    }

    fn require_initialized(&self) -> Result<(), (i64, String)> {
        if self.initialized {
            Ok(())
        } else {
            Err((
                -32002,
                "the initialized notification must be sent before this request".into(),
            ))
        }
    }

    fn call_tool(&mut self, params: &Value) -> Value {
        let Some(name) = params.get("name").and_then(Value::as_str) else {
            return tool_failure("INVALID_TOOL_CALL", "tools/call requires a string name");
        };
        let arguments = params
            .get("arguments")
            .cloned()
            .unwrap_or_else(|| json!({}));
        let request = match wire_request(name, arguments) {
            Ok(request) => request,
            Err(message) => return tool_failure("INVALID_TOOL_CALL", &message),
        };
        let frame = serde_json::to_vec(&request).unwrap_or_default();
        let reply: Value =
            serde_json::from_slice(&handle_frame(&mut self.organ, &frame)).unwrap_or(Value::Null);
        if reply["ok"] == Value::Bool(true) {
            tool_success(name, reply["result"].clone())
        } else {
            tool_failure(
                reply["error"]["code"].as_str().unwrap_or("INTERNAL_ERROR"),
                reply["error"]["message"]
                    .as_str()
                    .unwrap_or("the organ returned no message"),
            )
        }
    }
}

/// Translates one tool call into one wire request. The operation comes from the tool name, so an
/// `op` argument is refused rather than trusted.
fn wire_request(name: &str, arguments: Value) -> Result<Value, String> {
    let operation = match name {
        "vector_describe" | "vector_release" => {
            if arguments
                .as_object()
                .is_some_and(|fields| !fields.is_empty())
            {
                return Err(format!("{name} takes no arguments"));
            }
            return Ok(
                json!({"op": if name == "vector_describe" { "describe" } else { "release" }}),
            );
        }
        "vector_inspect" => "inspect",
        "vector_activate" => "activate",
        "vector_search" => "acquire",
        "vector_resolve" => "resolve",
        other => {
            return Err(format!(
                "unknown tool {other}; the roster is {}",
                TOOL_NAMES.join(", ")
            ))
        }
    };
    let Value::Object(fields) = arguments else {
        return Err("tool arguments must be a JSON object".into());
    };
    if fields.contains_key("op") {
        return Err("the operation is selected by the tool name, not by an op argument".into());
    }
    let mut request = Map::new();
    request.insert("op".into(), Value::String(operation.into()));
    request.extend(fields);
    Ok(Value::Object(request))
}

fn rpc_error(id: Value, code: i64, message: &str) -> Vec<u8> {
    serde_json::to_vec(
        &json!({"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": message}}),
    )
    .unwrap_or_default()
}

fn tool_success(name: &str, data: Value) -> Value {
    json!({
        "content": [{"type": "text", "text": format!("{name} completed")}],
        "structuredContent": {"data": data},
        "isError": false
    })
}

fn tool_failure(code: &str, message: &str) -> Value {
    json!({
        "content": [{"type": "text", "text": message}],
        "structuredContent": {"error": {"code": code, "message": message}},
        "isError": true
    })
}

fn generation_schema() -> Value {
    json!({
        "type": "object",
        "properties": {
            "resource_id": {"type": "string", "minLength": 1, "maxLength": 512},
            "revision_id": {"type": "string", "minLength": 1, "maxLength": 512}
        },
        "required": ["resource_id", "revision_id"],
        "additionalProperties": false
    })
}

fn tool_definitions() -> Vec<Value> {
    let empty = json!({"type": "object", "properties": {}, "additionalProperties": false});
    let policy = json!({"type": "string", "enum": ["require_current", "allow_historical"]});
    let denied = json!({"type": "array", "items": generation_schema(), "maxItems": 4096});
    vec![
        json!({
            "name": "vector_describe",
            "description": "Capabilities, envelope, identity and residency of the organ. No arguments.",
            "inputSchema": empty.clone()
        }),
        json!({
            "name": "vector_inspect",
            "description": "Durable eligibility of one generation (CURRENT, STALE, UNAVAILABLE or INVALID), evaluated now.",
            "inputSchema": {"type": "object", "properties": {"generation": generation_schema()}, "required": ["generation"], "additionalProperties": false}
        }),
        json!({
            "name": "vector_activate",
            "description": "Make one generation executable. Refined activation requires exact backing and never falls back to compact.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "generation": generation_schema(),
                    "profile": {"type": "string", "enum": ["compact", "refined"]},
                    "policy": policy.clone()
                },
                "required": ["generation", "profile"],
                "additionalProperties": false
            }
        }),
        json!({
            "name": "vector_search",
            "description": "Bounded numerical acquisition over the activated generation. query is a finite f32 vector of the space dimension, unit-normalized. Returns at most 128 hits with occurrence, source and score_bits.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "space_id": {"type": "string", "pattern": "^[0-9a-f]{64}$"},
                    "query": {"type": "array", "items": {"type": "number"}, "minItems": 8, "maxItems": 768},
                    "top_k": {"type": "integer", "minimum": 1, "maximum": 128},
                    "mode": {"type": "string", "enum": ["approximate", "shortlist_exact_refined"]},
                    "depth": {"type": "integer", "minimum": 1, "maximum": 512},
                    "policy": policy.clone(),
                    "denied_sources": denied.clone()
                },
                "required": ["space_id", "query", "top_k", "mode"],
                "additionalProperties": false
            }
        }),
        json!({
            "name": "vector_resolve",
            "description": "Stored interval and digest for one occurrence ordinal of a generation. Never returns the whole source payload.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "generation": generation_schema(),
                    "ordinal": {"type": "integer", "minimum": 0, "maximum": 4095},
                    "policy": policy,
                    "denied_sources": denied
                },
                "required": ["generation", "ordinal"],
                "additionalProperties": false
            }
        }),
        json!({
            "name": "vector_release",
            "description": "Return the activated generation to dormancy. The store is not changed. No arguments.",
            "inputSchema": empty
        }),
    ]
}
