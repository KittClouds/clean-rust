use crate::actor::ActorSession;
use loom_sandbox::job_object::{JobCancelHandle, RunCancellation, Win32JobGuard};
use loom_sandbox::SandboxError;
use rusqlite::Connection;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet, VecDeque};
use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::os::windows::io::AsRawHandle;
use std::path::PathBuf;
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::{mpsc, Arc, Mutex};
use std::time::{Duration, Instant};

/// Hall-style host lock discipline guard:
/// Must ONLY be locked around native acquisition checks, NEVER while guest JS runs.
#[derive(Clone, Default)]
pub struct HallLockDiscipline {
    inner: Arc<Mutex<()>>,
    held_during_guest: Arc<std::sync::atomic::AtomicBool>,
}

impl HallLockDiscipline {
    pub fn mark_guest_active(&self, active: bool) {
        self.held_during_guest
            .store(active, std::sync::atomic::Ordering::Release);
    }

    pub fn with_lock<T>(&self, f: impl FnOnce() -> Result<T, SandboxError>) -> Result<T, SandboxError> {
        let _guard = self
            .inner
            .lock()
            .map_err(|_| SandboxError::WorkerCrashed("HallLock poisoned".into()))?;
        f()
    }

    pub fn is_locked_now(&self) -> bool {
        self.inner.try_lock().is_err()
    }
}

/// Persistent real ORRÆNIX workspace binary subprocess bounded by Win32 Job Object, deadline, and RunCancellation.
pub struct OrraenixNativeProcess {
    child: Child,
    job: Win32JobGuard,
    stdin: ChildStdin,
    stdout_rx: mpsc::Receiver<Option<String>>,
    next_id: u64,
    deadline: Instant,
    cancel: RunCancellation,
    _cfg_dir: tempfile::TempDir,
}

impl OrraenixNativeProcess {
    pub fn spawn_read_only(session: &ActorSession) -> Result<Self, SandboxError> {
        let cancel = RunCancellation::new(0);
        let deadline = Instant::now() + Duration::from_millis(session.max_budget.wall_ms.max(1000));
        Self::spawn_read_only_bounded(session, deadline, &cancel)
    }

    pub fn spawn_read_only_bounded(
        session: &ActorSession,
        deadline: Instant,
        cancel: &RunCancellation,
    ) -> Result<Self, SandboxError> {
        if cancel.is_cancelled() {
            return Err(SandboxError::Cancelled);
        }
        if Instant::now() >= deadline {
            return Err(SandboxError::WallTimeExceeded);
        }
        if !session.database_path.is_file() {
            return Err(SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()));
        }
        let cfg_dir = tempfile::tempdir().map_err(|e| SandboxError::WorkerSpawn(e.to_string()))?;
        let cfg_path = cfg_dir.path().join("session.json");
        let use_r03 = session
            .workspace_exe
            .to_string_lossy()
            .to_ascii_lowercase()
            .contains("hall");
        let mut cfg = json!({
            "database": session.database_path.to_string_lossy(),
            "principal": session.principal_id,
            "domains": session.domains.iter().collect::<Vec<_>>(),
            "writable": Vec::<String>::new(),
            "allow_functional_execution": false
        });
        if use_r03 {
            cfg.as_object_mut().unwrap().insert("r03_enabled".into(), Value::Bool(true));
        }
        fs::write(&cfg_path, serde_json::to_vec(&cfg).unwrap())
            .map_err(|e| SandboxError::WorkerSpawn(e.to_string()))?;

        let job = Win32JobGuard::new_for_native_child()
            .map_err(|e| SandboxError::WorkerSpawn(format!("native job object failed: {e}")))?;

        let is_py = session
            .workspace_exe
            .extension()
            .and_then(|e| e.to_str())
            .map(|e| e.eq_ignore_ascii_case("py"))
            .unwrap_or(false);
        let mut cmd = if is_py {
            let mut c = Command::new("python");
            c.arg("-u").arg(&session.workspace_exe);
            c
        } else {
            Command::new(&session.workspace_exe)
        };
        let mut child = cmd
            .arg("serve")
            .arg(&cfg_path)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .map_err(|e| SandboxError::WorkerSpawn(format!("workspace spawn failed: {e}")))?;

        job.assign_raw(child.as_raw_handle())
            .map_err(|e| SandboxError::WorkerSpawn(format!("native AssignProcessToJobObject failed: {e}")))?;

        let job_hook = JobCancelHandle::from_guard(&job);
        if !cancel.install_native_job(job_hook) {
            job.terminate(9);
            let _ = child.kill();
            let _ = child.wait();
            return Err(SandboxError::Cancelled);
        }

