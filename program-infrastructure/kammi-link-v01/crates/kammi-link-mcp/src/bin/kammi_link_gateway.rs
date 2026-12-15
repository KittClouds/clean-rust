//! Local gateway daemon for Kinetic Kammi Link V01 (Milestone L0 + Lab Library Search +
//! Kammi Live Library maintenance).

use anyhow::{anyhow, Context, Result};
use kammi_board_store::BoardStore;
use kammi_hybrid_runtime::live_refresh::{LiveRefreshConfig, LIVE_STATE_FILE};
use kammi_hybrid_runtime::service::LazyHybridRuntime;
use kammi_link_core::{AgentProfile, AgentRole, ProviderSurface};
use kammi_link_library::{LabLibrary, LibraryRoot, PhoenixVaultSource, V3BridgeConfig};
use kammi_link_mcp::{
    build_router, validate_loopback_bind, GatewayState, LIBRARY_ADMIN_CONNECTION_ID,
    SCOPE_LIBRARY_ADMIN,
};
use kammi_live_library::{HybridRefreshSettings, LiveLibrary, LiveLibraryConfig};
use kammi_notebook_store::{LegacyBoardImportRow, MansionStores, SourceWorkspaceMap};
use kammi_pager::{PagerStore, SourceScopeRegistry};
use std::fs;
use std::future::Future;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;
use tokio::net::TcpListener;
use uuid::Uuid;

const DEFAULT_SERVICE_NAME: &str = "KammiLinkGatewayV01";
const DEFAULT_REPO_ROOT: &str = r"C:\code land\clean-rust";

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

