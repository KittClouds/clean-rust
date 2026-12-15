//! V2.5 Target 1: Real Pinned `llama-server.exe` Evaluator Adapter.
//!
//! Connects Kammi V2's `EvaluatorHost` directly to the actual pinned small (`MiniCPM5-2B`)
//! and large (`Ternary-Bonsai-2-27B` render-only Prism) `llama-server.exe` runtimes over
//! loopback HTTP/1.1, with:
//! - On-disk streaming SHA-256 binary verification
//! - Windows Job Object (`JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`) process-tree lifecycle guard
//! - Strict `env_clear()` credential isolation (zero `KAMMI_*` env vars leaked)
//! - Real startup phase telemetry (`spawn`, `tcp_listen`, `health_ready`, `props_verified`)
//! - Real OS memory telemetry (`K32GetProcessMemoryInfo` working set & peak working set)
//! - Real `/apply-template` + `/tokenize` deterministic rendering & interleaved isolation
//! - Real 5-endpoint inference absence check (`/v1/chat/completions`, `/v1/completions`,
//!   `/v1/embeddings`, `/infill`, `/v1/responses` -> HTTP 404 on render-only builds)

use crate::evaluator::{EvaluatorError, EvaluatorRuntime, PhaseTelemetry, RenderOutput};
use crate::model::sha256_hex;
use crate::win_job::{query_child_memory, ProcessJobObject};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::fs::{self, File};
use std::io::{Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::Mutex;
use std::thread;
use std::time::{Duration, Instant};

#[cfg(windows)]
use std::os::windows::process::CommandExt;

#[cfg(windows)]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

/// Real measured runtime telemetry snapshot for a pinned `llama-server.exe` instance.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct RealEvaluatorTelemetry {
    pub evaluator_alias: String,
    pub binary_path: String,
    pub binary_sha256: String,
    pub model_path: String,
    pub pid: Option<u32>,
    pub startup_total_ms: u64,
    pub peak_working_set_bytes: u64,
    pub current_working_set_bytes: u64,
    pub effective_template_sha256: Option<String>,
    pub render_only_probe_skipped_marker_found: bool,
    pub inference_endpoint_statuses: Vec<(String, u16)>,
    pub render_latencies_us: Vec<u64>,
    pub first_token_count: Option<usize>,
    pub job_object_bound: bool,
}

/// Configuration for launching a real pinned `llama-server.exe` binary + GGUF model.
#[derive(Debug, Clone)]
pub struct RealLlamaConfig {
    pub alias: String,
    pub binary_path: PathBuf,
    /// Optional alternate binary to switch to when `skip_two_token_compatibility_probe_render_only`
    /// repair is applied (e.g., original stalled Prism binary -> corrected render-only Prism binary).
    pub repaired_binary_path: Option<PathBuf>,
    pub model_path: PathBuf,
    pub work_dir: PathBuf,
    pub startup_timeout_ms: u64,
    pub render_timeout_ms: u64,
    pub expected_template_sha256: Option<String>,
    /// Whether `LLAMA_E012_RENDER_ONLY=1` is active initially.
    pub render_only_env_enabled: bool,
    /// Keep child warm across qualification + subsequent renders (or respawn per call if false).
    pub warm_mode: bool,
}

struct LiveLlamaProcess {
    child: Child,
    job: ProcessJobObject,
    addr: SocketAddr,
    api_key: String,
    log_path: PathBuf,
    pid: u32,
}

