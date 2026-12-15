//! Construction of a generation outside the publication transaction.
//!
//! Construction reads source revisions, validates the population, encodes the PHXTQ001 packed
//! representation (and, when exact backing is requested, the PHXEM001 exact page), then assembles
//! one change set. The change set compares every resource it reads, so a source revision,
//! population or active-pointer change between construction and publication refuses publication.

use std::collections::{BTreeMap, HashMap};
use std::path::Path;
use std::time::Instant;

use memory_ascent_bc1::{
    ChangeSet, Database, DatabaseError, RelationInput, RelationKind, ResourceHeadExpectation,
    ResourceMutation, RevisionInput, RevisionRef,
};
use phoenix_memory_embeddings::{EmbeddingPageWriteAuthority, EmbeddingRowV1, ROW_FLAG_NORMALIZED};
use phoenix_turboquant_owned::{write_quantized_artifact_new, ArtifactAuthority};
use serde::{Deserialize, Serialize};

use crate::admission;
use crate::error::{OrganError, Result};
use crate::exact;
use crate::identity::{
    self, absorb, hex, parse_hex32, GenerationId, NumericalSpace, NumericalSpaceId,
    RepresentationId,
};
use crate::passport::{
    sha256, source_set_digest, unique_sources, ActivePointer, PassportEntry, PopulationRecord,
    RepresentationRef, VectorPassport, ACTIVE_FORMAT, ACTIVE_SCHEMA, EXACT_FORMAT, PASSPORT_FORMAT,
    PASSPORT_SCHEMA, POPULATION_FORMAT, POPULATION_SCHEMA, QUANTIZED_FORMAT,
};

/// Whether a generation keeps exact f32 backing durably.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Retention {
    CompressedOnly,
    ExactBacked,
}

impl Retention {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::CompressedOnly => crate::passport::RETENTION_COMPRESSED_ONLY,
            Self::ExactBacked => crate::passport::RETENTION_EXACT_BACKED,
        }
    }

    pub fn exact_present(self) -> bool {
        matches!(self, Self::ExactBacked)
    }
}

/// One caller-declared occurrence. Its generation-local ordinal is its position in the input.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct OccurrenceInput {
    pub occurrence_id: String,
    pub kind: String,
    pub source: RevisionRef,
    /// Half-open UTF-8 byte interval `[start, end)` within the source revision.
    pub start: u64,
    pub end: u64,
}

#[derive(Clone, Debug)]
pub struct GenerationInput {
    pub label: String,
    pub space: NumericalSpace,
    pub bits: u8,
    pub retention: Retention,
    pub occurrences: Vec<OccurrenceInput>,
    /// Row-major caller-supplied vectors, `occurrences.len() × dimension` values.
    pub vectors: Vec<f32>,
}

#[derive(Clone, Debug, Serialize)]
pub struct BuildStats {
    pub rows: usize,
    pub dimension: u32,
    pub bits: u8,
    pub source_revisions: usize,
    pub quantized_payload_bytes: u64,
    pub exact_payload_bytes: u64,
    pub passport_payload_bytes: u64,
    pub reused_representations: usize,
    pub admission_micros: u64,
    pub encode_micros: u64,
}

#[derive(Clone, Debug)]
pub struct BuiltGeneration {
    pub passport: VectorPassport,
    pub generation: RevisionRef,
    pub active: RevisionRef,
    pub change: ChangeSet,
    pub read_set: Vec<ResourceHeadExpectation>,
    pub stats: BuildStats,
}

/// Authority fields shared by the PHXTQ001 header and the PHXEM001 page.
pub(crate) struct AuthorityFields {
    source_artifact: [u8; 32],
    generation: [u8; 32],
    source_set: [u8; 32],
    model_identity: [u8; 32],
    model_asset: [u8; 32],
    config: [u8; 32],
}

pub(crate) fn generation_identity(
    space_id: &NumericalSpaceId,
    population_sha: &[u8; 32],
    vector_sha: &[u8; 32],
    bits: u8,
    retention: Retention,
    label: &str,
) -> GenerationId {
    let mut hasher = blake3::Hasher::new();
    hasher.update(identity::GENERATION_DOMAIN);
    absorb(&mut hasher, &space_id.0);
    absorb(&mut hasher, population_sha);
    absorb(&mut hasher, vector_sha);
    absorb(&mut hasher, &[bits]);
    absorb(&mut hasher, retention.as_str().as_bytes());
    absorb(&mut hasher, label.as_bytes());
    GenerationId(*hasher.finalize().as_bytes())
}

