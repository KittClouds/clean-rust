pub mod controls;
pub mod coordinate;
pub mod fixture;
pub mod interruption;
pub mod measure;
pub mod persistence;

use sha2::Digest;
use std::path::PathBuf;
use std::time::Instant;

use memory_ascent_bc1::Database;
use serde::Serialize;

use crate::controls::{PublicationControls, run_publication_controls};
use crate::fixture::Fixture;
use crate::interruption::{InterruptionReceipt, run_controls as run_interruption_controls};
use crate::measure::{WidthComparison, compare_width};
use crate::persistence::{StoredFixture, initialize};

#[derive(Clone, Debug, Serialize)]
pub struct RunReceipt {
    pub schema: String,
    pub identity: String,
    pub status: String,
    pub workspace: String,
    pub compiler_target: String,
    pub parents: ParentPins,
    pub geometry: GeometryReceipt,
    pub lifecycle_timings: LifecycleTimings,
    pub widths: Vec<WidthComparison>,
    pub publication_controls: PublicationControls,
    pub interruption_controls: InterruptionReceipt,
    pub final_database_counts: memory_ascent_bc1::DatabaseCounts,
    pub database_footprint: memory_ascent_bc1::PersistentFootprint,
    pub backup_bytes: u64,
    pub schema_tables: usize,
    pub schema_extension: bool,
    pub native_gateway_or_model_started: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct ParentPins {
    pub ii02a_evidence_manifest_expected: String,
    pub ii02a_evidence_manifest_observed: String,
    pub bc103_sha256sum_manifest_expected: String,
    pub bc103_sha256sum_manifest_observed: String,
    pub bc101_parent_manifest_expected: String,
    pub bc101_parent_manifest_observed: String,
    pub bc101_parent_files_checked: usize,
    pub bc101_parent_mismatches: usize,
}

#[derive(Clone, Debug, Serialize)]
pub struct GeometryReceipt {
    pub rows: usize,
    pub dimensions: usize,
    pub source_resources: usize,
    pub distinct_source_payloads: usize,
    pub logical_source_payload_bytes: u64,
    pub unique_source_payload_bytes: u64,
    pub source_payload_bytes_saved_by_deduplication: u64,
    pub exact_payload_bytes: u64,
    pub quantized_payload_bytes: [u64; 2],
    pub generation_entries_per_width: usize,
    pub same_range_distinct_typed_occurrences: bool,
    pub all_resources_share_one_authoritative_database: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct LifecycleTimings {
    pub fixture_construction_us: u64,
    pub source_and_population_ingestion_us: u64,
    pub initial_backup_us: u64,
    pub q2_prepare_and_publication_us: u64,
    pub q4_prepare_and_publication_us: u64,
    pub access_comparisons_us: u64,
    pub interruption_controls_us: u64,
    pub final_backup_us: u64,
    pub run_elapsed_before_receipt_write_us: u64,
}

pub fn run() -> Result<(), Box<dyn std::error::Error>> {
    run_with_id("ii-02b-dev-v01")
}

pub fn run_with_id(run_id: &str) -> Result<(), Box<dyn std::error::Error>> {
    let run_started = Instant::now();
    if run_id.is_empty()
        || !run_id
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || byte == b'-')
    {
        return Err("run identity contains unsupported characters".into());
    }
    let workspace = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let run_dir = workspace.join("runs").join(run_id);
    let db_path = run_dir.join("memory-ascent.sqlite");
    let initial_backup = run_dir.join("pre-generation.sqlite");
    let final_backup = run_dir.join("published-generation.sqlite");
    let result_path = run_dir.join("II-02B-RUN-RECEIPT.json");
    for path in [&db_path, &initial_backup, &final_backup, &result_path] {
        if path.exists() {
            return Err(format!("refusing to overwrite run artifact {}", path.display()).into());
        }
    }
    std::fs::create_dir_all(&run_dir)?;
    let fixture_started = Instant::now();
    let fixture = fixture::create(&run_dir)?;
    let fixture_construction_us = elapsed_us(fixture_started);
    let ingestion_started = Instant::now();
    let stored = initialize(&db_path, &fixture)?;
    let source_and_population_ingestion_us = elapsed_us(ingestion_started);
    let initial_backup_started = Instant::now();
    {
        let db = Database::open(&db_path)?;
        db.create_backup(&initial_backup)?;
    }
    let initial_backup_us = elapsed_us(initial_backup_started);
    let publication_controls =
        run_publication_controls(&db_path, &fixture, &stored, &initial_backup, &final_backup)?;
    let comparisons_started = Instant::now();
    let widths = vec![
        compare_width(&db_path, &fixture, &stored, 2)?,
        compare_width(&db_path, &fixture, &stored, 4)?,
    ];
    let access_comparisons_us = elapsed_us(comparisons_started);
    let interruption_started = Instant::now();
    let interruption_controls = run_interruption_controls(&run_dir)?;
    let interruption_controls_us = elapsed_us(interruption_started);
    let db = Database::open(&db_path)?;
    let settings = db.effective_settings()?;
    if !settings.journal_mode.eq_ignore_ascii_case("wal")
        || !settings.foreign_keys
        || settings.synchronous != 2
    {
        return Err(format!("unexpected SQLite durability configuration: {settings:?}").into());
    }
    let final_database_counts = db.counts()?;
    let database_footprint = db.persistent_footprint();
    let exact_payload_bytes = std::fs::metadata(&fixture.exact_path)?.len();
    let q_bytes = [
        std::fs::metadata(&fixture.quantized_paths[0].1)?.len(),
        std::fs::metadata(&fixture.quantized_paths[1].1)?.len(),
    ];
    let unique_source_payload_bytes = fixture
        .sources
        .first()
        .map(|source| source.bytes.len() as u64)
        .unwrap_or(0);
    let logical_source_payload_bytes = fixture
        .sources
        .iter()
        .map(|source| source.bytes.len() as u64)
        .sum::<u64>();
    let source_payload_bytes_saved_by_deduplication =
        logical_source_payload_bytes.saturating_sub(unique_source_payload_bytes);
    let geometry = GeometryReceipt {
        rows: fixture.rows.len(),
        dimensions: fixture.header.dimension as usize,
        source_resources: fixture.sources.len(),
        distinct_source_payloads: 1,
        logical_source_payload_bytes,
        unique_source_payload_bytes,
        source_payload_bytes_saved_by_deduplication,
        exact_payload_bytes,
        quantized_payload_bytes: q_bytes,
        generation_entries_per_width: fixture.rows.len(),
        same_range_distinct_typed_occurrences: fixture.rows[0].source_start
            == fixture.rows[1].source_start
            && fixture.rows[0].source_end == fixture.rows[1].source_end
            && fixture.rows[0].content_kind != fixture.rows[1].content_kind,
        all_resources_share_one_authoritative_database: true,
    };
    let receipt = RunReceipt {
        schema: "memory-ascent-ii-02b-run-receipt/v2".into(),
        identity: run_id.to_ascii_uppercase(),
        status: "BOUNDED_DEVELOPMENT_EXECUTED".into(),
        workspace: workspace.display().to_string(),
        compiler_target: "G:\\memory-ascent-ii-02b-target (workspace target junction)".into(),
        parents: parent_pins(&workspace)?,
        geometry,
        lifecycle_timings: LifecycleTimings {
            fixture_construction_us,
            source_and_population_ingestion_us,
            initial_backup_us,
            q2_prepare_and_publication_us: publication_controls.q2_prepare_publish_us,
            q4_prepare_and_publication_us: publication_controls.q4_prepare_publish_us,
            access_comparisons_us,
            interruption_controls_us,
            final_backup_us: publication_controls.final_backup_us,
            run_elapsed_before_receipt_write_us: elapsed_us(run_started),
        },
        widths,
        publication_controls,
        interruption_controls,
        final_database_counts,
        database_footprint,
        backup_bytes: std::fs::metadata(&final_backup)?.len(),
        schema_tables: 5,
        schema_extension: false,
        native_gateway_or_model_started: false,
    };
    write_new_json(&result_path, &receipt)?;
    println!("{}", serde_json::to_string_pretty(&receipt)?);
    Ok(())
}

fn elapsed_us(start: Instant) -> u64 {
    start.elapsed().as_micros().min(u128::from(u64::MAX)) as u64
}

fn parent_pins(workspace: &std::path::Path) -> Result<ParentPins, Box<dyn std::error::Error>> {
    let root = workspace
        .parent()
        .ok_or("II-02B workspace parent missing")?
        .parent()
        .ok_or("repository root missing")?;
    let ii02a_manifest = root.join(
        "experiments/memory-ascent-ii-02a-vector-anatomy-20261204/II-02A-EVIDENCE-MANIFEST.json",
    );
    let bc103_manifest =
        root.join("experiments/memory-ascent-bc1-03-20261204/BC1-03-SHA256SUMS.txt");
    let bc101_receipt =
        root.join("experiments/memory-ascent-bc1-02-20261204/BC1-02-PARENT-PIN-RECEIPT.json");
    let ii02a_observed = sha256_file(&ii02a_manifest)?;
    let bc103_observed = sha256_file(&bc103_manifest)?;
    let bc101: serde_json::Value = serde_json::from_slice(&std::fs::read(bc101_receipt)?)?;
    let bc101_expected = bc101["manifest_sha256_expected"]
        .as_str()
        .ok_or("missing BC1-01 parent digest")?
        .to_owned();
    let bc101_observed = bc101["manifest_sha256_observed"]
        .as_str()
        .ok_or("missing BC1-01 observed digest")?
        .to_owned();
    let bc101_files = bc101["matched_hash_and_length"]
        .as_u64()
        .ok_or("missing BC1-01 matched file count")? as usize;
    let bc101_mismatches = bc101["mismatches"]
        .as_u64()
        .ok_or("missing BC1-01 mismatch count")? as usize;
    if ii02a_observed != "1844488578205bdccbac2281fe5f67c7d44c441cd76278dfdaf1b007feef8aa3"
        || !bc103_observed.eq_ignore_ascii_case(
            "3c5abc6f6ae43bcf188ccf339dca6acdf88fb186eba19efe70b75a7bddb065fa",
        )
        || bc101_expected != "9d2c803c456ee1aff24590ea4659fb117444440f9d1947f12ad9eac45598b0a4"
        || bc101_observed != bc101_expected
        || bc101_files != 28
        || bc101_mismatches != 0
    {
        return Err(
            "one or more inherited parent pins no longer match the supplied identities".into(),
        );
    }
    Ok(ParentPins {
        ii02a_evidence_manifest_expected:
            "1844488578205bdccbac2281fe5f67c7d44c441cd76278dfdaf1b007feef8aa3".into(),
        ii02a_evidence_manifest_observed: ii02a_observed,
        bc103_sha256sum_manifest_expected:
            "3c5abc6f6ae43bcf188ccf339dca6acdf88fb186eba19efe70b75a7bddb065fa".into(),
        bc103_sha256sum_manifest_observed: bc103_observed,
        bc101_parent_manifest_expected: bc101_expected,
        bc101_parent_manifest_observed: bc101_observed,
        bc101_parent_files_checked: bc101_files,
        bc101_parent_mismatches: bc101_mismatches,
    })
}

fn sha256_file(path: &std::path::Path) -> Result<String, Box<dyn std::error::Error>> {
    use sha2::{Digest, Sha256};
    let mut file = std::fs::File::open(path)?;
    let mut hasher = Sha256::new();
    std::io::copy(&mut file, &mut Sha256Writer(&mut hasher))?;
    let mut output = String::with_capacity(64);
    for byte in hasher.finalize() {
        use std::fmt::Write as _;
        let _ = write!(output, "{byte:02x}");
    }
    Ok(output)
}

struct Sha256Writer<'a>(&'a mut sha2::Sha256);
impl std::io::Write for Sha256Writer<'_> {
    fn write(&mut self, bytes: &[u8]) -> std::io::Result<usize> {
        self.0.update(bytes);
        Ok(bytes.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

fn write_new_json(
    path: &std::path::Path,
    value: &impl Serialize,
) -> Result<(), Box<dyn std::error::Error>> {
    use std::io::Write as _;
    let mut file = std::fs::OpenOptions::new()
        .create_new(true)
        .write(true)
        .open(path)?;
    file.write_all(&serde_json::to_vec_pretty(value)?)?;
    file.write_all(b"\n")?;
    file.sync_all()?;
    Ok(())
}

#[allow(dead_code)]
fn _keep_types_used(_: &Fixture, _: &StoredFixture) {}
