use anyhow::{bail, ensure, Context, Result};
use phoenix_gliner25::{chunk::model_word_count, features::RawMention};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, BTreeSet},
    fs::{self, File, OpenOptions},
    io::{BufReader, Read, Write},
    path::{Path, PathBuf},
    sync::Arc,
    time::Instant,
};

#[path = "../enoch_structure.rs"]
mod enoch_structure;
#[path = "../forge_c01_scheduler.rs"]
mod scheduler;

fn invalid(message: impl Into<String>) -> anyhow::Error {
    anyhow::anyhow!(message.into())
}

const SOURCE_BYTES: usize = 329_220;
const SOURCE_SHA256: &str = "1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df";
const B08_RECEIPT_SHA256: &str = "63acac4499ccad29ff32d7b91255a70512b9c328680f8c59547fd537889c3dda";
const MODEL_REVISION: &str = "fastino/gliner2.5-base-v1@72ac19b486cd4557424c8d61114e7530c243e9b0";
const GLINER_RS_REVISION: &str = "a639bad1ee744a7884deea2bd01512fddd886b8d";
const B08_NER_FINGERPRINT: &str =
    "e243fc22d87dcc5bd3be9b13e6556b5d938db4dd29bd9329379a267b1be91e1e";
const WARMUP_RUNS: usize = 1;
const MEASURED_PAIRS: usize = 5;

#[derive(Clone, Debug, Serialize)]
struct Evaluation {
    pair: Option<usize>,
    order_position: Option<usize>,
    elapsed_micros: u64,
    completed_regions: usize,
    max_in_flight_regions: usize,
    max_in_flight_source_bytes: usize,
    oversized_jobs_admitted_alone: usize,
    simultaneous_budget_violations: usize,
    in_flight_source_byte_budget: usize,
    queue_capacity: usize,
    backpressure_waits: usize,
    completion_wait_micros: u64,
    mention_count: usize,
    mentions_by_label: BTreeMap<String, usize>,
    ner_fingerprint_blake3: String,
    invalid_source_spans: usize,
    invalid_region_spans: usize,
    invalid_labels: usize,
    non_finite_scores: usize,
    matches_b08_entity_count: bool,
    matches_b08_ner_fingerprint: bool,
}

struct EvaluationContext<'a> {
    source: &'a str,
    regions: &'a [scheduler::WorkRegion],
    labels: &'a [String],
    expected_count: usize,
    expected_fingerprint: &'a str,
}

#[derive(Serialize)]
struct ModelAsset {
    name: String,
    bytes: u64,
    sha256: String,
}

#[derive(Serialize)]
struct PoolReceipt {
    worker_count: usize,
    threads_per_model: usize,
    model_instance_count: usize,
    startup_elapsed_micros: u64,
    model_load_sum_micros: u64,
    queue_capacity: usize,
    in_flight_source_byte_budget: usize,
    warmup: Evaluation,
    trials: Vec<Evaluation>,
    median_trial_micros: u64,
    min_trial_micros: u64,
    max_trial_micros: u64,
}

fn main() -> Result<()> {
    let args: Vec<PathBuf> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    if args.len() != 5 {
        bail!(
            "usage: bench-enoch-cpu-ner-scheduler-c01 SOURCE MODEL_ROOT ORT_DLL B08_RECEIPT OUTPUT_JSON"
        );
    }
    match run(&args) {
        Ok(()) => Ok(()),
        Err(error) => {
            let _ = write_failure_receipt(&args[4], &error.to_string());
            Err(error)
        }
    }
}

