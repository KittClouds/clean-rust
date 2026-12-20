use anyhow::{anyhow, Context, Result};
use kammi_board_store::BoardStore;
use kammi_link_core::{AgentProfile, AgentRole, ProviderSurface};
use kammi_link_mcp::{build_orraenix_router, validate_loopback_bind, GatewayState};
use std::fs;
use std::path::PathBuf;
use tokio::net::TcpListener;

fn env_path(key: &str, fallback: PathBuf) -> PathBuf {
    std::env::var_os(key).map(PathBuf::from).unwrap_or(fallback)
}

fn local_app_data() -> Result<PathBuf> {
    std::env::var_os("LOCALAPPDATA")
        .map(PathBuf::from)
        .ok_or_else(|| anyhow!("LOCALAPPDATA is required"))
}

#[tokio::main]
async fn main() -> Result<()> {
    let local = local_app_data()?;
    let data_dir = env_path(
        "ORRAENIX_KAMMI_HOME",
        local.join("OrraenixGeminiKammiBridgeR01"),
    );
    let pin_file = env_path(
        "ORRAENIX_KAMMI_PIN_FILE",
        local
            .join("KammiLinkV01")
            .join("secrets")
            .join("owner_authorize.pin"),
    );
    let worker = env_path(
        "ORRAENIX_WORKBENCH_WORKER",
        PathBuf::from(r"D:\orraenix-workbench-r02\orraenix-workspace.exe"),
    );
    let host_config = env_path(
        "ORRAENIX_WORKBENCH_GEMINI_CONFIG",
        PathBuf::from(r"D:\orraenix-gemini-r01\gemini-agent.json"),
    );
    let bind =
        std::env::var("ORRAENIX_KAMMI_BIND").unwrap_or_else(|_| "127.0.0.1:4197".to_string());
    let public_origin = std::env::var("ORRAENIX_KAMMI_PUBLIC_ORIGIN")
        .unwrap_or_else(|_| "https://gemini-orraenix.kittcloudworx.dpdns.org".to_string());

    if !worker.is_file() || !host_config.is_file() {
        return Err(anyhow!("ORRÆNIX worker or Gemini host profile is missing"));
    }
    let pin = fs::read_to_string(&pin_file)
        .with_context(|| format!("reading local owner PIN from {}", pin_file.display()))?;
    fs::create_dir_all(&data_dir)?;
    let store = BoardStore::open(&data_dir.join("oauth.sqlite"))?;
    store.upsert_agent(&AgentProfile {
        agent_id: "orraenix_gemini".into(),
        display_name: "ORRÆNIX Workbench (Gemini)".into(),
        role: AgentRole::Scientist,
        provider: ProviderSurface::GeminiApp,
        allowed_scopes: vec!["orraenix:read".into(), "notebook:write".into()],
        model_identity: "orraenix_workbench_r02_gemini".into(),
        disabled: false,
    })?;

    let state = GatewayState::new(store, public_origin, pin.trim())
        .map_err(|error| anyhow!(error))?
        .with_orraenix_worker(worker, host_config);
    let address = validate_loopback_bind(&bind).map_err(|error| anyhow!(error))?;
    let listener = TcpListener::bind(address).await?;
    eprintln!("ORRÆNIX Gemini bridge listening on {address}");
    axum::serve(listener, build_orraenix_router(state))
        .with_graceful_shutdown(async {
            let _ = tokio::signal::ctrl_c().await;
        })
        .await?;
    Ok(())
}
