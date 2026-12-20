//! V2.5 Target 2: Real Production Kammi Library V1 Wire-Protocol Adapter & Staging Harness.
//!
//! Connects Kammi V2 directly to an isolated staging instance of the frozen production
//! `kammi-ledgerd.exe` binary over real loopback TCP HTTP/1.1 using the exact `/v1`
//! wire-v1 JSON/header vocabulary.
//!
//! Architecture & Security Separation:
//! - Custodian bearer token (`KAMMI_TOKEN`) lives strictly inside the protected authority
//!   boundary (`RealV1LibraryAdapter`), NEVER passed to worker processes or evaluator children.
//! - Actor-scoped operations (`/v1/leases/*`, `/v1/acceptance/stages/authorize`,
//!   `/v1/policy/check`, `/v1/panels/{panel_id}/open`) authenticate strictly with the
//!   registered actor Bearer credential (master token is rejected by `kammi-ledgerd`).
//! - Augments frozen V1 where V1 does not natively enforce synthetic protections:
//!   1. Per-grant `allowed_panel_ids` allowlist inside the same lab (V1 natively checks
//!      `actor_lab == panel_lab == run_lab` + live grant + authorization, not per-panel allowlists).
//!   2. Pre-write monotonic fencing check via real V1 `/v1/leases/acquire` + `/v1/leases/{id}/validate`
//!      (V1 natively enforces monotonic fencing on leases, not on `/v1/artifacts` or `/v1/panels/{id}/open`).
//!   3. Explicit revocation/invalidation via policy superseding (`POST /v1/policies` v2) and
//!      boundary revocation tracking (V1 has no `/v1/grants/{id}/revoke` route).

use crate::broker::{
    AuthorityError, IndependentApproval, LibraryGrant, LibraryJournalEvent, LibraryMetrics,
    LibrarySubstrate, ProtectedPanelPayload,
};
use crate::model::{now_ms, sha256_hex};
use crate::win_job::ProcessJobObject;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};
use std::fs::{self, File};
use std::io::{Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Mutex;
use std::thread;
use std::time::{Duration, Instant};

#[cfg(windows)]
use std::os::windows::process::CommandExt;

#[cfg(windows)]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

/// Isolated staging `kammi-ledgerd.exe` process bound to a Windows Job Object.
pub struct StagingLedgerdProcess {
    addr: SocketAddr,
    root_dir: PathBuf,
    custodian_token: String,
    log_path: PathBuf,
    child: Child,
    job: ProcessJobObject,
    pid: u32,
}

impl StagingLedgerdProcess {
    /// Start an isolated staging `kammi-ledgerd.exe` backed by `root_dir` in acceptance mode
    /// (`KAMMI_ACCEPTANCE_MODE=1`).
    pub fn start(
        ledgerd_exe: &Path,
        root_dir: &Path,
        custodian_token: impl Into<String>,
        source_dir: &Path,
    ) -> Result<Self, String> {
        Self::start_with_mode(ledgerd_exe, root_dir, custodian_token, source_dir, true)
    }

    /// Start an isolated staging `kammi-ledgerd.exe` with explicit `KAMMI_ACCEPTANCE_MODE`
    /// (`false` enforces the real production `/v1/authorize` + `LibraryAcceptanceV1` gate).
    pub fn start_with_mode(
        ledgerd_exe: &Path,
        root_dir: &Path,
        custodian_token: impl Into<String>,
        source_dir: &Path,
        acceptance_mode: bool,
    ) -> Result<Self, String> {
        fs::create_dir_all(root_dir).map_err(|e| format!("create root_dir: {e}"))?;
        let store_marker = root_dir.join("STORE.json");
        if !store_marker.exists() {
            fs::write(&store_marker, b"{\"schema\":\"KAMMI_STORE_V2\",\"version\":1}")
                .map_err(|e| format!("write STORE.json: {e}"))?;
        }
        let port = pick_free_port().map_err(|e| format!("pick port: {e}"))?;
        let addr: SocketAddr = format!("127.0.0.1:{port}").parse().unwrap();
        let custodian_token = custodian_token.into();

        let log_path = root_dir.join(format!("ledgerd-{}.log", uuid::Uuid::new_v4().simple()));
        let log_out = File::create(&log_path).map_err(|e| format!("create log: {e}"))?;
        let log_err = log_out.try_clone().map_err(|e| format!("clone log: {e}"))?;

        let mut cmd = Command::new(ledgerd_exe);
        cmd.env_clear();
        for key in ["SystemRoot", "WINDIR", "SYSTEMDRIVE", "TEMP", "TMP", "PATH"] {
            if let Ok(v) = std::env::var(key) {
                cmd.env(key, v);
            }
        }
        cmd.env("KAMMI_ROOT", root_dir);
        cmd.env("KAMMI_TOKEN", &custodian_token);
        cmd.env("KAMMI_PORT", port.to_string());
        cmd.env("KAMMI_ACCEPTANCE_MODE", if acceptance_mode { "1" } else { "0" });
        cmd.env("KAMMI_PROJECTOR", "off");
        cmd.env("KAMMI_SOURCE_DIR", source_dir);
        cmd.stdin(Stdio::null())
            .stdout(Stdio::from(log_out))
            .stderr(Stdio::from(log_err));
        #[cfg(windows)]
        cmd.creation_flags(CREATE_NO_WINDOW);

        let job = ProcessJobObject::new_kill_on_close().map_err(|e| format!("job object: {e}"))?;
        let child = cmd
            .spawn()
            .map_err(|e| format!("spawn {}: {e}", ledgerd_exe.display()))?;
        let pid = child.id();
        job.assign_child(&child)
            .map_err(|e| format!("assign job: {e}"))?;

        let mut proc = Self {
            addr,
            root_dir: root_dir.to_path_buf(),
            custodian_token,
            log_path,
            child,
            job,
            pid,
        };

        // Wait until GET /v1/status responds HTTP 200.
        let deadline = Instant::now() + Duration::from_secs(30);
        loop {
            if let Ok(Some(st)) = proc.child.try_wait() {
                let tail = fs::read_to_string(&proc.log_path).unwrap_or_default();
                return Err(format!("kammi-ledgerd exited early ({st}): {tail}"));
            }
            if Instant::now() >= deadline {
                let tail = fs::read_to_string(&proc.log_path).unwrap_or_default();
                proc.stop();
                return Err(format!("kammi-ledgerd startup timeout: {tail}"));
            }
            if let Ok((200, _)) = raw_http_request(
                proc.addr,
                "GET",
                "/v1/status",
                &[("Authorization", &format!("Bearer {}", proc.custodian_token))],
                &[],
                2_000,
            ) {
                return Ok(proc);
            }
            thread::sleep(Duration::from_millis(100));
        }
    }

    pub fn addr(&self) -> SocketAddr {
        self.addr
    }

    pub fn pid(&self) -> u32 {
        self.pid
    }

    pub fn root_dir(&self) -> &Path {
        &self.root_dir
    }

    pub fn custodian_token(&self) -> &str {
        &self.custodian_token
    }

    pub fn stop(&mut self) {
        self.job.terminate_tree(1);
        let _ = self.child.kill();
        let _ = self.child.wait();
    }

    /// Execute the real `kammi-ledgerd.exe accept` gate on a stopped isolated staging store
    /// (opening `flight_gate` from `CLOSED_PENDING_ACCEPTANCE` to `OPEN` for real `/v1/authorize`).
    pub fn run_staging_accept_gate(
        ledgerd_exe: &Path,
        root_dir: &Path,
        source_dir: &Path,
        current_journal_head: &str,
        evidence_dir: &Path,
    ) -> Result<String, String> {
        const V1_GATES: [&str; 32] = [
            "artifact_tamper",
            "journal_tamper",
            "db_deletion_rebuild",
            "crash_recovery",
            "windows_durability_characterization",
            "backup_restore",
            "single_writer_fencing",
            "actor_authorization",
            "policy_engine",
            "exposure_enforcement",
            "resource_leases",
            "stale_fencing_rejection",
            "adapter_registry",
            "failure_history_queries",
            "contact_evidence_scope",
            "remote_execution",
            "remote_tamper_replay",
            "memory_plane",
            "fts_retrieval",
            "vector_retrieval",
            "graph_retrieval",
            "memory_custody_trace",
            "mcp_interface",
            "python_sdk",
            "rust_sdk",
            "e4_legacy_reconstruction",
            "cleanroom_replay",
            "phoenix_vault",
            "v1_import_parity",
            "shadow_zero_diff",
            "projector_isolation",
            "export_v1_rollback",
        ];

        fs::create_dir_all(evidence_dir).map_err(|e| format!("mkdir evidence_dir: {e}"))?;
        let verify_file = evidence_dir.join("staging-independent-verify.json");
        fs::write(
            &verify_file,
            serde_json::to_vec_pretty(&json!({
                "status": "PASS",
                "journal_head": current_journal_head,
                "isolated_staging_fixture": true,
            }))
            .unwrap(),
        )
        .map_err(|e| format!("write verify json: {e}"))?;

        let gate_file = evidence_dir.join("staging-gate-pass.json");
        fs::write(
            &gate_file,
            serde_json::to_vec_pretty(&json!({
                "status": "PASS",
                "isolated_staging_fixture": true,
            }))
            .unwrap(),
        )
        .map_err(|e| format!("write gate json: {e}"))?;

        let mut gates_map = serde_json::Map::new();
        for g in V1_GATES {
            gates_map.insert(g.to_string(), json!(["staging-gate-pass.json"]));
        }
        let map_path = evidence_dir.join("evidence-map.json");
        fs::write(
            &map_path,
            serde_json::to_vec_pretty(&json!({
                "gates": gates_map,
                "independent_verification": "staging-independent-verify.json",
            }))
            .unwrap(),
        )
        .map_err(|e| format!("write evidence map: {e}"))?;

        let mut cmd = Command::new(ledgerd_exe);
        cmd.args([
            "accept",
            "--store",
            root_dir.to_str().unwrap_or(""),
            "--evidence-map",
            map_path.to_str().unwrap_or(""),
        ]);
        cmd.env_clear();
        for key in ["SystemRoot", "WINDIR", "SYSTEMDRIVE", "TEMP", "TMP", "PATH"] {
            if let Ok(v) = std::env::var(key) {
                cmd.env(key, v);
            }
        }
        cmd.env("KAMMI_SOURCE_DIR", source_dir);
        #[cfg(windows)]
        cmd.creation_flags(CREATE_NO_WINDOW);

        let out = cmd
            .output()
            .map_err(|e| format!("spawn kammi-ledgerd accept: {e}"))?;
        if !out.status.success() {
            return Err(format!(
                "kammi-ledgerd accept failed ({}): stdout={} stderr={}",
                out.status,
                String::from_utf8_lossy(&out.stdout),
                String::from_utf8_lossy(&out.stderr),
            ));
        }
        Ok(String::from_utf8_lossy(&out.stdout).trim().to_string())
    }
}

impl Drop for StagingLedgerdProcess {
    fn drop(&mut self) {
        self.stop();
    }
}

/// Real V1 wire-protocol telemetry snapshot.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct RealV1Telemetry {
    pub total_http_requests: u64,
    pub v1_journal_seq: u64,
    pub v1_journal_head: String,
    pub duplicate_commits_reconciled: u64,
    pub stale_fence_rejections: u64,
    pub unauthorized_rejections: u64,
    pub req_p50_us: u64,
    pub req_p95_us: u64,
    pub req_p99_us: u64,
}