pub(crate) fn representation_identity(
    format: &str,
    bits: u8,
    dimension: u32,
    rows: usize,
    space_id: &NumericalSpaceId,
    payload_sha: &[u8; 32],
) -> RepresentationId {
    let mut hasher = blake3::Hasher::new();
    hasher.update(identity::REPRESENTATION_DOMAIN);
    absorb(&mut hasher, format.as_bytes());
    absorb(&mut hasher, &[bits]);
    absorb(&mut hasher, &dimension.to_le_bytes());
    absorb(&mut hasher, &(rows as u64).to_le_bytes());
    absorb(&mut hasher, &space_id.0);
    absorb(&mut hasher, payload_sha);
    RepresentationId(*hasher.finalize().as_bytes())
}

pub(crate) fn active_resource(space_id: &NumericalSpaceId) -> String {
    format!("vector:active:{}", space_id.to_hex())
}

fn authority_fields(
    space: &NumericalSpace,
    space_id: &NumericalSpaceId,
    generation: &GenerationId,
    population_sha: &[u8; 32],
    vector_sha: &[u8; 32],
    source_set: &[u8; 32],
) -> Result<AuthorityFields> {
    let mut hasher = blake3::Hasher::new();
    hasher.update(b"memory-ascent-vector/source-artifact/v1");
    absorb(&mut hasher, population_sha);
    absorb(&mut hasher, vector_sha);
    Ok(AuthorityFields {
        source_artifact: *hasher.finalize().as_bytes(),
        generation: generation.0,
        source_set: *source_set,
        model_identity: space.model_identity_digest(),
        model_asset: parse_hex32(&space.configuration_sha256)?,
        config: space_id.0,
    })
}

/// Recomputes the artifact authority from a stored passport, so activation verifies the same
/// binding that construction wrote.
pub(crate) fn authority_from_passport(passport: &VectorPassport) -> Result<AuthorityFields> {
    let space_id = NumericalSpaceId(parse_hex32(&passport.space_id)?);
    let generation = GenerationId(parse_hex32(&passport.generation_id)?);
    let population_sha = parse_hex32(&passport.population_payload_sha256)?;
    let vector_sha = parse_hex32(&passport.vector_values_sha256)?;
    let source_set = source_set_digest(&passport.entries);
    authority_fields(
        &passport.space,
        &space_id,
        &generation,
        &population_sha,
        &vector_sha,
        &source_set,
    )
}

pub(crate) fn quantized_authority(fields: &AuthorityFields) -> ArtifactAuthority {
    ArtifactAuthority {
        source_artifact_hash: fields.source_artifact,
        generation_hash: fields.generation,
        source_set_hash: fields.source_set,
        model_identity_hash: fields.model_identity,
        model_asset_hash: fields.model_asset,
        embedding_config_hash: fields.config,
    }
}

fn exact_authority(fields: &AuthorityFields, dimension: u32) -> EmbeddingPageWriteAuthority {
    EmbeddingPageWriteAuthority {
        generation_hash: fields.generation,
        source_set_hash: fields.source_set,
        model_identity_hash: fields.model_identity,
        model_asset_hash: fields.model_asset,
        config_hash: fields.config,
        dimension,
    }
}

fn elapsed_micros(started: Instant) -> u64 {
    u64::try_from(started.elapsed().as_micros()).unwrap_or(u64::MAX)
}

