mod correctness;
mod persist;
mod planner_bench;
mod source;
mod variants;

use blake3::Hasher as Blake3;
use correctness::{compare_repeated_analysis, AnalyzerProbe, AnalyzerProbeCounts, LoopOutput};
use serde::Serialize;
use source::{freeze_corpus, verify_content, verify_corpus_unchanged, with_source, Access, Corpus};
use std::error::Error;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::time::{Instant, SystemTime, UNIX_EPOCH};
pub(crate) type RunResult<T> = Result<T, Box<dyn Error + Send + Sync>>;

const DEFAULT_ROOT: &str = r"D:\1-story\1-Notes Central\1- Core story\Newest Data\1-clean data\Lore\part 2\World\1-rewrite\!1-notes\! V5 rewite\E notes\H notes";
const WARMUP_PAIRS: usize = 2;
const BOOTSTRAP_SAMPLES: usize = 10_000;
const WIN_THRESHOLD_PERCENT: f64 = 5.0;

#[derive(Clone)]
struct Args {
    root: PathBuf,
    expected_files: usize,
    expected_bytes: u64,
    trials: usize,
    output: Option<PathBuf>,
    persist_source_views: bool,
    expected_manifest_sha256: Option<String>,
    artifact_name: Option<String>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Candidate {
    OwnedReadToEnd,
    ReadOnlyMmap,
    ExistingPlainPlanner,
    PreallocatedPlainPlanner,
    MemchrPlainPlanner,
    BorrowedSourceViews,
}

impl Candidate {
    pub(crate) fn name(self) -> &'static str {
        match self {
            Self::OwnedReadToEnd => "owned_read_to_end",
            Self::ReadOnlyMmap => "read_only_mmap",
            Self::ExistingPlainPlanner => "existing_plain_planner",
            Self::PreallocatedPlainPlanner => "preallocated_plain_planner",
            Self::MemchrPlainPlanner => "memchr_plain_planner",
            Self::BorrowedSourceViews => "borrowed_source_views",
        }
    }
}

#[derive(Clone, Serialize)]
struct TimedLoop {
    elapsed_ns: u128,
    files: u64,
    bytes: u64,
    lines: u64,
    whitespace_tokens: u64,
    segments: u64,
    derived_payload_bytes: u64,
    output_signature_blake3: String,
}

#[derive(Serialize)]
struct PairTrial {
    pair: usize,
    first: String,
    candidate_a_elapsed_ns: u128,
    candidate_b_elapsed_ns: u128,
    candidate_b_speedup_percent: f64,
}

#[derive(Serialize)]
struct VariantStats {
    candidate: String,
    p50_elapsed_ns: u128,
    p95_elapsed_ns: u128,
    min_elapsed_ns: u128,
    max_elapsed_ns: u128,
    median_decimal_mb_per_second: f64,
    median_documents_per_second: f64,
    median_source_whitespace_tokens_per_second: f64,
    core_derived_payload_bytes: u64,
}

#[derive(Serialize)]
struct SuiteReceipt {
    suite: String,
    measured_operation: String,
    correctness_comparison_policy: String,
    unscored_warmup_pairs: usize,
    paired_trials: usize,
    order: String,
    output_signatures_equal: bool,
    output_signature_blake3: String,
    candidate_a: VariantStats,
    candidate_b: VariantStats,
    median_candidate_b_speedup_percent: f64,
    paired_bootstrap_95_percent_interval: [f64; 2],
    bootstrap_resamples: usize,
    winner: String,
    winner_rule: String,
    raw_pairs: Vec<PairTrial>,
}

struct SuiteSpec {
    seed: u64,
    name: &'static str,
    operation: &'static str,
    candidates: [Candidate; 2],
}

