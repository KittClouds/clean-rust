use anyhow::{bail, ensure, Context};
use phoenix_gliner25::{
    chunk::{chapter_windows, model_word_count},
    features::{FeatureEngine, RawMention},
};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, BTreeSet},
    fs::{self, File, OpenOptions},
    io::{BufReader, Read, Write},
    path::{Path, PathBuf},
    time::Instant,
};

#[path = "../../src/enoch_structure.rs"]
mod enoch_structure;

const SOURCE_BYTES: usize = 329_220;
const SOURCE_SHA256: &str = "1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df";
const MODEL_REVISION: &str = "fastino/gliner2.5-base-v1@72ac19b486cd4557424c8d61114e7530c243e9b0";
const GLINER_REVISION: &str = "a639bad1ee744a7884deea2bd01512fddd886b8d";
const B08_SHA256: &str = "7d0b5aa33290cb84db7753ed176af6172dbd64685eea65e6984f4d33126ee645";
const B08_NER_FINGERPRINT: &str =
    "e243fc22d87dcc5bd3be9b13e6556b5d938db4dd29bd9329379a267b1be91e1e";
const B08_NER_COUNT: usize = 4_427;
const B08_MODEL_MANIFEST_SHA256: &str =
    "dc7cc1e05603f8a5066f000c14245ec0759abf640c3887e54ed4473098b3cb4c";
const GPU_ORT_DLL_SHA256: &str = "3b596c7c3c93d2ececc8919d01cba3e6e996764cc3b7ce0400b4b354da4dc5d8";
const GPU_ORT_PROVIDER_DLL_SHA256: &str =
    "b8629aa897b4c6bbf753718e45c471b2412bf6ca16b2b70a8a9579d6bb309489";
const GPU_ORT_SHARED_DLL_SHA256: &str =
    "5325b2f122f57a9c7c0274bd7b9125719367b057b7114a0093d103d4446e28ad";
const GPU_ORT130_DLL_SHA256: &str =
    "4d6e44c81b17b2c5e1d1d2b7e64258685e685fa12af3f97941c61b32efb56ab5";
const GPU_ORT130_PROVIDER_DLL_SHA256: &str =
    "343f7cd44b2888864136fce33abf0b011cf0c941c6d0005ed583374591f19c89";
const GPU_ORT130_SHARED_DLL_SHA256: &str =
    "07d77c7a6d41bb370bb4e9ac461397d7ec21068173d6fd8eba264d9a0e6c88c2";
const GPU_ORT130_NUGET_DLL_SHA256: &str =
    "ed0de29f6579482eb2d54674a5e51b77761e195a5e0d70dbadc916ab925a9ec1";
const GPU_ORT130_NUGET_PROVIDER_DLL_SHA256: &str =
    "9b4e3abd26420845561c548d48adb80dde730e8d585b8f9c7a2d14cddc806eaa";
const GPU_ORT130_NUGET_SHARED_DLL_SHA256: &str =
    "7ee69db9b57ce7279fd0a3b2c2ecb262de2509faeaf48de65a73415f9a0ca6f9";
const B08_CPU_ORT_DLL_SHA256: &str =
    "5e58353170677b13f05d867f93648c8783b11ac9146f330651d281701180c186";
const LABELS: [&str; 7] = [
    "person",
    "place",
    "people group",
    "deity",
    "angel",
    "religious text",
    "event",
];
const CHUNK_WORDS: usize = 384;
const OVERLAP_WORDS: usize = 64;
const THRESHOLD: f32 = 0.5;
const THREADS: usize = 8;
const PAIRS: usize = 5;
const GPU_RUNTIME_126: RuntimePins = RuntimePins {
    version: "1.26.0",
    ort_sha256: GPU_ORT_DLL_SHA256,
    cuda_provider_sha256: GPU_ORT_PROVIDER_DLL_SHA256,
    shared_provider_sha256: GPU_ORT_SHARED_DLL_SHA256,
};
const GPU_RUNTIME_130: RuntimePins = RuntimePins {
    version: "1.30.0",
    ort_sha256: GPU_ORT130_DLL_SHA256,
    cuda_provider_sha256: GPU_ORT130_PROVIDER_DLL_SHA256,
    shared_provider_sha256: GPU_ORT130_SHARED_DLL_SHA256,
};
const GPU_RUNTIME_130_NUGET: RuntimePins = RuntimePins {
    version: "1.30.0-nuget-windows-gpu-build4",
    ort_sha256: GPU_ORT130_NUGET_DLL_SHA256,
    cuda_provider_sha256: GPU_ORT130_NUGET_PROVIDER_DLL_SHA256,
    shared_provider_sha256: GPU_ORT130_NUGET_SHARED_DLL_SHA256,
};

pub(crate) type Result<T> = anyhow::Result<T>;

fn invalid(message: impl Into<String>) -> anyhow::Error {
    anyhow::anyhow!(message.into())
}

#[derive(Clone, Copy, Debug)]
struct Region {
    start: usize,
    end: usize,
    tag: u8,
    word_base: usize,
}

#[repr(C)]
#[derive(Clone, Debug)]
struct LocalMention {
    char_start: u32,
    char_end: u32,
    word_start: u32,
    word_end: u32,
    label_index: u8,
    query_id: u16,
    logit: f32,
    score: f32,
}

#[derive(Clone, Debug)]
struct CachedChapter {
    content_sha256: [u8; 32],
    dependency_sha256: [u8; 32],
    window_count: u16,
    mentions: Box<[LocalMention]>,
}

struct CachePass {
    mentions: Vec<RawMention>,
    cache_hits: usize,
    cache_misses: usize,
    windows_executed: usize,
    windows_avoided: usize,
    elapsed_micros: u64,
}

struct CacheProbeInput {
    source: String,
    regions: Vec<Region>,
    b08_sha: String,
    model_info: ModelInfo,
}

struct CacheEditCase<'a> {
    source: &'a str,
    regions: &'a [Region],
    baseline_cache: &'a [Option<CachedChapter>],
    labels: &'a [String],
    dependency: [u8; 32],
    changed_region: usize,
    edit_name: &'a str,
    pair_count: usize,
}

#[derive(Clone, Copy)]
struct CacheProviderSpec {
    runtime_version: &'static str,
    provider: &'static str,
    device: &'static str,
    strict_device: bool,
    init_name: &'static str,
    schema: &'static str,
    benchmark_id: &'static str,
}

#[derive(Debug, Serialize)]
struct MentionSummary {
    count: usize,
    by_label: BTreeMap<String, usize>,
    identity_fingerprint_blake3: String,
    output_fingerprint_blake3: String,
    invalid_source_spans: usize,
    invalid_region_spans: usize,
    invalid_labels: usize,
    non_finite_scores: usize,
}

#[derive(Debug, Serialize)]
struct Trial {
    pair: Option<usize>,
    order: String,
    window_batch_size: usize,
    elapsed_micros: u64,
    output: MentionSummary,
}

#[derive(Clone, Copy)]
struct TrialOptions<'a> {
    threshold: f32,
    pair: Option<usize>,
    order: &'a str,
    window_batch_size: usize,
}

#[derive(Clone, Debug)]
struct ScoreRow {
    start: usize,
    end: usize,
    label: String,
    score: f32,
}

#[derive(Debug, Serialize)]
struct ProviderAggregate {
    node_events: usize,
    duration_micros: u64,
}

#[derive(Debug, Serialize)]
struct ProfileSummary {
    session_profiles: usize,
    node_events_by_provider: BTreeMap<String, ProviderAggregate>,
    cuda_node_events: usize,
    cpu_node_events: usize,
    unknown_provider_node_events: usize,
    raw_profile_files_deleted: usize,
}

#[derive(Clone, Debug, Serialize)]
struct ModelInfo {
    asset_count: usize,
    asset_bytes: u64,
    asset_manifest_sha256: String,
    onnxruntime_dll_sha256: String,
    onnxruntime_cuda_provider_dll_sha256: Option<String>,
    onnxruntime_providers_shared_dll_sha256: Option<String>,
}

#[derive(Clone, Copy)]
struct RuntimePins {
    version: &'static str,
    ort_sha256: &'static str,
    cuda_provider_sha256: &'static str,
    shared_provider_sha256: &'static str,
}

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    if args.len() < 5 {
        bail!("usage: forge-enoch-f01-gpu <profile|profile130|bench|bench130|probe130|probe130nuget|batchscout130|cacheprobe130|cacheprobecpu|cachebenchcpu|cacheeditbenchcpu|reference> SOURCE MODEL_ROOT B08_RECEIPT OUTPUT [PROFILE_DIR|ORT_DLL]");
    }
    let result = match args[0].to_str() {
        Some("profile") if args.len() == 6 => profile(
            &args[1],
            &args[2],
            &args[3],
            &args[4],
            &args[5],
            GPU_RUNTIME_126,
        ),
        Some("profile130") if args.len() == 6 => profile(
            &args[1],
            &args[2],
            &args[3],
            &args[4],
            &args[5],
            GPU_RUNTIME_130,
        ),
        Some("bench") if args.len() == 5 => {
            benchmark(&args[1], &args[2], &args[3], &args[4], GPU_RUNTIME_126)
        }
        Some("bench130") if args.len() == 5 => {
            benchmark(&args[1], &args[2], &args[3], &args[4], GPU_RUNTIME_130)
        }
        Some("probe130") if args.len() == 5 => threshold_probe(
            &args[1],
            &args[2],
            &args[3],
            &args[4],
            GPU_RUNTIME_130,
            &[0.49, THRESHOLD, 0.51],
        ),
        Some("probe130nuget") if args.len() == 5 => threshold_probe(
            &args[1],
            &args[2],
            &args[3],
            &args[4],
            GPU_RUNTIME_130_NUGET,
            &[THRESHOLD],
        ),
        Some("batchscout130") if args.len() == 5 => batch_scout(
            &args[1],
            &args[2],
            &args[3],
            &args[4],
            GPU_RUNTIME_130_NUGET,
        ),
        Some("cacheprobe130") if args.len() == 5 => cache_probe(
            &args[1],
            &args[2],
            &args[3],
            &args[4],
            GPU_RUNTIME_130_NUGET,
        ),
        Some("cacheprobecpu") if args.len() == 5 => {
            cache_probe_cpu(&args[1], &args[2], &args[3], &args[4])
        }
        Some("cachebenchcpu") if args.len() == 5 => {
            cache_hit_benchmark_cpu(&args[1], &args[2], &args[3], &args[4])
        }
        Some("cacheeditbenchcpu") if args.len() == 5 => {
            cache_edit_benchmark_cpu(&args[1], &args[2], &args[3], &args[4])
        }
        Some("reference") if args.len() == 6 => {
            cpu_reference(&args[1], &args[2], &args[3], &args[4], &args[5])
        }
        _ => bail!("invalid mode or argument count"),
    };
    if let Err(error) = result {
        let output = &args[4.min(args.len() - 1)];
        let _ = write_failure(output, &format!("{error:#}"));
        return Err(error);
    }
    Ok(())
}

fn profile(
    source_path: &Path,
    model_root: &Path,
    b08_path: &Path,
    output_path: &Path,
    profile_dir: &Path,
    runtime: RuntimePins,
) -> Result<()> {
    let (source, regions, b08_sha, model_info) = preflight(
        source_path,
        model_root,
        b08_path,
        runtime.ort_sha256,
        Some(runtime.cuda_provider_sha256),
        Some(runtime.shared_provider_sha256),
    )?;
    ensure!(
        !profile_dir.exists(),
        "profile directory must be new; refusing to mix attempts"
    );
    fs::create_dir(profile_dir)?;
    std::env::set_var("GLINER2_DEVICE", "cuda");
    std::env::set_var("GLINER2_STRICT_DEVICE", "1");
    std::env::set_var("GLINER2_PROFILE_DIR", profile_dir);
    let _profile_cleanup = ProfileCleanup(profile_dir.to_path_buf());
    gliner25_rs::init("phoenix-forge-enoch-f01-cuda-profile");

    let loaded = Instant::now();
    let mut engine =
        FeatureEngine::new(model_root, THREADS).context("create strict CUDA GLiNER sessions")?;
    let model_load_micros = elapsed(loaded);
    let timed = Instant::now();
    let mentions = infer_all(&mut engine, &source, &regions)?;
    let inference_micros = elapsed(timed);
    let output = summarize(&source, &regions, &mentions);
    let profiles = engine
        .end_profiling()
        .context("close ONNX Runtime profiles")?;
    drop(engine);
    std::env::remove_var("GLINER2_PROFILE_DIR");
    let profile_summary = aggregate_and_delete_profiles(&profiles)?;
    let baseline_matches =
        output.count == 4_427 && output.output_fingerprint_blake3 == B08_NER_FINGERPRINT;
    let cuda_placement_proven = profile_summary.cuda_node_events > 0;
    let status = if cuda_placement_proven && baseline_matches && valid(&output) {
        "PASS"
    } else {
        "FAIL"
    };
    let receipt = serde_json::json!({
        "schema": "phoenix_forge_enoch_f01_cuda_placement_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_F01_CUDA_PLACEMENT",
        "status": status,
        "claim_scope": "one separately profiled full Enoch pass; provider placement evidence and output parity only, no latency claim",
        "source": {"basename":"THE COMPLETE Enoch.txt","bytes":SOURCE_BYTES,"sha256":SOURCE_SHA256,"source_read_count":1,"source_text_persisted":false,"parsed_document_data_persisted":false},
        "baseline": {"receipt_sha256":b08_sha,"ner_fingerprint_blake3":B08_NER_FINGERPRINT,"expected_mentions":4427},
        "model": {"revision":MODEL_REVISION,"gliner25_rs_revision":GLINER_REVISION,"precision":"FP32","onnxruntime_version":runtime.version,"provider_requested":"CUDAExecutionProvider (strict registration)","intra_threads":THREADS,"assets":model_info},
        "protocol": {"region_count":regions.len(),"window_count":window_count(&source,&regions),"chunk_words":CHUNK_WORDS,"overlap_words":OVERLAP_WORDS,"threshold":THRESHOLD,"model_words":model_word_count(&source),"model_load_micros":model_load_micros,"profiled_inference_micros_not_for_latency_claim":inference_micros,"output":output,"matches_frozen_b08":baseline_matches,"cuda_placement_proven":cuda_placement_proven,"profile":profile_summary},
        "retention": {"source_text_persisted":false,"parsed_document_data_persisted":false,"mention_surfaces_persisted":false,"raw_profile_files_persisted":false,"receipt_contains_only_metadata_counts_hashes_and_timings":true},
        "limits": ["ORT operator placement is verified for this profile run only; profiling timings are not benchmark timings.","Node counts include all model sessions and do not imply every operator ran on CUDA.","No semantic-quality claim is made."]
    });
    write_receipt(output_path, &receipt)?;
    println!("{status}: cuda_nodes={} cpu_nodes={} unknown_nodes={} mentions={} exact_b08={} profile_files_deleted={}", profile_summary.cuda_node_events, profile_summary.cpu_node_events, profile_summary.unknown_provider_node_events, output.count, baseline_matches, profile_summary.raw_profile_files_deleted);
    if status != "PASS" {
        bail!("CUDA placement, source validation, or frozen-output parity gate failed");
    }
    Ok(())
}

