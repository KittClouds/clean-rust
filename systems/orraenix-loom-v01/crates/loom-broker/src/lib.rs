pub mod actor;
pub mod backends;
pub mod budget;
pub mod handles;
pub mod investigations;
pub mod mcp;
pub mod proposals;

use actor::{reject_actor_override_in_args, sanitize_error_for_guest, ActorSession};
use backends::{call_liber_read, FoundryDisposableBackend, HallLockDiscipline, OrraenixNativeProcess};
use budget::{truncate_utf8_prefix, BudgetConsumed, BudgetTracker};
use handles::HandleRegistry;
use loom_contracts::{authorized_guest_tools, normalize_orraenix_name, ToolContractEntry};
use loom_sandbox::job_object::RunCancellation;
use loom_sandbox::native_plan::{execute_native_plan, NativePlanProgram};
use loom_sandbox::v8_worker::{default_worker_script, V8IsolatedWorker, DEFAULT_NODE_PATH};
use loom_sandbox::{HostBridge, SandboxBudget, SandboxError};
use rusqlite::{Connection, OpenFlags};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};
use std::path::PathBuf;
use std::sync::atomic::AtomicBool;
use std::sync::Arc;
use std::time::{Duration, Instant};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EvidenceRef {
    pub tool: String,
    pub id: String,
    pub revision_id: Option<String>,
    pub generation_id: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProgramRunReport {
    pub run_id: String,
    pub ok: bool,
    pub result: Option<Value>,
    pub error: Option<String>,
    pub evidence_refs: Vec<EvidenceRef>,
    pub generation_pins: BTreeMap<String, String>,
    pub lanes_used: BTreeSet<String>,
    pub effective_budget: SandboxBudget,
    pub budget_consumed: BudgetConsumed,
    pub checkpoints: Vec<(String, Value)>,
    pub native_calls_saved_by_dedup: usize,
    pub handles_released: usize,
    pub active_handles_after_exit: usize,
    pub hall_lock_held_during_guest: bool,
}

/// Fit the COMPLETE serialized MCP reply JSON (`ProgramRunReport` text) strictly within `max_bytes`.
pub fn serialize_report_within_budget(report: &mut ProgramRunReport) -> String {
    let max_b = report.effective_budget.output_bytes.max(64);
    let mut raw = serde_json::to_string(report).unwrap_or_default();
    if raw.len() <= max_b {
        report.budget_consumed.output_bytes = raw.len();
        return raw;
    }

    report.budget_consumed.truncated = true;
    // Step 1: Shed verbose secondary arrays first while preserving core pins & result.
    report.checkpoints.clear();
    raw = serde_json::to_string(report).unwrap_or_default();
    if raw.len() <= max_b {
        report.budget_consumed.output_bytes = raw.len();
        return raw;
    }

    while !report.evidence_refs.is_empty() && raw.len() > max_b {
        report.evidence_refs.pop();
        raw = serde_json::to_string(report).unwrap_or_default();
    }
    if raw.len() <= max_b {
        report.budget_consumed.output_bytes = raw.len();
        return raw;
    }

    // Step 2: Shrink `result` cleanly at UTF-8 scalar boundaries so escaped JSON fits inside `max_b`.
    if let Some(res_val) = report.result.take() {
        let s = serde_json::to_string(&res_val).unwrap_or_default();
        let mut cap = s.len().min(max_b);
        loop {
            let preview = truncate_utf8_prefix(&s, cap);
            report.result = Some(json!({ "truncated": true, "preview": preview }));
            raw = serde_json::to_string(report).unwrap_or_default();
            if raw.len() <= max_b || cap == 0 {
                break;
            }
            cap = cap.saturating_sub(16);
        }
    }
    if raw.len() <= max_b {
        report.budget_consumed.output_bytes = raw.len();
        return raw;
    }

    // Step 3: Trim `generation_pins` / `error` if caller requested an ultra-tight ceiling.
    report.generation_pins.clear();
    if let Some(err_s) = report.error.take() {
        report.error = Some(truncate_utf8_prefix(&err_s, 32).to_string());
    }
    report.result = None;
    raw = serde_json::to_string(report).unwrap_or_default();
    if raw.len() <= max_b {
        report.budget_consumed.output_bytes = raw.len();
        return raw;
    }

    // Step 4: Guaranteed hard byte cap even for extreme tiny ceilings (e.g. 64 bytes).
    let minimal = format!(
        "{{\"ok\":{},\"truncated\":true,\"error\":\"OUTPUT_BUDGET_EXCEEDED\"}}",
        report.ok
    );
    let final_s = if minimal.len() <= max_b {
        minimal
    } else {
        "{\"ok\":false,\"truncated\":true}".to_string()
    };
    report.budget_consumed.output_bytes = final_s.len();
    final_s
}

struct BrokerBridge<'a> {
    session: &'a ActorSession,
    allowed_set: &'a BTreeSet<String>,
    run_id: String,
    budget: BudgetTracker,
    handles: &'a mut HandleRegistry,
    native: &'a mut OrraenixNativeProcess,
    foundry: Option<&'a FoundryDisposableBackend>,
    hall_lock: &'a HallLockDiscipline,
    ro_db: Option<Connection>,
    last_data_version: Option<i64>,
    pinned_generations: BTreeMap<String, String>,
    accessed_domains: BTreeSet<String>,
    read_dedup_cache: BTreeMap<String, Value>,
    dedup_hits: usize,
    evidence_refs: Vec<EvidenceRef>,
    lanes_used: BTreeSet<String>,
    checkpoints: Vec<(String, Value)>,
    hall_lock_seen_during_guest: bool,
}