#[derive(Serialize)]
struct Receipt {
    schema: &'static str,
    run_id: String,
    status: &'static str,
    started_unix_ns: u128,
    completed_unix_ns: u128,
    corpus_root: String,
    corpus_files: usize,
    corpus_bytes: u64,
    max_file_bytes: u64,
    duplicate_content_groups: usize,
    manifest_sha256: String,
    cache_state: &'static str,
    corpus_retained: bool,
    parsed_documents_retained: bool,
    analyzer_repeatability_probe: AnalyzerProbe,
    suites: Vec<SuiteReceipt>,
    explicitly_unmeasured: Vec<&'static str>,
}

#[derive(Serialize)]
struct FailureReceipt {
    schema: &'static str,
    run_id: String,
    status: &'static str,
    started_unix_ns: u128,
    failed_unix_ns: u128,
    corpus_root: String,
    error: String,
    corpus_content_persisted: bool,
}

fn main() {
    let args = match parse_args() {
        Ok(args) => args,
        Err(error) => {
            eprintln!("argument error: {error}");
            std::process::exit(2);
        }
    };
    if args.persist_source_views {
        let Some(expected_manifest) = args.expected_manifest_sha256.as_deref() else {
            eprintln!(
                "persistence requires --expected-manifest-sha256 from a passing benchmark receipt"
            );
            std::process::exit(2);
        };
        match persist::persist_source_views(
            &args.root,
            args.expected_files,
            args.expected_bytes,
            expected_manifest,
            args.artifact_name.as_deref(),
        ) {
            Ok(receipt) => {
                println!("status=PASS source_view_snapshot=persisted");
                println!("artifact={}", receipt.artifact_path);
                println!("artifact_bytes={}", receipt.artifact_bytes);
                println!(
                    "mapping_runs={} segments={}",
                    receipt.mapping_runs, receipt.segments
                );
                println!(
                    "receipt={}",
                    PathBuf::from(&receipt.artifact_path)
                        .with_extension("receipt.json")
                        .display()
                );
            }
            Err(error) => {
                eprintln!("source-view persistence failed: {error}");
                std::process::exit(1);
            }
        }
        return;
    }
    let started = unix_ns();
    let run_id = format!("forge-lane-a-{started}");
    let output_path = args
        .output
        .clone()
        .unwrap_or_else(|| PathBuf::from("receipts").join(format!("{run_id}.json")));

    match execute(&args, &run_id, started) {
        Ok(receipt) => match write_json(&output_path, &receipt) {
            Ok(()) => {
                println!("status=PASS");
                println!("run_id={run_id}");
                println!("receipt={}", output_path.display());
                println!(
                    "corpus_files={} corpus_bytes={}",
                    receipt.corpus_files, receipt.corpus_bytes
                );
                for suite in &receipt.suites {
                    println!(
                        "{}: winner={} candidate_b_median_speedup={:.2}% ci95=[{:.2}%,{:.2}%] output_equal={} core_payload_bytes_a={} core_payload_bytes_b={}",
                        suite.suite,
                        suite.winner,
                        suite.median_candidate_b_speedup_percent,
                        suite.paired_bootstrap_95_percent_interval[0],
                        suite.paired_bootstrap_95_percent_interval[1],
                        suite.output_signatures_equal,
                        suite.candidate_a.core_derived_payload_bytes,
                        suite.candidate_b.core_derived_payload_bytes
                    );
                }
            }
            Err(error) => {
                eprintln!("benchmark passed but metadata receipt could not be written: {error}");
                std::process::exit(1);
            }
        },
        Err(error) => {
            let failure = FailureReceipt {
                schema: "phoenix-forge-lane-a-failure-v1",
                run_id: run_id.clone(),
                status: "FAILED",
                started_unix_ns: started,
                failed_unix_ns: unix_ns(),
                corpus_root: args.root.display().to_string(),
                error: error.to_string(),
                corpus_content_persisted: false,
            };
            let _ = write_json(&output_path, &failure);
            eprintln!("status=FAILED run_id={run_id}");
            eprintln!("reason={error}");
            eprintln!("failure_receipt={}", output_path.display());
            std::process::exit(1);
        }
    }
}

