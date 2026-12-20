use std::{
    collections::HashSet,
    io::{self, BufRead, BufReader, Write},
};

use serde::{
    Deserialize, Deserializer,
    de::{self, MapAccess, SeqAccess, Visitor},
};
use serde_json::{Map, Number, Value, json};

use crate::{
    AuthorizationPolicy, ChangeSet, Database, NativeError, NativeOperation, NativeResponse,
    RelationDirection, RelationInput, RelationKind, ResourceHeadExpectation, ResourceMutation,
    RevisionInput, RevisionRef, WriteScope, dispatch_native,
    operations::{
        MAX_FRAME_BYTES, MAX_MUTATION_BYTES, MAX_RANGES, MAX_RESPONSE_BYTES, decode_hex,
        response_to_json,
    },
};

const PROTOCOL_VERSION: &str = "2025-11-25";
const MAX_JSON_DEPTH: usize = 64;
const MAX_ID_BYTES: usize = 128;
const SMALL_BUFFER: usize = 64 * 1024;

pub struct McpServer {
    db: Database,
    policy: AuthorizationPolicy,
    scope: WriteScope,
    initialize_replied: bool,
    session_ready: bool,
    request_buffer: Vec<u8>,
    response_buffer: Vec<u8>,
    active_request_capacity: usize,
    active_request_length: usize,
}

impl McpServer {
    pub fn new(db: Database, policy: AuthorizationPolicy, scope: WriteScope) -> Self {
        Self {
            db,
            policy,
            scope,
            initialize_replied: false,
            session_ready: false,
            request_buffer: Vec::with_capacity(SMALL_BUFFER),
            response_buffer: Vec::with_capacity(SMALL_BUFFER),
            active_request_capacity: 0,
            active_request_length: 0,
        }
    }

    pub fn buffer_capacities(&self) -> (usize, usize) {
        (
            self.request_buffer.capacity(),
            self.response_buffer.capacity(),
        )
    }

    pub fn dispatch(&mut self, operation: NativeOperation) -> Result<NativeResponse, NativeError> {
        dispatch_native(&mut self.db, self.policy, &self.scope, operation)
    }

    fn shrink_buffers(&mut self) {
        if self.request_buffer.capacity() > SMALL_BUFFER {
            self.request_buffer = Vec::with_capacity(SMALL_BUFFER);
        } else {
            self.request_buffer.clear();
        }
        if self.response_buffer.capacity() > SMALL_BUFFER {
            self.response_buffer = Vec::with_capacity(SMALL_BUFFER);
        } else {
            self.response_buffer.clear();
        }
    }

    pub fn process_frame(&mut self, frame: &[u8]) -> Option<Vec<u8>> {
        if frame.len() > MAX_FRAME_BYTES || nesting_depth(frame).is_err() {
            return Some(error_response(
                Value::Null,
                -32600,
                "request exceeds frame or nesting limit",
            ));
        }
        let parsed = match parse_strict_json(frame) {
            Ok(value) => value,
            Err(message) => return Some(error_response(Value::Null, -32700, &message)),
        };
        let request = match parse_request(parsed) {
            Ok(request) => request,
            Err((id, code, message)) => return id.map(|id| error_response(id, code, &message)),
        };
        if request.id.is_none() {
            if request.method == "notifications/initialized" && self.initialize_replied {
                self.session_ready = true;
            }
            return None;
        }
        let id = request.id.expect("checked response id");
        let result = self.handle_request(&request.method, request.params);
        let response = match result {
            Ok(value) => json!({"jsonrpc":"2.0","id":id,"result":value}),
            Err((code, message)) => {
                json!({"jsonrpc":"2.0","id":id,"error":{"code":code,"message":bounded_text(&message, 1024)}})
            }
        };
        match bounded_serialize(&response, &mut self.response_buffer) {
            Ok(()) => Some(std::mem::take(&mut self.response_buffer)),
            Err(()) => {
                self.response_buffer.clear();
                Some(error_response(
                    id,
                    -32603,
                    "response exceeds the 1 MiB response limit",
                ))
            }
        }
    }

