use crate::config::{parse_sha256, GatewayConfig, V1ReaderConfig};
use crate::http::{request, HttpResponse, MAX_HTTP_RESPONSE_BYTES};
use async_trait::async_trait;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::HashSet;
use std::net::SocketAddr;
use zeroize::Zeroizing;

#[derive(Clone, Debug)]
pub struct ArtifactBytes {
    pub bytes: Vec<u8>,
    pub sha256: String,
    pub artifact_id: String,
}

#[async_trait]
pub trait ReaderBackend: Send + Sync {
    async fn call_graph_tool(&self, tool: &str, arguments: Value) -> Result<Value, String>;
    async fn read_vault_asset(
        &self,
        vault_id: &str,
        artifact_id: &str,
    ) -> Result<Option<ArtifactBytes>, String>;
}

pub struct LocalKammiBackend {
    graph_addr: SocketAddr,
    graph_token: Zeroizing<String>,
    v1: Option<LocalV1Reader>,
}

struct LocalV1Reader {
    addr: SocketAddr,
    actor_id: String,
    token: Zeroizing<String>,
    allowed_vault_ids: HashSet<String>,
    max_artifact_bytes: usize,
}

impl LocalKammiBackend {
    pub fn from_config(config: &GatewayConfig) -> Result<Self, String> {
        config.validate()?;
        let graph_token = crate::config::load_secret(&config.kammid_reader_token_file)?;
        let v1 = config.v1_reader.as_ref().map(load_v1_reader).transpose()?;
        Ok(Self {
            graph_addr: config
                .kammid_addr
                .parse()
                .map_err(|e| format!("invalid V3 address: {e}"))?,
            graph_token,
            v1,
        })
    }
}

fn load_v1_reader(config: &V1ReaderConfig) -> Result<LocalV1Reader, String> {
    Ok(LocalV1Reader {
        addr: config
            .addr
            .parse()
            .map_err(|e| format!("invalid V1 address: {e}"))?,
        actor_id: config.actor_id.clone(),
        token: crate::config::load_secret(&config.token_file)?,
        allowed_vault_ids: config.allowed_vault_ids.iter().cloned().collect(),
        max_artifact_bytes: config.max_artifact_bytes,
    })
}

#[async_trait]
impl ReaderBackend for LocalKammiBackend {
    async fn call_graph_tool(&self, tool: &str, arguments: Value) -> Result<Value, String> {
        const ALLOWED: &[&str] = &["graph_get_node", "graph_search_nodes", "graph_traverse"];
        if !ALLOWED.contains(&tool) {
            return Err(
                "gateway attempted a graph operation outside its fixed read allowlist".into(),
            );
        }
        let payload = json!({
            "jsonrpc": "2.0",
            "id": 1,
            "method": "tools/call",
            "params": { "name": tool, "arguments": arguments }
        });
        let bytes = serde_json::to_vec(&payload)
            .map_err(|_| "failed to encode local request".to_string())?;
        let head = Zeroizing::new(format!(
            "POST /mcp HTTP/1.1\r\nHost: {}\r\nAuthorization: Bearer {}\r\nContent-Type: application/json\r\nAccept: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
            self.graph_addr,
            &*self.graph_token,
            bytes.len()
        ));
        let response = request(self.graph_addr, &head, &bytes, MAX_HTTP_RESPONSE_BYTES).await?;
        parse_graph_tool_response(response)
    }

    async fn read_vault_asset(
        &self,
        vault_id: &str,
        artifact_id: &str,
    ) -> Result<Option<ArtifactBytes>, String> {
        let Some(v1) = &self.v1 else {
            return Ok(None);
        };
        if !v1.allowed_vault_ids.contains(vault_id) {
            return Err("artifact vault is outside the gateway's exact V1 Reader allowlist".into());
        }
        let expected = parse_sha256(artifact_id)?;
        let encoded_id = artifact_id.replace(':', "%3A");
        let path = format!(
            "/v1/vaults/{vault_id}/assets/{encoded_id}?actor_id={}",
            v1.actor_id
        );
        let head = Zeroizing::new(format!(
            "GET {path} HTTP/1.1\r\nHost: {}\r\nAuthorization: Bearer {}\r\nAccept: application/octet-stream\r\nConnection: close\r\n\r\n",
            v1.addr,
            &*v1.token
        ));
        let response = request(v1.addr, &head, &[], v1.max_artifact_bytes).await?;
        validate_v1_asset(response, artifact_id, expected, v1.max_artifact_bytes).map(Some)
    }
}

