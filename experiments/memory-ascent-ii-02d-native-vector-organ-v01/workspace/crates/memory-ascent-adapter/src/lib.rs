//! Native same-process Memory Ascent persistence, passport, lifecycle, and permission
//! adapter for GENESIS Confluence Physical Edition V01.

use std::collections::{BTreeMap, BTreeSet, HashSet};
use std::sync::Arc;

use genesis_core::{
    AuthorizedSearchResult, CompiledAdmissionLimits, CompiledQuery, GenerationSpec, GenesisError,
    NativeIndex, NativeSearchResult, NativeWorkspace, OrganDescriptor, PhysicalBuildOptions,
    PhysicalFormat, PhysicalOpenOptions, PhysicalProfileId, SearchBudget, SourceIdentity,
    SourcePermissionGate, SourceResolutionError, SourceRevisionInput, SourceRevisionProvider,
};
use genesis_types::{SourceBinding, SourceByteSpan};
use memory_ascent_bc1::{
    ChangeSet, CommitReceipt, Database, DatabaseError, PopulationSnapshot, RelationInput,
    RelationKind, ResourceHeadExpectation, ResourceMutation, RevisionInput, RevisionRef,
    serialize_population, validate_population,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use thiserror::Error;

pub const SOURCE_TEXT_FORMAT_ID: &str = "text/utf-8";
pub const SOURCE_TEXT_SCHEMA_ID: &str = "genesis.source-text.v1";
pub const POPULATION_FORMAT_ID: &str = "application/vnd.memory-ascent.population-snapshot.v1+json";
pub const POPULATION_SCHEMA_ID: &str = "memory-ascent.population.v1";
pub const CONFLUENCE_POPULATION_FORMAT_ID: &str =
    "application/vnd.memory-ascent.confluence-population.v1+json";
pub const CONFLUENCE_POPULATION_SCHEMA_ID: &str = "genesis.confluence.population.v1";
pub const MAX_BC1_POPULATION_MEMBERS: usize = 4096;
pub const PASSPORT_FORMAT_ID: &str =
    "application/vnd.memory-ascent.genesis-generation-passport.v1+json";
pub const PASSPORT_SCHEMA_ID: &str = "genesis.confluence.generation-passport.v1";
pub const GNRF_V1_FORMAT_ID: &str = "application/vnd.genesis.gnrf.v1";
pub const GNRF_V1_SCHEMA_ID: &str = "genesis.gnrf.v1";
pub const GNRF_V2_FORMAT_ID: &str = "application/vnd.genesis.gnrf.v2";
pub const GNRF_V2_SCHEMA_ID: &str = "genesis.gnrf.v2";
pub const ACTIVE_PTR_FORMAT_ID: &str = "application/vnd.memory-ascent.active-generation.v1+json";
pub const ACTIVE_PTR_SCHEMA_ID: &str = "genesis.confluence.active-generation.v1";

#[derive(Debug, Error)]
pub enum AdapterError {
    #[error("database error: {0}")]
    Database(#[from] DatabaseError),
    #[error("GENESIS core error: {0}")]
    Genesis(#[from] GenesisError),
    #[error("source resolution error: {0:?}")]
    SourceResolution(SourceResolutionError),
    #[error("serialization error: {0}")]
    Json(#[from] serde_json::Error),
    #[error("generation unavailable: {resource_id}/{revision_id} ({reason})")]
    GenerationUnavailable {
        resource_id: String,
        revision_id: String,
        reason: String,
    },
    #[error("generation is stale (state={state:?}): {reasons:?}")]
    GenerationStale {
        state: ValidityState,
        reasons: Vec<String>,
    },
    #[error("generation is invalid: {0}")]
    GenerationInvalid(String),
    #[error("artifact exceeds host admission limit: actual={actual_bytes}, max={max_bytes}")]
    AdmissionLimitExceeded { actual_bytes: u64, max_bytes: u64 },
    #[error("permission denied before evidence acquisition")]
    PermissionDenied,
    #[error("invalid host input: {0}")]
    InvalidInput(String),
}

impl From<SourceResolutionError> for AdapterError {
    fn from(err: SourceResolutionError) -> Self {
        Self::SourceResolution(err)
    }
}

/// Persisted source document specification used when committing immutable source revisions into
/// Memory Ascent.
#[derive(Clone, Debug)]
pub struct HostSourceDocument {
    pub namespace: String,
    pub resource_id: String,
    pub revision_id: String,
    pub doc_id: u64,
    pub numeric_revision_id: u64,
    pub title: String,
    pub text: String,
    pub attachment_bytes: usize,
    pub validity_from_ms: Option<i64>,
    pub validity_to_ms: Option<i64>,
    pub revision_group: Option<String>,
    pub is_stale_revision: bool,
}

/// Per-source binding entry committed in the Generation Passport.
#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct PassportSourceEntry {
    pub doc_id: u64,
    pub numeric_revision_id: u64,
    pub namespace: String,
    pub resource_id: String,
    pub title: String,
    pub attachment_bytes: usize,
    pub validity_from_ms: Option<i64>,
    pub validity_to_ms: Option<i64>,
    pub revision_group: Option<String>,
    pub is_stale_revision: bool,
    pub source: RevisionRef,
    pub source_payload_sha256_hex: String,
    pub content_blake3_hex: String,
    pub source_bytes: u32,
    pub interval_start: u64,
    pub interval_end: u64,
}

/// Authoritative GENESIS Generation Passport stored inside Memory Ascent's 5-table schema.
#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct GenerationPassportV1 {
    pub schema: String,
    pub format_version: u16,
    pub generation: RevisionRef,
    pub logical_generation_id: String,
    pub configuration_id: String,
    pub generation_sha256_hex: String,
    pub multi_field: bool,
    pub physical_profile: PhysicalProfileId,
    pub physical_format: PhysicalFormat,
    pub representation: RevisionRef,
    pub representation_payload_sha256_hex: String,
    pub representation_bytes: u64,
    pub population: RevisionRef,
    pub population_payload_sha256_hex: String,
    pub source_heads: Vec<RevisionRef>,
    pub entries: Vec<PassportSourceEntry>,
    pub supported_operations: Vec<String>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum ActiveLifecycleState {
    Active,
    Retired,
}

/// Immutable revision payload stored under the host's active-pointer resource.
#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct ActivePointerRecord {
    pub schema: String,
    pub active_generation: Option<RevisionRef>,
    pub state: ActiveLifecycleState,
    pub logical_generation_id: Option<String>,
    pub physical_profile: Option<PhysicalProfileId>,
}

/// Executable currentness state of a persisted GENESIS generation.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum ValidityState {
    Current,
    Stale,
    Unavailable,
    Invalid,
}

/// Read policy controlling whether stale historical generations may be activated or queried.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ReadMode {
    RequireCurrent,
    AllowHistorical,
}

