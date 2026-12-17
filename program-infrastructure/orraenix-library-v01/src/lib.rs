pub mod fixture;
mod graph;
mod lexical;
mod numerical;
pub mod protocol;
mod writes;
mod registration;
pub mod outbox;

use orraea_foundation::*;
use orraea_mind::*;
use orraea_recall::*;
use serde::{Deserialize, Serialize, de::DeserializeOwned};
use serde_json::{Value, json};
use std::{collections::BTreeSet, path::PathBuf};

pub type Outcome<T> = Result<T, Box<dyn std::error::Error>>;

/// Trusted launcher configuration. Never deserialize this from tools/call.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct HostConfig {
    pub database: PathBuf,
    pub principal: String,
    pub domains: BTreeSet<String>,
    #[serde(default)]
    pub writable: BTreeSet<String>,
    #[serde(default)]
    pub allow_functional_execution: bool,
    #[serde(default)]
    pub numerical_pipe: Option<String>,
    #[serde(default)]
    pub chrysalis: Option<lexical::SnapshotConfig>,
    #[serde(default)]
    pub first_breath: Option<numerical::FirstBreathConfig>,
    #[serde(default)]
    pub r03_enabled: bool,
}
pub struct Workspace {
    db: Database,
    config: HostConfig,
    plug: Option<PlugConnection>,
    lexical: Option<lexical::Snapshot>,
    numerical: Option<(PathBuf, memory_ascent_vector::NativeVectorOrgan)>,
}

fn arg<T: DeserializeOwned>(v: &Value, name: &str) -> Outcome<T> {
    Ok(serde_json::from_value(
        v.get(name)
            .ok_or_else(|| format!("missing {name}"))?
            .clone(),
    )?)
}

fn opt<T: DeserializeOwned>(v: &Value, name: &str) -> Outcome<Option<T>> {
    Ok(v.get(name)
        .cloned()
        .map(serde_json::from_value)
        .transpose()?
        .flatten())
}

fn out(value: impl Serialize) -> Outcome<Value> {
    Ok(serde_json::to_value(value)?)
}

impl Workspace {
    pub fn open(config: HostConfig) -> Outcome<Self> {
        if !config.database.is_file() || config.principal.is_empty() || config.domains.is_empty() {
            return Err("existing workspace database and launch identity required".into());
        }
        if !config.writable.is_subset(&config.domains) {
            return Err("write scope must be part of the allowed domains".into());
        }
        let db = Database::open(&config.database)?;
        Ok(Self {
            db,
            config,
            plug: None,
            lexical: None,
            numerical: None,
        })
    }

    fn actor(&self, domain: &str) -> Outcome<RequestActor> {
        if !self.config.domains.contains(domain) {
            return Err(DatabaseError::PermissionDenied("domain unavailable".into()).into());
        }
        let actor = RequestActor {
            domain_id: domain.into(),
            principal_id: self.config.principal.clone(),
        };
        self.db.check_domain_read_access(&actor, domain)?;
        Ok(actor)
    }