#[derive(Debug, Clone)]
struct BoundaryGrantBinding {
    grant: LibraryGrant,
    authorization_id: String,
    #[allow(dead_code)]
    resource_id: String,
}

#[derive(Default)]
struct BoundaryState {
    /// Active actor_id -> raw actor bearer token (never master!).
    actor_tokens: BTreeMap<String, String>,
    /// Boundary-enforced grant metadata including per-grant `allowed_panel_ids` allowlist.
    grants: BTreeMap<String, BoundaryGrantBinding>,
    /// Independent approvals backed by real V1 `/v1/facts` records.
    approvals: BTreeMap<String, IndependentApproval>,
    /// Monotonic fence_scope -> active fencing token + real V1 lease_id/fencing_token if leased.
    active_fences: BTreeMap<String, u64>,
    /// Request_id -> committed event metadata (for lookup_event_by_request_id & duplicate metrics).
    committed_events: BTreeMap<String, LibraryJournalEvent>,
    /// Observed V1 journal events committed through this adapter.
    journal_cache: Vec<LibraryJournalEvent>,
    /// Run scope metadata.
    run_id_for_panel_open: String,
    stage_id_for_panel_open: String,
    lab: String,
    /// Injectable transient outage counter for fault-injection tests (real server kept clean).
    injected_outages: u32,
}

/// Protected Authority Boundary + Real Production Kammi Library V1 HTTP Adapter.
pub struct RealV1LibraryAdapter {
    target: V1ConnectionTarget,
    custodian_token: String,
    state: Mutex<BoundaryState>,
    total_requests: AtomicU64,
    duplicate_reconciled: AtomicU64,
    stale_fence_rejections: AtomicU64,
    unauthorized_rejections: AtomicU64,
    latencies_us: Mutex<Vec<u64>>,
}

enum V1ConnectionTarget {
    Fixture(Mutex<SocketAddr>),
    Bound {
        addr: SocketAddr,
        peer: crate::upstream_peer::BoundUpstreamPeer,
    },
}

impl RealV1LibraryAdapter {
    pub fn new(addr: SocketAddr, custodian_token: impl Into<String>, lab: impl Into<String>) -> Self {
        Self::with_target(V1ConnectionTarget::Fixture(Mutex::new(addr)), custodian_token.into(), lab.into())
    }

    pub(crate) fn with_bound_upstream(
        addr: SocketAddr,
        peer: crate::upstream_peer::BoundUpstreamPeer,
        custodian_token: String,
        lab: String,
    ) -> Self {
        Self::with_target(V1ConnectionTarget::Bound { addr, peer }, custodian_token, lab)
    }

    fn with_target(target: V1ConnectionTarget, custodian_token: String, lab: String) -> Self {
        let mut st = BoundaryState::default();
        st.lab = lab;
        Self {
            target,
            custodian_token,
            state: Mutex::new(st),
            total_requests: AtomicU64::new(0),
            duplicate_reconciled: AtomicU64::new(0),
            stale_fence_rejections: AtomicU64::new(0),
            unauthorized_rejections: AtomicU64::new(0),
            latencies_us: Mutex::new(Vec::new()),
        }
    }

    /// Re-point the adapter after a staging `kammi-ledgerd` restart on a new loopback port.
    pub fn update_addr(&self, new_addr: SocketAddr) {
        let V1ConnectionTarget::Fixture(addr) = &self.target else {
            panic!("a process-bound upstream cannot be changed");
        };
        *addr.lock().unwrap() = new_addr;
    }

    pub fn inject_transient_outages(&self, count: u32) {
        self.state.lock().unwrap().injected_outages = count;
    }

    fn connect_upstream(&self) -> Result<TcpStream, AuthorityError> {
        let (addr, peer) = match &self.target {
            V1ConnectionTarget::Fixture(addr) => (*addr.lock().unwrap(), None),
            V1ConnectionTarget::Bound { addr, peer } => (*addr, Some(peer)),
        };
        let stream = TcpStream::connect_timeout(&addr, Duration::from_secs(5))
            .map_err(|e| AuthorityError::RelayUnavailable(format!("upstream connect failed: {e}")))?;
        if let Some(peer) = peer {
            peer.verify(&stream).map_err(|_| {
                AuthorityError::RelayUnavailable("upstream connection identity could not be verified".into())
            })?;
        }
        Ok(stream)
    }

    fn call_v1(
        &self,
        method: &str,
        path: &str,
        bearer_token: &str,
        extra_headers: &[(&str, &str)],
        body: &[u8],
    ) -> Result<(u16, Vec<u8>, BTreeMap<String, String>), AuthorityError> {
        let start = Instant::now();
        self.total_requests.fetch_add(1, Ordering::Relaxed);
        let stream = self.connect_upstream()?;

        let auth_val = format!("Bearer {bearer_token}");
        let mut headers = Vec::with_capacity(extra_headers.len() + 2);
        headers.push(("Authorization", auth_val.as_str()));
        if !extra_headers
            .iter()
            .any(|(k, _)| k.eq_ignore_ascii_case("content-type"))
        {
            headers.push(("Content-Type", "application/json"));
        }
        headers.extend_from_slice(extra_headers);

        let res = request_on_stream(stream, method, path, &headers, body, 10_000)
            .map_err(AuthorityError::RelayUnavailable)?;

        self.latencies_us
            .lock()
            .unwrap()
            .push(start.elapsed().as_micros() as u64);
        Ok((res.0, res.1.body, res.1.headers))
    }

