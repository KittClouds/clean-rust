use crate::config::{parse_loopback_addr, WRITER_ACTOR};
use crate::http::{request, HttpResponse, MAX_HTTP_RESPONSE_BYTES};
use async_trait::async_trait;
use serde_json::{json, Value};
use std::net::SocketAddr;
use std::path::Path;
use zeroize::{Zeroize, Zeroizing};

const UPSTREAM_TOOLS: &[&str] = &[
    "research_register_run",
    "research_set_run_status",
    "research_get_owned_run",
    "research_register_external_artifact",
    "research_link_owned_records",
];

#[derive(Clone, Debug)]
pub struct BackendError {
    pub code: i64,
    pub message: String,
    pub data: Option<Value>,
}

impl BackendError {
    fn internal() -> Self {
        Self {
            code: -32000,
            message: "local research writer backend failed".into(),
            data: None,
        }
    }
}

#[async_trait]
pub trait WriterBackend: Send + Sync {
    async fn initialize(&self) -> Result<Value, BackendError>;
    async fn call_tool(&self, name: &str, arguments: Value) -> Result<Value, BackendError>;
}

pub struct LocalV03Backend {
    addr: SocketAddr,
    token: Zeroizing<String>,
}

impl LocalV03Backend {
    pub fn from_files(addr: &str, token_file: &Path) -> Result<Self, String> {
        let addr = parse_loopback_addr(addr, "kammid_addr")?;
        let token = crate::config::load_secret(token_file)?;
        Ok(Self { addr, token })
    }

    async fn rpc(&self, method: &str, params: Value) -> Result<Value, BackendError> {
        let mut payload = json!({
            "jsonrpc": "2.0",
            "id": 1,
            "method": method,
            "params": params
        });
        let mut body =
            Zeroizing::new(serde_json::to_vec(&payload).map_err(|_| BackendError::internal())?);
        zeroize_json_strings(&mut payload);
        let head = Zeroizing::new(format!(
            "POST /mcp HTTP/1.1\r\nHost: {}\r\nAuthorization: Bearer {}\r\nContent-Type: application/json\r\nAccept: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
            self.addr,
            &*self.token,
            body.len()
        ));
        let response = request(self.addr, &head, &body, MAX_HTTP_RESPONSE_BYTES)
            .await
            .map_err(|_| BackendError::internal())?;
        body.zeroize();
        parse_jsonrpc_response(response)
    }
}

#[async_trait]
impl WriterBackend for LocalV03Backend {
    async fn initialize(&self) -> Result<Value, BackendError> {
        let value = self
            .rpc(
                "initialize",
                json!({
                    "protocolVersion": "2025-03-26",
                    "capabilities": {},
                    "clientInfo": {"name": "kammi-v3-research-writer-gateway", "version": env!("CARGO_PKG_VERSION")}
                }),
            )
            .await?;
        if value["serverInfo"]["principalActor"].as_str() != Some(WRITER_ACTOR) {
            return Err(BackendError {
                code: -32003,
                message: "upstream Worker identity does not match the pinned writer actor".into(),
                data: Some(json!({"code":"ACCESS_DENIED", "rule":"writer_identity"})),
            });
        }
        Ok(value)
    }

    async fn call_tool(&self, name: &str, arguments: Value) -> Result<Value, BackendError> {
        if !UPSTREAM_TOOLS.contains(&name) {
            return Err(BackendError {
                code: -32601,
                message: "gateway tool is outside the fixed upstream allowlist".into(),
                data: None,
            });
        }
        let response = self
            .rpc("tools/call", json!({"name": name, "arguments": arguments}))
            .await?;
        if response["isError"].as_bool() == Some(true) {
            let code = response["structuredContent"]["code"]
                .as_str()
                .unwrap_or("UPSTREAM_REJECTED");
            if code == "ACCESS_DENIED" {
                return Err(BackendError {
                    code: -32003,
                    message: "ACCESS_DENIED".into(),
                    data: Some(json!({"code":"ACCESS_DENIED"})),
                });
            }
            return Err(BackendError {
                code: -32000,
                message: "upstream V3 rejected the research operation".into(),
                data: response.get("structuredContent").cloned(),
            });
        }
        response
            .get("structuredContent")
            .cloned()
            .ok_or_else(BackendError::internal)
    }
}

fn zeroize_json_strings(value: &mut Value) {
    match value {
        Value::String(text) => text.zeroize(),
        Value::Array(items) => items.iter_mut().for_each(zeroize_json_strings),
        Value::Object(items) => items.values_mut().for_each(zeroize_json_strings),
        _ => {}
    }
}

fn parse_jsonrpc_response(response: HttpResponse) -> Result<Value, BackendError> {
    if response.status == 401 {
        return Err(BackendError {
            code: -32001,
            message: "upstream V3 authentication failed".into(),
            data: None,
        });
    }
    if response.status != 200 {
        return Err(BackendError::internal());
    }
    let body: Value =
        serde_json::from_slice(&response.body).map_err(|_| BackendError::internal())?;
    if let Some(error) = body.get("error") {
        let code = error.get("code").and_then(Value::as_i64).unwrap_or(-32000);
        let data = error.get("data").cloned();
        let message = if data
            .as_ref()
            .and_then(|v| v.get("code"))
            .and_then(Value::as_str)
            == Some("ACCESS_DENIED")
        {
            "ACCESS_DENIED".into()
        } else {
            "upstream V3 rejected the writer operation".into()
        };
        return Err(BackendError {
            code,
            message,
            data,
        });
    }
    body.get("result")
        .cloned()
        .ok_or_else(BackendError::internal)
}