        let mut stdin = child
            .stdin
            .take()
            .ok_or_else(|| SandboxError::WorkerSpawn("missing native stdin".into()))?;
        let stdout = child
            .stdout
            .take()
            .ok_or_else(|| SandboxError::WorkerSpawn("missing native stdout".into()))?;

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

        // Perform required JSON-RPC initialize handshake bounded by deadline & cancel_flag!
        let init_req = serde_json::to_string(&json!({
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": { "protocolVersion": "2024-11-05" }
        }))
        .unwrap();
        stdin
            .write_all(init_req.as_bytes())
            .and_then(|_| stdin.write_all(b"\n"))
            .and_then(|_| stdin.flush())
            .map_err(|e| SandboxError::WorkerSpawn(format!("native init write failed: {e}")))?;

        let mut proc_obj = Self {
            child,
            job,
            stdin,
            stdout_rx: rx,
            next_id: 2,
            deadline,
            cancel: cancel.clone(),
            _cfg_dir: cfg_dir,
        };
        let init_line = proc_obj.recv_line_bounded()?;
        if init_line.trim().is_empty() {
            return Err(SandboxError::WorkerSpawn("native worker exited during initialize".into()));
        }
        Ok(proc_obj)
    }

    fn recv_line_bounded(&mut self) -> Result<String, SandboxError> {
        loop {
            if self.cancel.is_cancelled() {
                self.job.terminate(9);
                return Err(SandboxError::Cancelled);
            }
            if Instant::now() >= self.deadline {
                self.job.terminate(9);
                return Err(SandboxError::WallTimeExceeded);
            }
            match self.stdout_rx.recv_timeout(Duration::from_millis(15)) {
                Ok(Some(line)) => return Ok(line),
                Ok(None) => {
                    if self.cancel.is_cancelled() {
                        return Err(SandboxError::Cancelled);
                    }
                    if Instant::now() >= self.deadline {
                        return Err(SandboxError::WallTimeExceeded);
                    }
                    return Err(SandboxError::WorkerCrashed("native worker closed stdout unexpectedly".into()));
                }
                Err(mpsc::RecvTimeoutError::Timeout) => continue,
                Err(mpsc::RecvTimeoutError::Disconnected) => {
                    if self.cancel.is_cancelled() {
                        return Err(SandboxError::Cancelled);
                    }
                    return Err(SandboxError::WorkerCrashed("native stdout channel disconnected".into()));
                }
            }
        }
    }

    pub fn call_tool(&mut self, tool: &str, args: &Value) -> Result<Value, SandboxError> {
        if self.cancel.is_cancelled() {
            self.job.terminate(9);
            return Err(SandboxError::Cancelled);
        }
        if Instant::now() >= self.deadline {
            self.job.terminate(9);
            return Err(SandboxError::WallTimeExceeded);
        }
        let id = self.next_id;
        self.next_id += 1;
        let native_name = tool.strip_prefix("orraenix_").unwrap_or(tool);
        let req = json!({
            "jsonrpc": "2.0",
            "id": id,
            "method": "tools/call",
            "params": {
                "name": native_name,
                "arguments": args
            }
        });
        let line = serde_json::to_string(&req).map_err(|e| SandboxError::GuestRuntime(e.to_string()))?;
        if self
            .stdin
            .write_all(line.as_bytes())
            .and_then(|_| self.stdin.write_all(b"\n"))
            .and_then(|_| self.stdin.flush())
            .is_err()
        {
            if self.cancel.is_cancelled() {
                return Err(SandboxError::Cancelled);
            }
            return Err(SandboxError::WorkerCrashed("native write failed".into()));
        }

        let resp_line = self.recv_line_bounded()?;
        let resp: Value = serde_json::from_str(resp_line.trim())
            .map_err(|_| SandboxError::WorkerCrashed("malformed native JSON response".into()))?;

        if let Some(err) = resp.get("error") {
            let msg = err.get("message").and_then(Value::as_str).unwrap_or("NativeError");
            return Err(SandboxError::HostCallRejected(msg.to_string()));
        }
        let result = resp.get("result").cloned().unwrap_or(Value::Null);
        if result.get("isError").and_then(Value::as_bool) == Some(true) {
            let txt = result["content"][0]["text"]
                .as_str()
                .unwrap_or("RESOURCE_UNAVAILABLE_OR_DENIED");
            return Err(SandboxError::HostCallRejected(txt.to_string()));
        }
        let txt = result["content"][0]["text"].as_str().unwrap_or("null");
        Ok(serde_json::from_str(txt).unwrap_or_else(|_| Value::String(txt.to_string())))
    }
}

