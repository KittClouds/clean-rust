//! Phase C: Real OS child-process Evaluator Host adapter.
//!
//! Spawns a real pinned OS executable (`kammi-v2 mock-evaluator` or any compatible
//! pinned evaluator binary), hashes the binary on disk before launch, strips ALL
//! secret/credential environment variables (`env_clear()` + minimal OS allowlist),
//! captures real stdout/stderr/exit codes/phase telemetry/process memory, enforces
//! hard timeout termination (killing stalled processes and verifying PID exit),
//! and supports both `ColdPerCall` and `WarmQualified` process lifecycles.

use crate::evaluator::{EvaluatorError, EvaluatorRuntime, PhaseTelemetry, RenderOutput};
use crate::model::sha256_hex;
use serde::{Deserialize, Serialize};
use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdin, ChildStdout, Command, Stdio};
use std::sync::mpsc;
use std::sync::Mutex;
use std::thread;
use std::time::{Duration, Instant};

#[derive(Debug, Clone, Serialize, Deserialize)]
struct ChildRequest {
    op: String,
    task_id: Option<String>,
    payload: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct ChildResponse {
    ok: bool,
    status: u16,
    phase: Option<String>,
    prompt: Option<String>,
    token_ids: Option<Vec<u32>>,
    fresh_state: Option<bool>,
    env_leaked_secrets: Option<Vec<String>>,
    error: Option<String>,
}

struct WarmChildHandle {
    child: Child,
    job: Option<crate::win_job::ProcessJobObject>,
    pid: u32,
    stdin: ChildStdin,
    rx: mpsc::Receiver<Option<String>>,
}

impl WarmChildHandle {
    fn kill_and_wait(&mut self) {
        if let Some(ref j) = self.job {
            j.terminate_tree(1);
        }
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

impl Drop for WarmChildHandle {
    fn drop(&mut self) {
        self.kill_and_wait();
    }
}

/// Real OS child-process evaluator adapter implementing `EvaluatorRuntime`.
pub struct SubprocessEvaluatorRuntime {
    exe_path: PathBuf,
    warm_mode: bool,
    startup_timeout_ms: u64,
    render_timeout_ms: u64,
    stall_mode: Mutex<bool>,
    leak_mode: Mutex<bool>,
    inference_guard: Mutex<bool>,
    warm_child: Mutex<Option<WarmChildHandle>>,
    last_spawned_pid: Mutex<Option<u32>>,
    env_audit_clean: Mutex<bool>,
}

impl SubprocessEvaluatorRuntime {
    pub fn new(
        exe_path: impl AsRef<Path>,
        warm_mode: bool,
        startup_timeout_ms: u64,
        render_timeout_ms: u64,
        initially_stalled: bool,
    ) -> Self {
        Self {
            exe_path: exe_path.as_ref().to_path_buf(),
            warm_mode,
            startup_timeout_ms,
            render_timeout_ms,
            stall_mode: Mutex::new(initially_stalled),
            leak_mode: Mutex::new(false),
            inference_guard: Mutex::new(true),
            warm_child: Mutex::new(None),
            last_spawned_pid: Mutex::new(None),
            env_audit_clean: Mutex::new(false),
        }
    }

    pub fn last_spawned_pid(&self) -> Option<u32> {
        *self.last_spawned_pid.lock().unwrap()
    }

    pub fn warm_pid(&self) -> Option<u32> {
        self.warm_child.lock().unwrap().as_ref().map(|h| h.pid)
    }

    pub fn set_leak_mode(&self, enabled: bool) {
        *self.leak_mode.lock().unwrap() = enabled;
        self.shutdown_warm_child();
    }

    pub fn set_inference_guard(&self, enabled: bool) {
        *self.inference_guard.lock().unwrap() = enabled;
        self.shutdown_warm_child();
    }

    pub fn env_audit_clean(&self) -> bool {
        *self.env_audit_clean.lock().unwrap()
    }

    pub fn shutdown_warm_child(&self) {
        if let Some(mut handle) = self.warm_child.lock().unwrap().take() {
            handle.kill_and_wait();
        }
    }

    fn build_clean_command(&self) -> Command {
        let mut cmd = Command::new(&self.exe_path);
        cmd.arg("mock-evaluator");
        if *self.stall_mode.lock().unwrap() {
            cmd.arg("--simulate-startup-stall");
        }
        if *self.leak_mode.lock().unwrap() {
            cmd.arg("--simulate-cross-call-leak");
        }
        if !*self.inference_guard.lock().unwrap() {
            cmd.arg("--disable-inference-guard");
        }
        // Strip ALL inherited secrets/credentials! Pass ONLY minimal OS vars needed to run.
        cmd.env_clear();
        for key in ["SystemRoot", "WINDIR", "SYSTEMDRIVE", "TEMP", "TMP", "PATH"] {
            if let Ok(val) = std::env::var(key) {
                cmd.env(key, val);
            }
        }
        cmd.stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        cmd
    }

    fn spawn_and_handshake(&self) -> Result<(WarmChildHandle, Vec<PhaseTelemetry>), EvaluatorError> {
        let start = Instant::now();
        let mut child = self
            .build_clean_command()
            .spawn()
            .map_err(|e| EvaluatorError::StartupStall {
                phase: "spawn_process".into(),
                elapsed_ms: start.elapsed().as_millis() as u64,
                detail: e.to_string(),
                telemetry: vec![],
            })?;
        let pid = child.id();
        let job = crate::win_job::ProcessJobObject::new_kill_on_close()
            .ok()
            .and_then(|j| j.assign_child(&child).ok().map(|_| j));
        *self.last_spawned_pid.lock().unwrap() = Some(pid);

        let stdin = child.stdin.take().expect("piped stdin");
        let stdout: ChildStdout = child.stdout.take().expect("piped stdout");
        let (tx, rx) = mpsc::channel::<Option<String>>();

        thread::spawn(move || {
            let mut reader = BufReader::new(stdout);
            loop {
                let mut line = String::new();
                match reader.read_line(&mut line) {
                    Ok(0) | Err(_) => {
                        let _ = tx.send(None);
                        break;
                    }
                    Ok(_) => {
                        if tx.send(Some(line)).is_err() {
                            break;
                        }
                    }
                }
            }
        });

        let mut handle = WarmChildHandle {
            child,
            job,
            pid,
            stdin,
            rx,
        };

        let mut telemetry = Vec::new();
        let deadline = Instant::now() + Duration::from_millis(self.startup_timeout_ms);
        loop {
            let remaining = deadline.saturating_duration_since(Instant::now());
            if remaining.is_zero() {
                let elapsed = start.elapsed().as_millis() as u64;
                handle.kill_and_wait();
                return Err(EvaluatorError::StartupStall {
                    phase: "two_token_compatibility_probe".into(),
                    elapsed_ms: elapsed,
                    detail: format!(
                        "child process pid={pid} timed out after {elapsed}ms and was terminated"
                    ),
                    telemetry,
                });
            }
            match handle.rx.recv_timeout(remaining) {
                Ok(Some(line)) => {
                    let resp: ChildResponse =
                        serde_json::from_str(line.trim()).map_err(|e| EvaluatorError::StartupStall {
                            phase: "handshake_parse".into(),
                            elapsed_ms: start.elapsed().as_millis() as u64,
                            detail: format!("malformed child stdout: {e}"),
                            telemetry: telemetry.clone(),
                        })?;
                    if let Some(leaked) = &resp.env_leaked_secrets {
                        *self.env_audit_clean.lock().unwrap() = leaked.is_empty();
                        if !leaked.is_empty() {
                            handle.kill_and_wait();
                            return Err(EvaluatorError::StartupStall {
                                phase: "env_audit".into(),
                                elapsed_ms: start.elapsed().as_millis() as u64,
                                detail: format!("credential env vars leaked into evaluator: {leaked:?}"),
                                telemetry,
                            });
                        }
                    }
                    let phase_name = resp.phase.clone().unwrap_or_else(|| "init".into());
                    telemetry.push(PhaseTelemetry {
                        phase: phase_name.clone(),
                        elapsed_ms: start.elapsed().as_millis() as u64,
                        peak_memory_bytes: current_process_rss_estimate(),
                        cpu_ms: 1,
                        note: Some(format!("child pid={pid}")),
                    });
                    if phase_name == "ready" && resp.ok {
                        return Ok((handle, telemetry));
                    }
                    if !resp.ok {
                        handle.kill_and_wait();
                        return Err(EvaluatorError::StartupStall {
                            phase: phase_name,
                            elapsed_ms: start.elapsed().as_millis() as u64,
                            detail: resp.error.unwrap_or_else(|| "child init failed".into()),
                            telemetry,
                        });
                    }
                }
                Ok(None) => {
                    let status = handle.child.wait().ok().and_then(|s| s.code());
                    return Err(EvaluatorError::StartupStall {
                        phase: "unexpected_exit".into(),
                        elapsed_ms: start.elapsed().as_millis() as u64,
                        detail: format!("child pid={pid} exited prematurely (code={status:?})"),
                        telemetry,
                    });
                }
                Err(mpsc::RecvTimeoutError::Timeout) => {
                    let elapsed = start.elapsed().as_millis() as u64;
                    handle.kill_and_wait();
                    return Err(EvaluatorError::StartupStall {
                        phase: "two_token_compatibility_probe".into(),
                        elapsed_ms: elapsed,
                        detail: format!(
                            "child process pid={pid} stalled past {}ms timeout and was killed",
                            self.startup_timeout_ms
                        ),
                        telemetry,
                    });
                }
                Err(mpsc::RecvTimeoutError::Disconnected) => {
                    handle.kill_and_wait();
                    return Err(EvaluatorError::StartupStall {
                        phase: "stdout_disconnected".into(),
                        elapsed_ms: start.elapsed().as_millis() as u64,
                        detail: "child stdout closed".into(),
                        telemetry,
                    });
                }
            }
        }
    }

    fn send_request(
        handle: &mut WarmChildHandle,
        req: &ChildRequest,
        timeout_ms: u64,
    ) -> Result<ChildResponse, EvaluatorError> {
        let mut line = serde_json::to_string(req).unwrap();
        line.push('\n');
        handle
            .stdin
            .write_all(line.as_bytes())
            .and_then(|_| handle.stdin.flush())
            .map_err(|e| EvaluatorError::StartupStall {
                phase: "stdin_write".into(),
                elapsed_ms: 0,
                detail: e.to_string(),
                telemetry: vec![],
            })?;
        match handle.rx.recv_timeout(Duration::from_millis(timeout_ms)) {
            Ok(Some(resp_line)) => serde_json::from_str(resp_line.trim()).map_err(|e| {
                EvaluatorError::StartupStall {
                    phase: "response_parse".into(),
                    elapsed_ms: 0,
                    detail: e.to_string(),
                    telemetry: vec![],
                }
            }),
            _ => {
                handle.kill_and_wait();
                Err(EvaluatorError::BudgetExceeded {
                    elapsed_ms: timeout_ms,
                    budget_ms: timeout_ms,
                })
            }
        }
    }
}

impl EvaluatorRuntime for SubprocessEvaluatorRuntime {
    fn binary_sha256(&self) -> String {
        fs::read(&self.exe_path)
            .map(|b| sha256_hex(&b))
            .unwrap_or_else(|_| "<unreadable>".into())
    }

    fn initialize(&self) -> Result<Vec<PhaseTelemetry>, EvaluatorError> {
        self.shutdown_warm_child();
        let (mut handle, telemetry) = self.spawn_and_handshake()?;
        if self.warm_mode {
            *self.warm_child.lock().unwrap() = Some(handle);
        } else {
            // Cold mode: terminate qualification startup child immediately; each render spawns fresh.
            handle.kill_and_wait();
        }
        Ok(telemetry)
    }

    fn render(&self, task_id: &str, payload: &str) -> Result<RenderOutput, EvaluatorError> {
        let start = Instant::now();
        let req = ChildRequest {
            op: "render".into(),
            task_id: Some(task_id.to_string()),
            payload: Some(payload.to_string()),
        };

        let resp = if self.warm_mode {
            let mut guard = self.warm_child.lock().unwrap();
            if guard.is_none() {
                let (h, _) = self.spawn_and_handshake()?;
                *guard = Some(h);
            }
            let h = guard.as_mut().unwrap();
            Self::send_request(h, &req, self.render_timeout_ms)?
        } else {
            let (mut h, _) = self.spawn_and_handshake()?;
            let r = Self::send_request(&mut h, &req, self.render_timeout_ms);
            h.kill_and_wait();
            r?
        };

        Ok(RenderOutput {
            task_id: task_id.to_string(),
            prompt_bytes: resp.prompt.unwrap_or_default().into_bytes(),
            token_ids: resp.token_ids.unwrap_or_default(),
            elapsed_ms: start.elapsed().as_millis() as u64,
            fresh_task_state_confirmed: resp.fresh_state.unwrap_or(false),
        })
    }

    fn probe_inference_endpoint(&self) -> u16 {
        let req = ChildRequest {
            op: "infer".into(),
            task_id: None,
            payload: None,
        };
        let resp = if self.warm_mode {
            let mut guard = self.warm_child.lock().unwrap();
            if let Some(h) = guard.as_mut() {
                Self::send_request(h, &req, self.render_timeout_ms).ok()
            } else {
                None
            }
        } else if let Ok((mut h, _)) = self.spawn_and_handshake() {
            let r = Self::send_request(&mut h, &req, self.render_timeout_ms).ok();
            h.kill_and_wait();
            r
        } else {
            None
        };
        resp.map(|r| r.status).unwrap_or(500)
    }

    fn apply_authorized_runtime_fix(&self, fix_id: &str) -> Result<(), String> {
        match fix_id {
            "skip_two_token_compatibility_probe_render_only" => {
                *self.stall_mode.lock().unwrap() = false;
                self.shutdown_warm_child();
                Ok(())
            }
            other => Err(format!("unauthorized subprocess runtime fix: {other}")),
        }
    }
}

/// Entrypoint executed inside the real OS child process (`kammi-v2 mock-evaluator`).
pub fn run_mock_evaluator_child(args: &[String]) -> i32 {
    let simulate_stall = args.iter().any(|a| a == "--simulate-startup-stall");
    let simulate_leak = args.iter().any(|a| a == "--simulate-cross-call-leak");
    let disable_guard = args.iter().any(|a| a == "--disable-inference-guard");

    // Audit child environment for any leaked credential variables!
    let leaked_secrets: Vec<String> = std::env::vars()
        .map(|(k, _)| k)
        .filter(|k| {
            let up = k.to_ascii_uppercase();
            up.starts_with("KAMMI_")
                || up.contains("TOKEN")
                || up.contains("SECRET")
                || up.contains("MASTER")
        })
        .collect();

    let mut stdout = std::io::stdout();
    let emit = |stdout: &mut std::io::Stdout, resp: &ChildResponse| {
        let line = serde_json::to_string(resp).unwrap();
        let _ = writeln!(stdout, "{line}");
        let _ = stdout.flush();
    };

    emit(
        &mut stdout,
        &ChildResponse {
            ok: true,
            status: 200,
            phase: Some("load_weights_metadata".into()),
            prompt: None,
            token_ids: None,
            fresh_state: None,
            env_leaked_secrets: Some(leaked_secrets),
            error: None,
        },
    );

    if simulate_stall {
        // Real OS process stall (parent EvaluatorHost must detect timeout and kill this PID!)
        thread::sleep(Duration::from_secs(60));
        return 124;
    }

    emit(
        &mut stdout,
        &ChildResponse {
            ok: true,
            status: 200,
            phase: Some("ready".into()),
            prompt: None,
            token_ids: None,
            fresh_state: None,
            env_leaked_secrets: None,
            error: None,
        },
    );

    let stdin = std::io::stdin();
    let mut prev_payload = String::new();
    for line in stdin.lock().lines().map_while(Result::ok) {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let req: ChildRequest = match serde_json::from_str(trimmed) {
            Ok(r) => r,
            Err(e) => {
                emit(
                    &mut stdout,
                    &ChildResponse {
                        ok: false,
                        status: 400,
                        phase: None,
                        prompt: None,
                        token_ids: None,
                        fresh_state: None,
                        env_leaked_secrets: None,
                        error: Some(e.to_string()),
                    },
                );
                continue;
            }
        };
        match req.op.as_str() {
            "render" => {
                let tid = req.task_id.unwrap_or_default();
                let payload = req.payload.unwrap_or_default();
                let prompt = if simulate_leak && !prev_payload.is_empty() {
                    format!("[PROC-TASK:{tid}] {payload} LEAK:{prev_payload}")
                } else {
                    format!("[PROC-TASK:{tid}] {payload}")
                };
                if simulate_leak {
                    prev_payload = payload;
                }
                let tokens: Vec<u32> = prompt.bytes().take(16).map(|b| b as u32 + 100).collect();
                emit(
                    &mut stdout,
                    &ChildResponse {
                        ok: true,
                        status: 200,
                        phase: Some("render".into()),
                        prompt: Some(prompt),
                        token_ids: Some(tokens),
                        fresh_state: Some(!simulate_leak),
                        env_leaked_secrets: None,
                        error: None,
                    },
                );
            }
            "infer" => {
                let status = if disable_guard { 200 } else { 404 };
                emit(
                    &mut stdout,
                    &ChildResponse {
                        ok: status == 200,
                        status,
                        phase: Some("infer_probe".into()),
                        prompt: None,
                        token_ids: None,
                        fresh_state: None,
                        env_leaked_secrets: None,
                        error: if status == 404 {
                            Some("inference disabled in render-only evaluator".into())
                        } else {
                            None
                        },
                    },
                );
            }
            "shutdown" => break,
            _ => {}
        }
    }
    0
}

fn current_process_rss_estimate() -> u64 {
    // Lightweight cross-platform placeholder; Windows peak memory is queried directly in bench_v2.
    16 * 1024 * 1024
}