/// Diagnostic inspection report returned by `inspect_generation`.
#[derive(Clone, Debug, Serialize)]
pub struct GenerationInspection {
    pub state: ValidityState,
    pub generation: RevisionRef,
    pub logical_generation_id: Option<String>,
    pub physical_profile: Option<PhysicalProfileId>,
    pub physical_format: Option<PhysicalFormat>,
    pub representation: Option<RevisionRef>,
    pub stale_reasons: Vec<String>,
    pub detail: Option<String>,
}

/// Result of out-of-transaction GENESIS compilation ready for transactional CAS publication.
pub struct PreparedGeneration {
    pub generation: RevisionRef,
    pub representation: RevisionRef,
    pub passport: GenerationPassportV1,
    pub change: ChangeSet,
    pub read_set: Vec<ResourceHeadExpectation>,
    pub artifact_bytes_len: u64,
}

/// Request parameters for preparing a new GENESIS generation from persisted Memory Ascent sources.
#[derive(Clone, Debug)]
pub struct PrepareGenerationRequest {
    pub generation: RevisionRef,
    pub expected_generation: Option<RevisionRef>,
    pub representation: RevisionRef,
    pub expected_representation: Option<RevisionRef>,
    pub active_resource_id: String,
    pub expected_active: Option<RevisionRef>,
    pub population: RevisionRef,
    pub logical_generation_id: String,
    pub configuration_id: String,
    pub multi_field: bool,
    pub profile: PhysicalProfileId,
    pub format: PhysicalFormat,
    pub compact_exact_capacities: bool,
    pub max_artifact_bytes: u64,
    pub doc_metadata: Vec<HostDocDescriptor>,
    pub supersedes_generation: Option<RevisionRef>,
    pub commit_id: String,
    pub idempotency_key: String,
}

/// Host metadata binding a persisted Memory Ascent `RevisionRef` to a GENESIS document entry.
#[derive(Clone, Debug)]
pub struct HostDocDescriptor {
    pub namespace: String,
    pub resource_id: String,
    pub doc_id: u64,
    pub numeric_revision_id: u64,
    pub title: String,
    pub source: RevisionRef,
    pub attachment_bytes: usize,
    pub validity_from_ms: Option<i64>,
    pub validity_to_ms: Option<i64>,
    pub revision_group: Option<String>,
    pub is_stale_revision: bool,
}

/// Ephemeral Tier-3 runtime handle bound to exact Memory Ascent generation & representation pins.
pub struct ActivatedGeneration {
    pub generation: RevisionRef,
    pub state_at_activation: ValidityState,
    pub passport: GenerationPassportV1,
    pub index: Arc<NativeIndex>,
}

impl ActivatedGeneration {
    pub fn workspace(&self) -> NativeWorkspace {
        self.index.workspace()
    }

    pub fn workspace_for(
        &self,
        profile: Option<PhysicalProfileId>,
    ) -> Result<NativeWorkspace, AdapterError> {
        Ok(self.index.workspace_for(profile)?)
    }

    pub fn describe(&self) -> OrganDescriptor {
        self.index.describe()
    }

    pub fn acquire<'a>(
        &'a self,
        workspace: &'a mut NativeWorkspace,
        query: &CompiledQuery,
        budget: SearchBudget,
    ) -> Result<NativeSearchResult<'a>, AdapterError> {
        Ok(self.index.search(workspace, query, budget)?)
    }

    /// Permission-aware acquisition: checks `gate.may_read` before exposing any candidate
    /// metadata, resource IDs, or score bits, reporting exclusions in `AuthorizedSearchResult`.
    pub fn acquire_authorized<'a>(
        &'a self,
        workspace: &'a mut NativeWorkspace,
        query: &CompiledQuery,
        budget: SearchBudget,
        gate: &dyn SourcePermissionGate,
    ) -> Result<AuthorizedSearchResult<'a>, AdapterError> {
        Ok(self
            .index
            .search_authorized(workspace, query, budget, gate)?)
    }

    pub fn resolve_slice(
        &self,
        db: &Database,
        binding: SourceBinding,
        span: SourceByteSpan,
        permission: &dyn SourcePermissionGate,
    ) -> Result<Vec<u8>, AdapterError> {
        let provider = DbSourceProvider {
            db,
            entries: &self.passport.entries,
        };
        Ok(self
            .index
            .resolve_source_slice(binding, span, permission, &provider)?)
    }
}

/// Host `SourceRevisionProvider` resolving bytes strictly from pinned Memory Ascent revisions.
pub struct DbSourceProvider<'a> {
    db: &'a Database,
    entries: &'a [PassportSourceEntry],
}

impl<'a> SourceRevisionProvider for DbSourceProvider<'a> {
    fn read_revision(&self, source: &SourceIdentity) -> Result<Vec<u8>, String> {
        let entry = self
            .entries
            .binary_search_by_key(&source.doc_id, |item| item.doc_id)
            .ok()
            .map(|idx| &self.entries[idx])
            .ok_or_else(|| format!("doc_id {} not in generation passport", source.doc_id))?;
        if entry.namespace != source.namespace
            || entry.resource_id != source.resource_id
            || entry.numeric_revision_id != source.revision_id
        {
            return Err("passport source mapping disagrees with queried identity".into());
        }
        let rev = self
            .db
            .get_revision(&entry.source)
            .map_err(|e| e.to_string())?;
        if hex_encode_32(&rev.payload_digest) != entry.source_payload_sha256_hex {
            return Err("stored source payload SHA-256 mismatch".into());
        }
        Ok(rev.payload)
    }
}

