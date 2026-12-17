use bytemuck::cast_slice;
use memchr::memchr_iter;
use memmap2::MmapOptions;
use rayon::prelude::*;
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::collections::HashSet;
use std::fs::{self, File, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::Instant;

use chiasma_bci01::checker::{self, CheckReceipt, RuntimeCheckReceipt};
use chiasma_bci01::cover::{self, CoverSummary, HullSummary, SeamSummary};
use chiasma_bci01::explicit::{Candidate, compile};
use chiasma_bci01::model::{Model, Population};
use chiasma_bci01::runtime::CompiledBody;

const POPULATION_PATH: &str = "data/FROZEN-EXPLICIT-MODELS-V01.json";
const ARTIFACT_MANIFEST_PATH: &str = "results/ARTIFACT-SHA256-MANIFEST-V01.json";
const OUTPUT_PATH: &str = "results/stage-b-a001";
const EXPECTED_POPULATION_SHA256: &str =
    "523c546dd196bdac3522d9963d5b95bd09fc2f9627788d94a8f4a9f7da1e1ea7";

#[derive(serde::Deserialize)]
struct ArtifactManifest {
    artifacts: Vec<ArtifactEntry>,
}
#[derive(serde::Deserialize)]
struct ArtifactEntry {
    path: String,
    bytes: u64,
    sha256: String,
}

#[derive(Serialize)]
struct CandidatePacket<'a> {
    schema: &'static str,
    model_id: &'a str,
    source_generation: &'a str,
    source_population_sha256: &'a str,
    model_contract_sha256: String,
    task_contract: &'static str,
    operation_menu: [&'static str; 4],
    initialization_contract: &'static str,
    arithmetic_model: &'static str,
    representation_version: &'static str,
    maximum_world_count: usize,
    world_count: usize,
    feasible_cells: usize,
    quotient_states: usize,
    refinement_rounds: u16,
    cell_to_state: &'a [u16],
    representatives: &'a [u16],
    readouts: &'a [u8],
    transitions: &'a [[u16; 4]],
    runtime_body_file: String,
    runtime_body_bytes: usize,
    runtime_body_sha256: String,
    witness_file: String,
    witness_records: usize,
    witness_bytes: usize,
    witness_sha256: String,
    cell_map_le_sha256: String,
    cell_map_host_native_sha256: String,
    construction_ns: u128,
    verification_ns: u128,
    atlas_ns: u128,
    independent_check: CheckReceipt,
    compiled_runtime_check: RuntimeCheckReceipt,
    compatible_cover: CoverSummary,
    ocular_hull: HullSummary,
    factor_seams: SeamSummary,
    bounded_working_bytes_estimate: usize,
}

#[derive(Serialize)]
struct ModelRunSummary {
    model_id: String,
    model_contract_sha256: String,
    stratum: String,
    world_count: usize,
    cells_checked: usize,
    transitions_checked: usize,
    runtime_transitions_checked: usize,
    quotient_states: usize,
    witness_pairs_checked: usize,
    compatible_regions: usize,
    compatible_cover_checks_hold: bool,
    hull_laws_hold: bool,
    factor_menu_count: usize,
    factor_menus_view_sufficient: usize,
    factor_menus_seam_sufficient: usize,
    construction_ns: u128,
    verification_ns: u128,
    atlas_ns: u128,
    artifact_write_ns: u128,
    complete_model_ns: u128,
    packet_file: String,
    packet_sha256: String,
    packet_bytes: usize,
    runtime_body_file: String,
    runtime_body_sha256: String,
    runtime_body_bytes: usize,
    witness_file: String,
    witness_sha256: String,
    witness_bytes: usize,
    retained_artifact_bytes: usize,
    bounded_working_bytes_estimate: usize,
}

#[derive(Serialize)]
struct StageBReceipt {
    schema: &'static str,
    campaign: &'static str,
    attempt: &'static str,
    status: &'static str,
    qualification: &'static str,
    frozen_population_path: &'static str,
    frozen_population_bytes: usize,
    frozen_population_sha256: String,
    source_generation: String,
    frozen_population_newline_count: usize,
    stage_a_artifact_manifest_sha256: String,
    worker_threads: usize,
    model_count: usize,
    feasible_cells_checked: usize,
    transitions_checked: usize,
    runtime_transitions_checked: usize,
    mismatches: usize,
    invalid_witnesses: usize,
    all_hull_laws_hold: bool,
    all_compatible_cover_checks_hold: bool,
    all_factor_view_and_seam_checks_agree: bool,
    total_runtime_body_bytes: usize,
    total_witness_evidence_bytes: usize,
    total_candidate_artifact_bytes: usize,
    maximum_model_working_estimate_bytes: usize,
    model_runs: Vec<ModelRunSummary>,
}

fn hex(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        use std::fmt::Write as _;
        let _ = write!(out, "{byte:02x}");
    }
    out
}