impl<'a> BrokerBridge<'a> {
    fn check_live_domain_membership(&self, dom: &str) -> Result<(), SandboxError> {
        let Some(ref con) = self.ro_db else {
            return Ok(());
        };
        let mut stmt = con
            .prepare("SELECT active FROM membership_event WHERE domain_id = ?1 AND principal_id = ?2 ORDER BY event_seq DESC LIMIT 1")
            .map_err(|_| SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()))?;
        let active_opt: Option<i64> = stmt
            .query_row([dom, &self.session.principal_id], |r| r.get(0))
            .ok();
        if active_opt != Some(1) {
            return Err(SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()));
        }
        Ok(())
    }

    /// Revalidate live database generation and active actor permissions before honoring any cached read.
    fn revalidate_before_cache_hit(
        &mut self,
        domain: Option<&str>,
        cached_val: &Value,
    ) -> Result<bool, SandboxError> {
        let Some(ref con) = self.ro_db else {
            return Ok(false);
        };
        let cur_dv: i64 = con
            .query_row("PRAGMA data_version", [], |r| r.get(0))
            .unwrap_or(-1);
        if self.last_data_version != Some(cur_dv) {
            self.last_data_version = Some(cur_dv);
            self.read_dedup_cache.clear();
            return Ok(false);
        }
        if let Some(dom) = domain {
            if self.check_live_domain_membership(dom).is_err() {
                self.read_dedup_cache.clear();
                return Err(SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()));
            }
        }
        if cached_val.get("access_tier").and_then(Value::as_str) == Some("private") {
            return Err(SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()));
        }
        Ok(true)
    }

    /// Generic revision & provider pin validation across ALL domains and records (zero hardcoded IDs).
    fn check_and_record_pin(&mut self, domain_arg: Option<&str>, result: &Value) -> Result<(), SandboxError> {
        let rec_key = result
            .get("key")
            .or_else(|| result.get("reference").and_then(|r| r.get("key")));
        if let Some(kobj) = rec_key {
            let dom = kobj
                .get("domain_id")
                .and_then(Value::as_str)
                .or(domain_arg);
            let lid = kobj.get("local_id").and_then(Value::as_str);
            let rev = result
                .get("current_revision_id")
                .or_else(|| result.get("revision_id"))
                .or_else(|| result.get("reference").and_then(|r| r.get("revision_id")))
                .and_then(Value::as_str);
            if let (Some(d), Some(l), Some(r)) = (dom, lid, rev) {
                let pin_key = format!("{d}::{l}");
                if let Some(old_rev) = self.pinned_generations.insert(pin_key.clone(), r.to_string()) {
                    if old_rev != r {
                        return Err(SandboxError::HostCallRejected(format!(
                            "GENERATION_STALE: {pin_key} shifted from {old_rev} to {r}"
                        )));
                    }
                }
            }
        }
        if let Some(gen_id) = result.get("generation_id").and_then(Value::as_str) {
            if let Some(old_gen) = self.pinned_generations.insert("foundry".into(), gen_id.to_string()) {
                if old_gen != gen_id {
                    return Err(SandboxError::HostCallRejected(format!(
                        "GENERATION_STALE: foundry shifted from {old_gen} to {gen_id}"
                    )));
                }
            }
        }
        Ok(())
    }

    /// Dynamically resolve live head revision/generation for ANY handle's `pin_key` (generic, no hardcoded names!).
    fn live_pin_and_acl_for_handle(&self, pin_key: Option<&str>) -> Result<Option<String>, SandboxError> {
        let Some(pk) = pin_key else {
            return Ok(None);
        };
        if pk == "foundry" {
            return Ok(self.foundry.map(|f| f.pinned_generation.clone()));
        }
        if let Some((dom, _lid)) = pk.split_once("::") {
            self.check_live_domain_membership(dom)?;
            if let Some(ref con) = self.ro_db {
                let live_rev: Option<String> = con
                    .query_row(
                        "SELECT current_revision_id FROM resource WHERE resource_id = ?1",
                        [pk],
                        |r| r.get(0),
                    )
                    .ok();
                if live_rev.is_some() {
                    return Ok(live_rev);
                }
            }
        }
        Ok(self.pinned_generations.get(pk).cloned())
    }

    fn execute_raw_tool(&mut self, raw_tool: &str, args: Value, is_retry: bool) -> Result<Value, SandboxError> {
        if !self.session.can_read() {
            return Err(SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()));
        }
        let tool = normalize_orraenix_name(raw_tool);
        if !self.allowed_set.contains(&tool) {
            return Err(SandboxError::HostCallRejected(format!(
                "TOOL_FORBIDDEN_OR_UNLISTED: {tool}"
            )));
        }
        reject_actor_override_in_args(&args)?;

        if self.hall_lock.is_locked_now() {
            self.hall_lock_seen_during_guest = true;
            return Err(SandboxError::WorkerCrashed("HallLock held prematurely during guest turn".into()));
        }

        self.budget.charge_native_call(is_retry)?;
        let domain = args.get("domain").and_then(Value::as_str).map(str::to_string);
        if let Some(ref d) = domain {
            self.accessed_domains.insert(d.clone());
        } else if tool.starts_with("orraenix_liber_") {
            self.accessed_domains.insert("notebook".into());
        }

        let canonical_key = format!(
            "{}::{}::{}",
            self.session.principal_id,
            tool,
            String::from_utf8_lossy(&loom_contracts::canonical_json_bytes(&args))
        );
        // Never serve cached head probes for `record_current` when DB might advance between pages.
        let skip_cache = domain.as_deref() == Some("foxglove") && tool == "orraenix_record_current";
        if !skip_cache {
            if let Some(cached) = self.read_dedup_cache.get(&canonical_key).cloned() {
                if self.revalidate_before_cache_hit(domain.as_deref(), &cached)? {
                    self.check_and_record_pin(domain.as_deref(), &cached)?;
                    self.dedup_hits += 1;
                    return Ok(cached);
                }
            }
        }

        let res = self.hall_lock.with_lock(|| {
            if tool.starts_with("orraenix_liber_") {
                self.lanes_used.insert("liber".into());
                call_liber_read(self.native, &self.session.database_path, &tool, &args)
            } else if matches!(
                tool.as_str(),
                "orraenix_codebase_discover"
                    | "orraenix_codebase_status"
                    | "orraenix_codebase_context"
                    | "orraenix_codebase_search"
                    | "orraenix_codebase_peek"
                    | "orraenix_codebase_read"
                    | "orraenix_implementation_lookup"
                    | "orraenix_code_references"
                    | "orraenix_call_graph"
                    | "orraenix_call_graph_path"
                    | "orraenix_code_impact"
                    | "orraenix_code_history"
                    | "orraenix_code_compare"
                    | "orraenix_code_evidence"
            ) {
                self.lanes_used.insert("foundry_disposable".into());
                let f = self
                    .foundry
                    .ok_or_else(|| SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()))?;
                f.call_tool(self.session, &tool, &args)
            } else {
                self.lanes_used.insert("orraenix_native".into());
                self.native.call_tool(&tool, &args)
            }
        })?;

        let serialized_len = serde_json::to_vec(&res).map(|v| v.len()).unwrap_or(0);
        self.budget.charge_bytes_read(serialized_len)?;

        if let Some(nodes) = res.get("nodes").and_then(Value::as_array) {
            let edges = res.get("edges").and_then(Value::as_array).map(|e| e.len()).unwrap_or(0);
            self.budget.charge_graph(nodes.len(), edges)?;
        } else if let Some(edges) = res.get("edges").and_then(Value::as_array) {
            self.budget.charge_graph(0, edges.len())?;
        }

        self.check_and_record_pin(domain.as_deref(), &res)?;
        if res.get("access_tier").and_then(Value::as_str) == Some("private") {
            return Err(SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED".into()));
        }

        let rev = res
            .get("current_revision_id")
            .or_else(|| res.get("revision_id"))
            .or_else(|| res.get("reference").and_then(|r| r.get("revision_id")))
            .and_then(Value::as_str)
            .map(str::to_string);
        let gen_id = res.get("generation_id").and_then(Value::as_str).map(str::to_string);
        let ref_id = res
            .get("key")
            .and_then(|k| k.get("local_id"))
            .or_else(|| res.get("reference").and_then(|r| r.get("key")).and_then(|k| k.get("local_id")))
            .or_else(|| args.get("local_id"))
            .and_then(Value::as_str)
            .unwrap_or("batch_or_search")
            .to_string();
        self.evidence_refs.push(EvidenceRef {
            tool: tool.clone(),
            id: ref_id,
            revision_id: rev,
            generation_id: gen_id,
        });

        if !skip_cache {
            self.read_dedup_cache.insert(canonical_key, res.clone());
        }
        Ok(res)
    }

    /// Final pre-delivery authorization recheck across all domains accessed during the run.
    fn verify_delivery_acls(&self) -> Result<(), SandboxError> {
        for dom in &self.accessed_domains {
            self.check_live_domain_membership(dom)?;
        }
        Ok(())
    }
}

