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

#[cfg(windows)]
mod local_permissions;
mod local_service;

struct Cli {
    data_dir: PathBuf,
    bind: String,
    phoenix_workspace: Option<PathBuf>,
    reader_token: Option<String>,
    worker_token: Option<String>,
    reviewer_token: Option<String>,
    scorer_token: Option<String>,
    custody_token: Option<String>,
    /// Actor id for the single `--worker-token-file` token (default `worker-default`).
    worker_actor: Option<String>,
    /// Per-writer Worker tokens: `(actor_id, token)` loaded from `<dir>/<actor_id>.token`.
    worker_actor_tokens: Vec<(String, String)>,
    artifact_allowlist_dirs: Vec<PathBuf>,
    artifact_deny_components: Vec<String>,
    owner_pubkey: Option<String>,
    allow_test_signer: bool,
    grant_max_ttl_ms: u64,
    require_auth: bool,
    local_owner_sid: Option<String>,
    local_pipe_name: String,
}

fn read_trimmed_nonempty_file(path: &std::path::Path, label: &str) -> Result<String> {
    let raw = std::fs::read_to_string(path)
        .map_err(|e| anyhow!("failed to read {label} '{}': {e}", path.display()))?;
    let trimmed = raw.trim().to_string();
    if trimmed.is_empty() {
        return Err(anyhow!("{label} '{}' is empty", path.display()));
    }
    Ok(trimmed)
}

/// Load `<dir>/<actor_id>.token` files as per-writer Worker credentials. Token values are
/// never logged; only actor ids are reported.
fn load_worker_token_dir(dir: &std::path::Path) -> Result<Vec<(String, String)>> {
    let meta = std::fs::symlink_metadata(dir)
        .map_err(|e| anyhow!("worker token dir '{}': {e}", dir.display()))?;
    if meta.file_type().is_symlink() || !meta.is_dir() {
        return Err(anyhow!(
            "worker token dir '{}' must be a real directory (not a link)",
            dir.display()
        ));
    }
    let mut out = Vec::new();
    for entry in std::fs::read_dir(dir)? {
        let entry = entry?;
        let path = entry.path();
        if path.extension().and_then(|e| e.to_str()) != Some("token") {
            continue;
        }
        if entry.file_type()?.is_symlink() {
            return Err(anyhow!(
                "worker token '{}' must not be a link",
                path.display()
            ));
        }
        let stem = path
            .file_stem()
            .and_then(|s| s.to_str())
            .ok_or_else(|| anyhow!("unreadable worker token file name in '{}'", dir.display()))?;
        let actor = kammi_v3_graph::research::validate_actor_id(stem)
            .map_err(|e| anyhow!("worker token '{}': {e}", path.display()))?;
        let token = read_trimmed_nonempty_file(&path, "worker actor token")?;
        out.push((actor, token));
    }
    out.sort();
    Ok(out)
}

