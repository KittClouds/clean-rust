//! End-to-end integration test exercising the real HTTP `/mcp` server + real `kammi-mcp` stdio shim
//! binary with role-scoped Bearer token auth and `mentedb-storage` + `mentedb-graph` persistence.

use kammi_v3_core::grants::{
    generate_signing_key, sign_grant_payload, GrantAction, OwnerGrantPayload, OwnerVerifyingKey,
    SignerAssurance, DEFAULT_GRANT_MAX_TTL_MS, GRANT_SCHEMA_V1,
};
use kammi_v3_core::{now_ms, AuthorityStatus, PrincipalRole};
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

fn assert_access_denied(v: &Value) {
    assert_eq!(v["error"]["code"], -32003, "expected -32003, got {v}");
    assert_eq!(
        v["error"]["data"]["code"], "ACCESS_DENIED",
        "expected ACCESS_DENIED, got {v}"
    );
}

/// Refused either as an authority denial or as a tool-level failure.
fn refused(v: &Value) -> bool {
    v["error"]["code"] == -32003 || v["result"]["isError"] == true
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn real_stdio_shim_talks_to_live_kammid_http_server_with_bearer_roles() {
    let dir = TempDir::new().unwrap();
    let allowlist_dir = TempDir::new().unwrap();
    let outside_dir = TempDir::new().unwrap();
    let evidence_file = allowlist_dir.path().join("bank-06-closeout.json");
    std::fs::write(&evidence_file, br#"{"gate":"9/9","status":"PASS"}"#).unwrap();
    let outside_file = outside_dir.path().join("secret.txt");
    std::fs::write(&outside_file, b"outside-secret").unwrap();

    let owner_sk = generate_signing_key();
    let owner_vk = OwnerVerifyingKey::from_ed25519(owner_sk.verifying_key());

    let graph = Arc::new(KammiGraphStore::open(dir.path()).unwrap());
    graph.set_artifact_allowlist_roots(vec![allowlist_dir.path().to_path_buf()]);
    let phoenix = Arc::new(PhoenixBridgeClient::new(None));

    let mut tokens = HashMap::new();
    tokens.insert("tok-worker".to_string(), PrincipalRole::Worker);
    tokens.insert("tok-worker-b".to_string(), PrincipalRole::Worker);
    tokens.insert("tok-reader".to_string(), PrincipalRole::Reader);
    tokens.insert("tok-scorer".to_string(), PrincipalRole::Scorer);
    tokens.insert("tok-custody".to_string(), PrincipalRole::Custody);
    let mut actors = HashMap::new();
    actors.insert("tok-worker".to_string(), "e2e-agent".to_string());
    actors.insert("tok-worker-b".to_string(), "e2e-agent-b".to_string());

    let state = AppState {
        graph,
        phoenix,
        auth: Arc::new(AuthConfig {
            tokens,
            actors,
            default_role: PrincipalRole::Reader,
            require_auth: true,
        }),
        owner_verifying_key: Some(owner_vk),
        grant_max_ttl_ms: DEFAULT_GRANT_MAX_TTL_MS,
        allow_test_signer: false,
    };

    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let server = tokio::spawn(async move {
        axum::serve(listener, build_router(state)).await.unwrap();
    });

    let bin = env!("CARGO_BIN_EXE_kammi-mcp").to_string();
    let addr_str = addr.to_string();

    // Verify G9: raw '--token' CLI argument is rejected by kammi-mcp (must use --token-file / env)
    let raw_cli_rejected = Command::new(&bin)
        .args(["--addr", &addr_str, "--token", "tok-worker"])
        .output()
        .expect("run kammi-mcp --token rejection probe");
    assert!(!raw_cli_rejected.status.success());

    let worker_tok_file = dir.path().join("worker.token");
    std::fs::write(&worker_tok_file, "tok-worker\n").unwrap();

    // Run blocking child-process stdio I/O on Tokio's blocking pool so async server worker
    // threads (and their LIFO slots) are never blocked.
    tokio::task::spawn_blocking(move || {
        let mut child = Command::new(&bin)
            .args([
                "--addr",
                &addr_str,
                "--token-file",
                &worker_tok_file.display().to_string(),
            ])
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

        // Phase 2: Worker hashes allowlisted artifact and files promotion request
        let hashed = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 6, "method": "tools/call",
            "params": {
                "name": "research_hash_artifact",
                "arguments": { "path": evidence_file.display().to_string() }
            }
        }));
        assert_eq!(hashed["result"]["isError"], false);
        let ev_sha = hashed["result"]["structuredContent"]["sha256"]
            .as_str()
            .unwrap()
            .to_string();

        // Worker CANNOT hash file outside allowlist
        let denied_hash = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 7, "method": "tools/call",
            "params": {
                "name": "research_hash_artifact",
                "arguments": { "path": outside_file.display().to_string() }
            }
        }));
        assert_access_denied(&denied_hash);

        let claim = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 8, "method": "tools/call",
            "params": {
                "name": "graph_upsert_node",
                "arguments": {
                    "namespace": "research", "id": "bank-claim", "kind": "fact",
                    "title": "BANK-06 9/9", "summary": "Held-out gates pass",
                    "tags": ["bank-06"],
                    "evidence_sha256": ev_sha,
                    "source_uri": "bank-06-closeout.json"
                }
            }
        }));
        assert_eq!(claim["result"]["isError"], false);
        let promo_digest = claim["result"]["structuredContent"]["promotion_digest"]
            .as_str()
            .unwrap()
            .to_string();

        let promo_req = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 9, "method": "tools/call",
            "params": {
                "name": "research_request_promotion",
                "arguments": { "key": "research:bank-claim", "rationale": "Ready for owner signoff" }
            }
        }));
        assert_eq!(promo_req["result"]["isError"], false);

        // Worker CANNOT invoke custody_execute_signed_grant (-32003)
        let now = now_ms();
        let signed_promo = sign_grant_payload(
            &owner_sk,
            OwnerGrantPayload {
                version: GRANT_SCHEMA_V1.into(),
                grant_id: "e2e-promo-1".into(),
                action: GrantAction::Promote,
                nonce: "nonce-e2e-promo-01".into(),
                issued_ms: now.saturating_sub(1000),
                exp_ms: now + 60_000,
                signer_assurance: SignerAssurance::InteractiveTtyPassphrase,
                reason: "Owner verified BANK-06 receipt".into(),
                target_key: Some("research:bank-claim".into()),
                expected_promotion_digest: Some(promo_digest),
                expected_evidence_sha256: Some(ev_sha.clone()),
                target_authority_status: Some(AuthorityStatus::Verified),
                supporting_receipt_key: None,
                panel_id: None,
                dataset_sha256: None,
                scorer_binary_sha256: None,
                scorecard_sha256: None,
                config_sha256: None,
                authorized_target_keys: Vec::new(),
            },
        )
        .unwrap();

        let custody_blocked = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 10, "method": "tools/call",
            "params": {
                "name": "custody_execute_signed_grant",
                "arguments": { "grant": signed_promo }
            }
        }));
        assert_access_denied(&custody_blocked);

        // V03: the Worker route cannot relay grants (authority promotion) either.
        let worker_grant = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 11, "method": "tools/call",
            "params": {
                "name": "research_submit_signed_grant",
                "arguments": { "grant": signed_promo }
            }
        }));
        assert_access_denied(&worker_grant);

        // ---- V03 Worker write route: create-only runs, attribution, server hashing, denials ----
        let init_actor = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 100, "method": "initialize", "params": {}
        }));
        assert_eq!(init_actor["result"]["serverInfo"]["principalActor"], "e2e-agent");

        let run1 = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 101, "method": "tools/call",
            "params": { "name": "research_register_run", "arguments": {
                "campaign": "synthetic-acceptance", "run_slug": "e2e",
                "title": "E2E synthetic run", "summary": "Synthetic record",
                "status": "succeeded", "review": { "kind": "ai_only" },
                "config_sha256": { "config": "a".repeat(64) }
            }}
        }));
        assert_eq!(run1["result"]["isError"], false, "{run1}");
        let run1_key = run1["result"]["structuredContent"]["run"]["key"].as_str().unwrap().to_string();
        assert_eq!(run1_key, "research:run:synthetic-acceptance:e2e:a001");
        assert_eq!(run1["result"]["structuredContent"]["run"]["metadata"]["written_by"], "e2e-agent");
        assert_eq!(run1["result"]["structuredContent"]["write_receipt"]["durable"], true);
        let run1_sha = run1["result"]["structuredContent"]["run"]["content_sha256"].clone();

        let art = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 102, "method": "tools/call",
            "params": { "name": "research_register_artifact", "arguments": {
                "run_key": run1_key, "path": evidence_file.display().to_string(),
                "artifact_class": "receipt", "media_type": "application/json",
                "retention_class": "metadata_only"
            }}
        }));
        assert_eq!(art["result"]["isError"], false, "{art}");
        assert_eq!(art["result"]["structuredContent"]["sha256"], ev_sha);

        let view = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 103, "method": "tools/call",
            "params": { "name": "research_get_run", "arguments": { "run_key": run1_key } }
        }));
        assert_eq!(view["result"]["structuredContent"]["artifacts"][0]["sha256"], ev_sha);

        let run2 = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 104, "method": "tools/call",
            "params": { "name": "research_register_run", "arguments": {
                "campaign": "synthetic-acceptance", "run_slug": "e2e",
                "title": "E2E synthetic retry", "summary": "Synthetic failed attempt",
                "status": "failed", "review": { "kind": "ai_only" }, "retry_of": run1_key
            }}
        }));
        assert_eq!(run2["result"]["structuredContent"]["run"]["key"], "research:run:synthetic-acceptance:e2e:a002");
        let view_after = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 105, "method": "tools/call",
            "params": { "name": "research_get_run", "arguments": { "run_key": run1_key } }
        }));
        assert_eq!(view_after["result"]["structuredContent"]["run"]["content_sha256"], run1_sha);

        for (rid, args) in [
            (106, json!({ "namespace": "research", "id": "run:synthetic-acceptance:e2e:a001", "kind": "experiment", "title": "x", "summary": "x" })),
            (107, json!({ "namespace": "custody", "id": "synthetic-denial", "kind": "note", "title": "x", "summary": "x" })),
            (108, json!({ "namespace": "phoenix", "id": "synthetic-denial", "kind": "note", "title": "x", "summary": "x" })),
            (109, json!({ "namespace": "research", "id": "smuggle", "kind": "note", "title": "x", "summary": "x", "metadata": { "written_by": "someone-else" } })),
        ] {
            let r = send_and_recv(json!({
                "jsonrpc": "2.0", "id": rid, "method": "tools/call",
                "params": { "name": "graph_upsert_node", "arguments": args }
            }));
            assert_access_denied(&r);
        }
        let sync = send_and_recv(json!({
            "jsonrpc": "2.0", "id": 110, "method": "tools/call",
            "params": { "name": "phoenix_sync_workspace", "arguments": {} }
        }));
        assert_access_denied(&sync);

        drop(child_in);
        let status = child.wait().unwrap();
        assert!(status.success());

        // A second, distinctly attributed Worker cannot modify or extend agent A's run/nodes.
        let mut b_child = Command::new(&bin)
            .args(["--addr", &addr_str])
            .env("KAMMI_V3_TOKEN", "tok-worker-b")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .unwrap();
        {
            let mut b_in = b_child.stdin.take().unwrap();
            let mut b_out = BufReader::new(b_child.stdout.take().unwrap());
            let mut send_b = |req: Value| -> Value {
                writeln!(b_in, "{req}").unwrap();
                b_in.flush().unwrap();
                let mut line = String::new();
                b_out.read_line(&mut line).unwrap();
                serde_json::from_str(line.trim()).expect("valid json-rpc")
            };
            let foreign_art = send_b(json!({
                "jsonrpc": "2.0", "id": 120, "method": "tools/call",
                "params": { "name": "research_register_artifact", "arguments": {
                    "run_key": run1_key, "path": evidence_file.display().to_string(),
                    "artifact_class": "receipt", "media_type": "application/json",
                    "retention_class": "metadata_only"
                }}
            }));
            assert_access_denied(&foreign_art);
            let foreign_edit = send_b(json!({
                "jsonrpc": "2.0", "id": 121, "method": "tools/call",
                "params": { "name": "graph_upsert_node", "arguments": {
                    "namespace": "research", "id": "e2e-exp", "kind": "experiment",
                    "title": "Overwritten", "summary": "Agent B overwrite attempt"
                }}
            }));
            assert_access_denied(&foreign_edit);
        }
        assert!(b_child.wait().unwrap().success());

        // Owner-signed promotion is relayed by the Custody connection (not the Worker route).
        let mut c_child = Command::new(&bin)
            .args(["--addr", &addr_str])
            .env("KAMMI_V3_TOKEN", "tok-custody")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .unwrap();
        {
            let mut c_in = c_child.stdin.take().unwrap();
            let mut c_out = BufReader::new(c_child.stdout.take().unwrap());
            let mut send_c = |req: Value| -> Value {
                writeln!(c_in, "{req}").unwrap();
                c_in.flush().unwrap();
                let mut line = String::new();
                c_out.read_line(&mut line).unwrap();
                serde_json::from_str(line.trim()).expect("valid json-rpc")
            };
            let promo_ok = send_c(json!({
                "jsonrpc": "2.0", "id": 130, "method": "tools/call",
                "params": { "name": "custody_execute_signed_grant", "arguments": { "grant": signed_promo } }
            }));
            assert_eq!(promo_ok["result"]["isError"], false, "{promo_ok}");
            assert_eq!(
                promo_ok["result"]["structuredContent"]["promoted_node"]["authority_status"],
                "verified"
            );
            let replay = send_c(json!({
                "jsonrpc": "2.0", "id": 131, "method": "tools/call",
                "params": { "name": "custody_execute_signed_grant", "arguments": { "grant": signed_promo } }
            }));
            assert!(refused(&replay), "{replay}");
        }
        assert!(c_child.wait().unwrap().success());

        // Verify reader token is denied writes via a second shim instance (token via env, not CLI)
        let mut reader_child = Command::new(&bin)
            .args(["--addr", &addr_str])
            .env("KAMMI_V3_TOKEN", "tok-reader")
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

        // Verify Scorer strict grant-bound containment via third shim instance
        let mut scorer_child = Command::new(&bin)
            .args(["--addr", &addr_str])
            .env("KAMMI_V3_TOKEN", "tok-scorer")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .unwrap();
        {
            let mut s_in = scorer_child.stdin.take().unwrap();
            let mut s_out = BufReader::new(scorer_child.stdout.take().unwrap());
            let mut send_scorer = |req: Value| -> Value {
                writeln!(s_in, "{req}").unwrap();
                s_in.flush().unwrap();
                let mut line = String::new();
                s_out.read_line(&mut line).unwrap();
                serde_json::from_str(line.trim()).expect("valid json-rpc")
            };

            let st0 = send_scorer(json!({
                "jsonrpc": "2.0", "id": 18, "method": "tools/call",
                "params": {
                    "name": "graph_panel_status",
                    "arguments": { "panel_id": "e2e-panel-1" }
                }
            }));
            assert_eq!(st0["result"]["structuredContent"]["stage"], "sealed");

            // Scorer CANNOT fabricate a receipt without an authorized ScoreSealed grant
            let ungranted = send_scorer(json!({
                "jsonrpc": "2.0", "id": 19, "method": "tools/call",
                "params": {
                    "name": "scorer_record_receipt",
                    "arguments": {
                        "panel_id": "ungranted-panel",
                        "receipt_id": "fake-r0",
                        "title": "Fake",
                        "summary": "No grant",
                        "artifact_sha256": ev_sha,
                        "dataset_sha256": ev_sha,
                        "scorer_binary_sha256": "b".repeat(64),
                        "scorecard_sha256": "c".repeat(64),
                        "config_sha256": "d".repeat(64),
                        "target_claim_key": "research:bank-claim"
                    }
                }
            }));
            assert!(refused(&ungranted), "{ungranted}");

            // Owner signs ScoreSealed specifically binding panel, dataset, scorer, scorecard, config & claim
            let now_s = now_ms();
            let scorer_sha = "b".repeat(64);
            let scorecard_sha = "c".repeat(64);
            let config_sha = "d".repeat(64);
            let score_grant = sign_grant_payload(
                &owner_sk,
                OwnerGrantPayload {
                    version: GRANT_SCHEMA_V1.into(),
                    grant_id: "e2e-score-1".into(),
                    action: GrantAction::ScoreSealed,
                    nonce: "nonce-e2e-score-01".into(),
                    issued_ms: now_s.saturating_sub(1000),
                    exp_ms: now_s + 60_000,
                    signer_assurance: SignerAssurance::HardwareToken,
                    reason: "Authorize e2e-panel-1".into(),
                    target_key: None,
                    expected_promotion_digest: None,
                    expected_evidence_sha256: None,
                    target_authority_status: None,
                    supporting_receipt_key: None,
                    panel_id: Some("e2e-panel-1".into()),
                    dataset_sha256: Some(ev_sha.clone()),
                    scorer_binary_sha256: Some(scorer_sha.clone()),
                    scorecard_sha256: Some(scorecard_sha.clone()),
                    config_sha256: Some(config_sha.clone()),
                    authorized_target_keys: vec!["research:bank-claim".into()],
                },
            )
            .unwrap();

            let grant_ok = send_scorer(json!({
                "jsonrpc": "2.0", "id": 20, "method": "tools/call",
                "params": {
                    "name": "research_submit_signed_grant",
                    "arguments": { "grant": score_grant }
                }
            }));
            assert_eq!(grant_ok["result"]["isError"], false);

            let st1 = send_scorer(json!({
                "jsonrpc": "2.0", "id": 201, "method": "tools/call",
                "params": {
                    "name": "graph_panel_status",
                    "arguments": { "panel_id": "e2e-panel-1" }
                }
            }));
            assert_eq!(st1["result"]["structuredContent"]["stage"], "consumed");

            // Scorer trying wrong scorecard_sha256 MUST fail closed!
            let wrong_sc = send_scorer(json!({
                "jsonrpc": "2.0", "id": 202, "method": "tools/call",
                "params": {
                    "name": "scorer_record_receipt",
                    "arguments": {
                        "panel_id": "e2e-panel-1",
                        "receipt_id": "e2e-bad-sc",
                        "title": "Bad scorecard",
                        "summary": "Should fail",
                        "artifact_sha256": ev_sha,
                        "dataset_sha256": ev_sha,
                        "scorer_binary_sha256": scorer_sha,
                        "scorecard_sha256": "e".repeat(64),
                        "config_sha256": config_sha,
                        "target_claim_key": "research:bank-claim"
                    }
                }
            }));
            assert!(refused(&wrong_sc), "{wrong_sc}");

            let rec = send_scorer(json!({
                "jsonrpc": "2.0", "id": 21, "method": "tools/call",
                "params": {
                    "name": "scorer_record_receipt",
                    "arguments": {
                        "panel_id": "e2e-panel-1",
                        "receipt_id": "e2e-r1",
                        "title": "E2E Sealed Receipt",
                        "summary": "Score OK",
                        "artifact_sha256": ev_sha,
                        "dataset_sha256": ev_sha,
                        "scorer_binary_sha256": scorer_sha,
                        "scorecard_sha256": scorecard_sha,
                        "config_sha256": config_sha,
                        "target_claim_key": "research:bank-claim"
                    }
                }
            }));
            assert_eq!(rec["result"]["isError"], false);

            let st2 = send_scorer(json!({
                "jsonrpc": "2.0", "id": 211, "method": "tools/call",
                "params": {
                    "name": "graph_panel_status",
                    "arguments": { "panel_id": "e2e-panel-1" }
                }
            }));
            assert_eq!(st2["result"]["structuredContent"]["stage"], "finalized");

            // Scorer cannot call raw graph_upsert_node (-32003)
            let denied_res = send_scorer(json!({
                "jsonrpc": "2.0", "id": 22, "method": "tools/call",
                "params": {
                    "name": "graph_upsert_node",
                    "arguments": {
                        "namespace": "research", "id": "forged", "kind": "fact",
                        "title": "No", "summary": "Scorer blocked"
                    }
                }
            }));
            assert_eq!(denied_res["error"]["code"], -32003);

            // Scorer cannot invoke custody_* (-32003)
            let denied_cust = send_scorer(json!({
                "jsonrpc": "2.0", "id": 23, "method": "tools/call",
                "params": {
                    "name": "custody_promote_claim",
                    "arguments": {
                        "key": "research:bank-claim",
                        "authority_status": "governing",
                        "evidence_sha256": "a".repeat(64)
                    }
                }
            }));
            assert_eq!(denied_cust["error"]["code"], -32003);
        }
        assert!(scorer_child.wait().unwrap().success());
    })
    .await
    .unwrap();

    server.abort();
}
