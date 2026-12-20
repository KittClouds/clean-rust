use anyhow::{anyhow, Result};
use kammi_pager::{run_worker, WorkerOptions};
use std::path::PathBuf;
use std::time::Duration;

fn default_data_dir() -> PathBuf {
    std::env::var("LOCALAPPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(|_| PathBuf::from("."))
        .join("KammiLinkV01")
}

#[tokio::main]
async fn main() -> Result<()> {
    let data_dir = default_data_dir();
    let mut options = WorkerOptions {
        endpoint: "http://127.0.0.1:4196/api/v1/pager/worker".into(),
        token_file: data_dir.join("secrets/codex_pager_worker.token"),
        source_scopes_file: data_dir.join("pager-source-scopes.json"),
        codex_executable: "codex".into(),
        artifact_dir: data_dir.join("pager-artifacts"),
        once: false,
        poll_interval: Duration::from_secs(5),
        max_runtime: Duration::from_secs(900),
    };
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--endpoint" => {
                options.endpoint = args
                    .next()
                    .ok_or_else(|| anyhow!("missing --endpoint value"))?
            }
            "--token-file" => {
                options.token_file = PathBuf::from(
                    args.next()
                        .ok_or_else(|| anyhow!("missing --token-file value"))?,
                )
            }
            "--source-scopes" => {
                options.source_scopes_file = PathBuf::from(
                    args.next()
                        .ok_or_else(|| anyhow!("missing --source-scopes value"))?,
                )
            }
            "--codex" => {
                options.codex_executable = args
                    .next()
                    .ok_or_else(|| anyhow!("missing --codex value"))?
            }
            "--artifact-dir" => {
                options.artifact_dir = PathBuf::from(
                    args.next()
                        .ok_or_else(|| anyhow!("missing --artifact-dir value"))?,
                )
            }
            "--poll-seconds" => {
                let seconds = args
                    .next()
                    .ok_or_else(|| anyhow!("missing --poll-seconds value"))?
                    .parse::<u64>()?;
                if !(1..=60).contains(&seconds) {
                    return Err(anyhow!("--poll-seconds must be 1..=60"));
                }
                options.poll_interval = Duration::from_secs(seconds);
            }
            "--max-runtime-seconds" => {
                let seconds = args
                    .next()
                    .ok_or_else(|| anyhow!("missing --max-runtime-seconds value"))?
                    .parse::<u64>()?;
                if !(30..=1800).contains(&seconds) {
                    return Err(anyhow!("--max-runtime-seconds must be 30..=1800"));
                }
                options.max_runtime = Duration::from_secs(seconds);
            }
            "--once" => options.once = true,
            "--help" | "-h" => {
                println!("kammi-pager-worker [--once] [--endpoint URL] [--token-file PATH] [--source-scopes PATH] [--codex EXE] [--artifact-dir PATH] [--poll-seconds 1..60] [--max-runtime-seconds 30..1800]");
                return Ok(());
            }
            other => return Err(anyhow!("unknown argument '{other}'")),
        }
    }
    eprintln!("Kammi Pager worker online; P0 read-only only. Ctrl+C stops polling.");
    run_worker(options).await
}