    fn handle_request(&mut self, method: &str, params: Value) -> Result<Value, (i64, String)> {
        match method {
            "initialize" => {
                if self.initialize_replied {
                    return Err((-32600, "initialize may be called only once".into()));
                }
                let object = object(
                    &params,
                    &["_meta", "protocolVersion", "capabilities", "clientInfo"],
                    &["protocolVersion", "capabilities", "clientInfo"],
                )?;
                if object.contains_key("_meta") {
                    ensure_object_value(object.get("_meta"), "_meta")?;
                }
                let version = string(object.get("protocolVersion"), "protocolVersion", 64)?;
                let _client_version = version;
                ensure_object_value(object.get("capabilities"), "capabilities")?;
                let client = object
                    .get("clientInfo")
                    .and_then(Value::as_object)
                    .ok_or((-32602, "clientInfo must be an object".into()))?;
                check_fields(
                    client,
                    &[
                        "name",
                        "version",
                        "title",
                        "description",
                        "websiteUrl",
                        "icons",
                    ],
                    &["name", "version"],
                )?;
                self.initialize_replied = true;
                Ok(json!({
                    "protocolVersion":PROTOCOL_VERSION,
                    "capabilities":{"tools":{"listChanged":false}},
                    "serverInfo":{"name":"memory-ascent-native-gateway","version":"0.3.0"},
                    "instructions":"Synchronous local gateway. One operation at a time; no pending application request queue."
                }))
            }
            "notifications/initialized" => Err((
                -32600,
                "initialized is a notification and has no response".into(),
            )),
            "ping" => {
                if !self.initialize_replied {
                    return Err((-32002, "initialize must complete before ping".into()));
                }
                let ping = object(&params, &["_meta"], &[])?;
                if ping.contains_key("_meta") {
                    ensure_object_value(ping.get("_meta"), "_meta")?;
                }
                Ok(json!({}))
            }
            "tools/list" => {
                self.require_initialized()?;
                let list = object(&params, &["_meta", "cursor"], &[])?;
                if list.contains_key("_meta") {
                    ensure_object_value(list.get("_meta"), "_meta")?;
                }
                if list.get("cursor").is_some_and(|v| !v.is_string()) {
                    return Err((-32602, "cursor must be a string".into()));
                }
                Ok(json!({"tools":tool_definitions()}))
            }
            "tools/call" => {
                self.require_initialized()?;
                let call = object(&params, &["name", "arguments", "_meta"], &["name"])?;
                if call.contains_key("_meta") {
                    ensure_object_value(call.get("_meta"), "_meta")?;
                }
                let name = string(call.get("name"), "name", 80)?;
                let arguments = call.get("arguments").cloned().unwrap_or_else(|| json!({}));
                if name == "changeset_apply" {
                    if let Err(error) = preauthorize_mutation(&arguments, self.policy, &self.scope)
                    {
                        return Ok(tool_error(error.code, &error.message));
                    }
                }
                let operation = parse_tool_arguments(&name, arguments).map_err(|e| (-32602, e))?;
                match self.dispatch(operation) {
                    Ok(response) => {
                        let mut data = response_to_json(&response);
                        if name == "system_status" {
                            if let Some(object) = data.as_object_mut() {
                                object.insert(
                                    "transport_memory".into(),
                                    json!({
                                        "active_request_bytes":self.active_request_length,
                                        "active_request_capacity_bytes":self.active_request_capacity,
                                        "response_buffer_capacity_bytes":self.response_buffer.capacity(),
                                        "request_buffer_retained_capacity_bytes":self.request_buffer.capacity(),
                                        "persistent_payload_snapshots":0,
                                        "queued_requests":0,
                                    }),
                                );
                            }
                        }
                        let data = exact_integer_wire(data);
                        let text =
                            serde_json::to_string(&data).map_err(|e| (-32603, e.to_string()))?;
                        Ok(
                            json!({"content":[{"type":"text","text":text}],"structuredContent":{"data":data},"isError":false}),
                        )
                    }
                    Err(error) => Ok(tool_error(error.code, &error.message)),
                }
            }
            _ => Err((-32601, "method not found".into())),
        }
    }

    fn require_initialized(&self) -> Result<(), (i64, String)> {
        if self.session_ready {
            Ok(())
        } else {
            Err((
                -32002,
                "notifications/initialized must complete the MCP handshake".into(),
            ))
        }
    }
}

fn tool_error(code: &str, message: &str) -> Value {
    let data = json!({"code":code,"message":bounded_text(message, 1024)});
    let text = serde_json::to_string(&data)
        .unwrap_or_else(|_| "{\"code\":\"INTERNAL\",\"message\":\"tool failure\"}".into());
    json!({"content":[{"type":"text","text":text}],"structuredContent":{"error":data},"isError":true})
}

fn preauthorize_mutation(
    args: &Value,
    policy: AuthorizationPolicy,
    scope: &WriteScope,
) -> Result<(), NativeError> {
    let denied = |message: &str| NativeError {
        code: "ACCESS_DENIED",
        message: message.into(),
    };
    if policy != AuthorizationPolicy::Writer {
        return Err(denied("launch policy is read-only"));
    }
    let Some(map) = args.as_object() else {
        return Ok(());
    };
    if map.get("scope_id").and_then(Value::as_str) != Some(scope.scope_id.as_str())
        || map.get("operation_class").and_then(Value::as_str) != Some("resource_revision_publish")
    {
        return Err(denied(
            "mutation scope or operation class is not authorized",
        ));
    }
    let Some(change) = map.get("change").and_then(Value::as_object) else {
        return Ok(());
    };
    if let Some(resources) = change.get("resources").and_then(Value::as_array) {
        for item in resources {
            if let Some(id) = item.get("resource_id").and_then(Value::as_str) {
                require_scope_prefix(scope, id)?;
            }
        }
    }
    if let Some(relations) = change.get("relations").and_then(Value::as_array) {
        for relation in relations {
            for endpoint in ["from", "to"] {
                if let Some(id) = relation
                    .get(endpoint)
                    .and_then(|value| value.get("resource_id"))
                    .and_then(Value::as_str)
                {
                    require_scope_prefix(scope, id)?;
                }
            }
        }
    }
    if let Some(heads) = map.get("expected_heads").and_then(Value::as_array) {
        for head in heads {
            if let Some(id) = head.get("resource_id").and_then(Value::as_str) {
                require_scope_prefix(scope, id)?;
            }
        }
    }
    Ok(())
}

fn require_scope_prefix(scope: &WriteScope, resource_id: &str) -> Result<(), NativeError> {
    if scope.resource_prefix.is_empty() || !resource_id.starts_with(&scope.resource_prefix) {
        return Err(NativeError {
            code: "ACCESS_DENIED",
            message: "resource is outside the launch-bound write scope".into(),
        });
    }
    Ok(())
}

pub fn run_stdio(db: Database, policy: AuthorizationPolicy, scope: WriteScope) -> io::Result<()> {
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut input = BufReader::new(stdin.lock());
    let mut output = io::BufWriter::new(stdout.lock());
    let mut server = McpServer::new(db, policy, scope);
    loop {
        match read_bounded_frame(&mut input, &mut server.request_buffer)? {
            Frame::Eof => break,
            Frame::Oversized => {
                let bytes = error_response(
                    Value::Null,
                    -32600,
                    "request frame exceeds 1 MiB; frame discarded",
                );
                output.write_all(&bytes)?;
                output.write_all(b"\n")?;
                output.flush()?;
                server.shrink_buffers();
            }
            Frame::Unterminated => {
                let bytes = error_response(
                    Value::Null,
                    -32600,
                    "unterminated request frame; closing transport",
                );
                output.write_all(&bytes)?;
                output.write_all(b"\n")?;
                output.flush()?;
                break;
            }
            Frame::Message => {
                if server.request_buffer.last() == Some(&b'\r') {
                    server.request_buffer.pop();
                }
                let request = std::mem::take(&mut server.request_buffer);
                server.active_request_capacity = request.capacity();
                server.active_request_length = request.len();
                let response = server.process_frame(&request);
                server.active_request_capacity = 0;
                server.active_request_length = 0;
                server.request_buffer = request;
                if let Some(response) = response {
                    output.write_all(&response)?;
                    output.write_all(b"\n")?;
                    output.flush()?;
                    let mut reusable = response;
                    reusable.clear();
                    server.response_buffer = if reusable.capacity() > SMALL_BUFFER {
                        Vec::with_capacity(SMALL_BUFFER)
                    } else {
                        reusable
                    };
                }
                server.shrink_buffers();
            }
        }
    }
    output.flush()
}

