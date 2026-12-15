use std::{net::TcpListener, path::Path, process::Stdio, time::Duration};

use anyhow::{Context, Result, bail};
use reqwest::Client;
use serde_json::Value;
use tokio::{
    process::{Child, Command},
    time::sleep,
};

pub struct ManagedLlamaServer {
    child: Child,
    pub base_url: String,
    pub version: String,
}

impl ManagedLlamaServer {
    pub async fn start(exe: &Path, model: &Path, port: u16, threads: usize) -> Result<Self> {
        if !exe.is_file() {
            bail!("llama-server executable not found: {}", exe.display());
        }
        if !model.is_file() {
            bail!("LFM3 model file not found: {}", model.display());
        }
        let listener = TcpListener::bind(("127.0.0.1", port))
            .with_context(|| format!("local model port {port} is unavailable"))?;
        drop(listener);

        let mut child = Command::new(exe)
            .arg("--model")
            .arg(model)
            .arg("--threads")
            .arg(threads.to_string())
            .arg("--threads-batch")
            .arg(threads.to_string())
            .arg("--ctx-size")
            .arg("8192")
            .arg("--parallel")
            .arg("1")
            .arg("--n-gpu-layers")
            .arg("0")
            .arg("--host")
            .arg("127.0.0.1")
            .arg("--port")
            .arg(port.to_string())
            .arg("--no-ui")
            .arg("--no-agent")
            .arg("--reasoning")
            .arg("off")
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .kill_on_drop(true)
            .spawn()
            .context("launch CPU-only LFM3 server")?;

        let base_url = format!("http://127.0.0.1:{port}");
        let client = Client::builder().timeout(Duration::from_secs(3)).build()?;
        let mut ready = false;
        for _ in 0..240 {
            if let Some(status) = child.try_wait()? {
                bail!("llama-server exited during startup with {status}");
            }
            if client
                .get(format!("{base_url}/health"))
                .send()
                .await
                .is_ok_and(|r| r.status().is_success())
            {
                ready = true;
                break;
            }
            sleep(Duration::from_millis(500)).await;
        }
        if !ready {
            bail!("llama-server did not become healthy within 120 seconds");
        }

        let version = match client.get(format!("{base_url}/props")).send().await {
            Ok(response) => match response.json::<Value>().await {
                Ok(value) => value
                    .get("build_info")
                    .and_then(Value::as_str)
                    .unwrap_or("LFM3 CPU runtime")
                    .to_owned(),
                Err(_) => "LFM3 CPU runtime; version response unreadable".to_owned(),
            },
            Err(_) => "LFM3 CPU runtime; version endpoint unavailable".to_owned(),
        };
        Ok(Self {
            child,
            base_url,
            version,
        })
    }

    pub fn pid(&self) -> Option<u32> {
        self.child.id()
    }
}