fn default_bootstrap_generations() -> Vec<PathBuf> {
    std::env::var("LOCALAPPDATA")
        .ok()
        .map(|l| {
            PathBuf::from(l)
                .join("KammiHybridRuntime")
                .join("fob01-p4")
                .join("generations")
                .join("gen-0004-p4-c2")
        })
        .filter(|p| p.is_dir())
        .into_iter()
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

/// Parsed command line. Every pre-existing flag keeps its meaning and default.
struct GatewayArgs {
    bind_addr: String,
    data_dir: PathBuf,
    public_origin: String,
    bootstrap_local: bool,
    enable_library: bool,
    index_library_only: bool,
    custom_roots: Vec<LibraryRoot>,
    phoenix_workspaces: Vec<PathBuf>,
    default_phoenix_vault: bool,
    v3_endpoint: String,
    v3_token_file: Option<PathBuf>,
    enable_hybrid_runtime_exp: bool,
    hybrid_store_dir: Option<PathBuf>,
    hybrid_telemetry_jsonl: Option<PathBuf>,
    hybrid_model_dir: PathBuf,
    pager_source_scopes_path: Option<PathBuf>,
    // Kammi Live Library
    live_library: bool,
    live_hybrid_refresh: bool,
    live_debounce_ms: u64,
    live_max_wait_ms: u64,
    live_hybrid_batch_ms: u64,
    live_reconcile_ms: u64,
    live_v3_poll_ms: u64,
    live_reconcile_on_start: bool,
    live_repo_root: PathBuf,
    live_bootstrap_generations: Option<Vec<PathBuf>>,
    live_keep_generations: usize,
    live_min_free_disk_mb: u64,
    live_embedder_idle_unload_s: u64,
    // Process hosting
    service: bool,
    service_name: String,
    log_file: Option<PathBuf>,
}

fn parse_args() -> Result<GatewayArgs> {
    let mut a = GatewayArgs {
        bind_addr: "127.0.0.1:4196".to_string(),
        data_dir: default_data_dir(),
        public_origin: "http://127.0.0.1:4196".to_string(),
        bootstrap_local: true,
        enable_library: true,
        index_library_only: false,
        custom_roots: Vec::new(),
        phoenix_workspaces: Vec::new(),
        default_phoenix_vault: true,
        v3_endpoint: "http://127.0.0.1:4193/mcp".to_string(),
        v3_token_file: default_v3_token_file(),
        enable_hybrid_runtime_exp: false,
        hybrid_store_dir: None,
        hybrid_telemetry_jsonl: None,
        hybrid_model_dir: PathBuf::from(r"D:\phoenix-models\embeddinggemma-300m-ONNX"),
        pager_source_scopes_path: None,
        live_library: true,
        live_hybrid_refresh: true,
        live_debounce_ms: 2_000,
        live_max_wait_ms: 30_000,
        live_hybrid_batch_ms: 60_000,
        live_reconcile_ms: 15 * 60 * 1000,
        live_v3_poll_ms: 15_000,
        live_reconcile_on_start: true,
        live_repo_root: PathBuf::from(DEFAULT_REPO_ROOT),
        live_bootstrap_generations: None,
        live_keep_generations: 3,
        live_min_free_disk_mb: 2048,
        live_embedder_idle_unload_s: 600,
        service: false,
        service_name: DEFAULT_SERVICE_NAME.to_string(),
        log_file: None,
    };
    let mut args = std::env::args().skip(1);
    let val = |name: &str, args: &mut std::iter::Skip<std::env::Args>| -> Result<String> {
        args.next()
            .ok_or_else(|| anyhow!("missing value for {name}"))
    };
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--bind" => a.bind_addr = val("--bind", &mut args)?,
            "--data-dir" => a.data_dir = PathBuf::from(val("--data-dir", &mut args)?),
            "--public-origin" => a.public_origin = val("--public-origin", &mut args)?,
            "--no-bootstrap-local" => a.bootstrap_local = false,
            "--no-library" => a.enable_library = false,
            "--index-library-only" => a.index_library_only = true,
            "--enable-hybrid-runtime-exp" => a.enable_hybrid_runtime_exp = true,
            "--hybrid-store-dir" => {
                a.hybrid_store_dir = Some(PathBuf::from(val("--hybrid-store-dir", &mut args)?))
            }
            "--hybrid-telemetry-jsonl" => {
                a.hybrid_telemetry_jsonl =
                    Some(PathBuf::from(val("--hybrid-telemetry-jsonl", &mut args)?))
            }
            "--hybrid-model-dir" => {
                a.hybrid_model_dir = PathBuf::from(val("--hybrid-model-dir", &mut args)?)
            }
            "--library-root" => {
                let raw = val("--library-root", &mut args)?;
                let (label, path) = raw
                    .split_once('=')
                    .ok_or_else(|| anyhow!("--library-root must be '<label>=<path>'"))?;
                a.custom_roots.push(LibraryRoot {
                    label: label.trim().to_string(),
                    path: PathBuf::from(path.trim()),
                });
            }
            "--phoenix-workspace" => a
                .phoenix_workspaces
                .push(PathBuf::from(val("--phoenix-workspace", &mut args)?)),
            "--no-default-phoenix-vault" => a.default_phoenix_vault = false,
            "--v3-endpoint" => a.v3_endpoint = val("--v3-endpoint", &mut args)?,
            "--v3-token-file" => {
                a.v3_token_file = Some(PathBuf::from(val("--v3-token-file", &mut args)?))
            }
            "--no-v3-bridge" => a.v3_token_file = None,
            "--pager-source-scopes" => {
                a.pager_source_scopes_path =
                    Some(PathBuf::from(val("--pager-source-scopes", &mut args)?))
            }
            "--no-live-library" => a.live_library = false,
            "--no-live-hybrid-refresh" => a.live_hybrid_refresh = false,
            "--live-debounce-ms" => a.live_debounce_ms = val(&arg, &mut args)?.parse()?,
            "--live-max-wait-ms" => a.live_max_wait_ms = val(&arg, &mut args)?.parse()?,
            "--live-hybrid-batch-ms" => a.live_hybrid_batch_ms = val(&arg, &mut args)?.parse()?,
            "--live-reconcile-ms" => a.live_reconcile_ms = val(&arg, &mut args)?.parse()?,
            "--live-v3-poll-ms" => a.live_v3_poll_ms = val(&arg, &mut args)?.parse()?,
            "--live-no-reconcile-on-start" => a.live_reconcile_on_start = false,
            "--live-repo-root" => a.live_repo_root = PathBuf::from(val(&arg, &mut args)?),
            "--live-bootstrap-generation" => a
                .live_bootstrap_generations
                .get_or_insert_with(Vec::new)
                .push(PathBuf::from(val(&arg, &mut args)?)),
            "--live-no-bootstrap-generations" => a.live_bootstrap_generations = Some(Vec::new()),
            "--live-keep-generations" => a.live_keep_generations = val(&arg, &mut args)?.parse()?,
            "--live-min-free-disk-mb" => a.live_min_free_disk_mb = val(&arg, &mut args)?.parse()?,
            "--live-embedder-idle-unload-s" => {
                a.live_embedder_idle_unload_s = val(&arg, &mut args)?.parse()?
            }
            "--service" => a.service = true,
            "--service-name" => a.service_name = val(&arg, &mut args)?,
            "--log-file" => a.log_file = Some(PathBuf::from(val(&arg, &mut args)?)),
            other => return Err(anyhow!("unknown argument '{other}'")),
        }
    }
    if a.live_debounce_ms < 100 || a.live_hybrid_batch_ms < 1_000 || a.live_reconcile_ms < 10_000 {
        return Err(anyhow!(
            "live-library limits: debounce >= 100 ms, hybrid batch >= 1000 ms, reconcile >= 10000 ms"
        ));
    }
    Ok(a)
}

