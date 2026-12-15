use std::path::Path;
use std::time::Instant;

use memory_ascent_bc1::{
    ChangeSet, Database, DatabaseError, PayloadRange, RelationInput, RelationKind,
    ResourceMutation, RevisionInput, RevisionRef,
};
use phoenix_memory_embeddings::VerifiedEmbeddingPagesV1;
use phoenix_turboquant::{ExactSearchScratch, SearchHit, exact_rerank_candidates_into};
use serde::Serialize;
use sha2::{Digest, Sha256};

mod controls;

use crate::model::{GeometryData, TimingSummary, timing_summary};

const EXACT_FORMAT: &str = "application/vnd.phoenix.embedding-page.phxe1";
const DIRECTORY_FORMAT: &str = "application/vnd.memory-ascent.integrity-directory.ii02c1";
const DIRECTORY_MAGIC: &[u8; 8] = b"II02CID1";
const DIRECTORY_VERSION: u32 = 1;
const RANGE_BATCH_MAX: usize = 256;

#[derive(Clone, Debug, Serialize)]
pub struct IntegrityReceipt {
    pub schema: String,
    pub status: String,
    pub mechanism: String,
    pub directory_format: String,
    pub directory_bytes_per_generation: u64,
    pub directory_resident_bytes: u64,
    pub directory_build_and_publication: TimingSummary,
    pub directory_activation: TimingSummary,
    pub cases: Vec<IntegrityCase>,
    pub exact_bytes_hashed_full: u64,
    pub exact_bytes_hashed_selective: u64,
    pub exact_bytes_returned_both_paths: u64,
    pub range_batches: usize,
    pub ranges_read: usize,
    pub max_candidate_slab_bytes: u64,
    pub payload_generations: usize,
    pub sqlite_footprint_bytes: u64,
    pub backup_bytes: u64,
    pub controls_passed: usize,
    pub controls_total: usize,
    pub controls: Vec<IntegrityControl>,
    pub limitations: Vec<String>,
}

#[derive(Clone, Debug, Serialize)]
pub struct IntegrityCase {
    pub geometry: String,
    pub bits: u8,
    pub query_count: usize,
    pub candidate_rows_per_query: usize,
    pub mean_neighbor_gap_rows: f64,
    pub median_full_verified_rerank_us: f64,
    pub p95_full_verified_rerank_us: f64,
    pub median_directory_verified_rerank_us: f64,
    pub p95_directory_verified_rerank_us: f64,
    pub full_verified_bytes_per_query: u64,
    pub directory_verified_numeric_bytes_per_query: u64,
    pub directory_bytes_retained: u64,
    pub exact_result_parity_queries: usize,
    pub exact_result_parity_denominator: usize,
}

#[derive(Clone, Debug, Serialize)]
pub struct IntegrityControl {
    pub id: String,
    pub status: String,
    pub detail: String,
}

#[derive(Clone, Debug)]
struct IntegrityDirectory {
    exact: RevisionRef,
    generation: RevisionRef,
    exact_sha256: [u8; 32],
    exact_length: u64,
    vector_offset: u64,
    dimension: u32,
    row_digests: Vec<[u8; 32]>,
}

#[derive(Clone, Debug)]
struct AcquisitionResult {
    rows: Vec<usize>,
    score_bits: Vec<u32>,
    bytes_returned: u64,
}

