//! Kammi Live Library — synthetic end-to-end qualification.
//!
//! Runs a *separate* gateway (default 127.0.0.1:4198) built from the live-library source against a
//! synthetic corpus, a scratch hybrid store, the real EmbeddingGemma model, and a scratch V03
//! `kammid` (default 127.0.0.1:4199) with synthetic tokens. It never touches the permanent gateway
//! (4196), the live V02 Library (4193), real research files, or any real credential.
//!
//! Every secret it handles is a synthetic token generated for this run (or by the qualification
//! gateway into its scratch data dir); tokens are held in memory, never printed or recorded.

use std::collections::{BTreeMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use anyhow::{anyhow, bail, Context, Result};
use rand::RngCore;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

// ---------------------------------------------------------------------------------------------
// configuration
// ---------------------------------------------------------------------------------------------

struct Cfg {
    gateway_exe: PathBuf,
    kammid_exe: PathBuf,
    scratch: PathBuf,
    qual_root: PathBuf,
    repo_root: PathBuf,
    model_dir: PathBuf,
    port: u16,
    v3_port: u16,
    receipt: PathBuf,
    seed_docs: usize,
}

fn parse() -> Result<Cfg> {
    let mut m: BTreeMap<String, String> = BTreeMap::new();
    let mut it = std::env::args().skip(1);
    while let Some(k) = it.next() {
        let v = it.next().ok_or_else(|| anyhow!("missing value for {k}"))?;
        m.insert(k.trim_start_matches("--").to_string(), v);
    }
    let get = |k: &str| m.get(k).cloned().ok_or_else(|| anyhow!("--{k} is required"));
    Ok(Cfg {
        gateway_exe: PathBuf::from(get("gateway-exe")?),
        kammid_exe: PathBuf::from(get("kammid-exe")?),
        scratch: PathBuf::from(get("scratch")?),
        qual_root: PathBuf::from(get("qual-root")?),
        repo_root: PathBuf::from(m.get("repo-root").cloned().unwrap_or_else(|| r"C:\code land\clean-rust".into())),
        model_dir: PathBuf::from(m.get("model-dir").cloned().unwrap_or_else(|| r"D:\phoenix-models\embeddinggemma-300m-ONNX".into())),
        port: m.get("port").map(|s| s.parse()).transpose()?.unwrap_or(4198),
        v3_port: m.get("v3-port").map(|s| s.parse()).transpose()?.unwrap_or(4199),
        receipt: PathBuf::from(get("receipt")?),
        seed_docs: m.get("seed-docs").map(|s| s.parse()).transpose()?.unwrap_or(120),
    })
}

// ---------------------------------------------------------------------------------------------
// helpers
// ---------------------------------------------------------------------------------------------

fn now_ms() -> i64 {
    chrono::Utc::now().timestamp_millis()
}

fn sha256_file(p: &Path) -> Result<String> {
    let mut h = Sha256::new();
    h.update(fs::read(p)?);
    Ok(format!("{:x}", h.finalize()))
}

fn synthetic_token() -> String {
    let mut b = [0u8; 32];
    rand::thread_rng().fill_bytes(&mut b);
    b.iter().map(|x| format!("{x:02x}")).collect()
}

fn port_free(port: u16) -> bool {
    std::net::TcpListener::bind(("127.0.0.1", port)).is_ok()
}

fn is_plain_dir(p: &Path) -> bool {
    fs::symlink_metadata(p)
        .map(|m| m.is_dir() && !m.file_type().is_symlink())
        .unwrap_or(false)
}

/// Body text with an exact-match marker; long enough to yield real spans.
fn doc_body(title: &str, marker: &str, salt: usize) -> String {
    let filler = [
        "The synthetic qualification corpus exercises live indexing of research notes.",
        "Each paragraph describes a fictional measurement so that spans exceed the minimum size.",
        "Results here are synthetic and carry no scientific authority or verification status.",
        "Debounced filesystem events should make this note discoverable within seconds.",
    ];
    let mut s = format!("# {title}\n\n## Overview\n\n");
    for i in 0..3 {
        s.push_str(&format!(
            "{} Marker {marker} appears in paragraph {i}. {}\n\n",
            filler[(salt + i) % filler.len()],
            filler[(salt + i + 1) % filler.len()]
        ));
    }
    s.push_str(&format!(
        "## Details\n\nThe distinctive token {marker} identifies this synthetic note. {}\n",
        filler[salt % filler.len()]
    ));
    s
}

struct Check {
    name: String,
    pass: bool,
    detail: Value,
}

#[derive(Default)]
struct Report {
    checks: Vec<Check>,
    metrics: BTreeMap<String, Value>,
}

impl Report {
    fn check(&mut self, name: &str, pass: bool, detail: Value) {
        println!("[{}] {name} {}", if pass { "PASS" } else { "FAIL" }, detail);
        self.checks.push(Check {
            name: name.to_string(),
            pass,
            detail,
        });
    }
    fn metric(&mut self, k: &str, v: Value) {
        println!("  metric {k} = {v}");
        self.metrics.insert(k.to_string(), v);
    }
}

fn stats(mut v: Vec<f64>) -> Value {
    if v.is_empty() {
        return json!({"samples": 0});
    }
    v.sort_by(|a, b| a.total_cmp(b));
    let pick = |p: f64| v[(((v.len() - 1) as f64) * p).round() as usize];
    json!({
        "samples": v.len(),
        "min_ms": v[0],
        "p50_ms": pick(0.5),
        "p95_ms": pick(0.95),
        "max_ms": v[v.len() - 1],
    })
}

// ---------------------------------------------------------------------------------------------
// process resource sampling (Windows)
// ---------------------------------------------------------------------------------------------

#[cfg(windows)]
fn sample_process(pid: u32) -> Option<(u64, u64)> {
    use windows_sys::Win32::Foundation::{CloseHandle, FILETIME};
    use windows_sys::Win32::System::ProcessStatus::{K32GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS};
    use windows_sys::Win32::System::Threading::{GetProcessTimes, OpenProcess, PROCESS_QUERY_LIMITED_INFORMATION};
    // SAFETY: plain Win32 queries with correctly sized out-parameters; handle closed below.
    unsafe {
        let h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
        if h == 0 {
            return None;
        }
        let mut pmc: PROCESS_MEMORY_COUNTERS = std::mem::zeroed();
        pmc.cb = std::mem::size_of::<PROCESS_MEMORY_COUNTERS>() as u32;
        let ws = if K32GetProcessMemoryInfo(h, &mut pmc, pmc.cb) != 0 {
            pmc.WorkingSetSize as u64
        } else {
            0
        };
        let (mut c, mut e, mut k, mut u): (FILETIME, FILETIME, FILETIME, FILETIME) =
            (std::mem::zeroed(), std::mem::zeroed(), std::mem::zeroed(), std::mem::zeroed());
        let cpu = if GetProcessTimes(h, &mut c, &mut e, &mut k, &mut u) != 0 {
            let f = |t: FILETIME| (((t.dwHighDateTime as u64) << 32) | t.dwLowDateTime as u64) / 10_000;
            f(k) + f(u)
        } else {
            0
        };
        CloseHandle(h);
        Some((ws, cpu))
    }
}

#[cfg(not(windows))]
fn sample_process(_pid: u32) -> Option<(u64, u64)> {
    None
}

#[derive(Clone, Copy)]
struct Sample {
    t_ms: i64,
    ws: u64,
    cpu_ms: u64,
}

struct Sampler {
    pid: Arc<AtomicU64>,
    samples: Arc<Mutex<Vec<Sample>>>,
    stop: Arc<AtomicBool>,
}

impl Sampler {
    fn start() -> Self {
        let s = Sampler {
            pid: Arc::new(AtomicU64::new(0)),
            samples: Arc::new(Mutex::new(Vec::new())),
            stop: Arc::new(AtomicBool::new(false)),
        };
        let (pid, samples, stop) = (Arc::clone(&s.pid), Arc::clone(&s.samples), Arc::clone(&s.stop));
        std::thread::spawn(move || {
            while !stop.load(Ordering::Acquire) {
                let p = pid.load(Ordering::Acquire) as u32;
                if p != 0 {
                    if let Some((ws, cpu)) = sample_process(p) {
                        samples.lock().unwrap().push(Sample { t_ms: now_ms(), ws, cpu_ms: cpu });
                    }
                }
                std::thread::sleep(Duration::from_millis(500));
            }
        });
        s
    }
    fn set_pid(&self, pid: u32) {
        self.pid.store(pid as u64, Ordering::Release);
    }
    /// CPU % (of one core) and peak/mean working set between two instants.
    fn window(&self, from_ms: i64, to_ms: i64) -> Value {
        let v: Vec<Sample> = self
            .samples
            .lock()
            .unwrap()
            .iter()
            .copied()
            .filter(|s| s.t_ms >= from_ms && s.t_ms <= to_ms)
            .collect();
        if v.len() < 2 {
            return json!({"samples": v.len()});
        }
        // CPU counters restart with each process; only use monotone pairs.
        let mut cpu = 0u64;
        for w in v.windows(2) {
            if w[1].cpu_ms >= w[0].cpu_ms {
                cpu += w[1].cpu_ms - w[0].cpu_ms;
            }
        }
        let span = (v[v.len() - 1].t_ms - v[0].t_ms).max(1) as f64;
        let peak = v.iter().map(|s| s.ws).max().unwrap_or(0);
        let mean = v.iter().map(|s| s.ws as f64).sum::<f64>() / v.len() as f64;
        json!({
            "samples": v.len(),
            "window_ms": span,
            "cpu_ms": cpu,
            "cpu_percent_of_one_core": (cpu as f64 / span) * 100.0,
            "peak_working_set_mb": peak as f64 / 1048576.0,
            "mean_working_set_mb": mean / 1048576.0,
        })
    }
}

// ---------------------------------------------------------------------------------------------
// clients
// ---------------------------------------------------------------------------------------------

struct Gateway {
    base: String,
    http: reqwest::Client,
    admin_token: String,
    read_token: String,
}

impl Gateway {
    async fn mcp(&self, tool: &str, args: Value) -> Result<Value> {
        let body = json!({"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":tool,"arguments":args}});
        let v: Value = self
            .http
            .post(format!("{}/mcp/library/v1", self.base))
            .bearer_auth(&self.read_token)
            .json(&body)
            .send()
            .await?
            .json()
            .await?;
        Ok(v)
    }

    async fn lexical_hits(&self, q: &str) -> Result<Vec<(String, String)>> {
        let v = self
            .mcp("library_search", json!({"query": q, "source": "artifacts", "limit": 20}))
            .await?;
        let hits = v["result"]["structuredContent"]["artifact_hits"]
            .as_array()
            .cloned()
            .unwrap_or_default();
        Ok(hits
            .iter()
            .map(|h| {
                (
                    h["rel_path"].as_str().unwrap_or("").to_string(),
                    h["artifact_id"].as_str().unwrap_or("").to_string(),
                )
            })
            .collect())
    }

    async fn hybrid(&self, q: &str) -> Result<Value> {
        let v = self
            .mcp("library_search_hybrid_exp", json!({"query": q, "limit": 10, "fallback_fts5": false}))
            .await?;
        Ok(v["result"]["structuredContent"].clone())
    }

    async fn status(&self) -> Result<Value> {
        Ok(self
            .http
            .get(format!("{}/admin/library/live/status", self.base))
            .bearer_auth(&self.admin_token)
            .send()
            .await?
            .json()
            .await?)
    }

    async fn admin_post(&self, path: &str, body: Value) -> Result<reqwest::StatusCode> {
        Ok(self
            .http
            .post(format!("{}/admin/library/live/{path}", self.base))
            .bearer_auth(&self.admin_token)
            .json(&body)
            .send()
            .await?
            .status())
    }

    async fn freshness(&self, artifact_id: &str) -> Result<Value> {
        Ok(self
            .http
            .get(format!("{}/admin/library/live/freshness/{artifact_id}", self.base))
            .bearer_auth(&self.admin_token)
            .send()
            .await?
            .json()
            .await?)
    }
}

