use std::collections::{BTreeMap, HashMap, HashSet};

use rusqlite::{OptionalExtension, Transaction, TransactionBehavior, params};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::{
    ChangeSet, Database, DatabaseError, PayloadRange, RelationInput, RelationKind,
    ResourceHeadExpectation, ResourceMutation, Revision, RevisionInput, RevisionRef,
};

const PASSPORT_FORMAT: &str = "application/vnd.memory-ascent.coordinate-passport.v1+json";
const VALUES_FORMAT: &str = "application/vnd.memory-ascent.coordinate-values.v1";
const POPULATION_FORMAT: &str = "application/vnd.memory-ascent.population-snapshot.v1+json";
const MAX_MAPPINGS: usize = 4096;
const MAX_PASSPORT_BYTES: usize = 4 * 1024 * 1024;
const MAX_COORDINATE_BATCH: usize = 256;
const MAX_BATCH_RESULT_BYTES: usize = 16 * 1024 * 1024;
const VALUES_MAGIC: &[u8; 4] = b"MCV1";

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct PopulationSnapshot {
    pub format_version: u16,
    pub collection: RevisionRef,
    pub members: Vec<RevisionRef>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Hash, Serialize, Deserialize)]
pub struct PayloadIdentity(pub [u8; 32]);

#[derive(Clone, Debug, Eq, PartialEq, Hash, Serialize, Deserialize)]
pub struct OccurrenceIdentity(pub String);

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
pub struct GenerationOrdinal(pub u32);

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct ByteInterval {
    pub start: u64,
    pub end: u64,
}

impl ByteInterval {
    pub fn new(start: u64, end: u64) -> Result<Self, DatabaseError> {
        if end < start {
            return Err(DatabaseError::InvalidInput(
                "byte interval end precedes start".into(),
            ));
        }
        Ok(Self { start, end })
    }

    pub fn len(&self) -> Result<usize, DatabaseError> {
        usize::try_from(self.end - self.start).map_err(|_| DatabaseError::RangeOutOfBounds)
    }