pub fn run_integrity_probe(
    repo_root: &Path,
    run_dir: &Path,
    geometries: &[GeometryData],
) -> Result<IntegrityReceipt, Box<dyn std::error::Error>> {
    let database_path = run_dir.join("integrity-directory.sqlite");
    let backup_path = run_dir.join("integrity-directory-backup.sqlite");
    if database_path.exists() || backup_path.exists() {
        return Err("integrity database path already exists".into());
    }
    let mut database = Database::open(&database_path)?;
    let mut directory_publication_times = Vec::with_capacity(geometries.len());
    for geometry in geometries {
        let started = Instant::now();
        publish_integrity_geometry(&mut database, geometry)?;
        directory_publication_times.push(elapsed_us(started));
    }
    let mut directory_load_times = Vec::with_capacity(geometries.len());
    let mut directory_bytes = 0_u64;
    let mut directory_resident = 0_u64;
    let mut cases = Vec::with_capacity(geometries.len() * 2);
    let mut total_full_hashed = 0_u64;
    let mut total_selective_hashed = 0_u64;
    let mut total_returned = 0_u64;
    let mut total_ranges = 0_usize;
    let mut total_batches = 0_usize;
    let mut max_candidate_slab = 0_u64;
    for geometry in geometries {
        let exact_ref = exact_ref(geometry);
        let generation_ref = generation_ref(geometry);
        let directory_ref = directory_ref(geometry);
        let activation_start = Instant::now();
        let directory_revision = database.get_revision(&directory_ref)?;
        if Sha256::digest(&directory_revision.payload).as_slice()
            != directory_revision.payload_digest
        {
            return Err("integrity-directory payload digest mismatch".into());
        }
        let directory = IntegrityDirectory::decode(&directory_revision.payload)?;
        let exact_meta = database.get_revision_metadata(&exact_ref)?;
        validate_directory_bindings(
            &directory,
            &exact_ref,
            &generation_ref,
            &exact_meta.payload_digest,
            exact_meta.payload_length,
            &exact_meta.format_id,
        )?;
        let generation_head = database
            .get_resource(&generation_ref.resource_id)?
            .ok_or("generation head missing")?;
        if generation_head.current_revision_id != generation_ref.revision_id {
            return Err("fresh integrity generation was not current at activation".into());
        }
        directory_load_times.push(elapsed_us(activation_start));
        directory_bytes += u64::try_from(directory_revision.payload.len())?;
        directory_resident += directory.resident_bytes();
        for width_index in 0..2 {
            let bits = if width_index == 0 { 2 } else { 4 };
            let mut full_times = Vec::with_capacity(geometry.queries.len());
            let mut selective_times = Vec::with_capacity(geometry.queries.len());
            let mut exact_parity = 0_usize;
            let mut neighbor_gaps = Vec::with_capacity(geometry.queries.len());
            for query in &geometry.queries {
                let candidates = &query.widths[width_index].points[..64];
                let result_full = acquire_and_rerank(
                    &mut database,
                    &directory,
                    &exact_ref,
                    candidates,
                    &query.query,
                    geometry,
                    false,
                    &mut full_times,
                )?;
                let result_selective = acquire_and_rerank(
                    &mut database,
                    &directory,
                    &exact_ref,
                    candidates,
                    &query.query,
                    geometry,
                    true,
                    &mut selective_times,
                )?;
                if result_full.rows != result_selective.rows
                    || result_full.score_bits != result_selective.score_bits
                {
                    return Err(format!(
                        "full/selective exact rerank mismatch: {} {bits}-bit",
                        geometry.name
                    )
                    .into());
                }
                if result_full.rows == query.exact_f32_top10 {
                    exact_parity += 1;
                }
                let raw_rows: Vec<usize> = candidates.iter().map(|point| point.row).collect();
                let sorted_rows = sorted_unique_rows(&raw_rows)?;
                neighbor_gaps.extend(
                    sorted_rows
                        .windows(2)
                        .map(|pair| (pair[1] - pair[0]) as f64),
                );
                max_candidate_slab = max_candidate_slab
                    .max(64_u64 * geometry.vector_bytes / geometry.rows.len() as u64);
                total_full_hashed = total_full_hashed
                    .checked_add(geometry.exact_bytes)
                    .ok_or("full verification byte counter overflow")?;
                total_selective_hashed = total_selective_hashed
                    .checked_add(result_selective.bytes_returned)
                    .ok_or("selective verification byte counter overflow")?;
                total_returned = total_returned
                    .checked_add(result_full.bytes_returned)
                    .and_then(|sum| sum.checked_add(result_selective.bytes_returned))
                    .ok_or("returned byte counter overflow")?;
                total_batches += 2;
                total_ranges += candidates.len() * 2;
            }
            let gaps_mean = if neighbor_gaps.is_empty() {
                0.0
            } else {
                neighbor_gaps.iter().sum::<f64>() / neighbor_gaps.len() as f64
            };
            let selected_bytes = 64_u64 * (geometry.vector_bytes / geometry.rows.len() as u64);
            cases.push(IntegrityCase {
                geometry: geometry.name.clone(),
                bits,
                query_count: geometry.queries.len(),
                candidate_rows_per_query: 64,
                mean_neighbor_gap_rows: gaps_mean,
                median_full_verified_rerank_us: timing_summary(&full_times).p50_us,
                p95_full_verified_rerank_us: timing_summary(&full_times).p95_us,
                median_directory_verified_rerank_us: timing_summary(&selective_times).p50_us,
                p95_directory_verified_rerank_us: timing_summary(&selective_times).p95_us,
                full_verified_bytes_per_query: geometry.exact_bytes,
                directory_verified_numeric_bytes_per_query: selected_bytes,
                directory_bytes_retained: directory.encoded_len() as u64,
                exact_result_parity_queries: exact_parity,
                exact_result_parity_denominator: geometry.queries.len(),
            });
        }
    }
    let restore_result = controls::restore_control(
        &database,
        &backup_path,
        geometries.first().ok_or("no geometries")?,
    )?;
    let integrity = database.integrity_check()?;
    if !integrity.is_ok() {
        return Err(format!("SQLite integrity check failed: {integrity:?}").into());
    }
    let database_footprint = database.persistent_footprint();
    drop(database);
    let backup_bytes = std::fs::metadata(&backup_path)?.len();
    let database_bytes = std::fs::metadata(&database_path)?.len();
    let controls = controls::run_controls(
        run_dir,
        &database_path,
        geometries.first().ok_or("no geometries")?,
        restore_result,
    )?;
    let controls_passed = controls
        .iter()
        .filter(|control| control.status == "PASS")
        .count();
    let controls_total = controls.len();
    let status = if controls_passed == controls_total {
        "PASS"
    } else {
        "PARTIAL"
    };
    let _ = repo_root;
    Ok(IntegrityReceipt {
        schema: "memory-ascent-ii-02c-integrity-receipt/v1".into(),
        status: status.into(),
        mechanism: "Per-vector SHA-256 directory in the same authoritative SQLite database; exact PHXEM001 remains immutable; short SQLite read snapshot verifies only requested vector rows".into(),
        directory_format: "II02CID1/v1; 80-byte fixed header + four UTF-8 identity strings + 32-byte SHA-256 per vector".into(),
        directory_bytes_per_generation: directory_bytes / geometries.len() as u64,
        directory_resident_bytes: directory_resident / geometries.len() as u64,
        directory_build_and_publication: timing_summary(&directory_publication_times),
        directory_activation: timing_summary(&directory_load_times),
        cases,
        exact_bytes_hashed_full: total_full_hashed,
        exact_bytes_hashed_selective: total_selective_hashed,
        exact_bytes_returned_both_paths: total_returned,
        range_batches: total_batches,
        ranges_read: total_ranges,
        max_candidate_slab_bytes: max_candidate_slab,
        payload_generations: geometries.len(),
        sqlite_footprint_bytes: database_bytes + database_footprint.wal_bytes,
        backup_bytes,
        controls_passed,
        controls_total,
        controls,
        limitations: vec![
            "Selective verification establishes integrity of acquired vector ranges only. Corruption in untouched rows is not detected until those rows are requested or a full audit runs.".into(),
            "The directory itself is fully read and SHA-256 checked at activation; its approximately 128 KiB per-generation resident table is amortized over subsequent queries.".into(),
            "SQLite logical BLOB bytes are not physical disk I/O measurements.".into(),
            "The synthetic candidate lists come from II-02A development queries and do not establish real retrieval locality.".into(),
        ],
    })
}