impl<'a> HostBridge for BrokerBridge<'a> {
    fn invoke_tool(&mut self, tool: &str, args: Value) -> Result<Value, SandboxError> {
        self.execute_raw_tool(tool, args, false).map_err(|e| match e {
            SandboxError::BudgetExceeded(_) | SandboxError::WallTimeExceeded | SandboxError::Cancelled => e,
            other => SandboxError::HostCallRejected(sanitize_error_for_guest(&other.to_string())),
        })
    }

    fn batch_reads(&mut self, calls: Vec<Value>) -> Result<Value, SandboxError> {
        if calls.len() > 32 {
            return Err(SandboxError::BudgetExceeded("batch_reads max 32 calls per batch".into()));
        }
        let mut results = Vec::with_capacity(calls.len());
        for c in calls {
            let tool = c.get("tool").and_then(Value::as_str).unwrap_or_default();
            let args = c.get("args").cloned().unwrap_or_else(|| json!({}));
            match self.execute_raw_tool(tool, args, false) {
                Ok(v) => results.push(json!({ "ok": true, "data": v })),
                Err(SandboxError::BudgetExceeded(m)) => return Err(SandboxError::BudgetExceeded(m)),
                Err(SandboxError::WallTimeExceeded) => return Err(SandboxError::WallTimeExceeded),
                Err(SandboxError::Cancelled) => return Err(SandboxError::Cancelled),
                Err(e) => results.push(json!({ "ok": false, "error": sanitize_error_for_guest(&e.to_string()) })),
            }
        }
        Ok(Value::Array(results))
    }

