//! End-to-end integration test exercising the real HTTP `/mcp` server + real `kammi-mcp` stdio shim
//! binary with role-scoped Bearer token auth and `mentedb-storage` + `mentedb-graph` persistence.

use kammi_v3_core::PrincipalRole;
use kammi_v3_graph::KammiGraphStore;
use kammi_v3_mcp::{build_router, AppState, AuthConfig};
use kammi_v3_phoenix_bridge::PhoenixBridgeClient;
use serde_json::{json, Value};
use std::collections::HashMap;
use std::io::{BufRead, BufReader, Write};
use std::process::{Command, Stdio};
use std::sync::Arc;
use tempfile::TempDir;
use tokio::net::TcpListener;

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn real_stdio_shim_talks_to_live_kammid_http_server_with_bearer_roles() {
    let dir = TempDir::new().unwrap();
    let graph = Arc::new(KammiGraphStore::open(dir.path()).unwrap());
    let phoenix = Arc::new(PhoenixBridgeClient::new(None));

    let mut tokens = HashMap::new();
    tokens.insert("tok-worker".to_string(), PrincipalRole::Worker);
    tokens.insert("tok-reader".to_string(), PrincipalRole::Reader);

    let state = AppState {
        graph,
        phoenix,
        auth: Arc::new(AuthConfig {
            tokens,
            default_role: PrincipalRole::Reader,
            require_auth: true,
        }),
    };

    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let server = tokio::spawn(async move {
        axum::serve(listener, build_router(state)).await.unwrap();
    });

    let bin = env!("CARGO_BIN_EXE_kammi-mcp").to_string();
    let addr_str = addr.to_string();

    // Run blocking child-process stdio I/O on Tokio's blocking pool so async server worker
    // threads (and their LIFO slots) are never blocked.
    tokio::task::spawn_blocking(move || {
        let mut child = Command::new(&bin)
            .args(["--addr", &addr_str, "--token", "tok-worker"])
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .expect("spawn kammi-mcp");

        let mut child_in = child.stdin.take().unwrap();
        let mut child_out = BufReader::new(child.stdout.take().unwrap());

        let mut send_and_recv = |req: Value| -> Value {
            writeln!(child_in, "{req}").unwrap();
            child_in.flush().unwrap();
            let mut line = String::new();
            child_out.read_line(&mut line).unwrap();
            serde_json::from_str(line.trim()).expect("valid json-rpc response")
        };

        let init = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}
        }));
        assert_eq!(init["result"]["serverInfo"]["name"], "kammi-v3");

        let up = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 2, "method": "tools/call",
            "params": {
                "name": "graph_upsert_node",
                "arguments": {
                    "namespace": "research", "id": "e2e-exp", "kind": "experiment",
                    "title": "E2E Experiment", "summary": "Live stdio -> HTTP -> mentedb"
                }
            }
        }));
        assert_eq!(up["result"]["isError"], false);

        let pain = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 3, "method": "tools/call",
            "params": {
                "name": "graph_record_pain",
                "arguments": {
                    "id": "vram-floor",
                    "title": "Check 8704 MiB free VRAM before GPU launch",
                    "lesson": "Defer non-disruptively if RTX 3080 free VRAM < 8704 MiB",
                    "targets": ["research:e2e-exp"]
                }
            }
        }));
        assert_eq!(pain["result"]["isError"], false);

        let qpain = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 4, "method": "tools/call",
            "params": {
                "name": "graph_query_pain",
                "arguments": { "target_key": "research:e2e-exp" }
            }
        }));
        assert_eq!(qpain["result"]["structuredContent"]["count"], 1);

        let snap = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 5, "method": "tools/call",
            "params": {
                "name": "graph_export_phoenix_snapshot",
                "arguments": { "center_key": "research:e2e-exp", "depth": 2 }
            }
        }));
        assert_eq!(snap["result"]["isError"], false);
        assert!(!snap["result"]["structuredContent"]["nodes"].as_array().unwrap().is_empty());

        drop(child_in);
        let status = child.wait().unwrap();
        assert!(status.success());

        // Verify reader token is denied writes via a second shim instance
        let mut reader_child = Command::new(&bin)
            .args(["--addr", &addr_str, "--token", "tok-reader"])
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .unwrap();
        {
            let mut r_in = reader_child.stdin.take().unwrap();
            let mut r_out = BufReader::new(reader_child.stdout.take().unwrap());
            writeln!(
                r_in,
                "{}",
                json!({
                    "jsonrpc": "2.0", "id": 9, "method": "tools/call",
                    "params": {
                        "name": "graph_upsert_node",
                        "arguments": {
                            "namespace": "research", "id": "denied", "kind": "fact",
                            "title": "No", "summary": "Reader cannot write"
                        }
                    }
                })
            )
            .unwrap();
            r_in.flush().unwrap();
            let mut line = String::new();
            r_out.read_line(&mut line).unwrap();
            let resp: Value = serde_json::from_str(line.trim()).unwrap();
            assert!(resp.get("error").is_some(), "reader write must be rejected");
        }
        assert!(reader_child.wait().unwrap().success());
    })
    .await
    .unwrap();

    server.abort();
}