fn execute(args: &Args, run_id: &str, started_unix_ns: u128) -> RunResult<Receipt> {
    if args.trials < 9 || args.trials > 200 {
        return Err(invalid("trials must be between 9 and 200"));
    }
    let corpus = freeze_corpus(&args.root)?;
    if corpus.files.len() != args.expected_files || corpus.bytes != args.expected_bytes {
        return Err(invalid(format!(
            "frozen corpus size mismatch: expected {} files/{} bytes; found {}/{}",
            args.expected_files,
            args.expected_bytes,
            corpus.files.len(),
            corpus.bytes
        )));
    }

    let analyzer_repeatability_probe = probe_analyzer_repeatability(&corpus)?;
    let baseline_b00 = run_b00(&corpus, Candidate::OwnedReadToEnd)?;
    let mapped_b00 = run_b00(&corpus, Candidate::ReadOnlyMmap)?;
    ensure_equal(&baseline_b00, &mapped_b00, "B00 preflight")?;
    let baseline_b01 = planner_bench::run_b01(&corpus, Candidate::ExistingPlainPlanner)?;
    let preallocated_b01 = planner_bench::run_b01(&corpus, Candidate::PreallocatedPlainPlanner)?;
    ensure_equal(&baseline_b01, &preallocated_b01, "B01 preflight")?;
    let memchr_b01 = planner_bench::run_b01(&corpus, Candidate::MemchrPlainPlanner)?;
    ensure_equal(&baseline_b01, &memchr_b01, "B01 memchr preflight")?;
    let source_view_b01 = planner_bench::run_b01(&corpus, Candidate::BorrowedSourceViews)?;
    ensure_equal(&baseline_b01, &source_view_b01, "B01 source-view preflight")?;
    verify_corpus_unchanged(&corpus)?;

    let seed = u64::from_le_bytes(corpus.files[0].blake3[..8].try_into().unwrap());
    let b00 = benchmark_suite(
        &corpus,
        args.trials,
        SuiteSpec {
            seed: seed ^ 0xB00B_0001,
            name: "FORGE-B00",
            operation: "open and read every fixed corpus file, BLAKE3-hash its bytes, validate against the preflight content identity, and reduce to a digest",
            candidates: [Candidate::OwnedReadToEnd, Candidate::ReadOnlyMmap],
        },
        &baseline_b00,
        run_b00,
    )?;
    let b01 = benchmark_suite(
        &corpus,
        args.trials,
        SuiteSpec {
            seed: seed ^ 0xB01B_0001,
            name: "FORGE-B01-PLANNER",
            operation: "read_to_end, BLAKE3 content identity, UTF-8 validation, newline census, then equivalent plain paragraph planning; compare existing planner against exact-capacity mapping/segment reservation, one document resident at a time",
            candidates: [Candidate::ExistingPlainPlanner, Candidate::PreallocatedPlainPlanner],
        },
        &baseline_b01,
        planner_bench::run_b01,
    )?;
    let b01_memchr = benchmark_suite(
        &corpus,
        args.trials,
        SuiteSpec {
            seed: seed ^ 0xB01B_0002,
            name: "FORGE-B01-MEMCHR",
            operation: "read_to_end, BLAKE3 content identity, UTF-8 validation, newline census, then equivalent paragraph planning; compare the existing planner against a fused memchr line scanner",
            candidates: [Candidate::ExistingPlainPlanner, Candidate::MemchrPlainPlanner],
        },
        &baseline_b01,
        planner_bench::run_b01,
    )?;
    let b01_source_view = benchmark_suite(
        &corpus,
        args.trials,
        SuiteSpec {
            seed: seed ^ 0xB01B_0003,
            name: "FORGE-B01-SOURCE-VIEW",
            operation: "read_to_end, BLAKE3 content identity, UTF-8 validation, then build exact source mappings and paragraph ranges without materializing a second spoken-text buffer; compare against the existing validated planner",
            candidates: [Candidate::ExistingPlainPlanner, Candidate::BorrowedSourceViews],
        },
        &baseline_b01,
        planner_bench::run_b01,
    )?;
    verify_corpus_unchanged(&corpus)?;

    Ok(Receipt {
        schema: "phoenix-forge-lane-a-receipt-v6",
        run_id: run_id.to_owned(),
        status: "PASS",
        started_unix_ns,
        completed_unix_ns: unix_ns(),
        corpus_root: corpus.root.display().to_string(),
        corpus_files: corpus.files.len(),
        corpus_bytes: corpus.bytes,
        max_file_bytes: corpus.max_file_bytes,
        duplicate_content_groups: corpus.duplicate_content_groups,
        manifest_sha256: corpus.manifest_sha256,
        cache_state: "warm_after_full_preflight; cold-cache not measured",
        corpus_retained: false,
        parsed_documents_retained: false,
        analyzer_repeatability_probe,
        suites: vec![b00, b01, b01_memchr, b01_source_view],
        explicitly_unmeasured: vec![
            "durable write throughput (excluded to avoid retaining corpus data)",
            "cold-cache performance",
            "CPU occupancy, physical disk traffic, allocator counts/headers, temporary allocation peaks, and peak RSS",
            "dynamic NER, dynamic chunking, concurrency, indexing, graph build, and publication",
            "semantic quality and downstream retrieval quality",
        ],
    })
}