pub enum Frame {
    Eof,
    Message,
    Oversized,
    Unterminated,
}

pub fn read_bounded_frame(reader: &mut impl BufRead, buffer: &mut Vec<u8>) -> io::Result<Frame> {
    buffer.clear();
    let mut oversized = false;
    let mut saw_bytes = false;
    loop {
        let available = reader.fill_buf()?;
        if available.is_empty() {
            if !saw_bytes {
                return Ok(Frame::Eof);
            }
            return Ok(Frame::Unterminated);
        }
        let newline = available.iter().position(|byte| *byte == b'\n');
        let consumed = newline.map_or(available.len(), |index| index + 1);
        saw_bytes = true;
        let content_len = newline.unwrap_or(available.len());
        let room = MAX_FRAME_BYTES.saturating_sub(buffer.len());
        if !oversized && content_len <= room {
            buffer.extend_from_slice(&available[..content_len]);
        } else {
            oversized = true;
        }
        reader.consume(consumed);
        if newline.is_some() {
            if buffer.last() == Some(&b'\n') {
                buffer.pop();
            }
            return Ok(if oversized {
                buffer.clear();
                Frame::Oversized
            } else {
                Frame::Message
            });
        }
    }
}

fn bounded_serialize(value: &Value, output: &mut Vec<u8>) -> Result<(), ()> {
    output.clear();
    output
        .try_reserve(MAX_RESPONSE_BYTES.min(16 * 1024))
        .map_err(|_| ())?;
    let mut writer = BoundedWriter {
        output,
        limit: MAX_RESPONSE_BYTES,
    };
    serde_json::to_writer(&mut writer, value).map_err(|_| ())
}

struct BoundedWriter<'a> {
    output: &'a mut Vec<u8>,
    limit: usize,
}
impl Write for BoundedWriter<'_> {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        if bytes.len() > self.limit.saturating_sub(self.output.len()) {
            return Err(io::Error::other("bounded response buffer full"));
        }
        self.output.extend_from_slice(bytes);
        Ok(bytes.len())
    }
    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

fn error_response(id: Value, code: i64, message: &str) -> Vec<u8> {
    let value = json!({"jsonrpc":"2.0","id":id,"error":{"code":code,"message":bounded_text(message, 1024)}});
    serde_json::to_vec(&value).unwrap_or_else(|_| b"{\"jsonrpc\":\"2.0\",\"id\":null,\"error\":{\"code\":-32603,\"message\":\"response serialization failed\"}}".to_vec())
}

fn bounded_text(text: &str, max: usize) -> String {
    if text.len() <= max {
        return text.to_owned();
    }
    let mut end = max;
    while !text.is_char_boundary(end) {
        end -= 1;
    }
    text[..end].to_owned()
}

struct Request {
    id: Option<Value>,
    method: String,
    params: Value,
}

fn parse_request(value: Value) -> Result<Request, (Option<Value>, i64, String)> {
    let object = value
        .as_object()
        .ok_or((None, -32600, "request must be a JSON object".into()))?;
    if object
        .keys()
        .any(|key| !["jsonrpc", "id", "method", "params"].contains(&key.as_str()))
    {
        return Err((
            object.get("id").cloned(),
            -32600,
            "request contains an unsupported field".into(),
        ));
    }
    if object.get("jsonrpc").and_then(Value::as_str) != Some("2.0") {
        return Err((
            object.get("id").cloned(),
            -32600,
            "jsonrpc must be 2.0".into(),
        ));
    }
    let method = object.get("method").and_then(Value::as_str).ok_or((
        object.get("id").cloned(),
        -32600,
        "method must be a string".into(),
    ))?;
    if method.len() > 128 {
        return Err((
            object.get("id").cloned(),
            -32600,
            "method name exceeds 128 bytes".into(),
        ));
    }
    let id = object.get("id").cloned();
    if let Some(value) = &id {
        validate_id(value).map_err(|message| (id.clone(), -32600, message))?;
    }
    let params = object.get("params").cloned().unwrap_or_else(|| json!({}));
    if !params.is_object() {
        return Err((id, -32600, "params must be an object".into()));
    }
    Ok(Request {
        id,
        method: method.to_owned(),
        params,
    })
}

fn validate_id(id: &Value) -> Result<(), String> {
    match id {
        Value::String(text) if text.len() <= MAX_ID_BYTES => Ok(()),
        Value::String(_) => Err("request identifier exceeds 128 bytes".into()),
        Value::Number(number)
            if number
                .as_i64()
                .is_some_and(|value| value.unsigned_abs() <= 9_007_199_254_740_991)
                || number
                    .as_u64()
                    .is_some_and(|value| value <= 9_007_199_254_740_991) =>
        {
            Ok(())
        }
        _ => Err("request identifier must be a bounded string or safe integer".into()),
    }
}

