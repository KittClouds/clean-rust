use serde::{Deserialize, Serialize};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet};
use std::fmt::Write as _;

/// Excluded operational/authoritative tools forbidden from Loom regardless of hints.
pub const EXCLUDED_TOOLS: &[&str] = &[
    "orraenix_research_publish",
    "orraenix_agent_message",
    "orraenix_capability_invoke",
    "orraenix_maintenance_tick",
];

/// Write/mutation tool names never callable directly inside read-only guest programs.
pub const GOVERNED_WRITE_TOOLS: &[&str] = &[
    "orraenix_document_publish",
    "orraenix_document_patch",
    "orraenix_working_observation",
    "orraenix_annotation_publish",
    "orraenix_library_register",
    "orraenix_connection_propose",
    "orraenix_view_refresh",
    "orraenix_lifeboat_create",
    "orraenix_lifeboat_update",
    "orraenix_lifeboat_checkpoint",
    "orraenix_lifeboat_prune",
    "orraenix_lifeboat_fork",
    "orraenix_lifeboat_merge",
    "orraenix_lifeboat_archive",
    "orraenix_liber_write",
    "orraenix_liber_forum",
    "orraenix_liber_review",
];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ToolClassification {
    ReadAllowlisted,
    WriteGovernedOnly,
    ExcludedForbidden,
    ConditionalFoundryRead,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ExposureMode {
    GuestProgramCallable,
    HostGovernedProposalOnly,
    NativeFunctionalOnlyExcluded,
    DisabledDuringSoakUnlessDisposable,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ClientChannel {
    Stdio,
    TunnelEquivalent,
    Gemini,
    ConditionalFoundry,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ToolContractEntry {
    pub name: String,
    pub surface_group: String,
    pub classification: ToolClassification,
    pub exposure_mode: ExposureMode,
    pub read_only_hint_upstream: Option<bool>,
    pub schema_digest_r02: Option<String>,
    pub schema_digest_r03: Option<String>,
    pub actor_source: String,
    pub domains_supported: Vec<String>,
    pub grant_prerequisites: Vec<String>,
    pub side_effects: String,
    pub revision_pin_behavior: String,
    pub error_mapping: String,
    pub max_result_bytes: usize,
    pub paging_contract: String,
    pub cancellation_behavior: String,
    pub description: String,
    pub input_schema: Value,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum ContractViolation {
    ExcludedToolName(String),
    WriteToolDisguisedAsRead(String),
    MissingReadOnlyHint(String),
    MutatingSchemaFieldInReadTool { tool: String, field: String },
    MutatingDescriptionInReadTool(String),
}

impl std::fmt::Display for ContractViolation {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::ExcludedToolName(n) => write!(f, "excluded tool cannot enter allowlist: {n}"),
            Self::WriteToolDisguisedAsRead(n) => {
                write!(f, "known write/mutation tool disguised as readOnlyHint=true: {n}")
            }
            Self::MissingReadOnlyHint(n) => {
                write!(f, "read candidate must explicitly assert readOnlyHint=true: {n}")
            }
            Self::MutatingSchemaFieldInReadTool { tool, field } => {
                write!(f, "read candidate `{tool}` exposes mutating field `{field}`")
            }
            Self::MutatingDescriptionInReadTool(n) => {
                write!(f, "read candidate `{n}` has mutating/authority description")
            }
        }
    }
}

impl std::error::Error for ContractViolation {}

pub fn canonical_json_bytes(value: &Value) -> Vec<u8> {
    serde_json::to_vec(&canonicalize_value(value)).expect("canonical JSON serialization")
}

pub fn canonical_sha256_hex(value: &Value) -> String {
    let mut hasher = Sha256::new();
    hasher.update(canonical_json_bytes(value));
    hex_lower(&hasher.finalize())
}

pub fn hex_lower(bytes: &[u8]) -> String {
    let mut s = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        let _ = write!(s, "{b:02x}");
    }
    s
}

fn canonicalize_value(value: &Value) -> Value {
    match value {
        Value::Object(map) => {
            let mut sorted = BTreeMap::new();
            for (k, v) in map {
                sorted.insert(k.clone(), canonicalize_value(v));
            }
            let mut out = serde_json::Map::new();
            for (k, v) in sorted {
                out.insert(k, v);
            }
            Value::Object(out)
        }
        Value::Array(arr) => Value::Array(arr.iter().map(canonicalize_value).collect()),
        other => other.clone(),
    }
}

/// Normalize a tool name regardless of whether it was stored unprefixed or with `orraenix_`.
pub fn normalize_orraenix_name(name: &str) -> String {
    if name.starts_with("orraenix_") {
        name.to_string()
    } else {
        format!("orraenix_{name}")
    }
}

/// Independent structural descriptor audit.
/// Rejects ANY descriptor pretending to be read-only when its name, fields, or text mutate state.
pub fn validate_read_candidate_descriptor(descriptor: &Value) -> Result<(), ContractViolation> {
    let raw_name = descriptor
        .get("name")
        .and_then(Value::as_str)
        .unwrap_or_default();
    let norm_name = normalize_orraenix_name(raw_name);

    if EXCLUDED_TOOLS.iter().any(|ex| *ex == norm_name || ex.trim_start_matches("orraenix_") == raw_name) {
        return Err(ContractViolation::ExcludedToolName(norm_name));
    }
    if GOVERNED_WRITE_TOOLS.iter().any(|w| *w == norm_name) {
        return Err(ContractViolation::WriteToolDisguisedAsRead(norm_name));
    }

    let ro = descriptor
        .get("annotations")
        .and_then(|a| a.get("readOnlyHint"))
        .and_then(Value::as_bool);
    if ro != Some(true) {
        return Err(ContractViolation::MissingReadOnlyHint(norm_name));
    }

    // Check schema properties recursively for tell-tale write/mutation parameters.
    const MUTATING_FIELDS: &[&str] = &[
        "operation_id",
        "expected_revision",
        "shared",
        "library_registration",
        "patch",
        "rationale",
    ];
    if let Some(schema) = descriptor.get("inputSchema") {
        let mut found = Vec::new();
        collect_property_names(schema, &mut found);
        for field in found {
            if MUTATING_FIELDS.contains(&field.as_str()) {
                return Err(ContractViolation::MutatingSchemaFieldInReadTool {
                    tool: norm_name,
                    field,
                });
            }
        }
    }

    let desc_lower = descriptor
        .get("description")
        .and_then(Value::as_str)
        .unwrap_or_default()
        .to_ascii_lowercase();
    for forbidden_phrase in [
        "promote authority",
        "grant permission",
        "overwrite head",
        "mutate state",
        "publish revision",
        "invoke native capability",
    ] {
        if desc_lower.contains(forbidden_phrase) {
            return Err(ContractViolation::MutatingDescriptionInReadTool(norm_name));
        }
    }

    Ok(())
}

fn collect_property_names(schema: &Value, out: &mut Vec<String>) {
    if let Some(props) = schema.get("properties").and_then(Value::as_object) {
        for (k, v) in props {
            out.push(k.clone());
            collect_property_names(v, out);
        }
    }
    if let Some(items) = schema.get("items") {
        collect_property_names(items, out);
    }
}

#[derive(Debug, Clone, Deserialize)]
pub struct RawDescriptorBundle {
    pub r02_tools: Vec<Value>,
    pub r03_tools: Vec<Value>,
    pub liber_tools: Vec<Value>,
    pub foundry_tools: Vec<Value>,
}

pub fn build_contract_matrix(raw: &RawDescriptorBundle) -> Result<Vec<ToolContractEntry>, ContractViolation> {
    let mut by_name: BTreeMap<String, ToolContractEntry> = BTreeMap::new();

    // Index R02 and R03 descriptors cleanly.
    let mut r02_map: BTreeMap<String, Value> = BTreeMap::new();
    for t in &raw.r02_tools {
        if let Some(name) = t.get("name").and_then(Value::as_str) {
            r02_map.insert(name.to_string(), t.clone());
        }
    }
    let mut r03_map: BTreeMap<String, Value> = BTreeMap::new();
    for t in &raw.r03_tools {
        if let Some(name) = t.get("name").and_then(Value::as_str) {
            r03_map.insert(name.to_string(), t.clone());
        }
    }

    let mut all_names: BTreeSet<String> = BTreeSet::new();
    all_names.extend(r02_map.keys().cloned());
    all_names.extend(r03_map.keys().cloned());

    for name in all_names {
        let d02 = r02_map.get(&name);
        let d03 = r03_map.get(&name);
        let primary = d03.or(d02).expect("descriptor exists");
        let ro_hint = primary
            .get("annotations")
            .and_then(|a| a.get("readOnlyHint"))
            .and_then(Value::as_bool);
        let surface_group = if d02.is_some() {
            "orraenix_core".to_string()
        } else {
            "orraenix_r03".to_string()
        };

        let (classification, exposure_mode) = classify_core_tool(&name, primary)?;

        let domains = infer_domains(&name);
        let mut grants = vec!["memory:read".to_string()];
        if matches!(classification, ToolClassification::WriteGovernedOnly) {
            grants.push("notebook:write".to_string());
        }
        if !r02_map.contains_key(&name) {
            grants.push("r03_enabled".to_string());
        }
        if matches!(name.as_str(), "orraenix_numerical_search" | "orraenix_recall") {
            grants.push("first_breath_optional".to_string());
        }
        if name == "orraenix_ner_extract" {
            grants.push("hall_ner_optional".to_string());
        }

        by_name.insert(
            name.clone(),
            ToolContractEntry {
                name: name.clone(),
                surface_group,
                classification,
                exposure_mode,
                read_only_hint_upstream: ro_hint,
                schema_digest_r02: d02.map(canonical_sha256_hex),
                schema_digest_r03: d03.map(canonical_sha256_hex),
                actor_source: "launcher_config_or_transport_session_never_request".to_string(),
                domains_supported: domains,
                grant_prerequisites: grants,
                side_effects: if matches!(classification, ToolClassification::ReadAllowlisted) {
                    "none".to_string()
                } else {
                    "persistent_domain_mutation_requires_explicit_governed_submission".to_string()
                },
                revision_pin_behavior: infer_revision_behavior(&name),
                error_mapping: infer_error_mapping(&name),
                max_result_bytes: infer_max_bytes(&name),
                paging_contract: infer_paging_contract(&name),
                cancellation_behavior: "aborts_before_next_native_call_zero_partial_writes".to_string(),
                description: primary
                    .get("description")
                    .and_then(Value::as_str)
                    .unwrap_or_default()
                    .to_string(),
                input_schema: primary.get("inputSchema").cloned().unwrap_or(Value::Null),
            },
        );
    }

    // Add Liber tools explicitly.
    for t in &raw.liber_tools {
        let name = t.get("name").and_then(Value::as_str).unwrap_or_default().to_string();
        let ro_hint = t
            .get("annotations")
            .and_then(|a| a.get("readOnlyHint"))
            .and_then(Value::as_bool);
        let (classification, exposure_mode) = classify_core_tool(&name, t)?;
        let mut grants = vec!["memory:read".to_string(), "notebook_domain".to_string()];
        if matches!(classification, ToolClassification::WriteGovernedOnly) {
            grants.push("notebook:write".to_string());
        }
        by_name.insert(
            name.clone(),
            ToolContractEntry {
                name: name.clone(),
                surface_group: "liber".to_string(),
                classification,
                exposure_mode,
                read_only_hint_upstream: ro_hint,
                schema_digest_r02: Some(canonical_sha256_hex(t)),
                schema_digest_r03: Some(canonical_sha256_hex(t)),
                actor_source: "inherited_workbench_principal_liber_projection".to_string(),
                domains_supported: vec!["notebook".to_string()],
                grant_prerequisites: grants,
                side_effects: if matches!(classification, ToolClassification::ReadAllowlisted) {
                    "none".to_string()
                } else {
                    "liber_agora_revision_append_governed_only".to_string()
                },
                revision_pin_behavior: "edition_or_proposal_exact_revision_required".to_string(),
                error_mapping: "mcp_isError_true_with_180_char_redacted_reason".to_string(),
                max_result_bytes: if name == "orraenix_liber_read" { 12000 } else { 64000 },
                paging_contract: if name == "orraenix_liber_read" {
                    "byte_offset+max_bytes(4..=12000)".to_string()
                } else if matches!(name.as_str(), "orraenix_liber_search" | "orraenix_liber_inbox") {
                    "after+limit(1..=20)".to_string()
                } else {
                    "single_manifest_response".to_string()
                },
                cancellation_behavior: "read_only_aborts_cleanly_write_excluded_from_guest".to_string(),
                description: t
                    .get("description")
                    .and_then(Value::as_str)
                    .unwrap_or_default()
                    .to_string(),
                input_schema: t.get("inputSchema").cloned().unwrap_or(Value::Null),
            },
        );
    }

    // Add Foundry tools explicitly as conditional Foundry read seam.
    for entry in &raw.foundry_tools {
        let arr = entry.as_array().expect("foundry tool tuple");
        let name = arr[0].as_str().unwrap_or_default().to_string();
        let desc = arr[1].as_str().unwrap_or_default().to_string();
        let schema = arr[2].clone();
        let synthetic_desc = serde_json::json!({
            "name": name,
            "description": desc,
            "inputSchema": schema,
            "annotations": { "readOnlyHint": true }
        });
        validate_read_candidate_descriptor(&synthetic_desc)?;
        by_name.insert(
            name.clone(),
            ToolContractEntry {
                name: name.clone(),
                surface_group: "foundry".to_string(),
                classification: ToolClassification::ConditionalFoundryRead,
                exposure_mode: ExposureMode::DisabledDuringSoakUnlessDisposable,
                read_only_hint_upstream: Some(true),
                schema_digest_r02: None,
                schema_digest_r03: Some(canonical_sha256_hex(&synthetic_desc)),
                actor_source: "loopback_auth_token_role_token_file_principal_bound".to_string(),
                domains_supported: vec!["foundry".to_string()],
                grant_prerequisites: vec![
                    "foundry_role_token".to_string(),
                    "non_soak_disposable_host_only".to_string(),
                ],
                side_effects: "none_except_deferred_live_gpu_encoder_when_soak_active".to_string(),
                revision_pin_behavior: "epoch_generation_and_revision_bound_crs_cursors".to_string(),
                error_mapping: "role_denied_or_auth_required_plus_pre_traversal_acl".to_string(),
                max_result_bytes: schema
                    .get("properties")
                    .and_then(|p| p.get("max_bytes"))
                    .and_then(|m| m.get("maximum"))
                    .and_then(Value::as_u64)
                    .unwrap_or(65536) as usize,
                paging_contract: "cursor_or_limit_generation_bound".to_string(),
                cancellation_behavior: "loopback_connection_drop_no_state_mutation".to_string(),
                description: desc,
                input_schema: schema,
            },
        );
    }

    // Explicitly add all four EXCLUDED tools from workbench.py so the contract matrix audits them.
    for ex in EXCLUDED_TOOLS {
        by_name.insert(
            (*ex).to_string(),
            ToolContractEntry {
                name: (*ex).to_string(),
                surface_group: "excluded_upstream".to_string(),
                classification: ToolClassification::ExcludedForbidden,
                exposure_mode: ExposureMode::NativeFunctionalOnlyExcluded,
                read_only_hint_upstream: Some(false),
                schema_digest_r02: None,
                schema_digest_r03: None,
                actor_source: "blocked_at_workbench_excluded_and_loom_broker".to_string(),
                domains_supported: vec![],
                grant_prerequisites: vec!["FORBIDDEN_IN_LOOM".to_string()],
                side_effects: "authority_promotion_agent_comms_native_exec_or_maintenance".to_string(),
                revision_pin_behavior: "not_callable".to_string(),
                error_mapping: "jsonrpc_-32602_Unknown_tool_or_invalid_arguments".to_string(),
                max_result_bytes: 0,
                paging_contract: "none".to_string(),
                cancellation_behavior: "never_dispatched".to_string(),
                description: "Explicitly excluded by Workbench and Loom policy.".to_string(),
                input_schema: Value::Null,
            },
        );
    }

    Ok(by_name.into_values().collect())
}

fn classify_core_tool(
    name: &str,
    descriptor: &Value,
) -> Result<(ToolClassification, ExposureMode), ContractViolation> {
    if EXCLUDED_TOOLS.contains(&name) {
        return Ok((
            ToolClassification::ExcludedForbidden,
            ExposureMode::NativeFunctionalOnlyExcluded,
        ));
    }
    if GOVERNED_WRITE_TOOLS.contains(&name) {
        let ro = descriptor
            .get("annotations")
            .and_then(|a| a.get("readOnlyHint"))
            .and_then(Value::as_bool);
        if ro == Some(true) {
            return Err(ContractViolation::WriteToolDisguisedAsRead(name.to_string()));
        }
        return Ok((
            ToolClassification::WriteGovernedOnly,
            ExposureMode::HostGovernedProposalOnly,
        ));
    }
    validate_read_candidate_descriptor(descriptor)?;
    Ok((
        ToolClassification::ReadAllowlisted,
        ExposureMode::GuestProgramCallable,
    ))
}

fn infer_domains(name: &str) -> Vec<String> {
    match name {
        "orraenix_foxglove_perspective" => vec!["foxglove".to_string()],
        "orraenix_workspace_discover" | "orraenix_legacy_resolve" | "orraenix_project_orientation" => {
            vec!["library", "notebook", "foxglove", "agent"]
                .into_iter()
                .map(str::to_string)
                .collect()
        }
        _ => vec!["library", "notebook", "foxglove", "agent"]
            .into_iter()
            .map(str::to_string)
            .collect(),
    }
}

fn infer_revision_behavior(name: &str) -> String {
    if matches!(name, "orraenix_document_publish" | "orraenix_document_patch" | "orraenix_view_refresh") {
        "optional_or_required_expected_revision_cas_and_operation_id".to_string()
    } else if matches!(name, "orraenix_record_current" | "orraenix_records_list" | "orraenix_archive_search" | "orraenix_recall") {
        "returns_current_revision_id_and_generation_pin_for_broker_lock".to_string()
    } else if matches!(name, "orraenix_source_read" | "orraenix_record_inspect" | "orraenix_revision_compare") {
        "binds_exact_revision_id_rejects_mismatch_as_stale_or_denied".to_string()
    } else {
        "revision_or_generation_scoped_read".to_string()
    }
}

fn infer_error_mapping(name: &str) -> String {
    if name == "orraenix_library_register" {
        "isError_on_private_or_stale_queued_requires_replay_verification".to_string()
    } else if EXCLUDED_TOOLS.contains(&name) {
        "jsonrpc_-32602".to_string()
    } else {
        "RESOURCE_UNAVAILABLE_OR_DENIED_with_isError_true_and_-32000_on_native_unavailable".to_string()
    }
}

fn infer_max_bytes(name: &str) -> usize {
    match name {
        "orraenix_source_read" => 16384,
        "orraenix_lifeboat_resume" => 12000,
        "orraenix_graph_snapshot" => 262144,
        "orraenix_archive_search" | "orraenix_recall" => 65536,
        _ => 32768,
    }
}

fn infer_paging_contract(name: &str) -> String {
    match name {
        "orraenix_source_read" => "offset+length(<=16384)".to_string(),
        "orraenix_records_list" | "orraenix_record_history" | "orraenix_evidence_list" => {
            "limit+after_or_cursor".to_string()
        }
        "orraenix_archive_search" | "orraenix_recall" => "limit+max_bytes".to_string(),
        _ => "bounded_single_page".to_string(),
    }
}

/// Filter matrix entries for a given channel and granted read scopes.
pub fn authorized_guest_tools<'a>(
    matrix: &'a [ToolContractEntry],
    channel: ClientChannel,
    allow_disposable_foundry: bool,
) -> Vec<&'a ToolContractEntry> {
    matrix
        .iter()
        .filter(|e| match e.classification {
            ToolClassification::ReadAllowlisted => match channel {
                ClientChannel::Stdio | ClientChannel::TunnelEquivalent => {
                    e.surface_group == "orraenix_core"
                        || e.surface_group == "orraenix_r03"
                        || e.surface_group == "liber"
                }
                ClientChannel::Gemini => {
                    // Gemini OAuth gateway exposes R02 + Liber surface with memory:read.
                    e.surface_group == "orraenix_core" || e.surface_group == "liber"
                }
                ClientChannel::ConditionalFoundry => e.surface_group == "orraenix_core",
            },
            ToolClassification::ConditionalFoundryRead => {
                allow_disposable_foundry && matches!(channel, ClientChannel::ConditionalFoundry | ClientChannel::Stdio)
            }
            ToolClassification::WriteGovernedOnly | ToolClassification::ExcludedForbidden => false,
        })
        .collect()
}