/// The live refresher may only move CURRENT in an explicitly configured operational store:
/// a new/empty store, the FOB-01 operational store, or one it already manages. Reference
/// stores (P4, B-series, calibration) are never written.
fn live_hybrid_store_allowed(explicit: Option<&PathBuf>) -> Result<PathBuf, String> {
    let Some(dir) = explicit else {
        return Err("live hybrid refresh requires an explicit --hybrid-store-dir".into());
    };
    let name = dir
        .file_name()
        .map(|n| n.to_string_lossy().to_ascii_lowercase())
        .unwrap_or_default();
    if !dir.join("CURRENT.json").exists()
        || name == "fob01-operational"
        || dir.join(LIVE_STATE_FILE).exists()
    {
        Ok(dir.clone())
    } else {
        Err(format!(
            "store '{}' holds a published reference generation and is not an operational store; live hybrid refresh disabled",
            dir.display()
        ))
    }
}

fn main() -> Result<()> {
    let args = parse_args()?;
    #[cfg(windows)]
    if let Some(log) = &args.log_file {
        kammi_link_mcp::winsvc::redirect_std_streams(log)?;
    }
    if args.service {
        #[cfg(windows)]
        {
            let name = args.service_name.clone();
            let body: kammi_link_mcp::winsvc::ServiceBody = Box::new(move |mut stop, ready| {
                Box::pin(async move {
                    let shutdown = async move {
                        while !*stop.borrow() {
                            if stop.changed().await.is_err() {
                                break;
                            }
                        }
                    };
                    run_gateway(args, shutdown, ready).await
                })
            });
            return kammi_link_mcp::winsvc::run_service(&name, body);
        }
        #[cfg(not(windows))]
        return Err(anyhow!("--service is supported on Windows only"));
    }
    let rt = tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()?;
    rt.block_on(async move {
        let shutdown = async {
            let _ = tokio::signal::ctrl_c().await;
        };
        run_gateway(args, shutdown, || {}).await
    })
}