fn nesting_depth(bytes: &[u8]) -> Result<(), ()> {
    let mut depth = 0_usize;
    let mut string = false;
    let mut escaped = false;
    for byte in bytes {
        if string {
            if escaped {
                escaped = false;
            } else if *byte == b'\\' {
                escaped = true;
            } else if *byte == b'"' {
                string = false;
            }
        } else {
            match byte {
                b'"' => string = true,
                b'{' | b'[' => {
                    depth += 1;
                    if depth > MAX_JSON_DEPTH {
                        return Err(());
                    }
                }
                b'}' | b']' => depth = depth.saturating_sub(1),
                _ => {}
            }
        }
    }
    Ok(())
}

pub fn parse_strict_json(bytes: &[u8]) -> Result<Value, String> {
    let mut deserializer = serde_json::Deserializer::from_slice(bytes);
    let strict = StrictValue::deserialize(&mut deserializer)
        .map_err(|error| bounded_text(&error.to_string(), 512))?;
    deserializer
        .end()
        .map_err(|error| bounded_text(&error.to_string(), 512))?;
    Ok(strict.into_value())
}

enum StrictValue {
    Null,
    Bool(bool),
    Number(Number),
    String(String),
    Array(Vec<StrictValue>),
    Object(Map<String, Value>),
}
impl StrictValue {
    fn into_value(self) -> Value {
        match self {
            Self::Null => Value::Null,
            Self::Bool(value) => Value::Bool(value),
            Self::Number(value) => Value::Number(value),
            Self::String(value) => Value::String(value),
            Self::Array(values) => Value::Array(values.into_iter().map(Self::into_value).collect()),
            Self::Object(values) => Value::Object(values),
        }
    }
}
impl<'de> Deserialize<'de> for StrictValue {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        struct StrictVisitor;
        impl<'de> Visitor<'de> for StrictVisitor {
            type Value = StrictValue;
            fn expecting(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
                formatter.write_str("a JSON value with unique object keys")
            }
            fn visit_unit<E: de::Error>(self) -> Result<Self::Value, E> {
                Ok(StrictValue::Null)
            }
            fn visit_none<E: de::Error>(self) -> Result<Self::Value, E> {
                Ok(StrictValue::Null)
            }
            fn visit_bool<E: de::Error>(self, value: bool) -> Result<Self::Value, E> {
                Ok(StrictValue::Bool(value))
            }
            fn visit_i64<E: de::Error>(self, value: i64) -> Result<Self::Value, E> {
                Ok(StrictValue::Number(Number::from(value)))
            }
            fn visit_u64<E: de::Error>(self, value: u64) -> Result<Self::Value, E> {
                Ok(StrictValue::Number(Number::from(value)))
            }
            fn visit_f64<E: de::Error>(self, value: f64) -> Result<Self::Value, E> {
                Number::from_f64(value)
                    .map(StrictValue::Number)
                    .ok_or_else(|| E::custom("non-finite number"))
            }
            fn visit_str<E: de::Error>(self, value: &str) -> Result<Self::Value, E> {
                Ok(StrictValue::String(value.to_owned()))
            }
            fn visit_string<E: de::Error>(self, value: String) -> Result<Self::Value, E> {
                Ok(StrictValue::String(value))
            }
            fn visit_seq<A: SeqAccess<'de>>(
                self,
                mut sequence: A,
            ) -> Result<Self::Value, A::Error> {
                let mut values = Vec::new();
                while let Some(value) = sequence.next_element()? {
                    if values.len() >= 16_384 {
                        return Err(de::Error::custom("array exceeds collection bound"));
                    }
                    values.push(value);
                }
                Ok(StrictValue::Array(values))
            }
            fn visit_map<A: MapAccess<'de>>(self, mut map: A) -> Result<Self::Value, A::Error> {
                let mut values = Map::new();
                let mut seen = HashSet::new();
                while let Some((key, value)) = map.next_entry::<String, StrictValue>()? {
                    if key.len() > 4096 {
                        return Err(de::Error::custom("object key exceeds 4096 bytes"));
                    }
                    if !seen.insert(key.clone()) {
                        return Err(de::Error::custom("duplicate JSON object key"));
                    }
                    if values.len() >= 16_384 {
                        return Err(de::Error::custom("object exceeds collection bound"));
                    }
                    values.insert(key, value.into_value());
                }
                Ok(StrictValue::Object(values))
            }
        }
        deserializer.deserialize_any(StrictVisitor)
    }
}

fn exact_integer_wire(value: Value) -> Value {
    match value {
        Value::Number(number) => {
            if number.as_u64().is_some_and(|n| n > 9_007_199_254_740_991)
                || number.as_i64().is_some_and(|n| n < -9_007_199_254_740_991)
            {
                Value::String(number.to_string())
            } else {
                Value::Number(number)
            }
        }
        Value::Array(values) => Value::Array(values.into_iter().map(exact_integer_wire).collect()),
        Value::Object(values) => Value::Object(
            values
                .into_iter()
                .map(|(key, value)| (key, exact_integer_wire(value)))
                .collect(),
        ),
        other => other,
    }
}