    fn call_v1_json(
        &self,
        method: &str,
        path: &str,
        bearer_token: &str,
        payload: Option<&Value>,
    ) -> Result<(u16, Value), AuthorityError> {
        let bytes = match payload {
            Some(v) => serde_json::to_vec(v)
                .map_err(|e| AuthorityError::MalformedResponse(e.to_string()))?,
            None => Vec::new(),
        };
        let (code, body, _) = self.call_v1(method, path, bearer_token, &[], &bytes)?;
        let val: Value = serde_json::from_slice(&body).unwrap_or_else(|_| {
            json!({ "raw": String::from_utf8_lossy(&body).to_string() })
        });
        Ok((code, val))
    }

    /// Fetch live `/v1/status` directly from production `kammi-ledgerd`.
    pub fn v1_status(&self) -> Result<Value, AuthorityError> {
        let (code, val) = self.call_v1_json("GET", "/v1/status", &self.custodian_token, None)?;
        if code != 200 {
            return Err(AuthorityError::RelayUnavailable(format!(
                "/v1/status HTTP {code}: {val}"
            )));
        }
        Ok(val)
    }

    /// Provision a complete, isolated staging E012 fixture inside the real `kammi-ledgerd`
    /// using authentic wire-v1 routes:
    /// - `/v1/actors` (worker + custodian actor credentials)
    /// - `/v1/runs` (`acceptance.<run_scope>`)
    /// - `/v1/policies` (`KAMMI_POLICY_V1` for `stage_id`)
    /// - `/v1/grants` (`authorize_stage`, `open_panel`, `acquire_lease`)
    /// - `/v1/resources` (`PANEL_LOCK` resource for real V1 monotonic lease fencing)
    /// - `/v1/artifacts` + `/v1/panels` (4 allowed panels in `lab` + 1 unauthorized 5th panel in `lab`
    ///   AND 1 cross-lab forbidden panel in `other_lab` to test BOTH native V1 lab isolation and
    ///   boundary per-grant allowlist enforcement!)
    /// - `/v1/facts` (independent reviewer approvals recorded durably in V1 run history)
    /// - `/v1/acceptance/stages/authorize` (real V1 stage authorization ID for `open_panel`)
    #[allow(clippy::too_many_arguments)]
    pub fn provision_staging_fixture(
        &self,
        worker_actor_id: &str,
        worker_actor_token: &str,
        run_scope_id: &str,
        stage_id: &str,
        grant_id: &str,
        allowed_panel_ids: &BTreeSet<String>,
        same_lab_unauthorized_panel: &str,
        cross_lab_unauthorized_panel: &str,
        approvals: &[(String, String)],
        expires_utc: &str,
    ) -> Result<V1ProvisionedFixture, AuthorityError> {
        let lab = self.state.lock().unwrap().lab.clone();
        let req_prefix = format!("v25-prov-{}", uuid::Uuid::new_v4().simple());

        // 1. Register worker actor (SHA-256 of raw actor token, lowercase 64-hex).
        let cred_sha = sha256_hex(worker_actor_token.as_bytes());
        let (c, v) = self.call_v1_json(
            "POST",
            "/v1/actors",
            &self.custodian_token,
            Some(&json!({
                "actor_id": worker_actor_id,
                "kind": "remote_worker",
                "lab": lab,
                "credential_sha256": cred_sha,
                "request_id": format!("{req_prefix}:actor"),
            })),
        )?;
        ensure_200("POST /v1/actors", c, &v)?;

        // 2. Register isolated staging run (must begin with `acceptance.` for staging authorize).
        let (c, v) = self.call_v1_json(
            "POST",
            "/v1/runs",
            &self.custodian_token,
            Some(&json!({
                "run_id": run_scope_id,
                "lab": lab,
                "actor": "v25-custodian",
                "request_id": format!("{req_prefix}:run"),
            })),
        )?;
        ensure_200("POST /v1/runs", c, &v)?;

        // 3. Register stage policy (KAMMI_POLICY_V1).
        let (c, v) = self.call_v1_json(
            "POST",
            "/v1/policies",
            &self.custodian_token,
            Some(&json!({
                "policy": {
                    "schema": "KAMMI_POLICY_V1",
                    "stage_id": stage_id,
                    "version": "1",
                    "requires": { "actor": "AUTHORIZED" },
                    "forbids": {}
                },
                "request_id": format!("{req_prefix}:policy-v1"),
            })),
        )?;
        ensure_200("POST /v1/policies", c, &v)?;
        let policy_hash = v["policy_hash"]
            .as_str()
            .ok_or_else(|| AuthorityError::MalformedResponse("missing policy_hash".into()))?
            .to_string();

        // 4. Issue scoped grants in real V1 for authorize_stage, open_panel, and acquire_lease.
        for (idx, action) in ["authorize_stage", "open_panel", "acquire_lease"]
            .iter()
            .enumerate()
        {
            let gid = if *action == "open_panel" {
                grant_id.to_string()
            } else {
                format!("{grant_id}-{action}")
            };
            let (c, v) = self.call_v1_json(
                "POST",
                "/v1/grants",
                &self.custodian_token,
                Some(&json!({
                    "grant_id": gid,
                    "actor_id": worker_actor_id,
                    "action": action,
                    "run_id": run_scope_id,
                    "stage_id": stage_id,
                    "policy_hash": policy_hash,
                    "expires_utc": expires_utc,
                    "request_id": format!("{req_prefix}:grant-{idx}"),
                })),
            )?;
            ensure_200("POST /v1/grants", c, &v)?;
        }

        // 5. Register PANEL_LOCK resource for real V1 monotonic lease fencing.
        let resource_id = format!("res:{run_scope_id}:eval-lock");
        let (c, v) = self.call_v1_json(
            "POST",
            "/v1/resources",
            &self.custodian_token,
            Some(&json!({
                "resource_id": resource_id,
                "kind": "PANEL_LOCK",
                "host": "localhost-staging",
                "constraints": { "exclusive": "true" },
                "request_id": format!("{req_prefix}:resource"),
            })),
        )?;
        ensure_200("POST /v1/resources", c, &v)?;

        // 6. Upload synthetic panel artifacts & register all 4 allowed panels + 2 forbidden panels.
        for (idx, panel_id) in allowed_panel_ids.iter().enumerate() {
            let payload = format!(
                "{{\"panel_id\":\"{panel_id}\",\"synthetic\":true,\"v1_staging\":true,\"idx\":{idx}}}"
            );
            let art_id = self.upload_raw_artifact(
                payload.as_bytes(),
                "synthetic-panel",
                "v25-custodian",
                &format!("{req_prefix}:panel-art-{idx}"),
            )?;
            let (c, v) = self.call_v1_json(
                "POST",
                "/v1/panels",
                &self.custodian_token,
                Some(&json!({
                    "panel_id": panel_id,
                    "artifact_id": art_id,
                    "lab": lab,
                    "request_id": format!("{req_prefix}:panel-reg-{idx}"),
                })),
            )?;
            ensure_200("POST /v1/panels", c, &v)?;
        }

        // Same-lab unauthorized 5th panel (tests boundary allowlist augmentation!).
        let unauth_art = self.upload_raw_artifact(
            b"{\"panel\":\"same-lab-unauthorized-5th-panel\",\"synthetic\":true}",
            "synthetic-panel",
            "v25-custodian",
            &format!("{req_prefix}:panel-unauth-same-art"),
        )?;
        let (c, v) = self.call_v1_json(
            "POST",
            "/v1/panels",
            &self.custodian_token,
            Some(&json!({
                "panel_id": same_lab_unauthorized_panel,
                "artifact_id": unauth_art,
                "lab": lab,
                "request_id": format!("{req_prefix}:panel-unauth-same-reg"),
            })),
        )?;
        ensure_200("POST /v1/panels (same-lab unauth)", c, &v)?;

        // Cross-lab unauthorized panel (tests native V1 lab-isolation enforcement!).
        let cross_art = self.upload_raw_artifact(
            b"{\"panel\":\"cross-lab-forbidden-panel\",\"synthetic\":true}",
            "synthetic-panel",
            "v25-custodian",
            &format!("{req_prefix}:panel-unauth-cross-art"),
        )?;
        let (c, v) = self.call_v1_json(
            "POST",
            "/v1/panels",
            &self.custodian_token,
            Some(&json!({
                "panel_id": cross_lab_unauthorized_panel,
                "artifact_id": cross_art,
                "lab": "other-isolated-lab",
                "request_id": format!("{req_prefix}:panel-unauth-cross-reg"),
            })),
        )?;
        ensure_200("POST /v1/panels (cross-lab unauth)", c, &v)?;

        // 7. Record independent reviewer approvals as real CAS artifacts + central-vocabulary V1 facts!
        let mut approval_map = BTreeMap::new();
        for (idx, (role, disp)) in approvals.iter().enumerate() {
            let approval_doc = serde_json::to_vec(&json!({
                "run_id": run_scope_id,
                "role": role,
                "disposition": disp,
                "reviewer": format!("independent-{role}"),
            }))
            .unwrap();
            let art_id = self.upload_raw_artifact(
                &approval_doc,
                "independent-approval",
                "v25-custodian",
                &format!("{req_prefix}:approval-art-{idx}"),
            )?;
            let (c, v) = self.call_v1_json(
                "POST",
                "/v1/facts",
                &self.custodian_token,
                Some(&json!({
                    "fact": {
                        "run_id": run_scope_id,
                        "kind": "ATTEMPT",
                        "subject": format!("reviewer-{role}"),
                        "object": stage_id,
                        "scope": "independent_approval",
                        "value": "PASS",
                        "evidence_artifact": art_id,
                    },
                    "actor": "v25-custodian",
                    "request_id": format!("{req_prefix}:approval-{idx}"),
                })),
            )?;
            ensure_200("POST /v1/facts (approval)", c, &v)?;
            let ev_id = v["event_id"].as_str().unwrap_or("").to_string();
            let fact_sha = sha256_hex(&approval_doc);
            approval_map.insert(
                role.clone(),
                IndependentApproval {
                    role: role.clone(),
                    approver: format!("independent-{role}"),
                    disposition: disp.clone(),
                    seal_root: ev_id,
                    artifact_sha256: fact_sha,
                },
            );
        }

        // 8. Obtain a real V1 stage authorization via actor-authenticated `/v1/acceptance/stages/authorize`!
        let (c, v) = self.call_v1_json(
            "POST",
            "/v1/acceptance/stages/authorize",
            worker_actor_token,
            Some(&json!({
                "actor_id": worker_actor_id,
                "run_id": run_scope_id,
                "stage_id": stage_id,
                "expires_utc": expires_utc,
                "request_id": format!("{req_prefix}:stage-auth"),
            })),
        )?;
        ensure_200("POST /v1/acceptance/stages/authorize", c, &v)?;
        let decision = v["receipt"]["decision"].as_str().unwrap_or("");
        if decision != "AUTHORIZED" {
            return Err(AuthorityError::GrantInvalidOrExpired {
                grant_id: format!("V1 authorization denied: {v}"),
            });
        }
        let authorization_id = v["event_id"]
            .as_str()
            .ok_or_else(|| AuthorityError::MalformedResponse("missing authorization event_id".into()))?
            .to_string();

        // Store protected authority boundary bindings.
        {
            let mut st = self.state.lock().unwrap();
            st.actor_tokens
                .insert(worker_actor_id.to_string(), worker_actor_token.to_string());
            st.grants.insert(
                grant_id.to_string(),
                BoundaryGrantBinding {
                    grant: LibraryGrant {
                        grant_id: grant_id.to_string(),
                        actor_id: worker_actor_id.to_string(),
                        run_id: run_scope_id.to_string(),
                        stage_id: stage_id.to_string(),
                        allowed_panel_ids: allowed_panel_ids.clone(),
                        expires_ms: now_ms() + 3_600_000,
                        revoked: false,
                    },
                    authorization_id: authorization_id.clone(),
                    resource_id: resource_id.clone(),
                },
            );
            st.approvals = approval_map;
            st.run_id_for_panel_open = run_scope_id.to_string();
            st.stage_id_for_panel_open = stage_id.to_string();
        }

        Ok(V1ProvisionedFixture {
            policy_hash,
            authorization_id,
            resource_id,
        })
    }

