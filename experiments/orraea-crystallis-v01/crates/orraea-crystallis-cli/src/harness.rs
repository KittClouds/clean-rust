//! Process harness, memory telemetry, parity stats, and raw JSONL measurement logging.

use std::fs::{self, File, OpenOptions};
use std::io::{BufRead, BufReader, Write};
use std::path::Path;
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant};

use crystallis_engine::{VectorParitySummary, compare_embeddings};
use orraea_recall::{PlugConfig, PlugConnection};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use windows_sys::Win32::Foundation::CloseHandle;
use windows_sys::Win32::System::ProcessStatus::{
    GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS, PROCESS_MEMORY_COUNTERS_EX,
};
use windows_sys::Win32::System::Threading::{
    OpenProcess, PROCESS_QUERY_INFORMATION, PROCESS_VM_READ,
};

pub const PLUG_DAEMON_EXE: &str = r"D:\orraea-plug-target\release\phoenix-embedd.exe";
pub const ORT_DYLIB_PATH: &str = r"C:\code land\clean-rust\node_modules\@huggingface\transformers\node_modules\onnxruntime-node\bin\napi-v6\win32\x64\onnxruntime.dll";
pub const CUDA_BIN_PATH: &str = r"C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v12.4\bin";
pub const CUDNN_BIN_PATH: &str = r"D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\cudnn\bin";

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ProcMemSnapshot {
    pub working_set_bytes: usize,
    pub peak_working_set_bytes: usize,
    pub private_usage_bytes: usize,
}

pub fn query_process_memory(pid: u32) -> Option<ProcMemSnapshot> {
    unsafe {
        let handle = OpenProcess(PROCESS_QUERY_INFORMATION | PROCESS_VM_READ, 0, pid);
        if handle.is_null() {
            return None;
        }
        let mut pmc: PROCESS_MEMORY_COUNTERS_EX = std::mem::zeroed();
        pmc.cb = std::mem::size_of::<PROCESS_MEMORY_COUNTERS_EX>() as u32;
        let ok = GetProcessMemoryInfo(
            handle,
            (&mut pmc as *mut PROCESS_MEMORY_COUNTERS_EX).cast::<PROCESS_MEMORY_COUNTERS>(),
            pmc.cb,
        );
        CloseHandle(handle);
        if ok == 0 {
            None
        } else {
            Some(ProcMemSnapshot {
                working_set_bytes: pmc.WorkingSetSize,
                peak_working_set_bytes: pmc.PeakWorkingSetSize,
                private_usage_bytes: pmc.PrivateUsage,
            })
        }
    }
}

#[allow(dead_code)]
pub fn current_process_memory() -> Option<ProcMemSnapshot> {
    query_process_memory(std::process::id())
}

pub fn build_ort_path_env() -> String {
    let orig = std::env::var("PATH").unwrap_or_default();
    let mut parts = Vec::new();
    for p in [
        r"D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128",
        CUDA_BIN_PATH,
        CUDNN_BIN_PATH,
        r"C:\code land\clean-rust\node_modules\@huggingface\transformers\node_modules\onnxruntime-node\bin\napi-v6\win32\x64",
    ] {
        if Path::new(p).exists() {
            parts.push(p);
        }
    }
    if parts.is_empty() {
        orig
    } else {
        format!("{};{orig}", parts.join(";"))
    }
}

pub struct DaemonGuard {
    pub child: Child,
    #[allow(dead_code)]
    pub ready: Value,
    pub pipe_name: String,
    pub dim: u32,
    pub spawn_ready_ms: f64,
}

impl DaemonGuard {
    pub fn spawn(
        profile: &str,
        dim: u32,
        pipe_name: &str,
        extra_args: &[&str],
        needs_ort: bool,
    ) -> Result<Self, String> {
        let t0 = Instant::now();
        let mut cmd = Command::new(PLUG_DAEMON_EXE);
        cmd.args([
            "--profile",
            profile,
            "--dim",
            &dim.to_string(),
            "--pipe-name",
            pipe_name,
            "--c6b-artifacts",
            orraea_crystallis::DEFAULT_C6B_CACHE_DIR,
        ]);
        cmd.args(extra_args);
        if needs_ort {
            cmd.args(["--ort-dylib", ORT_DYLIB_PATH]);
            cmd.env("PATH", build_ort_path_env());
        }
        cmd.stdout(Stdio::piped());
        cmd.stderr(Stdio::piped());
        let mut child = cmd
            .spawn()
            .map_err(|e| format!("spawn {PLUG_DAEMON_EXE} ({profile}): {e}"))?;

        let stdout = child
            .stdout
            .take()
            .ok_or_else(|| "daemon missing stdout".to_string())?;
        let mut reader = BufReader::new(stdout);
        let mut line = String::new();
        let n = reader
            .read_line(&mut line)
            .map_err(|e| format!("read READY line ({profile}): {e}"))?;
        if n == 0 {
            let status = child.wait().ok();
            return Err(format!(
                "daemon ({profile}) exited before READY with status {status:?}"
            ));
        }
        let ready: Value = serde_json::from_str(line.trim())
            .map_err(|e| format!("parse READY json ({line}): {e}"))?;
        let spawn_ready_ms = t0.elapsed().as_secs_f64() * 1e3;
        Ok(Self {
            child,
            ready,
            pipe_name: pipe_name.to_owned(),
            dim,
            spawn_ready_ms,
        })
    }

