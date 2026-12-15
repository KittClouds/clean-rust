//! Local gateway daemon for Kinetic Kammi Link V01 (Milestone L0 + Lab Library Search).

use anyhow::{anyhow, Context, Result};
use kammi_board_store::BoardStore;
use kammi_hybrid_runtime::service::LazyHybridRuntime;
use kammi_link_core::{AgentProfile, AgentRole, ProviderSurface};
use kammi_link_library::{LabLibrary, LibraryRoot, PhoenixVaultSource, V3BridgeConfig};
use kammi_link_mcp::{build_router, validate_loopback_bind, GatewayState};
use kammi_notebook_store::{LegacyBoardImportRow, MansionStores, SourceWorkspaceMap};
use kammi_pager::{PagerStore, SourceScopeRegistry};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use tokio::net::TcpListener;
use uuid::Uuid;

fn default_data_dir() -> PathBuf {
    if let Ok(local) = std::env::var("LOCALAPPDATA") {
        if !local.trim().is_empty() {
            return PathBuf::from(local).join("KammiLinkV01");
        }
    }
    PathBuf::from(".kammi-link-v01")
}

fn default_v3_token_file() -> Option<PathBuf> {
    let local = std::env::var("LOCALAPPDATA").ok()?;
    let p = PathBuf::from(local).join("KammiV3").join("worker.token");
    if p.exists() {
        Some(p)
    } else {
        None
    }
}

fn default_lab_roots() -> Vec<LibraryRoot> {
    let candidates = [
        ("docs", r"c:\code land\clean-rust\docs"),
        ("experiments", r"c:\code land\clean-rust\experiments"),
        ("preservation", r"D:\kammi-preservation"),
    ];
    candidates
        .into_iter()
        .filter_map(|(label, path)| {
            let p = PathBuf::from(path);
            if p.is_dir() {
                Some(LibraryRoot {
                    label: label.to_string(),
                    path: p,
                })
            } else {
                None
            }
        })
        .collect()
}

fn generate_secret(prefix: &str) -> String {
    format!(
        "{prefix}_{}{}",
        Uuid::new_v4().simple(),
        Uuid::new_v4().simple()
    )
}

fn read_or_create_secret_file(path: &Path, prefix: &str) -> Result<String> {
    if path.exists() {
        let existing = fs::read_to_string(path)?.trim().to_string();
        if existing.len() >= 12 {
            return Ok(existing);
        }
    }
    if let Some(parent) = path.parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent)?;
        }
    }
    let val = generate_secret(prefix);
    fs::write(path, &val)?;
    Ok(val)
}