fn publish_integrity_geometry(
    database: &mut Database,
    geometry: &GeometryData,
) -> Result<(), Box<dyn std::error::Error>> {
    let exact_bytes = std::fs::read(&geometry.exact_path)?;
    if format!("{:x}", Sha256::digest(&exact_bytes)) != geometry.exact_sha256 {
        return Err(format!("exact source changed while publishing {}", geometry.name).into());
    }
    let page = VerifiedEmbeddingPagesV1::open(&geometry.exact_path)?;
    let exact = exact_ref(geometry);
    let generation = generation_ref(geometry);
    let directory_ref = directory_ref(geometry);
    let directory = IntegrityDirectory::build(
        &exact,
        &generation,
        geometry.exact_sha256.as_str(),
        exact_bytes.len() as u64,
        page.header().vectors_offset,
        page.header().dimension,
        page.rows()?.len(),
        &exact_bytes,
    )?;
    let directory_bytes = directory.encode()?;
    let generation_payload = serde_json::to_vec(&serde_json::json!({
        "schema": "memory-ascent/ii-02c/synthetic-vector-generation/v1",
        "generation": generation,
        "exact": exact,
        "directory": directory_ref,
        "geometry": geometry.name,
        "rows": geometry.rows.len(),
        "dimension": 768,
        "metric": "inner_product_f32",
        "source_exact_sha256": geometry.exact_sha256,
    }))?;
    let change = ChangeSet {
        commit_id: format!("ii02c:{}:integrity-generation:commit", geometry.name),
        idempotency_key: format!("ii02c:{}:integrity-generation:publish", geometry.name),
        resources: vec![
            ResourceMutation {
                resource_id: exact.resource_id.clone(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: exact.revision_id.clone(),
                    format_id: EXACT_FORMAT.into(),
                    schema_id: "PHXEM001/v1/f32".into(),
                    payload: exact_bytes,
                },
            },
            ResourceMutation {
                resource_id: generation.resource_id.clone(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: generation.revision_id.clone(),
                    format_id: "application/vnd.memory-ascent.vector-generation.v1+json".into(),
                    schema_id: "memory-ascent/ii-02c/generation/v1".into(),
                    payload: generation_payload,
                },
            },
            ResourceMutation {
                resource_id: directory_ref.resource_id.clone(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: directory_ref.revision_id.clone(),
                    format_id: DIRECTORY_FORMAT.into(),
                    schema_id: "memory-ascent/ii-02c/integrity-directory/v1".into(),
                    payload: directory_bytes,
                },
            },
        ],
        relations: vec![
            relation(&generation, "exact", &exact),
            relation(&generation, "integrity-directory", &directory_ref),
            relation(&directory_ref, "exact", &exact),
            relation(&directory_ref, "generation", &generation),
        ],
    };
    database.apply_change(&change)?;
    Ok(())
}