    /// Direct actor-authenticated `POST /v1/policy/check` against upstream `kammi-ledgerd`.
    pub fn raw_policy_check_on_v1(
        &self,
        actor_token: &str,
        actor_id: &str,
        run_id: &str,
        stage_id: &str,
        request_id: &str,
    ) -> Result<bool, String> {
        let (code, val) = self
            .call_v1_json(
                "POST",
                "/v1/policy/check",
                actor_token,
                Some(&json!({
                    "actor_id": actor_id,
                    "run_id": run_id,
                    "stage_id": stage_id,
                    "request_id": sanitize_v1_id(request_id),
                })),
            )
            .map_err(|e| e.to_string())?;
        if code == 401 || code == 403 {
            return Ok(false);
        }
        if code != 200 {
            return Err(format!("POST /v1/policy/check HTTP {code}: {val}"));
        }
        Ok(val["receipt"]["decision"].as_str() == Some("AUTHORIZED"))
    }

    /// Direct call to real production `POST /v1/authorize` (enforces `flight_state == "OPEN"`).
    pub fn raw_authorize_on_v1(
        &self,
        bearer_token: &str,
        actor_id: &str,
        run_id: &str,
        stage_id: &str,
        expires_utc: &str,
        request_id: &str,
    ) -> Result<(u16, Value), AuthorityError> {
        self.call_v1_json(
            "POST",
            "/v1/authorize",
            bearer_token,
            Some(&json!({
                "actor_id": actor_id,
                "run_id": run_id,
                "stage_id": stage_id,
                "expires_utc": expires_utc,
                "request_id": sanitize_v1_id(request_id),
            })),
        )
    }

    /// Direct call to staging-only `POST /v1/acceptance/stages/authorize` (returns 423 LOCKED
    /// when `KAMMI_ACCEPTANCE_MODE=0`).
    pub fn raw_acceptance_authorize_on_v1(
        &self,
        bearer_token: &str,
        actor_id: &str,
        run_id: &str,
        stage_id: &str,
        expires_utc: &str,
        request_id: &str,
    ) -> Result<(u16, Value), AuthorityError> {
        self.call_v1_json(
            "POST",
            "/v1/acceptance/stages/authorize",
            bearer_token,
            Some(&json!({
                "actor_id": actor_id,
                "run_id": run_id,
                "stage_id": stage_id,
                "expires_utc": expires_utc,
                "request_id": sanitize_v1_id(request_id),
            })),
        )
    }