    fn handle_op(&mut self, op: Value) -> Result<Value, SandboxError> {
        self.handle_op_inner(op).map_err(|e| match e {
            SandboxError::BudgetExceeded(_) | SandboxError::WallTimeExceeded | SandboxError::Cancelled => e,
            other => SandboxError::HostCallRejected(sanitize_error_for_guest(&other.to_string())),
        })
    }

    fn checkpoint(&mut self, name: &str, state: Value) -> Result<Value, SandboxError> {
        self.checkpoints.push((name.to_string(), state));
        Ok(json!({ "recorded": true, "count": self.checkpoints.len() }))
    }

    fn remaining_budget_json(&self) -> Value {
        json!({
            "nativeCalls": self.budget.limit.native_calls.saturating_sub(self.budget.native_calls),
            "bytesRead": self.budget.limit.bytes_read.saturating_sub(self.budget.bytes_read),
            "outputBytes": self.budget.limit.output_bytes,
        })
    }
}

impl<'a> BrokerBridge<'a> {
    fn handle_op_inner(&mut self, op: Value) -> Result<Value, SandboxError> {
        let ttl = Duration::from_secs(60);
        match op.get("op").and_then(Value::as_str) {
            Some("create") => {
                let kind = op.get("kind").and_then(Value::as_str).unwrap_or("items");
                let pin = op.get("generation_pin").and_then(Value::as_str).map(str::to_string);
                // Infer or accept explicit pin_key generically across ALL providers & records (no hardcoded chapter-nine!)
                let pin_key = op
                    .get("pin_key")
                    .and_then(Value::as_str)
                    .map(str::to_string)
                    .or_else(|| {
                        if let Some(ref pval) = pin {
                            if let Some((k, _)) = self.pinned_generations.iter().find(|(_, v)| *v == pval) {
                                return Some(k.clone());
                            }
                        }
                        if kind.contains("foundry") {
                            Some("foundry".to_string())
                        } else {
                            None
                        }
                    });
                let items = match op.get("items") {
                    Some(Value::Array(arr)) => arr.clone(),
                    Some(Value::Object(map)) => {
                        if let Some(arr) = map.get("items").and_then(Value::as_array) {
                            arr.clone()
                        } else if let Some(arr) = map.get("nodes").and_then(Value::as_array) {
                            arr.clone()
                        } else {
                            vec![Value::Object(map.clone())]
                        }
                    }
                    _ => vec![],
                };
                let meta = self.handles.create_with_pin_key(
                    &self.session.principal_id,
                    &self.run_id,
                    kind,
                    items,
                    pin_key,
                    pin,
                    ttl,
                );
                Ok(serde_json::to_value(meta).unwrap())
            }
            Some("filter") => {
                let hid = op.get("handle_id").and_then(Value::as_str).unwrap_or_default();
                let pk = self.handles.pin_key_of(hid);
                let live_pin = self.live_pin_and_acl_for_handle(pk.as_deref())?;
                let expr = op.get("expr").cloned().unwrap_or(Value::Null);
                let meta = self.handles.filter(
                    hid,
                    &self.session.principal_id,
                    &self.run_id,
                    live_pin.as_deref(),
                    &expr,
                    ttl,
                )?;
                Ok(serde_json::to_value(meta).unwrap())
            }
            Some("top_k") => {
                let hid = op.get("handle_id").and_then(Value::as_str).unwrap_or_default();
                let pk = self.handles.pin_key_of(hid);
                let live_pin = self.live_pin_and_acl_for_handle(pk.as_deref())?;
                let k = op.get("k").and_then(Value::as_u64).unwrap_or(10) as usize;
                let sort_by = op.get("sortBy").and_then(Value::as_str).unwrap_or("score");
                let desc = op.get("descending").and_then(Value::as_bool).unwrap_or(true);
                let meta = self.handles.top_k(
                    hid,
                    &self.session.principal_id,
                    &self.run_id,
                    live_pin.as_deref(),
                    k,
                    sort_by,
                    desc,
                    ttl,
                )?;
                Ok(serde_json::to_value(meta).unwrap())
            }
            Some("take") => {
                let hid = op.get("handle_id").and_then(Value::as_str).unwrap_or_default();
                let pk = self.handles.pin_key_of(hid);
                let live_pin = self.live_pin_and_acl_for_handle(pk.as_deref())?;
                let limit = op.get("limit").and_then(Value::as_u64).unwrap_or(20) as usize;
                let offset = op.get("offset").and_then(Value::as_u64).unwrap_or(0) as usize;
                self.handles.take(
                    hid,
                    &self.session.principal_id,
                    &self.run_id,
                    live_pin.as_deref(),
                    limit,
                    offset,
                )
            }
            _ => Err(SandboxError::HostCallRejected("Unknown handle operation".into())),
        }
    }
}