fn run(args: &[PathBuf]) -> Result<()> {
    let source_path = &args[0];
    let model_root = &args[1];
    let ort_path = &args[2];
    let b08_path = &args[3];
    let output_path = &args[4];
    ensure!(source_path.is_file(), "Complete Enoch source is missing");
    ensure!(
        model_root.is_dir(),
        "pinned GLiNER model directory is missing"
    );
    ensure!(ort_path.is_file(), "pinned ONNX Runtime DLL is missing");
    ensure!(b08_path.is_file(), "frozen B08 receipt is missing");
    ensure!(
        std::env::var_os("ORT_DYLIB_PATH")
            .map(PathBuf::from)
            .as_ref()
            == Some(ort_path),
        "ORT_DYLIB_PATH must equal the pinned ONNX Runtime DLL path"
    );

    let source_bytes = fs::read(source_path).context("read Complete Enoch once")?;
    ensure!(
        source_bytes.len() == SOURCE_BYTES,
        "source byte count changed"
    );
    let source_sha256 = hex(&Sha256::digest(&source_bytes));
    ensure!(source_sha256 == SOURCE_SHA256, "source SHA-256 changed");
    let source = Arc::new(String::from_utf8(source_bytes).context("source is not UTF-8")?);
    let reference = enoch_structure::parse_reference(source.as_str())?;
    let independent = enoch_structure::parse_memchr(source.as_str())?;
    ensure!(
        reference == independent,
        "independent structure parsers disagree"
    );
    ensure!(reference.books.len() == 5, "book count changed");
    ensure!(reference.chapters.len() == 25, "chapter count changed");
    enoch_structure::validate_structure(source.as_str(), &reference)?;
    let regions =
        Arc::<[scheduler::WorkRegion]>::from(build_work_regions(source.as_str(), &reference)?);
    ensure!(!regions.is_empty(), "no Enoch body regions to schedule");

    let b08_bytes = fs::read(b08_path)?;
    let b08_sha256 = hex(&Sha256::digest(&b08_bytes));
    ensure!(b08_sha256 == B08_RECEIPT_SHA256, "B08 receipt hash changed");
    let b08: serde_json::Value = serde_json::from_slice(&b08_bytes)?;
    ensure!(b08["status"] == "PASS", "B08 did not pass");
    ensure!(
        b08["source"]["sha256"] == SOURCE_SHA256,
        "B08 source differs"
    );
    let expected_count = b08["protocol"]["warmup"]["entity_count"]
        .as_u64()
        .context("B08 entity count is missing")? as usize;
    let expected_fingerprint = b08["protocol"]["warmup"]["ner_fingerprint_blake3"]
        .as_str()
        .context("B08 NER fingerprint is missing")?;
    ensure!(
        expected_count == 4_427 && expected_fingerprint == B08_NER_FINGERPRINT,
        "frozen B08 NER baseline changed"
    );

    let labels: Arc<[String]> = Arc::from(
        scheduler::C01_LABELS
            .iter()
            .map(|label| (*label).to_owned())
            .collect::<Vec<_>>(),
    );
    std::env::set_var("GLINER2_DEVICE", "cpu");
    gliner25_rs::init("phoenix-forge-enoch-c01-cpu");

    let serial_started = Instant::now();
    let (mut serial, serial_load_micros) = scheduler::ModelPool::start(
        1,
        8,
        model_root.clone(),
        Arc::clone(&source),
        Arc::clone(&regions),
        Arc::clone(&labels),
    )?;
    let serial_startup_micros = scheduler::elapsed_micros(serial_started);

    let parallel_started = Instant::now();
    let (mut parallel, parallel_load_micros) = scheduler::ModelPool::start(
        2,
        4,
        model_root.clone(),
        Arc::clone(&source),
        Arc::clone(&regions),
        Arc::clone(&labels),
    )?;
    let parallel_startup_micros = scheduler::elapsed_micros(parallel_started);

    let evaluation_context = EvaluationContext {
        source: source.as_str(),
        regions: &regions,
        labels: &labels,
        expected_count,
        expected_fingerprint,
    };

    let serial_warmup = evaluate(
        &evaluation_context,
        serial.run_generation(&regions)?,
        None,
        None,
    )?;
    let parallel_warmup = evaluate(
        &evaluation_context,
        parallel.run_generation(&regions)?,
        None,
        None,
    )?;

    let mut serial_trials = Vec::with_capacity(MEASURED_PAIRS);
    let mut parallel_trials = Vec::with_capacity(MEASURED_PAIRS);
    for pair in 0..MEASURED_PAIRS {
        if pair % 2 == 0 {
            serial_trials.push(evaluate(
                &evaluation_context,
                serial.run_generation(&regions)?,
                Some(pair),
                Some(0),
            )?);
            parallel_trials.push(evaluate(
                &evaluation_context,
                parallel.run_generation(&regions)?,
                Some(pair),
                Some(1),
            )?);
        } else {
            parallel_trials.push(evaluate(
                &evaluation_context,
                parallel.run_generation(&regions)?,
                Some(pair),
                Some(0),
            )?);
            serial_trials.push(evaluate(
                &evaluation_context,
                serial.run_generation(&regions)?,
                Some(pair),
                Some(1),
            )?);
        }
    }
    drop(serial);
    drop(parallel);

    let model_assets = hash_model_assets(model_root)?;
    let model_asset_manifest_sha256 = hash_asset_manifest(&model_assets);
    ensure!(
        model_asset_manifest_sha256 == b08["model"]["asset_manifest_sha256"],
        "model asset manifest differs from B08"
    );
    let executable = std::env::current_exe()?;
    let runner_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("src")
        .join("bin")
        .join("bench-enoch-cpu-ner-scheduler-c01.rs");
    let scheduler_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("src")
        .join("forge_c01_scheduler.rs");
    let parser_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("src")
        .join("enoch_structure.rs");
    let lock_path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("Cargo.lock");
    let cpu_peak_working_set_bytes = peak_working_set_bytes();
    let serial_median = median(&serial_trials);
    let parallel_median = median(&parallel_trials);
    let serial_min = min_trial(&serial_trials);
    let serial_max = max_trial(&serial_trials);
    let parallel_min = min_trial(&parallel_trials);
    let parallel_max = max_trial(&parallel_trials);
    let speedup = serial_median as f64 / parallel_median as f64;
    let correctness = std::iter::once(&serial_warmup)
        .chain(std::iter::once(&parallel_warmup))
        .chain(serial_trials.iter())
        .chain(parallel_trials.iter())
        .all(|item| {
            item.matches_b08_entity_count
                && item.matches_b08_ner_fingerprint
                && item.invalid_source_spans == 0
                && item.invalid_region_spans == 0
                && item.invalid_labels == 0
                && item.non_finite_scores == 0
        });
    let serial_receipt = PoolReceipt {
        worker_count: 1,
        threads_per_model: 8,
        model_instance_count: 1,
        startup_elapsed_micros: serial_startup_micros,
        model_load_sum_micros: serial_load_micros,
        queue_capacity: 2,
        in_flight_source_byte_budget: scheduler::IN_FLIGHT_SOURCE_BYTE_BUDGET,
        warmup: serial_warmup,
        trials: serial_trials,
        median_trial_micros: serial_median,
        min_trial_micros: serial_min,
        max_trial_micros: serial_max,
    };
    let parallel_receipt = PoolReceipt {
        worker_count: 2,
        threads_per_model: 4,
        model_instance_count: 2,
        startup_elapsed_micros: parallel_startup_micros,
        model_load_sum_micros: parallel_load_micros,
        queue_capacity: 4,
        in_flight_source_byte_budget: scheduler::IN_FLIGHT_SOURCE_BYTE_BUDGET,
        warmup: parallel_warmup,
        trials: parallel_trials,
        median_trial_micros: parallel_median,
        min_trial_micros: parallel_min,
        max_trial_micros: parallel_max,
    };
    let receipt = serde_json::json!({
        "schema": "phoenix_forge_enoch_cpu_ner_scheduler_c01_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_CPU_NER_SCHEDULER_C01",
        "status": if correctness { "PASS" } else { "FAIL" },
        "claim_scope": "CPU NER worker-pool and bounded source-byte-aware queue diagnostic on Complete Enoch; feeds plan B04 but is not concurrent multi-lane qualification; plan B09 retrieval coexistence remains untested",
        "plan_mapping": {
            "related_flight": "B04 concurrent lanes",
            "covered": "single Lane B NER worker-pool scheduling only",
            "not_covered": ["Lane A overlap", "GPU scheduling", "interactive retrieval coexistence", "full Forge qualification"]
        },
        "source": {
            "basename": source_path.file_name().and_then(|name| name.to_str()),
            "bytes": SOURCE_BYTES,
            "sha256": source_sha256,
            "source_read_count": 1,
            "owned_source_buffers": 1,
            "parsed_document_data_persisted": false,
            "entity_text_persisted": false,
            "index_persisted": false
        },
        "frozen_baseline": {
            "benchmark_id": "PHOENIX_FORGE_ENOCH_B08_TRANSIENT_MULTI_LANE_GENERATION",
            "receipt_sha256": b08_sha256,
            "ner_entity_count": expected_count,
            "ner_fingerprint_blake3": expected_fingerprint,
            "labels": scheduler::C01_LABELS
        },
        "model": {
            "revision": MODEL_REVISION,
            "gliner25_rs_revision": GLINER_RS_REVISION,
            "device_requested": "cpu",
            "precision": "fp32",
            "asset_count": model_assets.len(),
            "asset_bytes": model_assets.iter().map(|asset| asset.bytes).sum::<u64>(),
            "asset_manifest_sha256": model_asset_manifest_sha256,
            "onnxruntime_bytes": fs::metadata(ort_path)?.len(),
            "onnxruntime_sha256": hash_file(ort_path)?
        },
        "queue_policy": {
            "dispatch_order": "descending estimated model-word count; ordinal tie break",
            "source_byte_budget": scheduler::IN_FLIGHT_SOURCE_BYTE_BUDGET,
            "job_queue_capacity_formula": "two queued jobs per worker",
            "cost_proxy": "source body bytes; one oversized job may run alone",
            "adaptive_dispatch": "shared bounded queue; source-byte admission; completion releases budget"
        },
        "protocol": {
            "warmup_runs_per_arm": WARMUP_RUNS,
            "measured_pairs": MEASURED_PAIRS,
            "alternating_order": true,
            "serial": serial_receipt,
            "parallel": parallel_receipt,
            "parallel_over_serial_median_speedup": speedup,
            "peak_working_set_bytes_process_wide": cpu_peak_working_set_bytes,
            "correctness_matches_frozen_b08": correctness
        },
        "build": {
            "runner_source_sha256": hash_file(&runner_path)?,
            "scheduler_source_sha256": hash_file(&scheduler_path)?,
            "parser_source_sha256": hash_file(&parser_path)?,
            "cargo_lock_sha256": hash_file(&lock_path)?,
            "executable_basename": executable.file_name().and_then(|name| name.to_str()),
            "executable_bytes": fs::metadata(&executable)?.len(),
            "executable_sha256": hash_file(&executable)?
        },
        "persistence": {
            "source_text_persisted": false,
            "parsed_ranges_persisted": false,
            "mentions_or_surfaces_persisted": false,
            "index_persisted": false,
            "receipt_contains_only_metadata_counts_hashes_and_timings": true
        },
        "limitations": [
            "The parallel arm loads two model instances and may trade RAM for throughput.",
            "The source-byte estimate bounds queued/in-flight document bodies, not ONNX activation memory.",
            "This is an NER lane scheduler comparison, not the full Phoenix Forge engine.",
            "The frozen baseline fingerprint proves exact repeat-output parity, not entity recall or precision."
        ]
    });
    write_receipt(output_path, &receipt)?;
    println!(
        "{}: serial_median_s={:.3} parallel_2x4_median_s={:.3} speedup={:.3}x b08_parity={} peak_ws_gib={:.2}",
        receipt["status"].as_str().unwrap_or("UNKNOWN"),
        serial_median as f64 / 1_000_000.0,
        parallel_median as f64 / 1_000_000.0,
        speedup,
        correctness,
        cpu_peak_working_set_bytes.unwrap_or_default() as f64 / (1024.0 * 1024.0 * 1024.0)
    );
    Ok(())
}