fn parse_cli_from<I>(args_iter: I) -> Result<Cli>
where
    I: IntoIterator<Item = String>,
{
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
    let mut scorer_token = std::env::var("KAMMI_V3_SCORER_TOKEN")
        .ok()
        .filter(|s| !s.is_empty());
    let mut custody_token = std::env::var("KAMMI_V3_CUSTODY_TOKEN")
        .ok()
        .filter(|s| !s.is_empty());

    let mut reader_token_file = std::env::var("KAMMI_V3_READER_TOKEN_FILE")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from);
    let mut worker_token_file = std::env::var("KAMMI_V3_WORKER_TOKEN_FILE")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from);
    let mut reviewer_token_file = std::env::var("KAMMI_V3_REVIEWER_TOKEN_FILE")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from);
    let mut scorer_token_file = std::env::var("KAMMI_V3_SCORER_TOKEN_FILE")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from);
    let mut custody_token_file = std::env::var("KAMMI_V3_CUSTODY_TOKEN_FILE")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from);

    let mut artifact_allowlist_dirs: Vec<PathBuf> =
        std::env::var_os("KAMMI_V3_ARTIFACT_ALLOWLIST_DIRS")
            .map(|raw| {
                std::env::split_paths(&raw)
                    .filter(|p| !p.as_os_str().is_empty())
                    .collect()
            })
            .unwrap_or_default();
    let mut owner_pubkey = std::env::var("KAMMI_V3_OWNER_PUBKEY")
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty());
    let mut owner_pubkey_file = std::env::var("KAMMI_V3_OWNER_PUBKEY_FILE")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from);
    let mut allow_test_signer = std::env::var("KAMMI_V3_ALLOW_TEST_SIGNER")
        .ok()
        .is_some_and(|v| matches!(v.trim(), "1" | "true" | "TRUE"));
    let mut grant_max_ttl_ms = std::env::var("KAMMI_V3_GRANT_MAX_TTL_SECS")
        .ok()
        .and_then(|s| s.trim().parse::<u64>().ok())
        .map(|secs| secs.saturating_mul(1000))
        .unwrap_or(kammi_v3_core::grants::DEFAULT_GRANT_MAX_TTL_MS);
    let mut require_auth = false;
    let mut local_owner_sid = std::env::var("KAMMI_V3_LOCAL_OWNER_SID")
        .ok()
        .filter(|value| !value.trim().is_empty());
    let mut local_pipe_name = std::env::var("KAMMI_V3_LOCAL_PIPE_NAME")
        .unwrap_or_else(|_| r"\\.\pipe\kammi-v3-local-research".to_string());
    let mut worker_actor = std::env::var("KAMMI_V3_WORKER_ACTOR")
        .ok()
        .filter(|s| !s.trim().is_empty());
    let mut worker_token_dir = std::env::var("KAMMI_V3_WORKER_TOKEN_DIR")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from);
    let mut artifact_deny_components: Vec<String> = Vec::new();

    let mut args = args_iter.into_iter();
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
            "--reader-token" | "--worker-token" | "--reviewer-token" | "--scorer-token"
            | "--custody-token" => {
                return Err(anyhow!(
                    "passing bearer secrets via CLI argument '{arg}' is disabled (G9 process-argument hardening); use '{arg}-file <path>' or KAMMI_V3_*_TOKEN_FILE / KAMMI_V3_*_TOKEN env vars"
                ));
            }
            "--reader-token-file" => reader_token_file = args.next().map(PathBuf::from),
            "--worker-token-file" => worker_token_file = args.next().map(PathBuf::from),
            "--reviewer-token-file" => reviewer_token_file = args.next().map(PathBuf::from),
            "--scorer-token-file" => scorer_token_file = args.next().map(PathBuf::from),
            "--custody-token-file" => custody_token_file = args.next().map(PathBuf::from),
            "--artifact-allowlist-dir" => {
                if let Some(v) = args.next() {
                    artifact_allowlist_dirs.push(PathBuf::from(v));
                }
            }
            "--owner-pubkey" | "--owner-pubkey-hex" => owner_pubkey = args.next(),
            "--owner-pubkey-file" => owner_pubkey_file = args.next().map(PathBuf::from),
            "--allow-test-signer" => allow_test_signer = true,
            "--grant-max-ttl-secs" => {
                if let Some(v) = args.next() {
                    if let Ok(secs) = v.trim().parse::<u64>() {
                        grant_max_ttl_ms = secs.saturating_mul(1000);
                    }
                }
            }
            "--require-auth" => require_auth = true,
            "--local-owner-sid" => local_owner_sid = args.next(),
            "--local-pipe-name" => {
                if let Some(value) = args.next() {
                    local_pipe_name = value;
                }
            }
            "--worker-actor" => worker_actor = args.next(),
            "--worker-token-dir" => worker_token_dir = args.next().map(PathBuf::from),
            "--artifact-deny-component" => {
                if let Some(v) = args.next() {
                    artifact_deny_components.push(v);
                }
            }
            _ => {}
        }
    }

    if let Some(ref p) = reader_token_file {
        reader_token = Some(read_trimmed_nonempty_file(p, "reader_token_file")?);
    }
    if let Some(ref p) = worker_token_file {
        worker_token = Some(read_trimmed_nonempty_file(p, "worker_token_file")?);
    }
    if let Some(ref p) = reviewer_token_file {
        reviewer_token = Some(read_trimmed_nonempty_file(p, "reviewer_token_file")?);
    }
    if let Some(ref p) = scorer_token_file {
        scorer_token = Some(read_trimmed_nonempty_file(p, "scorer_token_file")?);
    }
    if let Some(ref p) = custody_token_file {
        custody_token = Some(read_trimmed_nonempty_file(p, "custody_token_file")?);
    }
    if let Some(ref p) = owner_pubkey_file {
        owner_pubkey = Some(read_trimmed_nonempty_file(p, "owner_pubkey_file")?);
    }
    let worker_actor = match worker_actor {
        Some(a) => Some(
            kammi_v3_graph::research::validate_actor_id(&a)
                .map_err(|e| anyhow!("--worker-actor: {e}"))?,
        ),
        None => None,
    };
    let worker_actor_tokens = match worker_token_dir {
        Some(ref d) => load_worker_token_dir(d)?,
        None => Vec::new(),
    };

    Ok(Cli {
        data_dir,
        bind,
        phoenix_workspace,
        reader_token,
        worker_token,
        reviewer_token,
        scorer_token,
        custody_token,
        worker_actor,
        worker_actor_tokens,
        artifact_allowlist_dirs,
        artifact_deny_components,
        owner_pubkey,
        allow_test_signer,
        grant_max_ttl_ms,
        require_auth,
        local_owner_sid,
        local_pipe_name,
    })
}

