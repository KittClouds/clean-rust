use std::path::Path;
use std::time::Instant;

use memory_ascent_bc1::{
    ChangeSet, Database, DatabaseError, RelationInput, RelationKind, ResourceMutation,
    RevisionInput, RevisionRef,
};
use phoenix_turboquant_owned::{
    ArtifactAuthority, SearchHit, SearchKernel, SearchScratch, VerifiedQuantizedIndex,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::integrity::IntegrityReceipt;
use crate::model::{CandidatePoint, GeometryData, PrecisionReceipt, TimingSummary, timing_summary};

const PASSPORT_FORMAT: &str = "application/vnd.memory-ascent.vector-passport.v1+json";
const QUANTIZED_FORMAT: &str = "application/vnd.phoenix.turboquant.phxtq001";
const PASSPORT_REVISION: &str = "passport-v1";
const SEARCH_DEPTH: usize = 128;
const SESSION_QUERIES: usize = 64;

#[derive(Clone, Debug, Serialize)]
pub struct RetentionReceipt {
    pub schema: String,
    pub status: String,
    pub compressed_only_sqlite: CompressedOnlySummary,
    pub cases: Vec<CompressedCase>,
    pub policy_economics: Vec<PolicyEconomy>,
    pub memory_snapshots: Vec<MemorySnapshot>,
    pub capability_contract: Vec<Capability>,
    pub limitations: Vec<String>,
}

#[derive(Clone, Debug, Serialize)]
pub struct CompressedOnlySummary {
    pub database_payload_bytes: u64,
    pub database_file_bytes: u64,
    pub sqlite_database_bytes_before_close: u64,
    pub sqlite_wal_bytes_before_close: u64,
    pub wal_bytes_after_close: u64,
    pub passport_payload_bytes: u64,
    pub passport_artifact_copy_bytes: u64,
    pub quantized_payload_bytes: u64,
    pub resource_count: u64,
    pub revision_count: u64,
    pub idempotent_publication_replay_verified: bool,
    pub reopen_verified: bool,
    pub exact_backing_absent_cases: usize,
    pub exact_backing_absent_denominator: usize,
    pub metadata_activation: TimingSummary,
    pub publication_us: u64,
    pub reopen_us: u64,
    pub sqlite_integrity_check_passed: bool,
    pub backup_restore_parity: bool,
    pub backup_file_bytes: u64,
}

#[derive(Clone, Debug, Serialize)]
pub struct CompressedCase {
    pub geometry: String,
    pub bits: u8,
    pub rows: usize,
    pub dimension: usize,
    pub exact_payload_sha256_provenance_only: String,
    pub quantized_payload_sha256: String,
    pub exact_payload_bytes_not_retained: u64,
    pub quantized_payload_bytes_retained: u64,
    pub activation_us: u64,
    pub measured_searches: usize,
    pub searches_exactly_match_file_backed_trace: usize,
    pub searches_denominator: usize,
    pub p50_search_us: f64,
    pub p95_search_us: f64,
    pub session_cumulative_us: Vec<SessionCost>,
}

#[derive(Clone, Debug, Serialize)]
pub struct SessionCost {
    pub queries: usize,
    pub measured_search_session_us: u64,
    pub activation_plus_search_session_us: u64,
}

#[derive(Clone, Debug, Serialize)]
pub struct PolicyEconomy {
    pub geometry: String,
    pub bits: u8,
    pub exact_page_payload_bytes: u64,
    pub exact_numeric_slab_bytes: u64,
    pub quantized_payload_bytes: u64,
    pub integrity_directory_bytes: u64,
    pub r0_exact_persistent_bytes: u64,
    pub r1_compressed_persistent_bytes: u64,
    pub r2_exact_plus_compressed_persistent_bytes: u64,
    pub r3_exact_compressed_directory_persistent_bytes: u64,
    pub r0_exact_numeric_activation_bytes: u64,
    pub r1_quantized_artifact_activation_bytes: u64,
    pub r2_exact_plus_quantized_activation_bytes: u64,
    pub r3_selective_candidate_numeric_bytes_at_64: u64,
}

#[derive(Clone, Debug, Serialize)]
pub struct MemorySnapshot {
    pub phase: String,
    pub working_set_bytes: Option<u64>,
    pub private_bytes: Option<u64>,
    pub activated_quantized_payload_bytes: u64,
    pub interpretation: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct Capability {
    pub policy: String,
    pub approximate_retrieval: String,
    pub exact_candidate_refinement: String,
    pub complete_exact_scan: String,
    pub original_exact_vector_recovery: String,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
struct Passport {
    schema: String,
    policy: String,
    producer: String,
    exact_retained: bool,
    exact_refinement_available: bool,
    complete_exact_scan_available: bool,
    entries: Vec<PassportEntry>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
struct PassportEntry {
    geometry: String,
    bits: u8,
    resource: String,
    revision: String,
    rows: usize,
    dimension: usize,
    metric: String,
    exact_source_digest_provenance: String,
    quantized_payload_digest: String,
    authority: AuthorityPassport,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
struct AuthorityPassport {
    source_artifact_hash: String,
    generation_hash: String,
    source_set_hash: String,
    model_identity_hash: String,
    model_asset_hash: String,
    embedding_config_hash: String,
}

struct PreparedEntry {
    passport: PassportEntry,
    authority: ArtifactAuthority,
    payload: Option<Vec<u8>>,
    payload_bytes: u64,
    exact_ref: RevisionRef,
    quantized_ref: RevisionRef,
}

struct ActiveEntry {
    geometry_index: usize,
    width_index: usize,
    index: VerifiedQuantizedIndex,
}

pub fn run_retention_probe(
    repo_root: &Path,
    run_dir: &Path,
    geometries: &[GeometryData],
    precision: &PrecisionReceipt,
    integrity: &IntegrityReceipt,
) -> Result<RetentionReceipt, Box<dyn std::error::Error>> {
    if geometries.len() != 4 || precision.cases.len() != 8 {
        return Err(
            "retention probe requires four pinned geometries and eight precision cases".into(),
        );
    }
    let database_path = run_dir.join("compressed-only.sqlite");
    let backup_path = run_dir.join("compressed-only-backup.sqlite");
    let passport_path = run_dir.join("compressed-only-passport.json");
    if database_path.exists() || backup_path.exists() || passport_path.exists() {
        return Err("compressed-only output path already exists".into());
    }

    let mut prepared = Vec::with_capacity(geometries.len() * 2);
    let mut passport_entries = Vec::with_capacity(geometries.len() * 2);
    for geometry in geometries {
        for width_index in 0..2 {
            let bits = if width_index == 0 { 2 } else { 4 };
            let path = &geometry.quantized_paths[width_index];
            let index = VerifiedQuantizedIndex::open(path)?;
            if index.bits() != bits
                || index.len() != geometry.rows.len()
                || index.dimension() != 768
            {
                return Err(format!(
                    "pinned quantized geometry mismatch: {} Q{bits}",
                    geometry.name
                )
                .into());
            }
            let payload = std::fs::read(path)?;
            let digest = format!("{:x}", Sha256::digest(&payload));
            if digest != geometry.quantized_sha256[width_index] {
                return Err(format!(
                    "quantized bytes changed during compressed-only preparation: {} Q{bits}",
                    geometry.name
                )
                .into());
            }
            let authority = index.header().authority;
            let quantized_ref = quantized_ref(&geometry.name, bits);
            let exact_ref = exact_ref(&geometry.name);
            let entry = PassportEntry {
                geometry: geometry.name.clone(),
                bits,
                resource: quantized_ref.resource_id.clone(),
                revision: quantized_ref.revision_id.clone(),
                rows: geometry.rows.len(),
                dimension: 768,
                metric: "inner_product_f32".into(),
                exact_source_digest_provenance: geometry.exact_payload_sha256.clone(),
                quantized_payload_digest: digest,
                authority: authority_passport(authority),
            };
            passport_entries.push(entry.clone());
            prepared.push(PreparedEntry {
                passport: entry,
                authority,
                payload_bytes: payload.len() as u64,
                payload: Some(payload),
                exact_ref,
                quantized_ref,
            });
        }
    }

    let passport = Passport {
        schema: "memory-ascent/ii-02c/compressed-only-passport/v1".into(),
        policy: "R1_COMPRESSED_ONLY".into(),
        producer: "pinned PHXTQ001 existing TurboQuant artifact; no model runtime".into(),
        exact_retained: false,
        exact_refinement_available: false,
        complete_exact_scan_available: false,
        entries: passport_entries,
    };
    let passport_payload = serde_json::to_vec_pretty(&passport)?;
    std::fs::write(&passport_path, &passport_payload)?;

    let mut resources = Vec::with_capacity(prepared.len() + 1);
    resources.push(ResourceMutation {
        resource_id: "ii02c:compressed-only:passport".into(),
        expected_current: None,
        revision: RevisionInput {
            revision_id: PASSPORT_REVISION.into(),
            format_id: PASSPORT_FORMAT.into(),
            schema_id: "memory-ascent/ii-02c/compressed-only-passport/v1".into(),
            payload: passport_payload.clone(),
        },
    });
    for entry in &mut prepared {
        resources.push(ResourceMutation {
            resource_id: entry.quantized_ref.resource_id.clone(),
            expected_current: None,
            revision: RevisionInput {
                revision_id: entry.quantized_ref.revision_id.clone(),
                format_id: QUANTIZED_FORMAT.into(),
                schema_id: "PHXTQ001/v1".into(),
                payload: entry
                    .payload
                    .take()
                    .ok_or("quantized source buffer was already consumed")?,
            },
        });
    }
    let relations = prepared
        .iter()
        .map(|entry| RelationInput {
            relation_id: format!(
                "ii02c:compressed-only:{}:q{}:passport",
                entry.passport.geometry, entry.passport.bits
            ),
            kind: RelationKind::DependsOn,
            from: entry.quantized_ref.clone(),
            to: passport_ref(),
        })
        .collect();
    let change = ChangeSet {
        commit_id: "ii02c:compressed-only:publish-v1".into(),
        idempotency_key: "ii02c:compressed-only:publish-v1".into(),
        resources,
        relations,
    };

    let mut database = Database::open(&database_path)?;
    let publish_started = Instant::now();
    let publish_receipt = database.apply_change(&change)?;
    let publication_us = elapsed_us(publish_started);
    if publish_receipt.resources_changed != prepared.len() + 1
        || publish_receipt.revisions_created != prepared.len() + 1
    {
        return Err("compressed-only publication did not commit the complete candidate".into());
    }
    let counts_before_replay = database.counts()?;
    let replay = database.apply_change(&change)?;
    let counts_after_replay = database.counts()?;
    if !replay.replayed || counts_before_replay != counts_after_replay {
        return Err("compressed-only publication retry was not idempotent".into());
    }
    drop(change);
    let database_counts = counts_after_replay;
    if database_counts.resources as usize != prepared.len() + 1
        || database_counts.revisions as usize != prepared.len() + 1
        || database_counts.relations as usize != prepared.len()
    {
        return Err("compressed-only database contains unexpected persistent records".into());
    }
    let database_payload_bytes = prepared
        .iter()
        .map(|entry| entry.payload_bytes)
        .sum::<u64>()
        + passport_payload.len() as u64;
    let footprint_before_close = database.persistent_footprint();
    database.create_backup(&backup_path)?;
    let integrity_report = database.integrity_check()?;
    let sqlite_integrity_check_passed = integrity_report.is_ok();
    if !sqlite_integrity_check_passed {
        return Err(
            format!("compressed-only SQLite integrity check failed: {integrity_report:?}").into(),
        );
    }
    drop(database);

    let reopen_started = Instant::now();
    let database = Database::open(&database_path)?;
    let metadata_started = Instant::now();
    let passport_revision = database.get_revision(&passport_ref())?;
    if Sha256::digest(&passport_revision.payload).as_slice() != passport_revision.payload_digest
        || passport_revision.payload != passport_payload
    {
        return Err("compressed-only passport failed reopen verification".into());
    }
    let reopened_passport: Passport = serde_json::from_slice(&passport_revision.payload)?;
    if reopened_passport.entries.len() != prepared.len()
        || reopened_passport.exact_retained
        || reopened_passport.exact_refinement_available
    {
        return Err("reopened passport changed the compressed-only capability contract".into());
    }
    let metadata_activation = timing_summary(&[elapsed_us(metadata_started) as f64]);
    let mut exact_absent = 0_usize;
    for entry in &prepared {
        if database
            .get_resource(&entry.exact_ref.resource_id)?
            .is_none()
            && matches!(
                database.get_revision_metadata(&entry.exact_ref),
                Err(DatabaseError::RevisionNotFound { .. })
            )
        {
            exact_absent += 1;
        } else {
            return Err("exact backing unexpectedly exists in the compressed-only database".into());
        }
    }
    if exact_absent != prepared.len() {
        return Err("not all exact backing checks returned unavailable".into());
    }
    let reopen_us = elapsed_us(reopen_started);
    let memory_before_activation = crate::memory::snapshot(
        "dormant_after_reopen",
        0,
        "Whole-process sample after the compressed-only database reopened and source buffers were released; precision traces remain resident.",
    );

    let mut cases = Vec::with_capacity(prepared.len());
    let mut active = Vec::with_capacity(prepared.len());
    let mut total_activated_bytes = 0_u64;
    for prepared_entry in &prepared {
        let geometry_index = geometries
            .iter()
            .position(|geometry| geometry.name == prepared_entry.passport.geometry)
            .ok_or("compressed-only geometry mapping missing")?;
        let geometry = &geometries[geometry_index];
        let width_index = if prepared_entry.passport.bits == 2 {
            0
        } else {
            1
        };
        let activation_started = Instant::now();
        let revision = database.get_revision(&prepared_entry.quantized_ref)?;
        if revision.format_id != QUANTIZED_FORMAT
            || revision.schema_id != "PHXTQ001/v1"
            || revision.payload.len() as u64 != geometry.quantized_bytes[width_index]
            || format!("{:x}", Sha256::digest(&revision.payload))
                != prepared_entry.passport.quantized_payload_digest
        {
            return Err("SQLite quantized payload failed external digest/format validation".into());
        }
        let index = VerifiedQuantizedIndex::open_owned_bytes(
            &revision.payload,
            Some(prepared_entry.authority),
        )?;
        drop(revision);
        if index.bits() != prepared_entry.passport.bits
            || index.len() != geometry.rows.len()
            || index.dimension() != 768
        {
            return Err("owned compressed activation changed the pinned shape".into());
        }
        let activation_us = elapsed_us(activation_started);
        total_activated_bytes += prepared_entry.payload_bytes;

        let mut scratch = SearchScratch::new(768, SEARCH_DEPTH);
        let mut output = Vec::with_capacity(SEARCH_DEPTH);
        let width_trace_index = width_index;
        let first_query = geometry
            .queries
            .first()
            .ok_or("precision query trace missing")?;
        index.search_into(
            &first_query.query,
            SEARCH_DEPTH,
            SearchKernel::Auto,
            &mut scratch,
            &mut output,
        )?;
        if !matches_trace(&output, &first_query.widths[width_trace_index].points) {
            return Err("owned compressed warm-up differs from pinned file-backed trace".into());
        }

        let session_started = Instant::now();
        let mut search_times = Vec::with_capacity(SESSION_QUERIES);
        let mut matched = 0_usize;
        let mut session_costs = Vec::with_capacity(3);
        for query_index in 0..SESSION_QUERIES {
            let trace_index = query_index % geometry.queries.len();
            let query = &geometry.queries[trace_index];
            let started = Instant::now();
            index.search_into(
                &query.query,
                SEARCH_DEPTH,
                SearchKernel::Auto,
                &mut scratch,
                &mut output,
            )?;
            search_times.push(elapsed_us(started) as f64);
            matched += usize::from(matches_trace(
                &output,
                &query.widths[width_trace_index].points,
            ));
            if matches!(query_index + 1, 1 | 16 | 64) {
                let search_session_us = elapsed_us(session_started);
                session_costs.push(SessionCost {
                    queries: query_index + 1,
                    measured_search_session_us: search_session_us,
                    activation_plus_search_session_us: activation_us + search_session_us,
                });
            }
        }
        if matched != SESSION_QUERIES {
            return Err(format!(
                "owned compressed search parity failed for {} Q{}: {matched}/{SESSION_QUERIES}",
                geometry.name, prepared_entry.passport.bits
            )
            .into());
        }
        cases.push(CompressedCase {
            geometry: geometry.name.clone(),
            bits: prepared_entry.passport.bits,
            rows: geometry.rows.len(),
            dimension: 768,
            exact_payload_sha256_provenance_only: geometry.exact_payload_sha256.clone(),
            quantized_payload_sha256: prepared_entry.passport.quantized_payload_digest.clone(),
            exact_payload_bytes_not_retained: geometry.exact_bytes,
            quantized_payload_bytes_retained: prepared_entry.payload_bytes,
            activation_us,
            measured_searches: SESSION_QUERIES,
            searches_exactly_match_file_backed_trace: matched,
            searches_denominator: SESSION_QUERIES,
            p50_search_us: timing_summary(&search_times).p50_us,
            p95_search_us: timing_summary(&search_times).p95_us,
            session_cumulative_us: session_costs,
        });
        active.push(ActiveEntry {
            geometry_index,
            width_index,
            index,
        });
    }
    let memory_after_one_or_more_activation = crate::memory::snapshot(
        "after_all_quantized_activations",
        total_activated_bytes,
        "Whole-process sample while all eight verified owned indexes remain resident; payload byte count excludes kernel tables and allocator overhead.",
    );

    for active_entry in &active {
        let geometry = &geometries[active_entry.geometry_index];
        let query = geometry
            .queries
            .first()
            .ok_or("query trace missing at active replay")?;
        let mut scratch = SearchScratch::new(768, SEARCH_DEPTH);
        let mut output = Vec::with_capacity(SEARCH_DEPTH);
        active_entry.index.search_into(
            &query.query,
            SEARCH_DEPTH,
            SearchKernel::Auto,
            &mut scratch,
            &mut output,
        )?;
        if !matches_trace(&output, &query.widths[active_entry.width_index].points) {
            return Err("retained activation changed its deterministic search result".into());
        }
    }
    drop(active);
    let memory_after_retirement = crate::memory::snapshot(
        "after_index_retirement",
        0,
        "Whole-process sample after dropping owned indexes; allocator and OS working-set release is not guaranteed.",
    );

    let restored_path = run_dir.join("compressed-only-restored.sqlite");
    if restored_path.exists() {
        return Err("compressed-only restore destination already exists".into());
    }
    Database::open(&backup_path)?.create_backup(&restored_path)?;
    let restored = Database::open(&restored_path)?;
    let restored_passport = restored.get_revision(&passport_ref())?;
    let backup_restore_parity = restored_passport.payload == passport_payload
        && prepared.iter().all(|entry| {
            restored
                .get_revision(&entry.quantized_ref)
                .is_ok_and(|revision| {
                    format!("{:x}", Sha256::digest(&revision.payload))
                        == entry.passport.quantized_payload_digest
                })
        });
    if !backup_restore_parity {
        return Err("compressed-only SQLite backup restore changed payload identities".into());
    }
    let restored_check = restored.integrity_check()?;
    if !restored_check.is_ok() {
        return Err("restored compressed-only database failed SQLite integrity checks".into());
    }
    drop(restored);
    let backup_file_bytes = std::fs::metadata(&backup_path)?.len();
    let database_file_bytes = std::fs::metadata(&database_path)?.len();
    let wal_after_close = std::fs::metadata(database_path.with_extension("sqlite-wal"))
        .map(|metadata| metadata.len())
        .unwrap_or(0);
    let passport_file_bytes = std::fs::metadata(&passport_path)?.len();

    let policy_economics = build_policy_economics(geometries, integrity);
    let status = if exact_absent == prepared.len()
        && cases
            .iter()
            .all(|case| case.searches_exactly_match_file_backed_trace == case.searches_denominator)
        && backup_restore_parity
    {
        "PASS"
    } else {
        "PARTIAL"
    };
    let _ = repo_root;
    Ok(RetentionReceipt {
        schema: "memory-ascent-ii-02c-retention-receipt/v1".into(),
        status: status.into(),
        compressed_only_sqlite: CompressedOnlySummary {
            database_payload_bytes,
            database_file_bytes,
            sqlite_database_bytes_before_close: footprint_before_close.database_bytes,
            sqlite_wal_bytes_before_close: footprint_before_close.wal_bytes,
            wal_bytes_after_close: wal_after_close,
            passport_payload_bytes: passport_payload.len() as u64,
            passport_artifact_copy_bytes: passport_file_bytes,
            quantized_payload_bytes: prepared.iter().map(|entry| entry.payload_bytes).sum(),
            resource_count: database_counts.resources,
            revision_count: database_counts.revisions,
            idempotent_publication_replay_verified: true,
            reopen_verified: true,
            exact_backing_absent_cases: exact_absent,
            exact_backing_absent_denominator: prepared.len(),
            metadata_activation,
            publication_us,
            reopen_us,
            sqlite_integrity_check_passed,
            backup_restore_parity,
            backup_file_bytes,
        },
        cases,
        policy_economics,
        memory_snapshots: vec![
            memory_before_activation,
            memory_after_one_or_more_activation,
            memory_after_retirement,
        ],
        capability_contract: vec![
            Capability {
                policy: "R0_EXACT".into(),
                approximate_retrieval: "Available only if a separate quantized representation is retained".into(),
                exact_candidate_refinement: "Supported when exact representation is available".into(),
                complete_exact_scan: "Supported when exact representation is available".into(),
                original_exact_vector_recovery: "Supported from exact backing".into(),
            },
            Capability {
                policy: "R1_COMPRESSED_ONLY".into(),
                approximate_retrieval: "Supported and replayed from SQLite after reopen".into(),
                exact_candidate_refinement: "Unavailable; exact backing absent and operation must refuse".into(),
                complete_exact_scan: "Unavailable".into(),
                original_exact_vector_recovery: "Not established by provenance digest".into(),
            },
            Capability {
                policy: "R2_RESIDENT_REFINEMENT".into(),
                approximate_retrieval: "Supported".into(),
                exact_candidate_refinement: "Supported with complete exact activation".into(),
                complete_exact_scan: "Supported".into(),
                original_exact_vector_recovery: "Supported from exact backing".into(),
            },
            Capability {
                policy: "R3_SELECTIVE_REFINEMENT".into(),
                approximate_retrieval: "Supported".into(),
                exact_candidate_refinement: "Supported for acquired, independently verified ranges".into(),
                complete_exact_scan: "Requires an explicit full audit or full exact activation".into(),
                original_exact_vector_recovery: "Supported only while exact backing remains available".into(),
            },
        ],
        limitations: vec![
            "Compressed-only parity is numerical candidate-search parity on four synthetic II-02A geometries, not semantic retrieval quality.".into(),
            "The exact source digest is retained as provenance; it does not reconstruct or provide exact numerical vectors.".into(),
            "The SQLite compressed-only run is isolated synthetic evidence. Existing II-02A/II-02B exact payloads were not deleted or compacted.".into(),
            "Memory snapshots are whole-process Windows working-set/private-byte samples. They do not isolate allocator traffic, OS cache, or physical I/O.".into(),
            "Owned quantized activation performs an aligned copy; SQLite read bytes and that owned representation coexist transiently during activation.".into(),
            "Policy byte totals compare payloads and exclude SQLite page/WAL overhead, shared historical revisions, backups, passports and unrelated metadata unless separately reported.".into(),
            "R3 candidate bytes use the measured 64-row numerical slab from C0; this does not establish full exact-scan capability through selective reads.".into(),
        ],
    })
}

fn build_policy_economics(
    geometries: &[GeometryData],
    integrity: &IntegrityReceipt,
) -> Vec<PolicyEconomy> {
    let directory_bytes = integrity.directory_bytes_per_generation;
    geometries
        .iter()
        .flat_map(|geometry| {
            (0..2).map(move |width_index| {
                let quantized = geometry.quantized_bytes[width_index];
                let exact_page = geometry.exact_bytes;
                PolicyEconomy {
                    geometry: geometry.name.clone(),
                    bits: if width_index == 0 { 2 } else { 4 },
                    exact_page_payload_bytes: exact_page,
                    exact_numeric_slab_bytes: geometry.vector_bytes,
                    quantized_payload_bytes: quantized,
                    integrity_directory_bytes: directory_bytes,
                    r0_exact_persistent_bytes: exact_page,
                    r1_compressed_persistent_bytes: quantized,
                    r2_exact_plus_compressed_persistent_bytes: exact_page + quantized,
                    r3_exact_compressed_directory_persistent_bytes: exact_page
                        + quantized
                        + directory_bytes,
                    r0_exact_numeric_activation_bytes: geometry.vector_bytes,
                    r1_quantized_artifact_activation_bytes: quantized,
                    r2_exact_plus_quantized_activation_bytes: geometry.vector_bytes + quantized,
                    r3_selective_candidate_numeric_bytes_at_64: integrity.max_candidate_slab_bytes,
                }
            })
        })
        .collect()
}

fn quantized_ref(geometry: &str, bits: u8) -> RevisionRef {
    RevisionRef::new(
        format!("ii02c:compressed-only:{geometry}:q{bits}"),
        format!("q{bits}-{geometry}-v1"),
    )
}

fn exact_ref(geometry: &str) -> RevisionRef {
    RevisionRef::new(
        format!("ii02c:compressed-only:{geometry}:exact"),
        format!("exact-{geometry}-v1"),
    )
}

fn passport_ref() -> RevisionRef {
    RevisionRef::new("ii02c:compressed-only:passport", PASSPORT_REVISION)
}

fn authority_passport(authority: ArtifactAuthority) -> AuthorityPassport {
    AuthorityPassport {
        source_artifact_hash: hex(&authority.source_artifact_hash),
        generation_hash: hex(&authority.generation_hash),
        source_set_hash: hex(&authority.source_set_hash),
        model_identity_hash: hex(&authority.model_identity_hash),
        model_asset_hash: hex(&authority.model_asset_hash),
        embedding_config_hash: hex(&authority.embedding_config_hash),
    }
}

fn hex(bytes: &[u8]) -> String {
    const DIGITS: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        output.push(DIGITS[(byte >> 4) as usize] as char);
        output.push(DIGITS[(byte & 0x0f) as usize] as char);
    }
    output
}

fn matches_trace(actual: &[SearchHit], expected: &[CandidatePoint]) -> bool {
    actual.len() == expected.len()
        && actual.iter().zip(expected).all(|(actual, expected)| {
            actual.row == expected.row
                && actual.subject_id == expected.subject_id
                && actual.score.to_bits() == expected.score_bits
        })
}

fn elapsed_us(started: Instant) -> u64 {
    started.elapsed().as_micros().min(u128::from(u64::MAX)) as u64
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn authority_passport_is_fixed_width_lower_hex() {
        let authority = ArtifactAuthority::synthetic(b"ii02c-test");
        let encoded = authority_passport(authority);
        assert_eq!(encoded.source_artifact_hash.len(), 64);
        assert!(
            encoded
                .source_artifact_hash
                .bytes()
                .all(|byte| byte.is_ascii_hexdigit() && !byte.is_ascii_uppercase())
        );
    }

    #[test]
    fn candidate_trace_requires_exact_order_and_score_bits() {
        let expected = [
            CandidatePoint {
                row: 4,
                subject_id: 40,
                score_bits: 0x3f80_0000,
            },
            CandidatePoint {
                row: 2,
                subject_id: 20,
                score_bits: 0x3f00_0000,
            },
        ];
        let actual = [
            SearchHit {
                row: 4,
                subject_id: 40,
                score: 1.0,
            },
            SearchHit {
                row: 2,
                subject_id: 20,
                score: 0.5,
            },
        ];
        assert!(matches_trace(&actual, &expected));
        let reversed = [actual[1], actual[0]];
        assert!(!matches_trace(&reversed, &expected));
    }
}