fn benchmark(
    source_path: &Path,
    model_root: &Path,
    b08_path: &Path,
    output_path: &Path,
    runtime: RuntimePins,
) -> Result<()> {
    let (source, regions, b08_sha, model_info) = preflight(
        source_path,
        model_root,
        b08_path,
        runtime.ort_sha256,
        Some(runtime.cuda_provider_sha256),
        Some(runtime.shared_provider_sha256),
    )?;
    std::env::remove_var("GLINER2_PROFILE_DIR");
    std::env::set_var("GLINER2_DEVICE", "cpu");
    std::env::remove_var("GLINER2_STRICT_DEVICE");
    gliner25_rs::init("phoenix-forge-enoch-f01-ab-cpu-cuda");
    let cpu_load = Instant::now();
    let mut cpu = FeatureEngine::new(model_root, THREADS).context("create CPU control sessions")?;
    let cpu_load_micros = elapsed(cpu_load);
    std::env::set_var("GLINER2_DEVICE", "cuda");
    std::env::set_var("GLINER2_STRICT_DEVICE", "1");
    let gpu_load = Instant::now();
    let mut gpu =
        FeatureEngine::new(model_root, THREADS).context("create strict CUDA candidate sessions")?;
    let gpu_load_micros = elapsed(gpu_load);

    let (cpu_warm, cpu_warm_scores) =
        run_trial("CPU", &mut cpu, &source, &regions, None, "warmup")?;
    let (gpu_warm, gpu_warm_scores) =
        run_trial("CUDA", &mut gpu, &source, &regions, None, "warmup")?;
    let mut trials = Vec::with_capacity(PAIRS * 2);
    for pair in 1..=PAIRS {
        let cpu_first = pair % 2 == 1;
        let ((cpu_trial, _), (cuda_trial, _)) = if cpu_first {
            (
                run_trial(
                    "CPU",
                    &mut cpu,
                    &source,
                    &regions,
                    Some(pair),
                    "CPU_then_CUDA",
                )?,
                run_trial(
                    "CUDA",
                    &mut gpu,
                    &source,
                    &regions,
                    Some(pair),
                    "CPU_then_CUDA",
                )?,
            )
        } else {
            let gpu_trial = run_trial(
                "CUDA",
                &mut gpu,
                &source,
                &regions,
                Some(pair),
                "CUDA_then_CPU",
            )?;
            let cpu_trial = run_trial(
                "CPU",
                &mut cpu,
                &source,
                &regions,
                Some(pair),
                "CUDA_then_CPU",
            )?;
            (cpu_trial, gpu_trial)
        };
        let cpu_us = cpu_trial.elapsed_micros;
        let cuda_us = cuda_trial.elapsed_micros;
        let cpu_exact = cpu_trial.output.output_fingerprint_blake3 == B08_NER_FINGERPRINT;
        let cuda_exact = cuda_trial.output.output_fingerprint_blake3 == B08_NER_FINGERPRINT;
        trials.push(cpu_trial);
        trials.push(cuda_trial);
        println!("pair={pair}/{PAIRS} cpu_us={cpu_us} cuda_us={cuda_us} speedup={:.3}x cpu_exact={cpu_exact} cuda_exact={cuda_exact}", cpu_us as f64 / cuda_us.max(1) as f64);
    }

    let cpu_trials: Vec<_> = trials
        .iter()
        .filter(|trial| trial.order.starts_with("CPU"))
        .collect();
    let cuda_trials: Vec<_> = trials
        .iter()
        .filter(|trial| trial.order.starts_with("CUDA"))
        .collect();
    let cpu_median = median(cpu_trials.iter().map(|t| t.elapsed_micros).collect());
    let cuda_median = median(cuda_trials.iter().map(|t| t.elapsed_micros).collect());
    let all_cpu_exact_b08 = cpu_warm.output.output_fingerprint_blake3 == B08_NER_FINGERPRINT
        && cpu_trials
            .iter()
            .all(|t| t.output.output_fingerprint_blake3 == B08_NER_FINGERPRINT);
    let all_cuda_exact_b08 = gpu_warm.output.output_fingerprint_blake3 == B08_NER_FINGERPRINT
        && cuda_trials
            .iter()
            .all(|t| t.output.output_fingerprint_blake3 == B08_NER_FINGERPRINT);
    let all_cpu_repeat_output_exact = cpu_trials
        .iter()
        .all(|t| t.output.output_fingerprint_blake3 == cpu_warm.output.output_fingerprint_blake3);
    let all_cuda_repeat_output_exact = cuda_trials
        .iter()
        .all(|t| t.output.output_fingerprint_blake3 == gpu_warm.output.output_fingerprint_blake3);
    let paired_identity_exact = cpu_warm.output.identity_fingerprint_blake3
        == gpu_warm.output.identity_fingerprint_blake3
        && trials.chunks_exact(2).all(|pair| {
            pair[0].output.identity_fingerprint_blake3 == pair[1].output.identity_fingerprint_blake3
        });
    let (gpu_score_delta, boundary_crossings) = score_drift(&cpu_warm_scores, &gpu_warm_scores);
    let all_trials_valid = trials.iter().all(|t| valid(&t.output));
    let identity_qualified = paired_identity_exact
        && all_cpu_repeat_output_exact
        && all_cuda_repeat_output_exact
        && boundary_crossings == 0
        && all_trials_valid
        && valid(&cpu_warm.output)
        && valid(&gpu_warm.output);
    let status = if identity_qualified {
        "PASS_MATCHED_PROVIDER_AB"
    } else {
        "FAIL_PROVIDER_OUTPUT_DIVERGENCE"
    };
    let receipt = serde_json::json!({
        "schema":"phoenix_forge_enoch_f01_cuda_ab_v01",
        "benchmark_id":"PHOENIX_FORGE_ENOCH_F01_CUDA_AB",
        "status":status,
        "claim_scope":"matched full-source CPU/CUDA FP32 inference on Complete Enoch; no semantic-quality claim",
        "source":{"basename":"THE COMPLETE Enoch.txt","bytes":SOURCE_BYTES,"sha256":SOURCE_SHA256,"source_text_persisted":false,"parsed_document_data_persisted":false},
        "baseline":{"receipt_sha256":b08_sha,"ner_fingerprint_blake3":B08_NER_FINGERPRINT,"expected_mentions":4427},
        "model":{"revision":MODEL_REVISION,"gliner25_rs_revision":GLINER_REVISION,"precision":"FP32","intra_threads":THREADS,"runtime":format!("ONNX Runtime GPU {} DLL used by both arms", runtime.version),"assets":model_info},
        "protocol":{"region_count":regions.len(),"window_count":window_count(&source,&regions),"chunk_words":CHUNK_WORDS,"overlap_words":OVERLAP_WORDS,"threshold":THRESHOLD,"warmup_runs_per_arm":1,"measured_pairs":PAIRS,"order":"alternating CPU_then_CUDA and CUDA_then_CPU","cpu_model_load_micros":cpu_load_micros,"cuda_model_load_micros":gpu_load_micros,"cpu_warmup":cpu_warm,"cuda_warmup":gpu_warm,"trials":trials,"cpu_median_micros":cpu_median,"cuda_median_micros":cuda_median,"cuda_speedup_vs_matched_cpu":cpu_median as f64 / cuda_median.max(1) as f64,"all_cpu_runs_exact_b08":all_cpu_exact_b08,"all_cuda_runs_exact_b08":all_cuda_exact_b08,"all_cpu_repeated_outputs_exact":all_cpu_repeat_output_exact,"all_cuda_repeated_outputs_exact":all_cuda_repeat_output_exact,"matched_provider_identity_qualified":identity_qualified,"paired_identity_exact":paired_identity_exact,"score_drift":gpu_score_delta,"threshold_crossings":boundary_crossings},
        "resource_sampling":{"host_working_set_peak_bytes":null,"vram_peak_bytes":null,"gpu_utilization_samples":null,"reason":"not sampled in the first latency loop; separate resource measurement required to avoid perturbing the benchmark"},
        "retention":{"source_text_persisted":false,"parsed_document_data_persisted":false,"mention_surfaces_persisted":false,"temporary_indexes_persisted":false,"receipt_contains_only_metadata_counts_hashes_and_timings":true},
        "limits":["Strict CUDA provider registration passed, but this receipt's timed runs are not a substitute for operator-placement profile evidence.","Exact parity is output reproducibility against B08, not semantic recall/precision.","No production promotion is claimed."]
    });
    write_receipt(output_path, &receipt)?;
    println!("{status}: cpu_median_ms={:.3} cuda_median_ms={:.3} speedup={:.3}x cpu_b08_exact={} cuda_b08_exact={} paired_identity_exact={}", cpu_median as f64 / 1000.0, cuda_median as f64 / 1000.0, cpu_median as f64 / cuda_median.max(1) as f64, all_cpu_exact_b08, all_cuda_exact_b08, paired_identity_exact);
    if !identity_qualified {
        bail!("CPU/CUDA identity, repeatability, or source-integrity gate failed; inspect metadata receipt");
    }
    Ok(())
}

fn threshold_probe(
    source_path: &Path,
    model_root: &Path,
    b08_path: &Path,
    output_path: &Path,
    runtime: RuntimePins,
    thresholds: &[f32],
) -> Result<()> {
    let (source, regions, b08_sha, model_info) = preflight(
        source_path,
        model_root,
        b08_path,
        runtime.ort_sha256,
        Some(runtime.cuda_provider_sha256),
        Some(runtime.shared_provider_sha256),
    )?;
    std::env::remove_var("GLINER2_PROFILE_DIR");
    std::env::set_var("GLINER2_DEVICE", "cpu");
    std::env::remove_var("GLINER2_STRICT_DEVICE");
    gliner25_rs::init("phoenix-forge-enoch-f01-threshold-probe");
    let mut cpu = FeatureEngine::new(model_root, THREADS)
        .context("create ORT 1.30 CPU threshold-probe sessions")?;
    std::env::set_var("GLINER2_DEVICE", "cuda");
    std::env::set_var("GLINER2_STRICT_DEVICE", "1");
    let mut cuda = FeatureEngine::new(model_root, THREADS)
        .context("create strict ORT 1.30 CUDA threshold-probe sessions")?;

    let mut points = Vec::with_capacity(thresholds.len());
    for &threshold in thresholds {
        let (cpu_trial, cpu_scores) = run_trial_at_threshold(
            "CPU",
            &mut cpu,
            &source,
            &regions,
            TrialOptions {
                threshold,
                pair: None,
                order: "diagnostic",
                window_batch_size: 1,
            },
        )?;
        let (cuda_trial, cuda_scores) = run_trial_at_threshold(
            "CUDA",
            &mut cuda,
            &source,
            &regions,
            TrialOptions {
                threshold,
                pair: None,
                order: "diagnostic",
                window_batch_size: 1,
            },
        )?;
        let comparison = compare_scores(&cpu_scores, &cuda_scores, threshold);
        let cpu_matches_frozen_b08 =
            cpu_trial.output.output_fingerprint_blake3 == B08_NER_FINGERPRINT;
        let cuda_matches_frozen_b08 =
            cuda_trial.output.output_fingerprint_blake3 == B08_NER_FINGERPRINT;
        println!(
            "threshold={threshold:.3} cpu_count={} cuda_count={} cpu_ms={:.3} cuda_ms={:.3} cpu_only={} cuda_only={}",
            cpu_trial.output.count,
            cuda_trial.output.count,
            cpu_trial.elapsed_micros as f64 / 1000.0,
            cuda_trial.elapsed_micros as f64 / 1000.0,
            comparison["left_only"]["count"],
            comparison["right_only"]["count"],
        );
        points.push(serde_json::json!({
            "threshold":threshold,
            "cpu":{"elapsed_micros":cpu_trial.elapsed_micros,"output":cpu_trial.output,"matches_frozen_b08":cpu_matches_frozen_b08},
            "cuda":{"elapsed_micros":cuda_trial.elapsed_micros,"output":cuda_trial.output,"matches_frozen_b08":cuda_matches_frozen_b08},
            "comparison":comparison
        }));
    }
    drop(cuda);
    drop(cpu);
    let receipt = serde_json::json!({
        "schema":"phoenix_forge_enoch_f01_threshold_probe_v01",
        "benchmark_id":"PHOENIX_FORGE_ENOCH_F01_THRESHOLD_PROBE",
        "status":"DIAGNOSTIC_COMPLETE",
        "claim_scope":"matched CPU/CUDA Complete Enoch inference at selected confidence thresholds to diagnose provider/runtime identity divergence; not a latency or semantic-quality qualification",
        "source":{"basename":"THE COMPLETE Enoch.txt","bytes":SOURCE_BYTES,"sha256":SOURCE_SHA256,"source_text_persisted":false,"parsed_document_data_persisted":false},
        "baseline":{"receipt_sha256":b08_sha,"ner_fingerprint_blake3":B08_NER_FINGERPRINT,"expected_mentions":4427},
        "model":{"revision":MODEL_REVISION,"gliner25_rs_revision":GLINER_REVISION,"precision":"FP32","runtime":runtime.version,"runtime_note":"CPU and CUDA providers loaded from the exact same ONNX Runtime DLL build","intra_threads":THREADS,"assets":model_info},
        "protocol":{"region_count":regions.len(),"window_count":window_count(&source,&regions),"chunk_words":CHUNK_WORDS,"overlap_words":OVERLAP_WORDS,"thresholds":thresholds,"warmup_runs":0,"points":points},
        "retention":{"source_text_persisted":false,"parsed_document_data_persisted":false,"mention_surfaces_persisted":false,"temporary_indexes_persisted":false,"receipt_contains_only_metadata_counts_hashes_and_timings":true},
        "limits":["Only threshold sensitivity is diagnosed; the lower and upper thresholds are not candidate production settings.","No semantic-quality claim or production promotion is made."]
    });
    write_receipt(output_path, &receipt)?;
    Ok(())
}