fn relation(from: &RevisionRef, label: &str, to: &RevisionRef) -> RelationInput {
    RelationInput {
        relation_id: format!("ii02c:{}:{}:{}", from.resource_id, label, to.resource_id),
        kind: RelationKind::DependsOn,
        from: from.clone(),
        to: to.clone(),
    }
}

#[allow(clippy::too_many_arguments)] // Each argument is an explicit evidence/source binding.
fn acquire_and_rerank(
    database: &mut Database,
    directory: &IntegrityDirectory,
    exact_ref: &RevisionRef,
    candidates: &[crate::model::CandidatePoint],
    query: &[f32],
    geometry: &GeometryData,
    selective: bool,
    times: &mut Vec<f64>,
) -> Result<AcquisitionResult, Box<dyn std::error::Error>> {
    if candidates.len() > RANGE_BATCH_MAX {
        return Err("candidate range request exceeds the bounded 256-range contract".into());
    }
    let started = Instant::now();
    let sorted_rows =
        sorted_unique_rows(&candidates.iter().map(|point| point.row).collect::<Vec<_>>())?;
    let row_bytes = usize::try_from(directory.dimension)
        .ok()
        .and_then(|dimension| dimension.checked_mul(4))
        .ok_or("row byte size overflow")?;
    let mut ranges = Vec::with_capacity(sorted_rows.len());
    let mut candidate_hits = Vec::with_capacity(sorted_rows.len());
    let mut ids = Vec::with_capacity(sorted_rows.len());
    for (local, row) in sorted_rows.iter().copied().enumerate() {
        let vector_offset = directory
            .vector_offset
            .checked_add(
                (row as u64)
                    .checked_mul(row_bytes as u64)
                    .ok_or("vector row offset overflow")?,
            )
            .ok_or("vector row offset overflow")?;
        let expected = *directory
            .row_digests
            .get(row)
            .ok_or("directory row digest missing")?;
        ranges.push((
            PayloadRange {
                offset: vector_offset,
                length: row_bytes,
            },
            expected,
        ));
        let source = geometry
            .rows
            .get(row)
            .ok_or("candidate row outside pinned geometry")?;
        ids.push(source.subject_id);
        let point = candidates
            .iter()
            .find(|point| point.row == row)
            .ok_or("candidate mapping missing")?;
        candidate_hits.push(SearchHit {
            row: local,
            subject_id: point.subject_id,
            score: f32::from_bits(point.score_bits),
        });
    }
    let (slab, returned_bytes) = if selective {
        let batch = database.read_verified_blob_ranges_by_digest(
            exact_ref,
            directory.exact_sha256,
            EXACT_FORMAT,
            &ranges,
        )?;
        if batch.spans.len() != ranges.len() {
            return Err("selective BLOB batch omitted a requested range".into());
        }
        let values = bytes_to_f32(&batch.bytes)?;
        (values, batch.bytes.len() as u64)
    } else {
        let plain_ranges: Vec<PayloadRange> = ranges.iter().map(|(range, _)| *range).collect();
        let rows = database.read_verified_blob_ranges(exact_ref, &plain_ranges)?;
        if rows.len() != ranges.len() {
            return Err("whole-payload verifier omitted a requested range".into());
        }
        let returned = rows.iter().map(|row| row.len() as u64).sum();
        let mut values = Vec::with_capacity(rows.len() * directory.dimension as usize);
        for row in rows {
            values.extend(bytes_to_f32(&row)?);
        }
        (values, returned)
    };
    let mut rerank_scratch = ExactSearchScratch::new(10);
    let mut reranked = Vec::with_capacity(10);
    exact_rerank_candidates_into(
        &slab,
        &ids,
        directory.dimension as usize,
        query,
        &candidate_hits,
        10,
        &mut rerank_scratch,
        &mut reranked,
    )?;
    let result = AcquisitionResult {
        rows: reranked.iter().map(|hit| sorted_rows[hit.row]).collect(),
        score_bits: reranked.iter().map(|hit| hit.score.to_bits()).collect(),
        bytes_returned: returned_bytes,
    };
    times.push(elapsed_us(started));
    Ok(result)
}