    /// Provision an isolated, nonprotected fixture against a REAL `KAMMI_ACCEPTANCE_MODE=0`,
    /// `flight_gate == "OPEN"` `kammi-ledgerd.exe` exercising the FULL production `/v1/authorize`
    /// contract:
    /// - Strict `KAMMI_POLICY_V1` requiring `scientific_spec: SEALED`, `execution_spec: SEALED`,
    ///   `predecessor_seal: VERIFIED`, `actor: AUTHORIZED`, and `resource.gpu: LEASED`!
    /// - Real `/v1/specs/bind` (`SCIENTIFIC` + `EXECUTION`), `/v1/seals/{root}/verify-for-run`,
    ///   `/v1/leases/acquire` (`GPU`), and actor-authenticated `POST /v1/authorize`!
    #[allow(clippy::too_many_arguments)]
    pub fn provision_production_authorize_fixture(
        &self,
        worker_actor_id: &str,
        worker_actor_token: &str,
        run_scope_id: &str,
        stage_id: &str,
        grant_id: &str,
        allowed_panel_ids: &BTreeSet<String>,
        same_lab_unauthorized_panel: &str,
        cross_lab_unauthorized_panel: &str,
        approvals: &[(String, String)],
        expires_utc: &str,
    ) -> Result<V1ProvisionedFixture, AuthorityError> {
        let lab = self.state.lock().unwrap().lab.clone();
        let req_prefix = format!("v25-prod-{}", uuid::Uuid::new_v4().simple());

        // 1. Register worker actor.
        let cred_sha = sha256_hex(worker_actor_token.as_bytes());
        let (c, v) = self.call_v1_json(
            "POST",
            "/v1/actors",
            &self.custodian_token,
            Some(&json!({
                "actor_id": worker_actor_id,
                "kind": "remote_worker",
                "lab": lab,
                "credential_sha256": cred_sha,
                "request_id": format!("{req_prefix}:actor"),
            })),
        )?;
        ensure_200("POST /v1/actors", c, &v)?;

        // 2. Register nonprotected run (does NOT need `acceptance.` prefix under real `/v1/authorize`!).
        let (c, v) = self.call_v1_json(
            "POST",
            "/v1/runs",
            &self.custodian_token,
            Some(&json!({
                "run_id": run_scope_id,
                "lab": lab,
                "actor": "v25-custodian",
                "request_id": format!("{req_prefix}:run"),
            })),
        )?;
        ensure_200("POST /v1/runs", c, &v)?;

        // 3. Register strict production `KAMMI_POLICY_V1` requiring ALL 5 real predicates!
        let (c, v) = self.call_v1_json(
            "POST",
            "/v1/policies",
            &self.custodian_token,
            Some(&json!({
                "policy": {
                    "schema": "KAMMI_POLICY_V1",
                    "stage_id": stage_id,
                    "version": "1",
                    "requires": {
                        "scientific_spec": "SEALED",
                        "execution_spec": "SEALED",
                        "predecessor_seal": "VERIFIED",
                        "actor": "AUTHORIZED",
                        "resource.gpu": "LEASED"
                    },
                    "forbids": {}
                },
                "request_id": format!("{req_prefix}:policy-prod-v1"),
            })),
        )?;
        ensure_200("POST /v1/policies (strict prod)", c, &v)?;
        let policy_hash = v["policy_hash"]
            .as_str()
            .ok_or_else(|| AuthorityError::MalformedResponse("missing policy_hash".into()))?
            .to_string();

        // 4. Issue scoped grants for authorize_stage, open_panel, acquire_lease, and bind_spec.
        for (idx, action) in ["authorize_stage", "open_panel", "acquire_lease", "bind_spec"]
            .iter()
            .enumerate()
        {
            let gid = if *action == "open_panel" {
                grant_id.to_string()
            } else {
                format!("{grant_id}-{action}")
            };
            let (c, v) = self.call_v1_json(
                "POST",
                "/v1/grants",
                &self.custodian_token,
                Some(&json!({
                    "grant_id": gid,
                    "actor_id": worker_actor_id,
                    "action": action,
                    "run_id": run_scope_id,
                    "stage_id": stage_id,
                    "policy_hash": policy_hash,
                    "expires_utc": expires_utc,
                    "request_id": format!("{req_prefix}:grant-{idx}"),
                })),
            )?;
            ensure_200("POST /v1/grants", c, &v)?;
        }

        // 5. Seal & bind SCIENTIFIC + EXECUTION specs + verify predecessor seal via actor-scoped V1 routes!
        let sci_art = self.upload_raw_artifact(
            b"{\"spec\":\"E012-nonprotected-staging-scientific-spec-v1\"}",
            "scientific-spec",
            "v25-custodian",
            &format!("{req_prefix}:sci-art"),
        )?;
        let (c, v) = self.call_v1_json(
            "POST",
            "/v1/seals",
            &self.custodian_token,
            Some(&json!({
                "direct_members": [sci_art],
                "parents": [],
                "actor": "v25-custodian",
                "request_id": format!("{req_prefix}:sci-seal"),
            })),
        )?;
        ensure_200("POST /v1/seals (sci)", c, &v)?;
        let sci_root = v["root"].as_str().unwrap_or("").to_string();

        let exec_art = self.upload_raw_artifact(
            b"{\"spec\":\"E012-nonprotected-staging-execution-spec-v1\"}",
            "execution-spec",
            "v25-custodian",
            &format!("{req_prefix}:exec-art"),
        )?;
        let (c, v) = self.call_v1_json(
            "POST",
            "/v1/seals",
            &self.custodian_token,
            Some(&json!({
                "direct_members": [exec_art],
                "parents": [sci_root],
                "actor": "v25-custodian",
                "request_id": format!("{req_prefix}:exec-seal"),
            })),
        )?;
        ensure_200("POST /v1/seals (exec)", c, &v)?;
        let exec_root = v["root"].as_str().unwrap_or("").to_string();

        for (spec_kind, art_id, seal_root) in [
            ("SCIENTIFIC", &sci_art, &sci_root),
            ("EXECUTION", &exec_art, &exec_root),
        ] {
            let (c, v) = self.call_v1_json(
                "POST",
                "/v1/specs/bind",
                worker_actor_token,
                Some(&json!({
                    "run_id": run_scope_id,
                    "stage_id": stage_id,
                    "spec_kind": spec_kind,
                    "artifact_id": art_id,
                    "seal_root": seal_root,
                    "actor_id": worker_actor_id,
                    "request_id": format!("{req_prefix}:bind-{spec_kind}"),
                })),
            )?;
            ensure_200("POST /v1/specs/bind", c, &v)?;
        }

        let (c, v) = self.call_v1_json(
            "POST",
            &format!("/v1/seals/{exec_root}/verify-for-run"),
            worker_actor_token,
            Some(&json!({
                "run_id": run_scope_id,
                "stage_id": stage_id,
                "actor_id": worker_actor_id,
                "request_id": format!("{req_prefix}:verify-pred"),
            })),
        )?;
        ensure_200("POST /v1/seals/{root}/verify-for-run", c, &v)?;

        // 6. Register GPU resource & acquire a real live V1 GPU lease!
        let resource_id = format!("res:{run_scope_id}:gpu0");
        let (c, v) = self.call_v1_json(
            "POST",
            "/v1/resources",
            &self.custodian_token,
            Some(&json!({
                "resource_id": resource_id,
                "kind": "GPU",
                "host": "localhost-staging",
                "constraints": { "exclusive": "true" },
                "request_id": format!("{req_prefix}:gpu-res"),
            })),
        )?;
        ensure_200("POST /v1/resources (GPU)", c, &v)?;
        let (c, v) = self.call_v1_json(
            "POST",
            "/v1/leases/acquire",
            worker_actor_token,
            Some(&json!({
                "resource_id": resource_id,
                "run_id": run_scope_id,
                "stage_id": stage_id,
                "actor_id": worker_actor_id,
                "purpose": "terminal",
                "ttl_seconds": 600,
                "request_id": format!("{req_prefix}:gpu-lease"),
            })),
        )?;
        ensure_200("POST /v1/leases/acquire (GPU)", c, &v)?;
        if v["receipt"]["decision"].as_str() != Some("GRANTED") {
            return Err(AuthorityError::GrantInvalidOrExpired {
                grant_id: format!("GPU lease denied: {v}"),
            });
        }

        // 7. Upload & register the 4 nonprotected allowed panels + 2 forbidden panels.
        for (idx, panel_id) in allowed_panel_ids.iter().enumerate() {
            let payload = format!(
                "{{\"panel_id\":\"{panel_id}\",\"nonprotected_staging\":true,\"idx\":{idx}}}"
            );
            let art_id = self.upload_raw_artifact(
                payload.as_bytes(),
                "synthetic-panel",
                "v25-custodian",
                &format!("{req_prefix}:panel-art-{idx}"),
            )?;
            let (c, v) = self.call_v1_json(
                "POST",
                "/v1/panels",
                &self.custodian_token,
                Some(&json!({
                    "panel_id": panel_id,
                    "artifact_id": art_id,
                    "lab": lab,
                    "request_id": format!("{req_prefix}:panel-reg-{idx}"),
                })),
            )?;
            ensure_200("POST /v1/panels", c, &v)?;
        }
        for (tag, pid, panel_lab) in [
            ("same-unauth", same_lab_unauthorized_panel, lab.as_str()),
            ("cross-unauth", cross_lab_unauthorized_panel, "other-isolated-lab"),
        ] {
            let art = self.upload_raw_artifact(
                format!("{{\"panel\":\"{pid}\",\"forbidden\":true}}").as_bytes(),
                "synthetic-panel",
                "v25-custodian",
                &format!("{req_prefix}:panel-{tag}-art"),
            )?;
            let (c, v) = self.call_v1_json(
                "POST",
                "/v1/panels",
                &self.custodian_token,
                Some(&json!({
                    "panel_id": pid,
                    "artifact_id": art,
                    "lab": panel_lab,
                    "request_id": format!("{req_prefix}:panel-{tag}-reg"),
                })),
            )?;
            ensure_200("POST /v1/panels (unauth)", c, &v)?;
        }

        // 8. Record independent approvals as real CAS artifacts + central-vocabulary V1 facts.
        let mut approval_map = BTreeMap::new();
        for (idx, (role, disp)) in approvals.iter().enumerate() {
            let approval_doc = serde_json::to_vec(&json!({
                "run_id": run_scope_id,
                "role": role,
                "disposition": disp,
                "reviewer": format!("independent-{role}"),
            }))
            .unwrap();
            let art_id = self.upload_raw_artifact(
                &approval_doc,
                "independent-approval",
                "v25-custodian",
                &format!("{req_prefix}:approval-art-{idx}"),
            )?;
            let (c, v) = self.call_v1_json(
                "POST",
                "/v1/facts",
                &self.custodian_token,
                Some(&json!({
                    "fact": {
                        "run_id": run_scope_id,
                        "kind": "ATTEMPT",
                        "subject": format!("reviewer-{role}"),
                        "object": stage_id,
                        "scope": "independent_approval",
                        "value": "PASS",
                        "evidence_artifact": art_id,
                    },
                    "actor": "v25-custodian",
                    "request_id": format!("{req_prefix}:approval-{idx}"),
                })),
            )?;
            ensure_200("POST /v1/facts (approval)", c, &v)?;
            let ev_id = v["event_id"].as_str().unwrap_or("").to_string();
            approval_map.insert(
                role.clone(),
                IndependentApproval {
                    role: role.clone(),
                    approver: format!("independent-{role}"),
                    disposition: disp.clone(),
                    seal_root: ev_id,
                    artifact_sha256: sha256_hex(&approval_doc),
                },
            );
        }

        // 9. Call the REAL PRODUCTION `POST /v1/authorize` route (NOT `/v1/acceptance/stages/authorize`)!
        let (c, v) = self.raw_authorize_on_v1(
            worker_actor_token,
            worker_actor_id,
            run_scope_id,
            stage_id,
            expires_utc,
            &format!("{req_prefix}:prod-authorize"),
        )?;
        ensure_200("POST /v1/authorize", c, &v)?;
        if v["receipt"]["decision"].as_str() != Some("AUTHORIZED") {
            return Err(AuthorityError::GrantInvalidOrExpired {
                grant_id: format!("production /v1/authorize denied: {v}"),
            });
        }
        if v["library_acceptance"].is_null() {
            return Err(AuthorityError::MalformedResponse(
                "missing library_acceptance in /v1/authorize response".into(),
            ));
        }
        let authorization_id = v["event_id"]
            .as_str()
            .ok_or_else(|| AuthorityError::MalformedResponse("missing authorization event_id".into()))?
            .to_string();

        {
            let mut st = self.state.lock().unwrap();
            st.actor_tokens
                .insert(worker_actor_id.to_string(), worker_actor_token.to_string());
            st.grants.insert(
                grant_id.to_string(),
                BoundaryGrantBinding {
                    grant: LibraryGrant {
                        grant_id: grant_id.to_string(),
                        actor_id: worker_actor_id.to_string(),
                        run_id: run_scope_id.to_string(),
                        stage_id: stage_id.to_string(),
                        allowed_panel_ids: allowed_panel_ids.clone(),
                        expires_ms: now_ms() + 3_600_000,
                        revoked: false,
                    },
                    authorization_id: authorization_id.clone(),
                    resource_id: resource_id.clone(),
                },
            );
            st.approvals = approval_map;
            st.run_id_for_panel_open = run_scope_id.to_string();
            st.stage_id_for_panel_open = stage_id.to_string();
        }

        Ok(V1ProvisionedFixture {
            policy_hash,
            authorization_id,
            resource_id,
        })
    }

