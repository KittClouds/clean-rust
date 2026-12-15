use super::*;
use anyhow::{anyhow, bail};
use std::{
    ffi::OsString,
    io::{BufRead, BufReader, Read, Write},
    os::windows::process::CommandExt,
    path::Path,
    process::{Child, ChildStdin, ChildStdout, Command, Stdio},
    sync::{mpsc, Mutex, OnceLock},
    time::Duration,
};

const MAX_ORRAENIX_RESPONSE: usize = 12 * 1024 * 1024;

struct PersistentWorker {
    exe: OsString,
    cfg: OsString,
    child: Child,
    stdin: ChildStdin,
    stdout: BufReader<ChildStdout>,
    next_id: u64,
}

impl PersistentWorker {
    fn spawn(exe: OsString, cfg: OsString) -> Result<Self> {
        let mut child = Command::new(&exe)
            .arg("serve")
            .arg(&cfg)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .creation_flags(0x08000000)
            .spawn()?;
        let mut stdin = child.stdin.take().expect("piped stdin");
        let stdout_raw = child.stdout.take().expect("piped stdout");
        let mut stdout = BufReader::with_capacity(64 * 1024, stdout_raw);

        writeln!(
            stdin,
            "{}",
            json!({"jsonrpc":"2.0","id":1,"method":"initialize","params":{
                "protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"orraenix","version":"0.2.0"}
            }})
        )?;
        writeln!(
            stdin,
            "{}",
            json!({"jsonrpc":"2.0","method":"notifications/initialized"})
        )?;
        stdin.flush()?;

        let mut line = Vec::new();
        if stdout
            .by_ref()
            .take((MAX_ORRAENIX_RESPONSE + 2) as u64)
            .read_until(b'\n', &mut line)?
            == 0
            || line.len() > MAX_ORRAENIX_RESPONSE + 1
        {
            let _ = child.kill();
            let _ = child.wait();
            bail!("ORRÆA worker initialization failed");
        }
        let v: Value = serde_json::from_slice(&line)?;
        if v["id"] != 1 || v.get("error").is_some() {
            let _ = child.kill();
            let _ = child.wait();
            bail!("ORRÆA worker initialization rejected");
        }

        Ok(Self {
            exe,
            cfg,
            child,
            stdin,
            stdout,
            next_id: 2,
        })
    }

    fn matches(&mut self, exe: &OsString, cfg: &OsString) -> bool {
        self.exe == *exe && self.cfg == *cfg && self.child.try_wait().ok().flatten().is_none()
    }

    fn call_sync(&mut self, tool: &str, args: &Value) -> Result<Value> {
        let id = self.next_id;
        self.next_id = self.next_id.saturating_add(1);
        writeln!(
            self.stdin,
            "{}",
            json!({"jsonrpc":"2.0","id":id,"method":"tools/call",
                "params":{"name":tool,"arguments":args}})
        )?;
        self.stdin.flush()?;

        let mut line = Vec::new();
        if self
            .stdout
            .by_ref()
            .take((MAX_ORRAENIX_RESPONSE + 2) as u64)
            .read_until(b'\n', &mut line)?
            == 0
            || line.len() > MAX_ORRAENIX_RESPONSE + 1
        {
            bail!("ORRÆA response unavailable or oversized");
        }
        let v: Value = serde_json::from_slice(&line)?;
        if v["id"] != id {
            bail!("ORRÆA protocol response id mismatch");
        }
        if let Some(err) = v.get("error") {
            let msg = err["message"].as_str().unwrap_or("ORRÆA protocol request failed");
            bail!("{msg}");
        }
        let content = v["result"]["content"][0]["text"]
            .as_str()
            .ok_or_else(|| anyhow!("ORRÆA response missing content"))?;
        if v["result"]["isError"] == true {
            bail!("{content}");
        }
        Ok(serde_json::from_str(content)?)
    }
}

impl Drop for PersistentWorker {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

fn worker_slot() -> &'static Mutex<Option<PersistentWorker>> {
    static WORKER: OnceLock<Mutex<Option<PersistentWorker>>> = OnceLock::new();
    WORKER.get_or_init(|| Mutex::new(None))
}

struct CachedGraph {
    exe: OsString,
    cfg: OsString,
    data: super::super::research_graph::ResearchGraphData,
}