fn bytes_to_f32(bytes: &[u8]) -> Result<Vec<f32>, Box<dyn std::error::Error>> {
    if !bytes.len().is_multiple_of(4) {
        return Err("selected exact vector bytes are not f32 aligned in length".into());
    }
    Ok(bytes
        .chunks_exact(4)
        .map(|chunk| f32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]))
        .collect())
}

fn sorted_unique_rows(rows: &[usize]) -> Result<Vec<usize>, Box<dyn std::error::Error>> {
    let mut sorted = rows.to_vec();
    sorted.sort_unstable();
    if sorted.windows(2).any(|pair| pair[0] == pair[1]) {
        return Err("approximate candidate list contains a duplicate row".into());
    }
    Ok(sorted)
}

fn load_directory(
    database: &Database,
    geometry: &GeometryData,
    allow_historical: bool,
) -> Result<IntegrityDirectory, Box<dyn std::error::Error>> {
    let directory_revision = database.get_revision(&directory_ref(geometry))?;
    if Sha256::digest(&directory_revision.payload).as_slice() != directory_revision.payload_digest {
        return Err("integrity-directory digest invalid".into());
    }
    let directory = IntegrityDirectory::decode(&directory_revision.payload)?;
    let exact_meta = database.get_revision_metadata(&exact_ref(geometry))?;
    validate_directory_bindings(
        &directory,
        &exact_ref(geometry),
        &generation_ref(geometry),
        &exact_meta.payload_digest,
        exact_meta.payload_length,
        &exact_meta.format_id,
    )?;
    let generation_head = database
        .get_resource(&directory.generation.resource_id)?
        .ok_or("directory generation head missing")?;
    if generation_head.current_revision_id != directory.generation.revision_id && !allow_historical
    {
        return Err(
            DatabaseError::GenerationNotCurrent(directory.generation.resource_id.clone()).into(),
        );
    }
    Ok(directory)
}

fn validate_directory_bindings(
    directory: &IntegrityDirectory,
    expected_exact: &RevisionRef,
    expected_generation: &RevisionRef,
    exact_digest: &[u8; 32],
    exact_length: u64,
    exact_format: &str,
) -> Result<(), Box<dyn std::error::Error>> {
    if &directory.exact != expected_exact
        || &directory.generation != expected_generation
        || &directory.exact_sha256 != exact_digest
        || directory.exact_length != exact_length
        || exact_format != EXACT_FORMAT
        || directory.row_digests.is_empty()
        || directory.dimension == 0
    {
        return Err(
            "integrity directory does not bind the requested generation and exact payload".into(),
        );
    }
    Ok(())
}