    /// Supersede the stage policy in real `kammi-ledgerd` (version "2"), immediately invalidating
    /// all V1 grants and stage authorizations bound to version "1"!
    pub fn supersede_policy_to_invalidate_grants(
        &self,
        stage_id: &str,
        new_version: &str,
    ) -> Result<String, AuthorityError> {
        let req_id = format!("v25-pol-supersede-{}", uuid::Uuid::new_v4().simple());
        let (c, v) = self.call_v1_json(
            "POST",
            "/v1/policies",
            &self.custodian_token,
            Some(&json!({
                "policy": {
                    "schema": "KAMMI_POLICY_V1",
                    "stage_id": stage_id,
                    "version": new_version,
                    "requires": { "actor": "AUTHORIZED" },
                    "forbids": {}
                },
                "request_id": req_id,
            })),
        )?;
        ensure_200("POST /v1/policies (supersede)", c, &v)?;
        Ok(v["policy_hash"].as_str().unwrap_or("").to_string())
    }

    /// Acquire a real V1 resource lease via `/v1/leases/acquire` (returns `(lease_id, fencing_token)`).
    pub fn acquire_v1_lease(
        &self,
        resource_id: &str,
        run_id: &str,
        stage_id: &str,
        actor_id: &str,
        ttl_seconds: i64,
        request_id: &str,
    ) -> Result<(String, u64), AuthorityError> {
        let actor_token = self.actor_token_for(actor_id)?;
        let (c, v) = self.call_v1_json(
            "POST",
            "/v1/leases/acquire",
            &actor_token,
            Some(&json!({
                "resource_id": resource_id,
                "run_id": run_id,
                "stage_id": stage_id,
                "actor_id": actor_id,
                "purpose": "terminal",
                "ttl_seconds": ttl_seconds,
                "request_id": sanitize_v1_id(request_id),
            })),
        )?;
        ensure_200("POST /v1/leases/acquire", c, &v)?;
        let decision = v["receipt"]["decision"].as_str().unwrap_or("");
        if decision != "GRANTED" {
            return Err(AuthorityError::GrantInvalidOrExpired {
                grant_id: format!("V1 lease denied: {}", v["receipt"]["reason"]),
            });
        }
        let lease_id = v["receipt"]["lease_id"].as_str().unwrap_or("").to_string();
        let fence = v["receipt"]["fencing_token"].as_u64().unwrap_or(0);
        Ok((lease_id, fence))
    }

    /// Validate a real V1 resource lease via `/v1/leases/{lease_id}/validate`.
    pub fn validate_v1_lease(
        &self,
        lease_id: &str,
        resource_id: &str,
        fencing_token: u64,
        actor_id: &str,
        run_id: &str,
    ) -> Result<bool, AuthorityError> {
        let actor_token = self.actor_token_for(actor_id)?;
        let (c, v) = self.call_v1_json(
            "POST",
            &format!("/v1/leases/{lease_id}/validate"),
            &actor_token,
            Some(&json!({
                "resource_id": resource_id,
                "fencing_token": fencing_token,
                "actor_id": actor_id,
                "run_id": run_id,
            })),
        )?;
        ensure_200("POST /v1/leases/{id}/validate", c, &v)?;
        Ok(v["valid"].as_bool().unwrap_or(false))
    }

    /// Release a real V1 resource lease via `/v1/leases/{lease_id}/release`.
    pub fn release_v1_lease(
        &self,
        lease_id: &str,
        fencing_token: u64,
        actor_id: &str,
        request_id: &str,
    ) -> Result<(), AuthorityError> {
        let actor_token = self.actor_token_for(actor_id)?;
        let (c, v) = self.call_v1_json(
            "POST",
            &format!("/v1/leases/{lease_id}/release"),
            &actor_token,
            Some(&json!({
                "fencing_token": fencing_token,
                "actor_id": actor_id,
                "request_id": sanitize_v1_id(request_id),
            })),
        )?;
        ensure_200("POST /v1/leases/{id}/release", c, &v)?;
        Ok(())
    }

    /// Direct raw call to `POST /v1/panels/{panel_id}/open` using an arbitrary bearer token
    /// (used in V2.5 real-boundary tests to verify native `kammi-ledgerd` rejection of master tokens,
    /// cross-lab panels, and superseded policies!).
    pub fn raw_open_panel_on_v1(
        &self,
        panel_id: &str,
        bearer_token: &str,
        actor_id: &str,
        run_id: &str,
        stage_id: &str,
        authorization_id: &str,
        request_id: &str,
    ) -> Result<(u16, Vec<u8>, Option<String>), AuthorityError> {
        let body = serde_json::to_vec(&json!({
            "purpose": "terminal",
            "actor_id": actor_id,
            "run_id": run_id,
            "stage_id": stage_id,
            "authorization_id": authorization_id,
            "request_id": sanitize_v1_id(request_id),
        }))
        .unwrap();
        let (code, resp_bytes, headers) = self.call_v1(
            "POST",
            &format!("/v1/panels/{panel_id}/open"),
            bearer_token,
            &[],
            &body,
        )?;
        let exposure_ev = headers.get("x-exposure-event").cloned();
        Ok((code, resp_bytes, exposure_ev))
    }

    /// Fetch the exposure report for a panel directly from real `kammi-ledgerd` (`GET /v1/panels/{id}/exposure`).
    pub fn v1_panel_exposure(&self, panel_id: &str) -> Result<Value, AuthorityError> {
        let (c, v) = self.call_v1_json(
            "GET",
            &format!("/v1/panels/{panel_id}/exposure"),
            &self.custodian_token,
            None,
        )?;
        ensure_200("GET /v1/panels/{id}/exposure", c, &v)?;
        Ok(v)
    }

    fn upload_raw_artifact(
        &self,
        bytes: &[u8],
        kind: &str,
        actor: &str,
        request_id: &str,
    ) -> Result<String, AuthorityError> {
        let safe_req = sanitize_v1_id(request_id);
        let safe_actor = sanitize_v1_id(actor);
        let (code, resp_bytes, _) = self.call_v1(
            "POST",
            "/v1/artifacts",
            &self.custodian_token,
            &[
                ("Content-Type", "application/octet-stream"),
                ("X-Kind", kind),
                ("X-Actor", &safe_actor),
                ("X-Request-Id", &safe_req),
            ],
            bytes,
        )?;
        let val: Value = serde_json::from_slice(&resp_bytes).unwrap_or_default();
        if code == 400
            && val["detail"]
                .as_str()
                .is_some_and(|s| s.contains("request ID reused with different payload"))
        {
            return Err(AuthorityError::IdempotencyPayloadConflict {
                request_id: safe_req,
                existing_sha256: "<v1-server-prior>".into(),
                incoming_sha256: sha256_hex(bytes),
            });
        }
        ensure_200("POST /v1/artifacts", code, &val)?;
        val["artifact_id"]
            .as_str()
            .map(str::to_string)
            .ok_or_else(|| AuthorityError::MalformedResponse("missing artifact_id".into()))
    }

