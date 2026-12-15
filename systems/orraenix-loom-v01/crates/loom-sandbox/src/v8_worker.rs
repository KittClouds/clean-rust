use crate::job_object::{spawn_confined_process, ConfinedProcess, JobCancelHandle, RunCancellation};
use crate::{HostBridge, SandboxBudget, SandboxError, SandboxExecutionResult};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::fs::File;
use std::io::{BufRead, BufReader, Read, Write};
use std::path::PathBuf;
use std::sync::atomic::AtomicBool;
use std::sync::{mpsc, Arc};
use std::time::{Duration, Instant};

pub const DEFAULT_NODE_PATH: &str = r"C:\Program Files\nodejs\node.exe";

pub fn default_worker_script() -> PathBuf {
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            let sibling = dir.join("js").join("loom_v8_worker.mjs");
            if sibling.is_file() {
                let canon = std::fs::canonicalize(&sibling).unwrap_or(sibling);
                let s = canon.to_string_lossy();
                if let Some(stripped) = s.strip_prefix(r"\\?\") {
                    return PathBuf::from(stripped);
                }
                return canon;
            }
        }
    }
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("js")
        .join("loom_v8_worker.mjs")
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum IsolationMode {
    /// Default for all untrusted / generated programs: brand-new restricted-token OS process + Win32 Job Object destroyed at exit.
    FreshProcessPerRun,
    /// Optional explicit mode for trusted/pre-vetted benchmark runs reusing a warm confined Node process.
    TrustedWarmPool,
}

pub struct V8IsolatedWorker {
    node_path: PathBuf,
    worker_script: PathBuf,
    isolation_mode: IsolationMode,
    proc: Option<ConfinedProcess>,
    stdin: Option<File>,
    stderr: Option<File>,
    rx: Option<mpsc::Receiver<Option<String>>>,
    next_run_seq: u64,
    memory_limit_mb: usize,
}

impl V8IsolatedWorker {
    pub fn new(node_path: PathBuf, worker_script: PathBuf, memory_limit_mb: usize) -> Self {
        Self::with_mode(node_path, worker_script, memory_limit_mb, IsolationMode::FreshProcessPerRun)
    }

    pub fn with_mode(
        node_path: PathBuf,
        worker_script: PathBuf,
        memory_limit_mb: usize,
        isolation_mode: IsolationMode,
    ) -> Self {
        Self {
            node_path,
            worker_script,
            isolation_mode,
            proc: None,
            stdin: None,
            stderr: None,
            rx: None,
            next_run_seq: 1,
            memory_limit_mb: memory_limit_mb.clamp(16, 128),
        }
    }

    pub fn isolation_mode(&self) -> IsolationMode {
        self.isolation_mode
    }

    fn spawn_if_needed(&mut self, wall_ms: u64, cancel: &RunCancellation) -> Result<bool, SandboxError> {
        if cancel.is_cancelled() {
            return Err(SandboxError::Cancelled);
        }
        if self.isolation_mode == IsolationMode::FreshProcessPerRun {
            self.kill_and_clear();
        } else if let Some(p) = self.proc.as_ref() {
            if p.try_wait_code().is_none() {
                let hook = JobCancelHandle::from_guard(&p.job);
                if !cancel.install_v8_job(hook) {
                    return Err(SandboxError::Cancelled);
                }
                return Ok(false);
            }
            self.kill_and_clear();
        }

        let os_limit_bytes = (self.memory_limit_mb + 64) * 1024 * 1024;
        let cpu_limit_ms = wall_ms.saturating_add(1500);
        let args = vec![
            "--permission".to_string(),
            "--disallow-code-generation-from-strings".to_string(),
            format!("--max-old-space-size={}", self.memory_limit_mb),
            self.worker_script.to_string_lossy().into_owned(),
        ];

        let mut confined = spawn_confined_process(
            &self.node_path,
            &args,
            os_limit_bytes,
            cpu_limit_ms,
        )
        .map_err(|e| SandboxError::WorkerSpawn(format!("spawn_confined_process failed: {e}")))?;

        let job_hook = JobCancelHandle::from_guard(&confined.job);
        if !cancel.install_v8_job(job_hook) {
            confined.kill_and_wait();
            return Err(SandboxError::Cancelled);
        }

        let stdin = confined
            .stdin
            .take()
            .ok_or_else(|| SandboxError::WorkerSpawn("missing worker stdin".into()))?;
        let stdout = confined
            .stdout
            .take()
            .ok_or_else(|| SandboxError::WorkerSpawn("missing worker stdout".into()))?;
        let stderr = confined.stderr.take();

        let (tx, rx) = mpsc::channel::<Option<String>>();
        std::thread::spawn(move || {
            let reader = BufReader::new(stdout);
            for line in reader.lines() {
                match line {
                    Ok(l) => {
                        if tx.send(Some(l)).is_err() {
                            break;
                        }
                    }
                    Err(_) => break,
                }
            }
            let _ = tx.send(None);
        });

        self.proc = Some(confined);
        self.stdin = Some(stdin);
        self.stderr = stderr;
        self.rx = Some(rx);
        Ok(true)
    }