fn build_work_regions(
    source: &str,
    structure: &enoch_structure::Structure,
) -> Result<Vec<scheduler::WorkRegion>> {
    let mut regions = Vec::with_capacity(structure.chapters.len() + 1);
    if structure.preamble_bytes > 0 {
        regions.push(make_region(source, 0, structure.preamble_bytes, 0, 0)?);
    }
    for chapter in &structure.chapters {
        regions.push(make_region(
            source,
            chapter.body_start,
            chapter.end,
            3,
            regions.len(),
        )?);
    }
    Ok(regions)
}

fn make_region(
    source: &str,
    start: usize,
    end: usize,
    region_tag: u8,
    ordinal: usize,
) -> Result<scheduler::WorkRegion> {
    let body = source.get(start..end).context("invalid body range")?;
    Ok(scheduler::WorkRegion {
        ordinal,
        start,
        end,
        region_tag,
        word_base: model_word_count(&source[..start]),
        estimated_words: model_word_count(body),
    })
}

fn evaluate(
    context: &EvaluationContext<'_>,
    output: scheduler::GenerationOutput,
    pair: Option<usize>,
    order_position: Option<usize>,
) -> Result<Evaluation> {
    let (fingerprint, counts, invalid_source, invalid_region, invalid_labels, non_finite) =
        ner_fingerprint(
            context.source,
            context.regions,
            &output.mentions,
            context.labels,
        );
    ensure!(
        output.metrics.completed_regions == context.regions.len(),
        "scheduler did not complete every Enoch body region"
    );
    ensure!(
        output.metrics.simultaneous_budget_violations == 0,
        "scheduler admitted multiple jobs beyond its byte budget"
    );
    Ok(Evaluation {
        pair,
        order_position,
        elapsed_micros: output.metrics.elapsed_micros,
        completed_regions: output.metrics.completed_regions,
        max_in_flight_regions: output.metrics.max_in_flight_regions,
        max_in_flight_source_bytes: output.metrics.max_in_flight_source_bytes,
        oversized_jobs_admitted_alone: output.metrics.oversized_jobs_admitted_alone,
        simultaneous_budget_violations: output.metrics.simultaneous_budget_violations,
        in_flight_source_byte_budget: scheduler::IN_FLIGHT_SOURCE_BYTE_BUDGET,
        queue_capacity: output.metrics.queue_capacity,
        backpressure_waits: output.metrics.backpressure_waits,
        completion_wait_micros: output.metrics.completion_wait_micros,
        mention_count: counts.values().sum(),
        mentions_by_label: counts,
        matches_b08_entity_count: output.mentions.len() == context.expected_count,
        matches_b08_ner_fingerprint: fingerprint == context.expected_fingerprint,
        ner_fingerprint_blake3: fingerprint,
        invalid_source_spans: invalid_source,
        invalid_region_spans: invalid_region,
        invalid_labels,
        non_finite_scores: non_finite,
    })
}