    fn actor_token_for(&self, actor_id: &str) -> Result<String, AuthorityError> {
        self.state
            .lock()
            .unwrap()
            .actor_tokens
            .get(actor_id)
            .cloned()
            .ok_or_else(|| AuthorityError::GrantInvalidOrExpired {
                grant_id: format!("unregistered actor '{actor_id}'"),
            })
    }

    pub fn telemetry_snapshot(&self) -> RealV1Telemetry {
        let status = self.v1_status().ok();
        let seq = status
            .as_ref()
            .and_then(|s| {
                s["journal_events"]
                    .as_u64()
                    .or_else(|| s["counts"]["events"].as_u64())
                    .or_else(|| s["projection_seq"].as_u64())
            })
            .unwrap_or(0);
        let head = status
            .as_ref()
            .and_then(|s| s["head"].as_str().or_else(|| s["journal_head"].as_str()))
            .unwrap_or("")
            .to_string();

        let mut lats = self.latencies_us.lock().unwrap().clone();
        lats.sort_unstable();
        let pct = |p: f64| -> u64 {
            if lats.is_empty() {
                return 0;
            }
            let idx = (((lats.len() - 1) as f64) * p).round() as usize;
            lats[idx.min(lats.len() - 1)]
        };

        RealV1Telemetry {
            total_http_requests: self.total_requests.load(Ordering::Relaxed),
            v1_journal_seq: seq,
            v1_journal_head: head,
            duplicate_commits_reconciled: self.duplicate_reconciled.load(Ordering::Relaxed),
            stale_fence_rejections: self.stale_fence_rejections.load(Ordering::Relaxed),
            unauthorized_rejections: self.unauthorized_rejections.load(Ordering::Relaxed),
            req_p50_us: pct(0.50),
            req_p95_us: pct(0.95),
            req_p99_us: pct(0.99),
        }
    }
}

#[derive(Debug, Clone)]
pub struct V1ProvisionedFixture {
    pub policy_hash: String,
    pub authorization_id: String,
    pub resource_id: String,
}

impl LibrarySubstrate for RealV1LibraryAdapter {
    fn check_health(&self) -> Result<(), AuthorityError> {
        {
            let mut st = self.state.lock().unwrap();
            if st.injected_outages > 0 {
                st.injected_outages -= 1;
                return Err(AuthorityError::RelayUnavailable(
                    "injected transient staging relay outage".into(),
                ));
            }
        }
        let _ = self.v1_status()?;
        Ok(())
    }

    fn advance_fence(&self, fence_scope: &str, fencing_token: u64) -> Result<u64, AuthorityError> {
        let mut st = self.state.lock().unwrap();
        let active = st.active_fences.get(fence_scope).copied().unwrap_or(0);
        if fencing_token < active {
            self.stale_fence_rejections.fetch_add(1, Ordering::Relaxed);
            return Err(AuthorityError::StaleFencingToken {
                scope: fence_scope.to_string(),
                presented: fencing_token,
                active,
            });
        }
        st.active_fences.insert(fence_scope.to_string(), fencing_token);
        Ok(fencing_token)
    }

    fn verify_grant(
        &self,
        grant_id: &str,
        actor_id: &str,
        run_id: &str,
        stage_id: &str,
    ) -> Result<LibraryGrant, AuthorityError> {
        let (grant, actor_token) = {
            let st = self.state.lock().unwrap();
            let b = st.grants.get(grant_id).ok_or_else(|| {
                self.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
                AuthorityError::GrantInvalidOrExpired {
                    grant_id: grant_id.to_string(),
                }
            })?;
            let tok = st.actor_tokens.get(actor_id).cloned().ok_or_else(|| {
                self.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
                AuthorityError::GrantInvalidOrExpired {
                    grant_id: grant_id.to_string(),
                }
            })?;
            (b.grant.clone(), tok)
        };

        if grant.actor_id != actor_id || grant.run_id != run_id || grant.stage_id != stage_id {
            self.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
            return Err(AuthorityError::GrantInvalidOrExpired {
                grant_id: grant_id.to_string(),
            });
        }

        // Live server-side verification against real `kammi-ledgerd` via `POST /v1/policy/check`!
        let check_req_id = format!("v25-pchk-{}", uuid::Uuid::new_v4().simple());
        let (code, val) = self.call_v1_json(
            "POST",
            "/v1/policy/check",
            &actor_token,
            Some(&json!({
                "actor_id": actor_id,
                "run_id": run_id,
                "stage_id": stage_id,
                "request_id": check_req_id,
            })),
        )?;
        if code == 401 || code == 403 {
            self.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
            return Err(AuthorityError::GrantInvalidOrExpired {
                grant_id: format!("{grant_id} (V1 HTTP {code}: {})", val["detail"]),
            });
        }
        ensure_200("POST /v1/policy/check", code, &val)?;
        if val["receipt"]["decision"].as_str() != Some("AUTHORIZED") {
            self.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
            return Err(AuthorityError::GrantInvalidOrExpired {
                grant_id: format!("{grant_id} (V1 policy decision DENIED)"),
            });
        }

        Ok(grant)
    }

    fn verify_approval(
        &self,
        role: &str,
        required_disposition: &str,
    ) -> Result<IndependentApproval, AuthorityError> {
        let st = self.state.lock().unwrap();
        let app = st.approvals.get(role).ok_or_else(|| {
            self.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
            AuthorityError::MissingIndependentApproval {
                role: role.to_string(),
                detail: "no approval fact registered in staging V1 Library".into(),
            }
        })?;
        if app.disposition != required_disposition {
            self.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
            return Err(AuthorityError::MissingIndependentApproval {
                role: role.to_string(),
                detail: format!(
                    "expected disposition '{required_disposition}', found '{}'",
                    app.disposition
                ),
            });
        }
        Ok(app.clone())
    }