impl IntegrityDirectory {
    #[allow(clippy::too_many_arguments)] // Mirrors the exact-page identity and layout contract.
    fn build(
        exact: &RevisionRef,
        generation: &RevisionRef,
        exact_sha256: &str,
        exact_length: u64,
        vector_offset: u64,
        dimension: u32,
        row_count: usize,
        exact_bytes: &[u8],
    ) -> Result<Self, Box<dyn std::error::Error>> {
        let exact_sha256 = parse_hex_32(exact_sha256)?;
        let row_bytes = usize::try_from(dimension)?
            .checked_mul(4)
            .ok_or("vector row byte size overflow")?;
        let mut row_digests = Vec::with_capacity(row_count);
        for row in 0..row_count {
            let start = usize::try_from(vector_offset)?
                .checked_add(row.checked_mul(row_bytes).ok_or("row offset overflow")?)
                .ok_or("row offset overflow")?;
            let end = start.checked_add(row_bytes).ok_or("row end overflow")?;
            let bytes = exact_bytes
                .get(start..end)
                .ok_or("vector row outside exact page")?;
            row_digests.push(Sha256::digest(bytes).into());
        }
        Ok(Self {
            exact: exact.clone(),
            generation: generation.clone(),
            exact_sha256,
            exact_length,
            vector_offset,
            dimension,
            row_digests,
        })
    }

    fn encode(&self) -> Result<Vec<u8>, Box<dyn std::error::Error>> {
        let strings = [
            self.exact.resource_id.as_str(),
            self.exact.revision_id.as_str(),
            self.generation.resource_id.as_str(),
            self.generation.revision_id.as_str(),
        ];
        let mut output = Vec::with_capacity(self.encoded_len());
        output.extend_from_slice(DIRECTORY_MAGIC);
        output.extend_from_slice(&DIRECTORY_VERSION.to_le_bytes());
        output.extend_from_slice(&self.dimension.to_le_bytes());
        output.extend_from_slice(&(self.row_digests.len() as u64).to_le_bytes());
        output.extend_from_slice(&self.exact_length.to_le_bytes());
        output.extend_from_slice(&self.vector_offset.to_le_bytes());
        output.extend_from_slice(&self.exact_sha256);
        for value in strings {
            let bytes = value.as_bytes();
            let len =
                u16::try_from(bytes.len()).map_err(|_| "directory identity string too long")?;
            output.extend_from_slice(&len.to_le_bytes());
        }
        for value in strings {
            output.extend_from_slice(value.as_bytes());
        }
        for digest in &self.row_digests {
            output.extend_from_slice(digest);
        }
        if output.len() != self.encoded_len() {
            return Err("integrity directory encoded length mismatch".into());
        }
        Ok(output)
    }

    fn decode(bytes: &[u8]) -> Result<Self, Box<dyn std::error::Error>> {
        let mut cursor = Cursor { bytes, offset: 0 };
        if cursor.take(8)? != DIRECTORY_MAGIC {
            return Err("integrity directory magic mismatch".into());
        }
        if cursor.u32()? != DIRECTORY_VERSION {
            return Err("unsupported integrity directory version".into());
        }
        let dimension = cursor.u32()?;
        let row_count = usize::try_from(cursor.u64()?)?;
        let exact_length = cursor.u64()?;
        let vector_offset = cursor.u64()?;
        let exact_sha256 = cursor.take(32)?.try_into()?;
        let lengths = [cursor.u16()?, cursor.u16()?, cursor.u16()?, cursor.u16()?];
        let mut strings = Vec::with_capacity(4);
        for len in lengths {
            strings.push(std::str::from_utf8(cursor.take(usize::from(len))?)?.to_owned());
        }
        let exact = RevisionRef::new(strings[0].clone(), strings[1].clone());
        let generation = RevisionRef::new(strings[2].clone(), strings[3].clone());
        let expected_digest_bytes = row_count
            .checked_mul(32)
            .ok_or("directory length overflow")?;
        if cursor.remaining() != expected_digest_bytes {
            return Err("integrity directory digest table length mismatch".into());
        }
        let mut row_digests = Vec::with_capacity(row_count);
        for _ in 0..row_count {
            row_digests.push(cursor.take(32)?.try_into()?);
        }
        Ok(Self {
            exact,
            generation,
            exact_sha256,
            exact_length,
            vector_offset,
            dimension,
            row_digests,
        })
    }