async fn wait_until<F, Fut>(timeout: Duration, poll: Duration, mut f: F) -> Option<Duration>
where
    F: FnMut() -> Fut,
    Fut: std::future::Future<Output = bool>,
{
    let t0 = Instant::now();
    while t0.elapsed() < timeout {
        if f().await {
            return Some(t0.elapsed());
        }
        tokio::time::sleep(poll).await;
    }
    None
}

fn rel_of(cfg: &Cfg, p: &Path) -> String {
    p.strip_prefix(&cfg.qual_root)
        .unwrap()
        .to_string_lossy()
        .replace('\\', "/")
}

/// Repository-relative path, as the hybrid generation reports `rel_path`.
fn repo_rel_of(cfg: &Cfg, p: &Path) -> String {
    p.strip_prefix(&cfg.repo_root)
        .unwrap()
        .to_string_lossy()
        .replace('\\', "/")
}

async fn lexical_has(gw: &Gateway, marker: &str, rel: &str) -> bool {
    gw.lexical_hits(marker)
        .await
        .map(|h| h.iter().any(|(r, _)| r == rel))
        .unwrap_or(false)
}

async fn lexical_count(gw: &Gateway, marker: &str) -> usize {
    gw.lexical_hits(marker).await.map(|h| h.len()).unwrap_or(usize::MAX)
}

async fn hybrid_has(gw: &Gateway, marker: &str, repo_rel: &str) -> bool {
    gw.hybrid(marker)
        .await
        .map(|v| {
            v["hits"]
                .as_array()
                .map(|a| a.iter().any(|h| h["rel_path"].as_str() == Some(repo_rel)))
                .unwrap_or(false)
        })
        .unwrap_or(false)
}

/// Write, measure, and wait until a marker is lexically searchable at `rel`.
async fn write_and_measure(gw: &Gateway, path: &Path, rel: &str, body: &str, marker: &str) -> Option<f64> {
    fs::create_dir_all(path.parent().unwrap()).ok()?;
    fs::write(path, body).ok()?;
    let t0 = Instant::now();
    wait_until(Duration::from_secs(20), Duration::from_millis(20), || lexical_has(gw, marker, rel)).await?;
    Some(t0.elapsed().as_secs_f64() * 1000.0)
}

// ---------------------------------------------------------------------------------------------
// processes
// ---------------------------------------------------------------------------------------------

struct Procs {
    gateway: Option<Child>,
    kammid: Option<Child>,
}