fn object<'a>(
    value: &'a Value,
    allowed: &[&str],
    required: &[&str],
) -> Result<&'a Map<String, Value>, (i64, String)> {
    let map = value
        .as_object()
        .ok_or((-32602, "arguments must be an object".into()))?;
    check_fields(map, allowed, required)?;
    Ok(map)
}
fn check_fields(
    map: &Map<String, Value>,
    allowed: &[&str],
    required: &[&str],
) -> Result<(), (i64, String)> {
    if map.keys().any(|key| !allowed.contains(&key.as_str())) {
        return Err((-32602, "object contains an unsupported field".into()));
    }
    if required.iter().any(|key| !map.contains_key(*key)) {
        return Err((-32602, "object is missing a required field".into()));
    }
    Ok(())
}
fn ensure_object_value(value: Option<&Value>, name: &str) -> Result<(), (i64, String)> {
    if value.is_some_and(Value::is_object) {
        Ok(())
    } else {
        Err((-32602, format!("{name} must be an object")))
    }
}
fn string(value: Option<&Value>, name: &str, max: usize) -> Result<String, (i64, String)> {
    let text = value
        .and_then(Value::as_str)
        .ok_or((-32602, format!("{name} must be a string")))?;
    if text.is_empty() || text.len() > max {
        return Err((-32602, format!("{name} length must be 1..={max} bytes")));
    }
    Ok(text.to_owned())
}
fn string_allow_empty(
    value: Option<&Value>,
    name: &str,
    max: usize,
) -> Result<String, (i64, String)> {
    let text = value
        .and_then(Value::as_str)
        .ok_or((-32602, format!("{name} must be a string")))?;
    if text.len() > max {
        return Err((-32602, format!("{name} exceeds {max} bytes")));
    }
    Ok(text.to_owned())
}
fn decimal_u64(value: Option<&Value>, name: &str) -> Result<u64, (i64, String)> {
    let text = value
        .and_then(Value::as_str)
        .ok_or((-32602, format!("{name} must be a decimal string")))?;
    if text.is_empty()
        || (text.len() > 1 && text.starts_with('0'))
        || !text.bytes().all(|byte| byte.is_ascii_digit())
    {
        return Err((
            -32602,
            format!("{name} must be a canonical unsigned decimal string"),
        ));
    }
    text.parse()
        .map_err(|_| (-32602, format!("{name} exceeds u64")))
}
fn bounded_usize(value: Option<&Value>, name: &str, max: usize) -> Result<usize, (i64, String)> {
    let number = value
        .and_then(Value::as_u64)
        .ok_or((-32602, format!("{name} must be an unsigned JSON integer")))?;
    if number > max as u64 {
        return Err((-32602, format!("{name} exceeds {max}")));
    }
    Ok(number as usize)
}
fn revision_ref(value: Option<&Value>, name: &str) -> Result<RevisionRef, (i64, String)> {
    let map = value
        .and_then(Value::as_object)
        .ok_or((-32602, format!("{name} must be an object")))?;
    check_fields(
        map,
        &["resource_id", "revision_id"],
        &["resource_id", "revision_id"],
    )?;
    Ok(RevisionRef::new(
        string(map.get("resource_id"), "resource_id", 512)?,
        string(map.get("revision_id"), "revision_id", 512)?,
    ))
}

fn parse_tool_arguments(name: &str, args: Value) -> Result<NativeOperation, String> {
    let parsed = parse_tool_arguments_inner(name, args).map_err(|(_, message)| message)?;
    Ok(parsed)
}

fn parse_tool_arguments_inner(name: &str, args: Value) -> Result<NativeOperation, (i64, String)> {
    let map = match name {
        "resource_get" => {
            let m = object(&args, &["resource_id"], &["resource_id"])?;
            NativeOperation::ResourceGet {
                resource_id: string(m.get("resource_id"), "resource_id", 512)?,
            }
        }
        "revision_get" => {
            let m = object(&args, &["reference"], &["reference"])?;
            NativeOperation::RevisionGet {
                reference: revision_ref(m.get("reference"), "reference")?,
            }
        }
        "payload_read" => {
            let m = object(
                &args,
                &["reference", "mode", "ranges"],
                &["reference", "mode", "ranges"],
            )?;
            let mode = match string(m.get("mode"), "mode", 40)?.as_str() {
                "ordinary_range" => crate::operations::PayloadReadMode::OrdinaryRange,
                "verified_blob_batch" => crate::operations::PayloadReadMode::VerifiedBlobBatch,
                "verified_owned_snapshot" => {
                    crate::operations::PayloadReadMode::VerifiedOwnedSnapshot
                }
                _ => return Err((-32602, "unknown payload read mode".into())),
            };
            let rows = m
                .get("ranges")
                .and_then(Value::as_array)
                .ok_or((-32602, "ranges must be an array".into()))?;
            if rows.is_empty() || rows.len() > MAX_RANGES {
                return Err((-32602, "ranges must contain 1..=64 entries".into()));
            }
            let mut ranges = Vec::with_capacity(rows.len());
            let mut sum = 0_usize;
            for row in rows {
                let r = row
                    .as_object()
                    .ok_or((-32602, "each range must be an object".into()))?;
                check_fields(r, &["offset", "length"], &["offset", "length"])?;
                let offset = decimal_u64(r.get("offset"), "range.offset")?;
                let length = bounded_usize(r.get("length"), "range.length", 128 * 1024)?;
                sum = sum
                    .checked_add(length)
                    .ok_or((-32602, "aggregate range length overflow".into()))?;
                if sum > 128 * 1024 {
                    return Err((-32602, "aggregate requested bytes exceed 128 KiB".into()));
                }
                ranges.push(crate::operations::RequestedRange { offset, length });
            }
            NativeOperation::PayloadRead {
                reference: revision_ref(m.get("reference"), "reference")?,
                mode,
                ranges,
            }
        }
        "relation_trace" => {
            let m = object(
                &args,
                &["reference", "direction", "limit"],
                &["reference", "direction", "limit"],
            )?;
            let direction = match string(m.get("direction"), "direction", 16)?.as_str() {
                "outgoing" => RelationDirection::Outgoing,
                "incoming" => RelationDirection::Incoming,
                _ => return Err((-32602, "direction must be outgoing or incoming".into())),
            };
            NativeOperation::RelationTrace {
                reference: revision_ref(m.get("reference"), "reference")?,
                direction,
                limit: bounded_usize(m.get("limit"), "limit", 128)?,
            }
        }
        "generation_inspect" => {
            let m = object(&args, &["generation"], &["generation"])?;
            NativeOperation::GenerationInspect {
                generation: revision_ref(m.get("generation"), "generation")?,
            }
        }
        "coordinate_resolve" => {
            let m = object(
                &args,
                &["generation", "ordinals", "mode"],
                &["generation", "ordinals", "mode"],
            )?;
            let values = m
                .get("ordinals")
                .and_then(Value::as_array)
                .ok_or((-32602, "ordinals must be an array".into()))?;
            if values.is_empty() || values.len() > 64 {
                return Err((-32602, "ordinals must contain 1..=64 entries".into()));
            }
            let ordinals = values
                .iter()
                .map(|v| {
                    v.as_u64()
                        .and_then(|n| u32::try_from(n).ok())
                        .ok_or((-32602, "each ordinal must fit u32".into()))
                })
                .collect::<Result<Vec<_>, _>>()?;
            let mode = match string(m.get("mode"), "mode", 32)?.as_str() {
                "current_only" => crate::operations::ResolutionMode::CurrentOnly,
                "historical_explicit" => crate::operations::ResolutionMode::HistoricalExplicit,
                _ => {
                    return Err((
                        -32602,
                        "mode must be current_only or historical_explicit".into(),
                    ));
                }
            };
            NativeOperation::CoordinateResolve {
                generation: revision_ref(m.get("generation"), "generation")?,
                ordinals,
                mode,
            }
        }
        "changeset_apply" => parse_mutation(args)?,
        "system_status" => {
            object(&args, &[], &[])?;
            NativeOperation::SystemStatus
        }
        _ => return Err((-32602, "unknown tool name".into())),
    };
    Ok(map)
}