fn ner_fingerprint(
    source: &str,
    regions: &[scheduler::WorkRegion],
    mentions: &[RawMention],
    labels: &[String],
) -> (String, BTreeMap<String, usize>, usize, usize, usize, usize) {
    let allowed: BTreeSet<&str> = labels.iter().map(String::as_str).collect();
    let mut counts = BTreeMap::new();
    let mut invalid_source = 0;
    let mut invalid_region = 0;
    let mut invalid_labels = 0;
    let mut non_finite = 0;
    let mut hash = blake3::Hasher::new_derive_key("phoenix-forge/enoch-b08-ner-v1");
    for mention in mentions {
        if source.get(mention.char_start..mention.char_end) != Some(mention.text.as_str()) {
            invalid_source += 1;
        }
        let region = regions
            .iter()
            .find(|region| mention.char_start >= region.start && mention.char_end <= region.end);
        if region.is_none() {
            invalid_region += 1;
        }
        if !allowed.contains(mention.field.as_str()) {
            invalid_labels += 1;
        }
        if !mention.score.is_finite() {
            non_finite += 1;
        }
        *counts.entry(mention.field.clone()).or_insert(0) += 1;
        hash.update(&(mention.char_start as u64).to_le_bytes());
        hash.update(&(mention.char_end as u64).to_le_bytes());
        hash.update(&[region.map_or(u8::MAX, |item| item.region_tag)]);
        hash.update(&(mention.field.len() as u64).to_le_bytes());
        hash.update(mention.field.as_bytes());
        hash.update(&mention.score.to_bits().to_le_bytes());
        hash.update(&(mention.text.len() as u64).to_le_bytes());
        hash.update(mention.text.as_bytes());
    }
    (
        hex(hash.finalize().as_bytes()),
        counts,
        invalid_source,
        invalid_region,
        invalid_labels,
        non_finite,
    )
}