    pub fn kill_and_clear(&mut self) {
        if let Some(mut p) = self.proc.take() {
            p.kill_and_wait();
        }
        self.stdin = None;
        self.stderr = None;
        self.rx = None;
    }

    pub fn execute_js(
        &mut self,
        code: &str,
        inputs: Value,
        authorized_tools: &[String],
        budget: &SandboxBudget,
        bridge: &mut dyn HostBridge,
        cancel_flag: &Arc<AtomicBool>,
    ) -> Result<SandboxExecutionResult, SandboxError> {
        let cancel = RunCancellation::from_atomic(self.next_run_seq, cancel_flag.clone());
        let deadline = Instant::now() + Duration::from_millis(budget.wall_ms.max(50));
        self.execute_js_with_cancel(code, inputs, authorized_tools, budget, bridge, &cancel, deadline)
    }

    pub fn execute_js_with_cancel(
        &mut self,
        code: &str,
        inputs: Value,
        authorized_tools: &[String],
        budget: &SandboxBudget,
        bridge: &mut dyn HostBridge,
        cancel: &RunCancellation,
        deadline: Instant,
    ) -> Result<SandboxExecutionResult, SandboxError> {
        if cancel.is_cancelled() {
            return Err(SandboxError::Cancelled);
        }
        if Instant::now() >= deadline {
            return Err(SandboxError::WallTimeExceeded);
        }
        let remaining_ms = deadline.saturating_duration_since(Instant::now()).as_millis() as u64;
        let was_fresh = self.spawn_if_needed(remaining_ms.max(50), cancel)?;

        let result = self.run_inner(was_fresh, code, inputs, authorized_tools, budget, bridge, cancel, deadline);

        cancel.clear_v8_job();
        if self.isolation_mode == IsolationMode::FreshProcessPerRun {
            self.kill_and_clear();
        }
        result
    }