fn parse_cli() -> Result<Cli> {
    parse_cli_from(std::env::args().skip(1))
}

type TokenMaps = (HashMap<String, PrincipalRole>, HashMap<String, String>);

/// Token -> role and token -> actor maps. A token value may be bound to exactly one principal.
fn build_token_maps(cli: &Cli) -> Result<TokenMaps> {
    let mut tokens: HashMap<String, PrincipalRole> = HashMap::new();
    let mut actors: HashMap<String, String> = HashMap::new();
    let mut add = |t: &String, role: PrincipalRole, actor: Option<String>| -> Result<()> {
        if tokens.insert(t.clone(), role).is_some() {
            return Err(anyhow!(
                "the same bearer token is configured for more than one principal; every role/actor needs a distinct token"
            ));
        }
        if let Some(a) = actor {
            actors.insert(t.clone(), a);
        }
        Ok(())
    };
    if let Some(t) = &cli.reader_token {
        add(t, PrincipalRole::Reader, None)?;
    }
    if let Some(t) = &cli.worker_token {
        add(t, PrincipalRole::Worker, cli.worker_actor.clone())?;
    }
    for (actor, t) in &cli.worker_actor_tokens {
        add(t, PrincipalRole::Worker, Some(actor.clone()))?;
    }
    if let Some(t) = &cli.reviewer_token {
        add(t, PrincipalRole::Reviewer, None)?;
    }
    if let Some(t) = &cli.scorer_token {
        add(t, PrincipalRole::Scorer, None)?;
    }
    if let Some(t) = &cli.custody_token {
        add(t, PrincipalRole::Custody, None)?;
    }
    Ok((tokens, actors))
}