fn hash_model_assets(root: &Path) -> Result<Vec<ModelAsset>> {
    let mut files: Vec<PathBuf> = fs::read_dir(root)?
        .map(|entry| entry.map(|entry| entry.path()))
        .collect::<std::io::Result<Vec<_>>>()?;
    files.retain(|path| {
        let name = path
            .file_name()
            .and_then(|name| name.to_str())
            .unwrap_or_default();
        path.is_file()
            && (name.ends_with(".json")
                || name.ends_with("_fp32.onnx")
                || name.ends_with("_fp32.onnx.data"))
    });
    files.sort();
    files
        .into_iter()
        .map(|path| {
            let name = path
                .file_name()
                .and_then(|name| name.to_str())
                .context("non-UTF8 model asset name")?
                .to_owned();
            Ok(ModelAsset {
                name,
                bytes: fs::metadata(&path)?.len(),
                sha256: hash_file(&path)?,
            })
        })
        .collect()
}

fn hash_asset_manifest(assets: &[ModelAsset]) -> String {
    let mut hash = Sha256::new();
    for asset in assets {
        hash.update(asset.name.as_bytes());
        hash.update([0]);
        hash.update(asset.bytes.to_le_bytes());
        hash.update(asset.sha256.as_bytes());
        hash.update([b'\n']);
    }
    hex(&hash.finalize())
}

