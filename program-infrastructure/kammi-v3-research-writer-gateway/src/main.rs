use kammi_v3_research_writer_gateway::audit::AuditLog;
use kammi_v3_research_writer_gateway::backend::{LocalV03Backend, WriterBackend};
use kammi_v3_research_writer_gateway::config::{parse_loopback_addr, GatewayConfig};
use kammi_v3_research_writer_gateway::server::{router, WriterService};
use std::path::PathBuf;
use std::sync::Arc;
use tokio::net::TcpListener;

fn config_path() -> Result<PathBuf, String> {
    let mut args = std::env::args_os().skip(1);
    let Some(flag) = args.next() else {
        return Err("usage: kammi-v3-research-writer-gateway --config <absolute-path>".into());
    };
    if flag != "--config" {
        return Err("only --config <absolute-path> is supported".into());
    }
    let Some(path) = args.next() else {
        return Err("--config requires a path".into());
    };
    if args.next().is_some() {
        return Err("unexpected command-line argument".into());
    }
    let path = PathBuf::from(path);
    if !path.is_absolute() {
        return Err("configuration path must be absolute".into());
    }
    Ok(path)
}

#[tokio::main]
async fn main() {
    if let Err(error) = run().await {
        eprintln!("Kammi V3 research writer gateway stopped: {error}");
        std::process::exit(2);
    }
}

async fn run() -> Result<(), String> {
    let path = config_path()?;
    let config = GatewayConfig::load(&path)?;
    let bind = parse_loopback_addr(&config.bind, "bind")?;
    let backend = Arc::new(LocalV03Backend::from_files(
        &config.kammid_addr,
        &config.kammid_token_file,
    )?);
    let identity = backend.initialize().await.map_err(|_| {
        "V03 upstream initialization failed or the Worker actor is not the pinned ChatGPT actor"
            .to_string()
    })?;
    if identity["serverInfo"]["principalActor"].as_str() != Some(config.worker_actor.as_str()) {
        return Err(
            "V03 upstream actor does not match the configured ChatGPT research actor".into(),
        );
    }
    let audit = Arc::new(AuditLog::open(&config.audit_log_file)?);
    let service = Arc::new(WriterService::new(backend, config.clients));
    let listener = TcpListener::bind(bind)
        .await
        .map_err(|_| "cannot bind configured loopback address".to_string())?;
    let actual = listener
        .local_addr()
        .map_err(|_| "cannot read bound loopback address".to_string())?;
    if !actual.ip().is_loopback() {
        return Err("bound address is not loopback; refusing to start".into());
    }
    eprintln!(
        "Kammi V3 research writer gateway listening on {actual}; actor={}",
        config.worker_actor
    );
    axum::serve(listener, router(service, audit))
        .with_graceful_shutdown(shutdown_signal())
        .await
        .map_err(|_| "gateway HTTP server failed".to_string())
}

async fn shutdown_signal() {
    #[cfg(unix)]
    {
        use tokio::signal::unix::{signal, SignalKind};
        if let Ok(mut terminate) = signal(SignalKind::terminate()) {
            tokio::select! {
                _ = tokio::signal::ctrl_c() => {},
                _ = terminate.recv() => {},
            }
            return;
        }
    }
    let _ = tokio::signal::ctrl_c().await;
}