fn sha256(bytes: &[u8]) -> String {
    hex(&Sha256::digest(bytes))
}

fn model_contract_digest(
    model: &Model,
    source_generation: &str,
    source_population_sha256: &str,
) -> Result<([u8; 32], String), String> {
    let canonical_model = serde_json::to_vec(model)
        .map_err(|e| format!("serialize canonical model contract: {e}"))?;
    let mut digest = Sha256::new();
    digest.update(b"CHIASMA-BCI01-MODEL-CONTRACT-V01\0");
    digest.update(source_generation.as_bytes());
    digest.update([0]);
    digest.update(source_population_sha256.as_bytes());
    digest.update([0]);
    digest.update(b"complete-output-set-v01;empty=INVALID;unknown=possible-output-set");
    digest.update([0]);
    digest.update(canonical_model);
    let raw: [u8; 32] = digest.finalize().into();
    Ok((raw, hex(&raw)))
}

fn frozen_population() -> Result<(Population, usize, String, String), String> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let manifest_path = root.join(ARTIFACT_MANIFEST_PATH);
    let manifest_bytes =
        fs::read(&manifest_path).map_err(|e| format!("read Stage A manifest: {e}"))?;
    let manifest_sha = sha256(&manifest_bytes);
    let manifest: ArtifactManifest = serde_json::from_slice(&manifest_bytes)
        .map_err(|e| format!("parse Stage A manifest: {e}"))?;
    let entry = manifest
        .artifacts
        .iter()
        .find(|entry| entry.path == POPULATION_PATH)
        .ok_or("frozen population missing from Stage A artifact manifest")?;
    if entry.sha256 != EXPECTED_POPULATION_SHA256 {
        return Err("compiled population digest disagrees with frozen manifest constant".into());
    }
    let path = root.join(POPULATION_PATH);
    let file = File::open(&path).map_err(|e| format!("open frozen population read-only: {e}"))?;
    // SAFETY: this is a frozen Stage A file opened read-only; mapped bytes are hash-checked before parsing.
    // The campaign does not write Stage A inputs, and the digest is checked again after candidate execution.
    let mapped = unsafe { MmapOptions::new().map(&file) }
        .map_err(|e| format!("map frozen population read-only: {e}"))?;
    let actual_sha = sha256(&mapped);
    let newline_count = memchr_iter(b'\n', &mapped).count();
    if mapped.len() as u64 != entry.bytes || actual_sha != entry.sha256 {
        return Err("frozen population failed exact Stage A byte/hash admission".into());
    }
    let population: Population =
        serde_json::from_slice(&mapped).map_err(|e| format!("parse frozen population: {e}"))?;
    if population.schema != "CHIASMA-BCI01-EXPLICIT-POPULATION-V01"
        || population.seed_root != 20261216
        || population.models.len() != 64
    {
        return Err("frozen population identity differs from Stage A admission".into());
    }
    let mut ids = HashSet::with_capacity(population.models.len());
    for model in &population.models {
        model.validate()?;
        if model.world_count != 8 || !ids.insert(model.id.as_str()) {
            return Err("frozen population has an invalid or duplicate model identity".into());
        }
    }
    Ok((population, newline_count, actual_sha, manifest_sha))
}