    pub fn call(&mut self, name: &str, args: &Value) -> Outcome<Value> {
        if !args.is_object() || args.get("actor").is_some() || args.get("principal_id").is_some() {
            return Err("arguments must be an object; principal comes from the host".into());
        }
        if name == "workspace_discover" {
            let domains: Vec<_> = self
                .config
                .domains
                .iter()
                .filter(|d| self.actor(d).is_ok())
                .collect();
            let mut graph_tools = vec!["research_graph", "graph_snapshot"];
            if self.config.r03_enabled {
                graph_tools.push("graph_explore");
            }
            let mut response = json!({
                "contract": "orraenix.workspace/v1",
                "domains": domains,
                "graph_capabilities": {
                    "tools": graph_tools,
                    "semantics": "recorded_relations_not_entailment",
                    "revision_bound": true,
                    "research_graph": {
                        "max_nodes": 96,
                        "max_edges": 384,
                        "max_hops": 3
                    },
                    "graph_explore": {
                        "enabled": self.config.r03_enabled,
                        "max_nodes": 96,
                        "max_edges": 384,
                        "max_hops": 3
                    },
                    "graph_snapshot": {
                        "schema": "orraenix.graph_snapshot/v1",
                        "max_nodes": 16_384,
                        "max_edges": 32_768,
                        "supports_known_commit_id": true,
                        "supports_check_commit_only": true
                    }
                }
            });
            if let Some(snapshot) = &self.config.chrysalis {
                response["chrysalis_snapshot_sha256"] = json!(snapshot.sha256());
            }
            return Ok(response);
        }
        if name == "archive_search" {
            return self.search(args);
        }
        if name == "recall" {
            return self.recall(args);
        }
        if name == "graph_snapshot" {
            return self.graph_snapshot(args);
        }
        if name == "lexical_lookup" {
            return self.lexical_lookup(args);
        }
        if name == "numerical_search" {
            return self.numerical_search(args);
        }
        let domain: String = arg(args, "domain")?;
        let actor = self.actor(&domain)?;
        let db = &self.db;
        let env = ContextEnvironment::new(db, &actor, &domain, None);
        match name {
            "records_list" => {
                let family = opt(args, "family")?;
                let branch: Option<String> = opt(args, "branch")?;
                let after_local_id: Option<String> = opt(args, "after_local_id")?;
                if after_local_id.as_ref().is_some_and(|s| s.is_empty() || s.len() > 256) {
                    return Err("after_local_id must be 1 to 256 bytes".into());
                }
                let limit = limit(args, 24, 128)?;
                out(db.list_records_after(
                    &actor,
                    &domain,
                    family,
                    branch.as_deref(),
                    after_local_id.as_deref(),
                    limit,
                )?)
            }
            "record_current" => {
                let key = RecordKey::new(&domain, arg::<String>(args, "local_id")?);
                let rec = db
                    .get_resource(&key.physical_id())?
                    .ok_or(DatabaseError::TypedRecordNotFound)?;
                let r = RecordRef {
                    key,
                    revision_id: rec.current_revision_id,
                };
                graph::inspect(db, &actor, &r)
            }
            "record_inspect" => graph::inspect(db, &actor, &self.reference(args, "reference")?),
            "record_history" => {
                let key = RecordKey::new(&domain, arg::<String>(args, "local_id")?);
                out(db.history(&actor, &key)?)
            }
            "legacy_resolve" => {
                let system = arg::<String>(args, "source_system")?;
                let key = arg::<String>(args, "source_key")?;
                match db.legacy_target(&actor, &system, &key) {
                    Ok(target) => {
                        out(target.filter(|key| self.check_domain(&key.domain_id).is_ok()))
                    }
                    Err(
                        DatabaseError::PermissionDenied(_) | DatabaseError::TypedRecordNotFound,
                    ) => Ok(Value::Null),
                    Err(error) => Err(error.into()),
                }
            }
            "revision_compare" => {
                let older = graph::inspect(db, &actor, &self.reference(args, "older")?)?;
                let newer = graph::inspect(db, &actor, &self.reference(args, "newer")?)?;
                Ok(
                    json!({"digest_changed":older["payload_digest"]!=newer["payload_digest"],"older":older,"newer":newer}),
                )
            }
            "source_read" => {
                let r = self.reference(args, "reference")?;
                let offset = opt(args, "offset")?.unwrap_or(0);
                let length = arg::<usize>(args, "length")?;
                if length > 16_384 {
                    return Err("source length exceeds 16384 bytes".into());
                }
                let data = if opt(args, "binary")?.unwrap_or(false) {
                    out(env.slice_bytes(&r, offset, length)?)?
                } else {
                    out(env.slice_utf8(&r, offset, length)?)?
                };
                Ok(json!({"reference":r,"offset":offset,"length":length,"data":data}))
            }
            "evidence_read" => {
                // Inspect the binding before calling native resolution, so the response remains bounded.
                let r = self.reference(args, "reference")?;
                let binding_id = arg::<String>(args, "binding_id")?;
                let record = db.read_record(&actor, &r)?;
                let binding = record
                    .source_bindings
                    .iter()
                    .find(|b| b.binding_id == binding_id)
                    .ok_or("source binding unavailable")?;
                self.check_domain(&binding.source.key.domain_id)?;
                let length = binding.byte_end - binding.byte_start;
                if length > 16_384 {
                    return Err("use a bounded source_read on the binding".into());
                }
                Ok(json!({"binding":binding,"data":db.read_source_span(&actor,&r,&binding_id)?}))
            }
            "evidence_list" => {
                let r = self.reference(args, "reference")?;
                let info = db.inspect_record(&actor, &r)?;
                if info.payload_length > 1_048_576 {
                    return Err("record is outside the evidence-list materialization budget".into());
                }
                let record = db.read_record(&actor, &r)?;
                out(record
                    .source_bindings
                    .into_iter()
                    .filter(|b| self.check_domain(&b.source.key.domain_id).is_ok())
                    .take(limit(args, 8, 32)?)
                    .collect::<Vec<_>>())
            }
            "research_graph" => self.graph(&actor, args, false),
            "graph_explore" => self.graph(&actor, args, true),
            "evidence_collect" => self.collect_evidence(&actor, args),
            "project_orientation" => {
                let id = arg::<String>(args, "local_id")?;
                let result = view_read(db, &actor, &id, false)?;
                let mut members = Vec::with_capacity(result.payload.items.len());
                for item in &result.payload.items {
                    self.check_domain(&item.reference.key.domain_id)?;
                    members.push(graph::inspect(db, &actor, &item.reference)?);
                }
                let mut result = out(result)?;
                result["visible_members"] = Value::Array(members);
                Ok(result)
            }
            "lifeboat_list" => out(db.capsule_list(
                &actor,
                &CapsuleListRequest {
                    domain_id: domain,
                    project_id: opt(args, "project_id")?,
                    status: None,
                    limit: limit(args, 24, 64)?,
                },
            )?),
            "lifeboat_read" => out(db.capsule_read(&actor, &self.reference(args, "reference")?)?),
            "lifeboat_resume" => {
                let mut r: CapsuleResumeRequest = arg(args, "request")?;
                if r.capsule.key.domain_id != domain {
                    return Err("capsule domain mismatch".into());
                }
                if self.config.r03_enabled && r.expand_references {
                    return Err("reference expansion is unavailable during resume; use explicit source tools".into());
                }
                r.max_bytes = Some(r.max_bytes.unwrap_or(32_768).min(32_768));
                r.reference_excerpt_bytes = r.reference_excerpt_bytes.min(2048);
                // Expansion belongs to the explicit, scope-checked record and source tools.
                r.expand_references = false;
                out(db.capsule_resume(&actor, &r)?)
            }
            "capability_find" => out(capability_resolve(
                db,
                &actor,
                &arg::<String>(args, "query")?,
            )?),
            "capability_check" => {
                let refs: Vec<RecordRef> = opt(args, "inputs")?.unwrap_or_default();
                for r in &refs {
                    self.check_domain(&r.key.domain_id)?;
                }
                out(capability_check(
                    db,
                    &actor,
                    &self.reference(args, "reference")?,
                    &arg::<String>(args, "schema_tag")?,
                    &refs,
                )?)
            }
            "procedure_read" => out(procedure_read(
                db,
                &actor,
                &arg::<String>(args, "local_id")?,
            )?),
            "task_read" => out(task_read(db, &actor, &arg::<String>(args, "local_id")?)?),
            "maintenance_list" => {
                let n = limit(args, 24, 64)?;
                out(db
                    .list_maintenance_jobs(&actor, &domain, None)?
                    .into_iter()
                    .take(n)
                    .collect::<Vec<_>>())
            }
            "representations" => out(db.list_representation_generations(&actor, &domain, None)?),
            "claim_inspect" => out(justification_inspect(
                db,
                &actor,
                &self.reference(args, "reference")?,
            )?),
            "foxglove_perspective" => self.perspective(&actor, args),
            _ => self.write(name, &actor, args),
        }
    }

