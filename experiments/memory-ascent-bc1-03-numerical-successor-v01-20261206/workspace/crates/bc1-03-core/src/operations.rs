use std::collections::HashSet;

use serde::Serialize;
use sha2::{Digest, Sha256};

use crate::{
    ByteInterval, ChangeSet, CommitReceipt, Coordinate, Database, DatabaseError,
    GenerationValidity, OwnedPayloadSnapshot, PayloadRange, ReadMode, Relation, RelationDirection,
    RelationKind, RepresentationPassport, Resource, ResourceHeadExpectation, RevisionMetadata,
    RevisionRef, SqliteMemoryCounters, inspect_generation, resolve_coordinates,
    validate_population,
};

pub const MAX_FRAME_BYTES: usize = 1024 * 1024;
pub const MAX_RESPONSE_BYTES: usize = 1024 * 1024;
pub const MAX_PAYLOAD_OUTPUT_BYTES: usize = 128 * 1024;
pub const MAX_COORDINATES: usize = 64;
pub const MAX_RELATIONS: usize = 128;
pub const MAX_MUTATION_BYTES: usize = 256 * 1024;
pub const MAX_MUTATION_ITEMS: usize = 64;
pub const MAX_GENERATION_ENTRIES: usize = 256;
pub const MAX_GENERATION_SOURCE_BYTES: u64 = 16 * 1024 * 1024;
pub const MAX_SOURCE_PAYLOAD_BYTES: u64 = 16 * 1024 * 1024;
pub const MAX_RANGES: usize = 64;
const MAX_PASSPORT_BYTES: u64 = 4 * 1024 * 1024;
const MAX_POPULATION_BYTES: u64 = 4 * 1024 * 1024;
const MAX_REPRESENTATION_BYTES: u64 = 1024 * 1024;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum AuthorizationPolicy {
    ReadOnly,
    Writer,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct WriteScope {
    pub scope_id: String,
    pub resource_prefix: String,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum PayloadReadMode {
    OrdinaryRange,
    VerifiedBlobBatch,
    VerifiedOwnedSnapshot,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ResolutionMode {
    CurrentOnly,
    HistoricalExplicit,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct RequestedRange {
    pub offset: u64,
    pub length: usize,
}

#[derive(Clone, Debug)]
pub enum NativeOperation {
    ResourceGet {
        resource_id: String,
    },
    RevisionGet {
        reference: RevisionRef,
    },
    PayloadRead {
        reference: RevisionRef,
        mode: PayloadReadMode,
        ranges: Vec<RequestedRange>,
    },
    RelationTrace {
        reference: RevisionRef,
        direction: RelationDirection,
        limit: usize,
    },
    GenerationInspect {
        generation: RevisionRef,
    },
    CoordinateResolve {
        generation: RevisionRef,
        ordinals: Vec<u32>,
        mode: ResolutionMode,
    },
    ChangeSetApply {
        scope_id: String,
        operation_class: String,
        change: ChangeSet,
        expected_heads: Vec<ResourceHeadExpectation>,
    },
    SystemStatus,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct OperationLimits {
    pub incoming_frame_bytes: usize,
    pub response_bytes: usize,
    pub payload_output_bytes: usize,
    pub coordinate_batch: usize,
    pub relation_rows: usize,
    pub mutation_payload_bytes: usize,
    pub mutation_items: usize,
    pub generation_entries: usize,
    pub generation_source_bytes: u64,
    pub active_operations: u8,
    pub pending_requests: u8,
    pub persistent_payload_snapshots: u8,
}

impl Default for OperationLimits {
    fn default() -> Self {
        Self {
            incoming_frame_bytes: MAX_FRAME_BYTES,
            response_bytes: MAX_RESPONSE_BYTES,
            payload_output_bytes: MAX_PAYLOAD_OUTPUT_BYTES,
            coordinate_batch: MAX_COORDINATES,
            relation_rows: MAX_RELATIONS,
            mutation_payload_bytes: MAX_MUTATION_BYTES,
            mutation_items: MAX_MUTATION_ITEMS,
            generation_entries: MAX_GENERATION_ENTRIES,
            generation_source_bytes: MAX_GENERATION_SOURCE_BYTES,
            active_operations: 1,
            pending_requests: 0,
            persistent_payload_snapshots: 0,
        }
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct GenerationAdmission {
    pub mapped_occurrences: usize,
    pub distinct_source_revisions: usize,
    pub admitted_source_bytes: u64,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct CoordinateResult {
    pub ordinal: u32,
    pub occurrence_id: String,
    pub occurrence_kind: String,
    pub source: RevisionRef,
    pub interval: ByteInterval,
    pub value: i64,
    pub source_bytes: Vec<u8>,
    pub historical_read: bool,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum NativeResponse {
    Resource(Option<Resource>),
    Revision(RevisionMetadata),
    Payload {
        revision: RevisionMetadata,
        integrity: &'static str,
        ranges: Vec<Vec<u8>>,
    },
    Relations {
        direction: &'static str,
        records: Vec<Relation>,
        has_more: bool,
    },
    Generation {
        validity: GenerationValidity,
        admission: Option<GenerationAdmission>,
    },
    Coordinates {
        validity: GenerationValidity,
        records: Vec<CoordinateResult>,
    },
    Mutation(CommitReceipt),
    Status {
        policy: &'static str,
        sqlite_settings: crate::DatabaseSettings,
        sqlite_memory: SqliteMemoryCounters,
        persistent_footprint: crate::PersistentFootprint,
        limits: OperationLimits,
        model_runtime: &'static str,
        active_operations: u8,
        queued_requests: u8,
    },
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct NativeError {
    pub code: &'static str,
    pub message: String,
}

impl std::fmt::Display for NativeError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}: {}", self.code, self.message)
    }
}

impl std::error::Error for NativeError {}

impl From<DatabaseError> for NativeError {
    fn from(value: DatabaseError) -> Self {
        let code = match value {
            DatabaseError::ResourceNotFound(_) | DatabaseError::RevisionNotFound { .. } => {
                "NOT_FOUND"
            }
            DatabaseError::GenerationUnavailable { .. } => "UNAVAILABLE",
            DatabaseError::GenerationNotCurrent(_) => "STALE",
            DatabaseError::GenerationInvalid(_) | DatabaseError::PayloadDigestCollision => {
                "INVALID"
            }
            DatabaseError::IdempotencyConflict(_) => "IDEMPOTENCY_CONFLICT",
            DatabaseError::StaleRevision { .. } | DatabaseError::StaleReadSet { .. } => "STALE",
            DatabaseError::RangeOutOfBounds | DatabaseError::InvalidUtf8Boundary => "BAD_RANGE",
            DatabaseError::InvalidInput(_) => "INVALID_ARGUMENT",
            _ => "DATABASE_ERROR",
        };
        Self {
            code,
            message: value.to_string(),
        }
    }
}

pub fn dispatch_native(
    db: &mut Database,
    policy: AuthorizationPolicy,
    write_scope: &WriteScope,
    operation: NativeOperation,
) -> Result<NativeResponse, NativeError> {
    match operation {
        NativeOperation::ResourceGet { resource_id } => {
            Ok(NativeResponse::Resource(db.get_resource(&resource_id)?))
        }
        NativeOperation::RevisionGet { reference } => Ok(NativeResponse::Revision(
            db.get_revision_metadata(&reference)?,
        )),
        NativeOperation::PayloadRead {
            reference,
            mode,
            ranges,
        } => read_payload(db, reference, mode, ranges),
        NativeOperation::RelationTrace {
            reference,
            direction,
            limit,
        } => {
            let (records, has_more) = db.relations_bounded(&reference, direction, limit)?;
            Ok(NativeResponse::Relations {
                direction: match direction {
                    RelationDirection::Outgoing => "outgoing",
                    RelationDirection::Incoming => "incoming",
                },
                records,
                has_more,
            })
        }
        NativeOperation::GenerationInspect { generation } => {
            let admission = preflight_generation(db, &generation)?;
            let validity = inspect_generation(db, &generation)?;
            Ok(NativeResponse::Generation {
                validity,
                admission: Some(admission),
            })
        }
        NativeOperation::CoordinateResolve {
            generation,
            ordinals,
            mode,
        } => resolve_bounded(db, generation, ordinals, mode),
        NativeOperation::ChangeSetApply {
            scope_id,
            operation_class,
            change,
            expected_heads,
        } => apply_authorized(
            db,
            policy,
            write_scope,
            &scope_id,
            &operation_class,
            &change,
            &expected_heads,
        ),
        NativeOperation::SystemStatus => Ok(NativeResponse::Status {
            policy: match policy {
                AuthorizationPolicy::ReadOnly => "read_only",
                AuthorizationPolicy::Writer => "writer",
            },
            sqlite_settings: db.effective_settings()?,
            sqlite_memory: db.sqlite_memory_counters(),
            persistent_footprint: db.persistent_footprint(),
            limits: OperationLimits::default(),
            model_runtime: "absent",
            active_operations: 1,
            queued_requests: 0,
        }),
    }
}

fn read_payload(
    db: &mut Database,
    reference: RevisionRef,
    mode: PayloadReadMode,
    ranges: Vec<RequestedRange>,
) -> Result<NativeResponse, NativeError> {
    if ranges.is_empty() || ranges.len() > MAX_RANGES {
        return Err(error(
            "LIMIT_EXCEEDED",
            "payload range count must be in 1..=64",
        ));
    }
    let total = ranges.iter().try_fold(0_usize, |sum, range| {
        sum.checked_add(range.length)
            .ok_or_else(|| error("LIMIT_EXCEEDED", "payload output length overflow"))
    })?;
    if total > MAX_PAYLOAD_OUTPUT_BYTES {
        return Err(error("LIMIT_EXCEEDED", "payload output exceeds 128 KiB"));
    }
    let metadata = db.get_revision_metadata(&reference)?;
    let normalized: Vec<PayloadRange> = ranges
        .iter()
        .map(|range| PayloadRange {
            offset: range.offset,
            length: range.length,
        })
        .collect();
    let (integrity, bytes) = match mode {
        PayloadReadMode::OrdinaryRange => {
            let mut output = Vec::with_capacity(ranges.len());
            for range in &normalized {
                let bytes = if metadata.format_id == "text/utf-8" {
                    db.read_text_range(&reference, *range)?.into_bytes()
                } else {
                    db.read_payload_range(&reference, *range)?
                };
                output.push(bytes);
            }
            ("stored_digest_not_rechecked_on_read", output)
        }
        PayloadReadMode::VerifiedBlobBatch => {
            require_small_full_validation(&metadata)?;
            (
                "full_blob_sha256_checked_in_read_transaction",
                db.read_verified_blob_ranges(&reference, &normalized)?,
            )
        }
        PayloadReadMode::VerifiedOwnedSnapshot => {
            require_small_full_validation(&metadata)?;
            let snapshot = OwnedPayloadSnapshot::open(db, &reference)?;
            let mut output = Vec::with_capacity(ranges.len());
            for range in &normalized {
                let bytes = if metadata.format_id == "text/utf-8" {
                    snapshot.read_text_range(*range)?
                } else {
                    snapshot.read_range(*range)?
                };
                output.push(bytes);
            }
            (
                "full_revision_sha256_checked_in_temporary_owned_snapshot",
                output,
            )
        }
    };
    Ok(NativeResponse::Payload {
        revision: metadata,
        integrity,
        ranges: bytes,
    })
}

fn require_small_full_validation(metadata: &RevisionMetadata) -> Result<(), NativeError> {
    if metadata.payload_length > MAX_SOURCE_PAYLOAD_BYTES {
        return Err(error(
            "LIMIT_EXCEEDED",
            "full-payload verification is limited to 16 MiB per revision",
        ));
    }
    Ok(())
}

fn preflight_generation(
    db: &Database,
    generation: &RevisionRef,
) -> Result<GenerationAdmission, NativeError> {
    let passport_meta = db.get_revision_metadata(generation)?;
    if passport_meta.format_id != "application/vnd.memory-ascent.coordinate-passport.v1+json" {
        return Err(error(
            "INVALID_GENERATION",
            "revision is not a coordinate passport",
        ));
    }
    if passport_meta.payload_length > MAX_PASSPORT_BYTES {
        return Err(error("LIMIT_EXCEEDED", "generation passport exceeds 4 MiB"));
    }
    let passport_bytes = read_verified_metadata_payload(db, &passport_meta)?;
    let passport: RepresentationPassport = serde_json::from_slice(&passport_bytes)
        .map_err(|e| error("INVALID_GENERATION", format!("malformed passport: {e}")))?;
    if passport.entries.len() > MAX_GENERATION_ENTRIES
        || passport.input_members.len() > MAX_GENERATION_ENTRIES
        || serde_json::to_vec(&passport).ok().as_deref() != Some(passport_bytes.as_slice())
    {
        return Err(error(
            "LIMIT_EXCEEDED",
            "generation must be canonical and contain at most 256 entries and source revisions",
        ));
    }
    let population_meta = db.get_revision_metadata(&passport.population)?;
    if population_meta.payload_length > MAX_POPULATION_BYTES {
        return Err(error("LIMIT_EXCEEDED", "population snapshot exceeds 4 MiB"));
    }
    let population_bytes = read_verified_metadata_payload(db, &population_meta)?;
    let population = validate_population(&population_bytes)?;
    if population.members.len() > MAX_GENERATION_ENTRIES
        || population.members != passport.input_members
    {
        return Err(error(
            "LIMIT_EXCEEDED",
            "generation population must match the passport and contain at most 256 members",
        ));
    }
    let values_meta = db.get_revision_metadata(&passport.representation)?;
    if values_meta.payload_length > MAX_REPRESENTATION_BYTES {
        return Err(error(
            "LIMIT_EXCEEDED",
            "representation payload exceeds 1 MiB",
        ));
    }
    let mut seen = HashSet::with_capacity(population.members.len());
    let mut admitted_bytes = 0_u64;
    for member in &population.members {
        if !seen.insert(member) {
            return Err(error(
                "INVALID_GENERATION",
                "population repeats a source revision",
            ));
        }
        let metadata = db.get_revision_metadata(member)?;
        if metadata.payload_length > MAX_SOURCE_PAYLOAD_BYTES {
            return Err(error(
                "LIMIT_EXCEEDED",
                "source revision exceeds the 16 MiB full-validation limit",
            ));
        }
        admitted_bytes = admitted_bytes
            .checked_add(metadata.payload_length)
            .ok_or_else(|| error("LIMIT_EXCEEDED", "source-byte total overflow"))?;
        if admitted_bytes > MAX_GENERATION_SOURCE_BYTES {
            return Err(error(
                "LIMIT_EXCEEDED",
                "generation source revisions exceed the 16 MiB validation budget",
            ));
        }
    }
    Ok(GenerationAdmission {
        mapped_occurrences: passport.entries.len(),
        distinct_source_revisions: seen.len(),
        admitted_source_bytes: admitted_bytes,
    })
}

fn read_verified_metadata_payload(
    db: &Database,
    metadata: &RevisionMetadata,
) -> Result<Vec<u8>, NativeError> {
    let length = usize::try_from(metadata.payload_length).map_err(|_| {
        error(
            "LIMIT_EXCEEDED",
            "payload length does not fit this platform",
        )
    })?;
    let bytes = db.read_payload_range(&metadata.reference, PayloadRange { offset: 0, length })?;
    if bytes.len() != length || Sha256::digest(&bytes).as_slice() != metadata.payload_digest {
        return Err(error(
            "INVALID_GENERATION",
            "metadata payload digest mismatch",
        ));
    }
    Ok(bytes)
}

fn resolve_bounded(
    db: &mut Database,
    generation: RevisionRef,
    ordinals: Vec<u32>,
    mode: ResolutionMode,
) -> Result<NativeResponse, NativeError> {
    if ordinals.is_empty() || ordinals.len() > MAX_COORDINATES {
        return Err(error(
            "LIMIT_EXCEEDED",
            "coordinate batch must contain 1..=64 ordinals",
        ));
    }
    let admission = preflight_generation(db, &generation)?;
    let _ = admission;
    let metadata = db.get_revision_metadata(&generation)?;
    let passport_bytes = read_verified_metadata_payload(db, &metadata)?;
    let passport: RepresentationPassport = serde_json::from_slice(&passport_bytes)
        .map_err(|e| error("INVALID_GENERATION", format!("malformed passport: {e}")))?;
    let mut returned = 0_usize;
    for ordinal in &ordinals {
        let mapping = passport
            .entries
            .iter()
            .find(|entry| entry.ordinal.0 == *ordinal)
            .ok_or_else(|| {
                error(
                    "COORDINATE_NOT_FOUND",
                    format!("ordinal {ordinal} is absent"),
                )
            })?;
        returned = returned
            .checked_add(mapping.interval.len()?)
            .ok_or_else(|| error("LIMIT_EXCEEDED", "coordinate response length overflow"))?;
        if returned > MAX_PAYLOAD_OUTPUT_BYTES {
            return Err(error(
                "LIMIT_EXCEEDED",
                "coordinate source bytes exceed 128 KiB",
            ));
        }
    }
    let coordinates: Vec<_> = ordinals
        .iter()
        .map(|ordinal| Coordinate {
            generation: generation.clone(),
            ordinal: crate::GenerationOrdinal(*ordinal),
        })
        .collect();
    let read_mode = match mode {
        ResolutionMode::CurrentOnly => ReadMode::RequireCurrent,
        ResolutionMode::HistoricalExplicit => ReadMode::AllowHistorical,
    };
    let resolved = resolve_coordinates(db, &coordinates, read_mode)?;
    let validity = resolved
        .first()
        .map(|row| row.validity.clone())
        .ok_or_else(|| error("INVALID_GENERATION", "coordinate resolver returned no rows"))?;
    let records = resolved
        .into_iter()
        .map(|row| CoordinateResult {
            ordinal: row.ordinal.0,
            occurrence_id: row.occurrence.0,
            occurrence_kind: row.occurrence_kind,
            source: row.source,
            interval: row.interval,
            value: row.value,
            source_bytes: row.bytes,
            historical_read: row.historical_read,
        })
        .collect();
    Ok(NativeResponse::Coordinates { validity, records })
}

fn apply_authorized(
    db: &mut Database,
    policy: AuthorizationPolicy,
    configured_scope: &WriteScope,
    request_scope: &str,
    operation_class: &str,
    change: &ChangeSet,
    expected_heads: &[ResourceHeadExpectation],
) -> Result<NativeResponse, NativeError> {
    if policy != AuthorizationPolicy::Writer {
        return Err(error("ACCESS_DENIED", "launch policy is read-only"));
    }
    if request_scope != configured_scope.scope_id || operation_class != "resource_revision_publish"
    {
        return Err(error(
            "ACCESS_DENIED",
            "mutation scope or operation class is not authorized",
        ));
    }
    if change.resources.is_empty()
        || change.resources.len() > MAX_MUTATION_ITEMS
        || change.relations.len() > MAX_MUTATION_ITEMS * 2
    {
        return Err(error(
            "LIMIT_EXCEEDED",
            "mutation item count exceeds the admitted bound",
        ));
    }
    let payload_bytes = change.resources.iter().try_fold(0_usize, |sum, item| {
        sum.checked_add(item.revision.payload.len())
            .ok_or_else(|| error("LIMIT_EXCEEDED", "mutation payload length overflow"))
    })?;
    if payload_bytes > MAX_MUTATION_BYTES {
        return Err(error(
            "LIMIT_EXCEEDED",
            "aggregate decoded mutation payload exceeds 256 KiB",
        ));
    }
    let expected: std::collections::HashMap<_, _> = expected_heads
        .iter()
        .map(|head| {
            (
                head.resource_id.as_str(),
                head.current_revision_id.as_deref(),
            )
        })
        .collect();
    if expected.len() != expected_heads.len() {
        return Err(error(
            "INVALID_ARGUMENT",
            "expected-head set repeats a resource",
        ));
    }
    for mutation in &change.resources {
        require_scope(configured_scope, &mutation.resource_id)?;
        let expected_revision = mutation
            .expected_current
            .as_ref()
            .map(|r| r.revision_id.as_str());
        if expected.get(mutation.resource_id.as_str()).copied() != Some(expected_revision) {
            return Err(error(
                "INVALID_ARGUMENT",
                "every mutation requires a matching explicit creation/revision condition",
            ));
        }
    }
    for head in expected_heads {
        require_scope(configured_scope, &head.resource_id)?;
    }
    for relation in &change.relations {
        require_scope(configured_scope, &relation.from.resource_id)?;
        require_scope(configured_scope, &relation.to.resource_id)?;
        if !expected.contains_key(relation.from.resource_id.as_str())
            || !expected.contains_key(relation.to.resource_id.as_str())
        {
            return Err(error(
                "INVALID_ARGUMENT",
                "relation endpoints require explicit expected-head conditions",
            ));
        }
    }
    let receipt = db.apply_change_with_read_set(change, expected_heads)?;
    Ok(NativeResponse::Mutation(receipt))
}

fn require_scope(scope: &WriteScope, resource_id: &str) -> Result<(), NativeError> {
    if scope.resource_prefix.is_empty() || !resource_id.starts_with(&scope.resource_prefix) {
        return Err(error(
            "ACCESS_DENIED",
            "resource is outside the launch-bound write scope",
        ));
    }
    Ok(())
}

pub fn response_to_json(response: &NativeResponse) -> serde_json::Value {
    match response {
        NativeResponse::Resource(resource) => serde_json::json!({"resource": resource}),
        NativeResponse::Revision(revision) => serde_json::json!({"revision": revision}),
        NativeResponse::Payload {
            revision,
            integrity,
            ranges,
        } => serde_json::json!({
            "revision": revision,
            "integrity": integrity,
            "ranges_hex": ranges.iter().map(|bytes| encode_hex(bytes)).collect::<Vec<_>>(),
        }),
        NativeResponse::Relations {
            direction,
            records,
            has_more,
        } => {
            let rows: Vec<_> = records.iter().map(relation_json).collect();
            serde_json::json!({"direction":direction,"relations":rows,"has_more":has_more})
        }
        NativeResponse::Generation {
            validity,
            admission,
        } => {
            serde_json::json!({"validity":validity,"admission":admission})
        }
        NativeResponse::Coordinates { validity, records } => {
            let rows: Vec<_> = records.iter().map(|row| serde_json::json!({
                "ordinal":row.ordinal,
                "occurrence_id":row.occurrence_id,
                "occurrence_kind":row.occurrence_kind,
                "source":row.source,
                "interval":{"start":row.interval.start.to_string(),"end":row.interval.end.to_string()},
                "value":row.value,
                "source_bytes_hex":encode_hex(&row.source_bytes),
                "historical_read":row.historical_read,
            })).collect();
            serde_json::json!({"validity":validity,"coordinates":rows})
        }
        NativeResponse::Mutation(receipt) => serde_json::json!({"receipt":receipt}),
        NativeResponse::Status {
            policy,
            sqlite_settings,
            sqlite_memory,
            persistent_footprint,
            limits,
            model_runtime,
            active_operations,
            queued_requests,
        } => serde_json::json!({
            "policy":policy,"sqlite_settings":sqlite_settings,"sqlite_memory":sqlite_memory,
            "persistent_footprint":persistent_footprint,"limits":limits,"model_runtime":model_runtime,
            "active_operations":active_operations,"queued_requests":queued_requests,
            "capabilities":["resource_get","revision_get","payload_read","relation_trace","generation_inspect","coordinate_resolve","changeset_apply","system_status"],
        }),
    }
}

fn relation_json(relation: &Relation) -> serde_json::Value {
    let kind = match relation.kind {
        RelationKind::Supersedes => "supersedes",
        RelationKind::DependsOn => "depends_on",
        RelationKind::Supports => "supports",
        RelationKind::Contradicts => "contradicts",
    };
    serde_json::json!({
        "relation_id":relation.relation_id,"kind":kind,
        "from":relation.from,"to":relation.to,"created_commit_id":relation.created_commit_id,
    })
}

pub fn encode_hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(bytes.len().saturating_mul(2));
    for byte in bytes {
        output.push(HEX[(byte >> 4) as usize] as char);
        output.push(HEX[(byte & 0x0f) as usize] as char);
    }
    output
}

pub fn decode_hex(value: &str, max_bytes: usize) -> Result<Vec<u8>, NativeError> {
    if value.len() % 2 != 0 || value.len() / 2 > max_bytes {
        return Err(error(
            "LIMIT_EXCEEDED",
            "hex payload is odd-length or exceeds its byte bound",
        ));
    }
    let mut bytes = Vec::with_capacity(value.len() / 2);
    for pair in value.as_bytes().chunks_exact(2) {
        let high =
            hex_nibble(pair[0]).ok_or_else(|| error("INVALID_ARGUMENT", "invalid hex digit"))?;
        let low =
            hex_nibble(pair[1]).ok_or_else(|| error("INVALID_ARGUMENT", "invalid hex digit"))?;
        bytes.push((high << 4) | low);
    }
    Ok(bytes)
}

fn hex_nibble(value: u8) -> Option<u8> {
    match value {
        b'0'..=b'9' => Some(value - b'0'),
        b'a'..=b'f' => Some(value - b'a' + 10),
        b'A'..=b'F' => Some(value - b'A' + 10),
        _ => None,
    }
}

fn error(code: &'static str, message: impl Into<String>) -> NativeError {
    NativeError {
        code,
        message: message.into(),
    }
}