fn benchmark_suite(
    corpus: &Corpus,
    trials: usize,
    spec: SuiteSpec,
    expected: &LoopOutput,
    run: fn(&Corpus, Candidate) -> RunResult<LoopOutput>,
) -> RunResult<SuiteReceipt> {
    let SuiteSpec {
        seed,
        name: suite,
        operation,
        candidates,
    } = spec;
    for warmup in 0..WARMUP_PAIRS {
        let order = pair_order(warmup);
        for candidate_index in order {
            ensure_equal(
                expected,
                &run(corpus, candidates[candidate_index])?,
                "warm-up",
            )?;
        }
        verify_corpus_unchanged(corpus)?;
    }

    let mut candidate_a_samples = Vec::with_capacity(trials);
    let mut candidate_b_samples = Vec::with_capacity(trials);
    let mut raw_pairs = Vec::with_capacity(trials);
    let mut speedups = Vec::with_capacity(trials);
    for pair in 0..trials {
        let order = pair_order(pair);
        let mut elapsed = [0_u128; 2];
        let mut outputs = [None, None];
        for candidate_index in order {
            let start = Instant::now();
            let result = run(corpus, candidates[candidate_index])?;
            let elapsed_ns = start.elapsed().as_nanos();
            ensure_equal(expected, &result, "measured pass")?;
            elapsed[candidate_index] = elapsed_ns;
            outputs[candidate_index] = Some(result);
        }
        if elapsed.contains(&0) {
            return Err(invalid("timer produced an empty sample"));
        }
        let speedup = (elapsed[0] as f64 / elapsed[1] as f64 - 1.0) * 100.0;
        candidate_a_samples.push(TimedLoop::from_output(
            elapsed[0],
            outputs[0]
                .as_ref()
                .ok_or_else(|| invalid("candidate A output missing"))?,
        ));
        candidate_b_samples.push(TimedLoop::from_output(
            elapsed[1],
            outputs[1]
                .as_ref()
                .ok_or_else(|| invalid("candidate B output missing"))?,
        ));
        speedups.push(speedup);
        raw_pairs.push(PairTrial {
            pair,
            first: candidates[order[0]].name().to_owned(),
            candidate_a_elapsed_ns: elapsed[0],
            candidate_b_elapsed_ns: elapsed[1],
            candidate_b_speedup_percent: speedup,
        });
        verify_corpus_unchanged(corpus)?;
    }

    let median_speedup = median(speedups.clone());
    let interval = bootstrap_median_interval(&speedups, seed, BOOTSTRAP_SAMPLES);
    let winner = if median_speedup >= WIN_THRESHOLD_PERCENT && interval[0] > 0.0 {
        candidates[1].name()
    } else if median_speedup <= -WIN_THRESHOLD_PERCENT && interval[1] < 0.0 {
        candidates[0].name()
    } else {
        "no_supported_winner"
    };

    Ok(SuiteReceipt {
        suite: suite.to_owned(),
        measured_operation: operation.to_owned(),
        correctness_comparison_policy: if suite.starts_with("FORGE-B01") {
            "exact semantic digest over source identity, every mapping and segment range, reconstructed copied source bytes, and aggregate counters; borrowed-view candidates must match the existing planner before each measured pass; analytics are unscored".to_owned()
        } else {
            "exact file count, byte count, per-file content fingerprints, and aggregate signature"
                .to_owned()
        },
        unscored_warmup_pairs: WARMUP_PAIRS,
        paired_trials: trials,
        order: "alternating by pair; candidate A first on even pairs, candidate B first on odd pairs".to_owned(),
        output_signatures_equal: true,
        output_signature_blake3: expected.signature_blake3.clone(),
        candidate_a: stats(candidates[0].name(), &candidate_a_samples),
        candidate_b: stats(candidates[1].name(), &candidate_b_samples),
        median_candidate_b_speedup_percent: median_speedup,
        paired_bootstrap_95_percent_interval: interval,
        bootstrap_resamples: BOOTSTRAP_SAMPLES,
        winner: winner.to_owned(),
        winner_rule:
            "candidate B must have >=5% median paired speed advantage and paired 95% bootstrap interval excludes zero; symmetric rule applies to candidate A"
                .to_owned(),
        raw_pairs,
    })
}