    pub fn is_empty(&self) -> bool {
        self.end == self.start
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct OccurrenceMapping {
    pub ordinal: GenerationOrdinal,
    pub occurrence: OccurrenceIdentity,
    pub occurrence_kind: String,
    pub source: RevisionRef,
    pub interval: ByteInterval,
    pub source_payload: PayloadIdentity,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct RepresentationPassport {
    pub format_version: u16,
    pub generation: RevisionRef,
    pub producer_id: String,
    pub configuration: PayloadIdentity,
    pub population: RevisionRef,
    pub population_payload: PayloadIdentity,
    pub input_members: Vec<RevisionRef>,
    pub source_heads: Vec<RevisionRef>,
    pub representation: RevisionRef,
    pub representation_payload: PayloadIdentity,
    pub entries: Vec<OccurrenceMapping>,
    pub supported_operations: Vec<String>,
    pub validity_conditions: Vec<String>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct SyntheticOccurrence {
    pub occurrence: OccurrenceIdentity,
    pub occurrence_kind: String,
    pub source: RevisionRef,
    pub interval: ByteInterval,
    pub value: i64,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct CandidateSpec {
    pub generation: RevisionRef,
    pub expected_generation: Option<RevisionRef>,
    pub representation: RevisionRef,
    pub expected_representation: Option<RevisionRef>,
    pub population: RevisionRef,
    pub producer_id: String,
    pub configuration: PayloadIdentity,
    pub commit_id: String,
    pub idempotency_key: String,
    /// Order here defines generation-local ordinals. Reordering items changes the coordinates,
    /// never the persistent resource or source revision identities.
    pub ordered_occurrences: Vec<SyntheticOccurrence>,
}

#[derive(Clone, Debug)]
pub struct GenerationCandidate {
    generation: RevisionRef,
    change: ChangeSet,
    read_set: Vec<ResourceHeadExpectation>,
    passport: RepresentationPassport,
}

impl GenerationCandidate {
    pub fn generation(&self) -> &RevisionRef {
        &self.generation
    }

    pub fn passport(&self) -> &RepresentationPassport {
        &self.passport
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct RepresentationValue {
    pub ordinal: GenerationOrdinal,
    pub value: i64,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Coordinate {
    pub generation: RevisionRef,
    pub ordinal: GenerationOrdinal,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum ValidityState {
    Current,
    Stale,
    Unavailable,
    Invalid,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ReadMode {
    RequireCurrent,
    AllowHistorical,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct GenerationValidity {
    pub state: ValidityState,
    pub generation: RevisionRef,
    pub stale_reasons: Vec<String>,
    pub detail: Option<String>,
    pub linearization: String,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct ResolvedCoordinate {
    pub validity: GenerationValidity,
    pub ordinal: GenerationOrdinal,
    pub occurrence: OccurrenceIdentity,
    pub occurrence_kind: String,
    pub source: RevisionRef,
    pub interval: ByteInterval,
    pub value: i64,
    pub bytes: Vec<u8>,
    pub historical_read: bool,
}

#[derive(Clone, Debug)]
pub struct OwnedPayloadSnapshot {
    pub revision: RevisionRef,
    pub payload_identity: PayloadIdentity,
    bytes: Box<[u8]>,
}

impl OwnedPayloadSnapshot {
    pub fn open(db: &Database, revision: &RevisionRef) -> Result<Self, DatabaseError> {
        let stored = db.get_revision(revision)?;
        verify_revision(&stored)?;
        Ok(Self {
            revision: revision.clone(),
            payload_identity: PayloadIdentity(stored.payload_digest),
            bytes: stored.payload.into_boxed_slice(),
        })
    }

    pub fn len(&self) -> usize {
        self.bytes.len()
    }

    pub fn is_empty(&self) -> bool {
        self.bytes.is_empty()
    }

    pub fn read_range(&self, range: PayloadRange) -> Result<Vec<u8>, DatabaseError> {
        let start = usize::try_from(range.offset).map_err(|_| DatabaseError::RangeOutOfBounds)?;
        let end = start
            .checked_add(range.length)
            .ok_or(DatabaseError::RangeOutOfBounds)?;
        self.bytes
            .get(start..end)
            .map(<[u8]>::to_vec)
            .ok_or(DatabaseError::RangeOutOfBounds)
    }

    pub fn read_text_range(&self, range: PayloadRange) -> Result<Vec<u8>, DatabaseError> {
        let end = range
            .offset
            .checked_add(range.length as u64)
            .ok_or(DatabaseError::RangeOutOfBounds)?;
        let total = u64::try_from(self.bytes.len()).map_err(|_| DatabaseError::RangeOutOfBounds)?;
        if end > total {
            return Err(DatabaseError::RangeOutOfBounds);
        }
        let start = usize::try_from(range.offset).map_err(|_| DatabaseError::RangeOutOfBounds)?;
        let finish = start
            .checked_add(range.length)
            .ok_or(DatabaseError::RangeOutOfBounds)?;
        let text =
            std::str::from_utf8(&self.bytes).map_err(|_| DatabaseError::InvalidStoredUtf8)?;
        if !text.is_char_boundary(start) || !text.is_char_boundary(finish) {
            return Err(DatabaseError::InvalidUtf8Boundary);
        }
        Ok(self.bytes[start..finish].to_vec())
    }
}

pub fn serialize_population(population: &PopulationSnapshot) -> Result<Vec<u8>, DatabaseError> {
    let mut canonical = population.clone();
    validate_ref(&canonical.collection)?;
    if canonical.format_version != 1 {
        return Err(DatabaseError::InvalidInput(
            "population format version must be 1".into(),
        ));
    }
    canonical.members.sort_by(ref_order);
    validate_unique_refs(&canonical.members, "population membership")?;
    if canonical.members.is_empty() || canonical.members.len() > MAX_MAPPINGS {
        return Err(DatabaseError::InvalidInput(
            "population must contain 1..=4096 exact revision references".into(),
        ));
    }
    serde_json::to_vec(&canonical).map_err(|error| DatabaseError::InvalidInput(error.to_string()))
}

pub fn validate_population(bytes: &[u8]) -> Result<PopulationSnapshot, DatabaseError> {
    let population: PopulationSnapshot = serde_json::from_slice(bytes)
        .map_err(|error| DatabaseError::InvalidInput(format!("malformed population: {error}")))?;
    let canonical = serialize_population(&population)?;
    if canonical != bytes {
        return Err(DatabaseError::InvalidInput(
            "population serialization is not canonical".into(),
        ));
    }
    Ok(population)
}

pub fn serialize_representation_values(
    values: &[RepresentationValue],
) -> Result<Vec<u8>, DatabaseError> {
    if values.len() > MAX_MAPPINGS {
        return Err(DatabaseError::InvalidInput(
            "more than 4096 coordinate values".into(),
        ));
    }
    let mut ordered = values.to_vec();
    ordered.sort_by_key(|item| item.ordinal.0);
    if ordered
        .windows(2)
        .any(|pair| pair[0].ordinal == pair[1].ordinal)
    {
        return Err(DatabaseError::InvalidInput(
            "duplicate generation-local ordinal".into(),
        ));
    }
    let count = u32::try_from(ordered.len()).map_err(|_| DatabaseError::RangeOutOfBounds)?;
    let mut bytes = Vec::with_capacity(10 + ordered.len() * 12);
    bytes.extend_from_slice(VALUES_MAGIC);
    bytes.extend_from_slice(&1_u16.to_le_bytes());
    bytes.extend_from_slice(&count.to_le_bytes());
    for item in ordered {
        bytes.extend_from_slice(&item.ordinal.0.to_le_bytes());
        bytes.extend_from_slice(&item.value.to_le_bytes());
    }
    Ok(bytes)
}

fn decode_representation_values(bytes: &[u8]) -> Result<Vec<RepresentationValue>, String> {
    if bytes.len() < 10 || &bytes[..4] != VALUES_MAGIC {
        return Err("missing MCV1 header or truncated value payload".into());
    }
    let version = u16::from_le_bytes([bytes[4], bytes[5]]);
    if version != 1 {
        return Err(format!("unsupported value payload version {version}"));
    }
    let count = u32::from_le_bytes(bytes[6..10].try_into().expect("fixed header")) as usize;
    if count > MAX_MAPPINGS || bytes.len() != 10 + count.saturating_mul(12) {
        return Err("value payload length does not match its bounded entry count".into());
    }
    let mut values = Vec::with_capacity(count);
    for chunk in bytes[10..].chunks_exact(12) {
        values.push(RepresentationValue {
            ordinal: GenerationOrdinal(u32::from_le_bytes(
                chunk[..4].try_into().expect("fixed ordinal width"),
            )),
            value: i64::from_le_bytes(chunk[4..].try_into().expect("fixed value width")),
        });
    }
    if values
        .windows(2)
        .any(|pair| pair[0].ordinal.0 >= pair[1].ordinal.0)
    {
        return Err("value ordinals must be strictly increasing".into());
    }
    Ok(values)
}

pub fn build_candidate(
    db: &Database,
    spec: CandidateSpec,
) -> Result<GenerationCandidate, DatabaseError> {
    validate_ref(&spec.generation)?;
    validate_ref(&spec.representation)?;
    validate_ref(&spec.population)?;
    if spec.generation.resource_id == spec.representation.resource_id {
        return Err(DatabaseError::InvalidInput(
            "passport and computational payload require distinct resource identities".into(),
        ));
    }
    validate_expected_owner(&spec.generation, spec.expected_generation.as_ref())?;
    validate_expected_owner(&spec.representation, spec.expected_representation.as_ref())?;
    if spec.producer_id.is_empty() || spec.producer_id.len() > 256 {
        return Err(DatabaseError::InvalidInput(
            "invalid producer identity".into(),
        ));
    }
    if spec.ordered_occurrences.is_empty() || spec.ordered_occurrences.len() > MAX_MAPPINGS {
        return Err(DatabaseError::InvalidInput(
            "generation must contain 1..=4096 mapped occurrences".into(),
        ));
    }

    let population_revision = db.get_revision(&spec.population)?;
    verify_revision(&population_revision)?;
    if population_revision.format_id != POPULATION_FORMAT {
        return Err(DatabaseError::InvalidInput(
            "input revision is not a BC1-02 population snapshot".into(),
        ));
    }
    let population = validate_population(&population_revision.payload)?;
    if population.collection != spec.population {
        return Err(DatabaseError::InvalidInput(
            "population payload identity differs from its pinned revision".into(),
        ));
    }
    if db
        .get_resource(&spec.population.resource_id)?
        .is_none_or(|resource| resource.current_revision_id != spec.population.revision_id)
    {
        return Err(DatabaseError::StaleRevision {
            resource_id: spec.population.resource_id.clone(),
            expected: Some(spec.population.revision_id.clone()),
            actual: db
                .get_resource(&spec.population.resource_id)?
                .map(|resource| resource.current_revision_id),
        });
    }
    let members: HashSet<_> = population.members.iter().cloned().collect();
    let mut occurrence_ids = HashSet::with_capacity(spec.ordered_occurrences.len());
    let mut source_heads = BTreeMap::<String, RevisionRef>::new();
    for member in &population.members {
        if member.resource_id == spec.population.resource_id {
            return Err(DatabaseError::InvalidInput(
                "population cannot be a member of itself".into(),
            ));
        }
        let head = db
            .get_resource(&member.resource_id)?
            .ok_or_else(|| DatabaseError::ResourceNotFound(member.resource_id.clone()))?;
        source_heads
            .entry(member.resource_id.clone())
            .or_insert_with(|| {
                RevisionRef::new(member.resource_id.clone(), head.current_revision_id)
            });
    }

    let mut source_indexes = HashMap::<RevisionRef, Vec<usize>>::new();
    for (index, item) in spec.ordered_occurrences.iter().enumerate() {
        validate_ref(&item.source)?;
        if !members.contains(&item.source) {
            return Err(DatabaseError::InvalidInput(format!(
                "occurrence source is outside the pinned population: {}/{}",
                item.source.resource_id, item.source.revision_id
            )));
        }
        source_indexes
            .entry(item.source.clone())
            .or_default()
            .push(index);
    }
    let mut source_digests = vec![None; spec.ordered_occurrences.len()];
    for (source, indexes) in source_indexes {
        let revision = db.get_revision(&source)?;
        verify_revision(&revision)?;
        for index in indexes {
            validate_interval(&revision, &spec.ordered_occurrences[index].interval)?;
            source_digests[index] = Some(PayloadIdentity(revision.payload_digest));
        }
    }

    let mut mappings = Vec::with_capacity(spec.ordered_occurrences.len());
    let mut values = Vec::with_capacity(spec.ordered_occurrences.len());

    for (index, item) in spec.ordered_occurrences.iter().enumerate() {
        if item.occurrence.0.is_empty()
            || item.occurrence.0.len() > 256
            || !occurrence_ids.insert(item.occurrence.clone())
            || item.occurrence_kind.is_empty()
            || item.occurrence_kind.len() > 128
        {
            return Err(DatabaseError::InvalidInput(
                "occurrence identity/type is empty, oversized, or duplicated".into(),
            ));
        }
        mappings.push(OccurrenceMapping {
            ordinal: GenerationOrdinal(index as u32),
            occurrence: item.occurrence.clone(),
            occurrence_kind: item.occurrence_kind.clone(),
            source: item.source.clone(),
            interval: item.interval.clone(),
            source_payload: source_digests[index].ok_or_else(|| {
                DatabaseError::InvalidInput("source payload was not verified".into())
            })?,
        });
        values.push(RepresentationValue {
            ordinal: GenerationOrdinal(index as u32),
            value: item.value,
        });
    }

    let representation_bytes = serialize_representation_values(&values)?;
    let representation_digest = PayloadIdentity(Sha256::digest(&representation_bytes).into());
    let source_heads: Vec<_> = source_heads.into_values().collect();
    let mut read_set = Vec::with_capacity(source_heads.len() + 1);
    read_set.push(ResourceHeadExpectation::new(
        &spec.population.resource_id,
        Some(spec.population.revision_id.clone()),
    ));
    read_set.extend(source_heads.iter().map(|head| {
        ResourceHeadExpectation::new(&head.resource_id, Some(head.revision_id.clone()))
    }));

    let passport = RepresentationPassport {
        format_version: 1,
        generation: spec.generation.clone(),
        producer_id: spec.producer_id,
        configuration: spec.configuration,
        population: spec.population.clone(),
        population_payload: PayloadIdentity(population_revision.payload_digest),
        input_members: population.members.clone(),
        source_heads,
        representation: spec.representation.clone(),
        representation_payload: representation_digest,
        entries: mappings,
        supported_operations: vec!["resolve".into(), "resolve_batch".into()],
        validity_conditions: vec![
            "generation_head_matches".into(),
            "population_head_matches".into(),
            "source_heads_match".into(),
            "payload_digests_match".into(),
            "membership_and_relations_match".into(),
        ],
    };
    let passport_bytes = serde_json::to_vec(&passport)
        .map_err(|error| DatabaseError::InvalidInput(error.to_string()))?;
    if passport_bytes.len() > MAX_PASSPORT_BYTES {
        return Err(DatabaseError::InvalidInput("passport exceeds 4 MiB".into()));
    }
    let passport_digest = PayloadIdentity(Sha256::digest(&passport_bytes).into());

    let resources = vec![
        ResourceMutation {
            resource_id: spec.generation.resource_id.clone(),
            expected_current: spec.expected_generation,
            revision: RevisionInput {
                revision_id: spec.generation.revision_id.clone(),
                format_id: PASSPORT_FORMAT.into(),
                schema_id: "memory-ascent/bc1-02/passport/1".into(),
                payload: passport_bytes,
            },
        },
        ResourceMutation {
            resource_id: spec.representation.resource_id.clone(),
            expected_current: spec.expected_representation,
            revision: RevisionInput {
                revision_id: spec.representation.revision_id.clone(),
                format_id: VALUES_FORMAT.into(),
                schema_id: "memory-ascent/bc1-02/values/1".into(),
                payload: representation_bytes,
            },
        },
    ];
    let mut relations = Vec::with_capacity(population.members.len() + 2);
    relations.push(RelationInput {
        relation_id: relation_id(&spec.generation, "population"),
        kind: RelationKind::DependsOn,
        from: spec.generation.clone(),
        to: spec.population.clone(),
    });
    relations.push(RelationInput {
        relation_id: relation_id(&spec.generation, "representation"),
        kind: RelationKind::DependsOn,
        from: spec.generation.clone(),
        to: spec.representation.clone(),
    });
    for (index, member) in population.members.iter().enumerate() {
        relations.push(RelationInput {
            relation_id: format!("cf:{}:input:{index:04}", spec.generation.revision_id),
            kind: RelationKind::DependsOn,
            from: spec.generation.clone(),
            to: member.clone(),
        });
    }
    let candidate = GenerationCandidate {
        generation: spec.generation,
        change: ChangeSet {
            commit_id: spec.commit_id,
            idempotency_key: spec.idempotency_key,
            resources,
            relations,
        },
        read_set,
        passport,
    };
    validate_candidate(&candidate, passport_digest)?;
    Ok(candidate)
}

pub fn publish_candidate(
    db: &mut Database,
    candidate: &GenerationCandidate,
) -> Result<crate::CommitReceipt, DatabaseError> {
    let manifest = candidate
        .change
        .resources
        .iter()
        .find(|mutation| mutation.resource_id == candidate.generation.resource_id)
        .ok_or_else(|| DatabaseError::InvalidInput("candidate lacks passport revision".into()))?;
    let digest = PayloadIdentity(Sha256::digest(&manifest.revision.payload).into());
    validate_candidate(candidate, digest)?;
    db.apply_change_with_read_set(&candidate.change, &candidate.read_set)
}

#[cfg(feature = "test-fault-injection")]
pub fn publish_candidate_crash_before_commit(
    db: &mut Database,
    candidate: &GenerationCandidate,
) -> Result<crate::CommitReceipt, DatabaseError> {
    let manifest = candidate
        .change
        .resources
        .iter()
        .find(|mutation| mutation.resource_id == candidate.generation.resource_id)
        .ok_or_else(|| DatabaseError::InvalidInput("candidate lacks passport revision".into()))?;
    let digest = PayloadIdentity(Sha256::digest(&manifest.revision.payload).into());
    validate_candidate(candidate, digest)?;
    db.apply_change_with_read_set_crash_before_commit(&candidate.change, &candidate.read_set)
}

fn validate_candidate(
    candidate: &GenerationCandidate,
    passport_digest: PayloadIdentity,
) -> Result<(), DatabaseError> {
    let manifest = candidate
        .change
        .resources
        .iter()
        .find(|mutation| mutation.resource_id == candidate.generation.resource_id)
        .ok_or_else(|| DatabaseError::InvalidInput("candidate lacks passport resource".into()))?;
    let representation = candidate
        .change
        .resources
        .iter()
        .find(|mutation| mutation.resource_id == candidate.passport.representation.resource_id)
        .ok_or_else(|| {
            DatabaseError::InvalidInput("candidate lacks representation resource".into())
        })?;
    if manifest.revision.revision_id != candidate.generation.revision_id
        || representation.revision.revision_id != candidate.passport.representation.revision_id
        || candidate.passport.generation != candidate.generation
        || candidate.passport.representation_payload
            != PayloadIdentity(Sha256::digest(&representation.revision.payload).into())
        || candidate.passport.format_version != 1
        || manifest.revision.format_id != PASSPORT_FORMAT
        || representation.revision.format_id != VALUES_FORMAT
    {
        return Err(DatabaseError::GenerationInvalid(
            "candidate revision identities or payload digests disagree".into(),
        ));
    }
    let decoded: RepresentationPassport = serde_json::from_slice(&manifest.revision.payload)
        .map_err(|error| DatabaseError::GenerationInvalid(error.to_string()))?;
    if decoded != candidate.passport
        || serde_json::to_vec(&decoded)
            .map_err(|error| DatabaseError::GenerationInvalid(error.to_string()))?
            != manifest.revision.payload
        || passport_digest != PayloadIdentity(Sha256::digest(&manifest.revision.payload).into())
    {
        return Err(DatabaseError::GenerationInvalid(
            "passport is not canonical or differs from its candidate identity".into(),
        ));
    }
    let values = decode_representation_values(&representation.revision.payload)
        .map_err(DatabaseError::GenerationInvalid)?;
    let ordinals: HashSet<_> = candidate
        .passport
        .entries
        .iter()
        .map(|entry| entry.ordinal)
        .collect();
    if ordinals.len() != candidate.passport.entries.len()
        || values.len() != candidate.passport.entries.len()
        || values
            .iter()
            .any(|value| !ordinals.contains(&value.ordinal))
    {
        return Err(DatabaseError::GenerationInvalid(
            "candidate ordinal assignments are incomplete or duplicated".into(),
        ));
    }
    Ok(())
}

#[derive(Clone, Debug)]
struct LoadedGeneration {
    validity: GenerationValidity,
    passport: Option<RepresentationPassport>,
    selected: Vec<(OccurrenceMapping, i64, Vec<u8>)>,
}

pub fn inspect_generation(
    db: &mut Database,
    generation: &RevisionRef,
) -> Result<GenerationValidity, DatabaseError> {
    Ok(load_generation(db, generation, &[])?.validity)
}

pub fn resolve_coordinate(
    db: &mut Database,
    coordinate: &Coordinate,
    mode: ReadMode,
) -> Result<ResolvedCoordinate, DatabaseError> {
    resolve_coordinates(db, std::slice::from_ref(coordinate), mode)?
        .pop()
        .ok_or_else(|| DatabaseError::CoordinateNotFound(coordinate.ordinal.0))
}

pub fn resolve_coordinates(
    db: &mut Database,
    coordinates: &[Coordinate],
    mode: ReadMode,
) -> Result<Vec<ResolvedCoordinate>, DatabaseError> {
    let Some(first) = coordinates.first() else {
        return Ok(Vec::new());
    };
    if coordinates.len() > MAX_COORDINATE_BATCH {
        return Err(DatabaseError::InvalidInput(
            "coordinate batch exceeds 256 requests".into(),
        ));
    }
    let generation = &first.generation;
    if coordinates
        .iter()
        .any(|coordinate| coordinate.generation != *generation)
    {
        return Err(DatabaseError::GenerationMismatch);
    }
    let loaded = load_generation(db, generation, coordinates)?;
    let validity = loaded.validity;
    match validity.state {
        ValidityState::Current => {}
        ValidityState::Stale if mode == ReadMode::AllowHistorical => {}
        ValidityState::Stale => {
            return Err(DatabaseError::GenerationNotCurrent(
                validity.stale_reasons.join("; "),
            ));
        }
        ValidityState::Unavailable => {
            return Err(DatabaseError::GenerationUnavailable {
                resource_id: generation.resource_id.clone(),
                revision_id: generation.revision_id.clone(),
            });
        }
        ValidityState::Invalid => {
            return Err(DatabaseError::GenerationInvalid(
                validity
                    .detail
                    .unwrap_or_else(|| "validation failed".into()),
            ));
        }
    }
    let _passport = loaded.passport.ok_or_else(|| {
        DatabaseError::GenerationInvalid("valid generation has no decoded passport".into())
    })?;
    let selected: BTreeMap<u32, (OccurrenceMapping, i64, Vec<u8>)> = loaded
        .selected
        .into_iter()
        .map(|item| (item.0.ordinal.0, item))
        .collect();
    let total_bytes = coordinates.iter().try_fold(0_usize, |total, coordinate| {
        let (mapping, _, _) = selected
            .get(&coordinate.ordinal.0)
            .ok_or(DatabaseError::CoordinateNotFound(coordinate.ordinal.0))?;
        total
            .checked_add(mapping.interval.len()?)
            .ok_or(DatabaseError::RangeOutOfBounds)
    })?;
    if total_bytes > MAX_BATCH_RESULT_BYTES {
        return Err(DatabaseError::InvalidInput(
            "coordinate batch exceeds 16 MiB of returned source bytes".into(),
        ));
    }
    coordinates
        .iter()
        .map(|coordinate| {
            let (mapping, value, bytes) = selected
                .get(&coordinate.ordinal.0)
                .ok_or(DatabaseError::CoordinateNotFound(coordinate.ordinal.0))?;
            Ok(ResolvedCoordinate {
                historical_read: validity.state == ValidityState::Stale,
                validity: validity.clone(),
                ordinal: coordinate.ordinal,
                occurrence: mapping.occurrence.clone(),
                occurrence_kind: mapping.occurrence_kind.clone(),
                source: mapping.source.clone(),
                interval: mapping.interval.clone(),
                value: *value,
                bytes: bytes.clone(),
            })
        })
        .collect()
}

fn load_generation(
    db: &mut Database,
    generation: &RevisionRef,
    wanted: &[Coordinate],
) -> Result<LoadedGeneration, DatabaseError> {
    if wanted
        .iter()
        .any(|coordinate| coordinate.generation != *generation)
    {
        return Err(DatabaseError::GenerationMismatch);
    }
    let wanted_ordinals: HashSet<GenerationOrdinal> =
        wanted.iter().map(|coordinate| coordinate.ordinal).collect();
    let tx = db
        .connection_mut()
        .transaction_with_behavior(TransactionBehavior::Deferred)?;
    let loaded = load_generation_in_snapshot(&tx, generation, &wanted_ordinals)?;
    tx.commit()?;
    Ok(loaded)
}

fn load_generation_in_snapshot(
    tx: &Transaction<'_>,
    generation: &RevisionRef,
    wanted_ordinals: &HashSet<GenerationOrdinal>,
) -> Result<LoadedGeneration, DatabaseError> {
    let Some(generation_revision) = load_revision(tx, generation)? else {
        return Ok(unavailable(generation, "generation revision is missing"));
    };
    if generation_revision.format_id != PASSPORT_FORMAT
        || !revision_bytes_match(&generation_revision)
    {
        return Ok(invalid(
            generation,
            "passport format or payload digest is invalid",
        ));
    }
    let passport: RepresentationPassport =
        match serde_json::from_slice(&generation_revision.payload) {
            Ok(passport) => passport,
            Err(error) => return Ok(invalid(generation, &format!("malformed passport: {error}"))),
        };
    if serde_json::to_vec(&passport).ok().as_deref() != Some(generation_revision.payload.as_slice())
        || passport.format_version != 1
        || passport.generation != *generation
        || passport.entries.len() > MAX_MAPPINGS
    {
        return Ok(invalid(
            generation,
            "passport identity, format, or canonical encoding failed",
        ));
    }
    let Some(population_revision) = load_revision(tx, &passport.population)? else {
        return Ok(unavailable(
            generation,
            "pinned population revision is missing",
        ));
    };
    if population_revision.format_id != POPULATION_FORMAT
        || !revision_bytes_match(&population_revision)
        || PayloadIdentity(population_revision.payload_digest) != passport.population_payload
    {
        return Ok(invalid(
            generation,
            "population payload digest or format is invalid",
        ));
    }
    let population = match validate_population(&population_revision.payload) {
        Ok(population) => population,
        Err(error) => return Ok(invalid(generation, &error.to_string())),
    };
    if population.collection != passport.population || population.members != passport.input_members
    {
        return Ok(invalid(
            generation,
            "passport membership differs from pinned population",
        ));
    }
    let Some(representation_revision) = load_revision(tx, &passport.representation)? else {
        return Ok(unavailable(
            generation,
            "computational representation revision is missing",
        ));
    };
    if representation_revision.format_id != VALUES_FORMAT
        || !revision_bytes_match(&representation_revision)
        || PayloadIdentity(representation_revision.payload_digest)
            != passport.representation_payload
    {
        return Ok(invalid(
            generation,
            "computational payload digest or format is invalid",
        ));
    }
    let values = match decode_representation_values(&representation_revision.payload) {
        Ok(values) => values,
        Err(reason) => return Ok(invalid(generation, &reason)),
    };
    if let Err(reason) = validate_passport_entries(&passport, &population, &values) {
        return Ok(invalid(generation, &reason));
    }
    if !relations_match(tx, &passport)? {
        return Ok(invalid(
            generation,
            "version-bound dependency relations are incomplete",
        ));
    }

    let mut selected = Vec::with_capacity(wanted_ordinals.len());
    let mut checked = HashSet::new();
    for member in &population.members {
        if !checked.insert(member.clone()) {
            return Ok(invalid(
                generation,
                "population repeats an exact revision identity",
            ));
        }
        let Some(source_revision) = load_revision(tx, member)? else {
            return Ok(unavailable(
                generation,
                "an exact source revision is missing",
            ));
        };
        if !revision_bytes_match(&source_revision) {
            return Ok(invalid(
                generation,
                "a pinned source payload digest is invalid",
            ));
        }
        for mapping in passport
            .entries
            .iter()
            .filter(|item| &item.source == member)
        {
            if PayloadIdentity(source_revision.payload_digest) != mapping.source_payload {
                return Ok(invalid(
                    generation,
                    "mapping source digest differs from pinned revision",
                ));
            }
            if let Err(error) = validate_interval(&source_revision, &mapping.interval) {
                return Ok(invalid(generation, &error.to_string()));
            }
            if wanted_ordinals.contains(&mapping.ordinal) {
                let value = values
                    .binary_search_by_key(&mapping.ordinal.0, |item| item.ordinal.0)
                    .ok()
                    .map(|index| values[index].value)
                    .ok_or_else(|| {
                        DatabaseError::GenerationInvalid("value missing for ordinal".into())
                    })?;
                let start = usize::try_from(mapping.interval.start)
                    .map_err(|_| DatabaseError::RangeOutOfBounds)?;
                let end = usize::try_from(mapping.interval.end)
                    .map_err(|_| DatabaseError::RangeOutOfBounds)?;
                selected.push((
                    mapping.clone(),
                    value,
                    source_revision.payload[start..end].to_vec(),
                ));
            }
        }
    }

    let mut stale_reasons = Vec::new();
    if current_head(tx, &generation.resource_id)?.as_deref()
        != Some(generation.revision_id.as_str())
    {
        stale_reasons.push("generation is not the active revision".into());
    }
    if current_head(tx, &passport.population.resource_id)?.as_deref()
        != Some(passport.population.revision_id.as_str())
    {
        stale_reasons.push("population revision changed".into());
    }
    if current_head(tx, &passport.representation.resource_id)?.as_deref()
        != Some(passport.representation.revision_id.as_str())
    {
        stale_reasons.push("representation payload revision changed".into());
    }
    for head in &passport.source_heads {
        if current_head(tx, &head.resource_id)?.as_deref() != Some(head.revision_id.as_str()) {
            stale_reasons.push(format!("source head changed: {}", head.resource_id));
        }
    }
    let state = if stale_reasons.is_empty() {
        ValidityState::Current
    } else {
        ValidityState::Stale
    };
    Ok(LoadedGeneration {
        validity: GenerationValidity {
            state,
            generation: generation.clone(),
            stale_reasons,
            detail: None,
            linearization: "first read in this SQLite DEFERRED transaction snapshot".into(),
        },
        passport: Some(passport),
        selected,
    })
}

fn validate_passport_entries(
    passport: &RepresentationPassport,
    population: &PopulationSnapshot,
    values: &[RepresentationValue],
) -> Result<(), String> {
    if passport.entries.len() != values.len()
        || passport.supported_operations != ["resolve", "resolve_batch"]
        || passport.validity_conditions
            != [
                "generation_head_matches",
                "population_head_matches",
                "source_heads_match",
                "payload_digests_match",
                "membership_and_relations_match",
            ]
    {
        return Err("passport operation, validity, or entry count is invalid".into());
    }
    validate_unique_refs(&passport.input_members, "passport input membership")
        .map_err(|error| error.to_string())?;
    if passport.input_members != population.members {
        return Err("passport does not bind the entire input membership".into());
    }
    let members: HashSet<_> = population.members.iter().collect();
    let mut ordinals = HashSet::with_capacity(passport.entries.len());
    let mut occurrences = HashSet::with_capacity(passport.entries.len());
    for mapping in &passport.entries {
        if !ordinals.insert(mapping.ordinal)
            || !occurrences.insert(&mapping.occurrence)
            || !members.contains(&mapping.source)
            || mapping.interval.end < mapping.interval.start
        {
            return Err("duplicate ordinal/occurrence or unbound source interval".into());
        }
        let value = values
            .binary_search_by_key(&mapping.ordinal.0, |item| item.ordinal.0)
            .ok()
            .map(|index| &values[index])
            .ok_or_else(|| "mapping ordinal has no computational value".to_owned())?;
        if value.ordinal != mapping.ordinal {
            return Err("mapping ordinal does not match value ordinal".into());
        }
    }
    let mut expected_heads = passport.source_heads.clone();
    expected_heads.sort_by(ref_order);
    if expected_heads != passport.source_heads {
        return Err("source head bindings are not in canonical order".into());
    }
    let unique_source_ids: HashSet<_> = passport
        .input_members
        .iter()
        .map(|item| &item.resource_id)
        .collect();
    let head_ids: HashSet<_> = passport
        .source_heads
        .iter()
        .map(|item| &item.resource_id)
        .collect();
    if unique_source_ids != head_ids
        || passport.source_heads.iter().any(|head| {
            passport
                .input_members
                .iter()
                .all(|member| member.resource_id != head.resource_id)
        })
    {
        return Err("source head set does not cover exactly the population resources".into());
    }
    Ok(())
}

fn relations_match(
    tx: &Transaction<'_>,
    passport: &RepresentationPassport,
) -> Result<bool, DatabaseError> {
    let mut required = Vec::with_capacity(passport.input_members.len() + 2);
    required.push(&passport.population);
    required.push(&passport.representation);
    required.extend(passport.input_members.iter());
    for target in required {
        let exists: bool = tx.query_row(
            "SELECT EXISTS(SELECT 1 FROM relation WHERE relation_kind='depends_on'
             AND from_resource_id=?1 AND from_revision_id=?2 AND to_resource_id=?3 AND to_revision_id=?4)",
            params![passport.generation.resource_id, passport.generation.revision_id,
                   target.resource_id, target.revision_id],
            |row| row.get(0),
        )?;
        if !exists {
            return Ok(false);
        }
    }
    Ok(true)
}

fn load_revision(
    tx: &Transaction<'_>,
    reference: &RevisionRef,
) -> Result<Option<Revision>, DatabaseError> {
    tx.query_row(
        "SELECT r.revision_id,r.resource_id,p.digest,p.byte_length,r.format_id,r.schema_id,
                r.created_commit_id,r.created_unix_ms,p.bytes
         FROM revision r JOIN payload p ON p.payload_id=r.payload_id
         WHERE r.resource_id=?1 AND r.revision_id=?2",
        params![reference.resource_id, reference.revision_id],
        |row| {
            let digest: Vec<u8> = row.get(2)?;
            let digest: [u8; 32] = digest.try_into().map_err(|value: Vec<u8>| {
                rusqlite::Error::FromSqlConversionFailure(
                    2,
                    rusqlite::types::Type::Blob,
                    format!("expected 32 digest bytes, got {}", value.len()).into(),
                )
            })?;
            Ok(Revision {
                reference: RevisionRef::new(row.get::<_, String>(1)?, row.get::<_, String>(0)?),
                payload_digest: digest,
                payload_length: row.get::<_, i64>(3)?.max(0) as u64,
                format_id: row.get(4)?,
                schema_id: row.get(5)?,
                created_commit_id: row.get(6)?,
                created_unix_ms: row.get::<_, i64>(7)?.max(0) as u64,
                payload: row.get(8)?,
            })
        },
    )
    .optional()
    .map_err(Into::into)
}

fn revision_bytes_match(revision: &Revision) -> bool {
    revision.payload_length == revision.payload.len() as u64
        && Sha256::digest(&revision.payload).as_slice() == revision.payload_digest
}

fn verify_revision(revision: &Revision) -> Result<(), DatabaseError> {
    if revision_bytes_match(revision) {
        Ok(())
    } else {
        Err(DatabaseError::PayloadDigestCollision)
    }
}

fn validate_interval(revision: &Revision, interval: &ByteInterval) -> Result<(), DatabaseError> {
    if interval.end < interval.start || interval.end > revision.payload.len() as u64 {
        return Err(DatabaseError::RangeOutOfBounds);
    }
    if revision.format_id == "text/utf-8" {
        let text =
            std::str::from_utf8(&revision.payload).map_err(|_| DatabaseError::InvalidStoredUtf8)?;
        let start = usize::try_from(interval.start).map_err(|_| DatabaseError::RangeOutOfBounds)?;
        let end = usize::try_from(interval.end).map_err(|_| DatabaseError::RangeOutOfBounds)?;
        if !text.is_char_boundary(start) || !text.is_char_boundary(end) {
            return Err(DatabaseError::InvalidUtf8Boundary);
        }
    }
    Ok(())
}

fn current_head(tx: &Transaction<'_>, resource_id: &str) -> Result<Option<String>, DatabaseError> {
    tx.query_row(
        "SELECT current_revision_id FROM resource WHERE resource_id=?1",
        [resource_id],
        |row| row.get(0),
    )
    .optional()
    .map_err(Into::into)
}

fn validate_expected_owner(
    requested: &RevisionRef,
    expected: Option<&RevisionRef>,
) -> Result<(), DatabaseError> {
    if expected.is_some_and(|reference| reference.resource_id != requested.resource_id) {
        return Err(DatabaseError::InvalidExpectedRevisionOwner(
            requested.resource_id.clone(),
        ));
    }
    Ok(())
}

fn validate_ref(reference: &RevisionRef) -> Result<(), DatabaseError> {
    if reference.resource_id.is_empty()
        || reference.revision_id.is_empty()
        || reference.resource_id.len() > 512
        || reference.revision_id.len() > 512
        || reference.resource_id.as_bytes().contains(&0)
        || reference.revision_id.as_bytes().contains(&0)
    {
        return Err(DatabaseError::InvalidInput(
            "invalid resource/revision identity".into(),
        ));
    }
    Ok(())
}

fn validate_unique_refs(references: &[RevisionRef], label: &str) -> Result<(), DatabaseError> {
    let mut seen = HashSet::with_capacity(references.len());
    for reference in references {
        validate_ref(reference)?;
        if !seen.insert(reference) {
            return Err(DatabaseError::InvalidInput(format!(
                "duplicate {label} reference"
            )));
        }
    }
    Ok(())
}

fn ref_order(left: &RevisionRef, right: &RevisionRef) -> std::cmp::Ordering {
    left.resource_id
        .cmp(&right.resource_id)
        .then_with(|| left.revision_id.cmp(&right.revision_id))
}

fn relation_id(generation: &RevisionRef, suffix: &str) -> String {
    format!("cf:{}:{suffix}", generation.revision_id)
}

fn unavailable(generation: &RevisionRef, detail: &str) -> LoadedGeneration {
    LoadedGeneration {
        validity: GenerationValidity {
            state: ValidityState::Unavailable,
            generation: generation.clone(),
            stale_reasons: Vec::new(),
            detail: Some(detail.into()),
            linearization: "first read in this SQLite DEFERRED transaction snapshot".into(),
        },
        passport: None,
        selected: Vec::new(),
    }
}

fn invalid(generation: &RevisionRef, detail: &str) -> LoadedGeneration {
    LoadedGeneration {
        validity: GenerationValidity {
            state: ValidityState::Invalid,
            generation: generation.clone(),
            stale_reasons: Vec::new(),
            detail: Some(detail.into()),
            linearization: "first read in this SQLite DEFERRED transaction snapshot".into(),
        },
        passport: None,
        selected: Vec::new(),
    }
}
