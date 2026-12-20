//! Composite MCP router for the BC1-03 numerical successor.
//!
//! The inherited BC1-03 server owns the session state machine and the eight
//! inherited tools over the BC1-03 store. The numerical server owns six vector
//! tools over the organ store. The router keeps both session state machines in
//! step, sends each `tools/call` to exactly one authority, and merges only the
//! tool roster. Every frame that is not a numerical tool call goes to the
//! inherited server exactly as received.

use std::{
    collections::HashSet,
    io::{self, BufRead, Write},
};

use memory_ascent_bc1_03::{
    AuthorizationPolicy, Database, Frame, McpServer as InheritedServer, WriteScope,
    parse_strict_json, read_bounded_frame,
};
use memory_ascent_first_breath::mcp::{
    McpServer as NumericalServer, TOOL_NAMES as NUMERICAL_TOOL_NAMES,
};
use memory_ascent_vector::NativeVectorOrgan;
use serde_json::{Value, json};

pub const SUCCESSOR_SERVER_NAME: &str = "memory-ascent-bc1-03-numerical-gateway";
pub const SUCCESSOR_SERVER_VERSION: &str = "0.4.0";

const MAX_RESPONSE_BYTES: usize = 1024 * 1024;
const LINE_BUFFER_BYTES: usize = 64 * 1024;

pub struct CompositeServer {
    inherited: InheritedServer,
    numerical: Option<NumericalServer>,
}

impl CompositeServer {
    pub fn new(
        db: Database,
        policy: AuthorizationPolicy,
        scope: WriteScope,
        numerical_store: Option<NativeVectorOrgan>,
    ) -> Self {
        Self {
            inherited: InheritedServer::new(db, policy, scope),
            numerical: numerical_store.map(NumericalServer::new),
        }
    }

    pub fn numerical_enabled(&self) -> bool {
        self.numerical.is_some()
    }

    /// Answers one request frame. Returns `None` for notifications.
    pub fn process_frame(&mut self, frame: &[u8]) -> Option<Vec<u8>> {
        // A frame the inherited server rejects at the strict parse is answered by it,
        // so the error bytes are the ones the inherited server produces alone.
        let value = match parse_strict_json(frame) {
            Ok(value) => value,
            Err(_) => return self.inherited.process_frame(frame),
        };
        match value.get("method").and_then(Value::as_str) {
            Some("initialize") => self.initialize(frame, &value),
            Some("notifications/initialized") => {
                if let Some(numerical) = self.numerical.as_mut() {
                    // Notifications have no response; the numerical session must
                    // follow the inherited session through the same handshake.
                    numerical.process_frame(frame);
                }
                self.inherited.process_frame(frame)
            }
            Some("tools/list") => self.tools_list(frame, &value),
            Some("tools/call") if self.is_numerical_call(&value) => self
                .numerical
                .as_mut()
                .and_then(|numerical| numerical.process_frame(frame)),
            _ => self.inherited.process_frame(frame),
        }
    }

    fn is_numerical_call(&self, value: &Value) -> bool {
        self.numerical.is_some()
            && value
                .pointer("/params/name")
                .and_then(Value::as_str)
                .is_some_and(|name| NUMERICAL_TOOL_NAMES.contains(&name))
    }

    fn initialize(&mut self, frame: &[u8], value: &Value) -> Option<Vec<u8>> {
        let id = request_id(value);
        let response = self.inherited.process_frame(frame)?;
        let Some(mut body) = decode(&response) else {
            return Some(response);
        };
        if body.get("result").is_none() {
            // The inherited server refused the handshake; the numerical session stays closed.
            return Some(response);
        }
        if let Some(numerical) = self.numerical.as_mut() {
            let synced = numerical
                .process_frame(frame)
                .as_deref()
                .and_then(decode)
                .is_some_and(|reply| reply.get("result").is_some());
            if !synced {
                return Some(internal_error(
                    id,
                    "numerical surface did not follow the inherited handshake",
                ));
            }
        }
        if let Some(result) = body.get_mut("result") {
            result["serverInfo"] =
                json!({"name": SUCCESSOR_SERVER_NAME, "version": SUCCESSOR_SERVER_VERSION});
        }
        Some(encode(&body, id))
    }