fn hash_file(path: &Path) -> Result<String> {
    let mut reader = BufReader::new(File::open(path)?);
    let mut hash = Sha256::new();
    let mut buffer = [0_u8; 128 * 1024];
    loop {
        let read = reader.read(&mut buffer)?;
        if read == 0 {
            break;
        }
        hash.update(&buffer[..read]);
    }
    Ok(hex(&hash.finalize()))
}

fn median(trials: &[Evaluation]) -> u64 {
    let mut times: Vec<_> = trials.iter().map(|trial| trial.elapsed_micros).collect();
    times.sort_unstable();
    times[times.len() / 2]
}

fn min_trial(trials: &[Evaluation]) -> u64 {
    trials
        .iter()
        .map(|trial| trial.elapsed_micros)
        .min()
        .unwrap_or(0)
}

fn max_trial(trials: &[Evaluation]) -> u64 {
    trials
        .iter()
        .map(|trial| trial.elapsed_micros)
        .max()
        .unwrap_or(0)
}

fn write_receipt(path: &Path, receipt: &serde_json::Value) -> Result<()> {
    let parent = path.parent().context("receipt path has no parent")?;
    fs::create_dir_all(parent)?;
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path)
        .context("refusing to overwrite a receipt")?;
    serde_json::to_writer_pretty(&mut file, receipt)?;
    file.write_all(b"\n")?;
    file.flush()?;
    Ok(())
}

fn write_failure_receipt(path: &Path, failure: &str) -> Result<()> {
    let receipt = serde_json::json!({
        "schema": "phoenix_forge_enoch_cpu_ner_scheduler_c01_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_CPU_NER_SCHEDULER_C01",
        "status": "FAIL",
        "claim_scope": "failed transient CPU worker-pool comparison; no source text or parsed document data is stored",
        "error": failure,
        "source_text_persisted": false,
        "parsed_document_data_persisted": false,
        "entity_text_persisted": false,
        "index_persisted": false
    });
    write_receipt(path, &receipt)
}

#[cfg(windows)]
fn peak_working_set_bytes() -> Option<u64> {
    use std::ffi::c_void;
    #[repr(C)]
    struct ProcessMemoryCounters {
        cb: u32,
        page_fault_count: u32,
        peak_working_set_size: usize,
        working_set_size: usize,
        quota_peak_paged_pool_usage: usize,
        quota_paged_pool_usage: usize,
        quota_peak_non_paged_pool_usage: usize,
        quota_non_paged_pool_usage: usize,
        pagefile_usage: usize,
        peak_pagefile_usage: usize,
    }
    #[link(name = "kernel32")]
    extern "system" {
        fn GetCurrentProcess() -> *mut c_void;
    }
    #[link(name = "psapi")]
    extern "system" {
        fn GetProcessMemoryInfo(
            process: *mut c_void,
            counters: *mut ProcessMemoryCounters,
            size: u32,
        ) -> i32;
    }
    let mut counters = ProcessMemoryCounters {
        cb: std::mem::size_of::<ProcessMemoryCounters>() as u32,
        page_fault_count: 0,
        peak_working_set_size: 0,
        working_set_size: 0,
        quota_peak_paged_pool_usage: 0,
        quota_paged_pool_usage: 0,
        quota_peak_non_paged_pool_usage: 0,
        quota_non_paged_pool_usage: 0,
        pagefile_usage: 0,
        peak_pagefile_usage: 0,
    };
    // SAFETY: The handle is the current process pseudo-handle and the counters
    // buffer is initialized with the exact structure size required by PSAPI.
    let success = unsafe {
        GetProcessMemoryInfo(
            GetCurrentProcess(),
            &mut counters,
            std::mem::size_of::<ProcessMemoryCounters>() as u32,
        )
    };
    (success != 0).then_some(counters.peak_working_set_size as u64)
}

#[cfg(not(windows))]
fn peak_working_set_bytes() -> Option<u64> {
    None
}

fn hex(bytes: &[u8]) -> String {
    const TABLE: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(bytes.len() * 2);
    for &byte in bytes {
        output.push(TABLE[(byte >> 4) as usize] as char);
        output.push(TABLE[(byte & 0x0f) as usize] as char);
    }
    output
}