    fn search(&mut self, args: &Value) -> Outcome<Value> {
        let domains: Vec<String> = if args.get("domains").is_some() {
            arg(args, "domains")?
        } else {
            vec![arg(args, "domain")?]
        };
        if domains.is_empty()
            || domains.len() > 4
            || domains.iter().collect::<BTreeSet<_>>().len() != domains.len()
        {
            return Err("supply 1 to 4 distinct domains".into());
        }
        let query: String = arg(args, "query")?;
        if query.trim().is_empty() || query.len() > 4096 {
            return Err("query must contain 1 to 4096 bytes".into());
        }
        let actors = domains
            .iter()
            .map(|d| self.actor(d))
            .collect::<Outcome<Vec<_>>>()?;
        let mut reports = Vec::with_capacity(actors.len());
        let count = limit(args, 12, 32)?;
        let max_output_bytes = match opt::<usize>(args, "max_bytes")? {
            Some(bytes) if (1..=16_384).contains(&bytes) => bytes,
            Some(_) => return Err("max_bytes must be 1 to 16384".into()),
            None => 16_384,
        };
        let max_graph_hops = match opt::<usize>(args, "max_graph_hops")? {
            Some(hops) if hops <= 3 => hops,
            Some(_) => return Err("max_graph_hops must be 0 to 3".into()),
            None => 2,
        };
        let requested_lanes: Option<Vec<String>> = opt(args, "lanes")?;
        if let Some(lanes) = &requested_lanes {
            const LANES: &[&str] = &["lexical", "temporal", "graph", "first_breath"];
            if lanes.is_empty()
                || lanes.len() > LANES.len()
                || lanes.iter().any(|lane| !LANES.contains(&lane.as_str()))
                || lanes.iter().collect::<BTreeSet<_>>().len() != lanes.len()
            {
                return Err("lanes must be a nonempty unique subset of lexical, temporal, graph, first_breath".into());
            }
        }
        // The legacy archive_search numerical lane is the Plug. R03's Recall does not
        // silently substitute it for First Breath, whose store and actor bridge are separate.
        let use_numerical = if requested_lanes.is_some() {
            false
        } else {
            opt(args, "numerical")?.unwrap_or(true)
        };
        let with_context = opt(args, "include_context")?.unwrap_or(false);
        let with_trace = opt(args, "include_trace")?.unwrap_or(false);
        let mut numerical_connect_failed = false;
        let tokens: Option<ContinuationToken> = opt(args, "continuation")?;
        if tokens.is_some() && domains.len() != 1 {
            return Err("continuation addresses one domain".into());
        }
        if use_numerical
            && self.plug.is_none()
            && let Some(pipe_name) = &self.config.numerical_pipe
        {
            match PlugConnection::connect(&PlugConfig {
                pipe_name: pipe_name.clone(),
                ..Default::default()
            }) {
                Ok(connection) => self.plug = Some(connection),
                Err(_) => numerical_connect_failed = true,
            }
        }
        for actor in &actors {
            let mut req = RecallRequest::simple(&actor.domain_id, &query);
            req.profile = OutputProfile::LibraryEvidence;
            req.families = opt(args, "families")?.unwrap_or_default();
            req.identities = opt(args, "identities")?.unwrap_or_default();
            req.temporal = opt(args, "temporal")?.unwrap_or_default();
            req.branch_id = opt(args, "branch")?;
            req.continuation = tokens.clone();
            req.budgets.enable_numerical = use_numerical;
            if let Some(lanes) = &requested_lanes {
                req.budgets.enable_lexical = lanes.iter().any(|lane| lane == "lexical");
                req.budgets.enable_temporal = lanes.iter().any(|lane| lane == "temporal");
                req.budgets.enable_graph = lanes.iter().any(|lane| lane == "graph");
                req.budgets.enable_numerical = false;
            }
            req.budgets.max_graph_hops = max_graph_hops;
            req.output_budget.max_items = count;
            req.output_budget.max_bytes = max_output_bytes;
            let packet = execute_recall(&self.db, actor, &req, self.plug.as_mut(), None)?;
            let mut records = Vec::new();
            for c in &packet.ranked_candidates {
                if records.len() == count {
                    break;
                }
                let reference = RecordRef {
                    key: c.key.clone(),
                    revision_id: c.revision_id.clone(),
                };
                if self.check_domain(&c.key.domain_id).is_ok()
                    && let Ok(r) = graph::inspect(&self.db, actor, &reference)
                    && !records.iter().any(|x: &Value| {
                        x["key"] == r["key"] && x["revision_id"] == r["revision_id"]
                    })
                {
                    records.push(r);
                }
            }
            let handles: Vec<_> = packet
                .source_handles
                .into_iter()
                .filter(|h| {
                    self.check_domain(&h.reference.key.domain_id).is_ok()
                        && self.db.check_record_read_eligibility(actor, &h.reference).is_ok()
                })
                .collect();
            let mut report = json!({"domain":actor.domain_id,"records":records,"source_handles":handles,
                "completeness":packet.completeness,"continuation":packet.continuation,
                "numerical_configured":self.config.numerical_pipe.is_some(),
                "numerical_connect_failed":numerical_connect_failed});
            if let Some(lanes) = &requested_lanes {
                let first_breath_requested = lanes.iter().any(|lane| lane == "first_breath");
                let first_breath = first_breath_requested.then(|| {
                    self.first_breath_recall_lane(&actor.domain_id, &query, count)
                });
                report["legacy_plug_configured"] = report["numerical_configured"].clone();
                if let Some(object) = report.as_object_mut() {
                    object.remove("numerical_configured");
                }
                report["requested_lanes"] = json!(lanes);
                let mut organ_status: Vec<Value> = packet
                    .acquisition_trace
                    .iter()
                    .map(|entry| json!({"organ":entry.organ,"status":entry.status}))
                    .collect();
                if let Some(first_breath) = &first_breath {
                    organ_status.push(json!({"organ":"first_breath",
                        "status":first_breath["status"],
                        "stage":first_breath["stage"],
                        "reason":first_breath["reason"]}));
                    report["numerical_observations"] = first_breath["hits"].clone();
                    report["first_breath"] = first_breath.clone();
                }
                report["organ_status"] = json!(organ_status);
                if first_breath.as_ref().is_some_and(|result| result["complete"] != true) {
                    let native_completeness = report["completeness"].clone();
                    report["native_completeness"] = native_completeness.clone();
                    if native_completeness == json!(RecallCompleteness::Complete)
                        || native_completeness
                            == json!(RecallCompleteness::EmptyAuthorizedPopulation)
                    {
                        report["completeness"] = json!(RecallCompleteness::PartialOrganUnavailable);
                    }
                }
            }
            if with_context {
                let blocks: Vec<_> = packet
                    .context_blocks
                    .into_iter()
                    .filter(|block| {
                        self.check_domain(&block.key.domain_id).is_ok()
                            && self
                                .db
                                .check_record_read_eligibility(
                                    actor,
                                    &RecordRef {
                                        key: block.key.clone(),
                                        revision_id: block.revision_id.clone(),
                                    },
                                )
                                .is_ok()
                    })
                    .collect();
                report["context_blocks"] = out(blocks)?;
            }
            if with_trace {
                // Raw counters and free-form diagnostics may reveal out-of-scope population details.
                report["organs"] = out(packet
                    .acquisition_trace
                    .iter()
                    .map(|e| json!({"organ":e.organ,"status":e.status}))
                    .collect::<Vec<_>>())?;
            }
            reports.push(report);
        }
        Ok(json!({"domains":reports}))
    }