impl TimedLoop {
    fn from_output(elapsed_ns: u128, output: &LoopOutput) -> Self {
        Self {
            elapsed_ns,
            files: output.files,
            bytes: output.bytes,
            lines: output.lines,
            whitespace_tokens: output.whitespace_tokens,
            segments: output.segments,
            derived_payload_bytes: output.derived_payload_bytes,
            output_signature_blake3: output.signature_blake3.clone(),
        }
    }
}

fn stats(candidate: &str, samples: &[TimedLoop]) -> VariantStats {
    let durations: Vec<u128> = samples.iter().map(|sample| sample.elapsed_ns).collect();
    let p50 = percentile_u128(&mut durations.clone(), 0.50);
    let p95 = percentile_u128(&mut durations.clone(), 0.95);
    let min = *durations.iter().min().unwrap_or(&0);
    let max = *durations.iter().max().unwrap_or(&0);
    let mut mbps: Vec<f64> = samples
        .iter()
        .map(|sample| {
            sample.bytes as f64 * 1_000_000_000.0 / sample.elapsed_ns as f64 / 1_000_000.0
        })
        .collect();
    let mut docs: Vec<f64> = samples
        .iter()
        .map(|sample| sample.files as f64 * 1_000_000_000.0 / sample.elapsed_ns as f64)
        .collect();
    let mut token_rates: Vec<f64> = samples
        .iter()
        .map(|sample| sample.whitespace_tokens as f64 * 1_000_000_000.0 / sample.elapsed_ns as f64)
        .collect();
    VariantStats {
        candidate: candidate.to_owned(),
        p50_elapsed_ns: p50,
        p95_elapsed_ns: p95,
        min_elapsed_ns: min,
        max_elapsed_ns: max,
        median_decimal_mb_per_second: median(std::mem::take(&mut mbps)),
        median_documents_per_second: median(std::mem::take(&mut docs)),
        median_source_whitespace_tokens_per_second: median(std::mem::take(&mut token_rates)),
        core_derived_payload_bytes: samples
            .first()
            .map(|sample| sample.derived_payload_bytes)
            .unwrap_or(0),
    }
}