fn parse_graph_tool_response(response: HttpResponse) -> Result<Value, String> {
    if response.status != 200 {
        return Err(format!(
            "local V3 Reader request returned HTTP {}",
            response.status
        ));
    }
    let value: Value = serde_json::from_slice(&response.body)
        .map_err(|_| "local V3 Reader returned malformed JSON".to_string())?;
    if value.get("error").is_some() {
        return Err("local V3 Reader rejected the request".into());
    }
    let result = value
        .get("result")
        .ok_or_else(|| "local V3 Reader response omitted result".to_string())?;
    if result.get("isError").and_then(Value::as_bool) == Some(true) {
        return Err("local V3 Reader operation failed".into());
    }
    result
        .get("structuredContent")
        .cloned()
        .ok_or_else(|| "local V3 Reader response omitted structuredContent".into())
}

fn validate_v1_asset(
    response: HttpResponse,
    requested_id: &str,
    expected_hash: [u8; 32],
    max_bytes: usize,
) -> Result<ArtifactBytes, String> {
    if response.status != 200 {
        return Err(format!(
            "scoped V1 asset read returned HTTP {}",
            response.status
        ));
    }
    let returned_id = response
        .headers
        .get("x-artifact-id")
        .ok_or_else(|| "V1 asset response omitted its artifact identity".to_string())?;
    if returned_id != requested_id {
        return Err("V1 asset response identity did not match the requested artifact".into());
    }
    if response.body.len() > max_bytes {
        return Err("V1 artifact exceeds the configured reader size limit".into());
    }
    let got: [u8; 32] = Sha256::digest(&response.body).into();
    if !constant_time_equal(&got, &expected_hash) {
        return Err("V1 artifact bytes did not match the registered SHA-256 identity".into());
    }
    Ok(ArtifactBytes {
        bytes: response.body,
        sha256: hex_lower(&got),
        artifact_id: requested_id.into(),
    })
}

fn constant_time_equal(a: &[u8; 32], b: &[u8; 32]) -> bool {
    a.iter().zip(b).fold(0u8, |diff, (x, y)| diff | (x ^ y)) == 0
}

fn hex_lower(bytes: &[u8; 32]) -> String {
    let mut out = String::with_capacity(64);
    for b in bytes {
        use std::fmt::Write;
        let _ = write!(out, "{b:02x}");
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashMap;

    fn response(status: u16, artifact_id: &str, body: Vec<u8>) -> HttpResponse {
        HttpResponse {
            status,
            headers: HashMap::from([("x-artifact-id".into(), artifact_id.into())]),
            body,
        }
    }

    #[test]
    fn v1_asset_must_match_bound_hash_and_id() {
        let body = b"frozen source".to_vec();
        let digest: [u8; 32] = Sha256::digest(&body).into();
        let id = format!("sha256:{}", hex_lower(&digest));
        assert!(validate_v1_asset(response(200, &id, body.clone()), &id, digest, 1024).is_ok());
        assert!(validate_v1_asset(
            response(200, "sha256:other", body.clone()),
            &id,
            digest,
            1024
        )
        .is_err());
        assert!(
            validate_v1_asset(response(200, &id, b"altered".to_vec()), &id, digest, 1024).is_err()
        );
        assert!(validate_v1_asset(response(404, &id, body), &id, digest, 1024).is_err());
    }

    #[test]
    fn hash_comparison_is_length_fixed() {
        let a = [0x5a; 32];
        assert!(constant_time_equal(&a, &a));
        let mut b = a;
        b[31] ^= 1;
        assert!(!constant_time_equal(&a, &b));
    }

    #[tokio::test]
    async fn disallowed_vault_is_rejected_before_any_socket_access() {
        let backend = LocalKammiBackend {
            graph_addr: "127.0.0.1:1".parse().unwrap(),
            graph_token: Zeroizing::new("unused-graph-token".to_string()),
            v1: Some(LocalV1Reader {
                addr: "127.0.0.1:1".parse().unwrap(),
                actor_id: "reader-1".into(),
                token: Zeroizing::new("unused-v1-token".to_string()),
                allowed_vault_ids: HashSet::from(["approved-vault".to_string()]),
                max_artifact_bytes: 1024,
            }),
        };

        let error = backend
            .read_vault_asset("unapproved-vault", &format!("sha256:{}", "00".repeat(32)))
            .await
            .unwrap_err();
        assert_eq!(
            error,
            "artifact vault is outside the gateway's exact V1 Reader allowlist"
        );
    }
}