    fn encoded_len(&self) -> usize {
        80 + self.exact.resource_id.len()
            + self.exact.revision_id.len()
            + self.generation.resource_id.len()
            + self.generation.revision_id.len()
            + self.row_digests.len() * 32
    }

    fn resident_bytes(&self) -> u64 {
        (std::mem::size_of::<Self>()
            + self.row_digests.capacity() * 32
            + self.exact.resource_id.capacity()
            + self.exact.revision_id.capacity()
            + self.generation.resource_id.capacity()
            + self.generation.revision_id.capacity()) as u64
    }
}

struct Cursor<'a> {
    bytes: &'a [u8],
    offset: usize,
}

impl Cursor<'_> {
    fn take(&mut self, count: usize) -> Result<&[u8], Box<dyn std::error::Error>> {
        let end = self
            .offset
            .checked_add(count)
            .ok_or("directory offset overflow")?;
        let slice = self
            .bytes
            .get(self.offset..end)
            .ok_or("truncated integrity directory")?;
        self.offset = end;
        Ok(slice)
    }
    fn u16(&mut self) -> Result<u16, Box<dyn std::error::Error>> {
        Ok(u16::from_le_bytes(self.take(2)?.try_into()?))
    }
    fn u32(&mut self) -> Result<u32, Box<dyn std::error::Error>> {
        Ok(u32::from_le_bytes(self.take(4)?.try_into()?))
    }
    fn u64(&mut self) -> Result<u64, Box<dyn std::error::Error>> {
        Ok(u64::from_le_bytes(self.take(8)?.try_into()?))
    }
    fn remaining(&self) -> usize {
        self.bytes.len().saturating_sub(self.offset)
    }
}

fn parse_hex_32(text: &str) -> Result<[u8; 32], Box<dyn std::error::Error>> {
    if text.len() != 64 {
        return Err("expected 64 hexadecimal digest characters".into());
    }
    let mut output = [0_u8; 32];
    for (index, pair) in text.as_bytes().chunks_exact(2).enumerate() {
        let digit = |byte: u8| -> Result<u8, Box<dyn std::error::Error>> {
            match byte {
                b'0'..=b'9' => Ok(byte - b'0'),
                b'a'..=b'f' => Ok(byte - b'a' + 10),
                b'A'..=b'F' => Ok(byte - b'A' + 10),
                _ => Err("invalid hex digest".into()),
            }
        };
        output[index] = (digit(pair[0])? << 4) | digit(pair[1])?;
    }
    Ok(output)
}

fn exact_ref(geometry: &GeometryData) -> RevisionRef {
    RevisionRef::new(
        format!("ii02c:exact:{}", geometry.name),
        format!("exact-{}-v1", geometry.name),
    )
}

fn generation_ref(geometry: &GeometryData) -> RevisionRef {
    RevisionRef::new(
        format!("ii02c:generation:{}", geometry.name),
        format!("generation-{}-v1", geometry.name),
    )
}

fn directory_ref(geometry: &GeometryData) -> RevisionRef {
    RevisionRef::new(
        format!("ii02c:integrity-directory:{}", geometry.name),
        format!("directory-{}-v1", geometry.name),
    )
}

fn control(id: &str, pass: bool, detail: &str) -> IntegrityControl {
    IntegrityControl {
        id: id.into(),
        status: if pass { "PASS" } else { "FAIL" }.into(),
        detail: detail.into(),
    }
}

fn elapsed_us(start: Instant) -> f64 {
    start.elapsed().as_secs_f64() * 1_000_000.0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn directory_roundtrip_and_truncation_refusal() {
        let directory = IntegrityDirectory {
            exact: RevisionRef::new("exact", "v1"),
            generation: RevisionRef::new("gen", "v2"),
            exact_sha256: [7; 32],
            exact_length: 999,
            vector_offset: 123,
            dimension: 768,
            row_digests: vec![[1; 32], [2; 32]],
        };
        let bytes = directory.encode().expect("encode");
        assert_eq!(
            IntegrityDirectory::decode(&bytes)
                .expect("decode")
                .row_digests,
            directory.row_digests
        );
        assert!(IntegrityDirectory::decode(&bytes[..bytes.len() - 1]).is_err());
    }
}
