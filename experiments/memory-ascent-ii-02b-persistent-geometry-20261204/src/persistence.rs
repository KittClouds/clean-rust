use std::collections::{BTreeMap, BTreeSet};
use std::path::Path;

use memory_ascent_bc1::{
    ChangeSet, CommitReceipt, Database, DatabaseError, PopulationSnapshot, RelationInput,
    RelationKind, ResourceHeadExpectation, ResourceMutation, RevisionInput, RevisionRef,
    serialize_population,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::fixture::{Fixture, SOURCE_COUNT};

const POPULATION_FORMAT: &str = "application/vnd.memory-ascent.population-snapshot.v1+json";
const PASSPORT_FORMAT: &str = "application/vnd.memory-ascent.vector-generation.v1+json";
const EXACT_FORMAT: &str = "application/vnd.phoenix.embedding-page.phxe1";
const QUANTIZED_FORMAT: &str = "application/vnd.phoenix.turboquant.phxq1";

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct VectorEntry {
    pub ordinal: u32,
    pub subject_id: u64,
    pub occurrence_id: String,
    pub occurrence_kind: String,
    pub source: RevisionRef,
    pub start: u64,
    pub end: u64,
    pub source_payload_sha256: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct VectorPassport {
    pub schema: String,
    pub generation: RevisionRef,
    pub population: RevisionRef,
    pub population_payload_sha256: String,
    pub producer_id: String,
    pub configuration_sha256: String,
    pub dimension: usize,
    pub metric: String,
    pub normalized: bool,
    pub query_document_role: String,
    pub supported_byte_order: String,
    pub exact_representation: RevisionRef,
    pub exact_payload_sha256: String,
    pub quantized_representation: RevisionRef,
    pub quantized_payload_sha256: String,
    pub quantized_bits: u8,
    pub entries: Vec<VectorEntry>,
    pub validity_conditions: Vec<String>,
}

#[derive(Clone, Debug)]
pub struct PendingPublication {
    pub generation: RevisionRef,
    pub exact: RevisionRef,
    pub quantized: RevisionRef,
    pub active: RevisionRef,
    pub change: ChangeSet,
    pub read_set: Vec<ResourceHeadExpectation>,
    pub passport_sha256: [u8; 32],
}

#[derive(Clone, Debug)]
pub struct StoredFixture {
    pub database_path: std::path::PathBuf,
    pub population: RevisionRef,
    pub exact: RevisionRef,
    pub quantized: [RevisionRef; 2],
    pub generations: [RevisionRef; 2],
    pub active_resource: String,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum GenerationState {
    Current,
    Stale,
    Unavailable,
    Invalid,
}

#[derive(Clone, Debug, Serialize)]
pub struct GenerationInspection {
    pub state: GenerationState,
    pub generation: RevisionRef,
    pub entry_count: usize,
    pub stale_reasons: Vec<String>,
    pub detail: Option<String>,
}

impl GenerationInspection {
    pub fn readable(&self, allow_historical: bool) -> bool {
        self.state == GenerationState::Current
            || (allow_historical && self.state == GenerationState::Stale)
    }
}

pub fn initialize(
    path: impl AsRef<Path>,
    fixture: &Fixture,
) -> Result<StoredFixture, Box<dyn std::error::Error>> {
    let database_path = path.as_ref().to_path_buf();
    if database_path.exists() {
        return Err(format!(
            "refusing to reuse database path {}",
            database_path.display()
        )
        .into());
    }
    let mut db = Database::open(&database_path)?;
    let population = fixture.collection.clone();
    let members: Vec<_> = fixture
        .sources
        .iter()
        .map(|source| source.reference.clone())
        .collect();
    let population_payload = serialize_population(&PopulationSnapshot {
        format_version: 1,
        collection: population.clone(),
        members: members.clone(),
    })?;
    let mut resources = Vec::with_capacity(SOURCE_COUNT + 1);
    for source in &fixture.sources {
        resources.push(ResourceMutation {
            resource_id: source.reference.resource_id.clone(),
            expected_current: None,
            revision: RevisionInput {
                revision_id: source.reference.revision_id.clone(),
                format_id: "text/utf-8".into(),
                schema_id: "memory-ascent/synthetic-source/v1".into(),
                payload: source.bytes.clone(),
            },
        });
    }
    resources.push(ResourceMutation {
        resource_id: population.resource_id.clone(),
        expected_current: None,
        revision: RevisionInput {
            revision_id: population.revision_id.clone(),
            format_id: POPULATION_FORMAT.into(),
            schema_id: "memory-ascent/population/v1".into(),
            payload: population_payload,
        },
    });
    let relations = members
        .iter()
        .enumerate()
        .map(|(index, member)| RelationInput {
            relation_id: format!("ii02b:population:member:{index:04}"),
            kind: RelationKind::DependsOn,
            from: population.clone(),
            to: member.clone(),
        })
        .collect();
    db.apply_change(&ChangeSet {
        commit_id: "ii02b:source-population:commit-1".into(),
        idempotency_key: "ii02b:source-population:init-v1".into(),
        resources,
        relations,
    })?;
    Ok(StoredFixture {
        database_path,
        population,
        exact: RevisionRef::new("ma:vector:exact:synthetic-ii02b", "exact-v1"),
        quantized: [
            RevisionRef::new(
                "ma:vector:quantized:synthetic-ii02b:2bit",
                "quantized-2bit-v1",
            ),
            RevisionRef::new(
                "ma:vector:quantized:synthetic-ii02b:4bit",
                "quantized-4bit-v1",
            ),
        ],
        generations: [
            RevisionRef::new(
                "ma:vector:generation:synthetic-ii02b:2bit",
                "generation-2bit-v1",
            ),
            RevisionRef::new(
                "ma:vector:generation:synthetic-ii02b:4bit",
                "generation-4bit-v1",
            ),
        ],
        active_resource: "ma:vector:active:synthetic-ii02b".into(),
    })
}

pub fn prepare_publication(
    db: &Database,
    fixture: &Fixture,
    stored: &StoredFixture,
    bits: u8,
    expected_active: Option<RevisionRef>,
    include_exact_payload: bool,
    generation_suffix: &str,
) -> Result<PendingPublication, Box<dyn std::error::Error>> {
    let quant_index = match bits {
        2 => 0,
        4 => 1,
        _ => return Err("unsupported bit width".into()),
    };
    let generation = if generation_suffix.is_empty() {
        stored.generations[quant_index].clone()
    } else {
        RevisionRef::new(
            format!("ma:vector:generation:synthetic-ii02b:{bits}bit:{generation_suffix}"),
            format!("generation-{bits}bit-{generation_suffix}"),
        )
    };
    let quantized = if generation_suffix.is_empty() {
        stored.quantized[quant_index].clone()
    } else {
        RevisionRef::new(
            format!("ma:vector:quantized:synthetic-ii02b:{bits}bit:{generation_suffix}"),
            format!("quantized-{bits}bit-{generation_suffix}"),
        )
    };
    let active_revision = format!("active-{}", if bits == 2 { "2bit" } else { "4bit" });
    let active = RevisionRef::new(&stored.active_resource, active_revision);
    let active_head = match (
        expected_active.as_ref(),
        db.get_resource(&stored.active_resource)?,
    ) {
        (None, None) => None,
        (Some(expected_generation), Some(resource)) => {
            let current = RevisionRef::new(&stored.active_resource, resource.current_revision_id);
            let payload: serde_json::Value =
                serde_json::from_slice(&db.get_revision(&current)?.payload)?;
            let generation_resource = payload["generation"]["resource_id"].as_str();
            let generation_revision = payload["generation"]["revision_id"].as_str();
            if generation_resource != Some(expected_generation.resource_id.as_str())
                || generation_revision != Some(expected_generation.revision_id.as_str())
            {
                return Err(format!(
                    "active pointer does not name the expected generation {}",
                    expected_generation.resource_id
                )
                .into());
            }
            Some(current)
        }
        (None, Some(resource)) => {
            return Err(format!(
                "active vector pointer already exists at {}",
                resource.current_revision_id
            )
            .into());
        }
        (Some(expected), None) => {
            return Err(format!(
                "expected active generation {} is unavailable",
                expected.resource_id
            )
            .into());
        }
    };
    let exact_bytes = std::fs::read(&fixture.exact_path)?;
    let (_, quantized_path) = fixture
        .quantized_paths
        .iter()
        .find(|(width, _)| *width == bits)
        .ok_or("quantized artifact path missing")?;
    let quantized_bytes = std::fs::read(quantized_path)?;
    let exact_sha: [u8; 32] = Sha256::digest(&exact_bytes).into();
    let quantized_sha: [u8; 32] = Sha256::digest(&quantized_bytes).into();
    let population_revision = db.get_revision(&stored.population)?;
    let entries = fixture
        .rows
        .iter()
        .map(|row| {
            let source = &fixture.sources[(row.source_id - 1) as usize];
            VectorEntry {
                ordinal: row.ordinal,
                subject_id: row.subject_id,
                occurrence_id: format!("occurrence:{:08}", row.subject_id),
                occurrence_kind: if row.content_kind == 2 {
                    "typed-secondary"
                } else {
                    "source-span"
                }
                .into(),
                source: source.reference.clone(),
                start: u64::from(row.source_start),
                end: u64::from(row.source_end),
                source_payload_sha256: hex(&source.digest),
            }
        })
        .collect();
    let passport = VectorPassport {
        schema: "memory-ascent/ii-02b/vector-generation/v1".into(),
        generation: generation.clone(),
        population: stored.population.clone(),
        population_payload_sha256: hex(&population_revision.payload_digest),
        producer_id: fixture.producer_id.clone(),
        configuration_sha256: hex(&fixture.config_digest.0),
        dimension: fixture.header.dimension as usize,
        metric: "inner_product_f32".into(),
        normalized: true,
        query_document_role: "symmetric_synthetic".into(),
        supported_byte_order: "little_endian_x86_64".into(),
        exact_representation: stored.exact.clone(),
        exact_payload_sha256: hex(&exact_sha),
        quantized_representation: quantized.clone(),
        quantized_payload_sha256: hex(&quantized_sha),
        quantized_bits: bits,
        entries,
        validity_conditions: vec![
            "generation_head_and_active_head_match".into(),
            "population_and_source_heads_match".into(),
            "exact_and_quantized_payload_digests_match".into(),
            "ordered_row_and_occurrence_bindings_validate".into(),
            "native_little_endian_x86_64_representation_contract".into(),
        ],
    };
    let passport_bytes = serde_json::to_vec(&passport)?;
    let passport_sha256 = Sha256::digest(&passport_bytes).into();
    let active_payload = serde_json::to_vec(&serde_json::json!({
        "schema": "memory-ascent/ii-02b/active-vector-generation/v1",
        "generation": generation,
        "population": stored.population,
        "quantized_bits": bits,
    }))?;
    let mut resources = vec![
        ResourceMutation {
            resource_id: generation.resource_id.clone(),
            expected_current: None,
            revision: RevisionInput {
                revision_id: generation.revision_id.clone(),
                format_id: PASSPORT_FORMAT.into(),
                schema_id: "memory-ascent/ii-02b/passport/v1".into(),
                payload: passport_bytes,
            },
        },
        ResourceMutation {
            resource_id: quantized.resource_id.clone(),
            expected_current: None,
            revision: RevisionInput {
                revision_id: quantized.revision_id.clone(),
                format_id: QUANTIZED_FORMAT.into(),
                schema_id: format!("PHXTQ001/v1/{bits}-bit"),
                payload: quantized_bytes,
            },
        },
        ResourceMutation {
            resource_id: stored.active_resource.clone(),
            expected_current: active_head.clone(),
            revision: RevisionInput {
                revision_id: active.revision_id.clone(),
                format_id: "application/vnd.memory-ascent.active-vector-generation.v1+json".into(),
                schema_id: "memory-ascent/ii-02b/active/v1".into(),
                payload: active_payload,
            },
        },
    ];
    let mut read_heads = BTreeMap::<String, Option<String>>::new();
    read_heads.insert(
        stored.population.resource_id.clone(),
        Some(stored.population.revision_id.clone()),
    );
    for source in &fixture.sources {
        read_heads.insert(
            source.reference.resource_id.clone(),
            Some(source.reference.revision_id.clone()),
        );
    }
    read_heads.insert(
        stored.active_resource.clone(),
        active_head.as_ref().map(|head| head.revision_id.clone()),
    );
    read_heads.insert(generation.resource_id.clone(), None);
    read_heads.insert(quantized.resource_id.clone(), None);
    if include_exact_payload {
        read_heads.insert(stored.exact.resource_id.clone(), None);
        resources.push(ResourceMutation {
            resource_id: stored.exact.resource_id.clone(),
            expected_current: None,
            revision: RevisionInput {
                revision_id: stored.exact.revision_id.clone(),
                format_id: EXACT_FORMAT.into(),
                schema_id: "PHXEM001/v1/f32".into(),
                payload: exact_bytes,
            },
        });
    } else {
        read_heads.insert(
            stored.exact.resource_id.clone(),
            Some(stored.exact.revision_id.clone()),
        );
    }
    let mut relations = vec![
        relation(&generation, "population", &stored.population),
        relation(&generation, "exact", &stored.exact),
        relation(&generation, "quantized", &quantized),
        relation(&active, "active-generation", &generation),
    ];
    for (index, source) in fixture.sources.iter().enumerate() {
        relations.push(relation(
            &generation,
            &format!("source-{index:04}"),
            &source.reference,
        ));
    }
    let change = ChangeSet {
        commit_id: format!(
            "ii02b:vector-generation:{bits}bit:{}:commit",
            if generation_suffix.is_empty() {
                "primary"
            } else {
                generation_suffix
            }
        ),
        idempotency_key: format!(
            "ii02b:vector-generation:{bits}bit:{}:publish",
            if generation_suffix.is_empty() {
                "primary"
            } else {
                generation_suffix
            }
        ),
        resources,
        relations,
    };
    let read_set = read_heads
        .into_iter()
        .map(
            |(resource_id, current_revision_id)| ResourceHeadExpectation {
                resource_id,
                current_revision_id,
            },
        )
        .collect();
    Ok(PendingPublication {
        generation,
        exact: stored.exact.clone(),
        quantized,
        active,
        change,
        read_set,
        passport_sha256,
    })
}

pub fn publish(
    db: &mut Database,
    pending: &PendingPublication,
) -> Result<CommitReceipt, DatabaseError> {
    db.apply_change_with_read_set(&pending.change, &pending.read_set)
}

pub fn inspect_generation(
    db: &Database,
    generation: &RevisionRef,
    active_resource: &str,
) -> Result<GenerationInspection, Box<dyn std::error::Error>> {
    let missing = |detail: String| GenerationInspection {
        state: GenerationState::Unavailable,
        generation: generation.clone(),
        entry_count: 0,
        stale_reasons: Vec::new(),
        detail: Some(detail),
    };
    let generation_revision = match db.get_revision(generation) {
        Ok(revision) => revision,
        Err(DatabaseError::RevisionNotFound { .. }) => {
            return Ok(missing("generation revision unavailable".into()));
        }
        Err(error) => return Err(error.into()),
    };
    if generation_revision.format_id != PASSPORT_FORMAT
        || sha256(&generation_revision.payload) != generation_revision.payload_digest
    {
        return Ok(invalid(
            generation,
            0,
            "generation format or payload digest mismatch",
        ));
    }
    let passport: VectorPassport = match serde_json::from_slice(&generation_revision.payload) {
        Ok(value) => value,
        Err(error) => {
            return Ok(invalid(
                generation,
                0,
                format!("passport decode failed: {error}"),
            ));
        }
    };
    if passport.generation != *generation
        || passport.schema != "memory-ascent/ii-02b/vector-generation/v1"
    {
        return Ok(invalid(
            generation,
            passport.entries.len(),
            "passport identity or schema mismatch",
        ));
    }
    let generation_head = db.get_resource(&generation.resource_id)?;
    if generation_head
        .as_ref()
        .is_none_or(|resource| resource.current_revision_id != generation.revision_id)
    {
        return Ok(GenerationInspection {
            state: GenerationState::Stale,
            generation: generation.clone(),
            entry_count: passport.entries.len(),
            stale_reasons: vec![
                "generation revision is not the current immutable resource head".into(),
            ],
            detail: None,
        });
    }
    if passport.entries.is_empty()
        || passport
            .entries
            .windows(2)
            .any(|pair| pair[0].ordinal >= pair[1].ordinal)
        || passport
            .entries
            .iter()
            .enumerate()
            .any(|(index, entry)| entry.ordinal as usize != index || entry.start > entry.end)
    {
        return Ok(invalid(
            generation,
            passport.entries.len(),
            "invalid or duplicate ordinal/range mapping",
        ));
    }
    let population_revision = match db.get_revision(&passport.population) {
        Ok(revision) => revision,
        Err(DatabaseError::RevisionNotFound { .. }) => {
            return Ok(missing("population revision unavailable".into()));
        }
        Err(error) => return Err(error.into()),
    };
    if sha256(&population_revision.payload) != population_revision.payload_digest
        || population_revision.format_id != POPULATION_FORMAT
        || hex(&population_revision.payload_digest) != passport.population_payload_sha256
    {
        return Ok(invalid(
            generation,
            passport.entries.len(),
            "population payload digest mismatch",
        ));
    }
    let population: PopulationSnapshot = match serde_json::from_slice(&population_revision.payload)
    {
        Ok(value) => value,
        Err(error) => {
            return Ok(invalid(
                generation,
                passport.entries.len(),
                format!("population decode failed: {error}"),
            ));
        }
    };
    if population.collection != passport.population {
        return Ok(invalid(
            generation,
            passport.entries.len(),
            "population payload identity mismatch",
        ));
    }
    let population_members: BTreeSet<_> = population
        .members
        .iter()
        .map(|reference| (reference.resource_id.clone(), reference.revision_id.clone()))
        .collect();
    let entry_sources: BTreeMap<_, _> = passport
        .entries
        .iter()
        .map(|entry| {
            (
                (
                    entry.source.resource_id.clone(),
                    entry.source.revision_id.clone(),
                ),
                entry.source.clone(),
            )
        })
        .collect();
    if population_members.len() != population.members.len()
        || entry_sources
            .keys()
            .any(|key| !population_members.contains(key))
    {
        return Ok(invalid(
            generation,
            passport.entries.len(),
            "occurrence source is not a unique population member",
        ));
    }
    for (reference, expected_digest, label) in [
        (
            &passport.exact_representation,
            &passport.exact_payload_sha256,
            "exact",
        ),
        (
            &passport.quantized_representation,
            &passport.quantized_payload_sha256,
            "quantized",
        ),
    ] {
        let revision = match db.get_revision(reference) {
            Ok(revision) => revision,
            Err(DatabaseError::RevisionNotFound { .. }) => {
                return Ok(missing(format!("{label} representation unavailable")));
            }
            Err(error) => return Err(error.into()),
        };
        let expected_format = if label == "exact" {
            EXACT_FORMAT
        } else {
            QUANTIZED_FORMAT
        };
        if revision.format_id != expected_format
            || sha256(&revision.payload) != revision.payload_digest
            || hex(&revision.payload_digest) != *expected_digest
        {
            return Ok(invalid(
                generation,
                passport.entries.len(),
                format!("{label} representation digest mismatch"),
            ));
        }
    }
    let mut stale_reasons = Vec::new();
    for (reference, label) in [
        (&passport.population, "population"),
        (&passport.exact_representation, "exact representation"),
        (
            &passport.quantized_representation,
            "quantized representation",
        ),
    ] {
        let current = db.get_resource(&reference.resource_id)?;
        if current
            .as_ref()
            .is_none_or(|resource| resource.current_revision_id != reference.revision_id)
        {
            stale_reasons.push(format!("{label} head changed"));
        }
    }
    for source_ref in entry_sources.values() {
        let source = match db.get_revision(source_ref) {
            Ok(source) => source,
            Err(DatabaseError::RevisionNotFound { .. }) => {
                return Ok(missing(format!(
                    "source revision unavailable: {}",
                    source_ref.resource_id
                )));
            }
            Err(error) => return Err(error.into()),
        };
        let expected = passport
            .entries
            .iter()
            .find(|entry| entry.source == *source_ref)
            .map(|entry| entry.source_payload_sha256.as_str())
            .ok_or("source digest absent")?;
        if hex(&source.payload_digest) != expected
            || sha256(&source.payload) != source.payload_digest
            || source.format_id != "text/utf-8"
        {
            return Ok(invalid(
                generation,
                passport.entries.len(),
                format!("source payload digest mismatch: {}", source_ref.resource_id),
            ));
        }
        let text = match std::str::from_utf8(&source.payload) {
            Ok(text) => text,
            Err(_) => {
                return Ok(invalid(
                    generation,
                    passport.entries.len(),
                    "bound source payload is not valid UTF-8",
                ));
            }
        };
        for entry in passport
            .entries
            .iter()
            .filter(|entry| entry.source == *source_ref)
        {
            let start = usize::try_from(entry.start)?;
            let end = usize::try_from(entry.end)?;
            if end > text.len() || !text.is_char_boundary(start) || !text.is_char_boundary(end) {
                return Ok(invalid(
                    generation,
                    passport.entries.len(),
                    "source occurrence range is out of bounds or not a UTF-8 boundary",
                ));
            }
        }
        let head = db.get_resource(&source_ref.resource_id)?;
        if head
            .as_ref()
            .is_none_or(|resource| resource.current_revision_id != source_ref.revision_id)
        {
            stale_reasons.push(format!("source head changed: {}", source_ref.resource_id));
        }
    }
    let active = db.get_resource(active_resource)?;
    let Some(active) = active else {
        return Ok(missing("active-generation pointer unavailable".into()));
    };
    let active_ref = RevisionRef::new(active_resource, active.current_revision_id);
    let active_payload = db.get_revision(&active_ref)?;
    if active_payload.format_id != "application/vnd.memory-ascent.active-vector-generation.v1+json"
        || sha256(&active_payload.payload) != active_payload.payload_digest
    {
        return Ok(invalid(
            generation,
            passport.entries.len(),
            "active pointer format or payload digest mismatch",
        ));
    }
    let active_json: serde_json::Value = match serde_json::from_slice(&active_payload.payload) {
        Ok(value) => value,
        Err(error) => {
            return Ok(invalid(
                generation,
                passport.entries.len(),
                format!("active pointer decode failed: {error}"),
            ));
        }
    };
    if active_json["schema"].as_str() != Some("memory-ascent/ii-02b/active-vector-generation/v1")
        || active_json["generation"]["resource_id"].as_str()
            != Some(generation.resource_id.as_str())
        || active_json["generation"]["revision_id"].as_str()
            != Some(generation.revision_id.as_str())
    {
        stale_reasons.push("generation is not the active head".into());
    }
    let state = if stale_reasons.is_empty() {
        GenerationState::Current
    } else {
        GenerationState::Stale
    };
    Ok(GenerationInspection {
        state,
        generation: generation.clone(),
        entry_count: passport.entries.len(),
        stale_reasons,
        detail: None,
    })
}

fn invalid(
    generation: &RevisionRef,
    entry_count: usize,
    detail: impl Into<String>,
) -> GenerationInspection {
    GenerationInspection {
        state: GenerationState::Invalid,
        generation: generation.clone(),
        entry_count,
        stale_reasons: Vec::new(),
        detail: Some(detail.into()),
    }
}

fn sha256(bytes: &[u8]) -> [u8; 32] {
    Sha256::digest(bytes).into()
}

fn relation(from: &RevisionRef, label: &str, to: &RevisionRef) -> RelationInput {
    RelationInput {
        relation_id: format!("ii02b:{}:{}:{}", from.revision_id, label, to.revision_id),
        kind: RelationKind::DependsOn,
        from: from.clone(),
        to: to.clone(),
    }
}

pub fn hex(bytes: &[u8]) -> String {
    let mut text = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        use std::fmt::Write as _;
        let _ = write!(text, "{byte:02x}");
    }
    text
}

pub fn owned_authority(
    header: &phoenix_memory_embeddings::EmbeddingPageHeaderV1,
) -> phoenix_turboquant_owned::ArtifactAuthority {
    let authority = phoenix_turboquant::ArtifactAuthority::from_embedding_header(header);
    phoenix_turboquant_owned::ArtifactAuthority {
        source_artifact_hash: authority.source_artifact_hash,
        generation_hash: authority.generation_hash,
        source_set_hash: authority.source_set_hash,
        model_identity_hash: authority.model_identity_hash,
        model_asset_hash: authority.model_asset_hash,
        embedding_config_hash: authority.embedding_config_hash,
    }
}