    fn recall(&mut self, args: &Value) -> Outcome<Value> {
        if !self.config.r03_enabled {
            return Err("R03 instruments are not enabled for this host".into());
        }
        self.search(args)
    }

    fn collect_evidence(&self, actor: &RequestActor, args: &Value) -> Outcome<Value> {
        #[derive(Deserialize)]
        #[serde(deny_unknown_fields)]
        struct Item {
            reference: RecordRef,
            binding_id: String,
        }

        let items: Vec<Item> = arg(args, "items")?;
        let max_bytes: usize = arg(args, "max_bytes")?;
        if items.is_empty() || items.len() > 16 || !(1..=16_384).contains(&max_bytes) {
            return Err(
                "evidence batch must contain 1..16 items and max_bytes must be 1..16384".into(),
            );
        }
        let mut bytes_used = 0usize;
        let mut complete = true;
        let mut results = Vec::with_capacity(items.len());
        for item in items {
            if self.check_domain(&item.reference.key.domain_id).is_err() {
                complete = false;
                results.push(json!({"reference":item.reference,"binding_id":item.binding_id,"status":"unavailable"}));
                continue;
            }
            let record = match self.db.read_record(actor, &item.reference) {
                Ok(record) => record,
                Err(DatabaseError::PermissionDenied(_) | DatabaseError::TypedRecordNotFound) => {
                    complete = false;
                    results.push(json!({"reference":item.reference,"binding_id":item.binding_id,"status":"unavailable"}));
                    continue;
                }
                Err(error) => return Err(error.into()),
            };
            let Some(binding) = record
                .source_bindings
                .iter()
                .find(|b| b.binding_id == item.binding_id)
            else {
                complete = false;
                results.push(json!({"reference":item.reference,"binding_id":item.binding_id,"status":"unavailable"}));
                continue;
            };
            let span_len = usize::try_from(binding.byte_end.saturating_sub(binding.byte_start))
                .unwrap_or(usize::MAX);
            if span_len > max_bytes.saturating_sub(bytes_used) {
                complete = false;
                results.push(
                    json!({"reference":item.reference,"binding_id":item.binding_id,
                    "status":"budget_exhausted","bytes":span_len}),
                );
                continue;
            }
            if self.check_domain(&binding.source.key.domain_id).is_err() {
                complete = false;
                results.push(json!({"reference":item.reference,"binding_id":item.binding_id,"status":"unavailable"}));
                continue;
            }
            match self
                .db
                .read_source_span(actor, &item.reference, &item.binding_id)
            {
                Ok(data) => {
                    bytes_used = bytes_used.saturating_add(data.len());
                    results.push(
                        json!({"reference":item.reference,"binding_id":item.binding_id,
                        "status":"resolved","binding":binding,"data":data,"bytes":data.len()}),
                    );
                }
                Err(DatabaseError::PermissionDenied(_) | DatabaseError::TypedRecordNotFound) => {
                    complete = false;
                    results.push(json!({"reference":item.reference,"binding_id":item.binding_id,"status":"unavailable"}));
                }
                Err(error) => return Err(error.into()),
            }
        }
        Ok(json!({"schema":"orraenix.evidence_collect/v1",
            "completeness":if complete {"complete"} else {"partial"},
            "bytes_used":bytes_used,"max_bytes":max_bytes,"items":results}))
    }

    fn check_domain(&self, d: &str) -> Outcome<()> {
        if self.config.domains.contains(d) {
            Ok(())
        } else {
            Err(DatabaseError::PermissionDenied("domain unavailable".into()).into())
        }
    }
    fn reference(&self, args: &Value, name: &str) -> Outcome<RecordRef> {
        let r: RecordRef = arg(args, name)?;
        self.check_domain(&r.key.domain_id)?;
        Ok(r)
    }
}

fn limit(a: &Value, default: usize, cap: usize) -> Outcome<usize> {
    let n = opt(a, "limit")?.unwrap_or(default);
    if (1..=cap).contains(&n) {
        Ok(n)
    } else {
        Err(format!("limit must be 1 to {cap}").into())
    }
}