fn batch_scout(
    source_path: &Path,
    model_root: &Path,
    b08_path: &Path,
    output_path: &Path,
    runtime: RuntimePins,
) -> Result<()> {
    let (source, regions, b08_sha, model_info) = preflight(
        source_path,
        model_root,
        b08_path,
        runtime.ort_sha256,
        Some(runtime.cuda_provider_sha256),
        Some(runtime.shared_provider_sha256),
    )?;
    std::env::remove_var("GLINER2_PROFILE_DIR");
    std::env::set_var("GLINER2_DEVICE", "cuda");
    std::env::set_var("GLINER2_STRICT_DEVICE", "1");
    gliner25_rs::init("phoenix-forge-enoch-f02-window-batch-scout");
    let mut engine = FeatureEngine::new(model_root, THREADS)
        .context("create strict CUDA sessions for window-batch scout")?;
    let batch_sizes = [1_usize, 2, 4, 8];
    let mut baseline: Option<(usize, String, String, Vec<ScoreRow>)> = None;
    let mut points = Vec::with_capacity(batch_sizes.len());
    let mut exact_parity = true;
    for batch_size in batch_sizes {
        let (trial, scores) = run_trial_at_threshold(
            "CUDA",
            &mut engine,
            &source,
            &regions,
            TrialOptions {
                threshold: THRESHOLD,
                pair: None,
                order: "batch_scout",
                window_batch_size: batch_size,
            },
        )?;
        let same_identity;
        let same_output;
        let comparison;
        if let Some((base_count, base_identity, base_output, base_scores)) = &baseline {
            same_identity = trial.output.count == *base_count
                && trial.output.identity_fingerprint_blake3 == *base_identity;
            same_output = same_identity && trial.output.output_fingerprint_blake3 == *base_output;
            comparison = compare_scores(base_scores, &scores, THRESHOLD);
        } else {
            same_identity = true;
            same_output = true;
            comparison = compare_scores(&scores, &scores, THRESHOLD);
            baseline = Some((
                trial.output.count,
                trial.output.identity_fingerprint_blake3.clone(),
                trial.output.output_fingerprint_blake3.clone(),
                scores,
            ));
        }
        exact_parity &= same_output;
        println!(
            "window_batch={} count={} elapsed_ms={:.3} same_identity_as_batch1={} same_full_output_as_batch1={}",
            batch_size,
            trial.output.count,
            trial.elapsed_micros as f64 / 1000.0,
            same_identity,
            same_output,
        );
        points.push(serde_json::json!({
            "window_batch_size":batch_size,
            "elapsed_micros":trial.elapsed_micros,
            "output":trial.output,
            "same_identity_as_batch1":same_identity,
            "same_full_output_as_batch1":same_output,
            "score_identity_comparison_vs_batch1":comparison
        }));
    }
    drop(engine);
    let receipt = serde_json::json!({
        "schema":"phoenix_forge_enoch_f02_window_batch_scout_v01",
        "benchmark_id":"PHOENIX_FORGE_ENOCH_F02_WINDOW_BATCH_SCOUT",
        "status":if exact_parity {"SCOUT_PARITY_PASS"} else {"SCOUT_PARITY_FAIL"},
        "claim_scope":"single strict CUDA pass per encoder batch size; scout only, not a performance qualification",
        "source":{"basename":"THE COMPLETE Enoch.txt","bytes":SOURCE_BYTES,"sha256":SOURCE_SHA256,"source_text_persisted":false,"parsed_document_data_persisted":false},
        "baseline":{"receipt_sha256":b08_sha,"ner_fingerprint_blake3":B08_NER_FINGERPRINT,"expected_mentions":4427},
        "model":{"revision":MODEL_REVISION,"gliner25_rs_revision":GLINER_REVISION,"precision":"FP32","runtime":runtime.version,"provider":"CUDAExecutionProvider (strict registration)","intra_threads":THREADS,"assets":model_info},
        "protocol":{"region_count":regions.len(),"window_count":window_count(&source,&regions),"chunk_words":CHUNK_WORDS,"overlap_words":OVERLAP_WORDS,"threshold":THRESHOLD,"warmup_runs":0,"batch_sizes":batch_sizes,"points":points},
        "retention":{"source_text_persisted":false,"parsed_document_data_persisted":false,"mention_surfaces_persisted":false,"temporary_indexes_persisted":false,"receipt_contains_only_metadata_counts_hashes_and_timings":true},
        "limits":["One run per batch size is only a scout; latency ranking requires interleaved repeated pairs.","Batch size 1 is the serial code path for this runtime and does not establish frozen B08 parity.","No semantic-quality claim or production promotion is made."]
    });
    write_receipt(output_path, &receipt)?;
    Ok(())
}

fn cache_probe(
    source_path: &Path,
    model_root: &Path,
    b08_path: &Path,
    output_path: &Path,
    runtime: RuntimePins,
) -> Result<()> {
    ensure!(
        !output_path.exists(),
        "refusing to overwrite an existing cache receipt"
    );
    let (source, regions, b08_sha, model_info) = preflight(
        source_path,
        model_root,
        b08_path,
        runtime.ort_sha256,
        Some(runtime.cuda_provider_sha256),
        Some(runtime.shared_provider_sha256),
    )?;
    cache_probe_with_provider(
        CacheProbeInput {
            source,
            regions,
            b08_sha,
            model_info,
        },
        model_root,
        output_path,
        CacheProviderSpec {
            runtime_version: runtime.version,
            provider: "CUDAExecutionProvider",
            device: "cuda",
            strict_device: true,
            init_name: "phoenix-forge-enoch-f03-transient-cache",
            schema: "phoenix_forge_enoch_f03_transient_ner_cache_v02",
            benchmark_id: "PHOENIX_FORGE_ENOCH_F03_TRANSIENT_NER_CACHE",
        },
    )
}

fn cache_probe_cpu(
    source_path: &Path,
    model_root: &Path,
    b08_path: &Path,
    output_path: &Path,
) -> Result<()> {
    ensure!(
        !output_path.exists(),
        "refusing to overwrite an existing CPU cache receipt"
    );
    let (source, regions, b08_sha, model_info) = preflight(
        source_path,
        model_root,
        b08_path,
        B08_CPU_ORT_DLL_SHA256,
        None,
        None,
    )?;
    cache_probe_with_provider(
        CacheProbeInput {
            source,
            regions,
            b08_sha,
            model_info,
        },
        model_root,
        output_path,
        CacheProviderSpec {
            runtime_version: "1.30.0",
            provider: "CPUExecutionProvider",
            device: "cpu",
            strict_device: false,
            init_name: "phoenix-forge-enoch-f03-cpu-cache",
            schema: "phoenix_forge_enoch_f03_cpu_transient_ner_cache_v01",
            benchmark_id: "PHOENIX_FORGE_ENOCH_F03_CPU_TRANSIENT_NER_CACHE",
        },
    )
}

fn cache_hit_benchmark_cpu(
    source_path: &Path,
    model_root: &Path,
    b08_path: &Path,
    output_path: &Path,
) -> Result<()> {
    ensure!(
        !output_path.exists(),
        "refusing to overwrite an existing CPU cache performance receipt"
    );
    let (source, regions, b08_sha, model_info) = preflight(
        source_path,
        model_root,
        b08_path,
        B08_CPU_ORT_DLL_SHA256,
        None,
        None,
    )?;
    std::env::remove_var("GLINER2_PROFILE_DIR");
    std::env::set_var("GLINER2_DEVICE", "cpu");
    std::env::remove_var("GLINER2_STRICT_DEVICE");
    gliner25_rs::init("phoenix-forge-enoch-f03-cpu-cache-performance");
    let model_started = Instant::now();
    let mut engine = FeatureEngine::new(model_root, THREADS)
        .context("create pinned CPU sessions for cache-hit benchmark")?;
    let model_load_micros = elapsed(model_started);
    let labels: Vec<String> = LABELS.iter().map(|label| (*label).to_owned()).collect();
    let dependency =
        cache_dependency_fingerprint(&model_info, "1.30.0", "CPUExecutionProvider", THRESHOLD)?;
    let mut cache = vec![None; regions.len()];

    // This initial full pass warms the pinned session and seeds only an
    // in-process cache. It is checked against B08 but excluded from timings.
    let warm = infer_with_cache(
        &mut engine,
        &source,
        &regions,
        &labels,
        THRESHOLD,
        dependency,
        &mut cache,
    )?;
    let warm_summary = summarize(&source, &regions, &warm.mentions);
    let warm_exact = warm_summary.count == B08_NER_COUNT
        && warm_summary.output_fingerprint_blake3 == B08_NER_FINGERPRINT
        && warm.windows_executed == window_count(&source, &regions)
        && warm.cache_misses == regions.len();
    ensure!(
        warm_exact && valid(&warm_summary),
        "cache benchmark warmup failed frozen B08 gate"
    );
    let warm_elapsed_micros = warm.elapsed_micros;
    drop((warm, warm_summary));

    let mut pairs = Vec::with_capacity(6);
    let mut cached_samples = Vec::with_capacity(6);
    let mut clean_samples = Vec::with_capacity(6);
    let mut all_exact = true;
    let mut all_cached_hits = true;
    let mut all_candidate_pairs_won = true;

    for pair in 1..=6usize {
        // Alternate adjacent order to limit monotonic thermal/scheduling bias.
        let order = if pair % 2 == 1 {
            ["cache", "clean"]
        } else {
            ["clean", "cache"]
        };
        let mut cache_elapsed_micros = 0u64;
        let mut clean_elapsed_micros = 0u64;
        let mut cache_summary: Option<MentionSummary> = None;
        let mut clean_summary: Option<MentionSummary> = None;
        let mut cache_hits = 0usize;
        let mut cache_misses = 0usize;
        let mut cache_windows_executed = 0usize;
        let mut cache_windows_avoided = 0usize;

        for arm in order {
            if arm == "cache" {
                let pass = infer_with_cache(
                    &mut engine,
                    &source,
                    &regions,
                    &labels,
                    THRESHOLD,
                    dependency,
                    &mut cache,
                )?;
                cache_elapsed_micros = pass.elapsed_micros;
                cache_hits = pass.cache_hits;
                cache_misses = pass.cache_misses;
                cache_windows_executed = pass.windows_executed;
                cache_windows_avoided = pass.windows_avoided;
                cache_summary = Some(summarize(&source, &regions, &pass.mentions));
                drop(pass);
            } else {
                let clean_started = Instant::now();
                let mentions = infer_all_at_batch(&mut engine, &source, &regions, THRESHOLD, 1)?;
                clean_elapsed_micros = elapsed(clean_started);
                clean_summary = Some(summarize(&source, &regions, &mentions));
                drop(mentions);
            }
        }

        let cache_summary = cache_summary.context("cache arm missing from pair")?;
        let clean_summary = clean_summary.context("clean arm missing from pair")?;
        let cache_exact_b08 = cache_summary.count == B08_NER_COUNT
            && cache_summary.output_fingerprint_blake3 == B08_NER_FINGERPRINT;
        let clean_exact_b08 = clean_summary.count == B08_NER_COUNT
            && clean_summary.output_fingerprint_blake3 == B08_NER_FINGERPRINT;
        let same_pair_exact = cache_summary.count == clean_summary.count
            && cache_summary.output_fingerprint_blake3 == clean_summary.output_fingerprint_blake3;
        let cache_full_hit = cache_hits == regions.len()
            && cache_misses == 0
            && cache_windows_executed == 0
            && cache_windows_avoided == window_count(&source, &regions);
        let correctness = valid(&cache_summary)
            && valid(&clean_summary)
            && cache_exact_b08
            && clean_exact_b08
            && same_pair_exact
            && cache_full_hit;
        let candidate_won = cache_elapsed_micros < clean_elapsed_micros;
        all_exact &= correctness;
        all_cached_hits &= cache_full_hit;
        all_candidate_pairs_won &= candidate_won;
        cached_samples.push(cache_elapsed_micros);
        clean_samples.push(clean_elapsed_micros);
        pairs.push(serde_json::json!({
            "pair":pair,
            "order":order,
            "cache_elapsed_micros":cache_elapsed_micros,
            "clean_elapsed_micros":clean_elapsed_micros,
            "cache_hits":cache_hits,
            "cache_misses":cache_misses,
            "cache_windows_executed":cache_windows_executed,
            "cache_windows_avoided":cache_windows_avoided,
            "cache_count":cache_summary.count,
            "clean_count":clean_summary.count,
            "cache_fingerprint_blake3":cache_summary.output_fingerprint_blake3,
            "clean_fingerprint_blake3":clean_summary.output_fingerprint_blake3,
            "cache_exact_frozen_b08":cache_exact_b08,
            "clean_exact_frozen_b08":clean_exact_b08,
            "same_pair_exact":same_pair_exact,
            "correctness_gate_pass":correctness,
            "cache_arm_won":candidate_won
        }));
    }

    let cache_median = median(cached_samples.clone());
    let clean_median = median(clean_samples.clone());
    let speedup = if cache_median > 0 {
        clean_median as f64 / cache_median as f64
    } else {
        f64::INFINITY
    };
    let correctness_gate_pass = warm_exact && all_exact && all_cached_hits;
    let performance_gate_pass = speedup >= 1.03 && all_candidate_pairs_won;
    let status = if correctness_gate_pass && performance_gate_pass {
        "PASS_CACHE_HIT_BENCHMARK"
    } else if correctness_gate_pass {
        "CORRECTNESS_PASS_NO_QUALIFIED_SPEEDUP"
    } else {
        "FAIL_CACHE_HIT_BENCHMARK_CORRECTNESS"
    };
    let source_hash = SOURCE_SHA256;
    let receipt = serde_json::json!({
        "schema":"phoenix_forge_enoch_f03_cpu_cache_hit_benchmark_v01",
        "benchmark_id":"PHOENIX_FORGE_ENOCH_F03_CPU_CACHE_HIT_BENCHMARK_R1",
        "status":status,
        "source":{"basename":"THE COMPLETE Enoch.txt","bytes":SOURCE_BYTES,"sha256":source_hash,"source_text_persisted":false,"parsed_document_data_persisted":false},
        "baseline":{"receipt_sha256":b08_sha,"mention_count":B08_NER_COUNT,"fingerprint_blake3":B08_NER_FINGERPRINT},
        "model":{"runtime":"1.30.0","provider":"CPUExecutionProvider","precision":"FP32","intra_threads":THREADS,"model_load_micros":model_load_micros,"asset_manifest_sha256":model_info.asset_manifest_sha256,"ort_dll_sha256":model_info.onnxruntime_dll_sha256},
        "protocol":{"measurement":"warm in-process full clean inference versus unchanged cache refresh; NER inference only; model startup excluded","pair_count":6,"order":"alternating cache_then_clean and clean_then_cache","initial_warm_cache_elapsed_micros":warm_elapsed_micros,"regions":regions.len(),"full_source_windows":window_count(&source,&regions),"median_cache_micros":cache_median,"median_clean_micros":clean_median,"clean_over_cache_speedup":speedup,"cache_samples_micros":cached_samples,"clean_samples_micros":clean_samples,"all_six_pairs_cache_won":all_candidate_pairs_won,"all_outputs_exact_to_frozen_b08_and_each_other":all_exact,"all_cache_refreshes_hit_every_region":all_cached_hits,"minimum_required_speedup":1.03,"pairs":pairs},
        "gates":{"correctness_pass":correctness_gate_pass,"performance_pass":performance_gate_pass,"final_pass":correctness_gate_pass && performance_gate_pass},
        "retention":{"source_text_persisted":false,"parsed_document_data_persisted":false,"mention_surfaces_persisted":false,"cache_payload_persisted":false,"receipt_contains_only_counts_hashes_timings_and_boundary_metrics":true},
        "claim_scope":"Complete Enoch only; in-process unchanged-revision CPU cache refresh versus clean full NER inference, same preloaded model session; no semantic-quality or persistent-cache claim",
        "limits":["Six paired samples qualify the unchanged-revision NER hot path only; they do not measure edit latency, parse, graph assembly, session startup, multiple files, or durable cache lifecycle.","Cache and parsed data are memory-only and dropped before receipt write.","Correctness and speed are benchmark findings for this pinned host, model, and runtime only."] ,
        "build":{}
    });

    // The receipt is metadata-only. Drop parsed source, cache payloads and all
    // per-run summaries before touching the filesystem.
    let cache_entries = cache.iter().filter(|entry| entry.is_some()).count();
    let cache_mentions = cache
        .iter()
        .flatten()
        .map(|entry| entry.mentions.len())
        .sum::<usize>();
    drop((source, regions, cache, engine, model_info, labels));
    let mut receipt = receipt;
    receipt["retention"]["dropped_cache_entries_before_receipt_write"] =
        serde_json::json!(cache_entries);
    receipt["retention"]["dropped_cache_mentions_before_receipt_write"] =
        serde_json::json!(cache_mentions);
    receipt["build"]["runner_source_sha256"] = serde_json::json!(hash_file(
        &PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src/main.rs")
    )?);
    receipt["build"]["executable_sha256"] =
        serde_json::json!(hash_file(&std::env::current_exe()?)?);
    write_receipt(output_path, &receipt)?;
    ensure!(
        correctness_gate_pass,
        "CPU cache benchmark correctness gate failed; see metadata receipt"
    );
    ensure!(
        performance_gate_pass,
        "CPU cache benchmark did not meet the paired speed gate; see metadata receipt"
    );
    Ok(())
}