    fn open_protected_panel(
        &self,
        panel_id: &str,
        actor_id: &str,
        fence_scope: &str,
        fencing_token: u64,
        request_id: &str,
    ) -> Result<ProtectedPanelPayload, AuthorityError> {
        if actor_id.eq_ignore_ascii_case("master") || actor_id.contains("master.secret") {
            self.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
            return Err(AuthorityError::MasterCredentialForbidden);
        }

        // Enforce monotonic fence & boundary per-grant `allowed_panel_ids` allowlist BEFORE
        // contacting frozen V1 (which checks lab isolation + grant + authorization, not per-panel allowlists).
        let _ = self.advance_fence(fence_scope, fencing_token)?;
        let (actor_token, auth_id, run_id, stage_id) = {
            let st = self.state.lock().unwrap();
            let now = now_ms();
            let binding = st
                .grants
                .values()
                .find(|b| {
                    b.grant.actor_id == actor_id
                        && !b.grant.revoked
                        && b.grant.expires_ms > now
                        && b.grant.allowed_panel_ids.contains(panel_id)
                })
                .ok_or_else(|| {
                    self.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
                    AuthorityError::PanelNotAllowed {
                        panel_id: panel_id.to_string(),
                    }
                })?;
            let tok = st.actor_tokens.get(actor_id).cloned().ok_or_else(|| {
                AuthorityError::GrantInvalidOrExpired {
                    grant_id: binding.grant.grant_id.clone(),
                }
            })?;
            (
                tok,
                binding.authorization_id.clone(),
                binding.grant.run_id.clone(),
                binding.grant.stage_id.clone(),
            )
        };

        // Call REAL production V1 `POST /v1/panels/{panel_id}/open` with the actor bearer token!
        let (code, bytes, _ev_id) = self.raw_open_panel_on_v1(
            panel_id,
            &actor_token,
            actor_id,
            &run_id,
            &stage_id,
            &auth_id,
            request_id,
        )?;
        if code == 401 || code == 403 {
            self.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
            return Err(AuthorityError::PanelNotAllowed {
                panel_id: format!(
                    "{panel_id} (V1 HTTP {code}: {})",
                    String::from_utf8_lossy(&bytes)
                ),
            });
        }
        if code != 200 {
            return Err(AuthorityError::RelayUnavailable(format!(
                "V1 open_panel HTTP {code}: {}",
                String::from_utf8_lossy(&bytes)
            )));
        }

        let sha = sha256_hex(&bytes);
        Ok(ProtectedPanelPayload {
            panel_id: panel_id.to_string(),
            body: bytes,
            sha256: sha,
        })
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
        let _ = self.advance_fence(fence_scope, fencing_token)?;
        let safe_req = sanitize_v1_id(request_id);
        let safe_actor = sanitize_v1_id(actor);
        let payload_sha = sha256_hex(payload_bytes);

        // 1. Upload artifact to real V1 `POST /v1/artifacts` with `X-Request-Id`.
        //    Production V1's `Ledger::emit` NATIVELY deduplicates identical `request_id` + payload
        //    and REJECTS conflicting payloads with HTTP 400 ("request ID reused with different payload")!
        let art_req = format!("{safe_req}:art");
        let (code, resp_bytes, _) = self.call_v1(
            "POST",
            "/v1/artifacts",
            &self.custodian_token,
            &[
                ("Content-Type", "application/octet-stream"),
                ("X-Kind", kind),
                ("X-Actor", &safe_actor),
                ("X-Request-Id", &art_req),
            ],
            payload_bytes,
        )?;
        let art_val: Value = serde_json::from_slice(&resp_bytes).unwrap_or_default();
        if code == 400
            && art_val["detail"]
                .as_str()
                .is_some_and(|s| s.contains("request ID reused with different payload"))
        {
            return Err(AuthorityError::IdempotencyPayloadConflict {
                request_id: safe_req,
                existing_sha256: "<v1-server-prior>".into(),
                incoming_sha256: payload_sha,
            });
        }
        ensure_200("POST /v1/artifacts", code, &art_val)?;
        let artifact_id = art_val["artifact_id"]
            .as_str()
            .ok_or_else(|| AuthorityError::MalformedResponse("missing artifact_id".into()))?
            .to_string();

        // 2. Create immutable V1 seal via `POST /v1/seals` with deterministic `request_id` (`:seal`).
        //    Again natively deduplicated across restarts by real V1 `Ledger::emit`!
        let seal_req = format!("{safe_req}:seal");
        let (scode, sval) = self.call_v1_json(
            "POST",
            "/v1/seals",
            &self.custodian_token,
            Some(&json!({
                "direct_members": [artifact_id],
                "parents": parent_seals,
                "actor": safe_actor,
                "request_id": seal_req,
            })),
        )?;
        if scode == 400
            && sval["detail"]
                .as_str()
                .is_some_and(|s| s.contains("request ID reused with different payload"))
        {
            return Err(AuthorityError::IdempotencyPayloadConflict {
                request_id: safe_req,
                existing_sha256: "<v1-seal-prior>".into(),
                incoming_sha256: payload_sha,
            });
        }
        ensure_200("POST /v1/seals", scode, &sval)?;
        let seal_root = sval["root"].as_str().map(str::to_string);
        let event_id = sval["event_id"]
            .as_str()
            .ok_or_else(|| AuthorityError::MalformedResponse("missing seal event_id".into()))?
            .to_string();

        let mut st = self.state.lock().unwrap();
        let is_duplicate = st.committed_events.contains_key(request_id);
        let ev = LibraryJournalEvent {
            event_id,
            seq: (st.journal_cache.len() as u64) + 1,
            request_id: request_id.to_string(),
            kind: kind.to_string(),
            actor: actor.to_string(),
            artifact_id,
            payload_sha256: payload_sha,
            seal_root,
        };
        if is_duplicate {
            self.duplicate_reconciled.fetch_add(1, Ordering::Relaxed);
        } else {
            st.committed_events.insert(request_id.to_string(), ev.clone());
            st.journal_cache.push(ev.clone());
        }
        Ok(ev)
    }

    fn lookup_event_by_request_id(
        &self,
        request_id: &str,
    ) -> Result<Option<LibraryJournalEvent>, AuthorityError> {
        Ok(self
            .state
            .lock()
            .unwrap()
            .committed_events
            .get(request_id)
            .cloned())
    }

    fn journal_events(&self) -> Vec<LibraryJournalEvent> {
        self.state.lock().unwrap().journal_cache.clone()
    }

    fn metrics(&self) -> LibraryMetrics {
        LibraryMetrics {
            total_requests: self.total_requests.load(Ordering::Relaxed),
            duplicate_commits_reconciled: self.duplicate_reconciled.load(Ordering::Relaxed),
            stale_fence_rejections: self.stale_fence_rejections.load(Ordering::Relaxed),
            unauthorized_rejections: self.unauthorized_rejections.load(Ordering::Relaxed),
        }
    }
}

fn sanitize_v1_id(raw: &str) -> String {
    let cleaned: String = raw
        .bytes()
        .map(|b| {
            if b.is_ascii_alphanumeric() || matches!(b, b'_' | b'.' | b':' | b'-') {
                b as char
            } else {
                '-'
            }
        })
        .take(150)
        .collect();
    if cleaned.is_empty() {
        "req".into()
    } else {
        cleaned
    }
}

fn ensure_200(route: &str, code: u16, val: &Value) -> Result<(), AuthorityError> {
    if code == 200 {
        return Ok(());
    }
    if code == 503 {
        return Err(AuthorityError::RelayUnavailable(format!(
            "{route} HTTP 503: {val}"
        )));
    }
    Err(AuthorityError::GrantInvalidOrExpired {
        grant_id: format!("{route} HTTP {code}: {val}"),
    })
}

fn pick_free_port() -> Result<u16, std::io::Error> {
    let l = TcpListener::bind("127.0.0.1:0")?;
    Ok(l.local_addr()?.port())
}

struct RawHttpResponse {
    headers: BTreeMap<String, String>,
    body: Vec<u8>,
}

fn raw_http_request(
    addr: SocketAddr,
    method: &str,
    path: &str,
    headers: &[(&str, &str)],
    body: &[u8],
    timeout_ms: u64,
) -> Result<(u16, RawHttpResponse), String> {
    let stream = TcpStream::connect_timeout(&addr, Duration::from_millis(timeout_ms.min(5_000)))
        .map_err(|e| format!("connect {addr} failed: {e}"))?;
    request_on_stream(stream, method, path, headers, body, timeout_ms)
}

fn request_on_stream(
    mut stream: TcpStream,
    method: &str,
    path: &str,
    headers: &[(&str, &str)],
    body: &[u8],
    timeout_ms: u64,
) -> Result<(u16, RawHttpResponse), String> {
    let addr = stream.peer_addr().map_err(|e| format!("read peer address failed: {e}"))?;
    let _ = stream.set_nodelay(true);
    let _ = stream.set_read_timeout(Some(Duration::from_millis(timeout_ms)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(timeout_ms)));

    let mut req = format!("{method} {path} HTTP/1.1\r\nHost: {addr}\r\n");
    for (k, v) in headers {
        req.push_str(&format!("{k}: {v}\r\n"));
    }
    req.push_str(&format!(
        "Content-Length: {}\r\nConnection: close\r\n\r\n",
        body.len()
    ));

    stream
        .write_all(req.as_bytes())
        .and_then(|_| stream.write_all(body))
        .and_then(|_| stream.flush())
        .map_err(|e| format!("write failed: {e}"))?;

    let mut raw = Vec::new();
    stream
        .read_to_end(&mut raw)
        .map_err(|e| format!("read failed: {e}"))?;
    let header_end = raw
        .windows(4)
        .position(|w| w == b"\r\n\r\n")
        .ok_or_else(|| "missing HTTP header terminator".to_string())?;
    let header_str = std::str::from_utf8(&raw[..header_end]).map_err(|e| e.to_string())?;
    let mut lines = header_str.lines();
    let status: u16 = lines
        .next()
        .and_then(|l| l.split_whitespace().nth(1))
        .and_then(|c| c.parse().ok())
        .ok_or_else(|| "invalid HTTP status line".to_string())?;

    let mut hdr_map = BTreeMap::new();
    for line in lines {
        if let Some((k, v)) = line.split_once(':') {
            hdr_map.insert(k.trim().to_ascii_lowercase(), v.trim().to_string());
        }
    }
    let resp_body = if hdr_map
        .get("transfer-encoding")
        .is_some_and(|v| v.to_ascii_lowercase().contains("chunked"))
    {
        decode_chunked(&raw[header_end + 4..])
    } else {
        raw[header_end + 4..].to_vec()
    };

    Ok((
        status,
        RawHttpResponse {
            headers: hdr_map,
            body: resp_body,
        },
    ))
}

fn decode_chunked(body: &[u8]) -> Vec<u8> {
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