async fn run_gateway(
    args: GatewayArgs,
    shutdown: impl Future<Output = ()> + Send + 'static,
    on_ready: impl FnOnce(),
) -> Result<()> {
    let GatewayArgs {
        bind_addr,
        data_dir,
        public_origin,
        bootstrap_local,
        enable_library,
        index_library_only,
        custom_roots,
        phoenix_workspaces,
        v3_endpoint,
        v3_token_file,
        enable_hybrid_runtime_exp,
        hybrid_store_dir,
        hybrid_telemetry_jsonl,
        hybrid_model_dir,
        pager_source_scopes_path,
        ..
    } = &args;
    let (bind_addr, data_dir, public_origin) =
        (bind_addr.clone(), data_dir.clone(), public_origin.clone());
    let mut phoenix_workspaces = phoenix_workspaces.clone();

    let library = if *enable_library {
        let roots = if custom_roots.is_empty() {
            default_lab_roots()
        } else {
            custom_roots.clone()
        };
        let v3_cfg = v3_token_file.clone().map(|tf| V3BridgeConfig {
            endpoint: v3_endpoint.clone(),
            token_file: tf,
        });
        let lib_db = data_dir.join("library_index.sqlite");
        if phoenix_workspaces.is_empty() && args.default_phoenix_vault {
            let default_sandbox =
                PathBuf::from(r"C:\phoenix-data\kammi-mcp-sandbox\workspace-v1.json");
            if default_sandbox.is_file() {
                phoenix_workspaces.push(default_sandbox);
            }
        }
        let vault_sources: Vec<PhoenixVaultSource> = phoenix_workspaces
            .iter()
            .filter(|p| p.is_file())
            .map(|p| PhoenixVaultSource {
                label: "phoenix".to_string(),
                workspace_manifest: p.clone(),
            })
            .collect();
        Some(LabLibrary::open(&lib_db, roots, v3_cfg)?.with_phoenix_vaults(vault_sources))
    } else {
        None
    };

    if *index_library_only {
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

    // Local Live Library administrator. `library:` scopes are local-only: the board store never
    // issues them through OAuth, and the admin routes also require this exact connection id.
    store.upsert_agent(&AgentProfile {
        agent_id: "kammi_library_admin".into(),
        display_name: "Kammi Live Library Administrator (local owner control)".into(),
        role: AgentRole::Owner,
        provider: ProviderSurface::OwnerControl,
        allowed_scopes: vec![SCOPE_LIBRARY_ADMIN.into()],
        model_identity: "local_owner_control".into(),
        disabled: false,
    })?;

    let owner_pin = read_or_create_secret_file(&secrets_dir.join("owner_authorize.pin"), "klpin")?;

    if *bootstrap_local {
        let local_bindings: [(&str, &str, &str, &[&str], &str); 10] = [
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
            (
                LIBRARY_ADMIN_CONNECTION_ID,
                "library_admin.token",
                "kammi_library_admin",
                &[SCOPE_LIBRARY_ADMIN],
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
        Some(path) => SourceScopeRegistry::load(path).with_context(|| {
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
    let effective_hybrid_store = hybrid_store_dir.clone().unwrap_or_else(|| {
        std::env::var("LOCALAPPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|_| data_dir.clone())
            .join("KammiHybridRuntime")
            .join("fob01-p4")
    });
    let effective_telemetry = hybrid_telemetry_jsonl
        .clone()
        .unwrap_or_else(|| data_dir.join("hybrid_telemetry.jsonl"));
    let hybrid_rt = Arc::new(LazyHybridRuntime::new(
        *enable_hybrid_runtime_exp,
        effective_hybrid_store.clone(),
        data_dir.join("library_index.sqlite"),
        effective_telemetry,
        hybrid_model_dir.clone(),
    ));
    hybrid_rt
        .validate_policy_at_startup()
        .context("fail-closed hybrid revocation policy validation at startup")?;
    state = state.with_hybrid_runtime(Arc::clone(&hybrid_rt));

    let mut live_handle: Option<LiveLibrary> = None;
    if let Some(lib) = library {
        if args.live_library {
            let mut cfg = LiveLibraryConfig::with_defaults(&data_dir);
            cfg.debounce = Duration::from_millis(args.live_debounce_ms);
            cfg.max_coalesce_wait =
                Duration::from_millis(args.live_max_wait_ms.max(args.live_debounce_ms));
            cfg.hybrid_batch_interval = Duration::from_millis(args.live_hybrid_batch_ms);
            cfg.reconcile_interval = Duration::from_millis(args.live_reconcile_ms);
            cfg.v3_poll_interval =
                (args.live_v3_poll_ms > 0).then(|| Duration::from_millis(args.live_v3_poll_ms));
            cfg.reconcile_on_start = args.live_reconcile_on_start;
            cfg.min_free_disk_bytes = args.live_min_free_disk_mb * 1024 * 1024;
            cfg.embedder_idle_unload = Duration::from_secs(args.live_embedder_idle_unload_s);
            let hybrid_settings = if *enable_hybrid_runtime_exp && args.live_hybrid_refresh {
                match live_hybrid_store_allowed(hybrid_store_dir.as_ref()) {
                    Ok(store_dir) => Some(HybridRefreshSettings {
                        runtime: Arc::clone(&hybrid_rt),
                        refresh: LiveRefreshConfig {
                            sqlite_path: data_dir.join("library_index.sqlite"),
                            repo_root: args.live_repo_root.clone(),
                            store_dir,
                            bootstrap_generation_dirs: args
                                .live_bootstrap_generations
                                .clone()
                                .unwrap_or_else(default_bootstrap_generations),
                            keep_live_generations: args.live_keep_generations,
                            simulate_interrupt_before_publish: false,
                        },
                    }),
                    Err(why) => {
                        eprintln!("kammi-live-library: {why}");
                        None
                    }
                }
            } else {
                None
            };
            let live = LiveLibrary::start(lib.clone(), cfg, hybrid_settings)
                .context("starting Kammi Live Library maintenance")?;
            eprintln!(
                "kammi-live-library started (debounce={}ms hybrid_batch={}ms reconcile={}ms v3_poll={}ms)",
                args.live_debounce_ms, args.live_hybrid_batch_ms, args.live_reconcile_ms, args.live_v3_poll_ms
            );
            state = state.with_live_library(live.clone());
            live_handle = Some(live);
        } else {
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
        }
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
    on_ready();
    axum::serve(listener, router)
        .with_graceful_shutdown(shutdown)
        .await?;
    if let Some(live) = live_handle {
        live.shutdown().await;
    }
    eprintln!("kammi-link-gateway stopped");
    Ok(())
}