fn graph_cache() -> &'static Mutex<Option<CachedGraph>> {
    static CACHE: OnceLock<Mutex<Option<CachedGraph>>> = OnceLock::new();
    CACHE.get_or_init(|| Mutex::new(None))
}

pub(super) fn is_access_denied_error(msg: &str) -> bool {
    let lower = msg.to_ascii_lowercase();
    msg.contains("RESOURCE_UNAVAILABLE_OR_DENIED")
        || lower.contains("permission denied")
        || lower.contains("access denied")
        || lower.contains("revoked")
        || lower.contains("unauthorized")
        || lower.contains("not available to this host")
        || lower.contains("domain is not available")
}

fn is_write_tool(tool: &str) -> bool {
    matches!(
        tool,
        "document_publish"
            | "document_patch"
            | "annotation_publish"
            | "working_observation"
            | "connection_propose"
            | "research_publish"
            | "lifeboat_create"
            | "lifeboat_update"
            | "lifeboat_checkpoint"
            | "lifeboat_prune"
            | "lifeboat_fork"
            | "lifeboat_merge"
            | "lifeboat_archive"
            | "view_refresh"
    )
}

pub(crate) fn enabled() -> bool {
    std::env::var_os("ORRAENIX_HOST_CONFIG").is_some()
        || std::env::var_os("ORRAENIX_WORKSPACE_EXE").is_some()
}

#[derive(Clone, Copy, Debug)]
pub enum WorkbenchView {
    Orientation,
    Lifeboats,
    ResumeProject,
    Procedures,
    Observatory,
}

fn workbench(view: WorkbenchView) -> Result<LabResultPayload> {
    let (label, data) = match view {
        WorkbenchView::Orientation => {
            let id = std::env::var("ORRAENIX_ORIENTATION")
                .context("Select an orientation in the host launch settings")?;
            (
                "Project orientation",
                call(
                    "project_orientation",
                    json!({"domain":"notebook","local_id":id}),
                )?,
            )
        }
        WorkbenchView::Lifeboats => (
            "Project Lifeboats",
            call("lifeboat_list", json!({"domain":"notebook","limit":12}))?,
        ),
        WorkbenchView::ResumeProject => {
            let project = std::env::var("ORRAENIX_PROJECT")
                .context("Select a project in the host launch settings")?;
            let capsules = call(
                "lifeboat_list",
                json!({"domain":"notebook","project_id":project,"limit":12}),
            )?;
            let active: Vec<_> = capsules
                .as_array()
                .into_iter()
                .flatten()
                .filter(|capsule| capsule["status"] == "active")
                .collect();
            let [capsule] = active.as_slice() else {
                bail!("Select an exact capsule through workspace MCP when the project has zero or multiple active Lifeboats");
            };
            (
                "Resume project",
                call(
                    "lifeboat_resume",
                    json!({"domain":"notebook","request":{"capsule":reference(capsule),"max_bytes":16000,
                   "expand_item_ids":[],"expand_references":false,"reference_excerpt_bytes":0}}),
                )?,
            )
        }
        WorkbenchView::Procedures => (
            "Computational inheritance",
            call(
                "records_list",
                json!({"domain":"library","family":"functional","limit":16}),
            )?,
        ),
        WorkbenchView::Observatory => (
            "Observatory",
            json!({
                "representations":call("representations",json!({"domain":"library"}))?,
                "maintenance":call("maintenance_list",json!({"domain":"notebook","limit":12}))?,
            }),
        ),
    };
    let content = if let Some(t) = data["payload"]["rendered_text"].as_str() {
        t.to_owned()
    } else {
        serde_json::to_string_pretty(&data)?
    };
    let summary = LabArtifactContent {
        artifact_id: String::new(),
        title: label.into(),
        rel_path: "ORRÆA workspace".into(),
        sha256: String::new(),
        exposure_status: "native projection".into(),
        total_bytes: content.len() as u64,
        returned_bytes: content.len(),
        content,
    };
    if matches!(view, WorkbenchView::Orientation) {
        let members: Vec<_> = data["visible_members"]
            .as_array()
            .into_iter()
            .flatten()
            .map(|member| row(member, "notebook"))
            .collect();
        Ok(LabResultPayload::Orientation {
            summary,
            members: LabSearchSnapshot {
                query: "Orientation evidence".into(),
                v3_records: super::lab::parse_v3_records(Some(&Value::Array(members))),
                artifacts: vec![],
                latency_ms: 0,
            },
        })
    } else {
        Ok(LabResultPayload::Artifact(summary))
    }
}