fn cache_edit_benchmark_cpu(
    source_path: &Path,
    model_root: &Path,
    b08_path: &Path,
    output_path: &Path,
) -> Result<()> {
    ensure!(
        !output_path.exists(),
        "refusing to overwrite an existing CPU cache-edit benchmark receipt"
    );
    let (source, regions, b08_sha, model_info) = preflight(
        source_path,
        model_root,
        b08_path,
        B08_CPU_ORT_DLL_SHA256,
        None,
        None,
    )?;
    std::env::remove_var("GLINER2_PROFILE_DIR");
    std::env::set_var("GLINER2_DEVICE", "cpu");
    std::env::remove_var("GLINER2_STRICT_DEVICE");
    gliner25_rs::init("phoenix-forge-enoch-f03-cpu-cache-edit-benchmark");
    let model_started = Instant::now();
    let mut engine = FeatureEngine::new(model_root, THREADS)
        .context("create pinned CPU sessions for cache-edit benchmark")?;
    let model_load_micros = elapsed(model_started);
    let labels: Vec<String> = LABELS.iter().map(|label| (*label).to_owned()).collect();
    let dependency =
        cache_dependency_fingerprint(&model_info, "1.30.0", "CPUExecutionProvider", THRESHOLD)?;
    let full_windows = window_count(&source, &regions);
    let mut baseline_cache = vec![None; regions.len()];

    // Seed one in-memory cache and require exact agreement with frozen B08.
    // The seed pass is deliberately excluded from all candidate timings.
    let warm = infer_with_cache(
        &mut engine,
        &source,
        &regions,
        &labels,
        THRESHOLD,
        dependency,
        &mut baseline_cache,
    )?;
    let warm_summary = summarize(&source, &regions, &warm.mentions);
    let warm_exact = warm_summary.count == B08_NER_COUNT
        && warm_summary.output_fingerprint_blake3 == B08_NER_FINGERPRINT
        && valid(&warm_summary)
        && warm.cache_hits == 0
        && warm.cache_misses == regions.len()
        && warm.windows_executed == full_windows;
    ensure!(warm_exact, "cache-edit warmup failed frozen B08 gate");
    let warm_elapsed_micros = warm.elapsed_micros;
    let warm_output_fingerprint = warm_summary.output_fingerprint_blake3.clone();
    drop((warm, warm_summary));

    // These are in-memory perturbations only. The source revisions and all
    // mention/cache payloads are dropped before writing the metadata receipt.
    let insertion_region = 12usize;
    let mut inserted_source = source.clone();
    inserted_source.insert_str(regions[insertion_region].start, "qzxvtest ");
    let inserted_regions = regions_for_source(&inserted_source)?;

    let deletion_region = 18usize;
    let deletion_body = &source[regions[deletion_region].start..regions[deletion_region].end];
    let delete_len = deletion_body
        .char_indices()
        .find(|(_, ch)| ch.is_whitespace())
        .map(|(offset, ch)| offset + ch.len_utf8())
        .context("could not select UTF-8-safe transient deletion span")?;
    let mut deleted_source = source.clone();
    deleted_source.replace_range(
        regions[deletion_region].start..regions[deletion_region].start + delete_len,
        "",
    );
    let deleted_regions = regions_for_source(&deleted_source)?;

    let insertion = cache_edit_case_cpu(
        &mut engine,
        CacheEditCase {
            source: &inserted_source,
            regions: &inserted_regions,
            baseline_cache: &baseline_cache,
            labels: &labels,
            dependency,
            changed_region: insertion_region,
            edit_name: "single_chapter_insertion",
            pair_count: 3,
        },
    )?;
    let deletion = cache_edit_case_cpu(
        &mut engine,
        CacheEditCase {
            source: &deleted_source,
            regions: &deleted_regions,
            baseline_cache: &baseline_cache,
            labels: &labels,
            dependency,
            changed_region: deletion_region,
            edit_name: "single_chapter_content_deletion",
            pair_count: 3,
        },
    )?;
    let correctness_pass = warm_exact && insertion.1 && deletion.1;
    let performance_pass = insertion.2 && deletion.2;
    let status = if correctness_pass && performance_pass {
        "PASS_CACHE_EDIT_BENCHMARK"
    } else if correctness_pass {
        "CORRECTNESS_PASS_NO_QUALIFIED_EDIT_SPEEDUP"
    } else {
        "FAIL_CACHE_EDIT_BENCHMARK_CORRECTNESS"
    };

    let retained_cache_entries = baseline_cache
        .iter()
        .filter(|entry| entry.is_some())
        .count();
    let retained_cache_mentions = baseline_cache
        .iter()
        .flatten()
        .map(|entry| entry.mentions.len())
        .sum::<usize>();
    let region_count = regions.len();
    let model_manifest_sha256 = model_info.asset_manifest_sha256.clone();
    let ort_dll_sha256 = model_info.onnxruntime_dll_sha256.clone();

    let receipt = serde_json::json!({
        "schema":"phoenix_forge_enoch_f03_cpu_cache_edit_benchmark_v01",
        "benchmark_id":"PHOENIX_FORGE_ENOCH_F03_CPU_CACHE_EDIT_BENCHMARK_R1",
        "status":status,
        "source":{"basename":"THE COMPLETE Enoch.txt","bytes":SOURCE_BYTES,"sha256":SOURCE_SHA256,"source_text_persisted":false,"parsed_document_data_persisted":false},
        "baseline":{"receipt_sha256":b08_sha,"mention_count":B08_NER_COUNT,"fingerprint_blake3":B08_NER_FINGERPRINT,"warm_cache_fingerprint_blake3":warm_output_fingerprint},
        "model":{"runtime":"1.30.0","provider":"CPUExecutionProvider","precision":"FP32","intra_threads":THREADS,"model_load_micros":model_load_micros,"asset_manifest_sha256":model_manifest_sha256,"ort_dll_sha256":ort_dll_sha256},
        "protocol":{"measurement":"warm in-process CPU cache with one chapter-local insertion or deletion versus clean full NER rebuild; model startup and cache seeding excluded","pairs_per_edit":3,"orders":["incremental_then_clean","clean_then_incremental","incremental_then_clean"],"full_source_regions":region_count,"full_source_windows":full_windows,"warm_cache_seed_elapsed_micros":warm_elapsed_micros,"minimum_required_speedup":1.03,"insertion":insertion.0,"deletion":deletion.0},
        "gates":{"correctness_pass":correctness_pass,"performance_pass":performance_pass,"final_pass":correctness_pass && performance_pass},
        "retention":{"source_text_persisted":false,"parsed_document_data_persisted":false,"mention_surfaces_persisted":false,"cache_payload_persisted":false,"cache_dropped_before_receipt_write":true,"dropped_cache_entries_before_receipt_write":retained_cache_entries,"dropped_cache_mentions_before_receipt_write":retained_cache_mentions,"receipt_contains_only_counts_hashes_timings_and_boundary_metrics":true},
        "claim_scope":"Complete Enoch only; repeated CPU in-process single-region insertion/deletion NER inference versus clean full NER rebuild on one preloaded session; no semantic-quality or persistent-cache claim",
        "limits":["Three paired samples per edit characterize this pinned host, model, and runtime; they do not measure parse, graph assembly, startup, multiple sources, or durable cache lifecycle.","Each candidate starts from a clone of the same warmed baseline cache; candidate correctness is compared to the paired clean rebuild and repeated fingerprints.","Only metadata is written. Source revisions, parsed regions, mentions, and cache payloads are dropped before receipt creation."],
        "build":{}
    });
    drop((
        baseline_cache,
        engine,
        source,
        regions,
        inserted_source,
        inserted_regions,
        deleted_source,
        deleted_regions,
        labels,
        model_info,
    ));
    let mut receipt = receipt;
    receipt["build"]["runner_source_sha256"] = serde_json::json!(hash_file(
        &PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src/main.rs")
    )?);
    receipt["build"]["executable_sha256"] =
        serde_json::json!(hash_file(&std::env::current_exe()?)?);
    write_receipt(output_path, &receipt)?;
    ensure!(
        correctness_pass,
        "cache-edit correctness gate failed; see metadata receipt"
    );
    ensure!(
        performance_pass,
        "cache-edit paired speed gate failed; see metadata receipt"
    );
    Ok(())
}

fn cache_edit_case_cpu(
    engine: &mut FeatureEngine,
    case: CacheEditCase<'_>,
) -> Result<(serde_json::Value, bool, bool)> {
    ensure!(
        case.changed_region < case.regions.len(),
        "changed region index is out of bounds"
    );
    let mut pairs = Vec::with_capacity(case.pair_count);
    let mut incremental_samples = Vec::with_capacity(case.pair_count);
    let mut clean_samples = Vec::with_capacity(case.pair_count);
    let mut first_incremental_fingerprint: Option<String> = None;
    let mut first_clean_fingerprint: Option<String> = None;
    let mut correctness_pass = true;
    let mut all_incremental_won = true;
    let expected_windows = window_count(
        case.source,
        &case.regions[case.changed_region..=case.changed_region],
    );
    let total_windows = window_count(case.source, case.regions);

    for pair in 1..=case.pair_count {
        let order = if pair % 2 == 1 {
            ["incremental", "clean"]
        } else {
            ["clean", "incremental"]
        };
        let mut pair_cache = case.baseline_cache.to_vec();
        let mut incremental_summary: Option<MentionSummary> = None;
        let mut clean_summary: Option<MentionSummary> = None;
        let mut incremental_elapsed_micros = 0u64;
        let mut clean_elapsed_micros = 0u64;
        let mut cache_hits = 0usize;
        let mut cache_misses = 0usize;
        let mut windows_executed = 0usize;
        let mut windows_avoided = 0usize;

        for arm in order {
            if arm == "incremental" {
                let pass = infer_with_cache(
                    engine,
                    case.source,
                    case.regions,
                    case.labels,
                    THRESHOLD,
                    case.dependency,
                    &mut pair_cache,
                )?;
                incremental_elapsed_micros = pass.elapsed_micros;
                cache_hits = pass.cache_hits;
                cache_misses = pass.cache_misses;
                windows_executed = pass.windows_executed;
                windows_avoided = pass.windows_avoided;
                incremental_summary = Some(summarize(case.source, case.regions, &pass.mentions));
                drop(pass);
            } else {
                let started = Instant::now();
                let mentions = infer_all_at_batch(engine, case.source, case.regions, THRESHOLD, 1)?;
                clean_elapsed_micros = elapsed(started);
                clean_summary = Some(summarize(case.source, case.regions, &mentions));
                drop(mentions);
            }
        }

        let incremental_summary = incremental_summary.context("incremental cache arm missing")?;
        let clean_summary = clean_summary.context("clean full rebuild arm missing")?;
        let same_pair_exact = incremental_summary.count == clean_summary.count
            && incremental_summary.output_fingerprint_blake3
                == clean_summary.output_fingerprint_blake3;
        let cache_coverage = cache_hits + 1 == case.regions.len()
            && cache_misses == 1
            && windows_executed == expected_windows
            && windows_avoided + windows_executed == total_windows;
        let outputs_valid = valid(&incremental_summary) && valid(&clean_summary);
        let repeated_incremental = first_incremental_fingerprint
            .as_ref()
            .is_none_or(|prior| prior == &incremental_summary.output_fingerprint_blake3);
        let repeated_clean = first_clean_fingerprint
            .as_ref()
            .is_none_or(|prior| prior == &clean_summary.output_fingerprint_blake3);
        if first_incremental_fingerprint.is_none() {
            first_incremental_fingerprint =
                Some(incremental_summary.output_fingerprint_blake3.clone());
        }
        if first_clean_fingerprint.is_none() {
            first_clean_fingerprint = Some(clean_summary.output_fingerprint_blake3.clone());
        }
        let pair_correct = same_pair_exact
            && cache_coverage
            && outputs_valid
            && repeated_incremental
            && repeated_clean;
        let incremental_won = incremental_elapsed_micros < clean_elapsed_micros;
        correctness_pass &= pair_correct;
        all_incremental_won &= incremental_won;
        incremental_samples.push(incremental_elapsed_micros);
        clean_samples.push(clean_elapsed_micros);
        pairs.push(serde_json::json!({
            "pair":pair,
            "order":order,
            "incremental_elapsed_micros":incremental_elapsed_micros,
            "clean_full_rebuild_elapsed_micros":clean_elapsed_micros,
            "cache_hits":cache_hits,
            "cache_misses":cache_misses,
            "windows_executed":windows_executed,
            "windows_avoided":windows_avoided,
            "incremental_count":incremental_summary.count,
            "clean_count":clean_summary.count,
            "incremental_fingerprint_blake3":incremental_summary.output_fingerprint_blake3,
            "clean_fingerprint_blake3":clean_summary.output_fingerprint_blake3,
            "same_pair_exact":same_pair_exact,
            "cache_coverage_pass":cache_coverage,
            "outputs_valid":outputs_valid,
            "repeated_fingerprints_stable":repeated_incremental && repeated_clean,
            "correctness_pass":pair_correct,
            "incremental_won":incremental_won
        }));
        drop((pair_cache, incremental_summary, clean_summary));
    }

    let incremental_median = median(incremental_samples.clone());
    let clean_median = median(clean_samples.clone());
    let speedup = clean_median as f64 / incremental_median.max(1) as f64;
    let performance_pass = speedup >= 1.03 && all_incremental_won;
    Ok((
        serde_json::json!({
            "edit":case.edit_name,
            "changed_region_index":case.changed_region,
            "region_count":case.regions.len(),
            "revision_sha256":sha256(case.source.as_bytes()),
            "changed_region_windows":expected_windows,
            "total_revision_windows":total_windows,
            "pairs":pairs,
            "incremental_samples_micros":incremental_samples,
            "clean_full_rebuild_samples_micros":clean_samples,
            "median_incremental_micros":incremental_median,
            "median_clean_full_rebuild_micros":clean_median,
            "clean_over_incremental_speedup":speedup,
            "all_pairs_incremental_won":all_incremental_won,
            "correctness_pass":correctness_pass,
            "performance_pass":performance_pass,
            "final_pass":correctness_pass && performance_pass
        }),
        correctness_pass,
        performance_pass,
    ))
}