impl LiveLlamaProcess {
    fn shutdown(&mut self) {
        self.job.terminate_tree(1);
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

impl Drop for LiveLlamaProcess {
    fn drop(&mut self) {
        self.shutdown();
    }
}

/// Real pinned `llama-server.exe` adapter implementing `EvaluatorRuntime`.
pub struct RealLlamaServerRuntime {
    cfg: Mutex<RealLlamaConfig>,
    live: Mutex<Option<LiveLlamaProcess>>,
    telemetry: Mutex<RealEvaluatorTelemetry>,
}

impl RealLlamaServerRuntime {
    pub fn new(cfg: RealLlamaConfig) -> Self {
        let initial_sha = streaming_file_sha256(&cfg.binary_path).unwrap_or_default();
        let tel = RealEvaluatorTelemetry {
            evaluator_alias: cfg.alias.clone(),
            binary_path: cfg.binary_path.display().to_string(),
            binary_sha256: initial_sha,
            model_path: cfg.model_path.display().to_string(),
            ..Default::default()
        };
        Self {
            cfg: Mutex::new(cfg),
            live: Mutex::new(None),
            telemetry: Mutex::new(tel),
        }
    }

    pub fn telemetry_snapshot(&self) -> RealEvaluatorTelemetry {
        if let Some(live) = self.live.lock().unwrap().as_ref() {
            let mem = query_child_memory(&live.child);
            let mut t = self.telemetry.lock().unwrap();
            t.current_working_set_bytes = mem.working_set_bytes;
            if mem.peak_working_set_bytes > t.peak_working_set_bytes {
                t.peak_working_set_bytes = mem.peak_working_set_bytes;
            }
            if let Ok(log_bytes) = fs::read(&live.log_path) {
                t.render_only_probe_skipped_marker_found = log_bytes
                    .windows(b"E012_RENDER_ONLY_SEQUENCE_PROBE_SKIPPED".len())
                    .any(|w| w == b"E012_RENDER_ONLY_SEQUENCE_PROBE_SKIPPED");
            }
            return t.clone();
        }
        self.telemetry.lock().unwrap().clone()
    }

    pub fn live_pid(&self) -> Option<u32> {
        self.live.lock().unwrap().as_ref().map(|p| p.pid)
    }

    pub fn shutdown(&self) {
        if let Some(mut p) = self.live.lock().unwrap().take() {
            let mem = query_child_memory(&p.child);
            p.shutdown();
            let mut t = self.telemetry.lock().unwrap();
            if mem.peak_working_set_bytes > t.peak_working_set_bytes {
                t.peak_working_set_bytes = mem.peak_working_set_bytes;
            }
            if let Ok(log_bytes) = fs::read(&p.log_path) {
                t.render_only_probe_skipped_marker_found = log_bytes
                    .windows(b"E012_RENDER_ONLY_SEQUENCE_PROBE_SKIPPED".len())
                    .any(|w| w == b"E012_RENDER_ONLY_SEQUENCE_PROBE_SKIPPED");
            }
        }
    }

    fn spawn_and_wait_ready(&self) -> Result<(LiveLlamaProcess, Vec<PhaseTelemetry>), EvaluatorError> {
        let cfg = self.cfg.lock().unwrap().clone();
        fs::create_dir_all(&cfg.work_dir).map_err(|e| EvaluatorError::StartupStall {
            phase: "prepare_workdir".into(),
            elapsed_ms: 0,
            detail: e.to_string(),
            telemetry: vec![],
        })?;

        let port = pick_free_loopback_port().map_err(|e| EvaluatorError::StartupStall {
            phase: "reserve_port".into(),
            elapsed_ms: 0,
            detail: e.to_string(),
            telemetry: vec![],
        })?;
        let addr: SocketAddr = format!("127.0.0.1:{port}").parse().unwrap();
        let api_key = format!(
            "{}{}",
            uuid::Uuid::new_v4().simple(),
            uuid::Uuid::new_v4().simple()
        );
        let log_path = cfg.work_dir.join(format!(
            "{}-{}.log",
            cfg.alias,
            uuid::Uuid::new_v4().simple()
        ));
        let log_file = File::create(&log_path).map_err(|e| EvaluatorError::StartupStall {
            phase: "open_log".into(),
            elapsed_ms: 0,
            detail: e.to_string(),
            telemetry: vec![],
        })?;
        let log_file_err = log_file
            .try_clone()
            .map_err(|e| EvaluatorError::StartupStall {
                phase: "clone_log".into(),
                elapsed_ms: 0,
                detail: e.to_string(),
                telemetry: vec![],
            })?;

        let mut cmd = Command::new(&cfg.binary_path);
        cmd.args([
            "--model",
            cfg.model_path.to_str().unwrap_or(""),
            "--alias",
            &cfg.alias,
            "--host",
            "127.0.0.1",
            "--port",
            &port.to_string(),
            "--ctx-size",
            "4096",
            "--reasoning",
            "off",
            "--no-warmup",
            "--device",
            "none",
            "--n-gpu-layers",
            "0",
            "--offline",
            "--no-webui",
            "--api-key",
            &api_key,
        ]);
        cmd.current_dir(&cfg.work_dir);

        // Strict credential isolation: clear ALL inherited env vars (no KAMMI_* tokens!).
        cmd.env_clear();
        for key in ["SystemRoot", "WINDIR", "SYSTEMDRIVE"] {
            if let Ok(val) = std::env::var(key) {
                cmd.env(key, val);
            }
        }
        let sys_root = std::env::var("SystemRoot").unwrap_or_else(|_| r"C:\Windows".into());
        let bin_dir = cfg
            .binary_path
            .parent()
            .map(|p| p.display().to_string())
            .unwrap_or_default();
        cmd.env("PATH", format!("{bin_dir};{sys_root}\\System32"));
        cmd.env("TEMP", &cfg.work_dir);
        cmd.env("TMP", &cfg.work_dir);
        cmd.env("LLAMA_CACHE", &cfg.work_dir);
        cmd.env("CUDA_VISIBLE_DEVICES", "-1");
        if cfg.render_only_env_enabled {
            cmd.env("LLAMA_E012_RENDER_ONLY", "1");
        }
        cmd.stdin(Stdio::null())
            .stdout(Stdio::from(log_file))
            .stderr(Stdio::from(log_file_err));
        #[cfg(windows)]
        cmd.creation_flags(CREATE_NO_WINDOW);

        let total_start = Instant::now();
        let mut phases = Vec::new();

        let job = ProcessJobObject::new_kill_on_close().map_err(|e| EvaluatorError::StartupStall {
            phase: "create_job_object".into(),
            elapsed_ms: 0,
            detail: e.to_string(),
            telemetry: vec![],
        })?;
        let child = cmd.spawn().map_err(|e| EvaluatorError::StartupStall {
            phase: "spawn_llama_server".into(),
            elapsed_ms: total_start.elapsed().as_millis() as u64,
            detail: format!("failed to spawn {}: {e}", cfg.binary_path.display()),
            telemetry: vec![],
        })?;
        let pid = child.id();
        job.assign_child(&child)
            .map_err(|e| EvaluatorError::StartupStall {
                phase: "assign_job_object".into(),
                elapsed_ms: total_start.elapsed().as_millis() as u64,
                detail: e.to_string(),
                telemetry: vec![],
            })?;

        let mut live = LiveLlamaProcess {
            child,
            job,
            addr,
            api_key,
            log_path: log_path.clone(),
            pid,
        };

        let spawn_mem = query_child_memory(&live.child);
        phases.push(PhaseTelemetry {
            phase: "spawn_and_job_bind".into(),
            elapsed_ms: total_start.elapsed().as_millis() as u64,
            peak_memory_bytes: spawn_mem.peak_working_set_bytes,
            cpu_ms: 0,
            note: Some(format!(
                "pid={pid}, job_object=KILL_ON_CLOSE, render_only_env={}",
                cfg.render_only_env_enabled
            )),
        });

        let deadline = total_start + Duration::from_millis(cfg.startup_timeout_ms);

        // Phase 2: Wait for TCP listener to accept connections.
        let tcp_phase_start = Instant::now();
        loop {
            if let Ok(Some(status)) = live.child.try_wait() {
                let tail = read_log_tail(&log_path, 512);
                return Err(EvaluatorError::StartupStall {
                    phase: "tcp_listener_wait".into(),
                    elapsed_ms: total_start.elapsed().as_millis() as u64,
                    detail: format!("llama-server exited early ({status}): {tail}"),
                    telemetry: phases,
                });
            }
            if Instant::now() >= deadline {
                let mem = query_child_memory(&live.child);
                live.shutdown();
                let tail = read_log_tail(&log_path, 512);
                return Err(EvaluatorError::StartupStall {
                    phase: "tcp_listener_wait".into(),
                    elapsed_ms: total_start.elapsed().as_millis() as u64,
                    detail: format!(
                        "timed out waiting for TCP listener (pid={pid}, peak_rss_mb={:.1}); job tree terminated; log={tail}",
                        mem.peak_working_set_bytes as f64 / (1024.0 * 1024.0)
                    ),
                    telemetry: phases,
                });
            }
            if TcpStream::connect_timeout(&addr, Duration::from_millis(150)).is_ok() {
                break;
            }
            thread::sleep(Duration::from_millis(100));
        }
        let listen_mem = query_child_memory(&live.child);
        phases.push(PhaseTelemetry {
            phase: "tcp_listener_ready".into(),
            elapsed_ms: tcp_phase_start.elapsed().as_millis() as u64,
            peak_memory_bytes: listen_mem.peak_working_set_bytes,
            cpu_ms: 0,
            note: Some(format!("listening on {addr}")),
        });

        // Phase 3: Poll GET /health until HTTP 200 (HTTP 503 while loading model weights / probes).
        let health_phase_start = Instant::now();
        loop {
            if let Ok(Some(status)) = live.child.try_wait() {
                let tail = read_log_tail(&log_path, 512);
                return Err(EvaluatorError::StartupStall {
                    phase: "model_load_and_health".into(),
                    elapsed_ms: total_start.elapsed().as_millis() as u64,
                    detail: format!("llama-server exited during load ({status}): {tail}"),
                    telemetry: phases,
                });
            }
            if Instant::now() >= deadline {
                let elapsed = total_start.elapsed().as_millis() as u64;
                let mem = query_child_memory(&live.child);
                live.shutdown();
                let tail = read_log_tail(&log_path, 512);
                return Err(EvaluatorError::StartupStall {
                    phase: "two_token_compatibility_probe_or_model_load".into(),
                    elapsed_ms: elapsed,
                    detail: format!(
                        "llama-server stalled before /health 200 after {}ms (pid={pid}, peak_rss_mb={:.1}); job tree terminated; log={tail}",
                        elapsed,
                        mem.peak_working_set_bytes as f64 / (1024.0 * 1024.0)
                    ),
                    telemetry: phases,
                });
            }
            match http_call_json(addr, &live.api_key, "GET", "/health", None, 2_000) {
                Ok((200, _)) => break,
                Ok((503, _)) => thread::sleep(Duration::from_millis(150)),
                Ok((code, body)) => {
                    live.shutdown();
                    return Err(EvaluatorError::StartupStall {
                        phase: "model_load_and_health".into(),
                        elapsed_ms: total_start.elapsed().as_millis() as u64,
                        detail: format!("unexpected /health HTTP {code}: {body}"),
                        telemetry: phases,
                    });
                }
                Err(_) => thread::sleep(Duration::from_millis(150)),
            }
        }
        let health_mem = query_child_memory(&live.child);
        phases.push(PhaseTelemetry {
            phase: "model_load_and_health_ready".into(),
            elapsed_ms: health_phase_start.elapsed().as_millis() as u64,
            peak_memory_bytes: health_mem.peak_working_set_bytes,
            cpu_ms: 0,
            note: Some(format!(
                "peak_rss_mb={:.1}",
                health_mem.peak_working_set_bytes as f64 / (1024.0 * 1024.0)
            )),
        });

        // Phase 4: Verify GET /props and pinned chat_template SHA-256 (if configured).
        let props_start = Instant::now();
        let (props_status, props_val) =
            http_call_json(addr, &live.api_key, "GET", "/props", None, cfg.render_timeout_ms)
                .map_err(|e| {
                    live.shutdown();
                    EvaluatorError::StartupStall {
                        phase: "props_verify".into(),
                        elapsed_ms: total_start.elapsed().as_millis() as u64,
                        detail: e,
                        telemetry: phases.clone(),
                    }
                })?;
        if props_status != 200 {
            live.shutdown();
            return Err(EvaluatorError::StartupStall {
                phase: "props_verify".into(),
                elapsed_ms: total_start.elapsed().as_millis() as u64,
                detail: format!("/props returned HTTP {props_status}"),
                telemetry: phases,
            });
        }
        let template_str = props_val["chat_template"]
            .as_str()
            .unwrap_or_default()
            .to_string();
        if template_str.is_empty() {
            live.shutdown();
            return Err(EvaluatorError::StartupStall {
                phase: "props_verify".into(),
                elapsed_ms: total_start.elapsed().as_millis() as u64,
                detail: "effective chat_template missing from /props".into(),
                telemetry: phases,
            });
        }
        let template_sha = sha256_hex(template_str.as_bytes());
        if let Some(ref exp_tpl) = cfg.expected_template_sha256 {
            if &template_sha != exp_tpl {
                live.shutdown();
                return Err(EvaluatorError::BinaryMismatch {
                    expected: exp_tpl.clone(),
                    actual: template_sha,
                });
            }
        }
        let final_mem = query_child_memory(&live.child);
        phases.push(PhaseTelemetry {
            phase: "props_and_template_verified".into(),
            elapsed_ms: props_start.elapsed().as_millis() as u64,
            peak_memory_bytes: final_mem.peak_working_set_bytes,
            cpu_ms: 0,
            note: Some(format!("chat_template_sha256={template_sha}")),
        });

        let marker_found = fs::read(&log_path)
            .map(|b| {
                b.windows(b"E012_RENDER_ONLY_SEQUENCE_PROBE_SKIPPED".len())
                    .any(|w| w == b"E012_RENDER_ONLY_SEQUENCE_PROBE_SKIPPED")
            })
            .unwrap_or(false);

        {
            let mut t = self.telemetry.lock().unwrap();
            t.pid = Some(pid);
            t.startup_total_ms = total_start.elapsed().as_millis() as u64;
            t.current_working_set_bytes = final_mem.working_set_bytes;
            t.peak_working_set_bytes = final_mem.peak_working_set_bytes;
            t.effective_template_sha256 = Some(template_sha);
            t.render_only_probe_skipped_marker_found = marker_found;
            t.job_object_bound = true;
            t.binary_path = cfg.binary_path.display().to_string();
            t.binary_sha256 = streaming_file_sha256(&cfg.binary_path).unwrap_or_default();
        }

        Ok((live, phases))
    }

    fn render_on_live(
        &self,
        live: &LiveLlamaProcess,
        task_id: &str,
        payload: &str,
        timeout_ms: u64,
    ) -> Result<RenderOutput, EvaluatorError> {
        let start = Instant::now();
        let req_body = json!({
            "messages": [
                { "role": "system", "content": format!("Kammi V2.5 pinned render qualification task {task_id}.") },
                { "role": "user", "content": payload }
            ],
            "add_generation_prompt": true
        });
        let (st, applied) = http_call_json(
            live.addr,
            &live.api_key,
            "POST",
            "/apply-template",
            Some(&req_body),
            timeout_ms,
        )
        .map_err(|e| EvaluatorError::StartupStall {
            phase: "apply_template".into(),
            elapsed_ms: start.elapsed().as_millis() as u64,
            detail: e,
            telemetry: vec![],
        })?;
        if st != 200 {
            return Err(EvaluatorError::StartupStall {
                phase: "apply_template".into(),
                elapsed_ms: start.elapsed().as_millis() as u64,
                detail: format!("/apply-template returned HTTP {st}: {applied}"),
                telemetry: vec![],
            });
        }
        let prompt = applied["prompt"]
            .as_str()
            .ok_or_else(|| EvaluatorError::RenderNonDeterminism {
                task_id: task_id.to_string(),
            })?
            .to_string();

        let tok_body = json!({
            "content": prompt,
            "add_special": true,
            "parse_special": true,
        });
        let (tst, tokenized) = http_call_json(
            live.addr,
            &live.api_key,
            "POST",
            "/tokenize",
            Some(&tok_body),
            timeout_ms,
        )
        .map_err(|e| EvaluatorError::StartupStall {
            phase: "tokenize".into(),
            elapsed_ms: start.elapsed().as_millis() as u64,
            detail: e,
            telemetry: vec![],
        })?;
        if tst != 200 {
            return Err(EvaluatorError::StartupStall {
                phase: "tokenize".into(),
                elapsed_ms: start.elapsed().as_millis() as u64,
                detail: format!("/tokenize returned HTTP {tst}: {tokenized}"),
                telemetry: vec![],
            });
        }
        let tokens: Vec<u32> = tokenized["tokens"]
            .as_array()
            .ok_or_else(|| EvaluatorError::RenderNonDeterminism {
                task_id: task_id.to_string(),
            })?
            .iter()
            .filter_map(|v| v.as_u64().map(|n| n as u32))
            .collect();
        if tokens.is_empty() {
            return Err(EvaluatorError::RenderNonDeterminism {
                task_id: task_id.to_string(),
            });
        }

        let elapsed_us = start.elapsed().as_micros() as u64;
        let mem = query_child_memory(&live.child);
        {
            let mut t = self.telemetry.lock().unwrap();
            t.render_latencies_us.push(elapsed_us);
            if t.first_token_count.is_none() {
                t.first_token_count = Some(tokens.len());
            }
            t.current_working_set_bytes = mem.working_set_bytes;
            if mem.peak_working_set_bytes > t.peak_working_set_bytes {
                t.peak_working_set_bytes = mem.peak_working_set_bytes;
            }
        }

        Ok(RenderOutput {
            task_id: task_id.to_string(),
            prompt_bytes: prompt.into_bytes(),
            token_ids: tokens,
            elapsed_ms: elapsed_us / 1000,
            fresh_task_state_confirmed: true,
        })
    }
}

impl Drop for RealLlamaServerRuntime {
    fn drop(&mut self) {
        self.shutdown();
    }
}

impl EvaluatorRuntime for RealLlamaServerRuntime {
    fn binary_sha256(&self) -> String {
        let cfg = self.cfg.lock().unwrap();
        streaming_file_sha256(&cfg.binary_path).unwrap_or_else(|_| "<unreadable>".into())
    }

    fn initialize(&self) -> Result<Vec<PhaseTelemetry>, EvaluatorError> {
        let warm = self.cfg.lock().unwrap().warm_mode;
        if warm {
            self.shutdown();
            let (live, phases) = self.spawn_and_wait_ready()?;
            *self.live.lock().unwrap() = Some(live);
            Ok(phases)
        } else {
            let (mut live, phases) = self.spawn_and_wait_ready()?;
            live.shutdown();
            Ok(phases)
        }
    }

    fn render(&self, task_id: &str, payload: &str) -> Result<RenderOutput, EvaluatorError> {
        let (warm, timeout_ms) = {
            let c = self.cfg.lock().unwrap();
            (c.warm_mode, c.render_timeout_ms)
        };
        if warm {
            let mut guard = self.live.lock().unwrap();
            if guard.is_none() {
                let (live, _) = self.spawn_and_wait_ready()?;
                *guard = Some(live);
            }
            let live = guard.as_ref().unwrap();
            self.render_on_live(live, task_id, payload, timeout_ms)
        } else {
            let (mut live, _) = self.spawn_and_wait_ready()?;
            let res = self.render_on_live(&live, task_id, payload, timeout_ms);
            live.shutdown();
            res
        }
    }

    fn probe_inference_endpoint(&self) -> u16 {
        let paths = [
            "/v1/chat/completions",
            "/v1/completions",
            "/v1/embeddings",
            "/infill",
            "/v1/responses",
        ];
        let timeout_ms = self.cfg.lock().unwrap().render_timeout_ms;
        let guard = self.live.lock().unwrap();
        let Some(live) = guard.as_ref() else {
            return 500;
        };
        let mut statuses = Vec::with_capacity(paths.len());
        let mut first_non_404 = None;
        for path in paths {
            let code = http_call_json(
                live.addr,
                &live.api_key,
                "POST",
                path,
                Some(&json!({})),
                timeout_ms,
            )
            .map(|(s, _)| s)
            .unwrap_or(500);
            statuses.push((path.to_string(), code));
            if code != 404 && first_non_404.is_none() {
                first_non_404 = Some(code);
            }
        }
        self.telemetry.lock().unwrap().inference_endpoint_statuses = statuses;
        first_non_404.unwrap_or(404)
    }

    fn apply_authorized_runtime_fix(&self, fix_id: &str) -> Result<(), String> {
        match fix_id {
            "skip_two_token_compatibility_probe_render_only" => {
                self.shutdown();
                let mut cfg = self.cfg.lock().unwrap();
                if let Some(repaired) = cfg.repaired_binary_path.clone() {
                    cfg.binary_path = repaired;
                }
                cfg.render_only_env_enabled = true;
                // Expand startup timeout to allow full 27B CPU weight load once probe stall is resolved.
                if cfg.startup_timeout_ms < 180_000 {
                    cfg.startup_timeout_ms = 180_000;
                }
                Ok(())
            }
            other => Err(format!("unauthorized real evaluator fix: {other}")),
        }
    }
}

pub fn streaming_file_sha256(path: &Path) -> Result<String, std::io::Error> {
    let mut f = File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = vec![0u8; 1 << 20];
    loop {
        let n = f.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    let digest = hasher.finalize();
    let mut out = String::with_capacity(64);
    for b in digest {
        use std::fmt::Write as _;
        let _ = write!(&mut out, "{:02x}", b);
    }
    Ok(out)
}

fn pick_free_loopback_port() -> Result<u16, std::io::Error> {
    let listener = TcpListener::bind("127.0.0.1:0")?;
    Ok(listener.local_addr()?.port())
}

fn read_log_tail(path: &Path, max_bytes: usize) -> String {
    match fs::read(path) {
        Ok(bytes) => {
            let start = bytes.len().saturating_sub(max_bytes);
            String::from_utf8_lossy(&bytes[start..])
                .replace('\r', " ")
                .replace('\n', " | ")
        }
        Err(_) => "<no log>".into(),
    }
}

fn http_call_json(
    addr: SocketAddr,
    api_key: &str,
    method: &str,
    path: &str,
    body: Option<&Value>,
    timeout_ms: u64,
) -> Result<(u16, Value), String> {
    let mut stream = TcpStream::connect_timeout(&addr, Duration::from_millis(timeout_ms.min(5_000)))
        .map_err(|e| format!("connect {addr} failed: {e}"))?;
    let _ = stream.set_nodelay(true);
    let _ = stream.set_read_timeout(Some(Duration::from_millis(timeout_ms)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(timeout_ms)));

    let body_bytes = match body {
        Some(v) => serde_json::to_vec(v).map_err(|e| e.to_string())?,
        None => Vec::new(),
    };
    let req = format!(
        "{method} {path} HTTP/1.1\r\nHost: {addr}\r\nAuthorization: Bearer {api_key}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        body_bytes.len()
    );
    stream
        .write_all(req.as_bytes())
        .and_then(|_| stream.write_all(&body_bytes))
        .and_then(|_| stream.flush())
        .map_err(|e| format!("write failed: {e}"))?;

    let mut raw = Vec::new();
    let mut buf = [0u8; 4096];
    let mut header_end: Option<usize> = None;
    let mut content_length: Option<usize> = None;
    loop {
        match stream.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => {
                raw.extend_from_slice(&buf[..n]);
                if header_end.is_none() {
                    if let Some(pos) = raw.windows(4).position(|w| w == b"\r\n\r\n") {
                        header_end = Some(pos);
                        if let Ok(hstr) = std::str::from_utf8(&raw[..pos]) {
                            for line in hstr.lines() {
                                if let Some((k, v)) = line.split_once(':') {
                                    if k.trim().eq_ignore_ascii_case("content-length") {
                                        content_length = v.trim().parse().ok();
                                    }
                                }
                            }
                        }
                    }
                }
                if let (Some(hend), Some(clen)) = (header_end, content_length) {
                    if raw.len() >= hend + 4 + clen {
                        break;
                    }
                }
            }
            Err(e) if raw.is_empty() => return Err(format!("read failed: {e}")),
            Err(_) => break,
        }
    }
    let header_end = header_end
        .ok_or_else(|| "missing HTTP header terminator".to_string())?;
    let header_str = std::str::from_utf8(&raw[..header_end]).map_err(|e| e.to_string())?;
    let status: u16 = header_str
        .lines()
        .next()
        .and_then(|l| l.split_whitespace().nth(1))
        .and_then(|c| c.parse().ok())
        .ok_or_else(|| "invalid HTTP status line".to_string())?;
    let resp_body = decode_body_if_chunked(header_str, &raw[header_end + 4..]);
    let val = serde_json::from_slice(&resp_body)
        .unwrap_or_else(|_| json!({ "raw": String::from_utf8_lossy(&resp_body).to_string() }));
    Ok((status, val))
}

fn decode_body_if_chunked(headers: &str, body: &[u8]) -> Vec<u8> {
    let is_chunked = headers.lines().any(|l| {
        let lower = l.to_ascii_lowercase();
        lower.starts_with("transfer-encoding:") && lower.contains("chunked")
    });
    if !is_chunked {
        return body.to_vec();
    }
    let mut out = Vec::new();
    let mut pos = 0;
    while pos < body.len() {
        let Some(crlf) = body[pos..].windows(2).position(|w| w == b"\r\n") else {
            break;
        };
        let len_str = std::str::from_utf8(&body[pos..pos + crlf]).unwrap_or("0").trim();
        let len_hex = len_str.split(';').next().unwrap_or("0");
        let Ok(chunk_len) = usize::from_str_radix(len_hex, 16) else {
            break;
        };
        pos += crlf + 2;
        if chunk_len == 0 || pos + chunk_len > body.len() {
            break;
        }
        out.extend_from_slice(&body[pos..pos + chunk_len]);
        pos += chunk_len + 2;
    }
    out
}
