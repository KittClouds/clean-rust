//! `kammid`: Single-owner Kammi V3 local daemon.
//!
//! Owns the exclusive `mentedb-storage` + `mentedb-graph` data directory LOCK, enforces
//! loopback-only binding, exposes MCP over Streamable HTTP (`POST /mcp`, `GET /mcp`, `GET /health`)
//! for concurrent agents (Antigravity, Codex, Claude Code, custom clients), and optionally bridges
//! read-only to a running Phoenix Native workspace.

use anyhow::{anyhow, Result};
use kammi_v3_core::PrincipalRole;
use kammi_v3_graph::KammiGraphStore;
use kammi_v3_mcp::{build_router, validate_loopback_bind, AppState, AuthConfig};
use kammi_v3_phoenix_bridge::{validate_workspace_path, PhoenixBridgeClient};
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::Arc;
use tokio::net::TcpListener;

struct Cli {
    data_dir: PathBuf,
    bind: String,
    phoenix_workspace: Option<PathBuf>,
    reader_token: Option<String>,
    worker_token: Option<String>,
    reviewer_token: Option<String>,
    custody_token: Option<String>,
    require_auth: bool,
}

fn parse_cli() -> Cli {
    let mut data_dir = std::env::var("KAMMI_V3_DATA_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|_| PathBuf::from(r"D:\kammi-v3-data"));
    let mut bind = std::env::var("KAMMI_V3_BIND").unwrap_or_else(|_| "127.0.0.1:4193".to_string());
    let mut phoenix_workspace = std::env::var("KAMMI_V3_PHOENIX_WORKSPACE")
        .ok()
        .filter(|s| !s.is_empty())
        .map(PathBuf::from);
    let mut reader_token = std::env::var("KAMMI_V3_READER_TOKEN")
        .ok()
        .filter(|s| !s.is_empty());
    let mut worker_token = std::env::var("KAMMI_V3_WORKER_TOKEN")
        .ok()
        .filter(|s| !s.is_empty());
    let mut reviewer_token = std::env::var("KAMMI_V3_REVIEWER_TOKEN")
        .ok()
        .filter(|s| !s.is_empty());
    let mut custody_token = std::env::var("KAMMI_V3_CUSTODY_TOKEN")
        .ok()
        .filter(|s| !s.is_empty());
    let mut require_auth = false;

    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--data-dir" => {
                if let Some(v) = args.next() {
                    data_dir = PathBuf::from(v);
                }
            }
            "--bind" => {
                if let Some(v) = args.next() {
                    bind = v;
                }
            }
            "--phoenix-workspace" => {
                if let Some(v) = args.next() {
                    phoenix_workspace = Some(PathBuf::from(v));
                }
            }
            "--reader-token" => reader_token = args.next(),
            "--worker-token" => worker_token = args.next(),
            "--reviewer-token" => reviewer_token = args.next(),
            "--custody-token" => custody_token = args.next(),
            "--require-auth" => require_auth = true,
            _ => {}
        }
    }

    Cli {
        data_dir,
        bind,
        phoenix_workspace,
        reader_token,
        worker_token,
        reviewer_token,
        custody_token,
        require_auth,
    }
}

#[tokio::main]
async fn main() -> Result<()> {
    let cli = parse_cli();
    let bind_addr = validate_loopback_bind(&cli.bind).map_err(|e| anyhow!(e))?;
    if let Some(ref ws) = cli.phoenix_workspace {
        validate_workspace_path(ws)?;
    }

    let graph = Arc::new(KammiGraphStore::open(&cli.data_dir)?);
    let phoenix = Arc::new(PhoenixBridgeClient::new(cli.phoenix_workspace.clone()));

    let mut tokens = HashMap::new();
    if let Some(t) = cli.reader_token {
        tokens.insert(t, PrincipalRole::Reader);
    }
    if let Some(t) = cli.worker_token {
        tokens.insert(t, PrincipalRole::Worker);
    }
    if let Some(t) = cli.reviewer_token {
        tokens.insert(t, PrincipalRole::Reviewer);
    }
    if let Some(t) = cli.custody_token {
        tokens.insert(t, PrincipalRole::Custody);
    }

    let require_auth = cli.require_auth || !tokens.is_empty();
    let auth = Arc::new(AuthConfig {
        tokens,
        default_role: PrincipalRole::Worker,
        require_auth,
    });

    let state = AppState {
        graph: Arc::clone(&graph),
        phoenix,
        auth,
    };

    let listener = TcpListener::bind(bind_addr).await?;
    let local_addr = listener.local_addr()?;
    eprintln!(
        "kammid v{} listening on http://{}/mcp (data_dir={}, phoenix_workspace={:?})",
        env!("CARGO_PKG_VERSION"),
        local_addr,
        cli.data_dir.display(),
        cli.phoenix_workspace
    );

    let router = build_router(state);
    axum::serve(listener, router)
        .with_graceful_shutdown(async {
            let _ = tokio::signal::ctrl_c().await;
            eprintln!("kammid shutting down: checkpointing mentedb storage & graph...");
        })
        .await?;

    graph.checkpoint()?;
    eprintln!("kammid checkpoint complete.");
    Ok(())
}
