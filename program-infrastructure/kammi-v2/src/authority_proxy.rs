//! V2.5 Change 1: Out-of-Process Isolated Authority Proxy.
//!
//! Moves all privileged credentials (`KAMMI_TOKEN` custodian bearer, actor credentials),
//! per-grant `allowed_panel_ids` allowlists, and monotonic fencing checks into a separate
//! OS process (`kammi-v2 authority-proxy`, bound to a Windows Job Object).
//!
//! Security properties:
//! - Bootstrap secrets are delivered once over child `stdin` (never on CLI argv or inherited env).
//! - Controller & worker processes hold ONLY `AuthorityProxyClient` with a narrow
//!   `proxy_session_token` — they NEVER hold `KAMMI_TOKEN` and CANNOT bypass the proxy to
//!   invoke privileged V1 custody endpoints directly.
//! - Authority validation (non-master principal, monotonic fence, live grant/policy check,
//!   per-grant panel allowlist) and upstream `kammi-ledgerd` execution happen as a single
//!   protected operation inside the isolated proxy process.

use crate::broker::{
    AuthorityError, IndependentApproval, LibraryGrant, LibraryJournalEvent, LibraryMetrics,
    LibrarySubstrate, ProtectedPanelPayload,
};
use crate::model::{now_ms, sha256_hex};
use crate::real_v1_library::RealV1LibraryAdapter;
use crate::win_job::ProcessJobObject;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

#[cfg(windows)]
use std::os::windows::process::CommandExt;

#[cfg(windows)]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

/// Single grant binding loaded inside the isolated `authority-proxy` OS process.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProxyGrantConfig {
    pub grant_id: String,
    pub actor_id: String,
    pub actor_token: String,
    pub run_id: String,
    pub stage_id: String,
    pub authorization_id: String,
    pub resource_id: String,
    pub allowed_panel_ids: BTreeSet<String>,
    pub expires_ms: i64,
}

/// Bootstrap payload delivered once over `stdin` to the `kammi-v2 authority-proxy` OS process.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AuthorityProxyBootstrap {
    pub upstream_v1_addr: String,
    pub upstream_process: crate::upstream_peer::UpstreamProcessIdentity,
    pub custodian_token: String,
    pub proxy_session_token: String,
    pub lab: String,
    pub grants: Vec<ProxyGrantConfig>,
    pub approvals: Vec<IndependentApproval>,
    pub state_file: PathBuf,
}

#[derive(Debug, Default, Serialize, Deserialize)]
struct PersistedProxyState {
    active_fences: BTreeMap<String, u64>,
    committed_events: BTreeMap<String, LibraryJournalEvent>,
    journal: Vec<LibraryJournalEvent>,
}

struct ProxyServerState {
    upstream: RealV1LibraryAdapter,
    custodian_token: String,
    proxy_session_token: String,
    grants: BTreeMap<String, ProxyGrantConfig>,
    approvals: BTreeMap<String, IndependentApproval>,
    state_file: PathBuf,
    persisted: Mutex<PersistedProxyState>,
    duplicate_reconciled: AtomicU64,
    stale_fence_rejections: AtomicU64,
    unauthorized_rejections: AtomicU64,
    total_requests: AtomicU64,
}

impl ProxyServerState {
    fn save_locked(&self, st: &PersistedProxyState) {
        if let Some(parent) = self.state_file.parent() {
            let _ = std::fs::create_dir_all(parent);
        }
        if let Ok(bytes) = serde_json::to_vec_pretty(st) {
            let _ = std::fs::write(&self.state_file, bytes);
        }
    }

    fn advance_fence(&self, scope: &str, token: u64) -> Result<u64, (u16, &'static str, String)> {
        let mut st = self.persisted.lock().unwrap();
        let active = st.active_fences.get(scope).copied().unwrap_or(0);
        if token < active {
            self.stale_fence_rejections.fetch_add(1, Ordering::Relaxed);
            return Err((
                409,
                "STALE_FENCING_TOKEN",
                format!("stale fence for '{scope}': presented {token} < active {active}"),
            ));
        }
        st.active_fences.insert(scope.to_string(), token);
        self.save_locked(&st);
        Ok(token)
    }
}

/// Parent handle owning the isolated `kammi-v2 authority-proxy` OS process via a Windows Job Object.
pub struct AuthorityProxyProcess {
    addr: SocketAddr,
    proxy_session_token: String,
    pid: u32,
    dacl_hardened: bool,
    applied_sddl: String,
    child: Child,
    job: ProcessJobObject,
}