#[tokio::main]
async fn main() -> Result<()> {
    let cli = parse_cli()?;
    let bind_addr = validate_loopback_bind(&cli.bind).map_err(|e| anyhow!(e))?;
    if let Some(ref ws) = cli.phoenix_workspace {
        validate_workspace_path(ws)?;
    }

    let graph = Arc::new(KammiGraphStore::open(&cli.data_dir)?);
    if !cli.artifact_allowlist_dirs.is_empty() {
        graph.set_artifact_allowlist_roots(cli.artifact_allowlist_dirs.clone());
    }
    graph.set_artifact_deny_components(cli.artifact_deny_components.clone());
    let owner_verifying_key = match cli.owner_pubkey.as_deref() {
        Some(spec) => Some(kammi_v3_core::grants::parse_owner_verifying_key(spec)?),
        None => None,
    };
    let phoenix = Arc::new(PhoenixBridgeClient::new(cli.phoenix_workspace.clone()));

    let (tokens, actors) = build_token_maps(&cli)?;
    let worker_actor_ids: Vec<&String> = actors.values().collect();
    eprintln!("kammid worker actors: {:?}", worker_actor_ids);

    let require_auth = cli.require_auth || !tokens.is_empty();
    let auth = Arc::new(AuthConfig {
        tokens,
        actors,
        default_role: PrincipalRole::Worker,
        require_auth,
    });

    let state = AppState {
        graph: Arc::clone(&graph),
        phoenix,
        auth,
        owner_verifying_key,
        grant_max_ttl_ms: cli.grant_max_ttl_ms,
        allow_test_signer: cli.allow_test_signer,
    };

    #[cfg(windows)]
    let local_installation_id = cli
        .local_owner_sid
        .as_ref()
        .map(|_| local_service::load_or_create_installation_id(&cli.data_dir))
        .transpose()?;

    let listener = TcpListener::bind(bind_addr).await?;
    let local_addr = listener.local_addr()?;
    eprintln!(
        "kammid v{} listening on http://{}/mcp (data_dir={}, phoenix_workspace={:?})",
        env!("CARGO_PKG_VERSION"),
        local_addr,
        cli.data_dir.display(),
        cli.phoenix_workspace
    );

    #[cfg(windows)]
    let local_task = cli.local_owner_sid.clone().map(|owner_sid| {
        let state = state.clone();
        let pipe_name = cli.local_pipe_name.clone();
        let installation_id = local_installation_id
            .clone()
            .expect("local installation id loaded when local pipe is enabled");
        tokio::spawn(async move {
            if let Err(error) =
                local_service::serve(state, pipe_name, owner_sid, installation_id).await
            {
                eprintln!("local Library pipe stopped: {error}");
            }
        })
    });
    #[cfg(not(windows))]
    if cli.local_owner_sid.is_some() {
        return Err(anyhow!("the local owner pipe is supported only on Windows"));
    }

    let router = build_router(state);
    axum::serve(listener, router)
        .with_graceful_shutdown(async {
            let _ = tokio::signal::ctrl_c().await;
            eprintln!("kammid shutting down: checkpointing mentedb storage & graph...");
        })
        .await?;

    #[cfg(windows)]
    if let Some(task) = local_task {
        task.abort();
    }
    graph.checkpoint()?;
    eprintln!("kammid checkpoint complete.");
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    struct TestDir(PathBuf);
    impl Drop for TestDir {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn loads_secrets_from_files_and_rejects_raw_cli_token_flags() {
        let root = std::env::temp_dir().join(format!("kammid-g9-test-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&root).unwrap();
        let dir = TestDir(root.clone());
        let pubkey_file = dir.0.join("owner-pubkey.txt");
        let custody_file = dir.0.join("custody.token");
        let worker_file = dir.0.join("worker.token");
        let scorer_file = dir.0.join("scorer.token");

        let sample_ed = format!("ed25519:{}", "a".repeat(64));
        std::fs::write(&pubkey_file, format!("  {sample_ed}  \n")).unwrap();
        std::fs::write(&custody_file, "cust-secret-01\n").unwrap();
        std::fs::write(&worker_file, "work-secret-01\n").unwrap();
        std::fs::write(&scorer_file, "scor-secret-01\n").unwrap();

        let cli = parse_cli_from(vec![
            "--owner-pubkey-file".into(),
            pubkey_file.display().to_string(),
            "--custody-token-file".into(),
            custody_file.display().to_string(),
            "--worker-token-file".into(),
            worker_file.display().to_string(),
            "--scorer-token-file".into(),
            scorer_file.display().to_string(),
        ])
        .unwrap();

        assert_eq!(cli.owner_pubkey.as_deref(), Some(sample_ed.as_str()));
        assert_eq!(cli.custody_token.as_deref(), Some("cust-secret-01"));
        assert_eq!(cli.worker_token.as_deref(), Some("work-secret-01"));
        assert_eq!(cli.scorer_token.as_deref(), Some("scor-secret-01"));
        assert!(!cli.allow_test_signer);

        for flag in [
            "--reader-token",
            "--worker-token",
            "--reviewer-token",
            "--scorer-token",
            "--custody-token",
        ] {
            let err = parse_cli_from(vec![flag.into(), "leaked-on-cmdline".into()])
                .err()
                .expect("raw CLI bearer token flag must fail");
            assert!(err.to_string().contains("G9 process-argument hardening"));
        }
    }
}