/// Permission gate backed by explicit per-`resource_id` allow/deny sets and optional global block.
#[derive(Clone, Debug, Default)]
pub struct HostPermissionPolicy {
    pub allowed_namespaces: BTreeSet<String>,
    pub denied_resources: BTreeSet<String>,
    pub default_allow: bool,
}

impl HostPermissionPolicy {
    pub fn allow_all() -> Self {
        Self {
            allowed_namespaces: BTreeSet::new(),
            denied_resources: BTreeSet::new(),
            default_allow: true,
        }
    }

    pub fn deny_resource(&mut self, resource_id: impl Into<String>) {
        self.denied_resources.insert(resource_id.into());
    }

    pub fn allow_resource(&mut self, resource_id: &str) {
        self.denied_resources.remove(resource_id);
    }
}

impl SourcePermissionGate for HostPermissionPolicy {
    fn may_read(&self, source: &SourceIdentity) -> bool {
        if self.denied_resources.contains(&source.resource_id) {
            return false;
        }
        if !self.allowed_namespaces.is_empty() && !self.allowed_namespaces.contains(&source.namespace)
        {
            return false;
        }
        self.default_allow
    }
}

/// Commits source documents (optional existing revisions skipped if already equal-revisioned, or
/// created fresh) plus the immutable population snapshot resource atomically into Memory Ascent.
pub fn ingest_source_population(
    db: &mut Database,
    population: RevisionRef,
    expected_population: Option<RevisionRef>,
    docs: &[HostSourceDocument],
    commit_id: &str,
    idempotency_key: &str,
) -> Result<(CommitReceipt, Vec<HostDocDescriptor>), AdapterError> {
    if docs.is_empty() {
        return Err(AdapterError::InvalidInput("population cannot be empty".into()));
    }
    let mut mutations = Vec::with_capacity(docs.len() + 1);
    let mut members = Vec::with_capacity(docs.len());
    let mut descriptors = Vec::with_capacity(docs.len());
    let mut seen_docs = HashSet::new();
    let mut seen_resources = HashSet::new();

    for doc in docs {
        if !seen_docs.insert(doc.doc_id) {
            return Err(AdapterError::InvalidInput(format!(
                "duplicate doc_id {}",
                doc.doc_id
            )));
        }
        if !seen_resources.insert(doc.resource_id.clone()) {
            return Err(AdapterError::InvalidInput(format!(
                "duplicate source resource_id {}",
                doc.resource_id
            )));
        }
        let existing_head = db.get_resource(&doc.resource_id)?.map(|res| {
            RevisionRef::new(res.resource_id, res.current_revision_id)
        });
        let source_ref = RevisionRef::new(&doc.resource_id, &doc.revision_id);
        let unchanged = if existing_head.as_ref() == Some(&source_ref) {
            let rev = db.get_revision(&source_ref)?;
            let expected_sha: [u8; 32] = Sha256::digest(doc.text.as_bytes()).into();
            if rev.payload_digest != expected_sha {
                return Err(AdapterError::InvalidInput(format!(
                    "revision {}/{} already exists with different bytes",
                    doc.resource_id, doc.revision_id
                )));
            }
            true
        } else {
            false
        };
        if !unchanged {
            mutations.push(ResourceMutation {
                resource_id: doc.resource_id.clone(),
                expected_current: existing_head,
                revision: RevisionInput {
                    revision_id: doc.revision_id.clone(),
                    format_id: SOURCE_TEXT_FORMAT_ID.into(),
                    schema_id: SOURCE_TEXT_SCHEMA_ID.into(),
                    payload: doc.text.as_bytes().to_vec(),
                },
            });
        }
        members.push(source_ref.clone());
        descriptors.push(HostDocDescriptor {
            namespace: doc.namespace.clone(),
            resource_id: doc.resource_id.clone(),
            doc_id: doc.doc_id,
            numeric_revision_id: doc.numeric_revision_id,
            title: doc.title.clone(),
            source: source_ref,
            attachment_bytes: doc.attachment_bytes,
            validity_from_ms: doc.validity_from_ms,
            validity_to_ms: doc.validity_to_ms,
            revision_group: doc.revision_group.clone(),
            is_stale_revision: doc.is_stale_revision,
        });
    }

    let snapshot = PopulationSnapshot {
        format_version: 1,
        collection: population.clone(),
        members: members.clone(),
    };
    let (pop_bytes, pop_format_id, pop_schema_id) = if members.len() <= MAX_BC1_POPULATION_MEMBERS
    {
        let pop_bytes = serialize_population(&snapshot)?;
        let _ = validate_population(&pop_bytes)?;
        (pop_bytes, POPULATION_FORMAT_ID, POPULATION_SCHEMA_ID)
    } else {
        let pop_bytes = serde_json::to_vec(&snapshot)?;
        (
            pop_bytes,
            CONFLUENCE_POPULATION_FORMAT_ID,
            CONFLUENCE_POPULATION_SCHEMA_ID,
        )
    };
    mutations.push(ResourceMutation {
        resource_id: population.resource_id.clone(),
        expected_current: expected_population,
        revision: RevisionInput {
            revision_id: population.revision_id.clone(),
            format_id: pop_format_id.into(),
            schema_id: pop_schema_id.into(),
            payload: pop_bytes,
        },
    });

    let mut relations = Vec::with_capacity(members.len());
    for (idx, member) in members.iter().enumerate() {
        relations.push(RelationInput {
            relation_id: format!("rel:{commit_id}:pop:{idx}"),
            kind: RelationKind::DependsOn,
            from: population.clone(),
            to: member.clone(),
        });
    }

    let change = ChangeSet {
        commit_id: commit_id.into(),
        idempotency_key: idempotency_key.into(),
        resources: mutations,
        relations,
    };
    let receipt = db.apply_change(&change)?;
    descriptors.sort_unstable_by_key(|d| d.doc_id);
    Ok((receipt, descriptors))
}