impl AuthorityProxyProcess {
    pub fn spawn(exe_path: &Path, bootstrap: &AuthorityProxyBootstrap) -> Result<Self, String> {
        let mut cmd = Command::new(exe_path);
        cmd.arg("authority-proxy");
        cmd.env_clear();
        for key in ["SystemRoot", "WINDIR", "SYSTEMDRIVE", "TEMP", "TMP", "PATH"] {
            if let Ok(v) = std::env::var(key) {
                cmd.env(key, v);
            }
        }
        cmd.stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        #[cfg(windows)]
        cmd.creation_flags(CREATE_NO_WINDOW);

        let job = ProcessJobObject::new_kill_on_close().map_err(|e| format!("job object: {e}"))?;
        let mut child = cmd
            .spawn()
            .map_err(|e| format!("spawn authority-proxy: {e}"))?;
        let pid = child.id();
        job.assign_child(&child)
            .map_err(|e| format!("assign job: {e}"))?;

        // Deliver bootstrap secrets ONCE over stdin and close stdin immediately!
        {
            let mut stdin = child.stdin.take().ok_or("missing proxy stdin")?;
            let line = serde_json::to_string(bootstrap).map_err(|e| e.to_string())?;
            stdin
                .write_all(line.as_bytes())
                .and_then(|_| stdin.write_all(b"\n"))
                .and_then(|_| stdin.flush())
                .map_err(|e| format!("write proxy bootstrap: {e}"))?;
        }

        // Read single readiness handshake line from stdout.
        let stdout = child.stdout.take().ok_or("missing proxy stdout")?;
        let mut reader = BufReader::new(stdout);
        let mut ready_line = String::new();
        reader
            .read_line(&mut ready_line)
            .map_err(|e| format!("read proxy handshake: {e}"))?;
        let val: Value = serde_json::from_str(ready_line.trim())
            .map_err(|e| format!("invalid proxy handshake '{ready_line}': {e}"))?;
        if val["ready"].as_bool() != Some(true) {
            return Err(format!("authority-proxy failed startup: {val}"));
        }
        let addr: SocketAddr = val["addr"]
            .as_str()
            .ok_or("missing proxy addr")?
            .parse()
            .map_err(|e| format!("invalid proxy addr: {e}"))?;
        let dacl_hardened = val["process_dacl_hardened"].as_bool().unwrap_or(false);
        let applied_sddl = val["process_dacl_sddl"].as_str().unwrap_or("").to_string();

        Ok(Self {
            addr,
            proxy_session_token: bootstrap.proxy_session_token.clone(),
            pid,
            dacl_hardened,
            applied_sddl,
            child,
            job,
        })
    }

    pub fn addr(&self) -> SocketAddr {
        self.addr
    }

    pub fn pid(&self) -> u32 {
        self.pid
    }

    pub fn dacl_hardened(&self) -> bool {
        self.dacl_hardened
    }

    pub fn applied_sddl(&self) -> &str {
        &self.applied_sddl
    }

    /// Return a narrow `AuthorityProxyClient` carrying ONLY `proxy_session_token`
    /// (zero custodian credentials, zero actor credentials).
    pub fn client(&self) -> AuthorityProxyClient {
        AuthorityProxyClient::new(self.addr, self.proxy_session_token.clone())
    }

    /// Return a client with an arbitrary token (used in security tests to prove master-token
    /// and invalid-token rejection at the proxy boundary).
    pub fn client_with_token(&self, token: impl Into<String>) -> AuthorityProxyClient {
        AuthorityProxyClient::new(self.addr, token)
    }

