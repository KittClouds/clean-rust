use async_trait::async_trait;
use axum::body::{to_bytes, Body};
use axum::http::{Request, StatusCode};
use kammi_v3_reader_gateway::audit::AuditLog;
use kammi_v3_reader_gateway::backend::{ArtifactBytes, ReaderBackend};
use kammi_v3_reader_gateway::config::{ClientConfig, GatewayConfig, CHATGPT_DESKTOP_CLIENT_ID};
use kammi_v3_reader_gateway::reader::ReaderService;
use kammi_v3_reader_gateway::server::router;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::sync::{Arc, Mutex};
use tower::ServiceExt;

const TOKEN: &str = "synthetic-token-for-scoped-reader-only-ffffffffffff";
const OPERATOR_TOKEN: &str = "synthetic-token-for-existing-operator-eeeeeeeeeeee";
const ALLOWED: &str = "research:qps-sample";
const ARTIFACT: &str = "research:qps-sample-artifact";
const OTHER: &str = "research:out-of-scope";

#[derive(Default)]
struct Backend(Mutex<Vec<String>>);

#[async_trait]
impl ReaderBackend for Backend {
    async fn call_graph_tool(&self, method: &str, args: Value) -> Result<Value, String> {
        assert_eq!(method, "graph_get_node");
        let key = args["key"].as_str().unwrap();
        self.0.lock().unwrap().push(key.into());
        assert!(matches!(key, ALLOWED | ARTIFACT));
        Ok(json!({"node":{"key": key, "namespace": "research",
            "kind": if key == ARTIFACT { "artifact" } else { "experiment" },
            "title": "QPS sample", "summary": "A synthetic fixture."}}))
    }

    async fn read_vault_asset(&self, _: &str, _: &str) -> Result<Option<ArtifactBytes>, String> {
        panic!("scoped clients may never request artifact bytes");
    }
}

fn client(client_id: &str, token: &str) -> ClientConfig {
    ClientConfig {
        client_id: client_id.into(),
        token_sha256: format!("{:x}", Sha256::digest(token.as_bytes())),
    }
}

#[test]
fn desktop_config_fails_closed_without_exact_keys() {
    let dir = tempfile::tempdir().unwrap();
    let mut base = json!({
        "bind": "127.0.0.1:4194", "kammid_addr": "127.0.0.1:4193",
        "kammid_reader_token_file": dir.path().join("unused-token"),
        "audit_log_file": dir.path().join("unused-log"),
        "clients": [{"client_id":CHATGPT_DESKTOP_CLIENT_ID, "token_sha256":"00".repeat(32)}],
        "v3_only": true
    });
    let path = dir.path().join("config.json");
    std::fs::write(&path, base.to_string()).unwrap();
    assert!(GatewayConfig::load(&path).is_err());
    for keys in [vec![], vec!["research:*"], vec![ALLOWED, ALLOWED]] {
        base["client_record_scopes"] = json!({ CHATGPT_DESKTOP_CLIENT_ID: keys });
        std::fs::write(&path, base.to_string()).unwrap();
        assert!(GatewayConfig::load(&path).is_err());
    }
    base["client_record_scopes"] = json!({ CHATGPT_DESKTOP_CLIENT_ID: [ALLOWED] });
    std::fs::write(&path, base.to_string()).unwrap();
    assert!(GatewayConfig::load(&path).is_ok());
}

async fn call(
    app: &axum::Router,
    token: &str,
    method: &str,
    mut params: Value,
    modern: bool,
) -> Value {
    let mut builder = Request::builder()
        .method("POST")
        .uri("/mcp")
        .header("authorization", format!("Bearer {token}"))
        .header("content-type", "application/json")
        .header("accept", "application/json, text/event-stream");
    if modern {
        params["_meta"] = json!({"io.modelcontextprotocol/protocolVersion":"2026-07-28",
            "io.modelcontextprotocol/clientCapabilities":{}});
        builder = builder
            .header("mcp-protocol-version", "2026-07-28")
            .header("mcp-method", method);
        if method == "tools/call" {
            builder = builder.header("mcp-name", params["name"].as_str().unwrap());
        }
    }
    let request = builder
        .body(Body::from(
            json!({
                "jsonrpc":"2.0", "id":1, "method":method, "params":params
            })
            .to_string(),
        ))
        .unwrap();
    let response = app.clone().oneshot(request).await.unwrap();
    assert_eq!(response.status(), StatusCode::OK);
    let body = to_bytes(response.into_body(), 65536).await.unwrap();
    serde_json::from_slice(&body).unwrap()
}

#[tokio::test]
async fn both_protocols_enforce_scope_before_the_backend() {
    let dir = tempfile::tempdir().unwrap();
    let backend = Arc::new(Backend::default());
    let service = ReaderService::new(
        backend.clone(),
        &[
            client(CHATGPT_DESKTOP_CLIENT_ID, TOKEN),
            client("operator", OPERATOR_TOKEN),
        ],
    )
    .unwrap()
    .with_record_scopes(
        [(
            CHATGPT_DESKTOP_CLIENT_ID.into(),
            vec![ALLOWED.into(), ARTIFACT.into()],
        )]
        .into(),
    );
    let app = router(
        Arc::new(service),
        Arc::new(AuditLog::open(&dir.path().join("audit")).unwrap()),
    );

    for modern in [false, true] {
        let list = call(&app, TOKEN, "tools/list", json!({}), modern).await;
        assert_eq!(list["result"]["tools"].as_array().unwrap().len(), 3);
        let operator = call(&app, OPERATOR_TOKEN, "tools/list", json!({}), modern).await;
        assert_eq!(operator["result"]["tools"].as_array().unwrap().len(), 10);
        backend.0.lock().unwrap().clear();
        let denied = call(
            &app,
            TOKEN,
            "tools/call",
            json!({"name":"get_experiment", "arguments":{"key":OTHER}}),
            modern,
        )
        .await;
        assert_eq!(denied["result"]["isError"], true);
        let traversal = call(
            &app,
            TOKEN,
            "tools/call",
            json!({"name":"trace_lineage", "arguments":{"key":ALLOWED}}),
            modern,
        )
        .await;
        assert_eq!(traversal["error"]["code"], -32601);
        assert!(backend.0.lock().unwrap().is_empty());
        let search = call(
            &app,
            TOKEN,
            "tools/call",
            json!({"name":"search_library", "arguments":{"query":"qps","kind":"experiment"}}),
            modern,
        )
        .await;
        assert_eq!(
            search["result"]["structuredContent"]["nodes"][0]["key"],
            ALLOWED
        );
        assert_eq!(search["result"]["structuredContent"]["count"], 1);
        let exact = call(
            &app,
            TOKEN,
            "tools/call",
            json!({"name":"get_experiment", "arguments":{"key":ALLOWED}}),
            modern,
        )
        .await;
        assert_eq!(exact["result"]["structuredContent"]["node"]["key"], ALLOWED);
        let artifact = call(
            &app,
            TOKEN,
            "tools/call",
            json!({"name":"read_artifact", "arguments":{"key":ARTIFACT,"include_text":true}}),
            modern,
        )
        .await;
        assert_eq!(
            artifact["result"]["structuredContent"]["payload_status"],
            "metadata_only_scope"
        );
    }
}