pub(crate) fn call(tool: &str, args: Value) -> Result<Value> {
    let exe = std::env::var_os("ORRAENIX_WORKSPACE_EXE")
        .ok_or_else(|| anyhow!("ORRÆA executable unavailable"))?;
    let cfg = std::env::var_os("ORRAENIX_HOST_CONFIG")
        .ok_or_else(|| anyhow!("ORRÆA host configuration unavailable"))?;
    if !Path::new(&exe).is_absolute() || !Path::new(&cfg).is_absolute() {
        bail!("ORRÆA launch paths must be absolute");
    }

    let mut slot = worker_slot()
        .lock()
        .map_err(|_| anyhow!("ORRÆA worker lock poisoned"))?;
    let mut worker = match slot.take() {
        Some(mut w) => {
            if w.matches(&exe, &cfg) {
                w
            } else {
                drop(w);
                PersistentWorker::spawn(exe.clone(), cfg.clone())?
            }
        }
        None => PersistentWorker::spawn(exe.clone(), cfg.clone())?,
    };

    let timeout = if matches!(tool, "graph_snapshot" | "archive_search" | "recall") {
        Duration::from_secs(30)
    } else {
        Duration::from_secs(12)
    };
    let tool_owned = tool.to_owned();
    let args_clone = args.clone();
    let (send, recv) = mpsc::sync_channel(1);
    std::thread::spawn(move || {
        let res = worker.call_sync(&tool_owned, &args_clone);
        let _ = send.send((worker, res));
    });

    match recv.recv_timeout(timeout) {
        Ok((worker, Ok(val))) => {
            *slot = Some(worker);
            Ok(val)
        }
        Ok((mut worker, Err(err))) => {
            // If a read failed due to broken worker pipe, respawn once cleanly.
            // Never auto-retry writes to preserve exact idempotency semantics.
            let broken = worker.child.try_wait().ok().flatten().is_some()
                || err.to_string().contains("unavailable or oversized");
            if !broken {
                *slot = Some(worker);
                return Err(err);
            }
            drop(worker);
            if is_write_tool(tool) {
                return Err(err);
            }
            let mut fresh = PersistentWorker::spawn(exe, cfg)?;
            let retry = fresh.call_sync(tool, &args);
            if retry.is_ok() {
                *slot = Some(fresh);
            }
            retry
        }
        Err(_) => {
            // Timeout leaves the background worker to exit when its pipe drops;
            // next call spawns a fresh worker. Never auto-retry writes.
            Err(anyhow!("ORRÆA request timed out or worker disconnected"))
        }
    }
}

fn string<'a>(v: &'a Value, k: &str) -> &'a str {
    v[k].as_str().unwrap_or_default()
}
fn reference(v: &Value) -> Value {
    json!({"key":v["key"],"revision_id":v["revision_id"]})
}
fn address(r: &Value) -> String {
    let key = &r["key"];
    format!(
        "research:{}/{}@{}",
        string(key, "domain_id"),
        string(key, "local_id"),
        string(r, "revision_id")
    )
}
fn graph_key(r: &Value) -> String {
    let key = r["key"].clone();
    // Use one representation for references built locally and references read from MCP.
    let material = json!([key["domain_id"], key["local_id"], r["revision_id"]]);
    format!(
        "research:{}",
        blake3::hash(material.to_string().as_bytes()).to_hex()
    )
}
fn row(v: &Value, origin: &str) -> Value {
    let r = reference(v);
    let handle = json!({"origin":origin,"reference":r}).to_string();
    json!({"key":graph_key(&r),"kind":v["record_kind"],"title":v["title"],
        "authority_status":v["lifecycle"],"evidence_sha256":v["payload_digest"],
        "summary":format!("{} · {}",string(&v["key"],"domain_id"),string(v,"revision_id")),
        "linked_artifact_id":handle})
}