fn parse_mutation(args: Value) -> Result<NativeOperation, (i64, String)> {
    let m = object(
        &args,
        &["scope_id", "operation_class", "change", "expected_heads"],
        &["scope_id", "operation_class", "change", "expected_heads"],
    )?;
    let scope_id = string(m.get("scope_id"), "scope_id", 256)?;
    let operation_class = string(m.get("operation_class"), "operation_class", 64)?;
    let change_value = m.get("change").ok_or((-32602, "change missing".into()))?;
    let c = change_value
        .as_object()
        .ok_or((-32602, "change must be an object".into()))?;
    check_fields(
        c,
        &["commit_id", "idempotency_key", "resources", "relations"],
        &["commit_id", "idempotency_key", "resources", "relations"],
    )?;
    let resource_values = c
        .get("resources")
        .and_then(Value::as_array)
        .ok_or((-32602, "resources must be an array".into()))?;
    if resource_values.is_empty() || resource_values.len() > 64 {
        return Err((-32602, "resources must contain 1..=64 items".into()));
    }
    let relation_values = c
        .get("relations")
        .and_then(Value::as_array)
        .ok_or((-32602, "relations must be an array".into()))?;
    if relation_values.len() > 128 {
        return Err((-32602, "relations exceeds 128 items".into()));
    }
    let mut decoded_total = 0_usize;
    let mut resources = Vec::with_capacity(resource_values.len());
    for item in resource_values {
        let item = item
            .as_object()
            .ok_or((-32602, "resource mutation must be an object".into()))?;
        check_fields(
            item,
            &["resource_id", "expected_current", "revision"],
            &["resource_id", "expected_current", "revision"],
        )?;
        let revision = item
            .get("revision")
            .and_then(Value::as_object)
            .ok_or((-32602, "revision must be an object".into()))?;
        check_fields(
            revision,
            &["revision_id", "format_id", "schema_id", "payload_hex"],
            &["revision_id", "format_id", "schema_id", "payload_hex"],
        )?;
        let payload_text = string_allow_empty(
            revision.get("payload_hex"),
            "payload_hex",
            MAX_MUTATION_BYTES * 2,
        )?;
        let payload =
            decode_hex(&payload_text, MAX_MUTATION_BYTES).map_err(|e| (-32602, e.message))?;
        decoded_total = decoded_total
            .checked_add(payload.len())
            .ok_or((-32602, "decoded payload total overflow".into()))?;
        if decoded_total > MAX_MUTATION_BYTES {
            return Err((-32602, "aggregate decoded payload exceeds 256 KiB".into()));
        }
        let expected_current = if item.get("expected_current") == Some(&Value::Null) {
            None
        } else {
            Some(revision_ref(
                item.get("expected_current"),
                "expected_current",
            )?)
        };
        resources.push(ResourceMutation {
            resource_id: string(item.get("resource_id"), "resource_id", 512)?,
            expected_current,
            revision: RevisionInput {
                revision_id: string(revision.get("revision_id"), "revision_id", 512)?,
                format_id: string(revision.get("format_id"), "format_id", 256)?,
                schema_id: string(revision.get("schema_id"), "schema_id", 256)?,
                payload,
            },
        });
    }
    let mut relations = Vec::with_capacity(relation_values.len());
    for item in relation_values {
        let r = item
            .as_object()
            .ok_or((-32602, "relation must be an object".into()))?;
        check_fields(
            r,
            &["relation_id", "kind", "from", "to"],
            &["relation_id", "kind", "from", "to"],
        )?;
        let kind = match string(r.get("kind"), "kind", 32)?.as_str() {
            "supersedes" => RelationKind::Supersedes,
            "depends_on" => RelationKind::DependsOn,
            "supports" => RelationKind::Supports,
            "contradicts" => RelationKind::Contradicts,
            _ => return Err((-32602, "unknown relation kind".into())),
        };
        relations.push(RelationInput {
            relation_id: string(r.get("relation_id"), "relation_id", 512)?,
            kind,
            from: revision_ref(r.get("from"), "from")?,
            to: revision_ref(r.get("to"), "to")?,
        });
    }
    let heads_value = m
        .get("expected_heads")
        .and_then(Value::as_array)
        .ok_or((-32602, "expected_heads must be an array".into()))?;
    if heads_value.is_empty() || heads_value.len() > 64 {
        return Err((-32602, "expected_heads must contain 1..=64 entries".into()));
    }
    let mut expected_heads = Vec::with_capacity(heads_value.len());
    for head in heads_value {
        let h = head
            .as_object()
            .ok_or((-32602, "expected head must be an object".into()))?;
        check_fields(
            h,
            &["resource_id", "current_revision_id"],
            &["resource_id", "current_revision_id"],
        )?;
        let current = match h.get("current_revision_id") {
            Some(Value::Null) => None,
            Some(Value::String(value)) if !value.is_empty() && value.len() <= 512 => {
                Some(value.clone())
            }
            _ => {
                return Err((
                    -32602,
                    "current_revision_id must be null or a bounded string".into(),
                ));
            }
        };
        expected_heads.push(ResourceHeadExpectation {
            resource_id: string(h.get("resource_id"), "resource_id", 512)?,
            current_revision_id: current,
        });
    }
    Ok(NativeOperation::ChangeSetApply {
        scope_id,
        operation_class,
        change: ChangeSet {
            commit_id: string(c.get("commit_id"), "commit_id", 512)?,
            idempotency_key: string(c.get("idempotency_key"), "idempotency_key", 512)?,
            resources,
            relations,
        },
        expected_heads,
    })
}