impl Procs {
    fn kill_gateway(&mut self) {
        if let Some(mut c) = self.gateway.take() {
            let _ = c.kill(); // TerminateProcess: a hard crash, no graceful shutdown
            let _ = c.wait();
        }
    }
    fn kill_all(&mut self) {
        self.kill_gateway();
        if let Some(mut c) = self.kammid.take() {
            let _ = c.kill();
            let _ = c.wait();
        }
    }
}

impl Drop for Procs {
    fn drop(&mut self) {
        self.kill_all();
    }
}

fn gateway_args(cfg: &Cfg, reconcile_on_start: bool) -> Vec<String> {
    let data = cfg.scratch.join("gateway-data");
    let mut a: Vec<String> = vec![
        "--bind".into(),
        format!("127.0.0.1:{}", cfg.port),
        "--data-dir".into(),
        data.to_string_lossy().into(),
        "--public-origin".into(),
        format!("http://127.0.0.1:{}", cfg.port),
        "--library-root".into(),
        format!("qualification={}", cfg.qual_root.display()),
        "--no-default-phoenix-vault".into(),
        "--v3-endpoint".into(),
        format!("http://127.0.0.1:{}/mcp", cfg.v3_port),
        "--v3-token-file".into(),
        cfg.scratch.join("v3-tokens").join("workers").join("qual-live-agent.token").to_string_lossy().into(),
        "--enable-hybrid-runtime-exp".into(),
        "--hybrid-store-dir".into(),
        cfg.scratch.join("hybrid-store").to_string_lossy().into(),
        "--hybrid-model-dir".into(),
        cfg.model_dir.to_string_lossy().into(),
        "--live-repo-root".into(),
        cfg.repo_root.to_string_lossy().into(),
        "--live-no-bootstrap-generations".into(),
        "--log-file".into(),
        cfg.scratch.join("gateway.log").to_string_lossy().into(),
    ];
    if !reconcile_on_start {
        a.push("--live-no-reconcile-on-start".into());
    }
    a
}

async fn start_gateway(cfg: &Cfg, procs: &mut Procs, sampler: &Sampler, reconcile_on_start: bool) -> Result<u32> {
    let child = Command::new(&cfg.gateway_exe)
        .args(gateway_args(cfg, reconcile_on_start))
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .context("spawn qualification gateway")?;
    let pid = child.id();
    procs.gateway = Some(child);
    sampler.set_pid(pid);
    let http = reqwest::Client::builder().no_proxy().build()?;
    let base = format!("http://127.0.0.1:{}", cfg.port);
    let ok = wait_until(Duration::from_secs(60), Duration::from_millis(100), || {
        let http = http.clone();
        let base = base.clone();
        async move {
            http.get(format!("{base}/health"))
                .send()
                .await
                .ok()
                .map(|r| r.status().is_success())
                .unwrap_or(false)
        }
    })
    .await;
    if ok.is_none() {
        bail!("qualification gateway did not become healthy");
    }
    Ok(pid)
}

fn start_kammid(cfg: &Cfg, procs: &mut Procs) -> Result<()> {
    let tok = cfg.scratch.join("v3-tokens");
    let workers = tok.join("workers");
    fs::create_dir_all(&workers)?;
    fs::write(workers.join("qual-live-agent.token"), synthetic_token())?;
    fs::write(tok.join("custody.token"), synthetic_token())?;
    let data = cfg.scratch.join("v3-data");
    fs::create_dir_all(&data)?;
    let child = Command::new(&cfg.kammid_exe)
        .args([
            "--data-dir",
            &data.to_string_lossy(),
            "--bind",
            &format!("127.0.0.1:{}", cfg.v3_port),
            "--worker-token-dir",
            &workers.to_string_lossy(),
            "--custody-token-file",
            &tok.join("custody.token").to_string_lossy(),
            "--artifact-allowlist-dir",
            &cfg.qual_root.to_string_lossy(),
            "--require-auth",
        ])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(fs::File::create(cfg.scratch.join("kammid.log"))?)
        .spawn()
        .context("spawn scratch V03 kammid")?;
    procs.kammid = Some(child);
    let t0 = Instant::now();
    while t0.elapsed() < Duration::from_secs(20) {
        if !port_free(cfg.v3_port) {
            return Ok(());
        }
        std::thread::sleep(Duration::from_millis(100));
    }
    bail!("scratch V03 kammid did not start listening")
}

async fn v3_call(http: &reqwest::Client, port: u16, token: &str, tool: &str, args: Value) -> Result<Value> {
    let v: Value = http
        .post(format!("http://127.0.0.1:{port}/mcp"))
        .bearer_auth(token)
        .json(&json!({"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":tool,"arguments":args}}))
        .send()
        .await?
        .json()
        .await?;
    if let Some(e) = v.get("error") {
        bail!("V3 {tool} error: {e}");
    }
    Ok(v["result"]["structuredContent"].clone())
}

// ---------------------------------------------------------------------------------------------
// main
// ---------------------------------------------------------------------------------------------

#[tokio::main(flavor = "multi_thread", worker_threads = 6)]
async fn main() -> Result<()> {
    let cfg = parse()?;
    let started_utc = chrono::Utc::now().to_rfc3339();
    let mut rep = Report::default();
    for p in [cfg.port, cfg.v3_port] {
        if !port_free(p) {
            bail!("port {p} is in use; refusing to run");
        }
    }
    if cfg.qual_root.exists() {
        bail!("qualification root already exists: {}", cfg.qual_root.display());
    }
    if !cfg.qual_root.starts_with(&cfg.repo_root) {
        bail!("qualification root must be inside the repository root (hybrid access policy)");
    }
    fs::create_dir_all(&cfg.scratch)?;
    fs::create_dir_all(&cfg.qual_root)?;
    let gateway_sha = sha256_file(&cfg.gateway_exe)?;
    let kammid_sha = sha256_file(&cfg.kammid_exe)?;
    let sampler = Sampler::start();
    let mut procs = Procs { gateway: None, kammid: None };

    let outcome = run(&cfg, &mut rep, &mut procs, &sampler).await;
    if let Err(e) = &outcome {
        rep.check("harness_completed_without_error", false, json!({"error": format!("{e:#}")}));
    }
    procs.kill_all();
    sampler.stop.store(true, Ordering::Release);

    // cleanup of the synthetic corpus (plain directory only; never follows links)
    let removed = if is_plain_dir(&cfg.qual_root) {
        fs::remove_dir_all(&cfg.qual_root).is_ok()
    } else {
        false
    };
    rep.check("synthetic_corpus_removed", removed && !cfg.qual_root.exists(), json!({}));

    let passed = rep.checks.iter().filter(|c| c.pass).count();
    let failed = rep.checks.len() - passed;
    let receipt = json!({
        "schema": "kammi-live-library.qualification-receipt/v1",
        "status": if failed == 0 { "PASS" } else { "FAIL" },
        "started_utc": started_utc,
        "finished_utc": chrono::Utc::now().to_rfc3339(),
        "synthetic_only": true,
        "review": "ai_only (single automated harness; not human-adjudicated)",
        "authority": "proposed evidence only; qualification of search freshness, not scientific authority",
        "binaries": {
            "kammi_link_gateway_sha256": gateway_sha,
            "scratch_v03_kammid_sha256": kammid_sha,
        },
        "environment": {
            "qualification_gateway": format!("127.0.0.1:{}", cfg.port),
            "scratch_v03": format!("127.0.0.1:{}", cfg.v3_port),
            "permanent_gateway_4196_touched": false,
            "live_v02_4193_touched": false,
            "model_dir": cfg.model_dir,
            "credentials": "synthetic, generated per run, never recorded",
        },
        "configuration": {
            "debounce_ms": 2000, "hybrid_batch_ms": 60000, "reconcile_interval_ms": 900000, "v3_poll_ms": 15000
        },
        "summary": {"checks": rep.checks.len(), "passed": passed, "failed": failed},
        "checks": rep.checks.iter().map(|c| json!({"name": c.name, "pass": c.pass, "detail": c.detail})).collect::<Vec<_>>(),
        "metrics": rep.metrics,
    });
    if let Some(parent) = cfg.receipt.parent() {
        fs::create_dir_all(parent)?;
    }
    if cfg.receipt.exists() {
        bail!("receipt exists (create-new only): {}", cfg.receipt.display());
    }
    fs::write(&cfg.receipt, serde_json::to_vec_pretty(&receipt)?)?;
    println!("\nRECEIPT {} sha256={}", cfg.receipt.display(), sha256_file(&cfg.receipt)?);
    println!("RESULT {} ({passed}/{} checks)", receipt["status"], rep.checks.len());
    if failed > 0 {
        std::process::exit(2);
    }
    Ok(())
}