    pub fn stop(&mut self) {
        self.job.terminate_tree(1);
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

impl Drop for AuthorityProxyProcess {
    fn drop(&mut self) {
        self.stop();
    }
}

/// Narrow client used by `ExecutionController` and workers to talk to the isolated
/// `kammi-v2 authority-proxy` OS process. Holds ZERO privileged V1 credentials.
pub struct AuthorityProxyClient {
    addr: SocketAddr,
    proxy_token: String,
    total_requests: AtomicU64,
    latencies_us: Mutex<Vec<u64>>,
}

impl AuthorityProxyClient {
    pub fn new(addr: SocketAddr, proxy_token: impl Into<String>) -> Self {
        Self {
            addr,
            proxy_token: proxy_token.into(),
            total_requests: AtomicU64::new(0),
            latencies_us: Mutex::new(Vec::new()),
        }
    }

    pub fn proxy_stats(&self) -> (u64, u64, u64) {
        let mut lats = self.latencies_us.lock().unwrap().clone();
        lats.sort_unstable();
        let pct = |p: f64| -> u64 {
            if lats.is_empty() {
                return 0;
            }
            let idx = (((lats.len() - 1) as f64) * p).round() as usize;
            lats[idx.min(lats.len() - 1)]
        };
        (
            self.total_requests.load(Ordering::Relaxed),
            pct(0.50),
            pct(0.99),
        )
    }

    fn call_proxy(
        &self,
        method: &str,
        path: &str,
        body: Option<&Value>,
    ) -> Result<Value, AuthorityError> {
        let start = Instant::now();
        self.total_requests.fetch_add(1, Ordering::Relaxed);

        let mut stream = TcpStream::connect_timeout(&self.addr, Duration::from_millis(3_000))
            .map_err(|e| AuthorityError::RelayUnavailable(format!("proxy connect failed: {e}")))?;
        let _ = stream.set_nodelay(true);
        let _ = stream.set_read_timeout(Some(Duration::from_secs(15)));
        let _ = stream.set_write_timeout(Some(Duration::from_secs(15)));

        let body_bytes = match body {
            Some(v) => serde_json::to_vec(v)
                .map_err(|e| AuthorityError::MalformedResponse(e.to_string()))?,
            None => Vec::new(),
        };
        let req = format!(
            "{method} {path} HTTP/1.1\r\nHost: {}\r\nAuthorization: Bearer {}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
            self.addr,
            self.proxy_token,
            body_bytes.len()
        );
        stream
            .write_all(req.as_bytes())
            .and_then(|_| stream.write_all(&body_bytes))
            .and_then(|_| stream.flush())
            .map_err(|e| AuthorityError::RelayUnavailable(format!("proxy write failed: {e}")))?;

        let mut raw = Vec::new();
        stream
            .read_to_end(&mut raw)
            .map_err(|e| AuthorityError::RelayUnavailable(format!("proxy read failed: {e}")))?;

        self.latencies_us
            .lock()
            .unwrap()
            .push(start.elapsed().as_micros() as u64);

        let header_end = raw
            .windows(4)
            .position(|w| w == b"\r\n\r\n")
            .ok_or_else(|| AuthorityError::MalformedResponse("missing proxy HTTP headers".into()))?;
        let header_str = std::str::from_utf8(&raw[..header_end])
            .map_err(|e| AuthorityError::MalformedResponse(e.to_string()))?;
        let status: u16 = header_str
            .lines()
            .next()
            .and_then(|l| l.split_whitespace().nth(1))
            .and_then(|c| c.parse().ok())
            .ok_or_else(|| AuthorityError::MalformedResponse("invalid proxy HTTP status".into()))?;
        let val: Value = serde_json::from_slice(&raw[header_end + 4..])
            .map_err(|e| AuthorityError::MalformedResponse(format!("invalid proxy JSON: {e}")))?;

        if status == 200 {
            return Ok(val);
        }

        let code = val["error_code"].as_str().unwrap_or("");
        let msg = val["message"].as_str().unwrap_or("proxy error").to_string();
        Err(match (status, code) {
            (503, _) => AuthorityError::RelayUnavailable(msg),
            (403, "MASTER_CREDENTIAL_FORBIDDEN") => AuthorityError::MasterCredentialForbidden,
            (403, "PANEL_NOT_ALLOWED") => AuthorityError::PanelNotAllowed { panel_id: msg },
            (403, "GRANT_INVALID_OR_EXPIRED") => AuthorityError::GrantInvalidOrExpired { grant_id: msg },
            (403, "MISSING_APPROVAL") => AuthorityError::MissingIndependentApproval {
                role: "independent-reviewer".into(),
                detail: msg,
            },
            (409, "STALE_FENCING_TOKEN") => AuthorityError::StaleFencingToken {
                scope: path.to_string(),
                presented: 0,
                active: 0,
            },
            (409, "IDEMPOTENCY_CONFLICT") => AuthorityError::IdempotencyPayloadConflict {
                request_id: path.to_string(),
                existing_sha256: String::new(),
                incoming_sha256: String::new(),
            },
            _ => AuthorityError::GrantInvalidOrExpired {
                grant_id: format!("proxy HTTP {status} ({code}): {msg}"),
            },
        })
    }
}

impl LibrarySubstrate for AuthorityProxyClient {
    fn check_health(&self) -> Result<(), AuthorityError> {
        let _ = self.call_proxy("GET", "/proxy/v1/health", None)?;
        Ok(())
    }

    fn advance_fence(&self, fence_scope: &str, fencing_token: u64) -> Result<u64, AuthorityError> {
        let v = self.call_proxy(
            "POST",
            "/proxy/v1/fences/advance",
            Some(&json!({ "fence_scope": fence_scope, "fencing_token": fencing_token })),
        )?;
        Ok(v["active_fence"].as_u64().unwrap_or(fencing_token))
    }

    fn verify_grant(
        &self,
        grant_id: &str,
        actor_id: &str,
        run_id: &str,
        stage_id: &str,
    ) -> Result<LibraryGrant, AuthorityError> {
        let v = self.call_proxy(
            "POST",
            "/proxy/v1/grants/verify",
            Some(&json!({
                "grant_id": grant_id,
                "actor_id": actor_id,
                "run_id": run_id,
                "stage_id": stage_id
            })),
        )?;
        serde_json::from_value(v).map_err(|e| AuthorityError::MalformedResponse(e.to_string()))
    }

    fn verify_approval(
        &self,
        role: &str,
        required_disposition: &str,
    ) -> Result<IndependentApproval, AuthorityError> {
        let v = self.call_proxy(
            "POST",
            "/proxy/v1/approvals/verify",
            Some(&json!({ "role": role, "required_disposition": required_disposition })),
        )?;
        serde_json::from_value(v).map_err(|e| AuthorityError::MalformedResponse(e.to_string()))
    }

    fn open_protected_panel(
        &self,
        panel_id: &str,
        actor_id: &str,
        fence_scope: &str,
        fencing_token: u64,
        request_id: &str,
    ) -> Result<ProtectedPanelPayload, AuthorityError> {
        let v = self.call_proxy(
            "POST",
            "/proxy/v1/panels/open",
            Some(&json!({
                "panel_id": panel_id,
                "actor_id": actor_id,
                "fence_scope": fence_scope,
                "fencing_token": fencing_token,
                "request_id": request_id
            })),
        )?;
        serde_json::from_value(v).map_err(|e| AuthorityError::MalformedResponse(e.to_string()))
    }

    fn commit_evidence_idempotent(
        &self,
        request_id: &str,
        kind: &str,
        actor: &str,
        fence_scope: &str,
        fencing_token: u64,
        payload_bytes: &[u8],
        parent_seals: &[String],
    ) -> Result<LibraryJournalEvent, AuthorityError> {
        let v = self.call_proxy(
            "POST",
            "/proxy/v1/commits",
            Some(&json!({
                "request_id": request_id,
                "kind": kind,
                "actor": actor,
                "fence_scope": fence_scope,
                "fencing_token": fencing_token,
                "payload_bytes": payload_bytes,
                "parent_seals": parent_seals
            })),
        )?;
        serde_json::from_value(v).map_err(|e| AuthorityError::MalformedResponse(e.to_string()))
    }

    fn lookup_event_by_request_id(
        &self,
        request_id: &str,
    ) -> Result<Option<LibraryJournalEvent>, AuthorityError> {
        let v = self.call_proxy(
            "POST",
            "/proxy/v1/commits/lookup",
            Some(&json!({ "request_id": request_id })),
        )?;
        if v["event"].is_null() {
            return Ok(None);
        }
        serde_json::from_value(v["event"].clone())
            .map(Some)
            .map_err(|e| AuthorityError::MalformedResponse(e.to_string()))
    }

    fn journal_events(&self) -> Vec<LibraryJournalEvent> {
        self.call_proxy("GET", "/proxy/v1/journal", None)
            .ok()
            .and_then(|v| serde_json::from_value(v["events"].clone()).ok())
            .unwrap_or_default()
    }

    fn metrics(&self) -> LibraryMetrics {
        self.call_proxy("GET", "/proxy/v1/metrics", None)
            .ok()
            .and_then(|v| serde_json::from_value(v["metrics"].clone()).ok())
            .unwrap_or_default()
    }
}

/// Entrypoint executed inside the separate OS child process (`kammi-v2 authority-proxy`).
///
/// Security invariants enforced unconditionally on every launch:
/// 1. Process kernel DACL is locked down to `SYSTEM` + own user SID BEFORE reading `stdin` secrets
///    (prevents `OpenProcess(PROCESS_VM_READ)` from other local users regardless of launch method).
/// 2. `upstream_v1_addr` MUST be loopback (`127.0.0.1` / `::1`) and is IMMUTABLE for the entire
///    process lifetime (zero HTTP admin or upstream-redirect routes exist on the worker socket).
/// 3. Raw `stdin` bootstrap buffer is scrubbed immediately after deserialization.
pub fn run_authority_proxy_server() -> i32 {
    let applied_sddl = match crate::win_job::harden_current_process_dacl_owner_and_system_only() {
        Ok(sddl) => sddl,
        Err(e) => {
            eprintln!("authority-proxy: refusing to start without hardened process DACL: {e}");
            return 3;
        }
    };

    let mut line = String::new();
    if std::io::stdin().read_line(&mut line).is_err() {
        eprintln!("authority-proxy: failed to read bootstrap from stdin");
        return 2;
    }
    let boot: AuthorityProxyBootstrap = match serde_json::from_str(line.trim()) {
        Ok(b) => b,
        Err(e) => {
            eprintln!("authority-proxy: invalid bootstrap JSON: {e}");
            return 2;
        }
    };
    // Scrub raw bootstrap JSON buffer from heap memory immediately after parsing.
    unsafe {
        for b in line.as_bytes_mut() {
            std::ptr::write_volatile(b, 0);
        }
    }
    drop(line);

    let upstream_addr: SocketAddr = match boot.upstream_v1_addr.parse() {
        Ok(a) => a,
        Err(e) => {
            eprintln!("authority-proxy: invalid upstream addr: {e}");
            return 2;
        }
    };
    if !upstream_addr.ip().is_loopback() {
        eprintln!(
            "authority-proxy: refusing non-loopback upstream address '{}'",
            upstream_addr
        );
        return 4;
    }
    if boot.custodian_token.is_empty()
        || boot.proxy_session_token.is_empty()
        || boot.custodian_token == boot.proxy_session_token
    {
        eprintln!("authority-proxy: invalid or colliding custodian/session tokens");
        return 4;
    }

    let upstream_peer = match crate::upstream_peer::BoundUpstreamPeer::bind(boot.upstream_process) {
        Ok(peer) => peer,
        Err(_) => {
            eprintln!("authority-proxy: upstream process identity could not be bound");
            return 4;
        }
    };
    let persisted: PersistedProxyState = std::fs::read(&boot.state_file)
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default();

    let mut grants = BTreeMap::new();
    for g in boot.grants {
        grants.insert(g.grant_id.clone(), g);
    }
    let mut approvals = BTreeMap::new();
    for a in boot.approvals {
        approvals.insert(a.role.clone(), a);
    }

    let upstream = RealV1LibraryAdapter::with_bound_upstream(
        upstream_addr, upstream_peer, boot.custodian_token.clone(), boot.lab,
    );
    let state = Arc::new(ProxyServerState {
        upstream,
        custodian_token: boot.custodian_token,
        proxy_session_token: boot.proxy_session_token,
        grants,
        approvals,
        state_file: boot.state_file,
        persisted: Mutex::new(persisted),
        duplicate_reconciled: AtomicU64::new(0),
        stale_fence_rejections: AtomicU64::new(0),
        unauthorized_rejections: AtomicU64::new(0),
        total_requests: AtomicU64::new(0),
    });

    let listener = match TcpListener::bind("127.0.0.1:0") {
        Ok(l) => l,
        Err(e) => {
            eprintln!("authority-proxy: bind failed: {e}");
            return 1;
        }
    };
    let addr = listener.local_addr().unwrap();
    let ready = json!({
        "ready": true,
        "addr": addr.to_string(),
        "pid": std::process::id(),
        "process_dacl_hardened": true,
        "process_dacl_sddl": applied_sddl,
    });
    println!("{}", serde_json::to_string(&ready).unwrap());
    let _ = std::io::stdout().flush();

    for incoming in listener.incoming() {
        let Ok(stream) = incoming else { break };
        let _ = stream.set_nodelay(true);
        let st = Arc::clone(&state);
        thread::spawn(move || handle_proxy_connection(stream, &st));
    }
    0
}

fn handle_proxy_connection(mut stream: TcpStream, state: &ProxyServerState) {
    let _ = stream.set_read_timeout(Some(Duration::from_secs(10)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(10)));

    let mut reader = BufReader::new(match stream.try_clone() {
        Ok(s) => s,
        Err(_) => return,
    });
    let mut req_line = String::new();
    if reader.read_line(&mut req_line).unwrap_or(0) == 0 {
        return;
    }
    let parts: Vec<&str> = req_line.split_whitespace().collect();
    if parts.len() < 2 {
        write_proxy_json(&mut stream, 400, &json!({"error_code": "BAD_REQUEST"}));
        return;
    }
    let (method, path) = (parts[0], parts[1]);

    let mut content_len = 0usize;
    let mut auth_header = String::new();
    loop {
        let mut hline = String::new();
        if reader.read_line(&mut hline).unwrap_or(0) == 0 {
            break;
        }
        let trimmed = hline.trim();
        if trimmed.is_empty() {
            break;
        }
        if let Some((k, v)) = trimmed.split_once(':') {
            if k.eq_ignore_ascii_case("content-length") {
                content_len = v.trim().parse().unwrap_or(0);
            } else if k.eq_ignore_ascii_case("authorization") {
                auth_header = v.trim().to_string();
            }
        }
    }

    let mut body = vec![0u8; content_len];
    if content_len > 0 && reader.read_exact(&mut body).is_err() {
        write_proxy_json(&mut stream, 400, &json!({"error_code": "TRUNCATED_BODY"}));
        return;
    }

    state.total_requests.fetch_add(1, Ordering::Relaxed);

    // Constant-time auth gate inside isolated proxy process: reject master token (403) and
    // bad session tokens (401)!
    let bearer = auth_header.strip_prefix("Bearer ").unwrap_or("");
    if constant_time_eq(bearer.as_bytes(), state.custodian_token.as_bytes()) {
        state.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
        write_proxy_json(
            &mut stream,
            403,
            &json!({
                "error_code": "MASTER_CREDENTIAL_FORBIDDEN",
                "message": "custodian master credential is strictly forbidden at worker proxy boundary"
            }),
        );
        return;
    }
    if !constant_time_eq(bearer.as_bytes(), state.proxy_session_token.as_bytes()) {
        state.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
        write_proxy_json(
            &mut stream,
            401,
            &json!({
                "error_code": "UNAUTHORIZED",
                "message": "invalid or missing proxy session bearer token"
            }),
        );
        return;
    }

    let v: Value = if body.is_empty() {
        Value::Null
    } else {
        match serde_json::from_slice(&body) {
            Ok(parsed) => parsed,
            Err(e) => {
                write_proxy_json(
                    &mut stream,
                    400,
                    &json!({"error_code": "BAD_JSON", "message": e.to_string()}),
                );
                return;
            }
        }
    };

    let (status, mut resp) = dispatch_proxy_route(method, path, &v, state);
    scrub_secrets_in_json(&mut resp, state);
    write_proxy_json(&mut stream, status, &resp);
}

fn constant_time_eq(a: &[u8], b: &[u8]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    a.iter().zip(b).fold(0u8, |acc, (x, y)| acc | (x ^ y)) == 0
}

fn scrub_secrets_in_json(val: &mut Value, state: &ProxyServerState) {
    match val {
        Value::String(s) => {
            if !state.custodian_token.is_empty() && s.contains(&state.custodian_token) {
                *s = s.replace(&state.custodian_token, "<REDACTED>");
            }
            for g in state.grants.values() {
                if !g.actor_token.is_empty() && s.contains(&g.actor_token) {
                    *s = s.replace(&g.actor_token, "<REDACTED>");
                }
            }
        }
        Value::Array(items) => {
            for item in items {
                scrub_secrets_in_json(item, state);
            }
        }
        Value::Object(map) => {
            for (_, v) in map.iter_mut() {
                scrub_secrets_in_json(v, state);
            }
        }
        _ => {}
    }
}

/// Worker data-plane router ONLY — structurally exposes ZERO admin, configuration, or
/// upstream-mutation endpoints! Upstream `kammi-ledgerd` address is immutable for the
/// lifetime of the proxy process.
fn dispatch_proxy_route(
    method: &str,
    path: &str,
    v: &Value,
    state: &ProxyServerState,
) -> (u16, Value) {
    match (method, path) {
        ("GET", "/proxy/v1/health") => match state.upstream.v1_status() {
            Ok(st) => (200, json!({ "status": "ok", "v1_status": st })),
            Err(e) => (
                503,
                json!({ "error_code": "UPSTREAM_UNAVAILABLE", "message": e.to_string() }),
            ),
        },
        ("POST", "/proxy/v1/fences/advance") => {
            let scope = v["fence_scope"].as_str().unwrap_or("");
            let tok = v["fencing_token"].as_u64().unwrap_or(0);
            match state.advance_fence(scope, tok) {
                Ok(active) => (200, json!({ "active_fence": active })),
                Err((s, c, m)) => (s, json!({ "error_code": c, "message": m })),
            }
        }
        ("POST", "/proxy/v1/grants/verify") => {
            let gid = v["grant_id"].as_str().unwrap_or("");
            let actor = v["actor_id"].as_str().unwrap_or("");
            let run = v["run_id"].as_str().unwrap_or("");
            let stage = v["stage_id"].as_str().unwrap_or("");
            let Some(cfg) = state.grants.get(gid) else {
                state.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
                return (
                    403,
                    json!({ "error_code": "GRANT_INVALID_OR_EXPIRED", "message": gid }),
                );
            };
            if cfg.actor_id != actor || cfg.run_id != run || cfg.stage_id != stage || cfg.expires_ms <= now_ms() {
                state.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
                return (
                    403,
                    json!({ "error_code": "GRANT_INVALID_OR_EXPIRED", "message": gid }),
                );
            }
            // Live server-side check against real upstream `kammi-ledgerd` `POST /v1/policy/check`!
            let check_req = format!("px-pchk-{}", uuid::Uuid::new_v4().simple());
            match call_upstream_policy_check(&state.upstream, &cfg.actor_token, actor, run, stage, &check_req) {
                Ok(true) => (
                    200,
                    serde_json::to_value(LibraryGrant {
                        grant_id: cfg.grant_id.clone(),
                        actor_id: cfg.actor_id.clone(),
                        run_id: cfg.run_id.clone(),
                        stage_id: cfg.stage_id.clone(),
                        allowed_panel_ids: cfg.allowed_panel_ids.clone(),
                        expires_ms: cfg.expires_ms,
                        revoked: false,
                    })
                    .unwrap(),
                ),
                Ok(false) => {
                    state.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
                    (
                        403,
                        json!({ "error_code": "GRANT_INVALID_OR_EXPIRED", "message": "upstream V1 policy check denied" }),
                    )
                }
                Err(e) => (
                    503,
                    json!({ "error_code": "UPSTREAM_UNAVAILABLE", "message": e }),
                ),
            }
        }
        ("POST", "/proxy/v1/approvals/verify") => {
            let role = v["role"].as_str().unwrap_or("");
            let req_disp = v["required_disposition"].as_str().unwrap_or("");
            match state.approvals.get(role) {
                Some(app) if app.disposition == req_disp => {
                    (200, serde_json::to_value(app).unwrap())
                }
                _ => {
                    state.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
                    (
                        403,
                        json!({ "error_code": "MISSING_APPROVAL", "message": format!("missing/mismatched approval for {role}") }),
                    )
                }
            }
        }
        ("POST", "/proxy/v1/panels/open") => {
            let panel_id = v["panel_id"].as_str().unwrap_or("");
            let actor = v["actor_id"].as_str().unwrap_or("");
            let scope = v["fence_scope"].as_str().unwrap_or("");
            let fence = v["fencing_token"].as_u64().unwrap_or(0);
            let req_id = v["request_id"].as_str().unwrap_or("");

            if actor.eq_ignore_ascii_case("master") || actor.contains("master.secret") {
                state.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
                return (
                    403,
                    json!({ "error_code": "MASTER_CREDENTIAL_FORBIDDEN", "message": "master actor forbidden" }),
                );
            }
            if let Err((s, c, m)) = state.advance_fence(scope, fence) {
                return (s, json!({ "error_code": c, "message": m }));
            }
            let now = now_ms();
            let Some(cfg) = state.grants.values().find(|g| {
                g.actor_id == actor && g.expires_ms > now && g.allowed_panel_ids.contains(panel_id)
            }) else {
                state.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
                return (
                    403,
                    json!({ "error_code": "PANEL_NOT_ALLOWED", "message": panel_id }),
                );
            };
            // Atomic authority-check + upstream V1 panel open inside proxy process!
            match state.upstream.raw_open_panel_on_v1(
                panel_id,
                &cfg.actor_token,
                actor,
                &cfg.run_id,
                &cfg.stage_id,
                &cfg.authorization_id,
                req_id,
            ) {
                Ok((200, bytes, _)) => {
                    let sha = sha256_hex(&bytes);
                    (
                        200,
                        serde_json::to_value(ProtectedPanelPayload {
                            panel_id: panel_id.to_string(),
                            body: bytes,
                            sha256: sha,
                        })
                        .unwrap(),
                    )
                }
                Ok((401 | 403, body, _)) => {
                    state.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
                    (
                        403,
                        json!({
                            "error_code": "PANEL_NOT_ALLOWED",
                            "message": format!("upstream V1 denied panel {panel_id}: {}", String::from_utf8_lossy(&body))
                        }),
                    )
                }
                Ok((code, body, _)) => (
                    503,
                    json!({
                        "error_code": "UPSTREAM_UNAVAILABLE",
                        "message": format!("upstream V1 HTTP {code}: {}", String::from_utf8_lossy(&body))
                    }),
                ),
                Err(e) => (
                    503,
                    json!({ "error_code": "UPSTREAM_UNAVAILABLE", "message": e.to_string() }),
                ),
            }
        }
        ("POST", "/proxy/v1/commits") => {
            let req_id = v["request_id"].as_str().unwrap_or("");
            let kind = v["kind"].as_str().unwrap_or("");
            let actor = v["actor"].as_str().unwrap_or("");
            let scope = v["fence_scope"].as_str().unwrap_or("");
            let fence = v["fencing_token"].as_u64().unwrap_or(0);
            let payload_bytes: Vec<u8> = v["payload_bytes"]
                .as_array()
                .map(|arr| {
                    arr.iter()
                        .filter_map(|x| x.as_u64().map(|n| n as u8))
                        .collect()
                })
                .unwrap_or_default();
            let parents: Vec<String> = v["parent_seals"]
                .as_array()
                .map(|arr| {
                    arr.iter()
                        .filter_map(|x| x.as_str().map(str::to_string))
                        .collect()
                })
                .unwrap_or_default();

            if let Err((s, c, m)) = state.advance_fence(scope, fence) {
                return (s, json!({ "error_code": c, "message": m }));
            }

            // Forward commit to real upstream `kammi-ledgerd` using proxy-exclusive custodian token!
            match state.upstream.commit_evidence_idempotent(
                req_id,
                kind,
                actor,
                scope,
                fence,
                &payload_bytes,
                &parents,
            ) {
                Ok(ev) => {
                    let mut st = state.persisted.lock().unwrap();
                    if st.committed_events.contains_key(req_id) {
                        state.duplicate_reconciled.fetch_add(1, Ordering::Relaxed);
                    } else {
                        st.committed_events.insert(req_id.to_string(), ev.clone());
                        st.journal.push(ev.clone());
                        state.save_locked(&st);
                    }
                    (200, serde_json::to_value(ev).unwrap())
                }
                Err(AuthorityError::IdempotencyPayloadConflict { .. }) => (
                    409,
                    json!({ "error_code": "IDEMPOTENCY_CONFLICT", "message": req_id }),
                ),
                Err(AuthorityError::StaleFencingToken { .. }) => (
                    409,
                    json!({ "error_code": "STALE_FENCING_TOKEN", "message": scope }),
                ),
                Err(e) => (
                    503,
                    json!({ "error_code": "UPSTREAM_UNAVAILABLE", "message": e.to_string() }),
                ),
            }
        }
        ("POST", "/proxy/v1/commits/lookup") => {
            let req_id = v["request_id"].as_str().unwrap_or("");
            let st = state.persisted.lock().unwrap();
            let ev = st.committed_events.get(req_id).cloned();
            (200, json!({ "event": ev }))
        }
        ("GET", "/proxy/v1/journal") => {
            let st = state.persisted.lock().unwrap();
            (200, json!({ "events": st.journal }))
        }
        ("GET", "/proxy/v1/metrics") => {
            let v1_tel = state.upstream.telemetry_snapshot();
            (
                200,
                json!({
                    "metrics": LibraryMetrics {
                        total_requests: state.total_requests.load(Ordering::Relaxed),
                        duplicate_commits_reconciled: state.duplicate_reconciled.load(Ordering::Relaxed),
                        stale_fence_rejections: state.stale_fence_rejections.load(Ordering::Relaxed),
                        unauthorized_rejections: state.unauthorized_rejections.load(Ordering::Relaxed),
                    },
                    "upstream_v1": v1_tel,
                }),
            )
        }
        _ => (
            404,
            json!({ "error_code": "NOT_FOUND", "message": format!("{method} {path}") }),
        ),
    }
}

fn call_upstream_policy_check(
    upstream: &RealV1LibraryAdapter,
    actor_token: &str,
    actor_id: &str,
    run_id: &str,
    stage_id: &str,
    request_id: &str,
) -> Result<bool, String> {
    upstream.raw_policy_check_on_v1(actor_token, actor_id, run_id, stage_id, request_id)
}

fn write_proxy_json(stream: &mut TcpStream, status: u16, val: &Value) {
    let body = serde_json::to_vec(val).unwrap_or_else(|_| b"{}".to_vec());
    let reason = match status {
        200 => "OK",
        400 => "Bad Request",
        401 => "Unauthorized",
        403 => "Forbidden",
        404 => "Not Found",
        409 => "Conflict",
        503 => "Service Unavailable",
        _ => "Error",
    };
    let resp = format!(
        "HTTP/1.1 {status} {reason}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        body.len()
    );
    let _ = stream.write_all(resp.as_bytes());
    let _ = stream.write_all(&body);
    let _ = stream.flush();
}