    fn tools_list(&mut self, frame: &[u8], value: &Value) -> Option<Vec<u8>> {
        let id = request_id(value);
        let response = self.inherited.process_frame(frame)?;
        let Some(numerical) = self.numerical.as_mut() else {
            return Some(response);
        };
        let Some(mut body) = decode(&response) else {
            return Some(response);
        };
        if body.get("result").is_none() {
            return Some(response);
        }
        let Some(reply) = numerical.process_frame(frame).as_deref().and_then(decode) else {
            return Some(internal_error(
                id,
                "numerical surface returned no tool roster",
            ));
        };
        let Some(extra) = reply
            .pointer("/result/tools")
            .and_then(Value::as_array)
            .cloned()
        else {
            return Some(internal_error(id, "numerical tool roster is malformed"));
        };
        let Some(tools) = body
            .pointer_mut("/result/tools")
            .and_then(Value::as_array_mut)
        else {
            return Some(internal_error(id, "inherited tool roster is malformed"));
        };
        let mut names: HashSet<String> = tools
            .iter()
            .filter_map(|tool| tool.get("name").and_then(Value::as_str).map(str::to_owned))
            .collect();
        for tool in extra {
            let name = tool
                .get("name")
                .and_then(Value::as_str)
                .unwrap_or_default()
                .to_owned();
            if !names.insert(name) {
                return Some(internal_error(id, "duplicate tool name across authorities"));
            }
            tools.push(tool);
        }
        Some(encode(&body, id))
    }
}

/// Serves newline-delimited frames until end of input, mirroring the inherited
/// stdio loop: oversized frames are discarded with an error line, and an
/// unterminated final frame closes the transport.
pub fn serve<R: BufRead, W: Write>(
    server: &mut CompositeServer,
    input: &mut R,
    output: &mut W,
) -> io::Result<()> {
    let mut buffer = Vec::with_capacity(LINE_BUFFER_BYTES);
    loop {
        match read_bounded_frame(input, &mut buffer)? {
            Frame::Eof => break,
            Frame::Oversized => {
                let line = error_bytes(
                    Value::Null,
                    -32600,
                    "request frame exceeds 1 MiB; frame discarded",
                );
                write_line(output, &line)?;
            }
            Frame::Unterminated => {
                let line = error_bytes(
                    Value::Null,
                    -32600,
                    "unterminated request frame; closing transport",
                );
                write_line(output, &line)?;
                break;
            }
            Frame::Message => {
                if buffer.last() == Some(&b'\r') {
                    buffer.pop();
                }
                if let Some(response) = server.process_frame(&buffer) {
                    write_line(output, &response)?;
                }
            }
        }
    }
    output.flush()
}

fn write_line<W: Write>(output: &mut W, bytes: &[u8]) -> io::Result<()> {
    output.write_all(bytes)?;
    output.write_all(b"\n")?;
    output.flush()
}

fn decode(bytes: &[u8]) -> Option<Value> {
    serde_json::from_slice(bytes).ok()
}

fn request_id(value: &Value) -> Value {
    value.get("id").cloned().unwrap_or(Value::Null)
}

fn encode(body: &Value, id: Value) -> Vec<u8> {
    match serde_json::to_vec(body) {
        Ok(bytes) if bytes.len() <= MAX_RESPONSE_BYTES => bytes,
        _ => internal_error(id, "response exceeds the 1 MiB response limit"),
    }
}

fn internal_error(id: Value, message: &str) -> Vec<u8> {
    error_bytes(id, -32603, message)
}

fn error_bytes(id: Value, code: i64, message: &str) -> Vec<u8> {
    serde_json::to_vec(&json!({
        "jsonrpc": "2.0",
        "id": id,
        "error": {"code": code, "message": message},
    }))
    .unwrap_or_else(|_| {
        b"{\"jsonrpc\":\"2.0\",\"id\":null,\"error\":{\"code\":-32603,\"message\":\"response serialization failed\"}}"
            .to_vec()
    })
}