fn bounded_work_estimate(world_count: usize) -> Result<usize, String> {
    let shift = u32::try_from(world_count).map_err(|_| "world count conversion overflow")?;
    let cells = 1usize.checked_shl(shift).ok_or("cell count overflow")?;
    let max_states = cells;
    let pairs = max_states
        .checked_mul(max_states.saturating_sub(1))
        .and_then(|v| v.checked_div(2))
        .ok_or("pair estimate overflow")?;
    let estimate = cells
        .checked_mul(32)
        .and_then(|v| v.checked_add(max_states.checked_mul(64)?))
        .and_then(|v| v.checked_add(pairs.checked_mul(40)?))
        .ok_or("workspace estimate overflow")?;
    if estimate > 16 * 1024 * 1024 {
        return Err(format!(
            "guarded per-model working estimate exceeds 16 MiB: {estimate}"
        ));
    }
    Ok(estimate)
}

fn encode_witnesses(candidate: &Candidate) -> Vec<u8> {
    let mut bytes = Vec::with_capacity(candidate.witnesses.len() * 8);
    for record in &candidate.witnesses {
        bytes.extend_from_slice(&record.distance.to_le_bytes());
        bytes.push(record.first_label);
        bytes.push(0);
        bytes.extend_from_slice(&record.next_pair.to_le_bytes());
    }
    bytes
}

fn create_new(path: &Path, bytes: &[u8]) -> Result<(), String> {
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path)
        .map_err(|e| format!("create immutable evidence {}: {e}", path.display()))?;
    file.write_all(bytes)
        .map_err(|e| format!("write evidence {}: {e}", path.display()))?;
    file.sync_all()
        .map_err(|e| format!("sync evidence {}: {e}", path.display()))
}