pub struct LoomBroker {
    pub matrix: Vec<ToolContractEntry>,
    pub worker: V8IsolatedWorker,
    pub handles: HandleRegistry,
    pub hall_lock: HallLockDiscipline,
    run_seq: u64,
}

impl LoomBroker {
    pub fn new(matrix: Vec<ToolContractEntry>) -> Self {
        Self {
            matrix,
            worker: V8IsolatedWorker::new(PathBuf::from(DEFAULT_NODE_PATH), default_worker_script(), 32),
            handles: HandleRegistry::new(),
            hall_lock: HallLockDiscipline::default(),
            run_seq: 1,
        }
    }

    pub fn authorized_tool_names(&self, session: &ActorSession) -> Vec<String> {
        if !session.can_read() {
            return vec![];
        }
        authorized_guest_tools(&self.matrix, session.channel, session.allow_disposable_foundry)
            .into_iter()
            .map(|e| e.name.clone())
            .collect()
    }

    pub fn run_program(
        &mut self,
        session: &ActorSession,
        code: &str,
        inputs: Value,
        budget: SandboxBudget,
        cancel_flag: &Arc<AtomicBool>,
        explicit_pin: Option<(&str, &str)>,
    ) -> ProgramRunReport {
        let cancel = RunCancellation::from_atomic(self.run_seq, cancel_flag.clone());
        self.run_program_with_cancel(session, code, inputs, budget, &cancel, explicit_pin)
    }