fn tool_definitions() -> Vec<Value> {
    let ref_schema = json!({"type":"object","properties":{"resource_id":{"type":"string","maxLength":512},"revision_id":{"type":"string","maxLength":512}},"required":["resource_id","revision_id"],"additionalProperties":false});
    let revision_input_schema = json!({"type":"object","properties":{"revision_id":{"type":"string","minLength":1,"maxLength":512},"format_id":{"type":"string","minLength":1,"maxLength":256},"schema_id":{"type":"string","minLength":1,"maxLength":256},"payload_hex":{"type":"string","maxLength":524288,"pattern":"^(?:[0-9A-Fa-f]{2})*$"}},"required":["revision_id","format_id","schema_id","payload_hex"],"additionalProperties":false});
    let expected_current_schema = json!({"oneOf":[ref_schema.clone(),{"type":"null"}]});
    let mutation_schema = json!({"type":"object","properties":{"resource_id":{"type":"string","minLength":1,"maxLength":512},"expected_current":expected_current_schema,"revision":revision_input_schema},"required":["resource_id","expected_current","revision"],"additionalProperties":false});
    let relation_schema = json!({"type":"object","properties":{"relation_id":{"type":"string","minLength":1,"maxLength":512},"kind":{"enum":["supersedes","depends_on","supports","contradicts"]},"from":ref_schema,"to":ref_schema},"required":["relation_id","kind","from","to"],"additionalProperties":false});
    let change_schema = json!({"type":"object","properties":{"commit_id":{"type":"string","minLength":1,"maxLength":512},"idempotency_key":{"type":"string","minLength":1,"maxLength":512},"resources":{"type":"array","minItems":1,"maxItems":64,"items":mutation_schema},"relations":{"type":"array","maxItems":128,"items":relation_schema}},"required":["commit_id","idempotency_key","resources","relations"],"additionalProperties":false});
    let expected_head_schema = json!({"type":"object","properties":{"resource_id":{"type":"string","minLength":1,"maxLength":512},"current_revision_id":{"oneOf":[{"type":"string","minLength":1,"maxLength":512},{"type":"null"}]}},"required":["resource_id","current_revision_id"],"additionalProperties":false});
    let tool = |name: &str, description: &str, schema: Value| json!({"name":name,"description":description,"inputSchema":schema});
    vec![
        tool(
            "resource_get",
            "Read resource identity and current revision metadata.",
            json!({"type":"object","properties":{"resource_id":{"type":"string","maxLength":512}},"required":["resource_id"],"additionalProperties":false}),
        ),
        tool(
            "revision_get",
            "Read exact revision metadata without materializing its payload.",
            json!({"type":"object","properties":{"reference":ref_schema},"required":["reference"],"additionalProperties":false}),
        ),
        tool(
            "payload_read",
            "Read explicitly bounded binary/text ranges using the selected integrity mode. Offsets are decimal strings.",
            json!({"type":"object","properties":{"reference":ref_schema,"mode":{"enum":["ordinary_range","verified_blob_batch","verified_owned_snapshot"]},"ranges":{"type":"array","minItems":1,"maxItems":64,"items":{"type":"object","properties":{"offset":{"type":"string","pattern":"^(0|[1-9][0-9]*)$"},"length":{"type":"integer","minimum":0,"maximum":131072}},"required":["offset","length"],"additionalProperties":false}}},"required":["reference","mode","ranges"],"additionalProperties":false}),
        ),
        tool(
            "relation_trace",
            "Read a bounded, ordered set of revision-bound relationships.",
            json!({"type":"object","properties":{"reference":ref_schema,"direction":{"enum":["outgoing","incoming"]},"limit":{"type":"integer","minimum":1,"maximum":128}},"required":["reference","direction","limit"],"additionalProperties":false}),
        ),
        tool(
            "generation_inspect",
            "Inspect generation identity, coverage, integrity and validity under a bounded admission envelope.",
            json!({"type":"object","properties":{"generation":ref_schema},"required":["generation"],"additionalProperties":false}),
        ),
        tool(
            "coordinate_resolve",
            "Resolve up to 64 generation-bound coordinates. Historical access requires an explicit mode. The generation is bounded to 256 entries and 16 MiB of source bytes.",
            json!({"type":"object","properties":{"generation":ref_schema,"ordinals":{"type":"array","minItems":1,"maxItems":64,"items":{"type":"integer","minimum":0,"maximum":4294967295_u64}},"mode":{"enum":["current_only","historical_explicit"]}},"required":["generation","ordinals","mode"],"additionalProperties":false}),
        ),
        tool(
            "changeset_apply",
            "Apply an atomic revision publication only under the launch-bound writer scope and exact expected-head read set. Payloads are lowercase or uppercase hex.",
            json!({"type":"object","properties":{"scope_id":{"type":"string","minLength":1,"maxLength":256},"operation_class":{"const":"resource_revision_publish"},"change":change_schema,"expected_heads":{"type":"array","minItems":1,"maxItems":64,"items":expected_head_schema}},"required":["scope_id","operation_class","change","expected_heads"],"additionalProperties":false}),
        ),
        tool(
            "system_status",
            "Report effective SQLite settings, memory counters, persistence footprint and admitted limits.",
            json!({"type":"object","additionalProperties":false}),
        ),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn strict_json_rejects_duplicate_keys_at_every_level() {
        assert!(parse_strict_json(br#"{"jsonrpc":"2.0","params":{"x":1,"x":2}}"#).is_err());
        assert!(parse_strict_json(br#"{"jsonrpc":"2.0","params":{"x":{"y":1,"y":2}}}"#).is_err());
        assert!(parse_strict_json(br#"{"jsonrpc":"2.0","params":{"x":1}}"#).is_ok());
    }

    #[test]
    fn frame_nesting_and_request_identifiers_are_bounded() {
        let too_deep = format!(
            "{}0{}",
            "[".repeat(MAX_JSON_DEPTH + 1),
            "]".repeat(MAX_JSON_DEPTH + 1)
        );
        assert!(nesting_depth(too_deep.as_bytes()).is_err());
        assert!(validate_id(&json!("x".repeat(MAX_ID_BYTES))).is_ok());
        assert!(validate_id(&json!("x".repeat(MAX_ID_BYTES + 1))).is_err());
        assert!(validate_id(&json!(9_007_199_254_740_991_u64)).is_ok());
        assert!(validate_id(&json!(9_007_199_254_740_992_u64)).is_err());
    }

    #[test]
    fn strict_tool_arguments_reject_unknown_fields_and_unsafe_offsets() {
        assert!(
            parse_tool_arguments("resource_get", json!({"resource_id":"r","unexpected":true}))
                .is_err()
        );
        assert!(
            parse_tool_arguments(
                "payload_read",
                json!({
                    "reference":{"resource_id":"r","revision_id":"v1"},
                    "mode":"ordinary_range",
                    "ranges":[{"offset":9007199254740993_u64,"length":4}]
                })
            )
            .is_err()
        );
        assert!(
            parse_tool_arguments(
                "payload_read",
                json!({
                    "reference":{"resource_id":"r","revision_id":"v1"},
                    "mode":"ordinary_range",
                    "ranges":[{"offset":"18446744073709551615","length":4}]
                })
            )
            .is_ok()
        );
    }

    #[test]
    fn bounded_frame_reader_does_not_retain_oversized_input() {
        let line = vec![b'x'; MAX_FRAME_BYTES + 4096];
        let mut input = io::Cursor::new([line, vec![b'\n']].concat());
        let mut buffer = Vec::with_capacity(SMALL_BUFFER);
        assert!(matches!(
            read_bounded_frame(&mut input, &mut buffer).unwrap(),
            Frame::Oversized
        ));
        assert!(buffer.is_empty());
        assert!(buffer.capacity() <= MAX_FRAME_BYTES);
    }

    #[test]
    fn pinned_mcp_lifecycle_and_tool_roster_are_exact() {
        let directory = tempfile::tempdir().unwrap();
        let db = Database::open(directory.path().join("gateway.sqlite")).unwrap();
        let mut server = McpServer::new(
            db,
            AuthorizationPolicy::ReadOnly,
            WriteScope {
                scope_id: String::new(),
                resource_prefix: String::new(),
            },
        );
        let preinit = server
            .process_frame(br#"{"jsonrpc":"2.0","id":0,"method":"tools/list","params":{}}"#)
            .unwrap();
        let preinit: Value = serde_json::from_slice(&preinit).unwrap();
        assert_eq!(preinit["error"]["code"], -32002);
        let init = server.process_frame(br#"{"jsonrpc":"2.0","id":"i","method":"initialize","params":{"_meta":{},"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"independent-test","version":"1","description":"valid optional MCP implementation metadata"}}}"#).unwrap();
        let init: Value = serde_json::from_slice(&init).unwrap();
        assert_eq!(init["result"]["protocolVersion"], PROTOCOL_VERSION);
        assert_eq!(init["result"]["capabilities"].as_object().unwrap().len(), 1);
        assert!(
            server
                .process_frame(br#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
                .is_none()
        );
        let ping = server
            .process_frame(br#"{"jsonrpc":"2.0","id":1,"method":"ping","params":{"_meta":{}}}"#)
            .unwrap();
        let ping: Value = serde_json::from_slice(&ping).unwrap();
        assert_eq!(ping["result"], json!({}));
        let tools = server
            .process_frame(
                br#"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{"_meta":{}}}"#,
            )
            .unwrap();
        let tools: Value = serde_json::from_slice(&tools).unwrap();
        let names: Vec<_> = tools["result"]["tools"]
            .as_array()
            .unwrap()
            .iter()
            .map(|item| item["name"].as_str().unwrap())
            .collect();
        assert_eq!(
            names,
            [
                "resource_get",
                "revision_get",
                "payload_read",
                "relation_trace",
                "generation_inspect",
                "coordinate_resolve",
                "changeset_apply",
                "system_status"
            ]
        );
        let status = server.process_frame(br#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"system_status","arguments":{}}}"#).unwrap();
        let status: Value = serde_json::from_slice(&status).unwrap();
        assert_eq!(status["result"]["isError"], false);
        assert!(status["result"]["structuredContent"]["data"]["limits"].is_object());
        assert_eq!(
            status["result"]["structuredContent"]["data"]["transport_memory"]["persistent_payload_snapshots"],
            0
        );
        assert!(status["result"]["structuredContent"]["data"]["transport_memory"]["request_buffer_retained_capacity_bytes"].as_u64().unwrap() <= SMALL_BUFFER as u64);
    }

    #[test]
    fn exact_wire_integer_conversion_preserves_large_unsigned_values() {
        let value = exact_integer_wire(
            json!({"safe":9_007_199_254_740_991_u64,"large":9_007_199_254_740_992_u64}),
        );
        assert_eq!(value["safe"], 9_007_199_254_740_991_u64);
        assert_eq!(value["large"], "9007199254740992");
    }
}
