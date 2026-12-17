//! Synchronous subprocess bridge to `ph05-numerical-worker` (`memory-ascent-vector`).
//!
//! Bridges the Cargo `blake3 =1.8.2` (`memory-ascent-vector`) vs `blake3 =1.8.9`
//! (`dragonfly-chrysalis`) version lock seam without modifying protected crates, and accounts
//! transfer + coordination microseconds explicitly (`PH-05` sec 5, 46, 49).

use memory_ascent_bc1_03::RevisionRef;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::io::{BufRead, BufReader, Write};
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdin, ChildStdout, Command, Stdio};
use std::time::{Duration, Instant};

pub const MAX_WIRE_FRAME_BYTES: usize = 1 << 20;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct NumericalSpaceSpec {
    pub producer_id: String,
    pub configuration_sha256: String,
    pub dimension: u32,
    pub metric: String,
    pub normalization: String,
    pub role: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct NumericalOccurrenceSpec {
    pub occurrence_id: String,
    pub kind: String,
    pub resource_id: String,
    pub revision_id: String,
    pub start: u64,
    pub end: u64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct NumericalBuildSummary {
    pub generation_resource_id: String,
    pub generation_revision_id: String,
    pub generation_id: String,
    pub space_id: String,
    pub representation_id: String,
    pub rows: usize,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct NumericalHitRecord {
    pub rank: usize,
    pub occurrence_id: String,
    pub ordinal: u32,
    pub resource_id: String,
    pub revision_id: String,
    pub start: u64,
    pub end: u64,
    pub score: f32,
    pub score_bits: u32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum NumericalCompleteness {
    ApproximateFullPopulation,
    ApproximateAuthorizedPopulation,
    RefinedGlobalShortlist { depth: usize },
    RefinedAuthorizedShortlist { depth: usize },
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct NumericalAcquireOutput {
    pub generation: RevisionRef,
    pub generation_id: String,
    pub space_id: String,
    pub representation_id: String,
    pub activation_id: u64,
    pub profile: String,
    pub historical_read: bool,
    pub completeness: NumericalCompleteness,
    pub integrity_scope: String,
    pub currentness_state: String,
    pub hits: Vec<NumericalHitRecord>,
    pub limitations: Vec<String>,
    pub worker_roundtrip_ns: u64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct NumericalResolveOutput {
    pub occurrence_id: String,
    pub resource_id: String,
    pub revision_id: String,
    pub start: u64,
    pub end: u64,
    pub evidence: String,
    pub evidence_sha256: String,
    pub currentness_state: String,
    pub worker_roundtrip_ns: u64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct WorkerError {
    pub code: String,
    pub message: String,
}

impl std::fmt::Display for WorkerError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}: {}", self.code, self.message)
    }
}

impl std::error::Error for WorkerError {}

/// Synchronous line-framed owner of `ph05-numerical-worker` bound to an isolated store.
pub struct NumericalWorkerSession {
    child: Child,
    stdin: ChildStdin,
    stdout: BufReader<ChildStdout>,
    pub total_transfer_ns: u64,
    active_rows: Option<usize>,
}

impl NumericalWorkerSession {
    pub fn active_rows(&self) -> Option<usize> {
        self.active_rows
    }

    pub fn child_pid(&self) -> u32 {
        self.child.id()
    }
    pub fn find_worker_binary() -> Result<PathBuf, WorkerError> {
        if let Ok(override_path) = std::env::var("PH06_NUMERICAL_WORKER") {
            let p = PathBuf::from(override_path);
            if p.exists() {
                return Ok(p);
            }
        }
        if let Ok(override_path) = std::env::var("PH05_NUMERICAL_WORKER") {
            let p = PathBuf::from(override_path);
            if p.exists() {
                return Ok(p);
            }
        }
        let manifest_dir = Path::new(env!("CARGO_MANIFEST_DIR"));
        let candidates = [
            manifest_dir.join("..\\..\\..\\worker-fb\\target\\release\\ph05-numerical-worker.exe"),
            manifest_dir.join("..\\..\\..\\worker-fb\\target\\debug\\ph05-numerical-worker.exe"),
        ];
        for cand in candidates {
            if cand.exists() {
                return Ok(cand);
            }
        }
        Err(WorkerError {
            code: "WORKER_MISSING".into(),
            message: "ph05-numerical-worker.exe not built in worker-fb/target/{release,debug}"
                .into(),
        })
    }

    pub fn open(store_path: &Path) -> Result<Self, WorkerError> {
        let bin = Self::find_worker_binary()?;
        Self::open_with_binary(store_path, &bin)
    }

    pub fn open_with_binary(store_path: &Path, bin: &Path) -> Result<Self, WorkerError> {
        let mut child = Command::new(bin)
            .arg("--store")
            .arg(store_path)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .map_err(|e| WorkerError {
                code: "SPAWN_FAILED".into(),
                message: e.to_string(),
            })?;
        let stdin = child.stdin.take().ok_or_else(|| WorkerError {
            code: "SPAWN_FAILED".into(),
            message: "missing stdin handle".into(),
        })?;
        let stdout = child.stdout.take().ok_or_else(|| WorkerError {
            code: "SPAWN_FAILED".into(),
            message: "missing stdout handle".into(),
        })?;
        Ok(Self {
            child,
            stdin,
            stdout: BufReader::new(stdout),
            total_transfer_ns: 0,
            active_rows: None,
        })
    }

    pub fn is_alive(&mut self) -> bool {
        matches!(self.child.try_wait(), Ok(None))
    }

    pub fn force_terminate_for_test(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }

    fn read_bounded_response(&mut self) -> Result<Vec<u8>, WorkerError> {
        let mut buf = Vec::new();
        let mut total_len = 0usize;
        let mut oversized = false;
        loop {
            let available = self.stdout.fill_buf().map_err(|e| WorkerError {
                code: "PIPE_READ".into(),
                message: e.to_string(),
            })?;
            if available.is_empty() {
                if total_len == 0 {
                    return Err(WorkerError {
                        code: "WORKER_EOF".into(),
                        message: "worker closed stdout unexpectedly".into(),
                    });
                }
                break;
            }
            let newline_pos = available.iter().position(|&b| b == b'\n');
            let slice_end = newline_pos.unwrap_or(available.len());
            total_len = total_len.saturating_add(slice_end);
            if !oversized {
                if total_len > MAX_WIRE_FRAME_BYTES {
                    oversized = true;
                    buf.clear();
                } else {
                    buf.extend_from_slice(&available[..slice_end]);
                }
            }
            let consumed = newline_pos.map_or(available.len(), |p| p + 1);
            self.stdout.consume(consumed);
            if newline_pos.is_some() {
                break;
            }
        }
        if oversized {
            return Err(WorkerError {
                code: "RESPONSE_TOO_LARGE".into(),
                message: format!(
                    "worker response exceeded {MAX_WIRE_FRAME_BYTES}-byte frame limit ({total_len} bytes)"
                ),
            });
        }
        Ok(buf)
    }

    /// Sends raw UTF-8 wire bytes (testing server-side `FRAME_TOO_LARGE` without skipping the framing protocol).
    pub fn raw_wire_frame(&mut self, raw: &[u8]) -> Result<Value, WorkerError> {
        self.stdin.write_all(raw).map_err(|e| WorkerError {
            code: "PIPE_WRITE".into(),
            message: e.to_string(),
        })?;
        self.stdin.write_all(b"\n").map_err(|e| WorkerError {
            code: "PIPE_WRITE".into(),
            message: e.to_string(),
        })?;
        self.stdin.flush().map_err(|e| WorkerError {
            code: "PIPE_FLUSH".into(),
            message: e.to_string(),
        })?;
        let resp_bytes = self.read_bounded_response()?;
        let v: Value = serde_json::from_slice(&resp_bytes).map_err(|e| WorkerError {
            code: "MALFORMED_RESPONSE".into(),
            message: e.to_string(),
        })?;
        if v.get("ok").and_then(Value::as_bool) != Some(true) {
            let err = &v["error"];
            return Err(WorkerError {
                code: err["code"].as_str().unwrap_or("WORKER_ERROR").to_owned(),
                message: err["message"]
                    .as_str()
                    .unwrap_or("unknown error")
                    .to_owned(),
            });
        }
        Ok(v["result"].clone())
    }

    fn send(&mut self, req: Value) -> Result<(Value, u64), WorkerError> {
        let enforce_bound = req.get("op").and_then(Value::as_str) != Some("build_and_publish");
        let t0 = Instant::now();
        let line = serde_json::to_string(&req).map_err(|e| WorkerError {
            code: "SERIALIZE".into(),
            message: e.to_string(),
        })?;
        if enforce_bound && line.len() > MAX_WIRE_FRAME_BYTES {
            return Err(WorkerError {
                code: "FRAME_TOO_LARGE".into(),
                message: format!(
                    "request frame of {} bytes exceeds {MAX_WIRE_FRAME_BYTES}-byte bound",
                    line.len()
                ),
            });
        }
        writeln!(self.stdin, "{line}").map_err(|e| WorkerError {
            code: "PIPE_WRITE".into(),
            message: e.to_string(),
        })?;
        self.stdin.flush().map_err(|e| WorkerError {
            code: "PIPE_FLUSH".into(),
            message: e.to_string(),
        })?;

        let resp_bytes = self.read_bounded_response()?;
        let elapsed_ns = t0.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64;
        self.total_transfer_ns = self.total_transfer_ns.saturating_add(elapsed_ns);

        let v: Value = serde_json::from_slice(&resp_bytes).map_err(|e| WorkerError {
            code: "MALFORMED_RESPONSE".into(),
            message: e.to_string(),
        })?;
        if v.get("ok").and_then(Value::as_bool) != Some(true) {
            let err = &v["error"];
            return Err(WorkerError {
                code: err["code"].as_str().unwrap_or("WORKER_ERROR").to_owned(),
                message: err["message"]
                    .as_str()
                    .unwrap_or("unknown error")
                    .to_owned(),
            });
        }
        Ok((v["result"].clone(), elapsed_ns))
    }

    pub fn describe(&mut self) -> Result<Value, WorkerError> {
        let (res, _) = self.send(json!({"op": "describe"}))?;
        Ok(res)
    }

    pub fn inspect(
        &mut self,
        gen_resource: &str,
        gen_revision: &str,
    ) -> Result<Value, WorkerError> {
        let (res, _) = self.send(json!({
            "op": "inspect",
            "generation": {"resource_id": gen_resource, "revision_id": gen_revision}
        }))?;
        Ok(res)
    }

    #[allow(clippy::too_many_arguments)]
    pub fn build_and_publish(
        &mut self,
        label: &str,
        space: &NumericalSpaceSpec,
        bits: u8,
        exact_backed: bool,
        occurrences: &[NumericalOccurrenceSpec],
        vectors: &[f32],
        scratch_dir: &Path,
    ) -> Result<NumericalBuildSummary, WorkerError> {
        let occ_json: Vec<Value> = occurrences
            .iter()
            .map(|o| {
                json!({
                    "occurrence_id": o.occurrence_id,
                    "kind": o.kind,
                    "source": {"resource_id": o.resource_id, "revision_id": o.revision_id},
                    "start": o.start,
                    "end": o.end
                })
            })
            .collect();
        let retention = if exact_backed {
            "exact_backed"
        } else {
            "compressed_only"
        };
        let (res, _) = self.send(json!({
            "op": "build_and_publish",
            "label": label,
            "space": space,
            "bits": bits,
            "retention": retention,
            "occurrences": occ_json,
            "vectors": vectors,
            "scratch_dir": scratch_dir
        }))?;
        Ok(NumericalBuildSummary {
            generation_resource_id: res["receipt"]["generation"]["resource_id"]
                .as_str()
                .unwrap_or_default()
                .to_owned(),
            generation_revision_id: res["receipt"]["generation"]["revision_id"]
                .as_str()
                .unwrap_or_default()
                .to_owned(),
            generation_id: res["generation_id"].as_str().unwrap_or_default().to_owned(),
            space_id: res["space_id"].as_str().unwrap_or_default().to_owned(),
            representation_id: res["representation_id"]
                .as_str()
                .unwrap_or_default()
                .to_owned(),
            rows: res["rows"].as_u64().unwrap_or(0) as usize,
        })
    }

    pub fn activate(
        &mut self,
        gen_resource: &str,
        gen_revision: &str,
        refined: bool,
        require_current: bool,
    ) -> Result<Value, WorkerError> {
        let profile = if refined { "refined" } else { "compact" };
        let policy = if require_current {
            "require_current"
        } else {
            "allow_historical"
        };
        let (res, _) = self.send(json!({
            "op": "activate",
            "generation": {"resource_id": gen_resource, "revision_id": gen_revision},
            "profile": profile,
            "policy": policy
        }))?;
        self.active_rows = res["rows"].as_u64().map(|n| n as usize);
        Ok(res)
    }

    pub fn acquire(
        &mut self,
        space_id: &str,
        query: &[f32],
        top_k: usize,
        shortlist_depth: Option<usize>,
        require_current: bool,
        denied_revisions: &[RevisionRef],
    ) -> Result<NumericalAcquireOutput, WorkerError> {
        let (mode, depth_val) = match shortlist_depth {
            Some(d) => ("shortlist_exact_refined", Some(d)),
            None => ("approximate", None),
        };
        let policy = if require_current {
            "require_current"
        } else {
            "allow_historical"
        };
        let denied_json: Vec<Value> = denied_revisions
            .iter()
            .map(|r| json!({"resource_id": r.resource_id, "revision_id": r.revision_id}))
            .collect();
        let mut req = json!({
            "op": "acquire",
            "space_id": space_id,
            "query": query,
            "top_k": top_k,
            "mode": mode,
            "policy": policy,
            "denied_sources": denied_json
        });
        if let Some(d) = depth_val {
            req["depth"] = json!(d);
        }
        let (res, ns) = self.send(req)?;
        let comp: NumericalCompleteness = serde_json::from_value(res["completeness"].clone())
            .map_err(|e| WorkerError {
                code: "PARSE_COMPLETENESS".into(),
                message: e.to_string(),
            })?;
        let mut hits = Vec::new();
        if let Some(arr) = res["hits"].as_array() {
            for h in arr {
                hits.push(NumericalHitRecord {
                    rank: h["rank"].as_u64().unwrap_or(0) as usize,
                    occurrence_id: h["occurrence_id"].as_str().unwrap_or_default().to_owned(),
                    ordinal: h["ordinal"].as_u64().unwrap_or(0) as u32,
                    resource_id: h["source"]["resource_id"]
                        .as_str()
                        .unwrap_or_default()
                        .to_owned(),
                    revision_id: h["source"]["revision_id"]
                        .as_str()
                        .unwrap_or_default()
                        .to_owned(),
                    start: h["start"].as_u64().unwrap_or(0),
                    end: h["end"].as_u64().unwrap_or(0),
                    score: h["score"].as_f64().unwrap_or(0.0) as f32,
                    score_bits: h["score_bits"].as_u64().unwrap_or(0) as u32,
                });
            }
        }
        let limitations = res["limitations"]
            .as_array()
            .map(|a| {
                a.iter()
                    .filter_map(Value::as_str)
                    .map(str::to_owned)
                    .collect()
            })
            .unwrap_or_default();

        Ok(NumericalAcquireOutput {
            generation: RevisionRef::new(
                res["generation"]["resource_id"]
                    .as_str()
                    .unwrap_or_default(),
                res["generation"]["revision_id"]
                    .as_str()
                    .unwrap_or_default(),
            ),
            generation_id: res["generation_id"].as_str().unwrap_or_default().to_owned(),
            space_id: res["space_id"].as_str().unwrap_or_default().to_owned(),
            representation_id: res["representation_id"]
                .as_str()
                .unwrap_or_default()
                .to_owned(),
            activation_id: res["activation_id"].as_u64().unwrap_or(0),
            profile: res["profile"].as_str().unwrap_or_default().to_owned(),
            historical_read: res["historical_read"].as_bool().unwrap_or(false),
            completeness: comp,
            integrity_scope: res["integrity_scope"]
                .as_str()
                .unwrap_or_default()
                .to_owned(),
            currentness_state: res["currentness"]["state"]
                .as_str()
                .unwrap_or_default()
                .to_owned(),
            hits,
            limitations,
            worker_roundtrip_ns: ns,
        })
    }

    pub fn resolve(
        &mut self,
        gen_resource: &str,
        gen_revision: &str,
        ordinal: u32,
        require_current: bool,
        denied_revisions: &[RevisionRef],
    ) -> Result<NumericalResolveOutput, WorkerError> {
        let policy = if require_current {
            "require_current"
        } else {
            "allow_historical"
        };
        let denied_json: Vec<Value> = denied_revisions
            .iter()
            .map(|r| json!({"resource_id": r.resource_id, "revision_id": r.revision_id}))
            .collect();
        let (res, ns) = self.send(json!({
            "op": "resolve",
            "generation": {"resource_id": gen_resource, "revision_id": gen_revision},
            "ordinal": ordinal,
            "policy": policy,
            "denied_sources": denied_json
        }))?;
        Ok(NumericalResolveOutput {
            occurrence_id: res["occurrence_id"].as_str().unwrap_or_default().to_owned(),
            resource_id: res["source"]["resource_id"]
                .as_str()
                .unwrap_or_default()
                .to_owned(),
            revision_id: res["source"]["revision_id"]
                .as_str()
                .unwrap_or_default()
                .to_owned(),
            start: res["start"].as_u64().unwrap_or(0),
            end: res["end"].as_u64().unwrap_or(0),
            evidence: res["evidence"].as_str().unwrap_or_default().to_owned(),
            evidence_sha256: res["evidence_sha256"]
                .as_str()
                .unwrap_or_default()
                .to_owned(),
            currentness_state: res["currentness"].as_str().unwrap_or_default().to_owned(),
            worker_roundtrip_ns: ns,
        })
    }

    pub fn release(&mut self) -> Result<Value, WorkerError> {
        let (res, _) = self.send(json!({"op": "release"}))?;
        self.active_rows = None;
        Ok(res)
    }
}

impl Drop for NumericalWorkerSession {
    fn drop(&mut self) {
        let _ = writeln!(self.stdin, "{{\"op\":\"shutdown\"}}");
        let _ = self.stdin.flush();
        for _ in 0..40 {
            if matches!(self.child.try_wait(), Ok(Some(_))) {
                return;
            }
            std::thread::sleep(Duration::from_millis(5));
        }
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}