fn pair_order(pair: usize) -> [usize; 2] {
    if pair.is_multiple_of(2) {
        [0, 1]
    } else {
        [1, 0]
    }
}

fn probe_analyzer_repeatability(corpus: &Corpus) -> RunResult<AnalyzerProbe> {
    let mut counts = AnalyzerProbeCounts::default();
    for file in &corpus.files {
        with_source(file, Access::OwnedRead, |bytes| {
            verify_content(file, bytes)?;
            let source = std::str::from_utf8(bytes)?;
            let (scalar_changed, raw_lenses, value_lenses) = compare_repeated_analysis(source);
            if scalar_changed || !raw_lenses.is_empty() {
                counts.documents_with_output_variation += 1;
            }
            if scalar_changed {
                counts.documents_with_scalar_variation += 1;
            }
            for lens in raw_lenses {
                *counts.raw_variation_by_lens.entry(lens).or_insert(0) += 1;
            }
            for lens in value_lenses {
                *counts
                    .selected_values_changed_by_lens
                    .entry(lens)
                    .or_insert(0) += 1;
            }
            Ok(())
        })?;
    }
    Ok(AnalyzerProbe {
        analyses_per_document: 2,
        documents: corpus.files.len(),
        documents_with_output_variation: counts.documents_with_output_variation,
        documents_with_scalar_variation: counts.documents_with_scalar_variation,
        raw_variation_by_lens: counts.raw_variation_by_lens,
        selected_values_changed_by_lens: counts.selected_values_changed_by_lens,
        interpretation: "unscored repeatability diagnostic; output arrays are compared as returned, while selected values are compared after deterministic item ordering; no analysis result is persisted",
    })
}

fn run_b00(corpus: &Corpus, candidate: Candidate) -> RunResult<LoopOutput> {
    let access = match candidate {
        Candidate::OwnedReadToEnd => Access::OwnedRead,
        Candidate::ReadOnlyMmap => Access::ReadOnlyMmap,
        _ => return Err(invalid("B00 received a non-I/O candidate")),
    };
    let mut output = Blake3::new_derive_key("phoenix-forge-lane-a/b00-output/v1");
    let mut bytes_total = 0_u64;
    for file in &corpus.files {
        with_source(file, access, |bytes| {
            verify_content(file, bytes)?;
            output.update(&(file.relative_name.len() as u64).to_le_bytes());
            output.update(file.relative_name.as_bytes());
            output.update(&(bytes.len() as u64).to_le_bytes());
            output.update(&file.blake3);
            bytes_total += bytes.len() as u64;
            Ok(())
        })?;
    }
    Ok(LoopOutput {
        signature_blake3: hex(output.finalize().as_bytes()),
        plan_signature_blake3: String::new(),
        files: corpus.files.len() as u64,
        bytes: bytes_total,
        lines: 0,
        whitespace_tokens: 0,
        segments: 0,
        derived_payload_bytes: 0,
    })
}

fn ensure_equal(expected: &LoopOutput, actual: &LoopOutput, phase: &str) -> RunResult<()> {
    let mut mismatches = Vec::new();
    if expected.signature_blake3 != actual.signature_blake3 {
        mismatches.push("aggregate_signature");
    }
    if expected.plan_signature_blake3 != actual.plan_signature_blake3 {
        mismatches.push("plan_signature");
    }
    if expected.files != actual.files {
        mismatches.push("file_count");
    }
    if expected.bytes != actual.bytes {
        mismatches.push("byte_count");
    }
    if expected.lines != actual.lines {
        mismatches.push("line_count");
    }
    if expected.whitespace_tokens != actual.whitespace_tokens {
        mismatches.push("whitespace_token_count");
    }
    if expected.segments != actual.segments {
        mismatches.push("segment_count");
    }
    if !mismatches.is_empty() {
        return Err(invalid(format!(
            "candidate correctness mismatch during {phase}: {}",
            mismatches.join(",")
        )));
    }
    Ok(())
}