    #[allow(clippy::too_many_arguments)]
    fn run_inner(
        &mut self,
        was_fresh: bool,
        code: &str,
        inputs: Value,
        authorized_tools: &[String],
        budget: &SandboxBudget,
        bridge: &mut dyn HostBridge,
        cancel: &RunCancellation,
        deadline: Instant,
    ) -> Result<SandboxExecutionResult, SandboxError> {
        let run_id = format!("run-{}", self.next_run_seq);
        self.next_run_seq += 1;

        let start = Instant::now();
        let remaining_ms = deadline.saturating_duration_since(start).as_millis() as u64;

        let init_msg = json!({
            "type": "run",
            "run_id": run_id,
            "code": code,
            "inputs": inputs,
            "authorized_tools": authorized_tools,
            "budget": {
                "wallMs": remaining_ms.max(50),
                "nativeCalls": budget.native_calls,
                "bytesRead": budget.bytes_read,
                "outputBytes": budget.output_bytes,
            }
        });
        let encoded = serde_json::to_string(&init_msg)
            .map_err(|e| SandboxError::GuestRuntime(e.to_string()))?;
        if let Some(stdin) = self.stdin.as_mut() {
            if stdin
                .write_all(encoded.as_bytes())
                .and_then(|_| stdin.write_all(b"\n"))
                .and_then(|_| stdin.flush())
                .is_err()
            {
                self.kill_and_clear();
                if cancel.is_cancelled() {
                    return Err(SandboxError::Cancelled);
                }
                return Err(SandboxError::WorkerCrashed("failed writing run payload to worker".into()));
            }
        }

        loop {
            if cancel.is_cancelled() {
                self.send_cancel_and_kill(&run_id);
                return Err(SandboxError::Cancelled);
            }
            if Instant::now() >= deadline {
                self.send_cancel_and_kill(&run_id);
                return Err(SandboxError::WallTimeExceeded);
            }

            let rx = self
                .rx
                .as_ref()
                .ok_or_else(|| SandboxError::WorkerCrashed("missing worker rx".into()))?;
            match rx.recv_timeout(Duration::from_millis(15)) {
                Ok(Some(line)) => {
                    if line.trim().is_empty() {
                        continue;
                    }
                    let msg: Value = serde_json::from_str(&line)
                        .map_err(|e| SandboxError::WorkerCrashed(format!("invalid JSON from worker: {e}")))?;
                    match msg.get("type").and_then(Value::as_str) {
                        Some("host_call") => {
                            if cancel.is_cancelled() {
                                self.send_cancel_and_kill(&run_id);
                                return Err(SandboxError::Cancelled);
                            }
                            if Instant::now() >= deadline {
                                self.send_cancel_and_kill(&run_id);
                                return Err(SandboxError::WallTimeExceeded);
                            }
                            let call_id = msg.get("call_id").cloned().unwrap_or(Value::Null);
                            let kind = msg.get("kind").and_then(Value::as_str).unwrap_or_default();
                            let payload = msg.get("payload").cloned().unwrap_or(Value::Null);

                            let host_res = match kind {
                                "tool" => {
                                    let tool = payload.get("tool").and_then(Value::as_str).unwrap_or_default();
                                    let args = payload.get("args").cloned().unwrap_or_else(|| json!({}));
                                    bridge.invoke_tool(tool, args)
                                }
                                "batch_reads" => {
                                    let calls = payload
                                        .get("calls")
                                        .and_then(Value::as_array)
                                        .cloned()
                                        .unwrap_or_default();
                                    bridge.batch_reads(calls)
                                }
                                "handle_op" => bridge.handle_op(payload),
                                "checkpoint" => {
                                    let name = payload.get("name").and_then(Value::as_str).unwrap_or("cp");
                                    let st = payload.get("state").cloned().unwrap_or(Value::Null);
                                    bridge.checkpoint(name, st)
                                }
                                other => Err(SandboxError::HostCallRejected(format!(
                                    "unsupported host call kind: {other}"
                                ))),
                            };

                            if cancel.is_cancelled() || matches!(host_res, Err(SandboxError::Cancelled)) {
                                self.send_cancel_and_kill(&run_id);
                                return Err(SandboxError::Cancelled);
                            }
                            if Instant::now() >= deadline || matches!(host_res, Err(SandboxError::WallTimeExceeded)) {
                                self.send_cancel_and_kill(&run_id);
                                return Err(SandboxError::WallTimeExceeded);
                            }

                            let rem = bridge.remaining_budget_json();
                            let reply = match host_res {
                                Ok(v) => json!({
                                    "type": "host_res",
                                    "call_id": call_id,
                                    "ok": true,
                                    "result": v,
                                    "remaining_budget": rem,
                                }),
                                Err(e) => {
                                    let err_txt = match &e {
                                        SandboxError::HostCallRejected(inner) => inner.clone(),
                                        other => other.to_string(),
                                    };
                                    json!({
                                        "type": "host_res",
                                        "call_id": call_id,
                                        "ok": false,
                                        "error": err_txt,
                                        "remaining_budget": rem,
                                    })
                                }
                            };
                            if self.write_line(&reply).is_err() {
                                self.kill_and_clear();
                                if cancel.is_cancelled() {
                                    return Err(SandboxError::Cancelled);
                                }
                                return Err(SandboxError::WorkerCrashed("pipe closed replying to host_call".into()));
                            }
                        }
                        Some("run_done") => {
                            let ok = msg.get("ok").and_then(Value::as_bool).unwrap_or(false);
                            if ok {
                                return Ok(SandboxExecutionResult {
                                    output: msg.get("result").cloned().unwrap_or(Value::Null),
                                    wall_ms: start.elapsed().as_millis() as u64,
                                    worker_recycled: was_fresh,
                                });
                            } else {
                                let err_msg = msg
                                    .get("error")
                                    .and_then(Value::as_str)
                                    .unwrap_or("Guest execution failed")
                                    .to_string();
                                if err_msg.contains("WallTimeExceeded") {
                                    self.kill_and_clear();
                                    return Err(SandboxError::WallTimeExceeded);
                                }
                                if err_msg.contains("BudgetExceeded") {
                                    return Err(SandboxError::BudgetExceeded(err_msg));
                                }
                                return Err(SandboxError::GuestRuntime(err_msg));
                            }
                        }
                        _ => {}
                    }
                }
                Ok(None) => {
                    if cancel.is_cancelled() {
                        self.kill_and_clear();
                        return Err(SandboxError::Cancelled);
                    }
                    let status = self.proc.as_ref().and_then(|p| p.try_wait_code());
                    let mut stderr_snippet = String::new();
                    if let Some(mut se) = self.stderr.take() {
                        let _ = se.read_to_string(&mut stderr_snippet);
                    }
                    self.kill_and_clear();
                    if stderr_snippet.contains("Allocation failed")
                        || stderr_snippet.contains("heap out of memory")
                        || stderr_snippet.contains("JavaScript heap")
                        || status == Some(0xC0000005)
                        || status == Some(134)
                    {
                        return Err(SandboxError::MemoryExceeded(
                            "V8 worker terminated on 32 MiB heap/OS limit".into(),
                        ));
                    }
                    return Err(SandboxError::WorkerCrashed(format!(
                        "worker exited unexpectedly (code={status:?})"
                    )));
                }
                Err(mpsc::RecvTimeoutError::Timeout) => continue,
                Err(mpsc::RecvTimeoutError::Disconnected) => {
                    self.kill_and_clear();
                    if cancel.is_cancelled() {
                        return Err(SandboxError::Cancelled);
                    }
                    return Err(SandboxError::WorkerCrashed("worker channel disconnected".into()));
                }
            }
        }
    }

    fn write_line(&mut self, value: &Value) -> std::io::Result<()> {
        let s = serde_json::to_string(value)?;
        if let Some(stdin) = self.stdin.as_mut() {
            stdin.write_all(s.as_bytes())?;
            stdin.write_all(b"\n")?;
            stdin.flush()?;
        }
        Ok(())
    }

    fn send_cancel_and_kill(&mut self, run_id: &str) {
        let _ = self.write_line(&json!({ "type": "cancel", "run_id": run_id, "reason": "Cancelled" }));
        self.kill_and_clear();
    }
}

impl Drop for V8IsolatedWorker {
    fn drop(&mut self) {
        self.kill_and_clear();
    }
}
