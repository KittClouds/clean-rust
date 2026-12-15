use axum::body::{to_bytes, Body};
use axum::http::{Request, StatusCode};
use kammi_v3_core::PrincipalRole;
use kammi_v3_graph::{KammiGraphStore, RegisterRunInput, ReviewKind, ReviewLabel};
use kammi_v3_mcp::{build_router, AppState, AuthConfig};
use kammi_v3_phoenix_bridge::PhoenixBridgeClient;
use kammi_v3_research_writer_gateway::audit::AuditLog;
use kammi_v3_research_writer_gateway::backend::{LocalV03Backend, WriterBackend};
use kammi_v3_research_writer_gateway::config::{ClientConfig, WRITER_ACTOR};
use kammi_v3_research_writer_gateway::server::{router as writer_router, WriterService};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, HashMap};
use std::sync::Arc;
use tokio::net::TcpListener;
use tower::ServiceExt;

const V03_TOKEN: &str = "synthetic-v03-worker-token-only-for-tests";
const CHATGPT_TOKEN: &str = "synthetic-chatgpt-client-token-only-for-tests";

#[tokio::test]
async fn gateway_qualifies_against_synthetic_v03_and_keeps_artifact_body_out_of_storage() {
    let temp = tempfile::tempdir().unwrap();
    let graph = Arc::new(KammiGraphStore::open(&temp.path().join("graph")).unwrap());
    let mut tokens = HashMap::new();
    tokens.insert(V03_TOKEN.to_string(), PrincipalRole::Worker);
    let mut actors = HashMap::new();
    actors.insert(V03_TOKEN.to_string(), WRITER_ACTOR.to_string());
    let v3_state = AppState {
        graph: graph.clone(),
        phoenix: Arc::new(PhoenixBridgeClient::new(None)),
        auth: Arc::new(AuthConfig {
            tokens,
            actors,
            default_role: PrincipalRole::Worker,
            require_auth: true,
        }),
        owner_verifying_key: None,
        grant_max_ttl_ms: 60_000,
        allow_test_signer: false,
    };
    let v3_listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let v3_addr = v3_listener.local_addr().unwrap();
    tokio::spawn(async move {
        axum::serve(v3_listener, build_router(v3_state))
            .await
            .unwrap();
    });

    let token_path = temp.path().join("synthetic-worker.token");
    std::fs::write(&token_path, V03_TOKEN).unwrap();
    let backend = Arc::new(LocalV03Backend::from_files(&v3_addr.to_string(), &token_path).unwrap());
    let upstream_identity = backend.initialize().await.unwrap();
    assert_eq!(
        upstream_identity["serverInfo"]["principalActor"],
        WRITER_ACTOR
    );

    let client_hash = format!("{:x}", Sha256::digest(CHATGPT_TOKEN.as_bytes()));
    let audit_path = temp.path().join("writer-audit.jsonl");
    let audit = Arc::new(AuditLog::open(&audit_path).unwrap());
    let service = Arc::new(WriterService::new(
        backend,
        vec![ClientConfig {
            client_id: "synthetic-client".into(),
            token_sha256: client_hash,
        }],
    ));
    let app = writer_router(service, audit);

    let unauth = call(&app, "invalid-client-token", 1, "ping", json!({})).await;
    assert_eq!(unauth.0, StatusCode::UNAUTHORIZED);

    let initialized = call(&app, CHATGPT_TOKEN, 2, "initialize", json!({})).await;
    assert_eq!(
        initialized.1["result"]["serverInfo"]["principalActor"],
        WRITER_ACTOR
    );

    let tools = call(&app, CHATGPT_TOKEN, 3, "tools/list", json!({})).await;
    let names: Vec<&str> = tools.1["result"]["tools"]
        .as_array()
        .unwrap()
        .iter()
        .map(|tool| tool["name"].as_str().unwrap())
        .collect();
    assert_eq!(names.len(), 6);
    assert!(names.contains(&"writer_whoami"));
    assert!(!names.iter().any(|name| name.contains("custody")
        || name.contains("grant")
        || name == &"graph_upsert_node"));

    let whoami = tool_call(&app, CHATGPT_TOKEN, 4, "writer_whoami", json!({})).await;
    assert_eq!(
        whoami["result"]["structuredContent"]["agent_id"],
        WRITER_ACTOR
    );

    let run = tool_call(
        &app,
        CHATGPT_TOKEN,
        5,
        "register_run",
        json!({
            "run_slug":"synthetic-e2e",
            "title":"Synthetic writer gateway qualification",
            "summary":"Synthetic only; validates run and receipt metadata flow.",
            "status":"running",
            "config_sha256":{},
            "source_sha256":{},
            "provenance":{"tool":"synthetic-e2e"}
        }),
    )
    .await;
    let run_record = &run["result"]["structuredContent"]["run"];
    let run_key = run_record["key"].as_str().unwrap().to_string();
    assert!(run_key.starts_with("research:run:chatgpt-research:synthetic-e2e:a001"));

    let private_marker = "SYNTHETIC_BODY_MUST_NOT_PERSIST_9f47b1";
    let submitted = json!({"synthetic":true,"marker":private_marker,"attempt":1});
    let submitted_json = serde_json::to_string(&submitted).unwrap();
    let expected_hash = format!("{:x}", Sha256::digest(submitted_json.as_bytes()));
    let artifact = tool_call(
        &app,
        CHATGPT_TOKEN,
        6,
        "register_submitted_artifact",
        json!({
            "run_key":run_key,
            "content_json":submitted_json,
            "artifact_class":"receipt",
            "label":"Synthetic qualification receipt"
        }),
    )
    .await;
    let artifact_record = &artifact["result"]["structuredContent"];
    let artifact_key = artifact_record["artifact"]["key"]
        .as_str()
        .unwrap()
        .to_string();
    assert_eq!(artifact_record["sha256"], expected_hash);
    assert_eq!(artifact_record["write_receipt"]["durable"], true);
    assert!(artifact_record["source_uri"]
        .as_str()
        .unwrap()
        .starts_with("chatgpt://conversation/"));
    assert!(!serde_json::to_string(artifact_record)
        .unwrap()
        .contains(private_marker));

    let readback = tool_call(
        &app,
        CHATGPT_TOKEN,
        7,
        "get_run",
        json!({"run_key":run_key}),
    )
    .await;
    let readback_text = serde_json::to_string(&readback["result"]["structuredContent"]).unwrap();
    assert!(readback_text.contains(&artifact_key));
    assert!(readback_text.contains(&expected_hash));
    assert!(!readback_text.contains(private_marker));
    let artifact_node = graph.get_node(&artifact_key).unwrap();
    assert!(!artifact_node.summary.contains(private_marker));
    assert!(!serde_json::to_string(&artifact_node)
        .unwrap()
        .contains(private_marker));
    assert_eq!(artifact_node.metadata["retention_class"], "metadata_only");
    assert_eq!(artifact_node.metadata["sha256"], expected_hash);

    let linked_run = tool_call(
        &app,
        CHATGPT_TOKEN,
        71,
        "register_run",
        json!({
            "run_slug":"synthetic-link-target",
            "title":"Synthetic lineage target",
            "summary":"Synthetic only; used to verify actor-owned typed links.",
            "status":"planned"
        }),
    )
    .await;
    let linked_run_key = linked_run["result"]["structuredContent"]["run"]["key"]
        .as_str()
        .unwrap()
        .to_string();
    let link = tool_call(
        &app,
        CHATGPT_TOKEN,
        72,
        "link_artifacts",
        json!({
            "source_key":linked_run_key,
            "target_key":artifact_key,
            "kind":"relates_to"
        }),
    )
    .await;
    assert_eq!(
        link["result"]["structuredContent"]["write_receipt"]["durable"],
        true
    );

    let status_update = tool_call(
        &app,
        CHATGPT_TOKEN,
        73,
        "set_run_status",
        json!({"run_key":run_key,"status":"succeeded","summary":"Synthetic checks passed."}),
    )
    .await;
    assert_eq!(
        status_update["result"]["structuredContent"]["run"]["metadata"]["status"],
        "succeeded"
    );

    let failed_retry = tool_call(
        &app,
        CHATGPT_TOKEN,
        8,
        "register_run",
        json!({
            "run_slug":"synthetic-e2e",
            "title":"Synthetic writer gateway qualification retry",
            "summary":"Synthetic failed attempt retained as a separate record.",
            "status":"failed"
        }),
    )
    .await;
    assert!(
        failed_retry["result"]["structuredContent"]["run"]["key"].is_string(),
        "failed retry response: {failed_retry}"
    );
    let retry_key = failed_retry["result"]["structuredContent"]["run"]["key"]
        .as_str()
        .unwrap();
    assert!(retry_key.ends_with(":a002"));
    let first_after_retry = tool_call(
        &app,
        CHATGPT_TOKEN,
        9,
        "get_run",
        json!({"run_key":run_key}),
    )
    .await;
    assert_eq!(
        first_after_retry["result"]["structuredContent"]["run"]["key"],
        run_key
    );

    let other = graph
        .register_research_run(
            PrincipalRole::Worker,
            "other-worker",
            RegisterRunInput {
                campaign: "chatgpt-research".into(),
                run_slug: "foreign-e2e".into(),
                title: "Synthetic foreign-owner record".into(),
                summary: "Synthetic only.".into(),
                status: kammi_v3_graph::RunStatus::Planned,
                config_sha256: BTreeMap::new(),
                source_sha256: BTreeMap::new(),
                started_ms: None,
                finished_ms: None,
                provenance: json!({}),
                review: ReviewLabel {
                    kind: ReviewKind::AiOnly,
                    reviewers: vec![],
                },
                retry_of: None,
                tags: vec![],
            },
        )
        .unwrap();
    let denied_read = call(
        &app,
        CHATGPT_TOKEN,
        10,
        "tools/call",
        json!({"name":"get_run","arguments":{"run_key":other.run.key}}),
    )
    .await;
    assert_eq!(denied_read.1["error"]["data"]["code"], "ACCESS_DENIED");

    let hidden_low_level_tool = call(
        &app,
        CHATGPT_TOKEN,
        101,
        "tools/call",
        json!({
            "name":"graph_upsert_node",
            "arguments":{"namespace":"research","id":"synthetic-forbidden","kind":"note","title":"forbidden","summary":"forbidden"}
        }),
    )
    .await;
    assert_eq!(hidden_low_level_tool.1["error"]["code"], -32601);

    let too_large = tool_call(
        &app,
        CHATGPT_TOKEN,
        102,
        "register_submitted_artifact",
        json!({
            "run_key":run_key,
            "content_json":"x".repeat(256 * 1024 + 1),
            "artifact_class":"receipt"
        }),
    )
    .await;
    assert_eq!(too_large["error"]["data"]["code"], "INVALID_ARGUMENT");

    for namespace in ["custody", "phoenix"] {
        let response = kammi_v3_mcp::dispatch_rpc_as(
            &AppState {
                graph: graph.clone(),
                phoenix: Arc::new(PhoenixBridgeClient::new(None)),
                auth: Arc::new(AuthConfig::default()),
                owner_verifying_key: None,
                grant_max_ttl_ms: 60_000,
                allow_test_signer: false,
            },
            &kammi_v3_mcp::Principal {
                role: PrincipalRole::Worker,
                actor_id: WRITER_ACTOR.into(),
            },
            kammi_v3_mcp::JsonRpcRequest {
                jsonrpc: "2.0".into(),
                id: Some(json!(11)),
                method: "tools/call".into(),
                params: json!({
                    "name":"graph_upsert_node",
                    "arguments":{
                        "namespace":namespace,
                        "id":"synthetic-denied-write",
                        "kind":"note",
                        "title":"Synthetic denied write",
                        "summary":"Must remain denied.",
                        "metadata":{}
                    }
                }),
            },
        )
        .await;
        assert_eq!(
            response.error.unwrap().data.unwrap()["code"],
            "ACCESS_DENIED"
        );
    }

    let audit_text = std::fs::read_to_string(&audit_path).unwrap();
    assert!(!audit_text.contains(private_marker));
    assert!(!audit_text.contains(CHATGPT_TOKEN));
    assert!(!audit_text.contains(V03_TOKEN));
}

async fn tool_call(app: &axum::Router, token: &str, id: u64, name: &str, args: Value) -> Value {
    call(
        app,
        token,
        id,
        "tools/call",
        json!({"name":name,"arguments":args}),
    )
    .await
    .1
}

async fn call(
    app: &axum::Router,
    token: &str,
    id: u64,
    method: &str,
    params: Value,
) -> (StatusCode, Value) {
    let body =
        serde_json::to_vec(&json!({"jsonrpc":"2.0","id":id,"method":method,"params":params}))
            .unwrap();
    let request = Request::builder()
        .method("POST")
        .uri("/mcp/v1")
        .header("content-type", "application/json")
        .header("accept", "application/json, text/event-stream")
        .header("host", "127.0.0.1:4195")
        .header("authorization", format!("Bearer {token}"))
        .body(Body::from(body))
        .unwrap();
    let response = app.clone().oneshot(request).await.unwrap();
    let status = response.status();
    let body = to_bytes(response.into_body(), 2 * 1024 * 1024)
        .await
        .unwrap();
    (status, serde_json::from_slice(&body).unwrap())
}