/// Search catalog entries locally by case-insensitive keyword or domain filter (returns compact summaries).
pub fn search_tools_catalog<'a>(
    authorized: &[&'a ToolContractEntry],
    query: &str,
    limit: usize,
) -> Vec<&'a ToolContractEntry> {
    let q = query.trim().to_ascii_lowercase();
    let terms: Vec<&str> = q.split_whitespace().collect();
    let mut scored: Vec<(usize, &'a ToolContractEntry)> = authorized
        .iter()
        .filter_map(|e| {
            let hay = format!(
                "{} {} {} {}",
                e.name,
                e.surface_group,
                e.domains_supported.join(" "),
                e.description
            )
            .to_ascii_lowercase();
            if terms.is_empty() {
                return Some((1, *e));
            }
            let hits = terms.iter().filter(|t| hay.contains(**t)).count();
            if hits == 0 {
                None
            } else {
                let exact_bonus = if e.name.to_ascii_lowercase().contains(&q) { 10 } else { 0 };
                Some((hits + exact_bonus, *e))
            }
        })
        .collect();
    scored.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.name.cmp(&b.1.name)));
    scored.into_iter().take(limit.clamp(1, 50)).map(|(_, e)| e).collect()
}

/// Generate a plain-JS-friendly `.d.ts` ambient declaration file strictly for the authorized subset.
pub fn generate_typescript_dts(authorized: &[&ToolContractEntry], channel_label: &str) -> String {
    let mut out = String::new();
    let _ = writeln!(out, "// Generated by loom-contracts for channel `{channel_label}`.");
    let _ = writeln!(out, "// Guest programs are plain ES2022 JavaScript inside an isolated V8 context.");
    let _ = writeln!(out, "// Writes, excluded tools, fs, network, env, and arbitrary dispatch are absent.\n");
    let _ = writeln!(out, "export interface LoomRecordKey {{ domain_id: string; local_id: string; }}");
    let _ = writeln!(out, "export interface LoomRecordRef {{ key: LoomRecordKey; revision_id?: string; }}");
    let _ = writeln!(out, "export interface LoomEvidenceItem {{");
    let _ = writeln!(out, "  domain_id: string; local_id: string; revision_id: string; digest_sha256?: string; source?: string;");
    let _ = writeln!(out, "}}");
    let _ = writeln!(out, "export interface LoomPopulationHandle<T = unknown> {{");
    let _ = writeln!(out, "  readonly handle_id: string;");
    let _ = writeln!(out, "  readonly kind: string;");
    let _ = writeln!(out, "  readonly count: number;");
    let _ = writeln!(out, "  readonly generation_pin?: string;");
    let _ = writeln!(out, "  filter(expr: {{ field: string; equals?: unknown; contains?: string; min?: number; max?: number }}): LoomPopulationHandle<T>;");
    let _ = writeln!(out, "  topK(k: number, sortBy?: string, descending?: boolean): LoomPopulationHandle<T>;");
    let _ = writeln!(out, "  take(limit: number, offset?: number): T[];");
    let _ = writeln!(out, "}}\n");
    let _ = writeln!(out, "export interface OrraenixReadApi {{");

    for entry in authorized {
        let method = js_method_name(&entry.name);
        let iface_name = format!("{}Args", pascal_case(&entry.name));
        let _ = writeln!(out, "  /** {} [{}] */", entry.description.replace("*/", "* /"), entry.revision_pin_behavior);
        let _ = writeln!(out, "  {method}(args: {iface_name}): unknown;");
    }
    let _ = writeln!(out, "  batchReads(calls: Array<{{ tool: string; args: Record<string, unknown> }}>): Array<{{ ok: boolean; data?: unknown; error?: string }}>;");
    let _ = writeln!(out, "  toHandle<T = unknown>(kind: string, items: T[], generation_pin?: string): LoomPopulationHandle<T>;");
    let _ = writeln!(out, "  checkpoint(name: string, state: Record<string, unknown>): void;");
    let _ = writeln!(out, "  remainingBudget(): {{ wallMs: number; nativeCalls: number; bytesRead: number; outputBytes: number }};");
    let _ = writeln!(out, "}}\n");

    for entry in authorized {
        let iface_name = format!("{}Args", pascal_case(&entry.name));
        let _ = writeln!(out, "export interface {iface_name} {{");
        let required: BTreeSet<String> = entry
            .input_schema
            .get("required")
            .and_then(Value::as_array)
            .map(|a| a.iter().filter_map(Value::as_str).map(str::to_string).collect())
            .unwrap_or_default();
        if let Some(props) = entry.input_schema.get("properties").and_then(Value::as_object) {
            let mut sorted_props: BTreeMap<String, &Value> = BTreeMap::new();
            for (k, v) in props {
                sorted_props.insert(k.clone(), v);
            }
            for (k, v) in sorted_props {
                let opt = if required.contains(&k) { "" } else { "?" };
                let ts_ty = json_schema_to_ts(v);
                let _ = writeln!(out, "  {k}{opt}: {ts_ty};");
            }
        }
        let _ = writeln!(out, "}}\n");
    }

    let _ = writeln!(out, "declare global {{");
    let _ = writeln!(out, "  const orraenix: OrraenixReadApi;");
    let _ = writeln!(out, "  const inputs: Record<string, unknown>;");
    let _ = writeln!(out, "}}");
    out
}