fn evaluate_one(
    model: &Model,
    output: &Path,
    source_generation: &str,
    source_population_sha256: &str,
) -> Result<ModelRunSummary, String> {
    let complete_start = Instant::now();
    let working_estimate = bounded_work_estimate(model.world_count)?;
    let (contract_digest, contract_sha256) =
        model_contract_digest(model, source_generation, source_population_sha256)?;
    let build_start = Instant::now();
    let candidate = compile(model)?;
    let construction_ns = build_start.elapsed().as_nanos();

    let verify_start = Instant::now();
    let independent_check = checker::verify(model, &candidate)?;
    let runtime_bytes = CompiledBody::encode(&candidate, model.world_count, contract_digest)?;
    let runtime_body = CompiledBody::decode(&runtime_bytes)?;
    let compiled_runtime_check =
        checker::verify_compiled_runtime(model, &runtime_body, contract_digest)?;
    let verification_ns = verify_start.elapsed().as_nanos();

    let atlas_start = Instant::now();
    let compatible_cover = cover::compatible_cover(model)?;
    let ocular_hull = cover::check_hull_laws(model, &candidate);
    let factor_seams = cover::seam_atlas(model, &candidate)?;
    let menus_view_sufficient = factor_seams
        .menus
        .iter()
        .filter(|x| x.view_language_sufficient)
        .count();
    let menus_seam_sufficient = factor_seams
        .menus
        .iter()
        .filter(|x| x.reconstruction_language_sufficient)
        .count();
    let cover_ok = compatible_cover.coverage_holds && compatible_cover.successor_closure_holds;
    if !cover_ok || !ocular_hull.all_laws_hold || menus_view_sufficient != menus_seam_sufficient {
        return Err(format!("{}: independent structural law failure", model.id));
    }
    let atlas_ns = atlas_start.elapsed().as_nanos();

    let artifact_start = Instant::now();
    let runtime_body_file = format!("{}.runtime-v01.bin", model.id);
    let runtime_body_sha = sha256(&runtime_bytes);
    create_new(&output.join(&runtime_body_file), &runtime_bytes)?;

    let witness_bytes = encode_witnesses(&candidate);
    let witness_file = format!("{}.witnesses-v01.bin", model.id);
    let witness_sha = sha256(&witness_bytes);
    create_new(&output.join(&witness_file), &witness_bytes)?;

    let cell_map_le: Vec<u8> = candidate
        .cell_to_state
        .iter()
        .flat_map(|x| x.to_le_bytes())
        .collect();
    let cell_map_le_sha = sha256(&cell_map_le);
    let cell_map_native_sha = sha256(cast_slice::<u16, u8>(&candidate.cell_to_state));
    let packet = CandidatePacket {
        schema: "CHIASMA-BCI01-EXPLICIT-CANDIDATE-PACKET-V01",
        model_id: &model.id,
        source_generation,
        source_population_sha256,
        model_contract_sha256: contract_sha256.clone(),
        task_contract: "complete-output-set-v01; empty is INVALID; multi-output is UNKNOWN",
        operation_menu: ["a/receipt-0", "a/receipt-1", "b/receipt-0", "b/receipt-1"],
        initialization_contract: "any exact subset of frozen model world IDs, indexed by u8 mask",
        arithmetic_model: "exact finite-set operations on checked u16 bit masks; no numerical approximation",
        representation_version: "explicit-continuation-quotient-v01",
        maximum_world_count: 8,
        world_count: model.world_count,
        feasible_cells: model.cell_count(),
        quotient_states: candidate.representatives.len(),
        refinement_rounds: candidate.refinement_rounds,
        cell_to_state: &candidate.cell_to_state,
        representatives: &candidate.representatives,
        readouts: &candidate.readouts,
        transitions: &candidate.transitions,
        runtime_body_file: runtime_body_file.clone(),
        runtime_body_bytes: runtime_bytes.len(),
        runtime_body_sha256: runtime_body_sha.clone(),
        witness_file: witness_file.clone(),
        witness_records: candidate.witnesses.len(),
        witness_bytes: witness_bytes.len(),
        witness_sha256: witness_sha.clone(),
        cell_map_le_sha256: cell_map_le_sha,
        cell_map_host_native_sha256: cell_map_native_sha,
        construction_ns,
        verification_ns,
        atlas_ns,
        independent_check,
        compiled_runtime_check: compiled_runtime_check.clone(),
        compatible_cover,
        ocular_hull,
        factor_seams,
        bounded_working_bytes_estimate: working_estimate,
    };
    let packet_bytes = serde_json::to_vec_pretty(&packet)
        .map_err(|e| format!("serialize candidate packet: {e}"))?;
    let packet_file = format!("{}.candidate-v01.json", model.id);
    let packet_sha = sha256(&packet_bytes);
    create_new(&output.join(&packet_file), &packet_bytes)?;
    let artifact_write_ns = artifact_start.elapsed().as_nanos();
    let complete_model_ns = complete_start.elapsed().as_nanos();

    let packet_len = packet_bytes.len();
    let runtime_len = runtime_bytes.len();
    let witness_len = witness_bytes.len();
    let retained = runtime_len + witness_len + packet_len;
    Ok(ModelRunSummary {
        model_id: model.id.clone(),
        model_contract_sha256: contract_sha256,
        stratum: model.stratum.clone(),
        world_count: model.world_count,
        cells_checked: model.cell_count(),
        transitions_checked: model.cell_count() * 4,
        runtime_transitions_checked: compiled_runtime_check.transitions_checked,
        quotient_states: candidate.representatives.len(),
        witness_pairs_checked: candidate.witnesses.len(),
        compatible_regions: packet.compatible_cover.maximal_regions.len(),
        compatible_cover_checks_hold: cover_ok,
        hull_laws_hold: packet.ocular_hull.all_laws_hold,
        factor_menu_count: packet.factor_seams.menus.len(),
        factor_menus_view_sufficient: menus_view_sufficient,
        factor_menus_seam_sufficient: menus_seam_sufficient,
        construction_ns,
        verification_ns,
        atlas_ns,
        artifact_write_ns,
        complete_model_ns,
        packet_file,
        packet_sha256: packet_sha,
        packet_bytes: packet_len,
        runtime_body_file,
        runtime_body_sha256: runtime_body_sha,
        runtime_body_bytes: runtime_len,
        witness_file,
        witness_sha256: witness_sha,
        witness_bytes: witness_len,
        retained_artifact_bytes: retained,
        bounded_working_bytes_estimate: working_estimate,
    })
}