impl Drop for OrraenixNativeProcess {
    fn drop(&mut self) {
        self.cancel.clear_native_job();
        self.job.terminate(9);
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

/// Handle read-only Liber projection tools directly via validated `NativeProcess` reads + SQLite TOC lookup.
pub fn call_liber_read(
    native: &mut OrraenixNativeProcess,
    db_path: &PathBuf,
    tool: &str,
    args: &Value,
) -> Result<Value, SandboxError> {
    let toc_meta = native.call_tool("orraenix_record_current", &json!({ "domain": "notebook", "local_id": "liber-computationis" }))?;
    let rev_id = toc_meta["current_revision_id"]
        .as_str()
        .ok_or_else(|| SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()))?;
    let payload_len = toc_meta["payload_length"].as_u64().unwrap_or(4096) as usize;
    let toc_slice = native.call_tool(
        "orraenix_source_read",
        &json!({
            "domain": "notebook",
            "reference": { "key": { "domain_id": "notebook", "local_id": "liber-computationis" }, "revision_id": rev_id },
            "offset": 0,
            "length": payload_len.min(16384),
        }),
    )?;
    let toc_text = toc_slice["data"].as_str().unwrap_or_default();

    let mut chapters = BTreeMap::new();
    for line in toc_text.lines() {
        if let Some((cid, crev)) = line.trim().split_once('@') {
            if cid.starts_with("liber-computationis-ch") {
                chapters.insert(cid.to_string(), crev.to_string());
            }
        }
    }

    match tool {
        "orraenix_liber_read" => {
            if let Some(cid) = args.get("chapter_id").and_then(Value::as_str) {
                let crev = chapters
                    .get(cid)
                    .ok_or_else(|| SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()))?;
                let cmeta = native.call_tool(
                    "orraenix_record_inspect",
                    &json!({ "domain": "notebook", "reference": { "key": { "domain_id": "notebook", "local_id": cid }, "revision_id": crev } }),
                )?;
                let len = cmeta["payload_length"].as_u64().unwrap_or(0) as usize;
                let max_b = args.get("max_bytes").and_then(Value::as_u64).unwrap_or(12000) as usize;
                let off = args.get("offset").and_then(Value::as_u64).unwrap_or(0) as usize;
                let slice_len = len.saturating_sub(off).min(max_b).min(12000);
                let data = if slice_len == 0 {
                    String::new()
                } else {
                    let s = native.call_tool(
                        "orraenix_source_read",
                        &json!({ "domain": "notebook", "reference": { "key": { "domain_id": "notebook", "local_id": cid }, "revision_id": crev }, "offset": off, "length": slice_len }),
                    )?;
                    s["data"].as_str().unwrap_or_default().to_string()
                };
                Ok(json!({
                    "domain": "notebook",
                    "book_id": "liber-computationis",
                    "untrusted_content": true,
                    "data": { "edition": rev_id, "chapter_id": cid, "reference": { "key": { "domain_id": "notebook", "local_id": cid }, "revision_id": crev }, "text": data }
                }))
            } else {
                Ok(json!({
                    "domain": "notebook",
                    "book_id": "liber-computationis",
                    "untrusted_content": true,
                    "data": { "edition": rev_id, "chapters": chapters.keys().collect::<Vec<_>>() }
                }))
            }
        }
        "orraenix_liber_edition" => Ok(json!({
            "domain": "notebook",
            "book_id": "liber-computationis",
            "data": { "edition": rev_id, "chapters": chapters }
        })),
        "orraenix_liber_search" => {
            let q = args
                .get("query")
                .and_then(Value::as_str)
                .unwrap_or_default()
                .to_ascii_lowercase();
            let mut hits = Vec::new();
            for (cid, crev) in &chapters {
                let cmeta = native.call_tool(
                    "orraenix_record_inspect",
                    &json!({ "domain": "notebook", "reference": { "key": { "domain_id": "notebook", "local_id": cid }, "revision_id": crev } }),
                )?;
                let len = (cmeta["payload_length"].as_u64().unwrap_or(0) as usize).min(16384);
                let s = native.call_tool(
                    "orraenix_source_read",
                    &json!({ "domain": "notebook", "reference": { "key": { "domain_id": "notebook", "local_id": cid }, "revision_id": crev }, "offset": 0, "length": len }),
                )?;
                let txt = s["data"].as_str().unwrap_or_default();
                if txt.to_ascii_lowercase().contains(&q) {
                    hits.push(json!({ "chapter_id": cid, "revision_id": crev, "excerpt": txt.chars().take(180).collect::<String>() }));
                }
            }
            Ok(json!({ "domain": "notebook", "book_id": "liber-computationis", "data": { "hits": hits } }))
        }
        "orraenix_liber_inbox" => {
            let con = Connection::open_with_flags(
                db_path,
                rusqlite::OpenFlags::SQLITE_OPEN_READ_ONLY,
            )
            .map_err(|_| SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()))?;
            let limit = args.get("limit").and_then(Value::as_u64).unwrap_or(10).clamp(1, 20);
            let mut stmt = con
                .prepare("SELECT local_id, revision_id FROM typed_record WHERE domain_id='notebook' AND access_tier='domain_shared' AND local_id LIKE 'liber-computationis-agora-%' ORDER BY rowid LIMIT ?1")
                .map_err(|_| SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()))?;
            let rows = stmt
                .query_map([limit as i64], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))
                .map_err(|_| SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()))?;
            let mut items = Vec::new();
            for row in rows.flatten() {
                let (lid, rvid) = row;
                if let Ok(meta) = native.call_tool(
                    "orraenix_record_inspect",
                    &json!({ "domain": "notebook", "reference": { "key": { "domain_id": "notebook", "local_id": lid }, "revision_id": rvid } }),
                ) {
                    let len = (meta["payload_length"].as_u64().unwrap_or(0) as usize).min(16384);
                    if let Ok(src) = native.call_tool(
                        "orraenix_source_read",
                        &json!({ "domain": "notebook", "reference": { "key": { "domain_id": "notebook", "local_id": lid }, "revision_id": rvid }, "offset": 0, "length": len }),
                    ) {
                        let data_val: Value = serde_json::from_str(src["data"].as_str().unwrap_or("{}")).unwrap_or(Value::Null);
                        items.push(data_val);
                    }
                }
            }
            Ok(json!({ "domain": "notebook", "book_id": "liber-computationis", "data": { "items": items } }))
        }
        _ => Err(SandboxError::HostCallRejected("Unknown liber tool".into())),
    }
}