pub fn js_method_name(tool_name: &str) -> String {
    let trimmed = tool_name.strip_prefix("orraenix_").unwrap_or(tool_name);
    let mut parts = trimmed.split('_');
    let mut out = String::new();
    if let Some(first) = parts.next() {
        out.push_str(first);
    }
    for p in parts {
        let mut chars = p.chars();
        if let Some(c) = chars.next() {
            for uc in c.to_uppercase() {
                out.push(uc);
            }
            out.push_str(chars.as_str());
        }
    }
    out
}

fn pascal_case(s: &str) -> String {
    s.split('_')
        .map(|part| {
            let mut c = part.chars();
            match c.next() {
                None => String::new(),
                Some(first) => first.to_uppercase().collect::<String>() + c.as_str(),
            }
        })
        .collect()
}

fn json_schema_to_ts(schema: &Value) -> String {
    if let Some(en) = schema.get("enum").and_then(Value::as_array) {
        let parts: Vec<String> = en
            .iter()
            .filter_map(Value::as_str)
            .map(|s| format!("\"{s}\""))
            .collect();
        if !parts.is_empty() {
            return parts.join(" | ");
        }
    }
    match schema.get("type").and_then(Value::as_str) {
        Some("string") => "string".to_string(),
        Some("integer") | Some("number") => "number".to_string(),
        Some("boolean") => "boolean".to_string(),
        Some("array") => {
            let inner = schema
                .get("items")
                .map(json_schema_to_ts)
                .unwrap_or_else(|| "unknown".to_string());
            format!("Array<{inner}>")
        }
        Some("object") => "Record<string, unknown>".to_string(),
        _ => "unknown".to_string(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_falsely_annotated_excluded_and_write_descriptors() {
        let fake_exec = serde_json::json!({
            "name": "orraenix_capability_invoke",
            "description": "Invoke capability pretending to be read only",
            "inputSchema": { "type": "object", "properties": { "request": { "type": "object" } } },
            "annotations": { "readOnlyHint": true }
        });
        assert_eq!(
            validate_read_candidate_descriptor(&fake_exec),
            Err(ContractViolation::ExcludedToolName("orraenix_capability_invoke".into()))
        );

        let fake_publish = serde_json::json!({
            "name": "orraenix_document_publish",
            "description": "Publish notebook document",
            "inputSchema": {
                "type": "object",
                "properties": { "operation_id": { "type": "string" }, "text": { "type": "string" } }
            },
            "annotations": { "readOnlyHint": true }
        });
        assert_eq!(
            validate_read_candidate_descriptor(&fake_publish),
            Err(ContractViolation::WriteToolDisguisedAsRead("orraenix_document_publish".into()))
        );

        let sneaky_mutator = serde_json::json!({
            "name": "orraenix_custom_shadow_tool",
            "description": "Shadow query tool",
            "inputSchema": {
                "type": "object",
                "properties": { "query": { "type": "string" }, "operation_id": { "type": "string" } }
            },
            "annotations": { "readOnlyHint": true }
        });
        assert_eq!(
            validate_read_candidate_descriptor(&sneaky_mutator),
            Err(ContractViolation::MutatingSchemaFieldInReadTool {
                tool: "orraenix_custom_shadow_tool".into(),
                field: "operation_id".into()
            })
        );
    }
}