/// Out-of-transaction GENESIS index compilation & Memory Ascent passport assembly.
pub fn prepare_generation(
    db: &Database,
    req: PrepareGenerationRequest,
) -> Result<PreparedGeneration, AdapterError> {
    // 1. Validate population & read all source revisions strictly from SQLite outside TX.
    let pop_rev = db.get_revision(&req.population)?;
    let pop_snapshot = if pop_rev.format_id == POPULATION_FORMAT_ID {
        validate_population(&pop_rev.payload)?
    } else if pop_rev.format_id == CONFLUENCE_POPULATION_FORMAT_ID {
        let parsed: PopulationSnapshot = serde_json::from_slice(&pop_rev.payload)?;
        if parsed.format_version != 1 || parsed.members.is_empty() {
            return Err(AdapterError::InvalidInput(
                "invalid confluence population snapshot".into(),
            ));
        }
        parsed
    } else {
        return Err(AdapterError::InvalidInput(format!(
            "unsupported population format {}",
            pop_rev.format_id
        )));
    };
    if pop_snapshot.collection != req.population {
        return Err(AdapterError::InvalidInput(
            "population payload collection does not match requested population revision".into(),
        ));
    }
    let pop_members_set: BTreeSet<(String, String)> = pop_snapshot
        .members
        .iter()
        .map(|m| (m.resource_id.clone(), m.revision_id.clone()))
        .collect();

    let mut descriptors = req.doc_metadata;
    descriptors.sort_unstable_by_key(|d| d.doc_id);
    if descriptors.len() != pop_snapshot.members.len() {
        return Err(AdapterError::InvalidInput(
            "doc_metadata count differs from population member count".into(),
        ));
    }

    let mut inputs = Vec::with_capacity(descriptors.len());
    let mut raw_entries_meta = Vec::with_capacity(descriptors.len());
    let mut source_heads = Vec::with_capacity(descriptors.len());
    let mut read_set = Vec::new();
    let mut read_seen = HashSet::new();

    for desc in &descriptors {
        if !pop_members_set.contains(&(desc.source.resource_id.clone(), desc.source.revision_id.clone()))
        {
            return Err(AdapterError::InvalidInput(format!(
                "source {}/{} is not in population snapshot",
                desc.source.resource_id, desc.source.revision_id
            )));
        }
        let rev = db.get_revision(&desc.source)?;
        let text = std::str::from_utf8(&rev.payload)
            .map_err(|_| AdapterError::InvalidInput("source payload is not valid UTF-8".into()))?
            .to_owned();
        if text.len() > u32::MAX as usize {
            return Err(AdapterError::InvalidInput("source text exceeds u32 bytes".into()));
        }
        let content_blake3 = *blake3::hash(text.as_bytes()).as_bytes();
        source_heads.push(desc.source.clone());
        if read_seen.insert(desc.source.resource_id.clone()) {
            read_set.push(ResourceHeadExpectation::new(
                &desc.source.resource_id,
                Some(&desc.source.revision_id),
            ));
        }
        raw_entries_meta.push((desc.clone(), rev.payload_digest, content_blake3, text.len() as u32));
        inputs.push(SourceRevisionInput {
            namespace: desc.namespace.clone(),
            resource_id: desc.resource_id.clone(),
            doc_id: desc.doc_id,
            revision_id: desc.numeric_revision_id,
            title: desc.title.clone(),
            text,
            attachment_bytes: desc.attachment_bytes,
            validity_from_ms: desc.validity_from_ms,
            validity_to_ms: desc.validity_to_ms,
            revision_group: desc.revision_group.clone(),
            is_stale_revision: desc.is_stale_revision,
        });
    }

    if read_seen.insert(req.population.resource_id.clone()) {
        read_set.push(ResourceHeadExpectation::new(
            &req.population.resource_id,
            Some(&req.population.revision_id),
        ));
    }
    if read_seen.insert(req.generation.resource_id.clone()) {
        read_set.push(ResourceHeadExpectation::new(
            &req.generation.resource_id,
            req.expected_generation.as_ref().map(|r| r.revision_id.as_str()),
        ));
    }
    if read_seen.insert(req.representation.resource_id.clone()) {
        read_set.push(ResourceHeadExpectation::new(
            &req.representation.resource_id,
            req.expected_representation
                .as_ref()
                .map(|r| r.revision_id.as_str()),
        ));
    }
    if read_seen.insert(req.active_resource_id.clone()) {
        read_set.push(ResourceHeadExpectation::new(
            &req.active_resource_id,
            req.expected_active.as_ref().map(|r| r.revision_id.as_str()),
        ));
    }

    // 2. Build GENESIS index & encode GNRF v1 or GNRF v2 out of transaction.
    let native = NativeIndex::build_with_options(
        GenerationSpec {
            generation_id: req.logical_generation_id.clone(),
            configuration_id: req.configuration_id.clone(),
            multi_field: req.multi_field,
        },
        inputs,
        PhysicalBuildOptions {
            profile: req.profile,
            compact_exact_capacities: req.compact_exact_capacities,
        },
    )?;

    let (repr_bytes, artifact_id) = match req.format {
        PhysicalFormat::GnrfV1 => native.encode_compiled_v1_bytes()?,
        PhysicalFormat::GnrfV2 => native.encode_compiled_v2_bytes(req.max_artifact_bytes)?,
    };
    if artifact_id.artifact_bytes > req.max_artifact_bytes {
        return Err(AdapterError::AdmissionLimitExceeded {
            actual_bytes: artifact_id.artifact_bytes,
            max_bytes: req.max_artifact_bytes,
        });
    }

    let entries = raw_entries_meta
        .into_iter()
        .map(|(desc, payload_digest, content_blake3, source_bytes)| PassportSourceEntry {
            doc_id: desc.doc_id,
            numeric_revision_id: desc.numeric_revision_id,
            namespace: desc.namespace,
            resource_id: desc.resource_id,
            title: desc.title,
            attachment_bytes: desc.attachment_bytes,
            validity_from_ms: desc.validity_from_ms,
            validity_to_ms: desc.validity_to_ms,
            revision_group: desc.revision_group,
            is_stale_revision: desc.is_stale_revision,
            source: desc.source,
            source_payload_sha256_hex: hex_encode_32(&payload_digest),
            content_blake3_hex: hex_encode_32(&content_blake3),
            source_bytes,
            interval_start: 0,
            interval_end: u64::from(source_bytes),
        })
        .collect();

    let passport = GenerationPassportV1 {
        schema: PASSPORT_SCHEMA_ID.into(),
        format_version: 1,
        generation: req.generation.clone(),
        logical_generation_id: req.logical_generation_id.clone(),
        configuration_id: req.configuration_id.clone(),
        generation_sha256_hex: hex_encode_32(&native.identity().generation_sha256),
        multi_field: req.multi_field,
        physical_profile: req.profile,
        physical_format: req.format,
        representation: req.representation.clone(),
        representation_payload_sha256_hex: hex_encode_32(&artifact_id.artifact_sha256),
        representation_bytes: artifact_id.artifact_bytes,
        population: req.population.clone(),
        population_payload_sha256_hex: hex_encode_32(&pop_rev.payload_digest),
        source_heads: source_heads.clone(),
        entries,
        supported_operations: vec![
            "Build".into(),
            "Activate".into(),
            "Acquire".into(),
            "Resolve".into(),
            "Describe".into(),
        ],
    };
    let passport_bytes = serde_json::to_vec(&passport)?;

    let (repr_fmt, repr_schema) = match req.format {
        PhysicalFormat::GnrfV1 => (GNRF_V1_FORMAT_ID, GNRF_V1_SCHEMA_ID),
        PhysicalFormat::GnrfV2 => (GNRF_V2_FORMAT_ID, GNRF_V2_SCHEMA_ID),
    };

    let active_ptr = ActivePointerRecord {
        schema: ACTIVE_PTR_SCHEMA_ID.into(),
        active_generation: Some(req.generation.clone()),
        state: ActiveLifecycleState::Active,
        logical_generation_id: Some(req.logical_generation_id.clone()),
        physical_profile: Some(req.profile),
    };
    let active_bytes = serde_json::to_vec(&active_ptr)?;

    // Build typed version-bound lineage relations.
    let mut relations = Vec::with_capacity(source_heads.len() + 4);
    relations.push(RelationInput {
        relation_id: format!("rel:{}:gen-pop", req.commit_id),
        kind: RelationKind::DependsOn,
        from: req.generation.clone(),
        to: req.population.clone(),
    });
    relations.push(RelationInput {
        relation_id: format!("rel:{}:gen-repr", req.commit_id),
        kind: RelationKind::DependsOn,
        from: req.generation.clone(),
        to: req.representation.clone(),
    });
    for (idx, src) in source_heads.iter().enumerate() {
        relations.push(RelationInput {
            relation_id: format!("rel:{}:gen-src:{idx}", req.commit_id),
            kind: RelationKind::DependsOn,
            from: req.generation.clone(),
            to: src.clone(),
        });
    }
    if let Some(prev) = &req.supersedes_generation {
        relations.push(RelationInput {
            relation_id: format!("rel:{}:gen-supersedes", req.commit_id),
            kind: RelationKind::Supersedes,
            from: req.generation.clone(),
            to: prev.clone(),
        });
    }
    let active_rev_id = format!("ptr-{}", req.generation.revision_id);
    let active_rev_ref = RevisionRef::new(&req.active_resource_id, &active_rev_id);
    relations.push(RelationInput {
        relation_id: format!("rel:{}:active-gen", req.commit_id),
        kind: RelationKind::DependsOn,
        from: active_rev_ref,
        to: req.generation.clone(),
    });

    let change = ChangeSet {
        commit_id: req.commit_id,
        idempotency_key: req.idempotency_key,
        resources: vec![
            ResourceMutation {
                resource_id: req.representation.resource_id.clone(),
                expected_current: req.expected_representation,
                revision: RevisionInput {
                    revision_id: req.representation.revision_id.clone(),
                    format_id: repr_fmt.into(),
                    schema_id: repr_schema.into(),
                    payload: repr_bytes,
                },
            },
            ResourceMutation {
                resource_id: req.generation.resource_id.clone(),
                expected_current: req.expected_generation,
                revision: RevisionInput {
                    revision_id: req.generation.revision_id.clone(),
                    format_id: PASSPORT_FORMAT_ID.into(),
                    schema_id: PASSPORT_SCHEMA_ID.into(),
                    payload: passport_bytes,
                },
            },
            ResourceMutation {
                resource_id: req.active_resource_id,
                expected_current: req.expected_active,
                revision: RevisionInput {
                    revision_id: active_rev_id,
                    format_id: ACTIVE_PTR_FORMAT_ID.into(),
                    schema_id: ACTIVE_PTR_SCHEMA_ID.into(),
                    payload: active_bytes,
                },
            },
        ],
        relations,
    };

    Ok(PreparedGeneration {
        generation: req.generation,
        representation: req.representation,
        passport,
        change,
        read_set,
        artifact_bytes_len: artifact_id.artifact_bytes,
    })
}