fn cache_probe_with_provider(
    input: CacheProbeInput,
    model_root: &Path,
    output_path: &Path,
    provider: CacheProviderSpec,
) -> Result<()> {
    let CacheProbeInput {
        source,
        regions,
        b08_sha,
        model_info,
    } = input;
    std::env::remove_var("GLINER2_PROFILE_DIR");
    std::env::set_var("GLINER2_DEVICE", provider.device);
    if provider.strict_device {
        std::env::set_var("GLINER2_STRICT_DEVICE", "1");
    } else {
        std::env::remove_var("GLINER2_STRICT_DEVICE");
    }
    gliner25_rs::init(provider.init_name);
    let loaded = Instant::now();
    let mut engine = FeatureEngine::new(model_root, THREADS)
        .context("create pinned execution-provider sessions for transient chapter-cache probe")?;
    let model_load_micros = elapsed(loaded);
    let labels: Vec<String> = LABELS.iter().map(|label| (*label).to_owned()).collect();
    let dependency = cache_dependency_fingerprint(
        &model_info,
        provider.runtime_version,
        provider.provider,
        THRESHOLD,
    )?;
    let mut cache = vec![None; regions.len()];

    let initial = infer_with_cache(
        &mut engine,
        &source,
        &regions,
        &labels,
        THRESHOLD,
        dependency,
        &mut cache,
    )?;
    let initial_summary = summarize(&source, &regions, &initial.mentions);
    let unchanged = infer_with_cache(
        &mut engine,
        &source,
        &regions,
        &labels,
        THRESHOLD,
        dependency,
        &mut cache,
    )?;
    let unchanged_summary = summarize(&source, &regions, &unchanged.mentions);
    let unchanged_exact = initial_summary.count == unchanged_summary.count
        && initial_summary.output_fingerprint_blake3 == unchanged_summary.output_fingerprint_blake3;
    // Keep a baseline snapshot so the deletion fixture changes exactly one
    // chapter, independent of the insertion fixture's already-edited slot.
    let mut deletion_cache = cache.clone();

    let edit_region_index = 12usize;
    let insertion = "qzxvtest ";
    let mut edited_source = source.clone();
    edited_source.insert_str(regions[edit_region_index].start, insertion);
    let edited_regions = regions_for_source(&edited_source)?;
    let edited_incremental = infer_with_cache(
        &mut engine,
        &edited_source,
        &edited_regions,
        &labels,
        THRESHOLD,
        dependency,
        &mut cache,
    )?;
    let edited_incremental_summary = summarize(
        &edited_source,
        &edited_regions,
        &edited_incremental.mentions,
    );
    let clean_edited_started = Instant::now();
    let clean_edited =
        infer_all_at_batch(&mut engine, &edited_source, &edited_regions, THRESHOLD, 1)?;
    let clean_edited_micros = elapsed(clean_edited_started);
    let clean_edited_summary = summarize(&edited_source, &edited_regions, &clean_edited);
    let edited_exact = edited_incremental_summary.count == clean_edited_summary.count
        && edited_incremental_summary.output_fingerprint_blake3
            == clean_edited_summary.output_fingerprint_blake3;
    let rebind = verify_downstream_rebind(
        &source,
        &regions,
        &edited_source,
        &edited_regions,
        &edited_incremental.mentions,
        edit_region_index,
        dependency,
        &cache,
    )?;

    let deletion_region_index = 18usize;
    let deletion_body =
        &source[regions[deletion_region_index].start..regions[deletion_region_index].end];
    let delete_len = deletion_body
        .char_indices()
        .find(|(_, ch)| ch.is_whitespace())
        .map(|(offset, ch)| offset + ch.len_utf8())
        .context("could not select a UTF-8-safe in-memory chapter deletion span")?;
    let mut deleted_source = source.clone();
    deleted_source.replace_range(
        regions[deletion_region_index].start..regions[deletion_region_index].start + delete_len,
        "",
    );
    let deleted_regions = regions_for_source(&deleted_source)?;
    let deleted_incremental = infer_with_cache(
        &mut engine,
        &deleted_source,
        &deleted_regions,
        &labels,
        THRESHOLD,
        dependency,
        &mut deletion_cache,
    )?;
    let deleted_incremental_summary = summarize(
        &deleted_source,
        &deleted_regions,
        &deleted_incremental.mentions,
    );
    let clean_deleted_started = Instant::now();
    let clean_deleted =
        infer_all_at_batch(&mut engine, &deleted_source, &deleted_regions, THRESHOLD, 1)?;
    let clean_deleted_micros = elapsed(clean_deleted_started);
    let clean_deleted_summary = summarize(&deleted_source, &deleted_regions, &clean_deleted);
    let deleted_exact = deleted_incremental_summary.count == clean_deleted_summary.count
        && deleted_incremental_summary.output_fingerprint_blake3
            == clean_deleted_summary.output_fingerprint_blake3;
    let deletion_fixture_peak_cache_bytes =
        packed_cache_bytes(&cache) + packed_cache_bytes(&deletion_cache);

    let changed_threshold = 0.51_f32;
    let changed_dependency = cache_dependency_fingerprint(
        &model_info,
        provider.runtime_version,
        provider.provider,
        changed_threshold,
    )?;
    let invalidated = infer_with_cache(
        &mut engine,
        &source,
        &regions,
        &labels,
        changed_threshold,
        changed_dependency,
        &mut cache,
    )?;
    let invalidated_summary = summarize(&source, &regions, &invalidated.mentions);
    let clean_invalidated_started = Instant::now();
    let clean_invalidated =
        infer_all_at_batch(&mut engine, &source, &regions, changed_threshold, 1)?;
    let clean_invalidated_micros = elapsed(clean_invalidated_started);
    let clean_invalidated_summary = summarize(&source, &regions, &clean_invalidated);
    let invalidation_exact = invalidated_summary.count == clean_invalidated_summary.count
        && invalidated_summary.output_fingerprint_blake3
            == clean_invalidated_summary.output_fingerprint_blake3;
    let cache_entry_count = cache.iter().filter(|entry| entry.is_some()).count();
    let cached_mention_count = cache
        .iter()
        .filter_map(Option::as_ref)
        .map(|entry| entry.mentions.len())
        .sum::<usize>();
    let estimated_cache_bytes = packed_cache_bytes(&cache);
    let deletion_cache_entry_count = deletion_cache
        .iter()
        .filter(|entry| entry.is_some())
        .count();
    let deletion_cache_mention_count = deletion_cache
        .iter()
        .filter_map(Option::as_ref)
        .map(|entry| entry.mentions.len())
        .sum::<usize>();
    drop(cache);
    drop(deletion_cache);
    drop(engine);

    let initial_coverage = initial.cache_misses == regions.len()
        && initial.cache_hits == 0
        && initial.windows_executed == 236;
    let unchanged_coverage = unchanged.cache_hits == regions.len()
        && unchanged.cache_misses == 0
        && unchanged.windows_avoided == 236
        && unchanged.windows_executed == 0;
    let edited_coverage = edited_incremental.cache_hits + 1 == regions.len()
        && edited_incremental.cache_misses == 1
        && edited_incremental.windows_executed > 0;
    let deleted_coverage = deleted_incremental.cache_hits + 1 == regions.len()
        && deleted_incremental.cache_misses == 1
        && deleted_incremental.windows_executed > 0;
    let invalidation_coverage = invalidated.cache_hits == 0
        && invalidated.cache_misses == regions.len()
        && invalidated.windows_executed == 236;
    let initial_matches_frozen_b08 = initial_summary.count == 4_427
        && initial_summary.output_fingerprint_blake3 == B08_NER_FINGERPRINT;
    let frozen_reference_gate =
        provider.provider != "CPUExecutionProvider" || initial_matches_frozen_b08;
    let pass = initial_coverage
        && unchanged_coverage
        && unchanged_exact
        && edited_coverage
        && edited_exact
        && rebind["verified"] == true
        && deleted_coverage
        && deleted_exact
        && invalidation_coverage
        && invalidation_exact
        && frozen_reference_gate;
    let status = if !pass {
        "FAIL_CACHE_OR_PARITY_GATE"
    } else if provider.provider == "CPUExecutionProvider" {
        "PASS_CPU_CACHE_PARITY_AND_FROZEN_B08"
    } else {
        "PASS_INCREMENTAL_PARITY_WITHIN_RUNTIME"
    };
    let runner_source_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("src")
        .join("main.rs");
    let executable_path = std::env::current_exe()?;
    let receipt = serde_json::json!({
        "schema":provider.schema,
        "benchmark_id":provider.benchmark_id,
        "status":status,
        "claim_scope":if provider.provider == "CPUExecutionProvider" {"pinned B08 CPU reference plus in-memory chapter-local cache parity on Complete Enoch; changed revisions are also checked against a clean full rebuild"} else {"in-memory chapter-local mention payload reuse on Complete Enoch; each changed revision compared with a clean full rebuild using the same runtime/provider"},
        "source":{"basename":"THE COMPLETE Enoch.txt","bytes":SOURCE_BYTES,"sha256":SOURCE_SHA256,"source_text_persisted":false,"synthetic_revision_text_persisted":false},
        "baseline":{"receipt_sha256":b08_sha,"ner_fingerprint_blake3":B08_NER_FINGERPRINT,"runtime_specific_initial_ner_fingerprint_blake3":initial_summary.output_fingerprint_blake3,"runtime_specific_initial_count":initial_summary.count,"initial_matches_frozen_b08":initial_matches_frozen_b08},
        "model":{"revision":MODEL_REVISION,"gliner25_rs_revision":GLINER_REVISION,"runtime":provider.runtime_version,"provider":provider.provider,"strict_provider_registration":provider.strict_device,"precision":"FP32","intra_threads":THREADS,"model_load_micros":model_load_micros,"assets":model_info},
        "protocol":{"region_count":regions.len(),"full_source_windows":window_count(&source,&regions),"chunk_words":CHUNK_WORDS,"overlap_words":OVERLAP_WORDS,"threshold":THRESHOLD,"cache_representation":"dense region-indexed Vec<Option<CachedChapter>>; fixed-width local offsets and label ID; replaces stale revision in each slot","cache_key_components":["stable region index (slot)","chapter-local content SHA-256","model/runtime/provider/config dependency SHA-256"],"cached_payload":"u32 local character/word coordinates, u8 label index, u16 query ID, logits and scores; no mention surfaces or absolute source offsets","dependency_fingerprint_sha256":hex(&dependency),"local_mention_struct_bytes":std::mem::size_of::<LocalMention>(),"cached_chapter_struct_bytes":std::mem::size_of::<CachedChapter>(),"initial_full_generation":{"cache_hits":initial.cache_hits,"cache_misses":initial.cache_misses,"windows_executed":initial.windows_executed,"windows_avoided":initial.windows_avoided,"elapsed_micros":initial.elapsed_micros,"output_count":initial_summary.count,"output_fingerprint_blake3":initial_summary.output_fingerprint_blake3,"coverage_pass":initial_coverage},"unchanged_revision":{"cache_hits":unchanged.cache_hits,"cache_misses":unchanged.cache_misses,"windows_executed":unchanged.windows_executed,"windows_avoided":unchanged.windows_avoided,"elapsed_micros":unchanged.elapsed_micros,"readback_exact":unchanged_exact,"output_fingerprint_blake3":unchanged_summary.output_fingerprint_blake3,"coverage_pass":unchanged_coverage},"single_chapter_insertion":{"region_index":edit_region_index,"inserted_bytes":insertion.len(),"synthetic_revision_sha256":sha256(edited_source.as_bytes()),"cache_hits":edited_incremental.cache_hits,"cache_misses":edited_incremental.cache_misses,"windows_executed":edited_incremental.windows_executed,"windows_avoided":edited_incremental.windows_avoided,"incremental_elapsed_micros":edited_incremental.elapsed_micros,"clean_full_rebuild_elapsed_micros":clean_edited_micros,"same_runtime_clean_rebuild_exact":edited_exact,"incremental_count":edited_incremental_summary.count,"clean_count":clean_edited_summary.count,"incremental_fingerprint_blake3":edited_incremental_summary.output_fingerprint_blake3,"clean_fingerprint_blake3":clean_edited_summary.output_fingerprint_blake3,"downstream_coordinate_rebind":rebind,"coverage_pass":edited_coverage},"single_chapter_content_deletion":{"region_index":deletion_region_index,"deleted_bytes":delete_len,"synthetic_revision_sha256":sha256(deleted_source.as_bytes()),"cache_hits":deleted_incremental.cache_hits,"cache_misses":deleted_incremental.cache_misses,"windows_executed":deleted_incremental.windows_executed,"windows_avoided":deleted_incremental.windows_avoided,"incremental_elapsed_micros":deleted_incremental.elapsed_micros,"clean_full_rebuild_elapsed_micros":clean_deleted_micros,"same_runtime_clean_rebuild_exact":deleted_exact,"incremental_count":deleted_incremental_summary.count,"clean_count":clean_deleted_summary.count,"incremental_fingerprint_blake3":deleted_incremental_summary.output_fingerprint_blake3,"clean_fingerprint_blake3":clean_deleted_summary.output_fingerprint_blake3,"coverage_pass":deleted_coverage},"dependency_invalidation":{"changed_dependency":"confidence threshold 0.50 -> 0.51","new_dependency_fingerprint_sha256":hex(&changed_dependency),"cache_hits":invalidated.cache_hits,"cache_misses":invalidated.cache_misses,"windows_executed":invalidated.windows_executed,"windows_avoided":invalidated.windows_avoided,"incremental_elapsed_micros":invalidated.elapsed_micros,"clean_full_rebuild_elapsed_micros":clean_invalidated_micros,"same_runtime_clean_rebuild_exact":invalidation_exact,"incremental_count":invalidated_summary.count,"clean_count":clean_invalidated_summary.count,"incremental_fingerprint_blake3":invalidated_summary.output_fingerprint_blake3,"clean_fingerprint_blake3":clean_invalidated_summary.output_fingerprint_blake3,"coverage_pass":invalidation_coverage}},
        "transient_cache":{"dropped_before_receipt_write":true,"current_cache_entry_count_at_drop":cache_entry_count,"current_cache_mentions_at_drop":cached_mention_count,"current_cache_packed_payload_bytes_at_drop":estimated_cache_bytes,"deletion_fixture_cache_entry_count":deletion_cache_entry_count,"deletion_fixture_cache_mentions":deletion_cache_mention_count,"peak_packed_payload_bytes_with_independent_deletion_fixture":deletion_fixture_peak_cache_bytes,"packed_payload_estimate_excludes_allocator_metadata":true,"mention_surfaces_persisted":false,"parsed_document_data_persisted":false,"temporary_indexes_persisted":false},
        "retention":{"source_text_persisted":false,"parsed_document_data_persisted":false,"synthetic_revision_text_persisted":false,"mention_surfaces_persisted":false,"receipt_contains_only_counts_hashes_timings_and_boundary_metrics":true},
        "build":{"runner_source_sha256":hash_file(&runner_source_path)? ,"executable_sha256":hash_file(&executable_path)?},
        "limits":if provider.provider == "CPUExecutionProvider" {vec!["Initial CPU output is checked exactly against frozen B08, and every synthetic revision is checked against a clean rebuild using this pinned CPU runtime.","Exact cache parity establishes implementation correctness only; it is not entity-quality evidence against human labels.","Cache entries, source text, parsed regions, and mention payloads are memory-only and dropped before the metadata receipt is written.","No production runner or corpus was modified."]} else {vec!["Same-runtime exact parity is cache correctness, not semantic qualification against B08 or human labels.","The cache and all parsed/mention payloads existed only in process memory and were dropped before the receipt was written.","No production runner or corpus was modified; the cache is experimental and transient."]}
    });
    println!(
        "{}: initial_windows={} initial_b08_exact={} unchanged_avoided={} edit_exact={} deletion_exact={} dependency_invalidated={}",
        receipt["status"].as_str().unwrap_or("UNKNOWN"),
        initial.windows_executed,
        initial_matches_frozen_b08,
        unchanged.windows_avoided,
        edited_exact,
        deleted_exact,
        invalidation_coverage && invalidation_exact,
    );
    drop((
        source,
        edited_source,
        deleted_source,
        regions,
        edited_regions,
        deleted_regions,
        initial,
        unchanged,
        edited_incremental,
        clean_edited,
        deleted_incremental,
        clean_deleted,
        invalidated,
        clean_invalidated,
        initial_summary,
        unchanged_summary,
        edited_incremental_summary,
        clean_edited_summary,
        deleted_incremental_summary,
        clean_deleted_summary,
        invalidated_summary,
        clean_invalidated_summary,
        labels,
        model_info,
    ));
    write_receipt(output_path, &receipt)?;
    if !pass {
        bail!("transient chapter-cache parity or coverage gate failed; inspect metadata receipt");
    }
    Ok(())
}