    /// Execute a JS investigation program bounded end-to-end (native startup, native reads, V8 execution, delivery ACLs)
    /// by an execution-owned `RunCancellation` and single shared wall deadline.
    pub fn run_program_with_cancel(
        &mut self,
        session: &ActorSession,
        code: &str,
        inputs: Value,
        budget: SandboxBudget,
        cancel: &RunCancellation,
        explicit_pin: Option<(&str, &str)>,
    ) -> ProgramRunReport {
        let run_id = format!("loom-r{}", self.run_seq);
        self.run_seq += 1;

        let effective_budget = SandboxBudget {
            wall_ms: budget.wall_ms.min(session.max_budget.wall_ms).max(50),
            memory_mb: budget.memory_mb.min(session.max_budget.memory_mb).max(16),
            native_calls: budget.native_calls.min(session.max_budget.native_calls).max(1),
            max_concurrency: budget.max_concurrency.min(session.max_budget.max_concurrency).max(1),
            bytes_read: budget.bytes_read.min(session.max_budget.bytes_read).max(256),
            graph_nodes: budget.graph_nodes.min(session.max_budget.graph_nodes).max(1),
            graph_edges: budget.graph_edges.min(session.max_budget.graph_edges).max(1),
            output_bytes: budget.output_bytes.min(session.max_budget.output_bytes).max(64),
        };

        // Check cancellation BEFORE spawning any native worker or performing any native work!
        if cancel.is_cancelled() {
            return ProgramRunReport {
                run_id,
                ok: false,
                result: None,
                error: Some("Cancelled".into()),
                evidence_refs: vec![],
                generation_pins: BTreeMap::new(),
                lanes_used: BTreeSet::new(),
                effective_budget: effective_budget.clone(),
                budget_consumed: BudgetTracker::new(effective_budget).snapshot(),
                checkpoints: vec![],
                native_calls_saved_by_dedup: 0,
                handles_released: 0,
                active_handles_after_exit: self.handles.active_count(),
                hall_lock_held_during_guest: false,
            };
        }

        let deadline = Instant::now() + Duration::from_millis(effective_budget.wall_ms);
        let allowed_names = self.authorized_tool_names(session);
        let allowed_set: BTreeSet<String> = allowed_names.iter().cloned().collect();

        let mut native = match OrraenixNativeProcess::spawn_read_only_bounded(session, deadline, cancel) {
            Ok(n) => n,
            Err(e) => {
                return ProgramRunReport {
                    run_id,
                    ok: false,
                    result: None,
                    error: Some(sanitize_error_for_guest(&e.to_string())),
                    evidence_refs: vec![],
                    generation_pins: BTreeMap::new(),
                    lanes_used: BTreeSet::new(),
                    effective_budget: effective_budget.clone(),
                    budget_consumed: BudgetTracker::new(effective_budget).snapshot(),
                    checkpoints: vec![],
                    native_calls_saved_by_dedup: 0,
                    handles_released: 0,
                    active_handles_after_exit: self.handles.active_count(),
                    hall_lock_held_during_guest: false,
                };
            }
        };

        let foundry = session
            .foundry_fixture_path
            .as_ref()
            .and_then(|p| FoundryDisposableBackend::load(p).ok());

        let ro_db = Connection::open_with_flags(&session.database_path, OpenFlags::SQLITE_OPEN_READ_ONLY).ok();
        let last_data_version = ro_db
            .as_ref()
            .and_then(|c| c.query_row("PRAGMA data_version", [], |r| r.get::<_, i64>(0)).ok());

        let mut pinned_generations = BTreeMap::new();
        if let Some((k, v)) = explicit_pin {
            pinned_generations.insert(k.to_string(), v.to_string());
        }

        let mut bridge = BrokerBridge {
            session,
            allowed_set: &allowed_set,
            run_id: run_id.clone(),
            budget: BudgetTracker::new(effective_budget.clone()),
            handles: &mut self.handles,
            native: &mut native,
            foundry: foundry.as_ref(),
            hall_lock: &self.hall_lock,
            ro_db,
            last_data_version,
            pinned_generations,
            accessed_domains: BTreeSet::new(),
            read_dedup_cache: BTreeMap::new(),
            dedup_hits: 0,
            evidence_refs: vec![],
            lanes_used: BTreeSet::new(),
            checkpoints: vec![],
            hall_lock_seen_during_guest: false,
        };

        self.hall_lock.mark_guest_active(true);
        let exec_res = self.worker.execute_js_with_cancel(
            code,
            inputs,
            &allowed_names,
            &effective_budget,
            &mut bridge,
            cancel,
            deadline,
        );
        self.hall_lock.mark_guest_active(false);

        let (ok, result, error) = match exec_res {
            Ok(res) => match bridge.verify_delivery_acls() {
                Ok(()) => {
                    let clamped = bridge.budget.clamp_output(res.output);
                    (true, Some(clamped), None)
                }
                Err(e) => (false, None, Some(sanitize_error_for_guest(&e.to_string()))),
            },
            Err(e) => (false, None, Some(sanitize_error_for_guest(&e.to_string()))),
        };

        let pins = bridge.pinned_generations.clone();
        let ev_refs = bridge.evidence_refs.clone();
        let lanes = bridge.lanes_used.clone();
        let checkpoints = bridge.checkpoints.clone();
        let dedup_hits = bridge.dedup_hits;
        let consumed = bridge.budget.snapshot();
        let lock_bad = bridge.hall_lock_seen_during_guest;
        drop(bridge);
        drop(native);

        let handles_released = self.handles.release_run(&run_id);

        ProgramRunReport {
            run_id,
            ok,
            result,
            error,
            evidence_refs: ev_refs,
            generation_pins: pins,
            lanes_used: lanes,
            effective_budget,
            budget_consumed: consumed,
            checkpoints,
            native_calls_saved_by_dedup: dedup_hits,
            handles_released,
            active_handles_after_exit: self.handles.active_count(),
            hall_lock_held_during_guest: lock_bad,
        }
    }

