//! Phase C: Real local synthetic Kammi Library HTTP/1.1 server & client adapter.
//!
//! Exercises actual TCP/HTTP/1.1 framing, server-side Bearer actor authentication,
//! monotonic fencing rejection (HTTP 409), grant/approval/panel enforcement (HTTP 403),
//! server-side `request_id` idempotency with payload-conflict rejection (HTTP 409),
//! and injectable HTTP 503 / malformed-body / connection-drop faults.

use crate::broker::{
    AuthorityError, IndependentApproval, LibraryGrant, LibraryJournalEvent, LibraryMetrics,
    LibrarySubstrate, PersistentMockLibrary, ProtectedPanelPayload,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::path::Path;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

#[derive(Default)]
struct ServerFaults {
    http_503_remaining: AtomicU32,
    malformed_remaining: AtomicU32,
    drop_conn_remaining: AtomicU32,
}

/// Real local TCP HTTP/1.1 synthetic Kammi Library server bound to `127.0.0.1:0`.
pub struct LocalHttpLibraryServer {
    addr: SocketAddr,
    backing: Arc<PersistentMockLibrary>,
    expected_actor_token: String,
    forbidden_master_token: String,
    faults: Arc<ServerFaults>,
    shutdown: Arc<AtomicBool>,
    handle: Option<JoinHandle<()>>,
}

impl LocalHttpLibraryServer {
    pub fn start_in_memory(
        expected_actor_token: impl Into<String>,
        forbidden_master_token: impl Into<String>,
    ) -> Result<Self, std::io::Error> {
        let backing = Arc::new(PersistentMockLibrary::in_memory());
        Self::start_with_backing(backing, expected_actor_token, forbidden_master_token)
    }

    pub fn start_with_file(
        backing_path: impl AsRef<Path>,
        expected_actor_token: impl Into<String>,
        forbidden_master_token: impl Into<String>,
    ) -> Result<Self, std::io::Error> {
        let backing = Arc::new(PersistentMockLibrary::open_file(backing_path)?);
        Self::start_with_backing(backing, expected_actor_token, forbidden_master_token)
    }

    pub fn start_with_backing(
        backing: Arc<PersistentMockLibrary>,
        expected_actor_token: impl Into<String>,
        forbidden_master_token: impl Into<String>,
    ) -> Result<Self, std::io::Error> {
        let listener = TcpListener::bind("127.0.0.1:0")?;
        let addr = listener.local_addr()?;
        let expected_actor_token = expected_actor_token.into();
        let forbidden_master_token = forbidden_master_token.into();
        let faults = Arc::new(ServerFaults::default());
        let shutdown = Arc::new(AtomicBool::new(false));

        let b_clone = Arc::clone(&backing);
        let f_clone = Arc::clone(&faults);
        let s_clone = Arc::clone(&shutdown);
        let actor_tok = expected_actor_token.clone();
        let master_tok = forbidden_master_token.clone();

        let handle = thread::spawn(move || {
            while !s_clone.load(Ordering::Relaxed) {
                match listener.accept() {
                    Ok((stream, _)) => {
                        if s_clone.load(Ordering::Relaxed) {
                            break;
                        }
                        let _ = stream.set_nodelay(true);
                        let b = Arc::clone(&b_clone);
                        let f = Arc::clone(&f_clone);
                        let at = actor_tok.clone();
                        let mt = master_tok.clone();
                        thread::spawn(move || {
                            handle_connection(stream, &b, &f, &at, &mt);
                        });
                    }
                    Err(_) => break,
                }
            }
        });

        Ok(Self {
            addr,
            backing,
            expected_actor_token,
            forbidden_master_token,
            faults,
            shutdown,
            handle: Some(handle),
        })
    }

    pub fn addr(&self) -> SocketAddr {
        self.addr
    }

    pub fn backing(&self) -> &Arc<PersistentMockLibrary> {
        &self.backing
    }

    pub fn inject_http_503(&self, count: u32) {
        self.faults.http_503_remaining.store(count, Ordering::SeqCst);
    }

    pub fn inject_malformed_body(&self, count: u32) {
        self.faults.malformed_remaining.store(count, Ordering::SeqCst);
    }

    pub fn inject_connection_drop(&self, count: u32) {
        self.faults.drop_conn_remaining.store(count, Ordering::SeqCst);
    }

    pub fn client(&self) -> HttpLibraryClient {
        HttpLibraryClient::new(self.addr, self.expected_actor_token.clone())
    }

    pub fn client_with_token(&self, token: impl Into<String>) -> HttpLibraryClient {
        HttpLibraryClient::new(self.addr, token)
    }

    pub fn master_token(&self) -> &str {
        &self.forbidden_master_token
    }
}

impl Drop for LocalHttpLibraryServer {
    fn drop(&mut self) {
        self.shutdown.store(true, Ordering::SeqCst);
        // Wake blocking `listener.accept()` cleanly with a single loopback connect.
        let _ = TcpStream::connect_timeout(&self.addr, Duration::from_millis(200));
        if let Some(h) = self.handle.take() {
            let _ = h.join();
        }
    }
}

fn dec_if_nonzero(atom: &AtomicU32) -> bool {
    let mut cur = atom.load(Ordering::SeqCst);
    while cur > 0 {
        match atom.compare_exchange(cur, cur - 1, Ordering::SeqCst, Ordering::SeqCst) {
            Ok(_) => return true,
            Err(next) => cur = next,
        }
    }
    false
}

fn write_http_response(stream: &mut TcpStream, status: u16, reason: &str, body: &[u8]) {
    let header = format!(
        "HTTP/1.1 {status} {reason}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        body.len()
    );
    let _ = stream.write_all(header.as_bytes());
    let _ = stream.write_all(body);
    let _ = stream.flush();
}

fn err_to_http(err: AuthorityError) -> (u16, &'static str, Value) {
    let (status, reason, code) = match &err {
        AuthorityError::RelayUnavailable(_) => (503, "Service Unavailable", "RELAY_UNAVAILABLE"),
        AuthorityError::MasterCredentialForbidden => (403, "Forbidden", "MASTER_CREDENTIAL_FORBIDDEN"),
        AuthorityError::PanelNotAllowed { .. } => (403, "Forbidden", "PANEL_NOT_ALLOWED"),
        AuthorityError::GrantInvalidOrExpired { .. } => (403, "Forbidden", "GRANT_INVALID_OR_EXPIRED"),
        AuthorityError::MissingIndependentApproval { .. } => (403, "Forbidden", "MISSING_APPROVAL"),
        AuthorityError::StaleFencingToken { .. } => (409, "Conflict", "STALE_FENCING_TOKEN"),
        AuthorityError::IdempotencyPayloadConflict { .. } => (409, "Conflict", "IDEMPOTENCY_CONFLICT"),
        AuthorityError::PanelNotFound(_) => (404, "Not Found", "PANEL_NOT_FOUND"),
        AuthorityError::StorageFailure(_) => (507, "Insufficient Storage", "STORAGE_FAILURE"),
        _ => (403, "Forbidden", "AUTHORITY_DENIED"),
    };
    (status, reason, json!({ "error_code": code, "message": err.to_string(), "detail": format!("{err:?}") }))
}

fn handle_connection(
    mut stream: TcpStream,
    backing: &PersistentMockLibrary,
    faults: &ServerFaults,
    expected_actor_token: &str,
    forbidden_master_token: &str,
) {
    let _ = stream.set_nonblocking(false);
    let _ = stream.set_read_timeout(Some(Duration::from_secs(5)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(5)));

    if dec_if_nonzero(&faults.drop_conn_remaining) {
        return; // Abrupt TCP close without response!
    }

    let mut reader = BufReader::new(match stream.try_clone() {
        Ok(s) => s,
        Err(_) => return,
    });

    let mut request_line = String::new();
    if reader.read_line(&mut request_line).unwrap_or(0) == 0 {
        return;
    }
    let parts: Vec<&str> = request_line.split_whitespace().collect();
    if parts.len() < 2 {
        write_http_response(&mut stream, 400, "Bad Request", br#"{"error_code":"BAD_REQUEST"}"#);
        return;
    }
    let method = parts[0];
    let path = parts[1];

    let mut content_len: usize = 0;
    let mut auth_header = String::new();
    loop {
        let mut line = String::new();
        if reader.read_line(&mut line).unwrap_or(0) == 0 {
            break;
        }
        let trimmed = line.trim();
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

    let mut body_bytes = vec![0u8; content_len.min(8 * 1024 * 1024)];
    if content_len > 0 && reader.read_exact(&mut body_bytes).is_err() {
        write_http_response(&mut stream, 400, "Bad Request", br#"{"error_code":"TRUNCATED_BODY"}"#);
        return;
    }

    if dec_if_nonzero(&faults.http_503_remaining) {
        write_http_response(
            &mut stream,
            503,
            "Service Unavailable",
            br#"{"error_code":"RELAY_UNAVAILABLE","message":"injected HTTP 503 outage"}"#,
        );
        return;
    }
    if dec_if_nonzero(&faults.malformed_remaining) {
        write_http_response(&mut stream, 200, "OK", b"<<<NOT_VALID_JSON>>>");
        return;
    }

    // Enforce Bearer actor auth on ALL endpoints; reject master token on worker endpoints!
    let bearer = auth_header.strip_prefix("Bearer ").unwrap_or("");
    if bearer == forbidden_master_token && !forbidden_master_token.is_empty() {
        let (st, rs, val) = err_to_http(AuthorityError::MasterCredentialForbidden);
        write_http_response(&mut stream, st, rs, &serde_json::to_vec(&val).unwrap());
        return;
    }
    if bearer != expected_actor_token {
        write_http_response(
            &mut stream,
            401,
            "Unauthorized",
            br#"{"error_code":"UNAUTHORIZED","message":"invalid or missing actor bearer token"}"#,
        );
        return;
    }

    let body: Value = if body_bytes.is_empty() {
        Value::Null
    } else {
        match serde_json::from_slice(&body_bytes) {
            Ok(v) => v,
            Err(_) => {
                write_http_response(&mut stream, 400, "Bad Request", br#"{"error_code":"INVALID_JSON"}"#);
                return;
            }
        }
    };

    let response: Result<Value, AuthorityError> = match (method, path) {
        ("GET", "/v1/health") => backing.check_health().map(|()| json!({ "status": "HEALTHY" })),
        ("GET", "/v1/journal") => Ok(json!({ "events": backing.journal_events() })),
        ("POST", "/v1/fences/advance") => {
            let scope = body["fence_scope"].as_str().unwrap_or("");
            let token = body["fencing_token"].as_u64().unwrap_or(0);
            backing
                .advance_fence(scope, token)
                .map(|active| json!({ "active_fence": active }))
        }
        ("POST", "/v1/grants/verify") => backing
            .verify_grant(
                body["grant_id"].as_str().unwrap_or(""),
                body["actor_id"].as_str().unwrap_or(""),
                body["run_id"].as_str().unwrap_or(""),
                body["stage_id"].as_str().unwrap_or(""),
            )
            .map(|g| serde_json::to_value(g).unwrap()),
        ("POST", "/v1/approvals/verify") => backing
            .verify_approval(
                body["role"].as_str().unwrap_or(""),
                body["required_disposition"].as_str().unwrap_or(""),
            )
            .map(|a| serde_json::to_value(a).unwrap()),
        ("POST", "/v1/panels/open") => backing
            .open_protected_panel(
                body["panel_id"].as_str().unwrap_or(""),
                body["actor_id"].as_str().unwrap_or(""),
                body["fence_scope"].as_str().unwrap_or(""),
                body["fencing_token"].as_u64().unwrap_or(0),
                body["request_id"].as_str().unwrap_or(""),
            )
            .map(|p| serde_json::to_value(p).unwrap()),
        ("POST", "/v1/commits") => {
            let payload_vec: Vec<u8> = serde_json::from_value(body["payload_bytes"].clone()).unwrap_or_default();
            let parents: Vec<String> = serde_json::from_value(body["parent_seals"].clone()).unwrap_or_default();
            backing
                .commit_evidence_idempotent(
                    body["request_id"].as_str().unwrap_or(""),
                    body["kind"].as_str().unwrap_or(""),
                    body["actor"].as_str().unwrap_or(""),
                    body["fence_scope"].as_str().unwrap_or(""),
                    body["fencing_token"].as_u64().unwrap_or(0),
                    &payload_vec,
                    &parents,
                )
                .map(|e| serde_json::to_value(e).unwrap())
        }
        ("POST", "/v1/commits/lookup") => backing
            .lookup_event_by_request_id(body["request_id"].as_str().unwrap_or(""))
            .map(|opt| json!({ "event": opt })),
        _ => {
            write_http_response(&mut stream, 404, "Not Found", br#"{"error_code":"NOT_FOUND"}"#);
            return;
        }
    };

    match response {
        Ok(val) => {
            let bytes = serde_json::to_vec(&val).unwrap();
            write_http_response(&mut stream, 200, "OK", &bytes);
        }
        Err(err) => {
            let (st, rs, val) = err_to_http(err);
            let bytes = serde_json::to_vec(&val).unwrap();
            write_http_response(&mut stream, st, rs, &bytes);
        }
    }
}

/// Real TCP HTTP/1.1 client implementing `LibrarySubstrate` with latency & retry metrics.
pub struct HttpLibraryClient {
    addr: SocketAddr,
    actor_token: String,
    latencies_us: Mutex<Vec<u64>>,
    total_requests: AtomicU64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HttpClientLatencyStats {
    pub requests: u64,
    pub p50_us: u64,
    pub p95_us: u64,
    pub p99_us: u64,
}

impl HttpLibraryClient {
    pub fn new(addr: SocketAddr, actor_token: impl Into<String>) -> Self {
        Self {
            addr,
            actor_token: actor_token.into(),
            latencies_us: Mutex::new(Vec::new()),
            total_requests: AtomicU64::new(0),
        }
    }

    pub fn latency_stats(&self) -> HttpClientLatencyStats {
        let mut lats = self.latencies_us.lock().unwrap().clone();
        lats.sort_unstable();
        let pct = |p: f64| -> u64 {
            if lats.is_empty() {
                return 0;
            }
            let idx = (((lats.len() - 1) as f64) * p).round() as usize;
            lats[idx.min(lats.len() - 1)]
        };
        HttpClientLatencyStats {
            requests: self.total_requests.load(Ordering::Relaxed),
            p50_us: pct(0.50),
            p95_us: pct(0.95),
            p99_us: pct(0.99),
        }
    }

    fn call_json(&self, method: &str, path: &str, body: Option<&Value>) -> Result<Value, AuthorityError> {
        let start = Instant::now();
        self.total_requests.fetch_add(1, Ordering::Relaxed);

        let mut stream = TcpStream::connect_timeout(&self.addr, Duration::from_millis(2000))
            .map_err(|e| AuthorityError::RelayUnavailable(format!("connect failed: {e}")))?;
        let _ = stream.set_nodelay(true);
        let _ = stream.set_read_timeout(Some(Duration::from_millis(5000)));
        let _ = stream.set_write_timeout(Some(Duration::from_millis(5000)));

        let body_bytes = match body {
            Some(v) => serde_json::to_vec(v)
                .map_err(|e| AuthorityError::MalformedResponse(e.to_string()))?,
            None => Vec::new(),
        };
        let req = format!(
            "{method} {path} HTTP/1.1\r\nHost: {}\r\nAuthorization: Bearer {}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
            self.addr,
            self.actor_token,
            body_bytes.len()
        );
        stream
            .write_all(req.as_bytes())
            .and_then(|_| stream.write_all(&body_bytes))
            .and_then(|_| stream.flush())
            .map_err(|e| AuthorityError::RelayUnavailable(format!("write failed: {e}")))?;

        let mut raw = Vec::new();
        stream
            .read_to_end(&mut raw)
            .map_err(|e| AuthorityError::RelayUnavailable(format!("read failed: {e}")))?;

        self.latencies_us
            .lock()
            .unwrap()
            .push(start.elapsed().as_micros() as u64);

        if raw.is_empty() {
            return Err(AuthorityError::RelayUnavailable("empty response (connection dropped)".into()));
        }
        let header_end = raw
            .windows(4)
            .position(|w| w == b"\r\n\r\n")
            .ok_or_else(|| AuthorityError::MalformedResponse("missing HTTP header terminator".into()))?;
        let header_str = std::str::from_utf8(&raw[..header_end])
            .map_err(|e| AuthorityError::MalformedResponse(e.to_string()))?;
        let status_code: u16 = header_str
            .lines()
            .next()
            .and_then(|l| l.split_whitespace().nth(1))
            .and_then(|c| c.parse().ok())
            .ok_or_else(|| AuthorityError::MalformedResponse("invalid HTTP status line".into()))?;
        let resp_body = &raw[header_end + 4..];
        let val: Value = serde_json::from_slice(resp_body)
            .map_err(|e| AuthorityError::MalformedResponse(format!("invalid JSON body: {e}")))?;

        if status_code == 200 {
            return Ok(val);
        }

        let code = val["error_code"].as_str().unwrap_or("");
        let msg = val["message"].as_str().unwrap_or("http error").to_string();
        Err(match (status_code, code) {
            (503, _) => AuthorityError::RelayUnavailable(msg),
            (507, _) => AuthorityError::StorageFailure(msg),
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
            (404, "PANEL_NOT_FOUND") => AuthorityError::PanelNotFound(msg),
            _ => AuthorityError::GrantInvalidOrExpired { grant_id: format!("HTTP {status_code}: {msg}") },
        })
    }
}

impl LibrarySubstrate for HttpLibraryClient {
    fn check_health(&self) -> Result<(), AuthorityError> {
        let _ = self.call_json("GET", "/v1/health", None)?;
        Ok(())
    }

    fn advance_fence(&self, fence_scope: &str, fencing_token: u64) -> Result<u64, AuthorityError> {
        let v = self.call_json(
            "POST",
            "/v1/fences/advance",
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
        let v = self.call_json(
            "POST",
            "/v1/grants/verify",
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
        let v = self.call_json(
            "POST",
            "/v1/approvals/verify",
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
        let v = self.call_json(
            "POST",
            "/v1/panels/open",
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
        let v = self.call_json(
            "POST",
            "/v1/commits",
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
        let v = self.call_json(
            "POST",
            "/v1/commits/lookup",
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
        self.call_json("GET", "/v1/journal", None)
            .ok()
            .and_then(|v| serde_json::from_value(v["events"].clone()).ok())
            .unwrap_or_default()
    }

    fn metrics(&self) -> LibraryMetrics {
        LibraryMetrics {
            total_requests: self.total_requests.load(Ordering::Relaxed),
            ..LibraryMetrics::default()
        }
    }
}