fn cpu_reference(
    source_path: &Path,
    model_root: &Path,
    b08_path: &Path,
    output_path: &Path,
    ort_path: &Path,
) -> Result<()> {
    ensure!(
        ort_path.is_file(),
        "pinned B08 CPU ONNX Runtime DLL missing"
    );
    std::env::set_var("ORT_DYLIB_PATH", ort_path);
    std::env::set_var("GLINER2_DEVICE", "cpu");
    std::env::remove_var("GLINER2_STRICT_DEVICE");
    std::env::remove_var("GLINER2_PROFILE_DIR");
    let (source, regions, b08_sha, model_info) = preflight(
        source_path,
        model_root,
        b08_path,
        B08_CPU_ORT_DLL_SHA256,
        None,
        None,
    )?;
    gliner25_rs::init("phoenix-forge-enoch-f01-cpu-reference");
    let loaded = Instant::now();
    let mut engine = FeatureEngine::new(model_root, THREADS)
        .context("create pinned B08 CPU reference sessions")?;
    let model_load_micros = elapsed(loaded);
    let mut runs = Vec::with_capacity(4);
    for run in 0..4 {
        let started = Instant::now();
        let mentions = infer_all(&mut engine, &source, &regions)?;
        let elapsed_micros = elapsed(started);
        let output = summarize(&source, &regions, &mentions);
        ensure!(
            valid(&output),
            "B08 CPU reference produced malformed or non-finite mentions"
        );
        let matches_frozen_b08 = output.output_fingerprint_blake3 == B08_NER_FINGERPRINT;
        runs.push(serde_json::json!({
            "kind": if run == 0 { "warmup" } else { "measured" },
            "run": run,
            "elapsed_micros": elapsed_micros,
            "output": output,
            "matches_frozen_b08": matches_frozen_b08
        }));
    }
    drop(engine);
    let exact = runs.iter().all(|run| run["matches_frozen_b08"] == true);
    let repeatable = runs.iter().all(|run| {
        run["output"]["output_fingerprint_blake3"] == runs[0]["output"]["output_fingerprint_blake3"]
    });
    let measured_micros = runs
        .iter()
        .skip(1)
        .map(|run| run["elapsed_micros"].as_u64().unwrap_or(0))
        .collect();
    let measured_median_micros = median(measured_micros);
    let status = if exact && repeatable {
        "PASS_B08_CPU_REFERENCE_REPRODUCED"
    } else {
        "FAIL_B08_CPU_REFERENCE_DIVERGENCE"
    };
    let receipt = serde_json::json!({
        "schema":"phoenix_forge_enoch_f01_cpu_reference_v01",
        "benchmark_id":"PHOENIX_FORGE_ENOCH_F01_CPU_REFERENCE",
        "status":status,
        "claim_scope":"reproduce frozen B08 Complete Enoch NER output using its pinned CPU runtime and matched source/model/config; not a CPU-vs-CUDA qualification",
        "source":{"basename":"THE COMPLETE Enoch.txt","bytes":SOURCE_BYTES,"sha256":SOURCE_SHA256,"source_read_count":1,"source_text_persisted":false,"parsed_document_data_persisted":false},
        "baseline":{"receipt_sha256":b08_sha,"ner_fingerprint_blake3":B08_NER_FINGERPRINT,"expected_mentions":4427},
        "model":{"revision":MODEL_REVISION,"gliner25_rs_revision":GLINER_REVISION,"precision":"FP32","provider":"CPUExecutionProvider","intra_threads":THREADS,"onnxruntime_cpu_dll_sha256":model_info.onnxruntime_dll_sha256,"assets":{"asset_count":model_info.asset_count,"asset_bytes":model_info.asset_bytes,"asset_manifest_sha256":model_info.asset_manifest_sha256}},
        "protocol":{"region_count":regions.len(),"window_count":window_count(&source,&regions),"chunk_words":CHUNK_WORDS,"overlap_words":OVERLAP_WORDS,"threshold":THRESHOLD,"warmup_runs":1,"measured_runs":3,"model_load_micros":model_load_micros,"runs":runs,"measured_median_micros":measured_median_micros,"all_runs_match_frozen_b08":exact,"all_runs_repeat_exactly":repeatable},
        "retention":{"source_text_persisted":false,"parsed_document_data_persisted":false,"mention_surfaces_persisted":false,"temporary_indexes_persisted":false,"receipt_contains_only_metadata_counts_hashes_and_timings":true},
        "limits":["This run reproduces the B08 CPU result only; it does not isolate execution-provider effects from runtime-version effects in the prior CUDA comparison.","No semantic-quality claim or production promotion is made."]
    });
    write_receipt(output_path, &receipt)?;
    println!(
        "{status}: exact_b08={exact} repeatable={repeatable} measured_median_ms={:.3}",
        measured_median_micros as f64 / 1000.0
    );
    if !exact || !repeatable {
        bail!("pinned B08 CPU reference did not reproduce its frozen output; inspect metadata receipt");
    }
    Ok(())
}

fn preflight(
    source_path: &Path,
    model_root: &Path,
    b08_path: &Path,
    expected_ort_sha256: &str,
    expected_cuda_provider_sha256: Option<&str>,
    expected_shared_provider_sha256: Option<&str>,
) -> Result<(String, Vec<Region>, String, ModelInfo)> {
    ensure!(source_path.is_file(), "Complete Enoch source missing");
    ensure!(model_root.is_dir(), "pinned GLiNER model directory missing");
    ensure!(b08_path.is_file(), "frozen B08 receipt missing");
    let bytes = fs::read(source_path).context("read Complete Enoch once into transient memory")?;
    ensure!(
        bytes.len() == SOURCE_BYTES && sha256(&bytes) == SOURCE_SHA256,
        "Complete Enoch source identity mismatch"
    );
    let source = String::from_utf8(bytes).context("source is not UTF-8")?;
    let regions = regions_for_source(&source)?;
    ensure!(
        window_count(&source, &regions) == 236,
        "frozen B08 NER window count changed"
    );
    let model_assets = hash_model_assets(model_root)?;
    let mut asset_hash = Sha256::new();
    let mut asset_bytes = 0u64;
    for (name, bytes, hash) in &model_assets {
        asset_bytes = asset_bytes.saturating_add(*bytes);
        asset_hash.update(name.as_bytes());
        asset_hash.update([0]);
        asset_hash.update(bytes.to_le_bytes());
        asset_hash.update(hash.as_bytes());
        asset_hash.update([b'\n']);
    }
    let model_manifest_sha256 = hex(&asset_hash.finalize());
    ensure!(
        model_assets.len() == 75
            && asset_bytes == 1_124_912_579
            && model_manifest_sha256 == B08_MODEL_MANIFEST_SHA256,
        "pinned GLiNER assets differ from frozen baseline"
    );
    let ort_path = std::env::var_os("ORT_DYLIB_PATH")
        .map(PathBuf::from)
        .context("ORT_DYLIB_PATH must point to the pinned ONNX Runtime DLL")?;
    ensure!(ort_path.is_file(), "staged ONNX Runtime DLL missing");
    let ort_sha = hash_file(&ort_path)?;
    ensure!(
        ort_sha == expected_ort_sha256,
        "ONNX Runtime DLL identity mismatch for this run mode"
    );
    ensure!(
        expected_cuda_provider_sha256.is_some() == expected_shared_provider_sha256.is_some(),
        "CUDA provider and shared provider pins must be supplied together"
    );
    let (cuda_provider_sha, shared_provider_sha) =
        if let (Some(expected_cuda), Some(expected_shared)) = (
            expected_cuda_provider_sha256,
            expected_shared_provider_sha256,
        ) {
            let parent = ort_path
                .parent()
                .context("ONNX Runtime DLL path has no parent directory")?;
            let cuda_path = parent.join("onnxruntime_providers_cuda.dll");
            let shared_path = parent.join("onnxruntime_providers_shared.dll");
            ensure!(
                cuda_path.is_file() && shared_path.is_file(),
                "pinned CUDA provider DLLs are missing beside ONNX Runtime"
            );
            let cuda_sha = hash_file(&cuda_path)?;
            let shared_sha = hash_file(&shared_path)?;
            ensure!(
                cuda_sha == expected_cuda && shared_sha == expected_shared,
                "CUDA provider DLL identity mismatch for this run mode"
            );
            (Some(cuda_sha), Some(shared_sha))
        } else {
            (None, None)
        };
    let b08_bytes = fs::read(b08_path)?;
    let b08_sha = sha256(&b08_bytes);
    ensure!(b08_sha == B08_SHA256, "frozen B08 receipt identity changed");
    let b08: serde_json::Value = serde_json::from_slice(&b08_bytes)?;
    ensure!(
        b08["status"] == "PASS" && b08["source"]["sha256"] == SOURCE_SHA256,
        "frozen B08 receipt failed source/status check"
    );
    ensure!(
        b08["protocol"]["warmup"]["ner_fingerprint_blake3"] == B08_NER_FINGERPRINT,
        "frozen B08 NER fingerprint changed"
    );
    Ok((
        source,
        regions,
        b08_sha,
        ModelInfo {
            asset_count: model_assets.len(),
            asset_bytes,
            asset_manifest_sha256: model_manifest_sha256,
            onnxruntime_dll_sha256: ort_sha,
            onnxruntime_cuda_provider_dll_sha256: cuda_provider_sha,
            onnxruntime_providers_shared_dll_sha256: shared_provider_sha,
        },
    ))
}

fn regions_for_source(source: &str) -> Result<Vec<Region>> {
    let structure = enoch_structure::parse_reference(source)?;
    ensure!(
        structure == enoch_structure::parse_memchr(source)?,
        "independent source parsers disagree"
    );
    ensure!(
        structure.books.len() == 5 && structure.chapters.len() == 25,
        "Complete Enoch structure changed"
    );
    enoch_structure::validate_structure(source, &structure)?;
    let mut regions = Vec::with_capacity(structure.chapters.len() + 1);
    if structure.preamble_bytes > 0 {
        regions.push(Region {
            start: 0,
            end: structure.preamble_bytes,
            tag: 0,
            word_base: 0,
        });
    }
    for chapter in &structure.chapters {
        regions.push(Region {
            start: chapter.body_start,
            end: chapter.end,
            tag: 3,
            word_base: model_word_count(&source[..chapter.body_start]),
        });
    }
    ensure!(
        regions.len() == 26,
        "Complete Enoch NER region count changed"
    );
    Ok(regions)
}

fn infer_all(
    engine: &mut FeatureEngine,
    source: &str,
    regions: &[Region],
) -> Result<Vec<RawMention>> {
    infer_all_at_threshold(engine, source, regions, THRESHOLD)
}

fn infer_all_at_threshold(
    engine: &mut FeatureEngine,
    source: &str,
    regions: &[Region],
    threshold: f32,
) -> Result<Vec<RawMention>> {
    infer_all_at_batch(engine, source, regions, threshold, 1)
}

fn infer_all_at_batch(
    engine: &mut FeatureEngine,
    source: &str,
    regions: &[Region],
    threshold: f32,
    window_batch_size: usize,
) -> Result<Vec<RawMention>> {
    let labels: Vec<String> = LABELS.iter().map(|s| (*s).to_owned()).collect();
    let mut all = Vec::with_capacity(4_500);
    for region in regions {
        let body = source
            .get(region.start..region.end)
            .context("invalid source region boundary")?;
        let mut mentions = engine.extract_entities_long_batched(
            body,
            &labels,
            CHUNK_WORDS,
            OVERLAP_WORDS,
            threshold,
            window_batch_size,
        )?;
        for mention in &mut mentions {
            mention.char_start += region.start;
            mention.char_end += region.start;
            mention.word_start += region.word_base;
            mention.word_end += region.word_base;
        }
        all.extend(mentions);
    }
    all.sort_by(|a, b| {
        a.char_start
            .cmp(&b.char_start)
            .then(a.char_end.cmp(&b.char_end))
            .then(a.field.cmp(&b.field))
    });
    Ok(all)
}

fn cache_dependency_fingerprint(
    model: &ModelInfo,
    runtime_version: &str,
    execution_provider: &str,
    threshold: f32,
) -> Result<[u8; 32]> {
    let contract = serde_json::json!({
        "cache_schema":"chapter-local-ner-v2",
        "model_revision":MODEL_REVISION,
        "gliner_revision":GLINER_REVISION,
        "model_manifest_sha256":model.asset_manifest_sha256,
        "onnxruntime_version":runtime_version,
        "onnxruntime_sha256":model.onnxruntime_dll_sha256,
        "cuda_provider_sha256":model.onnxruntime_cuda_provider_dll_sha256,
        "shared_provider_sha256":model.onnxruntime_providers_shared_dll_sha256,
        "execution_provider":execution_provider,
        "precision":"FP32",
        "threads":THREADS,
        "labels":LABELS,
        "chunk_words":CHUNK_WORDS,
        "overlap_words":OVERLAP_WORDS,
        "threshold_bits":threshold.to_bits(),
    });
    Ok(Sha256::digest(serde_json::to_vec(&contract)?).into())
}

fn packed_cache_bytes(cache: &[Option<CachedChapter>]) -> usize {
    std::mem::size_of_val(cache)
        + cache
            .iter()
            .filter_map(Option::as_ref)
            .map(|entry| {
                std::mem::size_of::<CachedChapter>()
                    + entry.mentions.len() * std::mem::size_of::<LocalMention>()
            })
            .sum::<usize>()
}