#[tokio::main]
async fn main() -> Result<()> {
    let mut bind_addr = "127.0.0.1:4196".to_string();
    let mut data_dir = default_data_dir();
    let mut public_origin = "http://127.0.0.1:4196".to_string();
    let mut bootstrap_local = true;
    let mut enable_library = true;
    let mut index_library_only = false;
    let mut custom_roots: Vec<LibraryRoot> = Vec::new();
    let mut phoenix_workspaces: Vec<PathBuf> = Vec::new();
    let mut v3_endpoint = "http://127.0.0.1:4193/mcp".to_string();
    let mut v3_token_file: Option<PathBuf> = default_v3_token_file();
    let mut enable_hybrid_runtime_exp = false;
    let mut hybrid_store_dir: Option<PathBuf> = None;
    let mut hybrid_telemetry_jsonl: Option<PathBuf> = None;
    let mut hybrid_model_dir = PathBuf::from(r"D:\phoenix-models\embeddinggemma-300m-ONNX");
    let mut pager_source_scopes_path: Option<PathBuf> = None;

    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--bind" => {
                bind_addr = args
                    .next()
                    .ok_or_else(|| anyhow!("missing value for --bind"))?;
            }
            "--data-dir" => {
                data_dir = PathBuf::from(
                    args.next()
                        .ok_or_else(|| anyhow!("missing value for --data-dir"))?,
                );
            }
            "--public-origin" => {
                public_origin = args
                    .next()
                    .ok_or_else(|| anyhow!("missing value for --public-origin"))?;
            }
            "--no-bootstrap-local" => {
                bootstrap_local = false;
            }
            "--no-library" => {
                enable_library = false;
            }
            "--index-library-only" => {
                index_library_only = true;
            }
            "--enable-hybrid-runtime-exp" => {
                enable_hybrid_runtime_exp = true;
            }
            "--hybrid-store-dir" => {
                hybrid_store_dir =
                    Some(PathBuf::from(args.next().ok_or_else(|| {
                        anyhow!("missing value for --hybrid-store-dir")
                    })?));
            }
            "--hybrid-telemetry-jsonl" => {
                hybrid_telemetry_jsonl =
                    Some(PathBuf::from(args.next().ok_or_else(|| {
                        anyhow!("missing value for --hybrid-telemetry-jsonl")
                    })?));
            }
            "--hybrid-model-dir" => {
                hybrid_model_dir = PathBuf::from(
                    args.next()
                        .ok_or_else(|| anyhow!("missing value for --hybrid-model-dir"))?,
                );
            }
            "--library-root" => {
                let raw = args
                    .next()
                    .ok_or_else(|| anyhow!("missing value for --library-root"))?;
                let (label, path) = raw
                    .split_once('=')
                    .ok_or_else(|| anyhow!("--library-root must be '<label>=<path>'"))?;
                custom_roots.push(LibraryRoot {
                    label: label.trim().to_string(),
                    path: PathBuf::from(path.trim()),
                });
            }
            "--phoenix-workspace" => {
                phoenix_workspaces
                    .push(PathBuf::from(args.next().ok_or_else(|| {
                        anyhow!("missing value for --phoenix-workspace")
                    })?));
            }
            "--v3-endpoint" => {
                v3_endpoint = args
                    .next()
                    .ok_or_else(|| anyhow!("missing value for --v3-endpoint"))?;
            }
            "--v3-token-file" => {
                v3_token_file =
                    Some(PathBuf::from(args.next().ok_or_else(|| {
                        anyhow!("missing value for --v3-token-file")
                    })?));
            }
            "--pager-source-scopes" => {
                pager_source_scopes_path =
                    Some(PathBuf::from(args.next().ok_or_else(|| {
                        anyhow!("missing value for --pager-source-scopes")
                    })?));
            }
            other => {
                return Err(anyhow!("unknown argument '{other}'"));
            }
        }
    }

    let library = if enable_library {
        let roots = if custom_roots.is_empty() {
            default_lab_roots()
        } else {
            custom_roots
        };
        let v3_cfg = v3_token_file.map(|tf| V3BridgeConfig {
            endpoint: v3_endpoint.clone(),
            token_file: tf,
        });
        let lib_db = data_dir.join("library_index.sqlite");
        if phoenix_workspaces.is_empty() {
            let default_sandbox =
                PathBuf::from(r"C:\phoenix-data\kammi-mcp-sandbox\workspace-v1.json");
            if default_sandbox.is_file() {
                phoenix_workspaces.push(default_sandbox);
            }
        }
        let vault_sources: Vec<PhoenixVaultSource> = phoenix_workspaces
            .into_iter()
            .filter(|p| p.is_file())
            .map(|p| PhoenixVaultSource {
                label: "phoenix".to_string(),
                workspace_manifest: p,
            })
            .collect();
        Some(LabLibrary::open(&lib_db, roots, v3_cfg)?.with_phoenix_vaults(vault_sources))
    } else {
        None
    };

    if index_library_only {
        let lib =
            library.ok_or_else(|| anyhow!("--index-library-only requires library enabled"))?;
        let rep = lib.rebuild_index()?;
        println!("{}", serde_json::to_string_pretty(&rep)?);
        return Ok(());
    }

    let socket_addr = validate_loopback_bind(&bind_addr).map_err(|e| anyhow!(e))?;
    let db_path = data_dir.join("board.sqlite");
    let secrets_dir = data_dir.join("secrets");
    fs::create_dir_all(&secrets_dir)?;

    let store = BoardStore::open(&db_path)?;
    store.seed_default_l0_agents()?;

    store.upsert_agent(&AgentProfile {
        agent_id: "scientist_1_chatgpt_sites".into(),
        display_name: "Scientist 1 (ChatGPT Sites Adapter)".into(),
        role: AgentRole::Scientist,
        provider: ProviderSurface::ChatGpt,
        allowed_scopes: vec!["board:read".into(), "board:write".into()],
        model_identity: "consumer_chatgpt_sites".into(),
        disabled: false,
    })?;

    store.upsert_agent(&AgentProfile {
        agent_id: "phoenix_native".into(),
        display_name: "Phoenix Native Desktop (Read-Only Lab Library & Mansion)".into(),
        role: AgentRole::ReaderProbe,
        provider: ProviderSurface::OwnerControl,
        allowed_scopes: vec![
            "board:read".into(),
            "notebook:read".into(),
            "foxglove:read".into(),
        ],
        model_identity: "phoenix_native_desktop".into(),
        disabled: false,
    })?;

    let owner_pin = read_or_create_secret_file(&secrets_dir.join("owner_authorize.pin"), "klpin")?;

    if bootstrap_local {
        let local_bindings: [(&str, &str, &str, &[&str], &str); 9] = [
            (
                "conn_local_codex",
                "codex.token",
                "codex",
                &[
                    "board:read",
                    "board:write",
                    "notebook:read",
                    "notebook:write",
                    "pager:request",
                    "pager:read",
                    "pager:cancel",
                ],
                "stdio",
            ),
            (
                "conn_local_antigravity",
                "antigravity.token",
                "antigravity",
                &[
                    "board:read",
                    "board:write",
                    "notebook:read",
                    "notebook:write",
                ],
                "stdio",
            ),
            (
                "conn_local_kammi",
                "chief_kammi.token",
                "chief_kammi",
                &[
                    "board:read",
                    "board:write",
                    "notebook:read",
                    "notebook:write",
                ],
                "http",
            ),
            (
                "conn_local_ro_probe",
                "readonly_probe.token",
                "l0_readonly_probe",
                &["board:read"],
                "http",
            ),
            (
                "conn_local_chatgpt_desktop",
                "chatgpt_desktop_l0.token",
                "scientist_1_chatgpt",
                &[
                    "board:read",
                    "board:write",
                    "notebook:read",
                    "notebook:write",
                    "pager:request",
                    "pager:read",
                    "pager:cancel",
                ],
                "stdio",
            ),
            (
                "conn_local_chatgpt_sites",
                "chatgpt_sites_l0.token",
                "scientist_1_chatgpt_sites",
                &["board:read", "board:write"],
                "rest_adapter",
            ),
            (
                "conn_local_phoenix_native",
                "phoenix_native.token",
                "phoenix_native",
                &["board:read", "notebook:read", "foxglove:read"],
                "http",
            ),
            (
                "conn_local_writer_foxglove",
                "writer_foxglove.token",
                "writer_foxglove",
                &["foxglove:read", "foxglove:write"],
                "http",
            ),
            (
                "conn_local_codex_pager_worker",
                "codex_pager_worker.token",
                "codex_pager_worker",
                &["pager:worker"],
                "http",
            ),
        ];
        for (conn_id, filename, agent_id, scopes, transport) in local_bindings {
            let tok = read_or_create_secret_file(&secrets_dir.join(filename), "kltok")?;
            let scope_vec: Vec<String> = scopes.iter().map(|s| (*s).to_string()).collect();
            store.upsert_scoped_token(conn_id, &tok, agent_id, &scope_vec, transport)?;
        }
    }

    let scope_registry = match pager_source_scopes_path {
        Some(path) => SourceScopeRegistry::load(&path).with_context(|| {
            format!(
                "loading Pager source-scope allowlist from {}",
                path.display()
            )
        })?,
        None => SourceScopeRegistry::empty(),
    };
    let pager_store = PagerStore::open(data_dir.join("pager.sqlite"))
        .context("opening separate Pager task database")?;
    let mut state = GatewayState::new(store, public_origin.clone(), &owner_pin)
        .map_err(|e| anyhow!(e))?
        .with_pager(pager_store, &scope_registry)
        .map_err(|error| anyhow!(error))?;
    let mut ws_map = SourceWorkspaceMap::default();
    if let Some(lib) = &library {
        for v in lib.phoenix_vaults() {
            if let Some(dir) = v.workspace_manifest.parent() {
                ws_map
                    .workspace_dirs
                    .entry("foxglove:sandbox".to_string())
                    .or_insert_with(|| dir.to_path_buf());
            }
        }
    }
    let legacy_msgs: Vec<LegacyBoardImportRow> = state
        .store
        .export_all_messages()
        .unwrap_or_default()
        .into_iter()
        .map(|m| LegacyBoardImportRow {
            message_id: m.message_id,
            sender_connection_id: m.sender_connection_id,
            sender_agent_id: m.sender_agent_id,
            recipient_agent_id: m.recipient_agent_id,
            channel: m.channel,
            body: m.body,
            content_sha256: m.content_sha256,
            created_at_utc: m.created_at_utc,
        })
        .collect();
    let mansion_stores = MansionStores::open(&data_dir, ws_map)?;
    if !legacy_msgs.is_empty() {
        let _ = mansion_stores.import_legacy_l0_messages(&legacy_msgs);
    }
    state = state.with_notebook_stores(mansion_stores);
    let effective_hybrid_store = hybrid_store_dir.unwrap_or_else(|| {
        std::env::var("LOCALAPPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|_| data_dir.clone())
            .join("KammiHybridRuntime")
            .join("fob01-p4")
    });
    let effective_telemetry =
        hybrid_telemetry_jsonl.unwrap_or_else(|| data_dir.join("hybrid_telemetry.jsonl"));
    let hybrid_rt = Arc::new(LazyHybridRuntime::new(
        enable_hybrid_runtime_exp,
        effective_hybrid_store,
        data_dir.join("library_index.sqlite"),
        effective_telemetry,
        hybrid_model_dir,
    ));
    hybrid_rt
        .validate_policy_at_startup()
        .context("fail-closed hybrid revocation policy validation at startup")?;
    state = state.with_hybrid_runtime(hybrid_rt);
    if let Some(lib) = library {
        let lib_bg = lib.clone();
        tokio::task::spawn_blocking(move || {
            match lib_bg.rebuild_index() {
                Ok(rep) => eprintln!(
                    "kammi-link-library indexed {} files ({} bytes), excluded_blocked={}, excluded_secret={}",
                    rep.total_indexed_files,
                    rep.total_indexed_bytes,
                    rep.excluded_blocked_path,
                    rep.excluded_credential_pattern
                ),
                Err(e) => eprintln!("kammi-link-library background index error: {e}"),
            }
        });
        state = state.with_library(lib);
    }

    let router = build_router(state);
    let listener = TcpListener::bind(socket_addr).await?;
    let local = listener.local_addr()?;

    eprintln!(
        "kammi-link-gateway listening on http://{} (public_origin={}, data_dir={})",
        local,
        public_origin,
        data_dir.display()
    );
    axum::serve(listener, router).await?;
    Ok(())
}