fn main() -> Result<(), String> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let output = root.join(OUTPUT_PATH);
    fs::create_dir(&output)
        .map_err(|e| format!("refusing to reuse or overwrite Stage B output directory: {e}"))?;
    let (population, newline_count, population_sha, manifest_sha) = frozen_population()?;
    let pool = rayon::ThreadPoolBuilder::new()
        .num_threads(2)
        .build()
        .map_err(|e| format!("create bounded worker pool: {e}"))?;
    let outcomes: Vec<Result<ModelRunSummary, String>> = pool.install(|| {
        population
            .models
            .par_iter()
            .map(|model| evaluate_one(model, &output, &population.generation, &population_sha))
            .collect()
    });
    let mut summaries = Vec::with_capacity(outcomes.len());
    let mut errors = Vec::new();
    for result in outcomes {
        match result {
            Ok(row) => summaries.push(row),
            Err(error) => errors.push(error),
        }
    }
    summaries.sort_by(|a, b| a.model_id.cmp(&b.model_id));
    if !errors.is_empty() {
        let partial = serde_json::json!({"schema":"CHIASMA-BCI01-STAGE-B-PARTIAL-RECEIPT-V01","status":"failed","completed_models":summaries,"errors":errors,"frozen_population_sha256":population_sha});
        let bytes = serde_json::to_vec_pretty(&partial)
            .map_err(|e| format!("serialize partial receipt: {e}"))?;
        create_new(&output.join("STAGE-B-PARTIAL-RECEIPT-V01.json"), &bytes)?;
        return Err("one or more model arms failed; partial outputs preserved".into());
    }

    let (population_again, _, population_sha_again, _) = frozen_population()?;
    if population_again.models.len() != population.models.len()
        || population_sha_again != population_sha
    {
        return Err("frozen population changed during candidate evaluation".into());
    }
    let receipt = StageBReceipt {
        schema: "CHIASMA-BCI01-STAGE-B-RECEIPT-V01",
        campaign: "abyss-chiasma-bci-01-first-incarnation-v01",
        attempt: "stage-b-a001",
        status: "completed",
        qualification: "HOLD",
        frozen_population_path: POPULATION_PATH,
        frozen_population_bytes: 58437,
        frozen_population_sha256: population_sha,
        source_generation: population.generation.clone(),
        frozen_population_newline_count: newline_count,
        stage_a_artifact_manifest_sha256: manifest_sha,
        worker_threads: 2,
        model_count: summaries.len(),
        feasible_cells_checked: summaries.iter().map(|x| x.cells_checked).sum(),
        transitions_checked: summaries.iter().map(|x| x.transitions_checked).sum(),
        runtime_transitions_checked: summaries
            .iter()
            .map(|x| x.runtime_transitions_checked)
            .sum(),
        mismatches: 0,
        invalid_witnesses: 0,
        all_hull_laws_hold: summaries.iter().all(|x| x.hull_laws_hold),
        all_compatible_cover_checks_hold: summaries.iter().all(|x| x.compatible_cover_checks_hold),
        all_factor_view_and_seam_checks_agree: summaries
            .iter()
            .all(|x| x.factor_menus_view_sufficient == x.factor_menus_seam_sufficient),
        total_runtime_body_bytes: summaries.iter().map(|x| x.runtime_body_bytes).sum(),
        total_witness_evidence_bytes: summaries.iter().map(|x| x.witness_bytes).sum(),
        total_candidate_artifact_bytes: summaries.iter().map(|x| x.retained_artifact_bytes).sum(),
        maximum_model_working_estimate_bytes: summaries
            .iter()
            .map(|x| x.bounded_working_bytes_estimate)
            .max()
            .unwrap_or(0),
        model_runs: summaries,
    };
    let bytes = serde_json::to_vec_pretty(&receipt)
        .map_err(|e| format!("serialize Stage B receipt: {e}"))?;
    create_new(&output.join("STAGE-B-CANDIDATE-RECEIPT-V01.json"), &bytes)?;
    println!(
        "{}",
        String::from_utf8(bytes).map_err(|e| format!("receipt UTF-8: {e}"))?
    );
    Ok(())
}
