use kammi_v3_reader_gateway::audit::AuditLog;
use kammi_v3_reader_gateway::backend::LocalKammiBackend;
use kammi_v3_reader_gateway::config::GatewayConfig;
use kammi_v3_reader_gateway::job::{bind_current_process_to_job, DEFAULT_JOB_MEMORY_LIMIT_BYTES};
use kammi_v3_reader_gateway::reader::ReaderService;
use kammi_v3_reader_gateway::server::router_with_limits;
use std::net::SocketAddr;
use std::path::PathBuf;
use std::sync::Arc;
use tokio::net::TcpListener;

fn config_path() -> Result<PathBuf, String> {
    let mut args = std::env::args().skip(1);
    let Some(flag) = args.next() else {
        return Err("usage: kammi-v3-reader-gateway --config <protected-config.json>".into());
    };
    if flag != "--config" {
        return Err("usage: kammi-v3-reader-gateway --config <protected-config.json>".into());
    }
    let Some(path) = args.next() else {
        return Err("missing config path".into());
    };
    if args.next().is_some() {
        return Err("unexpected command-line arguments".into());
    }
    Ok(PathBuf::from(path))
}

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let _job_guard = bind_current_process_to_job(DEFAULT_JOB_MEMORY_LIMIT_BYTES, 1)
        .map_err(std::io::Error::other)?;
    let path = config_path().map_err(std::io::Error::other)?;
    let config = GatewayConfig::load(&path).map_err(std::io::Error::other)?;
    let limits = config.request_limits();
    let bind: SocketAddr = config.bind.parse()?;
    let audit = Arc::new(AuditLog::open(&config.audit_log_file).map_err(std::io::Error::other)?);
    let backend = Arc::new(LocalKammiBackend::from_config(&config).map_err(std::io::Error::other)?);
    let service = Arc::new(
        ReaderService::new(backend, &config.clients)
            .map_err(std::io::Error::other)?
            .with_record_scopes(config.client_record_scopes.clone())
            .with_v3_only(config.v3_only),
    );
    let listener = TcpListener::bind(bind).await?;
    eprintln!(
        "kammi-v3-reader-gateway listening on loopback {} ({} authenticated client(s), v3_only={}, max_concurrent={}, rate_per_min={}, burst={})",
        listener.local_addr()?,
        config.clients.len(),
        config.v3_only,
        limits.max_concurrent_requests,
        limits.rate_limit_per_minute,
        limits.rate_limit_burst
    );
    axum::serve(listener, router_with_limits(service, audit, limits))
        .with_graceful_shutdown(async {
            let _ = tokio::signal::ctrl_c().await;
        })
        .await?;
    Ok(())
}