fn infer_with_cache(
    engine: &mut FeatureEngine,
    source: &str,
    regions: &[Region],
    labels: &[String],
    threshold: f32,
    dependency_sha256: [u8; 32],
    cache: &mut [Option<CachedChapter>],
) -> Result<CachePass> {
    let started = Instant::now();
    let mut mentions = Vec::with_capacity(4_500);
    let mut cache_hits = 0usize;
    let mut cache_misses = 0usize;
    let mut windows_executed = 0usize;
    let mut windows_avoided = 0usize;

    for (region_index, region) in regions.iter().enumerate() {
        let body = source
            .get(region.start..region.end)
            .context("invalid cache region boundary")?;
        let content_sha256: [u8; 32] = Sha256::digest(body.as_bytes()).into();
        let cache_hit = cache
            .get(region_index)
            .and_then(Option::as_ref)
            .is_some_and(|entry| {
                entry.content_sha256 == content_sha256
                    && entry.dependency_sha256 == dependency_sha256
            });
        if !cache_hit {
            cache_misses += 1;
            let chapter_window_count = chapter_windows(body, CHUNK_WORDS, OVERLAP_WORDS).len();
            let extracted = engine.extract_entities_long_batched(
                body,
                labels,
                CHUNK_WORDS,
                OVERLAP_WORDS,
                threshold,
                1,
            )?;
            windows_executed += chapter_window_count;
            let mut local = Vec::with_capacity(extracted.len());
            for mention in extracted {
                ensure!(
                    mention.char_start <= mention.char_end && mention.char_end <= body.len(),
                    "chapter-local mention coordinate is out of bounds"
                );
                let label_index = LABELS
                    .iter()
                    .position(|label| *label == mention.field)
                    .context("model returned a label absent from the frozen schema")?;
                local.push(LocalMention {
                    char_start: u32::try_from(mention.char_start)
                        .context("chapter-local character start exceeds u32")?,
                    char_end: u32::try_from(mention.char_end)
                        .context("chapter-local character end exceeds u32")?,
                    word_start: u32::try_from(mention.word_start)
                        .context("chapter-local word start exceeds u32")?,
                    word_end: u32::try_from(mention.word_end)
                        .context("chapter-local word end exceeds u32")?,
                    label_index: u8::try_from(label_index)
                        .context("frozen label index exceeds u8")?,
                    query_id: u16::try_from(mention.query_id).context("query ID exceeds u16")?,
                    logit: mention.logit,
                    score: mention.score,
                });
            }
            let slot = cache
                .get_mut(region_index)
                .context("cache slot missing for source region")?;
            *slot = Some(CachedChapter {
                content_sha256,
                dependency_sha256,
                window_count: u16::try_from(chapter_window_count)
                    .context("chapter window count exceeds u16")?,
                mentions: local.into_boxed_slice(),
            });
        } else {
            cache_hits += 1;
            windows_avoided += usize::from(
                cache[region_index]
                    .as_ref()
                    .context("cache hit entry vanished")?
                    .window_count,
            );
        }

        let cached = cache
            .get(region_index)
            .and_then(Option::as_ref)
            .context("chapter cache entry missing after lookup or insertion")?;
        for local in cached.mentions.iter() {
            let char_start = region
                .start
                .checked_add(usize::try_from(local.char_start)?)
                .context("rebased character start overflow")?;
            let char_end = region
                .start
                .checked_add(usize::try_from(local.char_end)?)
                .context("rebased character end overflow")?;
            let text = source
                .get(char_start..char_end)
                .context("rebased mention is not on UTF-8 boundaries")?;
            let word_start = region
                .word_base
                .checked_add(usize::try_from(local.word_start)?)
                .context("rebased word start overflow")?;
            let word_end = region
                .word_base
                .checked_add(usize::try_from(local.word_end)?)
                .context("rebased word end overflow")?;
            let field = LABELS
                .get(usize::from(local.label_index))
                .context("cached label ID is outside the frozen schema")?;
            mentions.push(RawMention {
                text: text.to_owned(),
                field: (*field).to_owned(),
                logit: local.logit,
                score: local.score,
                char_start,
                char_end,
                word_start,
                word_end,
                query_id: usize::from(local.query_id),
            });
        }
    }
    mentions.sort_by(|a, b| {
        a.char_start
            .cmp(&b.char_start)
            .then(a.char_end.cmp(&b.char_end))
            .then(a.field.cmp(&b.field))
    });
    Ok(CachePass {
        mentions,
        cache_hits,
        cache_misses,
        windows_executed,
        windows_avoided,
        elapsed_micros: elapsed(started),
    })
}

#[allow(clippy::too_many_arguments)] // Each argument is an explicit input to this isolated proof check.
fn verify_downstream_rebind(
    original_source: &str,
    original_regions: &[Region],
    edited_source: &str,
    edited_regions: &[Region],
    edited_mentions: &[RawMention],
    edited_region_index: usize,
    dependency_sha256: [u8; 32],
    cache: &[Option<CachedChapter>],
) -> Result<serde_json::Value> {
    let mut selected = None;
    for (region_index, &region) in original_regions
        .iter()
        .enumerate()
        .skip(edited_region_index + 1)
    {
        let body = original_source
            .get(region.start..region.end)
            .context("invalid original downstream region")?;
        let content_sha256: [u8; 32] = Sha256::digest(body.as_bytes()).into();
        if let Some(cached) = cache
            .get(region_index)
            .and_then(Option::as_ref)
            .filter(|entry| {
                entry.content_sha256 == content_sha256
                    && entry.dependency_sha256 == dependency_sha256
            })
        {
            if let Some(local) = cached.mentions.first() {
                selected = Some((region_index, region, local));
                break;
            }
        }
    }
    let (region_index, old_region, local) =
        selected.context("no downstream cached mention available for rebind check")?;
    let new_region = *edited_regions
        .get(region_index)
        .context("downstream region index changed during single-chapter edit")?;
    let old_body = original_source
        .get(old_region.start..old_region.end)
        .context("invalid original body span")?;
    let new_body = edited_source
        .get(new_region.start..new_region.end)
        .context("invalid edited body span")?;
    ensure!(
        old_body == new_body,
        "downstream chapter content unexpectedly changed"
    );

    let expected_old_start = old_region
        .start
        .checked_add(usize::try_from(local.char_start)?)
        .context("original character rebind overflow")?;
    let expected_new_start = new_region
        .start
        .checked_add(usize::try_from(local.char_start)?)
        .context("edited character rebind overflow")?;
    let expected_new_end = new_region
        .start
        .checked_add(usize::try_from(local.char_end)?)
        .context("edited character end rebind overflow")?;
    let expected_old_word = old_region
        .word_base
        .checked_add(usize::try_from(local.word_start)?)
        .context("original word rebind overflow")?;
    let expected_new_word = new_region
        .word_base
        .checked_add(usize::try_from(local.word_start)?)
        .context("edited word rebind overflow")?;
    let expected_new_word_end = new_region
        .word_base
        .checked_add(usize::try_from(local.word_end)?)
        .context("edited word end rebind overflow")?;
    let label = LABELS
        .get(usize::from(local.label_index))
        .context("cached label ID is outside the frozen schema")?;
    let rebound = edited_mentions.iter().find(|mention| {
        mention.char_start == expected_new_start
            && mention.char_end == expected_new_end
            && mention.word_start == expected_new_word
            && mention.word_end == expected_new_word_end
            && mention.field == *label
    });
    let slice_matches = rebound.is_some_and(|mention| {
        edited_source.get(expected_new_start..expected_new_end) == Some(mention.text.as_str())
    });
    let char_shift_bytes = new_region.start.saturating_sub(old_region.start);
    let word_shift = new_region.word_base.saturating_sub(old_region.word_base);
    let verified = rebound.is_some()
        && slice_matches
        && expected_new_start.saturating_sub(expected_old_start) == char_shift_bytes
        && expected_new_word.saturating_sub(expected_old_word) == word_shift
        && char_shift_bytes > 0
        && word_shift > 0;
    Ok(serde_json::json!({
        "verified":verified,
        "target_region_index":region_index,
        "cached_local_mention_found":true,
        "char_coordinate_rebased":rebound.is_some(),
        "word_coordinate_rebased":rebound.is_some(),
        "source_slice_matches":slice_matches,
        "downstream_shift_bytes":char_shift_bytes,
        "downstream_shift_words":word_shift,
        "mention_surface_persisted":false
    }))
}

fn summarize(source: &str, regions: &[Region], mentions: &[RawMention]) -> MentionSummary {
    let allowed: BTreeSet<&str> = LABELS.into_iter().collect();
    let mut by_label = BTreeMap::new();
    let mut id_hash = blake3::Hasher::new_derive_key("phoenix-forge/enoch-f01-mention-identity-v1");
    let mut output_hash = blake3::Hasher::new_derive_key("phoenix-forge/enoch-b08-ner-v1");
    let mut invalid_source = 0;
    let mut invalid_region = 0;
    let mut invalid_labels = 0;
    let mut non_finite = 0;
    for mention in mentions {
        if source.get(mention.char_start..mention.char_end) != Some(mention.text.as_str()) {
            invalid_source += 1;
        }
        let region = regions
            .iter()
            .find(|r| mention.char_start >= r.start && mention.char_end <= r.end);
        if region.is_none() {
            invalid_region += 1;
        }
        if !allowed.contains(mention.field.as_str()) {
            invalid_labels += 1;
        }
        if !mention.score.is_finite() {
            non_finite += 1;
        }
        *by_label.entry(mention.field.clone()).or_insert(0) += 1;
        id_hash.update(&(mention.char_start as u64).to_le_bytes());
        id_hash.update(&(mention.char_end as u64).to_le_bytes());
        id_hash.update(&(mention.field.len() as u64).to_le_bytes());
        id_hash.update(mention.field.as_bytes());
        output_hash.update(&(mention.char_start as u64).to_le_bytes());
        output_hash.update(&(mention.char_end as u64).to_le_bytes());
        output_hash.update(&[region.map_or(u8::MAX, |r| r.tag)]);
        output_hash.update(&(mention.field.len() as u64).to_le_bytes());
        output_hash.update(mention.field.as_bytes());
        output_hash.update(&mention.score.to_bits().to_le_bytes());
        output_hash.update(&(mention.text.len() as u64).to_le_bytes());
        output_hash.update(mention.text.as_bytes());
    }
    MentionSummary {
        count: mentions.len(),
        by_label,
        identity_fingerprint_blake3: hex(id_hash.finalize().as_bytes()),
        output_fingerprint_blake3: hex(output_hash.finalize().as_bytes()),
        invalid_source_spans: invalid_source,
        invalid_region_spans: invalid_region,
        invalid_labels,
        non_finite_scores: non_finite,
    }
}

fn run_trial(
    arm: &str,
    engine: &mut FeatureEngine,
    source: &str,
    regions: &[Region],
    pair: Option<usize>,
    order: &str,
) -> Result<(Trial, Vec<ScoreRow>)> {
    run_trial_at_threshold(
        arm,
        engine,
        source,
        regions,
        TrialOptions {
            threshold: THRESHOLD,
            pair,
            order,
            window_batch_size: 1,
        },
    )
}

fn run_trial_at_threshold(
    arm: &str,
    engine: &mut FeatureEngine,
    source: &str,
    regions: &[Region],
    options: TrialOptions<'_>,
) -> Result<(Trial, Vec<ScoreRow>)> {
    let started = Instant::now();
    let mentions = infer_all_at_batch(
        engine,
        source,
        regions,
        options.threshold,
        options.window_batch_size,
    )?;
    let elapsed_micros = elapsed(started);
    let output = summarize(source, regions, &mentions);
    ensure!(
        valid(&output),
        "{arm} returned malformed or non-finite mentions"
    );
    let scores = mentions
        .iter()
        .map(|m| ScoreRow {
            start: m.char_start,
            end: m.char_end,
            label: m.field.clone(),
            score: m.score,
        })
        .collect();
    Ok((
        Trial {
            pair: options.pair,
            order: format!("{arm}:{}", options.order),
            window_batch_size: options.window_batch_size,
            elapsed_micros,
            output,
        },
        scores,
    ))
}

fn valid(summary: &MentionSummary) -> bool {
    summary.invalid_source_spans == 0
        && summary.invalid_region_spans == 0
        && summary.invalid_labels == 0
        && summary.non_finite_scores == 0
}

fn threshold_crosses(left: f32, right: f32, threshold: f32) -> bool {
    (left >= threshold) != (right >= threshold)
}

fn aggregate_and_delete_profiles(paths: &[String]) -> Result<ProfileSummary> {
    let mut by_provider: BTreeMap<String, ProviderAggregate> = BTreeMap::new();
    let mut deleted = 0;
    for name in paths {
        let path = PathBuf::from(name);
        let parsed = (|| -> Result<()> {
            let bytes = fs::read(&path).with_context(|| {
                format!(
                    "read temporary ORT profile {}",
                    path.file_name().unwrap_or_default().to_string_lossy()
                )
            })?;
            let events: Vec<serde_json::Value> =
                serde_json::from_slice(&bytes).context("parse temporary ORT profile")?;
            for event in events {
                if event["cat"] != "Node" {
                    continue;
                }
                let provider = event["args"]["provider"]
                    .as_str()
                    .unwrap_or("UNKNOWN")
                    .to_owned();
                let duration = event["dur"].as_u64().unwrap_or(0);
                let aggregate = by_provider.entry(provider).or_insert(ProviderAggregate {
                    node_events: 0,
                    duration_micros: 0,
                });
                aggregate.node_events += 1;
                aggregate.duration_micros = aggregate.duration_micros.saturating_add(duration);
            }
            Ok(())
        })();
        let remove = fs::remove_file(&path);
        parsed?;
        remove.with_context(|| {
            format!(
                "delete temporary ORT profile {}",
                path.file_name().unwrap_or_default().to_string_lossy()
            )
        })?;
        deleted += 1;
    }
    let cuda = by_provider
        .iter()
        .filter(|(k, _)| k.contains("CUDA"))
        .map(|(_, v)| v.node_events)
        .sum();
    let cpu = by_provider
        .iter()
        .filter(|(k, _)| k.contains("CPU"))
        .map(|(_, v)| v.node_events)
        .sum();
    let unknown = by_provider
        .iter()
        .filter(|(k, _)| k.as_str() == "UNKNOWN")
        .map(|(_, v)| v.node_events)
        .sum();
    Ok(ProfileSummary {
        session_profiles: paths.len(),
        node_events_by_provider: by_provider,
        cuda_node_events: cuda,
        cpu_node_events: cpu,
        unknown_provider_node_events: unknown,
        raw_profile_files_deleted: deleted,
    })
}

struct ProfileCleanup(PathBuf);

impl Drop for ProfileCleanup {
    fn drop(&mut self) {
        let Ok(entries) = fs::read_dir(&self.0) else {
            return;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            if path.is_file() && path.extension().is_some_and(|ext| ext == "json") {
                let _ = fs::remove_file(path);
            }
        }
        let _ = fs::remove_dir(&self.0);
    }
}