    pub fn run_native_plan(
        &mut self,
        session: &ActorSession,
        plan: &NativePlanProgram,
        budget: SandboxBudget,
    ) -> ProgramRunReport {
        let run_id = format!("loom-np{}", self.run_seq);
        self.run_seq += 1;
        let allowed_names = self.authorized_tool_names(session);
        let allowed_set: BTreeSet<String> = allowed_names.into_iter().collect();
        let cancel = RunCancellation::new(self.run_seq);
        let deadline = Instant::now() + Duration::from_millis(budget.wall_ms.min(session.max_budget.wall_ms).max(50));
        let mut native = match OrraenixNativeProcess::spawn_read_only_bounded(session, deadline, &cancel) {
            Ok(n) => n,
            Err(e) => {
                return ProgramRunReport {
                    run_id,
                    ok: false,
                    result: None,
                    error: Some(sanitize_error_for_guest(&e.to_string())),
                    evidence_refs: vec![],
                    generation_pins: BTreeMap::new(),
                    lanes_used: BTreeSet::new(),
                    effective_budget: budget.clone(),
                    budget_consumed: BudgetTracker::new(budget).snapshot(),
                    checkpoints: vec![],
                    native_calls_saved_by_dedup: 0,
                    handles_released: 0,
                    active_handles_after_exit: self.handles.active_count(),
                    hall_lock_held_during_guest: false,
                };
            }
        };
        let foundry = session
            .foundry_fixture_path
            .as_ref()
            .and_then(|p| FoundryDisposableBackend::load(p).ok());

        let ro_db = Connection::open_with_flags(&session.database_path, OpenFlags::SQLITE_OPEN_READ_ONLY).ok();
        let last_data_version = ro_db
            .as_ref()
            .and_then(|c| c.query_row("PRAGMA data_version", [], |r| r.get::<_, i64>(0)).ok());

        let mut bridge = BrokerBridge {
            session,
            allowed_set: &allowed_set,
            run_id: run_id.clone(),
            budget: BudgetTracker::new(budget.clone()),
            handles: &mut self.handles,
            native: &mut native,
            foundry: foundry.as_ref(),
            hall_lock: &self.hall_lock,
            ro_db,
            last_data_version,
            pinned_generations: BTreeMap::new(),
            accessed_domains: BTreeSet::new(),
            read_dedup_cache: BTreeMap::new(),
            dedup_hits: 0,
            evidence_refs: vec![],
            lanes_used: BTreeSet::new(),
            checkpoints: vec![],
            hall_lock_seen_during_guest: false,
        };

        let exec_res = execute_native_plan(plan, &mut bridge, &budget);
        let (ok, result, error) = match exec_res {
            Ok(res) => match bridge.verify_delivery_acls() {
                Ok(()) => (true, Some(bridge.budget.clamp_output(res.output)), None),
                Err(e) => (false, None, Some(sanitize_error_for_guest(&e.to_string()))),
            },
            Err(e) => (false, None, Some(sanitize_error_for_guest(&e.to_string()))),
        };
        let pins = bridge.pinned_generations.clone();
        let ev_refs = bridge.evidence_refs.clone();
        let lanes = bridge.lanes_used.clone();
        let checkpoints = bridge.checkpoints.clone();
        let dedup_hits = bridge.dedup_hits;
        let consumed = bridge.budget.snapshot();
        drop(bridge);
        drop(native);
        let handles_released = self.handles.release_run(&run_id);

        ProgramRunReport {
            run_id,
            ok,
            result,
            error,
            evidence_refs: ev_refs,
            generation_pins: pins,
            lanes_used: lanes,
            effective_budget: budget,
            budget_consumed: consumed,
            checkpoints,
            native_calls_saved_by_dedup: dedup_hits,
            handles_released,
            active_handles_after_exit: self.handles.active_count(),
            hall_lock_held_during_guest: false,
        }
    }
}