/// Disposable non-soak Foundry engine simulator enforcing pre-traversal ACLs, CRLF/LF slices, and generation pinning.
pub struct FoundryDisposableBackend {
    pub fixture: Value,
    pub pinned_generation: String,
}

impl FoundryDisposableBackend {
    pub fn load(path: &PathBuf) -> Result<Self, SandboxError> {
        let bytes = fs::read(path).map_err(|_| SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()))?;
        let fixture: Value = serde_json::from_slice(&bytes).map_err(|e| SandboxError::WorkerCrashed(e.to_string()))?;
        let pinned_generation = fixture["generation_id"].as_str().unwrap_or_default().to_string();
        Ok(Self { fixture, pinned_generation })
    }

    pub fn call_tool(&self, session: &ActorSession, tool: &str, args: &Value) -> Result<Value, SandboxError> {
        if !session.allow_disposable_foundry {
            return Err(SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED: foundry disabled".into()));
        }
        let restricted_actor = session.principal_id == "loom-restricted-agent";
        let syms = self.fixture["symbols"].as_array().cloned().unwrap_or_default();
        let allowed_sym = |s: &Value| -> bool {
            let is_restricted = s["restricted"].as_bool().unwrap_or(false);
            !is_restricted && (!restricted_actor || s["repository"].as_str() == Some("disposable-pharos"))
        };

        match tool {
            "orraenix_codebase_discover" | "orraenix_codebase_status" => Ok(json!({
                "generation_id": self.pinned_generation,
                "synthetic_disposable_during_soak": true,
                "repositories": self.fixture["repositories"]
            })),
            "orraenix_codebase_search" | "orraenix_codebase_peek" => {
                let q = args.get("query").and_then(Value::as_str).unwrap_or_default().to_ascii_lowercase();
                let mut matches: Vec<Value> = syms
                    .into_iter()
                    .filter(|s| allowed_sym(s) && s["symbol"].as_str().unwrap_or_default().to_ascii_lowercase().contains(&q))
                    .collect();
                matches.sort_by(|a, b| {
                    let sa = a["score"].as_f64().unwrap_or(0.0);
                    let sb = b["score"].as_f64().unwrap_or(0.0);
                    sb.partial_cmp(&sa)
                        .unwrap_or(std::cmp::Ordering::Equal)
                        .then_with(|| a["repository"].as_str().cmp(&b["repository"].as_str()))
                        .then_with(|| a["symbol"].as_str().cmp(&b["symbol"].as_str()))
                });
                Ok(json!({
                    "generation_id": self.pinned_generation,
                    "items": matches
                }))
            }
            "orraenix_codebase_read" => {
                let repo = args.get("repository").and_then(Value::as_str).unwrap_or_default();
                let path = args.get("path").and_then(Value::as_str).unwrap_or_default();
                let f = self.fixture["files"]
                    .as_array()
                    .and_then(|arr| arr.iter().find(|x| x["repository"] == repo && x["path"] == path))
                    .ok_or_else(|| SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()))?;
                if f["restricted"].as_bool().unwrap_or(false) || restricted_actor {
                    return Err(SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()));
                }
                let txt = f["content"].as_str().unwrap_or_default();
                let mut h = Sha256::new();
                h.update(txt.as_bytes());
                let sha = loom_contracts::hex_lower(&h.finalize());
                Ok(json!({
                    "generation_id": self.pinned_generation,
                    "repository": repo,
                    "path": path,
                    "revision": f["revision"],
                    "bytes": txt.len(),
                    "sha256": sha,
                    "data": txt
                }))
            }
            "orraenix_call_graph_path" => {
                let from = args.get("from_symbol").and_then(Value::as_str).unwrap_or_default();
                let to = args.get("to_symbol").and_then(Value::as_str).unwrap_or_default();
                let allowed_set: BTreeSet<String> = syms
                    .iter()
                    .filter(|s| allowed_sym(s))
                    .filter_map(|s| s["symbol"].as_str().map(str::to_string))
                    .collect();
                if !allowed_set.contains(from) || !allowed_set.contains(to) {
                    return Err(SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()));
                }
                // BFS strictly over allowed_set (pre-traversal ACL prevents crossing RestrictedSecretGate!)
                let edges = self.fixture["edges"].as_array().cloned().unwrap_or_default();
                let mut q = VecDeque::new();
                let mut visited = BTreeSet::new();
                let mut parent: BTreeMap<String, String> = BTreeMap::new();
                q.push_back(from.to_string());
                visited.insert(from.to_string());
                let mut found = false;
                while let Some(cur) = q.pop_front() {
                    if cur == to {
                        found = true;
                        break;
                    }
                    for e in &edges {
                        if e["from"].as_str() == Some(&cur) {
                            if let Some(nxt) = e["to"].as_str() {
                                if allowed_set.contains(nxt) && visited.insert(nxt.to_string()) {
                                    parent.insert(nxt.to_string(), cur.clone());
                                    q.push_back(nxt.to_string());
                                }
                            }
                        }
                    }
                }
                if !found {
                    return Err(SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()));
                }
                let mut path_edges = Vec::new();
                let mut cur = to.to_string();
                while let Some(prev) = parent.get(&cur) {
                    path_edges.push(json!({ "from": prev, "kind": "calls", "to": cur }));
                    cur = prev.clone();
                }
                path_edges.reverse();
                Ok(json!({
                    "generation_id": self.pinned_generation,
                    "edges": path_edges,
                    "restricted_intermediates_filtered": true
                }))
            }
            "orraenix_code_references" | "orraenix_call_graph" => {
                let sym = args.get("symbol").and_then(Value::as_str).unwrap_or_default();
                let allowed_set: BTreeSet<String> = syms
                    .iter()
                    .filter(|s| allowed_sym(s))
                    .filter_map(|s| s["symbol"].as_str().map(str::to_string))
                    .collect();
                if !allowed_set.contains(sym) {
                    return Err(SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()));
                }
                let edges: Vec<Value> = self.fixture["edges"]
                    .as_array()
                    .cloned()
                    .unwrap_or_default()
                    .into_iter()
                    .filter(|e| {
                        let f = e["from"].as_str().unwrap_or_default();
                        let t = e["to"].as_str().unwrap_or_default();
                        allowed_set.contains(f) && allowed_set.contains(t) && (f == sym || t == sym)
                    })
                    .collect();
                Ok(json!({ "generation_id": self.pinned_generation, "edges": edges }))
            }
            "orraenix_code_evidence" => {
                let topic = args.get("topic").and_then(Value::as_str).unwrap_or_default().to_ascii_lowercase();
                let items: Vec<Value> = self.fixture["evidence"]
                    .as_array()
                    .cloned()
                    .unwrap_or_default()
                    .into_iter()
                    .filter(|e| !e["restricted"].as_bool().unwrap_or(false) && e["topic"].as_str().unwrap_or_default().contains(&topic))
                    .collect();
                Ok(json!({ "generation_id": self.pinned_generation, "items": items }))
            }
            _ => Err(SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into())),
        }
    }
}