fn median(mut values: Vec<f64>) -> f64 {
    values.sort_by(f64::total_cmp);
    let n = values.len();
    if n == 0 {
        return 0.0;
    }
    if n % 2 == 1 {
        values[n / 2]
    } else {
        (values[n / 2 - 1] + values[n / 2]) / 2.0
    }
}

fn percentile_u128(values: &mut [u128], quantile: f64) -> u128 {
    values.sort_unstable();
    let rank = ((quantile * values.len() as f64).ceil() as usize).max(1);
    values[(rank - 1).min(values.len() - 1)]
}

fn bootstrap_median_interval(values: &[f64], seed: u64, samples: usize) -> [f64; 2] {
    let mut rng = seed.max(1);
    let mut resampled = Vec::with_capacity(values.len());
    let mut medians = Vec::with_capacity(samples);
    for _ in 0..samples {
        resampled.clear();
        for _ in values {
            rng ^= rng << 13;
            rng ^= rng >> 7;
            rng ^= rng << 17;
            resampled.push(values[(rng as usize) % values.len()]);
        }
        medians.push(median(resampled.clone()));
    }
    medians.sort_by(f64::total_cmp);
    [
        medians[samples / 40],
        medians[(samples * 39 / 40).min(samples - 1)],
    ]
}

fn parse_args() -> RunResult<Args> {
    let mut root = PathBuf::from(DEFAULT_ROOT);
    let mut expected_files = 45;
    let mut expected_bytes = 1_949_232_u64;
    let mut trials = 15_usize;
    let mut output = None;
    let mut persist_source_views = false;
    let mut expected_manifest_sha256 = None;
    let mut artifact_name = None;
    let mut args = std::env::args_os().skip(1);
    while let Some(flag) = args.next() {
        if flag.to_string_lossy() == "--persist-source-views" {
            persist_source_views = true;
            continue;
        }
        let value = args
            .next()
            .ok_or_else(|| invalid(format!("missing value for {}", flag.to_string_lossy())))?;
        match flag.to_string_lossy().as_ref() {
            "--root" => root = PathBuf::from(value),
            "--expected-files" => expected_files = value.to_string_lossy().parse()?,
            "--expected-bytes" => expected_bytes = value.to_string_lossy().parse()?,
            "--trials" => trials = value.to_string_lossy().parse()?,
            "--output" => output = Some(PathBuf::from(value)),
            "--expected-manifest-sha256" => {
                expected_manifest_sha256 = Some(value.to_string_lossy().into_owned())
            }
            "--artifact-name" => artifact_name = Some(value.to_string_lossy().into_owned()),
            other => return Err(invalid(format!("unknown argument {other}"))),
        }
    }
    if artifact_name.is_some() && !persist_source_views {
        return Err(invalid("--artifact-name requires --persist-source-views"));
    }
    Ok(Args {
        root,
        expected_files,
        expected_bytes,
        trials,
        output,
        persist_source_views,
        expected_manifest_sha256,
        artifact_name,
    })
}

fn write_json(path: &Path, value: &impl Serialize) -> RunResult<()> {
    if let Some(parent) = path.parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent)?;
        }
    }
    let data = serde_json::to_vec_pretty(value)?;
    fs::write(path, data)?;
    Ok(())
}

fn unix_ns() -> u128 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos()
}

pub(crate) fn hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        out.push(HEX[(byte >> 4) as usize] as char);
        out.push(HEX[(byte & 0x0f) as usize] as char);
    }
    out
}

pub(crate) fn invalid(message: impl Into<String>) -> Box<dyn Error + Send + Sync> {
    Box::new(io::Error::new(io::ErrorKind::InvalidData, message.into()))
}

#[cfg(test)]
#[path = "bench_tests.rs"]
mod tests;