fn score_drift(cpu: &[ScoreRow], cuda: &[ScoreRow]) -> (serde_json::Value, usize) {
    let stats = compare_scores(cpu, cuda, THRESHOLD);
    let crossings = stats["matched_score_threshold_crossings"]
        .as_u64()
        .unwrap_or(0) as usize;
    (stats, crossings)
}

fn compare_scores(cpu: &[ScoreRow], cuda: &[ScoreRow], threshold: f32) -> serde_json::Value {
    let left_map: BTreeMap<_, _> = cpu
        .iter()
        .map(|m| ((m.start, m.end, m.label.clone()), m.score))
        .collect();
    let right_map: BTreeMap<_, _> = cuda
        .iter()
        .map(|m| ((m.start, m.end, m.label.clone()), m.score))
        .collect();
    let mut common = 0usize;
    let mut max_abs = 0.0f32;
    let mut sum_abs = 0.0f64;
    let mut crossings = 0usize;
    for (key, score) in &left_map {
        if let Some(other) = right_map.get(key) {
            common += 1;
            let delta = (score - other).abs();
            max_abs = max_abs.max(delta);
            sum_abs += f64::from(delta);
            if threshold_crosses(*score, *other, threshold) {
                crossings += 1;
            }
        }
    }
    let left_only = unmatched_score_summary(&left_map, &right_map, threshold);
    let right_only = unmatched_score_summary(&right_map, &left_map, threshold);
    let span_alignment = unmatched_span_alignment(&left_map, &right_map);
    serde_json::json!({
        "threshold":threshold,
        "left_identity_count":left_map.len(),
        "right_identity_count":right_map.len(),
        "matched_identities":common,
        "left_only":left_only,
        "right_only":right_only,
        "unmatched_span_alignment":span_alignment,
        "matched_score_max_abs_delta":max_abs,
        "matched_score_mean_abs_delta":if common==0 {0.0} else {sum_abs/common as f64},
        "matched_score_threshold_crossings":crossings,
        "note":"Only counts, score ranges, and hashes of unmatched identity keys are retained; mention text and coordinates are not stored."
    })
}

fn unmatched_span_alignment(
    left: &BTreeMap<(usize, usize, String), f32>,
    right: &BTreeMap<(usize, usize, String), f32>,
) -> serde_json::Value {
    let left_only: Vec<_> = left.keys().filter(|key| !right.contains_key(key)).collect();
    let right_only: Vec<_> = right.keys().filter(|key| !left.contains_key(key)).collect();
    let left_spans = span_labels(left);
    let right_spans = span_labels(right);
    let spans_with_label_disagreement = left_spans
        .iter()
        .filter(|(span, labels)| right_spans.get(span).is_some_and(|other| *labels != other))
        .count();
    let same_label_left = summarize_overlap(&left_only, &right_only, true);
    let same_label_right = summarize_overlap(&right_only, &left_only, true);
    let any_label_left = summarize_overlap(&left_only, &right_only, false);
    let any_label_right = summarize_overlap(&right_only, &left_only, false);
    serde_json::json!({
        "left_unmatched_count":left_only.len(),
        "right_unmatched_count":right_only.len(),
        "shared_span_coordinates_with_label_disagreement":spans_with_label_disagreement,
        "left_unmatched_with_same_label_overlap":same_label_left.count,
        "right_unmatched_with_same_label_overlap":same_label_right.count,
        "same_label_overlap_max_iou":same_label_left.max_iou.max(same_label_right.max_iou),
        "same_label_overlap_mean_iou":mean_overlap_iou(&same_label_left, &same_label_right),
        "left_unmatched_with_any_label_overlap":any_label_left.count,
        "right_unmatched_with_any_label_overlap":any_label_right.count,
        "any_label_overlap_max_iou":any_label_left.max_iou.max(any_label_right.max_iou),
        "any_label_overlap_mean_iou":mean_overlap_iou(&any_label_left, &any_label_right),
        "max_start_boundary_delta_bytes":same_label_left.max_start_delta
            .max(same_label_right.max_start_delta)
            .max(any_label_left.max_start_delta)
            .max(any_label_right.max_start_delta),
        "max_end_boundary_delta_bytes":same_label_left.max_end_delta
            .max(same_label_right.max_end_delta)
            .max(any_label_left.max_end_delta)
            .max(any_label_right.max_end_delta),
        "raw_span_coordinates_persisted":false
    })
}

#[derive(Default)]
struct OverlapSummary {
    count: usize,
    max_iou: f64,
    sum_iou: f64,
    max_start_delta: usize,
    max_end_delta: usize,
}

fn span_labels(
    rows: &BTreeMap<(usize, usize, String), f32>,
) -> BTreeMap<(usize, usize), std::collections::BTreeSet<&str>> {
    let mut by_span = BTreeMap::new();
    for (start, end, label) in rows.keys() {
        by_span
            .entry((*start, *end))
            .or_insert_with(std::collections::BTreeSet::new)
            .insert(label.as_str());
    }
    by_span
}

fn summarize_overlap(
    primary: &[&(usize, usize, String)],
    other: &[&(usize, usize, String)],
    require_same_label: bool,
) -> OverlapSummary {
    let mut summary = OverlapSummary::default();
    for left_key in primary {
        let mut best: Option<(f64, usize, usize)> = None;
        for right_key in other {
            if require_same_label && left_key.2 != right_key.2 {
                continue;
            }
            let intersection_start = left_key.0.max(right_key.0);
            let intersection_end = left_key.1.min(right_key.1);
            if intersection_end <= intersection_start {
                continue;
            }
            let intersection = intersection_end - intersection_start;
            let union = (left_key.1 - left_key.0) + (right_key.1 - right_key.0) - intersection;
            let iou = intersection as f64 / union as f64;
            let start_delta = left_key.0.abs_diff(right_key.0);
            let end_delta = left_key.1.abs_diff(right_key.1);
            if best.is_none_or(|(best_iou, _, _)| iou > best_iou) {
                best = Some((iou, start_delta, end_delta));
            }
        }
        if let Some((iou, start_delta, end_delta)) = best {
            summary.count += 1;
            summary.max_iou = summary.max_iou.max(iou);
            summary.sum_iou += iou;
            summary.max_start_delta = summary.max_start_delta.max(start_delta);
            summary.max_end_delta = summary.max_end_delta.max(end_delta);
        }
    }
    summary
}

fn mean_overlap_iou(left: &OverlapSummary, right: &OverlapSummary) -> f64 {
    let count = left.count + right.count;
    if count == 0 {
        0.0
    } else {
        (left.sum_iou + right.sum_iou) / count as f64
    }
}

fn unmatched_score_summary(
    primary: &BTreeMap<(usize, usize, String), f32>,
    other: &BTreeMap<(usize, usize, String), f32>,
    threshold: f32,
) -> serde_json::Value {
    let mut hash = blake3::Hasher::new_derive_key("phoenix-forge/enoch-f01-unmatched-identity-v1");
    let mut count = 0usize;
    let mut min_score = f32::INFINITY;
    let mut max_score = f32::NEG_INFINITY;
    let mut nearest_threshold = f32::INFINITY;
    let mut within_001 = 0usize;
    let mut above = 0usize;
    for (key, score) in primary {
        if other.contains_key(key) {
            continue;
        }
        count += 1;
        hash.update(&(key.0 as u64).to_le_bytes());
        hash.update(&(key.1 as u64).to_le_bytes());
        hash.update(&(key.2.len() as u64).to_le_bytes());
        hash.update(key.2.as_bytes());
        min_score = min_score.min(*score);
        max_score = max_score.max(*score);
        nearest_threshold = nearest_threshold.min((*score - threshold).abs());
        within_001 += usize::from((*score - threshold).abs() <= 0.01);
        above += usize::from(*score >= threshold);
    }
    let min_score = (count > 0).then_some(min_score);
    let max_score = (count > 0).then_some(max_score);
    let nearest_threshold = (count > 0).then_some(nearest_threshold);
    serde_json::json!({
        "count":count,
        "identity_keys_blake3":hex(hash.finalize().as_bytes()),
        "score_min":min_score,
        "score_max":max_score,
        "nearest_threshold_distance":nearest_threshold,
        "within_0_01_of_threshold":within_001,
        "score_at_or_above_threshold":above
    })
}

fn window_count(source: &str, regions: &[Region]) -> usize {
    regions
        .iter()
        .map(|r| chapter_windows(&source[r.start..r.end], CHUNK_WORDS, OVERLAP_WORDS).len())
        .sum()
}

fn median(mut values: Vec<u64>) -> u64 {
    values.sort_unstable();
    values[values.len() / 2]
}
fn elapsed(start: Instant) -> u64 {
    start.elapsed().as_micros().min(u64::MAX as u128) as u64
}
fn hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        out.push(HEX[(b >> 4) as usize] as char);
        out.push(HEX[(b & 15) as usize] as char);
    }
    out
}
fn sha256(bytes: &[u8]) -> String {
    hex(&Sha256::digest(bytes))
}

fn write_receipt(path: &Path, value: &serde_json::Value) -> Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path)
        .context("refusing to overwrite attempt receipt")?;
    serde_json::to_writer_pretty(&mut file, value)?;
    file.write_all(b"\n")?;
    file.flush()?;
    Ok(())
}

fn write_failure(path: &Path, error: &str) -> Result<()> {
    let parent = path
        .parent()
        .context("failure receipt path must have a parent")?;
    fs::create_dir_all(parent)?;
    let mut file = OpenOptions::new().write(true).create_new(true).open(path)?;
    serde_json::to_writer_pretty(
        &mut file,
        &serde_json::json!({"schema":"phoenix_forge_enoch_f01_failure_v01","status":"FAIL","error":error,"source_text_persisted":false,"parsed_document_data_persisted":false,"mention_surfaces_persisted":false,"raw_profile_files_persisted":false}),
    )?;
    file.write_all(b"\n")?;
    file.flush()?;
    Ok(())
}

#[allow(dead_code)]
fn hash_model_assets(root: &Path) -> Result<Vec<(String, u64, String)>> {
    let mut files: Vec<_> = fs::read_dir(root)?
        .filter_map(|entry| entry.ok().map(|e| e.path()))
        .filter(|p| {
            if !p.is_file() {
                return false;
            }
            let name = p.file_name().and_then(|v| v.to_str()).unwrap_or_default();
            name.ends_with(".json")
                || name.ends_with("_fp32.onnx")
                || name.ends_with("_fp32.onnx.data")
        })
        .collect();
    files.sort();
    files
        .into_iter()
        .map(|path| {
            let name = path
                .file_name()
                .and_then(|v| v.to_str())
                .context("model filename not UTF-8")?
                .to_owned();
            let bytes = fs::metadata(&path)?.len();
            let mut reader = BufReader::new(File::open(&path)?);
            let mut hash = Sha256::new();
            let mut buf = [0u8; 131072];
            loop {
                let n = reader.read(&mut buf)?;
                if n == 0 {
                    break;
                }
                hash.update(&buf[..n]);
            }
            Ok((name, bytes, hex(&hash.finalize())))
        })
        .collect()
}

fn hash_file(path: &Path) -> Result<String> {
    let mut reader = BufReader::new(File::open(path)?);
    let mut hash = Sha256::new();
    let mut buf = [0u8; 131072];
    loop {
        let n = reader.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hash.update(&buf[..n]);
    }
    Ok(hex(&hash.finalize()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cached_mention_payload_uses_fixed_width_compact_fields() {
        assert!(std::mem::size_of::<LocalMention>() <= 32);
        assert!(LABELS.len() <= usize::from(u8::MAX));
    }

    #[test]
    fn fixed_window_formula_covers_partial_tail() {
        assert_eq!(
            window_count(
                "one two three four five",
                &[Region {
                    start: 0,
                    end: 23,
                    tag: 0,
                    word_base: 0
                }]
            ),
            1
        );
    }
    #[test]
    fn frozen_fingerprint_constants_have_expected_shape() {
        assert_eq!(B08_NER_FINGERPRINT.len(), 64);
        assert_eq!(SOURCE_SHA256.len(), 64);
    }
    #[test]
    fn pinned_runtime_fingerprints_have_expected_shape() {
        assert_eq!(B08_CPU_ORT_DLL_SHA256.len(), 64);
        assert_eq!(GPU_ORT_DLL_SHA256.len(), 64);
        assert_eq!(GPU_ORT_PROVIDER_DLL_SHA256.len(), 64);
        assert_eq!(GPU_ORT_SHARED_DLL_SHA256.len(), 64);
        assert_eq!(GPU_ORT130_DLL_SHA256.len(), 64);
        assert_eq!(GPU_ORT130_PROVIDER_DLL_SHA256.len(), 64);
        assert_eq!(GPU_ORT130_SHARED_DLL_SHA256.len(), 64);
        assert_eq!(GPU_ORT130_NUGET_DLL_SHA256.len(), 64);
        assert_eq!(GPU_ORT130_NUGET_PROVIDER_DLL_SHA256.len(), 64);
        assert_eq!(GPU_ORT130_NUGET_SHARED_DLL_SHA256.len(), 64);
    }

    #[test]
    fn cache_dependency_fingerprint_binds_execution_provider() {
        let model = ModelInfo {
            asset_count: 1,
            asset_bytes: 1,
            asset_manifest_sha256: "model".to_owned(),
            onnxruntime_dll_sha256: "ort".to_owned(),
            onnxruntime_cuda_provider_dll_sha256: None,
            onnxruntime_providers_shared_dll_sha256: None,
        };
        let cpu = cache_dependency_fingerprint(&model, "1.30.0", "CPUExecutionProvider", THRESHOLD)
            .unwrap();
        let cuda =
            cache_dependency_fingerprint(&model, "1.30.0", "CUDAExecutionProvider", THRESHOLD)
                .unwrap();
        assert_ne!(cpu, cuda);
    }
    #[test]
    fn threshold_comparison_is_inclusive() {
        assert!(!threshold_crosses(THRESHOLD, THRESHOLD, THRESHOLD));
        assert!(threshold_crosses(
            THRESHOLD,
            THRESHOLD - f32::EPSILON,
            THRESHOLD
        ));
    }

    #[test]
    fn mismatch_diagnostic_separates_label_changes_from_span_changes() {
        let left = BTreeMap::from([
            ((10, 15, "person".to_owned()), 0.51),
            ((30, 35, "place".to_owned()), 0.80),
            ((50, 55, "event".to_owned()), 0.70),
        ]);
        let right = BTreeMap::from([
            ((10, 15, "deity".to_owned()), 0.62),
            ((31, 35, "place".to_owned()), 0.90),
            ((100, 105, "angel".to_owned()), 0.80),
        ]);

        let diagnostic = unmatched_span_alignment(&left, &right);

        assert_eq!(
            diagnostic["shared_span_coordinates_with_label_disagreement"],
            1
        );
        assert_eq!(diagnostic["left_unmatched_with_same_label_overlap"], 1);
        assert_eq!(diagnostic["right_unmatched_with_same_label_overlap"], 1);
        assert_eq!(diagnostic["left_unmatched_with_any_label_overlap"], 2);
        assert_eq!(diagnostic["right_unmatched_with_any_label_overlap"], 2);
        assert_eq!(diagnostic["raw_span_coordinates_persisted"], false);
    }
}