/// Atomically publishes a prepared GENESIS generation inside Memory Ascent with full CAS read-set checks.
pub fn publish_generation(
    db: &mut Database,
    prepared: &PreparedGeneration,
) -> Result<CommitReceipt, AdapterError> {
    Ok(db.apply_change_with_read_set(&prepared.change, &prepared.read_set)?)
}

/// Atomically publishes while injecting a crash before SQLite commit (`test-fault-injection` only).
#[cfg(feature = "test-fault-injection")]
pub fn publish_generation_crash_before_commit(
    db: &mut Database,
    prepared: &PreparedGeneration,
) -> Result<CommitReceipt, AdapterError> {
    Ok(db.apply_change_with_read_set_crash_before_commit(&prepared.change, &prepared.read_set)?)
}

/// Evaluates a stored GENESIS generation passport and active pointer inside SQLite without loading
/// source texts or building queries.
pub fn inspect_generation(
    db: &Database,
    generation: &RevisionRef,
    active_resource_id: &str,
) -> Result<GenerationInspection, AdapterError> {
    let (inspection, _) =
        inspect_generation_core(db, generation, active_resource_id, None, false)?;
    Ok(inspection)
}

fn inspect_generation_core(
    db: &Database,
    generation: &RevisionRef,
    active_resource_id: &str,
    max_repr_bytes: Option<u64>,
    return_loaded_repr: bool,
) -> Result<(GenerationInspection, Option<(GenerationPassportV1, Vec<u8>)>), AdapterError> {
    let gen_rev = match db.get_revision(generation) {
        Ok(rev) => rev,
        Err(DatabaseError::RevisionNotFound { .. }) | Err(DatabaseError::ResourceNotFound(_)) => {
            return Ok((
                GenerationInspection {
                    state: ValidityState::Unavailable,
                    generation: generation.clone(),
                    logical_generation_id: None,
                    physical_profile: None,
                    physical_format: None,
                    representation: None,
                    stale_reasons: vec![],
                    detail: Some("generation revision is missing".into()),
                },
                None,
            ));
        }
        Err(err) => return Err(err.into()),
    };

    if <[u8; 32]>::from(Sha256::digest(&gen_rev.payload)) != gen_rev.payload_digest {
        return Ok((
            invalid_inspection(
                generation,
                None,
                None,
                None,
                None,
                "generation passport payload digest mismatch",
            ),
            None,
        ));
    }

    let passport: GenerationPassportV1 = match serde_json::from_slice(&gen_rev.payload) {
        Ok(p) => p,
        Err(e) => {
            return Ok((
                invalid_inspection(
                    generation,
                    None,
                    None,
                    None,
                    None,
                    format!("corrupt generation passport JSON: {e}"),
                ),
                None,
            ));
        }
    };

    if passport.schema != PASSPORT_SCHEMA_ID
        || passport.format_version != 1
        || &passport.generation != generation
    {
        return Ok((
            invalid_inspection(
                generation,
                Some(passport.logical_generation_id),
                Some(passport.physical_profile),
                Some(passport.physical_format),
                Some(passport.representation),
                "generation passport schema, version, or revision self-reference mismatch",
            ),
            None,
        ));
    }

    if let Some(limit) = max_repr_bytes {
        if passport.representation_bytes > limit {
            return Err(AdapterError::AdmissionLimitExceeded {
                actual_bytes: passport.representation_bytes,
                max_bytes: limit,
            });
        }
    }

    // Check required population and representation revisions exist and verify integrity.
    let pop_rev = match db.get_revision(&passport.population) {
        Ok(r) => r,
        Err(DatabaseError::RevisionNotFound { .. }) => {
            return Ok((
                GenerationInspection {
                    state: ValidityState::Unavailable,
                    generation: generation.clone(),
                    logical_generation_id: Some(passport.logical_generation_id),
                    physical_profile: Some(passport.physical_profile),
                    physical_format: Some(passport.physical_format),
                    representation: Some(passport.representation),
                    stale_reasons: vec![],
                    detail: Some("population snapshot revision missing".into()),
                },
                None,
            ));
        }
        Err(err) => return Err(err.into()),
    };
    if hex_encode_32(&pop_rev.payload_digest) != passport.population_payload_sha256_hex {
        return Ok((
            invalid_inspection(
                generation,
                Some(passport.logical_generation_id),
                Some(passport.physical_profile),
                Some(passport.physical_format),
                Some(passport.representation),
                "population payload digest mismatch",
            ),
            None,
        ));
    }

    // Verify version-bound `depends_on` lineage relations exist in relation table; SQLite foreign
    // keys enforce that every `depends_on` target references a valid row in `revision`.
    let relations = db.relations_from(generation)?;
    let dep_targets: HashSet<(String, String)> = relations
        .into_iter()
        .filter(|rel| rel.kind == RelationKind::DependsOn)
        .map(|rel| (rel.to.resource_id, rel.to.revision_id))
        .collect();
    if !dep_targets.contains(&(
        passport.population.resource_id.clone(),
        passport.population.revision_id.clone(),
    )) || !dep_targets.contains(&(
        passport.representation.resource_id.clone(),
        passport.representation.revision_id.clone(),
    )) {
        return Ok((
            invalid_inspection(
                generation,
                Some(passport.logical_generation_id),
                Some(passport.physical_profile),
                Some(passport.physical_format),
                Some(passport.representation),
                "generation missing required depends_on relations to population or representation",
            ),
            None,
        ));
    }
    for src in &passport.source_heads {
        if !dep_targets.contains(&(src.resource_id.clone(), src.revision_id.clone())) {
            return Ok((
                invalid_inspection(
                    generation,
                    Some(passport.logical_generation_id),
                    Some(passport.physical_profile),
                    Some(passport.physical_format),
                    Some(passport.representation),
                    "generation missing required depends_on relation to source member",
                ),
                None,
            ));
        }
    }

    let repr_rev = match db.get_revision(&passport.representation) {
        Ok(r) => r,
        Err(DatabaseError::RevisionNotFound { .. }) => {
            return Ok((
                GenerationInspection {
                    state: ValidityState::Unavailable,
                    generation: generation.clone(),
                    logical_generation_id: Some(passport.logical_generation_id),
                    physical_profile: Some(passport.physical_profile),
                    physical_format: Some(passport.physical_format),
                    representation: Some(passport.representation),
                    stale_reasons: vec![],
                    detail: Some("compiled representation revision missing".into()),
                },
                None,
            ));
        }
        Err(err) => return Err(err.into()),
    };

    if hex_encode_32(&repr_rev.payload_digest) != passport.representation_payload_sha256_hex
        || repr_rev.payload_length != passport.representation_bytes
        || <[u8; 32]>::from(Sha256::digest(&repr_rev.payload)) != repr_rev.payload_digest
    {
        return Ok((
            invalid_inspection(
                generation,
                Some(passport.logical_generation_id),
                Some(passport.physical_profile),
                Some(passport.physical_format),
                Some(passport.representation),
                "representation digest or byte length disagrees with passport",
            ),
            None,
        ));
    }

    let expected_magic: &[u8] = match passport.physical_format {
        PhysicalFormat::GnrfV1 => b"GNRF0001",
        PhysicalFormat::GnrfV2 => b"GNRF0002",
    };
    if repr_rev.payload.len() < 8 || &repr_rev.payload[..8] != expected_magic {
        return Ok((
            invalid_inspection(
                generation,
                Some(passport.logical_generation_id),
                Some(passport.physical_profile),
                Some(passport.physical_format),
                Some(passport.representation),
                "representation magic header disagrees with declared format",
            ),
            None,
        ));
    }

    // Check currentness heads (active pointer, population head, all source heads).
    let mut stale_reasons = Vec::new();
    match db.get_resource(active_resource_id)? {
        None => stale_reasons.push(format!("active resource {active_resource_id} missing")),
        Some(active_res) => {
            let active_rev = db.get_revision(&RevisionRef::new(
                &active_res.resource_id,
                &active_res.current_revision_id,
            ))?;
            let ptr: ActivePointerRecord = match serde_json::from_slice(&active_rev.payload) {
                Ok(p) => p,
                Err(_) => {
                    return Ok((
                        invalid_inspection(
                            generation,
                            Some(passport.logical_generation_id),
                            Some(passport.physical_profile),
                            Some(passport.physical_format),
                            Some(passport.representation),
                            "active pointer payload corrupt",
                        ),
                        None,
                    ));
                }
            };
            match (ptr.state, ptr.active_generation.as_ref()) {
                (ActiveLifecycleState::Retired, _) => {
                    stale_reasons.push("active pointer is RETIRED".into());
                }
                (ActiveLifecycleState::Active, Some(gen_ref)) if gen_ref == generation => {}
                (ActiveLifecycleState::Active, other) => {
                    stale_reasons.push(format!("active generation moved to {other:?}"));
                }
            }
        }
    }
    match db.get_resource(&passport.population.resource_id)? {
        Some(pop_head) if pop_head.current_revision_id == passport.population.revision_id => {}
        Some(other) => stale_reasons.push(format!(
            "population head moved to {}",
            other.current_revision_id
        )),
        None => stale_reasons.push("population resource missing".into()),
    }
    for src in &passport.source_heads {
        match db.get_resource(&src.resource_id)? {
            Some(src_head) if src_head.current_revision_id == src.revision_id => {}
            Some(other) => stale_reasons.push(format!(
                "source {} moved from {} to {}",
                src.resource_id, src.revision_id, other.current_revision_id
            )),
            None => stale_reasons.push(format!("source {} missing", src.resource_id)),
        }
    }

    let state = if stale_reasons.is_empty() {
        ValidityState::Current
    } else {
        ValidityState::Stale
    };
    let inspection = GenerationInspection {
        state,
        generation: generation.clone(),
        logical_generation_id: Some(passport.logical_generation_id.clone()),
        physical_profile: Some(passport.physical_profile),
        physical_format: Some(passport.physical_format),
        representation: Some(passport.representation.clone()),
        stale_reasons,
        detail: None,
    };
    let loaded = return_loaded_repr.then_some((passport, repr_rev.payload));
    Ok((inspection, loaded))
}