async fn read_gateway_tokens(cfg: &Cfg) -> Result<(String, String)> {
    let secrets = cfg.scratch.join("gateway-data").join("secrets");
    let admin = fs::read_to_string(secrets.join("library_admin.token"))?.trim().to_string();
    let read = fs::read_to_string(secrets.join("readonly_probe.token"))?.trim().to_string();
    Ok((admin, read))
}

async fn wait_status<F: Fn(&Value) -> bool>(gw: &Gateway, timeout: Duration, f: F) -> Option<(Duration, Value)> {
    let t0 = Instant::now();
    while t0.elapsed() < timeout {
        if let Ok(st) = gw.status().await {
            if f(&st) {
                return Some((t0.elapsed(), st));
            }
        }
        tokio::time::sleep(Duration::from_millis(100)).await;
    }
    None
}

fn u(v: &Value) -> u64 {
    v.as_u64().unwrap_or(0)
}

async fn run(cfg: &Cfg, rep: &mut Report, procs: &mut Procs, sampler: &Sampler) -> Result<()> {
    // ---------------- seed synthetic corpus ----------------
    let campaigns = ["alpha-notes", "beta-runs", "gamma-reports", "delta-logs", "epsilon-designs", "zeta-summaries"];
    let mut seeded: Vec<(PathBuf, String)> = Vec::new();
    for i in 0..cfg.seed_docs {
        let camp = campaigns[i % campaigns.len()];
        let marker = format!("lqseed{i:04}x");
        let p = cfg.qual_root.join(camp).join(format!("note-{i:04}.md"));
        fs::create_dir_all(p.parent().unwrap())?;
        fs::write(&p, doc_body(&format!("Seed note {i}"), &marker, i))?;
        seeded.push((p, marker));
    }
    // excluded material: credential-shaped content, sealed partition, unsupported extension
    let cred = cfg.qual_root.join("alpha-notes").join("leaked-config.md");
    fs::write(&cred, "# Config\nworker_token = \"QzX9vLm2Pq8RtY4wKe7Nb3Hc6Jf1Ds5G\" lqexcludedcred\n")?;
    let sealed = cfg.qual_root.join("beta-runs").join("sealed-labels").join("labels.md");
    fs::create_dir_all(sealed.parent().unwrap())?;
    fs::write(&sealed, doc_body("Sealed", "lqexcludedsealed", 1))?;
    let rs = cfg.qual_root.join("gamma-reports").join("code.rs");
    fs::write(&rs, "// lqexcludedrust\nfn main() {}\n")?;

    // ---------------- start services ----------------
    start_kammid(cfg, procs)?;
    let v3_token = fs::read_to_string(cfg.scratch.join("v3-tokens").join("workers").join("qual-live-agent.token"))?;
    let t_start = Instant::now();
    start_gateway(cfg, procs, sampler, true).await?;
    rep.metric("gateway_start_to_healthy_ms", json!(t_start.elapsed().as_millis() as u64));
    let (admin_token, read_token) = read_gateway_tokens(cfg).await?;
    let gw = Gateway {
        base: format!("http://127.0.0.1:{}", cfg.port),
        http: reqwest::Client::builder().no_proxy().timeout(Duration::from_secs(30)).build()?,
        admin_token,
        read_token,
    };

    // ---------------- startup reconcile ----------------
    let (t, st) = wait_status(&gw, Duration::from_secs(120), |s| u(&s["reconcile"]["counters"]["runs"]) >= 1)
        .await
        .ok_or_else(|| anyhow!("startup reconcile never completed"))?;
    let indexed = u(&st["library"]["indexed_files"]);
    rep.check(
        "startup_reconcile_indexes_seed_corpus",
        indexed as usize == cfg.seed_docs,
        json!({"indexed_files": indexed, "expected": cfg.seed_docs, "wait_ms": t.as_millis() as u64,
               "reconcile_wall_ms": st["reconcile"]["counters"]["last_ms"]}),
    );
    let mut excluded_ok = true;
    for m in ["lqexcludedcred", "lqexcludedsealed", "lqexcludedrust"] {
        excluded_ok &= lexical_count(&gw, m).await == 0;
    }
    rep.check("protected_and_credential_material_never_lexically_indexed", excluded_ok, json!({}));

    // ---------------- first hybrid generation ----------------
    let (t, st) = wait_status(&gw, Duration::from_secs(600), |s| {
        u(&s["hybrid"]["counters"]["published"]) >= 1
    })
    .await
    .ok_or_else(|| anyhow!("initial hybrid generation never published"))?;
    let first = st["hybrid"]["counters"]["last_report"].clone();
    rep.check(
        "initial_hybrid_generation_published",
        first["status"] == "PUBLISHED",
        json!({"wait_ms": t.as_millis() as u64, "generation_id": first["generation_id"],
               "documents": first["document_count"], "spans": first["span_count"],
               "newly_embedded_spans": first["newly_embedded_spans"], "build_ms": first["build_ms"],
               "wall_ms": st["hybrid"]["counters"]["last_wall_ms"], "cpu_ms": st["hybrid"]["counters"]["last_cpu_ms"],
               "peak_working_set_bytes": st["hybrid"]["counters"]["last_peak_working_set_bytes"]}),
    );
    let (p0, m0) = &seeded[0];
    let warm_t0 = Instant::now();
    let warm = gw.hybrid(m0).await?;
    rep.metric("hybrid_first_query_lazy_load_ms", json!(warm_t0.elapsed().as_millis() as u64));
    let warm_hit = warm["hits"]
        .as_array()
        .map(|a| a.iter().any(|h| h["rel_path"].as_str() == Some(repo_rel_of(cfg, p0).as_str())))
        .unwrap_or(false);
    rep.check("hybrid_serves_seeded_document", warm_hit && warm["status"] == "OK", json!({"status": warm["status"], "generation_id": warm["generation_id"]}));
    let mut hyb_excl_ok = true;
    for m in ["lqexcludedcred", "lqexcludedsealed", "lqexcludedrust"] {
        let v = gw.hybrid(m).await?;
        let leaked = v["hits"].as_array().map(|a| {
            a.iter().any(|h| h["text"].as_str().map(|t| t.contains(m)).unwrap_or(false))
        });
        hyb_excl_ok &= leaked != Some(true);
    }
    rep.check("protected_and_credential_material_never_in_hybrid", hyb_excl_ok, json!({}));

    // ---------------- lexical lifecycle ----------------
    let live = cfg.qual_root.join("live-writes");
    let mut create_lat = Vec::new();
    let mut created: Vec<(PathBuf, String, i64)> = Vec::new();
    for i in 0..20 {
        let marker = format!("lqcreate{i:03}x");
        let p = live.join(format!("created-{i:03}.md"));
        let wrote_at = now_ms();
        match write_and_measure(&gw, &p, &rel_of(cfg, &p), &doc_body("Created", &marker, i), &marker).await {
            Some(ms) => {
                create_lat.push(ms);
                created.push((p, marker, wrote_at));
            }
            None => rep.check(&format!("create_{i}_searchable"), false, json!({})),
        }
        tokio::time::sleep(Duration::from_millis(150)).await;
    }
    rep.check("create_20_files_lexically_searchable", create_lat.len() == 20, stats(create_lat.clone()));
    rep.metric("lexical_create_to_searchable", stats(create_lat));

    let mut modify_lat = Vec::new();
    for (i, (p, old, _)) in created.iter().take(10).enumerate() {
        let new = format!("lqmodified{i:03}x");
        fs::write(p, doc_body("Modified", &new, i + 7))?;
        let t0 = Instant::now();
        let rel = rel_of(cfg, p);
        let ok = wait_until(Duration::from_secs(20), Duration::from_millis(20), || {
            let (new, old, rel) = (new.clone(), old.clone(), rel.clone());
            let gw = &gw;
            async move { lexical_has(gw, &new, &rel).await && lexical_count(gw, &old).await == 0 }
        })
        .await;
        if ok.is_some() {
            modify_lat.push(t0.elapsed().as_secs_f64() * 1000.0);
        }
    }
    rep.check("modify_10_files_old_text_gone_new_text_searchable", modify_lat.len() == 10, stats(modify_lat.clone()));
    rep.metric("lexical_modify_to_searchable", stats(modify_lat));

    let mut delete_lat = Vec::new();
    for (p, _m, _) in created.iter().skip(15).take(5) {
        let marker = created.iter().find(|c| &c.0 == p).map(|c| c.1.clone()).unwrap();
        fs::remove_file(p)?;
        let t0 = Instant::now();
        if wait_until(Duration::from_secs(20), Duration::from_millis(20), || {
            let marker = marker.clone();
            let gw = &gw;
            async move { lexical_count(gw, &marker).await == 0 }
        })
        .await
        .is_some()
        {
            delete_lat.push(t0.elapsed().as_secs_f64() * 1000.0);
        }
    }
    rep.check("delete_5_files_removed_from_search", delete_lat.len() == 5, stats(delete_lat));

    let mut rename_lat = Vec::new();
    for (p, m, _) in created.iter().skip(10).take(5) {
        let marker = if created.iter().take(10).any(|c| &c.0 == p) { continue } else { m.clone() };
        let dst = p.with_file_name(format!("renamed-{}", p.file_name().unwrap().to_string_lossy()));
        fs::rename(p, &dst)?;
        let (rel_new, rel_old) = (rel_of(cfg, &dst), rel_of(cfg, p));
        let t0 = Instant::now();
        if wait_until(Duration::from_secs(20), Duration::from_millis(20), || {
            let (marker, rel_new, rel_old) = (marker.clone(), rel_new.clone(), rel_old.clone());
            let gw = &gw;
            async move {
                let h = gw.lexical_hits(&marker).await.unwrap_or_default();
                h.iter().any(|(r, _)| *r == rel_new) && !h.iter().any(|(r, _)| *r == rel_old)
            }
        })
        .await
        .is_some()
        {
            rename_lat.push(t0.elapsed().as_secs_f64() * 1000.0);
        }
    }
    rep.check("rename_5_files_follow_new_path", rename_lat.len() == 5, stats(rename_lat));

    let mut atomic_lat = Vec::new();
    for (i, (p, old, _)) in created.iter().take(5).enumerate() {
        let new = format!("lqatomic{i:03}x");
        let tmp = p.with_extension("md.tmp-write");
        fs::write(&tmp, doc_body("Atomic", &new, i + 3))?;
        fs::rename(&tmp, p)?; // MoveFileExW(MOVEFILE_REPLACE_EXISTING)
        let _ = old;
        let rel = rel_of(cfg, p);
        let t0 = Instant::now();
        if wait_until(Duration::from_secs(20), Duration::from_millis(20), || {
            let (new, rel) = (new.clone(), rel.clone());
            let gw = &gw;
            async move { lexical_has(gw, &new, &rel).await }
        })
        .await
        .is_some()
        {
            atomic_lat.push(t0.elapsed().as_secs_f64() * 1000.0);
        }
    }
    rep.check("atomic_replacement_5_files", atomic_lat.len() == 5, stats(atomic_lat));

    let d1 = live.join("phase-one");
    fs::create_dir_all(&d1)?;
    for i in 0..5 {
        fs::write(d1.join(format!("d{i}.md")), doc_body("Dir", &format!("lqdirdoc{i}x"), i))?;
    }
    let ok_dir = wait_until(Duration::from_secs(20), Duration::from_millis(50), || {
        let gw = &gw;
        async move { lexical_count(gw, "lqdirdoc0x").await == 1 && lexical_count(gw, "lqdirdoc4x").await == 1 }
    })
    .await;
    let d2 = live.join("phase-two");
    fs::rename(&d1, &d2)?;
    let t0 = Instant::now();
    let ok_ren = wait_until(Duration::from_secs(20), Duration::from_millis(50), || {
        let gw = &gw;
        async move {
            let mut all = true;
            for i in 0..5 {
                let h = gw.lexical_hits(&format!("lqdirdoc{i}x")).await.unwrap_or_default();
                all &= h.len() == 1 && h[0].0.contains("phase-two/");
            }
            all
        }
    })
    .await;
    let dir_ren_ms = t0.elapsed().as_millis() as u64;
    fs::remove_dir_all(&d2)?;
    let t0 = Instant::now();
    let ok_del = wait_until(Duration::from_secs(20), Duration::from_millis(50), || {
        let gw = &gw;
        async move { lexical_count(gw, "lqdirdoc0x").await == 0 && lexical_count(gw, "lqdirdoc4x").await == 0 }
    })
    .await;
    rep.check(
        "directory_create_rename_delete",
        ok_dir.is_some() && ok_ren.is_some() && ok_del.is_some(),
        json!({"rename_ms": dir_ren_ms, "delete_ms": t0.elapsed().as_millis() as u64}),
    );

    // ---------------- simultaneous agent writes ----------------
    let writers = 8usize;
    let files = 20usize;
    let revisions = 3usize;
    let conc_root = cfg.qual_root.join("agents");
    let t0 = Instant::now();
    let mut handles = Vec::new();
    for w in 0..writers {
        let dir = conc_root.join(format!("agent-{w}"));
        handles.push(std::thread::spawn(move || {
            fs::create_dir_all(&dir).unwrap();
            for r in 0..revisions {
                for f in 0..files {
                    let body = format!("# Agent {w} file {f}\n\nlqagentw{w}f{f}r{r}x revision {r} of a concurrent synthetic write. {}\n", "pad ".repeat(r * 3));
                    fs::write(dir.join(format!("work-{f:02}.md")), body).unwrap();
                }
            }
        }));
    }
    let shared = conc_root.join("shared-board.md");
    for w in 0..writers {
        fs::create_dir_all(&conc_root)?;
        fs::write(&shared, format!("# Shared\n\nlqsharedlastw{w}x {}\n", "x".repeat(w)))?;
    }
    for h in handles {
        h.join().map_err(|_| anyhow!("writer thread panicked"))?;
    }
    let writes_done_ms = t0.elapsed().as_millis() as u64;
    let last = revisions - 1;
    let conv = wait_until(Duration::from_secs(60), Duration::from_millis(100), || {
        let gw = &gw;
        async move {
            for w in 0..writers {
                for f in [0usize, files / 2, files - 1] {
                    if lexical_count(gw, &format!("lqagentw{w}f{f}r{last}x")).await != 1 {
                        return false;
                    }
                }
            }
            lexical_count(gw, &format!("lqsharedlastw{}x", writers - 1)).await == 1
        }
    })
    .await;
    let mut lost = 0usize;
    let mut stale = 0usize;
    for w in 0..writers {
        for f in 0..files {
            if lexical_count(&gw, &format!("lqagentw{w}f{f}r{last}x")).await != 1 {
                lost += 1;
            }
            if lexical_count(&gw, &format!("lqagentw{w}f{f}r0x")).await != 0 {
                stale += 1;
            }
        }
    }
    rep.check(
        "simultaneous_agent_writes_converge_without_lost_or_stale_updates",
        conv.is_some() && lost == 0 && stale == 0,
        json!({"writers": writers, "files_per_writer": files, "revisions": revisions,
               "file_writes": writers * files * revisions + writers,
               "writes_wall_ms": writes_done_ms,
               "convergence_ms_after_writes": conv.map(|d| d.as_millis() as u64),
               "lost_final_revisions": lost, "stale_old_revisions": stale}),
    );

    // ---------------- missed events ----------------
    let runs_before = u(&gw.status().await?["reconcile"]["counters"]["runs"]);
    gw.admin_post("reconcile", json!({"reason":"pre_missed_baseline"})).await?;
    wait_status(&gw, Duration::from_secs(60), |s| u(&s["reconcile"]["counters"]["runs"]) > runs_before).await;
    let baseline_missed = u(&gw.status().await?["reconcile"]["counters"]["last_missed_event_corrections"]);
    rep.check("watcher_alone_kept_index_exact_before_missed_event_test", baseline_missed == 0, json!({"missed_event_corrections": baseline_missed}));

    gw.admin_post("watcher", json!({"suspended": true})).await?;
    let missed_dir = cfg.qual_root.join("missed");
    fs::create_dir_all(&missed_dir)?;
    for i in 0..3 {
        fs::write(missed_dir.join(format!("m{i}.md")), doc_body("Missed", &format!("lqmissed{i}x"), i))?;
    }
    fs::write(&seeded[1].0, doc_body("Seed modified while unwatched", "lqmissedmodx", 2))?;
    fs::remove_file(&seeded[2].0)?;
    tokio::time::sleep(Duration::from_secs(4)).await;
    let invisible = lexical_count(&gw, "lqmissed0x").await == 0 && lexical_count(&gw, &seeded[2].1).await == 1;
    let runs_before = u(&gw.status().await?["reconcile"]["counters"]["runs"]);
    let t0 = Instant::now();
    gw.admin_post("reconcile", json!({"reason":"missed_event_test"})).await?;
    let st = wait_status(&gw, Duration::from_secs(60), |s| u(&s["reconcile"]["counters"]["runs"]) > runs_before).await;
    let recovered_ms = t0.elapsed().as_millis() as u64;
    let missed_count = st.as_ref().map(|(_, s)| u(&s["reconcile"]["counters"]["last_missed_event_corrections"])).unwrap_or(0);
    let recovered = lexical_count(&gw, "lqmissed2x").await == 1
        && lexical_count(&gw, "lqmissedmodx").await == 1
        && lexical_count(&gw, &seeded[2].1).await == 0;
    gw.admin_post("watcher", json!({"suspended": false})).await?;
    rep.check(
        "missed_events_recovered_by_reconciliation",
        invisible && recovered && missed_count == 5,
        json!({"changes_while_unwatched": 5, "missed_event_corrections": missed_count,
               "invisible_before_reconcile": invisible, "reconcile_round_trip_ms": recovered_ms}),
    );
    let after = cfg.qual_root.join("missed").join("after-resume.md");
    let resumed = write_and_measure(&gw, &after, &rel_of(cfg, &after), &doc_body("Resumed", "lqresumedx", 1), "lqresumedx").await;
    rep.check("watcher_resumes_after_suspension", resumed.is_some(), json!({"ms": resumed}));

    // ---------------- V3 registration-triggered indexing ----------------
    gw.admin_post("watcher", json!({"suspended": true})).await?;
    let reg_file = cfg.qual_root.join("registered").join("run-receipt-summary.md");
    fs::create_dir_all(reg_file.parent().unwrap())?;
    fs::write(&reg_file, doc_body("Registered receipt", "lqregisteredx", 4))?;
    tokio::time::sleep(Duration::from_secs(3)).await;
    let not_yet = lexical_count(&gw, "lqregisteredx").await == 0;
    let run = v3_call(&gw.http, cfg.v3_port, v3_token.trim(), "research_register_run", json!({
        "campaign": "live-library-qual", "run_slug": "registration-trigger",
        "title": "SYNTHETIC live library registration trigger", "summary": "Synthetic qualification record; no scientific content.",
        "status": "succeeded", "review": {"kind": "ai_only"}, "tags": ["synthetic", "qualification"]
    })).await?;
    let run_key = run["run"]["key"].as_str().unwrap_or("").to_string();
    let t_reg = Instant::now();
    let art = v3_call(&gw.http, cfg.v3_port, v3_token.trim(), "research_register_artifact", json!({
        "run_key": run_key, "path": reg_file.to_string_lossy(), "artifact_class": "summary",
        "media_type": "text/markdown", "retention_class": "metadata_only"
    })).await?;
    let reg_ok = wait_until(Duration::from_secs(60), Duration::from_millis(100), || {
        let gw = &gw;
        async move { lexical_count(gw, "lqregisteredx").await == 1 }
    })
    .await;
    let reg_art_id = gw.lexical_hits("lqregisteredx").await?.first().map(|h| h.1.clone()).unwrap_or_default();
    let fr = if reg_art_id.is_empty() { Value::Null } else { gw.freshness(&reg_art_id).await.unwrap_or(Value::Null) };
    gw.admin_post("watcher", json!({"suspended": false})).await?;
    rep.check(
        "v3_registration_triggers_indexing_without_watcher",
        not_yet && reg_ok.is_some() && fr["source"] == "v3_registration",
        json!({"registration_to_searchable_ms": reg_ok.map(|_| t_reg.elapsed().as_millis() as u64),
               "v3_poll_interval_ms": 15000, "freshness_source": fr["source"], "freshness_actor": fr["actor"],
               "artifact_key": art["artifact"]["key"], "run_key": run_key}),
    );

    // ---------------- semantic (hybrid) freshness + availability during build ----------------
    let pub_before = u(&gw.status().await?["hybrid"]["counters"]["published"]);
    let gen_before = gw.status().await?["hybrid"]["reload"]["loaded_generation_id"].clone();
    let probe_stop = Arc::new(AtomicBool::new(false));
    let probe_stats = Arc::new(Mutex::new((0u64, 0u64, Vec::<f64>::new(), HashSet::<String>::new())));
    let probe = {
        let (stop, stats_) = (Arc::clone(&probe_stop), Arc::clone(&probe_stats));
        let http = gw.http.clone();
        let base = gw.base.clone();
        let token = gw.read_token.clone();
        let q = seeded[5].1.clone();
        tokio::spawn(async move {
            while !stop.load(Ordering::Acquire) {
                let t0 = Instant::now();
                let r = http
                    .post(format!("{base}/mcp/library/v1"))
                    .bearer_auth(&token)
                    .json(&json!({"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"library_search_hybrid_exp","arguments":{"query": q, "limit": 5, "fallback_fts5": false}}}))
                    .send()
                    .await;
                let ms = t0.elapsed().as_secs_f64() * 1000.0;
                let body: Option<Value> = match r {
                    Ok(resp) => resp.json::<Value>().await.ok(),
                    Err(_) => None,
                };
                let ok = match body {
                    Some(v) => {
                        let sc = &v["result"]["structuredContent"];
                        let good = sc["status"] == "OK"
                            && sc["hits"].as_array().map(|a| !a.is_empty()).unwrap_or(false);
                        if let Some(g) = sc["generation_id"].as_str() {
                            stats_.lock().unwrap().3.insert(g.to_string());
                        }
                        good
                    }
                    None => false,
                };
                {
                    let mut s = stats_.lock().unwrap();
                    s.0 += 1;
                    if !ok {
                        s.1 += 1;
                    }
                    s.2.push(ms);
                }
                tokio::time::sleep(Duration::from_millis(250)).await;
            }
        })
    };
    let st = wait_status(&gw, Duration::from_secs(600), |s| u(&s["hybrid"]["counters"]["published"]) > pub_before)
        .await
        .ok_or_else(|| anyhow!("hybrid refresh after lexical changes never published"))?;
    tokio::time::sleep(Duration::from_secs(2)).await;
    probe_stop.store(true, Ordering::Release);
    let _ = probe.await;
    let (probes, probe_fail, probe_lat, gens_seen) = probe_stats.lock().unwrap().clone();
    let last = st.1["hybrid"]["counters"]["last_report"].clone();
    rep.check(
        "retrieval_available_throughout_generation_build_and_swap",
        probe_fail == 0 && probes > 0 && gens_seen.len() >= 2,
        json!({"probe_queries": probes, "failed_or_empty": probe_fail, "generations_served": gens_seen,
               "generation_before": gen_before, "generation_after": last["generation_id"], "latency": stats(probe_lat)}),
    );
    rep.metric("hybrid_refresh_after_lexical_changes", json!({
        "status": last["status"], "documents": last["document_count"], "spans": last["span_count"],
        "reused_spans": last["reused_spans"], "newly_embedded_spans": last["newly_embedded_spans"],
        "snapshot_ms": last["snapshot_ms"], "build_ms": last["build_ms"],
        "wall_ms": st.1["hybrid"]["counters"]["last_wall_ms"], "cpu_ms": st.1["hybrid"]["counters"]["last_cpu_ms"],
        "peak_working_set_bytes": st.1["hybrid"]["counters"]["last_peak_working_set_bytes"],
        "pruned_generations": last["pruned_generations"],
    }));
    let reuse_ok = u(&last["reused_spans"]) > 0;
    rep.check("fob01_embedding_reuse_active_on_refresh", reuse_ok, json!({"reused_spans": last["reused_spans"], "newly_embedded_spans": last["newly_embedded_spans"]}));

    let mut hyb_lat = Vec::new();
    let mut hyb_found = 0usize;
    let mut hyb_checked = 0usize;
    for (p, marker, _wrote) in created.iter().skip(5).take(5) {
        // created-005..009 were modified (marker changed); use files 10..14 renamed? use stable ones:
        let _ = (p, marker);
    }
    // documents whose final content is stable: atomic-replaced 0..4 carry lqatomic markers.
    for (i, (p, _m, _)) in created.iter().take(5).enumerate() {
        hyb_checked += 1;
        let marker = format!("lqatomic{i:03}x");
        let rel = repo_rel_of(cfg, p);
        if hybrid_has(&gw, &marker, &rel).await {
            hyb_found += 1;
        }
        let lex = gw.lexical_hits(&marker).await?;
        if let Some((_, aid)) = lex.first() {
            let f = gw.freshness(aid).await?;
            if let (Some(a), Some(b)) = (f["first_event_ms"].as_i64(), f["hybrid_ms"].as_i64()) {
                if f["hybrid_status"] == "included" {
                    hyb_lat.push((b - a) as f64);
                }
            }
        }
    }
    rep.check(
        "changed_documents_semantically_searchable_after_batch",
        hyb_found == hyb_checked,
        json!({"checked": hyb_checked, "found_in_hybrid": hyb_found}),
    );
    rep.metric("event_to_hybrid_searchable", stats(hyb_lat));
    let removed_marker = &seeded[2].1;
    rep.check(
        "deleted_document_absent_from_new_generation",
        !hybrid_has(&gw, removed_marker, &repo_rel_of(cfg, &seeded[2].0)).await,
        json!({}),
    );

    // ---------------- interrupted lexical indexing + restart replay ----------------
    let crash_dir = cfg.qual_root.join("crash-lexical");
    fs::create_dir_all(&crash_dir)?;
    for i in 0..30 {
        fs::write(crash_dir.join(format!("c{i:02}.md")), doc_body("Crash", &format!("lqcrash{i:02}x"), i))?;
    }
    tokio::time::sleep(Duration::from_millis(500)).await; // inside the 2 s debounce window
    let visible_before_kill = lexical_count(&gw, "lqcrash00x").await;
    procs.kill_gateway();
    let t0 = Instant::now();
    start_gateway(cfg, procs, sampler, false).await?;
    let st = gw.status().await?;
    let replayed = st["queue"]["replayed_on_start"].as_i64().unwrap_or(0);
    let all = wait_until(Duration::from_secs(30), Duration::from_millis(100), || {
        let gw = &gw;
        async move {
            for i in 0..30 {
                if lexical_count(gw, &format!("lqcrash{i:02}x")).await != 1 {
                    return false;
                }
            }
            true
        }
    })
    .await;
    rep.check(
        "hard_kill_during_debounce_replays_durable_queue_on_restart",
        visible_before_kill == 0 && replayed >= 30 && all.is_some(),
        json!({"visible_before_kill": visible_before_kill, "replayed_on_start": replayed,
               "restart_to_all_searchable_ms": t0.elapsed().as_millis() as u64, "reconcile_on_start": false}),
    );

    // ---------------- interrupted hybrid build + recovery ----------------
    let store = cfg.scratch.join("hybrid-store");
    let ptr_before: Value = serde_json::from_slice(&fs::read(store.join("CURRENT.json"))?)?;
    let hyb_dir = cfg.qual_root.join("crash-hybrid");
    fs::create_dir_all(&hyb_dir)?;
    let mut hyb_docs = Vec::new();
    for i in 0..40 {
        let p = hyb_dir.join(format!("h{i:02}.md"));
        let marker = format!("lqhybcrash{i:02}x");
        fs::write(&p, doc_body("Hybrid crash", &marker, i))?;
        hyb_docs.push((p, marker));
    }
    let in_prog = wait_status(&gw, Duration::from_secs(300), |s| s["hybrid"]["counters"]["in_progress"] == true).await;
    tokio::time::sleep(Duration::from_millis(700)).await;
    let still = gw.status().await.map(|s| s["hybrid"]["counters"]["in_progress"] == true).unwrap_or(false);
    procs.kill_gateway();
    let ptr_after_kill: Value = serde_json::from_slice(&fs::read(store.join("CURRENT.json"))?)?;
    let staging: Vec<String> = fs::read_dir(store.join("generations"))?
        .flatten()
        .map(|e| e.file_name().to_string_lossy().to_string())
        .filter(|n| n.ends_with(".staging"))
        .collect();
    rep.check(
        "hard_kill_mid_hybrid_build_leaves_current_untouched",
        in_prog.is_some() && ptr_after_kill["generation_id"] == ptr_before["generation_id"],
        json!({"killed_while_in_progress": still, "current_before": ptr_before["generation_id"],
               "current_after_kill": ptr_after_kill["generation_id"], "staging_dirs_left": staging}),
    );
    let t0 = Instant::now();
    start_gateway(cfg, procs, sampler, true).await?;
    let st = wait_status(&gw, Duration::from_secs(600), |s| u(&s["hybrid"]["counters"]["published"]) >= 1)
        .await
        .ok_or_else(|| anyhow!("hybrid did not republish after crash"))?;
    let ptr_recovered: Value = serde_json::from_slice(&fs::read(store.join("CURRENT.json"))?)?;
    let staging_after: Vec<String> = fs::read_dir(store.join("generations"))?
        .flatten()
        .map(|e| e.file_name().to_string_lossy().to_string())
        .filter(|n| n.ends_with(".staging"))
        .collect();
    let mut found = 0;
    for (p, m) in hyb_docs.iter().step_by(8) {
        if hybrid_has(&gw, m, &repo_rel_of(cfg, p)).await {
            found += 1;
        }
    }
    let served = gw.hybrid(&hyb_docs[0].1).await?;
    rep.check(
        "hybrid_recovers_after_crash_and_publishes_atomically",
        ptr_recovered["generation_id"] != ptr_before["generation_id"]
            && staging_after.is_empty()
            && found == 5
            && served["generation_id"] == ptr_recovered["generation_id"],
        json!({"restart_to_publish_ms": t0.elapsed().as_millis() as u64,
               "generation_after_recovery": ptr_recovered["generation_id"],
               "served_generation": served["generation_id"], "staging_dirs_after": staging_after,
               "sampled_docs_found": found, "newly_embedded_spans": st.1["hybrid"]["counters"]["last_report"]["newly_embedded_spans"]}),
    );
    let gens: Vec<String> = fs::read_dir(store.join("generations"))?
        .flatten()
        .map(|e| e.file_name().to_string_lossy().to_string())
        .collect();
    rep.metric("hybrid_store_generations_retained", json!(gens));

    // ---------------- administrative interface + MCP compatibility ----------------
    let c = &gw.http;
    let s_none = c.get(format!("{}/admin/library/live/status", gw.base)).send().await?.status().as_u16();
    let s_reader = c.get(format!("{}/admin/library/live/status", gw.base)).bearer_auth(&gw.read_token).send().await?.status().as_u16();
    let s_proxy = c.get(format!("{}/admin/library/live/status", gw.base)).bearer_auth(&gw.admin_token).header("x-forwarded-for", "198.51.100.7").send().await?.status().as_u16();
    let s_admin = c.get(format!("{}/admin/library/live/status", gw.base)).bearer_auth(&gw.admin_token).send().await?.status().as_u16();
    rep.check(
        "admin_interface_authenticated_and_loopback_only",
        s_none == 401 && s_reader == 403 && s_proxy == 403 && s_admin == 200,
        json!({"no_token": s_none, "board_read_token": s_reader, "proxied": s_proxy, "library_admin": s_admin}),
    );
    let tl: Value = c
        .post(format!("{}/mcp/library/v1", gw.base))
        .bearer_auth(&gw.read_token)
        .json(&json!({"jsonrpc":"2.0","id":1,"method":"tools/list"}))
        .send()
        .await?
        .json()
        .await?;
    let mut names: Vec<String> = tl["result"]["tools"].as_array().cloned().unwrap_or_default().iter().filter_map(|t| t["name"].as_str().map(str::to_string)).collect();
    names.sort();
    // Derived from the pre-change `is_library_surface_tool` (baseline/pre-live-library-sources):
    // the library surface has always exposed connector_whoami and board_ping as well. r1 of this
    // harness omitted those two and is retained as a failed attempt.
    let expected = ["board_ping", "connector_whoami", "library_find_pain_signals", "library_get_record", "library_list_campaigns", "library_read_artifact", "library_search", "library_search_hybrid_exp", "library_trace_lineage"];
    rep.check("mcp_library_tool_surface_unchanged", names == expected, json!({"tools": names}));
    let cust = gw.mcp("library_get_record", json!({"key": "custody:anything"})).await?;
    let cust_denied = cust.get("error").is_some() || cust["result"]["isError"] == true;
    rep.check("custody_namespace_still_excluded", cust_denied, json!({}));
    let hc: Value = c.get(format!("{}/health", gw.base)).send().await?.json().await?;
    let health_leaks_path = hc["live_library"].to_string().contains("kammi-live-library-qual");
    rep.check("health_live_block_present_and_path_free", hc["live_library"]["enabled"] == true && !health_leaks_path, json!({"live_library": hc["live_library"]}));

    // ---------------- idle resources ----------------
    tokio::time::sleep(Duration::from_secs(5)).await;
    let raw_before = u(&gw.status().await?["watcher"]["raw_events"]);
    let idle_from = now_ms();
    tokio::time::sleep(Duration::from_secs(60)).await;
    let idle_to = now_ms();
    let st = gw.status().await?;
    let raw_after = u(&st["watcher"]["raw_events"]);
    rep.metric("idle_60s_gateway_resources", sampler.window(idle_from, idle_to));
    rep.metric("idle_60s_watcher_raw_events", json!(raw_after - raw_before));
    rep.metric("gateway_self_reported_resources", st["resources"].clone());

    // ---------------- final consistency ----------------
    let runs_before = u(&st["reconcile"]["counters"]["runs"]);
    gw.admin_post("reconcile", json!({"reason":"final_consistency"})).await?;
    let fin = wait_status(&gw, Duration::from_secs(60), |s| u(&s["reconcile"]["counters"]["runs"]) > runs_before).await;
    let fin_missed = fin.as_ref().map(|(_, s)| u(&s["reconcile"]["counters"]["last_missed_event_corrections"])).unwrap_or(u64::MAX);
    rep.check("final_reconcile_finds_no_divergence", fin_missed == 0, json!({"missed_event_corrections": fin_missed}));
    if let Some((_, s)) = fin {
        rep.metric("final_freshness_telemetry", s["freshness"].clone());
        rep.metric("final_lexical_counters", s["lexical"].clone());
        rep.metric("final_queue", s["queue"].clone());
        rep.metric("final_v3_registration", s["v3_registration"].clone());
    }
    rep.metric("whole_run_gateway_resources", sampler.window(0, now_ms()));
    Ok(())
}