    pub fn connect(&self) -> Result<PlugConnection, String> {
        PlugConnection::connect(&PlugConfig {
            pipe_name: self.pipe_name.clone(),
            dimension: self.dim,
            connect_timeout: Duration::from_millis(2500),
        })
        .map_err(|e| format!("connect pipe {}: {e}", self.pipe_name))
    }

    pub fn mem(&self) -> Option<ProcMemSnapshot> {
        query_process_memory(self.child.id())
    }
}

impl Drop for DaemonGuard {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

pub fn median_f64(vals: &mut [f64]) -> f64 {
    if vals.is_empty() {
        return 0.0;
    }
    vals.sort_by(|a, b| a.total_cmp(b));
    vals[vals.len() / 2]
}

pub fn pct_f64(vals: &mut [f64], p: f64) -> f64 {
    if vals.is_empty() {
        return 0.0;
    }
    vals.sort_by(|a, b| a.total_cmp(b));
    let idx = (((vals.len() - 1) as f64) * p).round() as usize;
    vals[idx.min(vals.len() - 1)]
}

pub fn flatten_vecs(vecs: &[Vec<f32>]) -> Vec<f32> {
    let mut out = Vec::new();
    for v in vecs {
        out.extend_from_slice(v);
    }
    out
}

pub fn parity_summary(ref_flat: &[f32], cand_flat: &[f32], dim: usize) -> VectorParitySummary {
    compare_embeddings(ref_flat, cand_flat, dim)
}

#[allow(dead_code)]
pub fn strip_prefix_texts<'a>(texts: &'a [String], prefix: &str) -> Vec<&'a str> {
    texts
        .iter()
        .map(|s| s.strip_prefix(prefix).unwrap_or(s.as_str()))
        .collect()
}

pub fn embed_via_plug_queries_and_docs(
    conn: &mut PlugConnection,
    queries_no_prefix: &[&str],
    docs_no_prefix: &[&str],
) -> Result<(Vec<f32>, Vec<f32>), String> {
    let mut q_flat = Vec::with_capacity(queries_no_prefix.len() * (conn.passport.dimension as usize));
    for q in queries_no_prefix {
        let v = conn
            .embed_query(q)
            .map_err(|e| format!("embed_query failed: {e}"))?;
        q_flat.extend_from_slice(&v);
    }
    let docs = conn
        .embed_documents(docs_no_prefix)
        .map_err(|e| format!("embed_documents failed: {e}"))?;
    Ok((q_flat, flatten_vecs(&docs)))
}

pub struct RawLog {
    file: File,
}

impl RawLog {
    pub fn open_fresh(path: &Path) -> Result<Self, String> {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        }
        let file = OpenOptions::new()
            .create(true)
            .write(true)
            .truncate(true)
            .open(path)
            .map_err(|e| e.to_string())?;
        Ok(Self { file })
    }

    pub fn record(&mut self, phase: &str, profile: &str, metric: &str, value: f64, unit: &str, details: Value) {
        let line = json!({
            "phase": phase,
            "profile": profile,
            "metric": metric,
            "value": value,
            "unit": unit,
            "details": details,
        });
        let _ = writeln!(self.file, "{line}");
        let _ = self.file.flush();
    }
}

pub fn bench_corpora() -> (Vec<String>, Vec<String>) {
    let q_templates = [
        "how does the refuge tear open and threaten the characters?",
        "which retention window governs lot intake after supersession verification?",
        "what caused Kai and Aella to brace as the hidden structure began failing?",
        "how are Matryoshka representations truncated and normalized cleanly?",
    ];
    let queries: Vec<String> = (0..32).map(|i| q_templates[i % q_templates.len()].to_owned()).collect();
    let short = "The refuge tore open while the room lost its certainty.";
    let medium = "Kai and Aella braced as the hidden structure began to fail. Evidence from the archive shows repeated structural stress across three conservation boundaries and delayed audit verification across linked revisions.";
    let irrelevant = "A recipe note describes lemon bread, citrus zest, butter, flour, and quiet kitchen work on a Sunday afternoon.";
    let long_clause = " Verification protocols require that every durable source binding preserves exact UTF-8 byte intervals, SHA-256 content digests, and canonical identity resolution under bounded hop traversal without silent fallback.";
    let docs: Vec<String> = (0..24)
        .map(|i| match i % 4 {
            0 => short.to_owned(),
            1 => format!("{medium}{}", long_clause.repeat(3)),
            2 => irrelevant.to_owned(),
            _ => format!("{medium}{}", long_clause.repeat(6)),
        })
        .collect();
    (queries, docs)
}