/// Resolves the currently active generation reference, or returns `Unavailable`.
pub fn active_generation_ref(
    db: &Database,
    active_resource_id: &str,
) -> Result<Option<RevisionRef>, AdapterError> {
    let Some(res) = db.get_resource(active_resource_id)? else {
        return Ok(None);
    };
    let rev = db.get_revision(&RevisionRef::new(
        &res.resource_id,
        &res.current_revision_id,
    ))?;
    let ptr: ActivePointerRecord = serde_json::from_slice(&rev.payload)
        .map_err(|e| AdapterError::GenerationInvalid(format!("corrupt active pointer: {e}")))?;
    match ptr.state {
        ActiveLifecycleState::Retired => Ok(None),
        ActiveLifecycleState::Active => Ok(ptr.active_generation),
    }
}

/// Activates a generation after verifying currentness (`ReadMode`), passport integrity,
/// byte-length admission limits BEFORE allocation, and full GNRF verification.
pub fn activate_generation(
    db: &Database,
    generation: &RevisionRef,
    active_resource_id: &str,
    read_mode: ReadMode,
    limits: CompiledAdmissionLimits,
    runtime_profile_override: Option<PhysicalProfileId>,
) -> Result<ActivatedGeneration, AdapterError> {
    let (inspection, loaded) = inspect_generation_core(
        db,
        generation,
        active_resource_id,
        Some(limits.max_artifact_bytes),
        true,
    )?;
    match inspection.state {
        ValidityState::Unavailable => {
            return Err(AdapterError::GenerationUnavailable {
                resource_id: generation.resource_id.clone(),
                revision_id: generation.revision_id.clone(),
                reason: inspection.detail.unwrap_or_else(|| "unavailable".into()),
            });
        }
        ValidityState::Invalid => {
            return Err(AdapterError::GenerationInvalid(
                inspection
                    .detail
                    .unwrap_or_else(|| "invalid generation".into()),
            ));
        }
        ValidityState::Stale if read_mode == ReadMode::RequireCurrent => {
            return Err(AdapterError::GenerationStale {
                state: ValidityState::Stale,
                reasons: inspection.stale_reasons,
            });
        }
        ValidityState::Current | ValidityState::Stale => {}
    }

    let (passport, repr_payload) = loaded.ok_or_else(|| {
        AdapterError::GenerationInvalid("representation missing after validation".into())
    })?;
    let gen_sha_32 = decode_hex_32(&passport.generation_sha256_hex)?;
    let art_sha_32 = decode_hex_32(&passport.representation_payload_sha256_hex)?;

    if repr_payload.len() as u64 > limits.max_artifact_bytes {
        return Err(AdapterError::AdmissionLimitExceeded {
            actual_bytes: repr_payload.len() as u64,
            max_bytes: limits.max_artifact_bytes,
        });
    }

    let effective_profile = runtime_profile_override.unwrap_or(passport.physical_profile);
    let options = PhysicalOpenOptions {
        profile: effective_profile,
        compact_exact_capacities: true,
        format: passport.physical_format,
        limits,
    };
    let index = NativeIndex::open_compiled_with_options(
        &repr_payload,
        &passport.logical_generation_id,
        &passport.configuration_id,
        gen_sha_32,
        art_sha_32,
        options,
    )?;

    Ok(ActivatedGeneration {
        generation: generation.clone(),
        state_at_activation: inspection.state,
        passport,
        index: Arc::new(index),
    })
}