pub(super) fn execute(action: LabAction) -> Result<LabResultPayload> {
    let started = std::time::Instant::now();
    Ok(match action {
        LabAction::Workbench(view) => workbench(view)?,
        LabAction::SearchLibrary { query } => {
            let packet = call(
                "archive_search",
                json!({"domains":["library","notebook"],"query":query,"limit":12}),
            )?;
            let mut records = Vec::new();
            let mut artifacts = Vec::new();
            for domain in packet["domains"].as_array().into_iter().flatten() {
                for v in domain["records"].as_array().into_iter().flatten() {
                    let r = row(v, string(domain, "domain"));
                    if v["family"] == "source" {
                        artifacts.push(LabArtifactSummary {
                            artifact_id: string(&r, "linked_artifact_id").into(),
                            campaign: string(domain, "domain").into(),
                            title: string(v, "title").into(),
                            rel_path: address(&reference(v)),
                            sha256: string(v, "payload_digest").into(),
                            exposure_status: string(v, "access_tier").into(),
                        });
                    }
                    records.push(r);
                }
            }
            LabResultPayload::Search(LabSearchSnapshot {
                query,
                v3_records: super::lab::parse_v3_records(Some(&Value::Array(records))),
                artifacts,
                latency_ms: started.elapsed().as_millis() as u64,
            })
        }
        LabAction::FetchPainSignals => {
            let packet = call(
                "archive_search",
                json!({"domains":["library"],"query":"pain signal","limit":12}),
            )?;
            let records = packet["domains"][0]["records"]
                .as_array()
                .into_iter()
                .flatten()
                .filter(|v| string(v, "record_kind") == "pain_signal")
                .map(|v| row(v, "library"))
                .collect();
            LabResultPayload::PainSignals(super::lab::parse_v3_records(Some(&Value::Array(
                records,
            ))))
        }
        LabAction::ReadArtifact { artifact_id, title } => {
            let handle: Value = serde_json::from_str(&artifact_id)?;
            let origin = &handle["origin"];
            let r = &handle["reference"];
            let meta = call("record_inspect", json!({"domain":origin,"reference":r}))
                .map_err(|e| {
                    anyhow!("Access or revision check failed for {}: {e}", address(r))
                })?;
            let is_current = meta["is_current"].as_bool().unwrap_or(true);
            let length = meta["payload_length"].as_u64().unwrap_or(0);
            let mut shown = String::new();
            if length <= 16384 {
                if let Ok(data) = call(
                    "source_read",
                    json!({"domain":origin,"reference":r,"length":length}),
                ) {
                    shown = string(&data, "data").into();
                }
            }
            if shown.is_empty() && length > 0 {
                shown =
                    "Exact payload requires bounded source access through workspace MCP.".into();
            }
            let returned_bytes = if shown.starts_with("Exact payload requires") {
                0
            } else {
                shown.len()
            };
            if !is_current {
                shown = format!(
                    "⚠ HISTORICAL REVISION (a newer revision is now current in ORRÆNIX)\n\n{shown}"
                );
            }
            if let Ok(bindings) = call(
                "evidence_list",
                json!({"domain":origin,"reference":r,"limit":4}),
            ) {
                for b in bindings.as_array().into_iter().flatten() {
                    let id = &b["binding_id"];
                    if let Ok(evidence) = call(
                        "evidence_read",
                        json!({"domain":origin,"reference":r,"binding_id":id}),
                    ) {
                        if let Ok(bytes) =
                            serde_json::from_value::<Vec<u8>>(evidence["data"].clone())
                        {
                            if let Ok(text) = String::from_utf8(bytes) {
                                shown.push_str(&format!(
                                    "\n\n{} · {} [{}..{}]\n{}",
                                    string(b, "evidence_role"),
                                    address(&b["source"]),
                                    b["byte_start"],
                                    b["byte_end"],
                                    text
                                ));
                            }
                        }
                    }
                }
            }
            LabResultPayload::Artifact(LabArtifactContent {
                artifact_id,
                title,
                rel_path: address(r),
                sha256: string(&meta, "payload_digest").into(),
                exposure_status: format!(
                    "{} · {} · {}",
                    string(&meta, "lifecycle"),
                    string(&meta, "access_tier"),
                    if is_current { "current" } else { "historical (superseded)" }
                ),
                total_bytes: length,
                returned_bytes,
                content: shown,
            })
        }
        LabAction::FetchResearchGraph => {
            let exe = std::env::var_os("ORRAENIX_WORKSPACE_EXE").unwrap_or_default();
            let cfg = std::env::var_os("ORRAENIX_HOST_CONFIG").unwrap_or_default();
            let known_commit = graph_cache().lock().ok().and_then(|g| {
                g.as_ref()
                    .filter(|c| c.exe == exe && c.cfg == cfg)
                    .map(|c| c.data.generation_commit_id.clone())
            });
            let mut req = json!({
                "domains": ["library", "notebook"],
                "max_nodes": 16_384,
                "max_edges": 32_768
            });
            if let Some(commit) = known_commit.as_deref() {
                req["known_commit_id"] = json!(commit);
            }
            match call("graph_snapshot", req) {
                Ok(snap) => {
                    if snap["unchanged"] == true {
                        if let Ok(guard) = graph_cache().lock() {
                            if let Some(cached) =
                                guard.as_ref().filter(|c| c.exe == exe && c.cfg == cfg)
                            {
                                let mut data = cached.data.clone();
                                data.latency_ms = started.elapsed().as_millis() as u64;
                                return Ok(LabResultPayload::ResearchGraph(data));
                            }
                        }
                    }
                    let data =
                        super::super::research_graph::build_research_graph_from_orraenix_snapshot(
                            &snap,
                            started.elapsed().as_millis() as u64,
                        );
                    if let Ok(mut guard) = graph_cache().lock() {
                        *guard = Some(CachedGraph {
                            exe,
                            cfg,
                            data: data.clone(),
                        });
                    }
                    LabResultPayload::ResearchGraph(data)
                }
                Err(err) if err.to_string().contains("unknown tool") => {
                    // Graceful compatibility fallback for older workers without graph_snapshot.
                    let graph = match call(
                        "research_graph",
                        json!({"domain":"library","limit":96,"hops":2}),
                    ) {
                        Ok(g) => g,
                        Err(fallback_err) => {
                            let msg = fallback_err.to_string();
                            let access_denied = is_access_denied_error(&msg);
                            if access_denied {
                                if let Ok(mut guard) = graph_cache().lock() {
                                    *guard = None;
                                }
                            }
                            return Ok(LabResultPayload::ResearchGraphError {
                                message: msg,
                                access_denied,
                            });
                        }
                    };
                    let nodes: Vec<_> = graph["nodes"]
                        .as_array()
                        .into_iter()
                        .flatten()
                        .map(|v| row(v, "library"))
                        .collect();
                    let hits: Vec<_> = graph["edges"]
                        .as_array()
                        .into_iter()
                        .flatten()
                        .filter_map(|v| {
                            let e = &v["relation"];
                            let a = graph_key(&e["from"]);
                            let b = graph_key(&e["to"]);
                            let node = nodes.iter().find(|n| string(n, "key") == b)?;
                            Some(json!({
                                "node": node,
                                "via_edge": {
                                    "kind": e["relation_kind"],
                                    "source_key": a,
                                    "target_key": b,
                                    "relation_id": e["relation_id"],
                                    "rationale": e["rationale"],
                                    "created_commit_id": e["created_commit_id"],
                                    "provider_tool": "orraenix::research_graph",
                                    "relation_origin": v["origin"].as_str().unwrap_or("recorded_memory_relation")
                                }
                            }))
                        })
                        .collect();
                    let batches = [json!({"hits": hits})];
                    let mut data =
                        super::super::research_graph::build_research_graph_snapshot(
                            &nodes,
                            &[],
                            &batches,
                            started.elapsed().as_millis() as u64,
                        );
                    data.provider_tool = "orraenix::research_graph".into();
                    data.truncated = graph["truncated"].as_bool().unwrap_or(false);
                    LabResultPayload::ResearchGraph(data)
                }
                Err(err) => {
                    let msg = err.to_string();
                    let access_denied = is_access_denied_error(&msg);
                    if access_denied {
                        if let Ok(mut guard) = graph_cache().lock() {
                            *guard = None;
                        }
                    }
                    LabResultPayload::ResearchGraphError {
                        message: msg,
                        access_denied,
                    }
                }
            }
        }
        LabAction::FetchMansionDesk { domain, query } => {
            let d = if domain == "foxglove" {
                "foxglove"
            } else {
                "notebook"
            };
            let records = if let Some(query) = query.filter(|s| !s.trim().is_empty()) {
                let p = call(
                    "archive_search",
                    json!({"domains":[d],"query":query,"limit":12}),
                )?;
                p["domains"][0]["records"].clone()
            } else {
                call("records_list", json!({"domain":d,"limit":12}))?
            };
            let summaries = records
                .as_array()
                .into_iter()
                .flatten()
                .map(|v| LabNotebookNoteSummary {
                    note_id: string(&v["key"], "local_id").into(),
                    domain: d.into(),
                    author_id: string(v, "owner_principal_id").into(),
                    revision: 0,
                    note_type: string(v, "record_kind").into(),
                    title: string(v, "title").into(),
                    status: string(v, "lifecycle").into(),
                    authority: string(v, "access_tier").into(),
                    snippet: string(v, "revision_id").into(),
                })
                .collect();
            LabResultPayload::Desk(LabDeskSnapshot {
                domain,
                checkpoints: vec![],
                open_items: summaries,
                pending_designs: vec![],
                shared_peer_findings: vec![],
                unread_board_count: 0,
                search_hits: vec![],
                horizon_events: vec![],
                latency_ms: started.elapsed().as_millis() as u64,
            })
        }
        LabAction::RefreshBoard => {
            let records = call(
                "records_list",
                json!({"domain":"notebook","family":"collaborative","limit":24}),
            )?;
            let mut tasks = Vec::new();
            for v in records.as_array().into_iter().flatten() {
                let id = string(&v["key"], "local_id");
                if let Ok(task) = call("task_read", json!({"domain":"notebook","local_id":id})) {
                    tasks.push(LabBoardMessage {
                        sequence: tasks.len() as i64,
                        sender_agent_id: "ORRÆA".into(),
                        recipient_agent_id: None,
                        channel: "OBLIGATIONS".into(),
                        message_kind: string(&task[1], "status").into(),
                        review_verdict: None,
                        subject: Some(string(v, "title").into()),
                        attached_refs: vec![address(&reference(v))],
                        body: string(&task[1], "objective").into(),
                        created_at_utc: String::new(),
                    });
                }
            }
            LabResultPayload::Board(tasks)
        }
        LabAction::SaveMansionCheckpoint { .. } => bail!(
            "Select a Lifeboat and its expected revision through workspace MCP to checkpoint."
        ),
    })
}