/// Constructs one generation from caller-supplied vectors over pinned source revisions.
///
/// `scratch` holds transient artifact files, which are removed before returning. Nothing in
/// `scratch` is authority; only the change set returned here can publish state.
pub fn build_generation(
    db: &Database,
    input: &GenerationInput,
    scratch: &Path,
) -> Result<BuiltGeneration> {
    let admission_started = Instant::now();
    input.space.validate()?;
    let space_id = input.space.id()?;
    admission::validate_bits(input.bits)?;
    admission::validate_label(&input.label)?;
    let dimension = input.space.dimension;
    let rows = input.occurrences.len();
    admission::validate_population(rows, dimension, &input.vectors)?;

    let mut seen_ids = std::collections::HashSet::with_capacity(rows);
    let mut sources: BTreeMap<(String, String), memory_ascent_bc1::Revision> = BTreeMap::new();
    let mut entries = Vec::with_capacity(rows);
    let mut content_hashes = Vec::with_capacity(rows);
    for (ordinal, occurrence) in input.occurrences.iter().enumerate() {
        admission::validate_occurrence_fields(&occurrence.occurrence_id, &occurrence.kind)?;
        if !seen_ids.insert(occurrence.occurrence_id.as_str()) {
            return Err(admission::refuse(format!(
                "duplicate occurrence identity {}",
                occurrence.occurrence_id
            )));
        }
        let key = (
            occurrence.source.resource_id.clone(),
            occurrence.source.revision_id.clone(),
        );
        if !sources.contains_key(&key) {
            let revision = db
                .get_revision(&occurrence.source)
                .map_err(|error| match error {
                    DatabaseError::RevisionNotFound { .. } | DatabaseError::ResourceNotFound(_) => {
                        OrganError::SourceUnavailable(format!("{}/{}", key.0, key.1))
                    }
                    other => OrganError::Database(other),
                })?;
            sources.insert(key.clone(), revision);
        }
        let revision = &sources[&key];
        if !revision.format_id.starts_with("text/") {
            return Err(admission::refuse(
                "occurrence sources must be declared UTF-8 text revisions",
            ));
        }
        if occurrence.start >= occurrence.end || occurrence.end > revision.payload_length {
            return Err(admission::refuse(format!(
                "occurrence {} interval [{}, {}) is outside its source revision",
                occurrence.occurrence_id, occurrence.start, occurrence.end
            )));
        }
        if occurrence.end > u64::from(u32::MAX) {
            return Err(admission::refuse(
                "occurrence interval exceeds the 32-bit exact-page range",
            ));
        }
        let start = usize::try_from(occurrence.start)
            .map_err(|_| admission::refuse("interval start overflows"))?;
        let end = usize::try_from(occurrence.end)
            .map_err(|_| admission::refuse("interval end overflows"))?;
        let interval = revision
            .payload
            .get(start..end)
            .ok_or_else(|| admission::refuse("interval is outside the stored payload"))?;
        std::str::from_utf8(interval).map_err(|_| {
            admission::refuse("occurrence interval is not valid UTF-8 at its boundaries")
        })?;
        content_hashes.push(*blake3::hash(interval).as_bytes());
        entries.push(PassportEntry {
            ordinal: ordinal as u32,
            occurrence_id: occurrence.occurrence_id.clone(),
            kind: occurrence.kind.clone(),
            source: occurrence.source.clone(),
            start: occurrence.start,
            end: occurrence.end,
            source_payload_sha256: hex(&revision.payload_digest),
        });
    }
    let admission_micros = elapsed_micros(admission_started);

    let encode_started = Instant::now();
    let population_record = PopulationRecord {
        schema: POPULATION_SCHEMA.into(),
        space_id: space_id.to_hex(),
        entries: entries.clone(),
    };
    let population_payload = serde_json::to_vec(&population_record)?;
    let population_sha = sha256(&population_payload);
    let vector_sha = sha256(bytemuck::cast_slice(&input.vectors));
    let generation_id = generation_identity(
        &space_id,
        &population_sha,
        &vector_sha,
        input.bits,
        input.retention,
        &input.label,
    );
    let generation_hex = generation_id.to_hex();
    let source_refs = unique_sources(&entries);
    let source_digest = source_set_digest(&entries);
    let fields = authority_fields(
        &input.space,
        &space_id,
        &generation_id,
        &population_sha,
        &vector_sha,
        &source_digest,
    )?;

    // Packed PHXTQ001 representation. The scratch artifact is read back and removed.
    std::fs::create_dir_all(scratch)?;
    let subject_ids: Vec<u64> = (1..=rows as u64).collect();
    let quantized_path = scratch.join(format!("{generation_hex}-{}bit.phxtq001", input.bits));
    let _ = std::fs::remove_file(&quantized_path);
    let writer = write_quantized_artifact_new(
        &quantized_path,
        quantized_authority(&fields),
        &subject_ids,
        &input.vectors,
        dimension as usize,
        input.bits,
    )?;
    drop(writer);
    let quantized_payload = std::fs::read(&quantized_path)?;
    std::fs::remove_file(&quantized_path)?;
    let quantized_sha = sha256(&quantized_payload);
    let quantized_rep = representation_identity(
        QUANTIZED_FORMAT,
        input.bits,
        dimension,
        rows,
        &space_id,
        &quantized_sha,
    );
    let quantized_resource = format!("vector:rep:{}", quantized_rep.to_hex());
    let quantized_ref = RepresentationRef {
        representation: RevisionRef::new(
            quantized_resource.clone(),
            format!("{quantized_resource}:r1"),
        ),
        representation_id: quantized_rep.to_hex(),
        payload_sha256: hex(&quantized_sha),
        format: QUANTIZED_FORMAT.into(),
    };

    // Optional PHXEM001 exact backing.
    let mut exact_payload: Option<Vec<u8>> = None;
    let mut exact_ref: Option<RepresentationRef> = None;
    if input.retention.exact_present() {
        let source_index: HashMap<&RevisionRef, u64> = source_refs
            .iter()
            .enumerate()
            .map(|(index, source)| (source, index as u64 + 1))
            .collect();
        let exact_rows: Vec<EmbeddingRowV1> = entries
            .iter()
            .enumerate()
            .map(|(ordinal, entry)| EmbeddingRowV1 {
                subject_id: subject_ids[ordinal],
                source_id: source_index[&entry.source],
                content_hash: content_hashes[ordinal],
                vector_start: (ordinal * dimension as usize) as u64,
                source_start: entry.start as u32,
                source_end: entry.end as u32,
                ordinal: ordinal as u32,
                dimension,
                source_kind: 1,
                content_kind: 1,
                flags: ROW_FLAG_NORMALIZED,
                reserved: [0; 2],
            })
            .collect();
        let exact_path = scratch.join(format!("{generation_hex}.phxem001"));
        let bytes = exact::write_exact_page_bytes(
            &exact_path,
            exact_authority(&fields, dimension),
            &exact_rows,
            &input.vectors,
        )?;
        let sha = sha256(&bytes);
        let rep =
            representation_identity(EXACT_FORMAT, input.bits, dimension, rows, &space_id, &sha);
        let resource = format!("vector:rep:{}", rep.to_hex());
        exact_ref = Some(RepresentationRef {
            representation: RevisionRef::new(resource.clone(), format!("{resource}:r1")),
            representation_id: rep.to_hex(),
            payload_sha256: hex(&sha),
            format: EXACT_FORMAT.into(),
        });
        exact_payload = Some(bytes);
    }
    let encode_micros = elapsed_micros(encode_started);

    let generation_ref = RevisionRef::new(
        format!("vector:gen:{generation_hex}"),
        format!("vector:gen:{generation_hex}:r1"),
    );
    let population_ref = RevisionRef::new(
        format!("vector:pop:{generation_hex}"),
        format!("vector:pop:{generation_hex}:r1"),
    );

    let passport = VectorPassport {
        schema: PASSPORT_SCHEMA.into(),
        generation: generation_ref.clone(),
        generation_id: generation_hex.clone(),
        label: input.label.clone(),
        space_id: space_id.to_hex(),
        space: input.space.clone(),
        population: population_ref.clone(),
        population_payload_sha256: hex(&population_sha),
        rows,
        dimension,
        bits: input.bits,
        retention: input.retention.as_str().into(),
        vector_values_sha256: hex(&vector_sha),
        quantized: quantized_ref.clone(),
        exact: exact_ref.clone(),
        source_heads: source_refs.clone(),
        entries,
        validity_conditions: vec![
            "generation_head_matches_passport".into(),
            "population_inventory_matches_passport".into(),
            "representation_payload_digests_match".into(),
            "source_heads_match_read_set".into(),
            "active_pointer_selects_generation".into(),
        ],
    };
    let passport_payload = serde_json::to_vec(&passport)?;
    let passport_bytes = passport_payload.len() as u64;

    // The active pointer is compared against its previous head, so concurrent replacement fails.
    let space_resource = active_resource(&space_id);
    let (previous_active, sequence) = match db.get_resource(&space_resource)? {
        Some(resource) => {
            let previous_ref =
                RevisionRef::new(space_resource.clone(), resource.current_revision_id.clone());
            let previous: ActivePointer =
                serde_json::from_slice(&db.get_revision(&previous_ref)?.payload)?;
            (Some(previous_ref), previous.sequence + 1)
        }
        None => (None, 1),
    };
    let active_ref = RevisionRef::new(
        space_resource.clone(),
        format!("{space_resource}:{sequence}"),
    );
    let active_payload = serde_json::to_vec(&ActivePointer {
        schema: ACTIVE_SCHEMA.into(),
        space_id: space_id.to_hex(),
        sequence,
        generation: Some(generation_ref.clone()),
        generation_id: Some(generation_hex.clone()),
    })?;

    let mut resources = Vec::new();
    let mut read_set: BTreeMap<String, Option<String>> = BTreeMap::new();
    for source in &source_refs {
        read_set.insert(source.resource_id.clone(), Some(source.revision_id.clone()));
    }
    resources.push(ResourceMutation {
        resource_id: population_ref.resource_id.clone(),
        expected_current: None,
        revision: RevisionInput {
            revision_id: population_ref.revision_id.clone(),
            format_id: POPULATION_FORMAT.into(),
            schema_id: POPULATION_SCHEMA.into(),
            payload: population_payload,
        },
    });
    read_set.insert(population_ref.resource_id.clone(), None);
    resources.push(ResourceMutation {
        resource_id: generation_ref.resource_id.clone(),
        expected_current: None,
        revision: RevisionInput {
            revision_id: generation_ref.revision_id.clone(),
            format_id: PASSPORT_FORMAT.into(),
            schema_id: PASSPORT_SCHEMA.into(),
            payload: passport_payload,
        },
    });
    read_set.insert(generation_ref.resource_id.clone(), None);

    // Representations are content-addressed. An identical stored representation is reused and
    // its digest is verified; it is never rewritten.
    // Byte counts are taken before the payloads move into the change set.
    let quantized_payload_bytes = quantized_payload.len() as u64;
    let exact_payload_bytes = exact_payload.as_ref().map_or(0, |bytes| bytes.len() as u64);
    let mut reused_representations = 0_usize;
    let mut representations: Vec<(RepresentationRef, Vec<u8>, String)> = vec![(
        quantized_ref.clone(),
        quantized_payload,
        format!("PHXTQ001/v1/{}-bit", input.bits),
    )];
    if let (Some(reference), Some(bytes)) = (exact_ref.clone(), exact_payload) {
        representations.push((reference, bytes, "PHXEM001/v1/f32".into()));
    }
    for (reference, payload, schema) in representations {
        let resource_id = reference.representation.resource_id.clone();
        match db.get_resource(&resource_id)? {
            Some(existing) => {
                let current =
                    RevisionRef::new(resource_id.clone(), existing.current_revision_id.clone());
                let revision = db.get_revision(&current)?;
                if hex(&revision.payload_digest) != reference.payload_sha256
                    || revision.format_id != reference.format
                {
                    return Err(OrganError::BindingMismatch(format!(
                        "stored representation {resource_id} does not match its content address"
                    )));
                }
                read_set.insert(resource_id, Some(existing.current_revision_id));
                reused_representations += 1;
            }
            None => {
                resources.push(ResourceMutation {
                    resource_id: resource_id.clone(),
                    expected_current: None,
                    revision: RevisionInput {
                        revision_id: reference.representation.revision_id.clone(),
                        format_id: reference.format.clone(),
                        schema_id: schema,
                        payload,
                    },
                });
                read_set.insert(resource_id, None);
            }
        }
    }

    resources.push(ResourceMutation {
        resource_id: space_resource.clone(),
        expected_current: previous_active.clone(),
        revision: RevisionInput {
            revision_id: active_ref.revision_id.clone(),
            format_id: ACTIVE_FORMAT.into(),
            schema_id: ACTIVE_SCHEMA.into(),
            payload: active_payload,
        },
    });
    read_set.insert(
        space_resource.clone(),
        previous_active
            .as_ref()
            .map(|reference| reference.revision_id.clone()),
    );

    let mut relations = vec![
        relation(
            format!("vector:{generation_hex}:population"),
            &generation_ref,
            &population_ref,
        ),
        relation(
            format!("vector:{generation_hex}:quantized"),
            &generation_ref,
            &quantized_ref.representation,
        ),
    ];
    if let Some(reference) = &exact_ref {
        relations.push(relation(
            format!("vector:{generation_hex}:exact"),
            &generation_ref,
            &reference.representation,
        ));
    }
    for (index, source) in source_refs.iter().enumerate() {
        relations.push(relation(
            format!("vector:{generation_hex}:source:{index:05}"),
            &generation_ref,
            source,
        ));
    }
    relations.push(relation(
        format!("vector:active:{}:{sequence}:selects", space_id.to_hex()),
        &active_ref,
        &generation_ref,
    ));

    let change = ChangeSet {
        commit_id: format!("vector:{generation_hex}:commit:{sequence}"),
        idempotency_key: format!("vector:{generation_hex}:publish:{sequence}:v1"),
        resources,
        relations,
    };
    let read_set = read_set
        .into_iter()
        .map(|(resource_id, current)| ResourceHeadExpectation::new(resource_id, current))
        .collect();

    let stats = BuildStats {
        rows,
        dimension,
        bits: input.bits,
        source_revisions: source_refs.len(),
        quantized_payload_bytes,
        exact_payload_bytes,
        passport_payload_bytes: passport_bytes,
        reused_representations,
        admission_micros,
        encode_micros,
    };
    Ok(BuiltGeneration {
        passport,
        generation: generation_ref,
        active: active_ref,
        change,
        read_set,
        stats,
    })
}

fn relation(relation_id: String, from: &RevisionRef, to: &RevisionRef) -> RelationInput {
    RelationInput {
        relation_id,
        kind: RelationKind::DependsOn,
        from: from.clone(),
        to: to.clone(),
    }
}