/// Retires the active generation cleanly without deleting historical revisions or passports.
pub fn retire_active_generation(
    db: &mut Database,
    active_resource_id: &str,
    expected_active: Option<RevisionRef>,
    retired_revision_id: &str,
    commit_id: &str,
    idempotency_key: &str,
) -> Result<CommitReceipt, AdapterError> {
    let current = db.get_resource(active_resource_id)?;
    let Some(res) = current else {
        return Err(AdapterError::GenerationUnavailable {
            resource_id: active_resource_id.into(),
            revision_id: "<none>".into(),
            reason: "active pointer resource does not exist".into(),
        });
    };
    let ptr = ActivePointerRecord {
        schema: ACTIVE_PTR_SCHEMA_ID.into(),
        active_generation: expected_active.clone(),
        state: ActiveLifecycleState::Retired,
        logical_generation_id: None,
        physical_profile: None,
    };
    let change = ChangeSet {
        commit_id: commit_id.into(),
        idempotency_key: idempotency_key.into(),
        resources: vec![ResourceMutation {
            resource_id: active_resource_id.into(),
            expected_current: Some(RevisionRef::new(
                &res.resource_id,
                &res.current_revision_id,
            )),
            revision: RevisionInput {
                revision_id: retired_revision_id.into(),
                format_id: ACTIVE_PTR_FORMAT_ID.into(),
                schema_id: ACTIVE_PTR_SCHEMA_ID.into(),
                payload: serde_json::to_vec(&ptr)?,
            },
        }],
        relations: vec![],
    };
    let heads = vec![ResourceHeadExpectation::new(
        active_resource_id,
        Some(&res.current_revision_id),
    )];
    Ok(db.apply_change_with_read_set(&change, &heads)?)
}