pub(crate) fn smoke() -> Result<Value> {
    let LabResultPayload::Search(search) = execute(LabAction::SearchLibrary {
        query: "alignment".into(),
    })?
    else {
        bail!("unexpected search event")
    };
    let source = search
        .artifacts
        .first()
        .ok_or_else(|| anyhow!("fixture artifact unavailable"))?;
    let LabResultPayload::Artifact(artifact) = execute(LabAction::ReadArtifact {
        title: source.title.clone(),
        artifact_id: source.artifact_id.clone(),
    })?
    else {
        bail!("unexpected source event")
    };
    if !artifact.content.contains("Café 🦊") {
        bail!("fixture source differs");
    }
    let LabResultPayload::ResearchGraph(graph) = execute(LabAction::FetchResearchGraph)? else {
        bail!("unexpected graph event")
    };
    if !graph.edges.iter().any(|e| e.relation == "inspired_by") {
        bail!("recorded ancestry unavailable");
    }
    let mut receipt = json!({"search_records":search.v3_records.len(),"source_sha256":artifact.sha256,
        "source_address":artifact.rel_path,"source_bytes":artifact.returned_bytes,
        "graph_nodes":graph.nodes.len(),"graph_edges":graph.edges.len(),"recorded_inspired_by":true});
    if std::env::var_os("ORRAENIX_EXPECT_SCIENTIST_DEMO").is_some() {
        let observation = call(
            "record_current",
            json!({"domain":"notebook","local_id":"scientist-observation"}),
        )?;
        let capsules = call(
            "lifeboat_list",
            json!({"domain":"notebook","project_id":"alignment"}),
        )?;
        if observation["owner_principal_id"] != "fixture-scientist"
            || capsules[0]["revision_id"] != "capsule-2"
        {
            bail!("scientist write read-back did not match");
        }
        receipt["observation_revision"] = observation["revision_id"].clone();
        receipt["checkpoint_revision"] = capsules[0]["revision_id"].clone();
    }
    Ok(receipt)
}