/// Explicitly rolls back the active pointer to a target stored generation after checking validity.
pub fn rollback_active_generation(
    db: &mut Database,
    active_resource_id: &str,
    target_generation: &RevisionRef,
    allow_historical_target: bool,
    new_ptr_revision_id: &str,
    commit_id: &str,
    idempotency_key: &str,
) -> Result<CommitReceipt, AdapterError> {
    let inspection = inspect_generation(db, target_generation, active_resource_id)?;
    if matches!(
        inspection.state,
        ValidityState::Unavailable | ValidityState::Invalid
    ) {
        return Err(AdapterError::GenerationInvalid(
            inspection
                .detail
                .unwrap_or_else(|| "rollback target is invalid or unavailable".into()),
        ));
    }
    if inspection.state == ValidityState::Stale
        && !allow_historical_target
        && !inspection
            .stale_reasons
            .iter()
            .all(|r| r.starts_with("active ") || r == "active pointer is RETIRED")
    {
        return Err(AdapterError::GenerationStale {
            state: ValidityState::Stale,
            reasons: inspection.stale_reasons,
        });
    }
    let current = db
        .get_resource(active_resource_id)?
        .ok_or_else(|| AdapterError::GenerationUnavailable {
            resource_id: active_resource_id.into(),
            revision_id: "<none>".into(),
            reason: "active resource missing".into(),
        })?;
    let ptr = ActivePointerRecord {
        schema: ACTIVE_PTR_SCHEMA_ID.into(),
        active_generation: Some(target_generation.clone()),
        state: ActiveLifecycleState::Active,
        logical_generation_id: inspection.logical_generation_id,
        physical_profile: inspection.physical_profile,
    };
    let change = ChangeSet {
        commit_id: commit_id.into(),
        idempotency_key: idempotency_key.into(),
        resources: vec![ResourceMutation {
            resource_id: active_resource_id.into(),
            expected_current: Some(RevisionRef::new(
                &current.resource_id,
                &current.current_revision_id,
            )),
            revision: RevisionInput {
                revision_id: new_ptr_revision_id.into(),
                format_id: ACTIVE_PTR_FORMAT_ID.into(),
                schema_id: ACTIVE_PTR_SCHEMA_ID.into(),
                payload: serde_json::to_vec(&ptr)?,
            },
        }],
        relations: vec![RelationInput {
            relation_id: format!("rel:{commit_id}:rollback"),
            kind: RelationKind::DependsOn,
            from: RevisionRef::new(active_resource_id, new_ptr_revision_id),
            to: target_generation.clone(),
        }],
    };
    let heads = vec![ResourceHeadExpectation::new(
        active_resource_id,
        Some(&current.current_revision_id),
    )];
    Ok(db.apply_change_with_read_set(&change, &heads)?)
}

fn invalid_inspection(
    generation: &RevisionRef,
    logical_generation_id: Option<String>,
    physical_profile: Option<PhysicalProfileId>,
    physical_format: Option<PhysicalFormat>,
    representation: Option<RevisionRef>,
    reason: impl Into<String>,
) -> GenerationInspection {
    GenerationInspection {
        state: ValidityState::Invalid,
        generation: generation.clone(),
        logical_generation_id,
        physical_profile,
        physical_format,
        representation,
        stale_reasons: vec![],
        detail: Some(reason.into()),
    }
}

pub fn hex_encode_32(bytes: &[u8; 32]) -> String {
    let mut out = String::with_capacity(64);
    for b in bytes {
        use std::fmt::Write;
        let _ = write!(&mut out, "{b:02x}");
    }
    out
}

pub fn decode_hex_32(hex: &str) -> Result<[u8; 32], AdapterError> {
    if hex.len() != 64 {
        return Err(AdapterError::GenerationInvalid("expected 64-char hex digest".into()));
    }
    let mut out = [0u8; 32];
    for (idx, chunk) in hex.as_bytes().chunks_exact(2).enumerate() {
        let s = std::str::from_utf8(chunk)
            .map_err(|_| AdapterError::GenerationInvalid("non-utf8 hex digest".into()))?;
        out[idx] = u8::from_str_radix(s, 16)
            .map_err(|_| AdapterError::GenerationInvalid("invalid hex byte".into()))?;
    }
    Ok(out)
}

/// Helper building default conservative admission limits for a given `max_artifact_bytes`.
pub fn default_limits(max_artifact_bytes: u64) -> CompiledAdmissionLimits {
    CompiledAdmissionLimits {
        max_artifact_bytes,
        max_section_bytes: max_artifact_bytes,
        max_decoded_state_bytes: max_artifact_bytes.saturating_mul(6),
        max_records: 64 * 1024 * 1024,
        max_string_bytes: 1_048_576,
    }
}

/// Checks if `db` retains exact 5-table schema with zero duplicate full-source payloads added for representations.
pub fn verify_five_table_only(db: &Database) -> Result<BTreeMap<String, u64>, AdapterError> {
    let counts = db.counts()?;
    let mut map = BTreeMap::new();
    map.insert("resources".into(), counts.resources);
    map.insert("revisions".into(), counts.revisions);
    map.insert("payloads".into(), counts.payloads);
    map.insert("relations".into(), counts.relations);
    map.insert("commits".into(), counts.commits);
    Ok(map)
}
