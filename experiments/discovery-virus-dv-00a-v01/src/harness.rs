//! Measurement harness: fresh-process timing, scoring, parity and replay.
//!
//! Timed boundary (DV-00A Benchmark Contract V01): raw UTF-8 document bytes in
//! memory -> fully materialized provisional recognition output. Tokenization,
//! normalization, interning, sentence handling, matching, deduplication and
//! output creation are all inside the timer.

use std::collections::BTreeMap;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::Instant;

use crate::alex::{EntityKind, Hit, Lexicon, ScanStats};
use crate::fixtures::{self, FixtureSet};
use crate::json::Json;
use crate::matcher_a1::{scan_combined, scan_text, A1Output, CombinedOutput};
use crate::pattern::PatternSet;
use crate::population::{self, Corpus};
use crate::registry::Registry;
use crate::sha256;
use crate::token::Vocab;

pub const WARMUPS: usize = 5;
pub const MEASURED: usize = 30;
pub const PROCESSES: usize = 3;

pub fn load_source(path: &Path) -> Result<(Vec<u8>, String), String> {
    let bytes = std::fs::read(path).map_err(|e| format!("read source: {e}"))?;
    let text = String::from_utf8(bytes.clone()).map_err(|e| format!("source not UTF-8: {e}"))?;
    Ok((bytes, text))
}

pub fn load_registry(path: &Path) -> Result<Registry, String> {
    let bytes = std::fs::read(path).map_err(|e| format!("read registry: {e}"))?;
    let text = String::from_utf8(bytes.clone()).map_err(|e| format!("registry not UTF-8: {e}"))?;
    let digest = sha256::hex(&sha256::digest(&bytes));
    Registry::parse(&text, &digest)
}

pub fn fixtures_corpus() -> (Vec<u8>, String) {
    let set = fixtures::generate(6);
    let mut text = String::new();
    for doc in &set.docs {
        text.push_str(&doc.text);
        text.push_str("\n\n");
    }
    (text.clone().into_bytes(), text)
}

pub struct BenchConfig {
    pub processes: usize,
    pub warmups: usize,
    pub measured: usize,
    pub out_dir: PathBuf,
}

impl Default for BenchConfig {
    fn default() -> Self {
        Self {
            processes: PROCESSES,
            warmups: WARMUPS,
            measured: MEASURED,
            out_dir: PathBuf::new(),
        }
    }
}

// ---------------------------------------------------------------------------
// Child process
// ---------------------------------------------------------------------------

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Arm {
    A0,
    A1,
    A1Combined,
}

impl Arm {
    pub fn parse(raw: &str) -> Option<Self> {
        match raw {
            "A0" => Some(Self::A0),
            "A1" => Some(Self::A1),
            "A1_COMBINED" => Some(Self::A1Combined),
            _ => None,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::A0 => "A0",
            Self::A1 => "A1",
            Self::A1Combined => "A1_COMBINED",
        }
    }
}

pub struct ChildRequest {
    pub arm: Arm,
    pub inventory: String,
    pub workload: String,
    pub source: PathBuf,
    pub registry: PathBuf,
    pub output: PathBuf,
    pub process_index: usize,
    pub warmups: usize,
    pub measured: usize,
    pub alloc_only: bool,
}

pub fn run_child(request: &ChildRequest) -> Result<(), String> {
    let (bytes, is_fixtures) = if request.workload == "fixtures" {
        let (bytes, _) = fixtures_corpus();
        (bytes, true)
    } else {
        let (bytes, _) = load_source(&request.source)?;
        (bytes, false)
    };
    let text = std::str::from_utf8(&bytes)
        .map_err(|e| e.to_string())?
        .to_string();

    let fixture_set: Option<FixtureSet> = if is_fixtures {
        Some(fixtures::generate(6))
    } else {
        None
    };
    let registry = if is_fixtures {
        None
    } else {
        Some(load_registry(&request.registry)?)
    };

    let build_ns: u128;
    let mut a0: Option<Lexicon> = None;
    let mut a1: Option<(PatternSet, Vocab)> = None;
    let corpus: Option<Corpus> = if is_fixtures {
        None
    } else {
        Some(population::analyze_corpus(&text))
    };

    match request.arm {
        Arm::A0 => {
            let entries = if let Some(set) = &fixture_set {
                set.entries.clone()
            } else {
                registry.as_ref().unwrap().entities.clone()
            };
            let started = Instant::now();
            a0 = Some(Lexicon::build(&entries).map_err(|e| e.to_string())?);
            build_ns = started.elapsed().as_nanos();
        }
        Arm::A1 => {
            let started = Instant::now();
            let (patterns, base): (Vec<crate::pattern::Pattern>, Vocab) =
                if let Some(set) = &fixture_set {
                    (set.patterns.clone(), fixture_vocab(set))
                } else {
                    let corpus = corpus.as_ref().unwrap();
                    let size = match request.inventory.as_str() {
                        "P16" => 16,
                        "P64" => 64,
                        "P256" => 256,
                        other => return Err(format!("unknown inventory {other}")),
                    };
                    (
                        population::benchmark_population(corpus, size),
                        corpus.vocab.fork(),
                    )
                };
            let df = if let Some(corpus) = &corpus {
                corpus.freq_map()
            } else {
                fixture_freq(fixture_set.as_ref().unwrap())
            };
            let pset = PatternSet::compile(patterns, &df, base.base_len());
            build_ns = started.elapsed().as_nanos();
            a1 = Some((pset, base));
        }
        Arm::A1Combined => {
            let entries = if let Some(set) = &fixture_set {
                set.entries.clone()
            } else {
                registry.as_ref().unwrap().entities.clone()
            };
            let started = Instant::now();
            a0 = Some(Lexicon::build(&entries).map_err(|e| e.to_string())?);
            let (patterns, base): (Vec<crate::pattern::Pattern>, Vocab) =
                if let Some(set) = &fixture_set {
                    (set.patterns.clone(), fixture_vocab(set))
                } else {
                    let corpus = corpus.as_ref().unwrap();
                    let size = match request.inventory.as_str() {
                        "P16" => 16,
                        "P64" => 64,
                        "P256" => 256,
                        other => return Err(format!("unknown inventory {other}")),
                    };
                    (
                        population::benchmark_population(corpus, size),
                        corpus.vocab.fork(),
                    )
                };
            let df = if let Some(corpus) = &corpus {
                corpus.freq_map()
            } else {
                fixture_freq(fixture_set.as_ref().unwrap())
            };
            let pset = PatternSet::compile(patterns, &df, base.base_len());
            build_ns = started.elapsed().as_nanos();
            a1 = Some((pset, base));
        }
    }

    let memory_after_build = crate::mem::snapshot();
    let file = std::fs::File::create(&request.output).map_err(|e| format!("create output: {e}"))?;
    let mut writer = std::io::BufWriter::new(file);

    if request.alloc_only {
        crate::alloc::reset();
        crate::alloc::ENABLED.store(true, std::sync::atomic::Ordering::Relaxed);
        let outcome = execute_scan(request.arm, &bytes, &mut a0, &mut a1, &corpus, &fixture_set)?;
        crate::alloc::ENABLED.store(false, std::sync::atomic::Ordering::Relaxed);
        let alloc = crate::alloc::snapshot();
        let (outputs, hash, stats) = summarize(outcome);
        let memory = crate::mem::snapshot();
        let retained = a0.as_ref().map_or(0, |l| l.compiled_bytes())
            + a1.as_ref().map_or(0, |(p, _)| p.compiled_bytes());
        let line = Json::obj()
            .put("kind", "allocation")
            .put("process", request.process_index as u64)
            .put("arm", request.arm.as_str())
            .put("inventory", request.inventory.clone())
            .put("workload", request.workload.clone())
            .put("allocations", alloc.allocations)
            .put("allocated_bytes", alloc.allocated_bytes)
            .put("deallocations", alloc.deallocations)
            .put("deallocated_bytes", alloc.deallocated_bytes)
            .put("retained_bytes", retained as u64)
            .put("outputs", outputs)
            .put("output_sha256", hash)
            .put("scan_stats", stats)
            .put("memory", memory_json(memory));
        writeln!(writer, "{}", line.compact()).map_err(|e| e.to_string())?;
        return Ok(());
    }

    let metadata = Json::obj()
        .put("kind", "run_metadata")
        .put("process", request.process_index as u64)
        .put("pid", std::process::id() as u64)
        .put("arm", request.arm.as_str())
        .put("inventory", request.inventory.clone())
        .put("workload", request.workload.clone())
        .put("input_bytes", bytes.len() as u64)
        .put("build_ns", build_ns as u64)
        .put("patterns", a1.as_ref().map_or(0, |(p, _)| p.len()) as u64)
        .put(
            "compiled_bytes",
            a1.as_ref().map_or(0, |(p, _)| p.compiled_bytes()) as u64,
        )
        .put(
            "automaton_nodes",
            a0.as_ref().map_or(0, |l| l.automaton_nodes()) as u64,
        )
        .put(
            "surface_count",
            a0.as_ref().map_or(0, |l| l.surface_count()) as u64,
        );
    writeln!(writer, "{}", metadata.compact()).map_err(|e| e.to_string())?;

    let mut hashes = Vec::new();
    let total = request.warmups + request.measured;
    for rep in 0..total {
        let started = Instant::now();
        let outcome = execute_scan(request.arm, &bytes, &mut a0, &mut a1, &corpus, &fixture_set)?;
        let latency_ns = started.elapsed().as_nanos();
        if rep < request.warmups {
            continue;
        }
        let (outputs, hash, stats) = summarize(outcome);
        hashes.push(hash.clone());
        let line = Json::obj()
            .put("kind", "observation")
            .put("process", request.process_index as u64)
            .put("arm", request.arm.as_str())
            .put("inventory", request.inventory.clone())
            .put("workload", request.workload.clone())
            .put("rep", (rep - request.warmups) as u64)
            .put("latency_ns", latency_ns as u64)
            .put("outputs", outputs)
            .put("output_sha256", hash)
            .put("stats", stats);
        writeln!(writer, "{}", line.compact()).map_err(|e| e.to_string())?;
    }

    let deterministic = hashes.windows(2).all(|w| w[0] == w[1]);
    let memory_after = crate::mem::snapshot();
    let tail = Json::obj()
        .put("kind", "run_tail")
        .put("process", request.process_index as u64)
        .put("deterministic", deterministic)
        .put("memory_after_build", memory_json(memory_after_build))
        .put("memory_after_scan", memory_json(memory_after))
        .put(
            "lexicon_fingerprint",
            a0.as_ref().map_or(String::new(), |l| l.fingerprint_hex()),
        );
    writeln!(writer, "{}", tail.compact()).map_err(|e| e.to_string())?;
    Ok(())
}

fn memory_json(snapshot: Option<crate::mem::MemorySnapshot>) -> Json {
    match snapshot {
        Some(m) => Json::obj()
            .put("working_set_bytes", m.working_set_bytes)
            .put("peak_working_set_bytes", m.peak_working_set_bytes)
            .put("pagefile_bytes", m.pagefile_bytes)
            .put("peak_pagefile_bytes", m.peak_pagefile_bytes),
        None => Json::Null,
    }
}

pub fn fixture_vocab(set: &FixtureSet) -> Vocab {
    set.vocab.fork()
}

/// True fixture token frequencies per frozen base id, used only for anchor
/// rarity selection. This is a fixture-corpus statistic, not document
/// frequency and not supervision.
pub fn fixture_freq(set: &FixtureSet) -> std::collections::HashMap<u32, u32> {
    let base_len = set.vocab.base_len() as usize;
    let mut freq: std::collections::HashMap<u32, u32> = std::collections::HashMap::new();
    for doc in &set.docs {
        let mut scratch = set.vocab.fork();
        let (tokens, _) = crate::token::tokenize(&doc.text, &mut scratch);
        for token in tokens {
            if (token.norm_id as usize) < base_len {
                *freq.entry(token.norm_id).or_insert(0) += 1;
            }
        }
    }
    freq
}

enum ScanOutcome {
    A0(Vec<Hit>, ScanStats),
    A1(A1Output),
    A1Combined(CombinedOutput),
}

fn execute_scan(
    arm: Arm,
    bytes: &[u8],
    a0: &mut Option<Lexicon>,
    a1: &mut Option<(PatternSet, Vocab)>,
    _corpus: &Option<Corpus>,
    _fixtures: &Option<FixtureSet>,
) -> Result<ScanOutcome, String> {
    let text = std::str::from_utf8(bytes).map_err(|e| e.to_string())?;
    match arm {
        Arm::A0 => {
            let lexicon = a0.as_ref().ok_or("A0 lexicon missing")?;
            let mut stats = ScanStats::default();
            let hits = lexicon.scan_with_stats(text, &mut stats);
            Ok(ScanOutcome::A0(hits, stats))
        }
        Arm::A1 => {
            let (pset, base) = a1.as_ref().ok_or("A1 pattern set missing")?;
            let output: A1Output = scan_text(pset, base, text)?;
            Ok(ScanOutcome::A1(output))
        }
        Arm::A1Combined => {
            let lexicon = a0.as_ref().ok_or("A0 lexicon missing")?;
            let (pset, base) = a1.as_ref().ok_or("A1 pattern set missing")?;
            let output: CombinedOutput = scan_combined(lexicon, pset, base, text)?;
            Ok(ScanOutcome::A1Combined(output))
        }
    }
}

/// Verification work, deliberately outside the timed boundary: output hashing
/// and stats serialization must not be charged to the scan.
fn summarize(outcome: ScanOutcome) -> (u64, String, Json) {
    match outcome {
        ScanOutcome::A0(hits, stats) => {
            let hash = crate::refmatch::surface_hash(&hits);
            let json = Json::obj()
                .put("raw_matches", stats.raw_matches)
                .put("selected", stats.selected)
                .put("boundary_rejected", stats.boundary_rejected)
                .put("capital_rejected", stats.capital_rejected)
                .put("hits", stats.hits)
                .put("unique_hits", stats.unique_hits)
                .put("ambiguous_hits", stats.ambiguous_hits)
                .put("explicit_hits", stats.explicit_hits)
                .put("explicit_capitalized", stats.explicit_capitalized)
                .put(
                    "explicit_capitalized_unique",
                    stats.explicit_capitalized_unique,
                );
            (hits.len() as u64, hash, json)
        }
        ScanOutcome::A1(output) => {
            let hash = crate::refmatch::candidate_hash(&output.candidates);
            let json = Json::obj()
                .put("tokens", output.stats.tokens)
                .put("sentences", output.stats.sentences)
                .put("anchor_occurrences", output.stats.anchor_occurrences)
                .put("triggered_checks", output.stats.triggered_checks)
                .put("slot_alternatives", output.stats.slot_alternatives)
                .put("raw_candidates", output.stats.raw_candidates)
                .put("unique_candidates", output.stats.unique_candidates)
                .put("unique_spans", output.stats.unique_spans)
                .put("sentence_rejected", output.stats.sentence_rejected);
            (output.candidates.len() as u64, hash, json)
        }
        ScanOutcome::A1Combined(output) => {
            let hash = crate::refmatch::combined_hash(&output.reconciled);
            let json = Json::obj()
                .put("a0_hits", output.a0_stats.hits)
                .put(
                    "a0_explicit_capitalized_unique",
                    output.a0_stats.explicit_capitalized_unique,
                )
                .put("tokens", output.a1_stats.tokens)
                .put("sentences", output.a1_stats.sentences)
                .put("anchor_occurrences", output.a1_stats.anchor_occurrences)
                .put("triggered_checks", output.a1_stats.triggered_checks)
                .put("slot_alternatives", output.a1_stats.slot_alternatives)
                .put("raw_candidates", output.a1_stats.raw_candidates)
                .put("unique_candidates", output.a1_stats.unique_candidates)
                .put("unique_slot_spans", output.a1_stats.unique_spans)
                .put("reconciled_spans", output.reconciled.len() as u64)
                .put("sentence_rejected", output.a1_stats.sentence_rejected);
            (output.reconciled.len() as u64, hash, json)
        }
    }
}

// ---------------------------------------------------------------------------
// Parent: benchmark
// ---------------------------------------------------------------------------

pub fn run_bench(source: &Path, registry: &Path, config: &BenchConfig) -> Result<Json, String> {
    std::fs::create_dir_all(&config.out_dir).map_err(|e| e.to_string())?;
    let raw_dir = config.out_dir.join("raw");
    std::fs::create_dir_all(&raw_dir).map_err(|e| e.to_string())?;
    let exe = std::env::current_exe().map_err(|e| e.to_string())?;

    let mut cases = Vec::new();
    let mut all_cpu_samples: Vec<f64> = Vec::new();
    let arms: [(Arm, &[(&str, &str)]); 3] = [
        (Arm::A0, &[("REG", "shortrun"), ("REG", "fixtures")]),
        (
            Arm::A1,
            &[
                ("P16", "shortrun"),
                ("P64", "shortrun"),
                ("P256", "shortrun"),
                ("FX", "fixtures"),
            ],
        ),
        (
            Arm::A1Combined,
            &[
                ("P16", "shortrun"),
                ("P64", "shortrun"),
                ("P256", "shortrun"),
                ("FX", "fixtures"),
            ],
        ),
    ];
    for (arm, workloads) in arms {
        for &(inventory, workload) in workloads {
            let mut observations: Vec<u64> = Vec::new();
            let mut outputs = 0u64;
            let mut stats = Json::Null;
            let mut hashes: Vec<String> = Vec::new();
            let mut deterministic = true;
            let mut build_ns = 0u64;
            let mut memory: Option<Json> = None;
            let mut pattern_count = 0u64;
            let mut case_cpu_samples: Vec<f64> = Vec::new();
            for process in 0..config.processes {
                let path = raw_dir.join(format!(
                    "{}-{}-{}-p{}.jsonl",
                    arm.as_str(),
                    inventory,
                    workload,
                    process
                ));
                let cpu_before = crate::mem::cpu_times();
                let mut command = std::process::Command::new(&exe);
                command
                    .arg("bench-child")
                    .arg(arm.as_str())
                    .arg(inventory)
                    .arg(workload)
                    .arg(source)
                    .arg(registry)
                    .arg(&path)
                    .arg(process.to_string());
                let status = command.status().map_err(|e| format!("spawn child: {e}"))?;
                let cpu_after = crate::mem::cpu_times();
                if let (Some(b), Some(a)) = (cpu_before, cpu_after) {
                    if let Some(pct) = crate::mem::cpu_busy_pct(b, a) {
                        case_cpu_samples.push(pct);
                        all_cpu_samples.push(pct);
                    }
                }
                if !status.success() {
                    return Err(format!("bench child failed: {status}"));
                }
                let content = std::fs::read_to_string(&path).map_err(|e| e.to_string())?;
                for line in content.lines() {
                    let value = crate::json::parse(line)?;
                    match value.get("kind").and_then(Json::as_str) {
                        Some("observation") => {
                            observations.push(
                                value
                                    .get("latency_ns")
                                    .and_then(Json::as_u64)
                                    .ok_or("observation missing latency")?,
                            );
                            outputs = value
                                .get("outputs")
                                .and_then(Json::as_u64)
                                .ok_or("observation missing outputs")?;
                            stats = value.get("stats").cloned().unwrap_or(Json::Null);
                            if let Some(hash) = value.get("output_sha256").and_then(Json::as_str) {
                                hashes.push(hash.to_string());
                            }
                        }
                        Some("run_metadata") => {
                            build_ns = value.get("build_ns").and_then(Json::as_u64).unwrap_or(0);
                            pattern_count =
                                value.get("patterns").and_then(Json::as_u64).unwrap_or(0);
                        }
                        Some("run_tail") => {
                            deterministic &= value
                                .get("deterministic")
                                .and_then(|v| match v {
                                    Json::Bool(b) => Some(*b),
                                    _ => None,
                                })
                                .unwrap_or(false);
                            memory = value.get("memory_after_scan").cloned();
                        }
                        _ => {}
                    }
                }
            }
            hashes.sort();
            hashes.dedup();
            deterministic &= hashes.len() == 1;
            let mut sorted = observations.clone();
            sorted.sort_unstable();
            let cpu_summary = cpu_summary_json(&case_cpu_samples);
            let case = Json::obj()
                .put("arm", arm.as_str())
                .put("inventory", inventory)
                .put("workload", workload)
                .put("observations", sorted.len() as u64)
                .put("p50_ns", percentile(&sorted, 50))
                .put("p95_ns", percentile(&sorted, 95))
                .put("p99_ns", percentile(&sorted, 99))
                .put("max_ns", sorted.last().copied().unwrap_or(0))
                .put("min_ns", sorted.first().copied().unwrap_or(0))
                .put(
                    "mean_ns",
                    if sorted.is_empty() {
                        0
                    } else {
                        sorted.iter().sum::<u64>() / sorted.len() as u64
                    },
                )
                .put("outputs_last", outputs)
                .put("patterns", pattern_count)
                .put("build_ns", build_ns)
                .put("deterministic", deterministic)
                .put("distinct_output_hashes", hashes.len() as u64)
                .put("output_sha256", hashes.first().cloned().unwrap_or_default())
                .put("cpu_telemetry", cpu_summary)
                .put("stats", stats)
                .put("memory", memory.unwrap_or(Json::Null));
            cases.push(case);
        }
    }

    let summary = Json::obj()
        .put("contract", "dv00a.bench/v2")
        .put("processes", config.processes as u64)
        .put("warmups", config.warmups as u64)
        .put("measured", config.measured as u64)
        .put("overall_cpu_telemetry", cpu_summary_json(&all_cpu_samples))
        .put("cases", Json::Arr(cases));
    let path = config.out_dir.join("bench-summary.json");
    std::fs::write(&path, summary.pretty()).map_err(|e| e.to_string())?;
    Ok(summary)
}

pub fn percentile(sorted: &[u64], p: usize) -> u64 {
    if sorted.is_empty() {
        return 0;
    }
    sorted[(sorted.len() * p).div_ceil(100).saturating_sub(1)]
}

fn cpu_summary_json(samples: &[f64]) -> Json {
    if samples.is_empty() {
        return Json::Null;
    }
    let mut sorted = samples.to_vec();
    sorted.sort_by(|a, b| a.total_cmp(b));
    let mean = sorted.iter().sum::<f64>() / sorted.len() as f64;
    let median = sorted[sorted.len() / 2];
    Json::obj()
        .put("windows", sorted.len() as u64)
        .put("min_pct", sorted.first().copied().unwrap_or(0.0))
        .put("median_pct", median)
        .put("mean_pct", mean)
        .put("max_pct", sorted.last().copied().unwrap_or(0.0))
}

// ---------------------------------------------------------------------------
// Scoring
// ---------------------------------------------------------------------------

pub fn run_score(registry_path: &Path, out: &Path) -> Result<Json, String> {
    // A0 uses the fixture registry, not the R05 registry: the fixture
    // population has its own experimenter-supplied entity list.
    let _ = registry_path;
    let set = fixtures::generate(6);
    let lexicon = Lexicon::build(&set.entries).map_err(|e| e.to_string())?;
    let base = fixture_vocab(&set);
    let freq = fixture_freq(&set);
    let pset = PatternSet::compile(set.patterns.clone(), &freq, base.base_len());

    let mut total_a0_pre = fixtures::Score::default();
    let mut total_a0 = fixtures::Score::default();
    let mut total_a0_r05 = fixtures::Score::default();
    let mut total_a1 = fixtures::Score::default();
    let mut families = Vec::new();
    for family in fixtures::FAMILIES {
        let docs = set.docs.iter().filter(|d| d.family == family);
        let mut a0_pre_score = fixtures::Score::default();
        let mut a0_score = fixtures::Score::default();
        let mut a0_r05_score = fixtures::Score::default();
        let mut a1_score = fixtures::Score::default();
        let mut gold_spans = 0u64;
        for doc in docs {
            gold_spans += doc.gold.len() as u64;
            // A0 pre-filter (raw whole-word automaton matches before leftmost-longest & capital gate).
            let a0_pre_spans = lexicon.raw_boundary_spans(&doc.text);
            let s0_pre = fixtures::score_spans(&doc.gold, &a0_pre_spans);
            add_score(&mut a0_pre_score, &s0_pre);
            // A0 predicted spans (post-filter: leftmost-longest + boundary + capital gate).
            let hits = lexicon.scan(&doc.text);
            let a0_spans: Vec<(u32, u32)> = hits.iter().map(|h| (h.start, h.end)).collect();
            let s0 = fixtures::score_spans(&doc.gold, &a0_spans);
            add_score(&mut a0_score, &s0);
            // A0 R05-strict filter (explicit label/alias + capitalized + unique).
            let a0_r05_spans: Vec<(u32, u32)> = hits
                .iter()
                .filter(|h| {
                    matches!(
                        h.source,
                        crate::alex::SurfaceSource::Label | crate::alex::SurfaceSource::Alias
                    ) && h.resolution.unique().is_some()
                        && doc
                            .text
                            .get(h.start as usize..)
                            .and_then(|rest| rest.chars().next())
                            .is_some_and(char::is_uppercase)
                })
                .map(|h| (h.start, h.end))
                .collect();
            let s0_r05 = fixtures::score_spans(&doc.gold, &a0_r05_spans);
            add_score(&mut a0_r05_score, &s0_r05);
            // A1 predicted spans.
            let output = scan_text(&pset, &base, &doc.text)?;
            let mut a1_spans: Vec<(u32, u32)> = output
                .candidates
                .iter()
                .map(|c| (c.start_byte, c.end_byte))
                .collect();
            a1_spans.sort_unstable();
            a1_spans.dedup();
            let s1 = fixtures::score_spans(&doc.gold, &a1_spans);
            add_score(&mut a1_score, &s1);
        }
        add_score(&mut total_a0_pre, &a0_pre_score);
        add_score(&mut total_a0, &a0_score);
        add_score(&mut total_a0_r05, &a0_r05_score);
        add_score(&mut total_a1, &a1_score);
        families.push(
            Json::obj()
                .put("family", family)
                .put("gold_spans", gold_spans)
                .put("a0_pre_filter", score_json(&a0_pre_score))
                .put("a0", score_json(&a0_score))
                .put("a0_r05_strict", score_json(&a0_r05_score))
                .put("a1", score_json(&a1_score)),
        );
    }

    let report = Json::obj()
        .put("contract", "dv00a.exact-span-score/v1")
        .put("fixture_documents", set.docs.len() as u64)
        .put(
            "fixture_gold_spans",
            set.docs.iter().map(|d| d.gold.len()).sum::<usize>() as u64,
        )
        .put(
            "totals",
            Json::obj()
                .put("a0_pre_filter", score_json(&total_a0_pre))
                .put("a0", score_json(&total_a0))
                .put("a0_r05_strict", score_json(&total_a0_r05))
                .put("a1", score_json(&total_a1)),
        )
        .put("families", Json::Arr(families));
    std::fs::write(out, report.pretty()).map_err(|e| e.to_string())?;
    Ok(report)
}

fn fixture_base(set: &FixtureSet) -> Vocab {
    fixture_vocab(set)
}

#[allow(dead_code)]
fn _unused_fixture_base(set: &FixtureSet) -> Vocab {
    fixture_base(set)
}

fn add_score(total: &mut fixtures::Score, part: &fixtures::Score) {
    total.gold += part.gold;
    total.predicted += part.predicted;
    total.true_positive += part.true_positive;
    total.false_positive += part.false_positive;
    total.false_negative += part.false_negative;
}

fn score_json(score: &fixtures::Score) -> Json {
    Json::obj()
        .put("gold", score.gold)
        .put("predicted", score.predicted)
        .put("true_positive", score.true_positive)
        .put("false_positive", score.false_positive)
        .put("false_negative", score.false_negative)
        .put("precision", score.precision())
        .put("recall", score.recall())
        .put("f1", score.f1())
}

// ---------------------------------------------------------------------------
// Parity
// ---------------------------------------------------------------------------

pub fn run_parity(source: &Path, registry_path: &Path, out: &Path) -> Result<Json, String> {
    let (bytes, text) = load_source(source)?;
    let registry = load_registry(registry_path)?;
    let lexicon = Lexicon::build(&registry.entities).map_err(|e| e.to_string())?;
    let corpus = population::analyze_corpus(&text);
    let fixture_set = fixtures::generate(6);

    let mut cases = Vec::new();

    // A0 on the pinned workload.
    let parity = crate::refmatch::surface_parity(&lexicon, &text);
    cases.push(
        Json::obj()
            .put("case", "A0/REG/shortrun")
            .put("optimized", parity.optimized as u64)
            .put("reference", parity.reference as u64)
            .put("mismatches", parity.mismatches as u64)
            .put("optimized_sha256", parity.optimized_hash)
            .put("reference_sha256", parity.reference_hash)
            .put(
                "examples",
                Json::Arr(parity.examples.into_iter().map(Json::Str).collect()),
            ),
    );

    // A0 on fixtures.
    let fixture_lexicon = Lexicon::build(&fixture_set.entries).map_err(|e| e.to_string())?;
    let mut fixture_mismatches = 0usize;
    let mut fixture_cases = 0u64;
    let mut fixture_optimized = String::new();
    let mut fixture_reference = String::new();
    for doc in &fixture_set.docs {
        let parity = crate::refmatch::surface_parity(&fixture_lexicon, &doc.text);
        fixture_mismatches += parity.mismatches;
        fixture_cases += 1;
        fixture_optimized.push_str(&parity.optimized_hash);
        fixture_reference.push_str(&parity.reference_hash);
    }
    cases.push(
        Json::obj()
            .put("case", "A0/REG/fixtures")
            .put("cases", fixture_cases)
            .put("mismatches", fixture_mismatches as u64)
            .put(
                "optimized_sha256",
                sha256::hex(&sha256::digest(fixture_optimized.as_bytes())),
            )
            .put(
                "reference_sha256",
                sha256::hex(&sha256::digest(fixture_reference.as_bytes())),
            ),
    );

    // A1 on each benchmark inventory over Shortrun.
    for inventory in ["P16", "P64", "P256"] {
        let size = match inventory {
            "P16" => 16,
            "P64" => 64,
            _ => 256,
        };
        let patterns = population::benchmark_population(&corpus, size);
        let df = corpus.freq_map();
        let pset = PatternSet::compile(patterns, &df, corpus.vocab_len());
        let output = scan_text(&pset, &corpus.vocab.fork(), &text)?;
        let parity = crate::refmatch::candidate_parity(&pset, &output.tokens, &output.candidates);
        cases.push(
            Json::obj()
                .put("case", format!("A1/{inventory}/shortrun"))
                .put("patterns", pset.len() as u64)
                .put("optimized", parity.optimized as u64)
                .put("reference", parity.reference as u64)
                .put("mismatches", parity.mismatches as u64)
                .put("optimized_sha256", parity.optimized_hash)
                .put("reference_sha256", parity.reference_hash)
                .put(
                    "examples",
                    Json::Arr(parity.examples.into_iter().map(Json::Str).collect()),
                ),
        );

        let combined = scan_combined(&lexicon, &pset, &corpus.vocab.fork(), &text)?;
        let a0_ref = crate::refmatch::reference_surface_hits(&lexicon, &text);
        let a1_ref = crate::refmatch::reference_candidates(&pset, &combined.tokens);
        let comb_ref = crate::matcher_a1::reconcile_spans(&a0_ref, &a1_ref);
        let opt_comb_hash = crate::refmatch::combined_hash(&combined.reconciled);
        let ref_comb_hash = crate::refmatch::combined_hash(&comb_ref);
        let comb_mismatches = if opt_comb_hash == ref_comb_hash {
            0u64
        } else {
            1u64
        };
        cases.push(
            Json::obj()
                .put("case", format!("A1_COMBINED/{inventory}/shortrun"))
                .put("patterns", pset.len() as u64)
                .put("optimized", combined.reconciled.len() as u64)
                .put("reference", comb_ref.len() as u64)
                .put("mismatches", comb_mismatches)
                .put("optimized_sha256", opt_comb_hash)
                .put("reference_sha256", ref_comb_hash)
                .put("examples", Json::Arr(Vec::new())),
        );
    }

    // A1 on fixtures.
    let mut base = fixture_vocab(&fixture_set);
    let freq = fixture_freq(&fixture_set);
    let pset = PatternSet::compile(fixture_set.patterns.clone(), &freq, base.base_len());
    let mut mismatch_total = 0usize;
    let mut doc_count = 0u64;
    let mut optimized_hashes = String::new();
    let mut reference_hashes = String::new();
    for doc in &fixture_set.docs {
        let output = scan_text(&pset, &base, &doc.text)?;
        let parity = crate::refmatch::candidate_parity(&pset, &output.tokens, &output.candidates);
        mismatch_total += parity.mismatches;
        doc_count += 1;
        optimized_hashes.push_str(&parity.optimized_hash);
        reference_hashes.push_str(&parity.reference_hash);
    }
    let _ = &mut base;
    cases.push(
        Json::obj()
            .put("case", "A1/FX/fixtures")
            .put("cases", doc_count)
            .put("mismatches", mismatch_total as u64)
            .put(
                "optimized_sha256",
                sha256::hex(&sha256::digest(optimized_hashes.as_bytes())),
            )
            .put(
                "reference_sha256",
                sha256::hex(&sha256::digest(reference_hashes.as_bytes())),
            ),
    );

    let total_mismatches: u64 = cases
        .iter()
        .filter_map(|case| case.get("mismatches").and_then(Json::as_u64))
        .sum();
    let report = Json::obj()
        .put("contract", "dv00a.matcher-parity/v1")
        .put("source_sha256", sha256::hex(&sha256::digest(&bytes)))
        .put("registry_sha256", registry.source_sha256)
        .put("total_mismatches", total_mismatches)
        .put("pass", total_mismatches == 0)
        .put("cases", Json::Arr(cases));
    std::fs::write(out, report.pretty()).map_err(|e| e.to_string())?;
    Ok(report)
}

// ---------------------------------------------------------------------------
// Replay
// ---------------------------------------------------------------------------

pub fn run_replay(
    source: &Path,
    registry_path: &Path,
    bench_summary: &Path,
    parity_receipt: &Path,
    out: &Path,
) -> Result<Json, String> {
    let (bytes, text) = load_source(source)?;
    let registry = load_registry(registry_path)?;
    let parity =
        crate::json::parse(&std::fs::read_to_string(parity_receipt).map_err(|e| e.to_string())?)?;
    let bench =
        crate::json::parse(&std::fs::read_to_string(bench_summary).map_err(|e| e.to_string())?)?;

    // Recompute the reference hashes without looking at the optimized output.
    let lexicon = Lexicon::build(&registry.entities).map_err(|e| e.to_string())?;
    let a0_reference = crate::refmatch::reference_surface_hits(&lexicon, &text);
    let a0_hash = crate::refmatch::surface_hash(&a0_reference);

    let corpus = population::analyze_corpus(&text);
    let patterns = population::benchmark_population(&corpus, 64);
    let df = corpus.freq_map();
    let pset = PatternSet::compile(patterns, &df, corpus.vocab_len());
    let base = corpus.vocab.fork();
    let mut text_vocab = base.fork();
    let (tokens, _) = crate::token::tokenize(&text, &mut text_vocab);
    let a1_reference = crate::refmatch::reference_candidates(&pset, &tokens);
    let a1_hash = crate::refmatch::candidate_hash(&a1_reference);
    let combined_reference = crate::matcher_a1::reconcile_spans(&a0_reference, &a1_reference);
    let combined_hash = crate::refmatch::combined_hash(&combined_reference);

    let checks = vec![
        compare(
            "A0/REG/shortrun",
            &a0_hash,
            find_case(&parity, "A0/REG/shortrun").and_then(|c| c.get("reference_sha256")),
            find_bench_case(&bench, "A0", "REG", "shortrun").and_then(|c| c.get("output_sha256")),
        ),
        compare(
            "A1/P64/shortrun",
            &a1_hash,
            find_case(&parity, "A1/P64/shortrun").and_then(|c| c.get("reference_sha256")),
            find_bench_case(&bench, "A1", "P64", "shortrun").and_then(|c| c.get("output_sha256")),
        ),
        compare(
            "A1_COMBINED/P64/shortrun",
            &combined_hash,
            find_case(&parity, "A1_COMBINED/P64/shortrun").and_then(|c| c.get("reference_sha256")),
            find_bench_case(&bench, "A1_COMBINED", "P64", "shortrun")
                .and_then(|c| c.get("output_sha256")),
        ),
    ];

    let all_match = checks.iter().all(|c| {
        c.get("match").and_then(|v| match v {
            Json::Bool(b) => Some(*b),
            _ => None,
        }) == Some(true)
    });
    let report = Json::obj()
        .put("contract", "dv00a.independent-replay/v1")
        .put("source_sha256", sha256::hex(&sha256::digest(&bytes)))
        .put(
            "recomputed_with",
            "reference matchers (direct byte comparison; full enumeration)",
        )
        .put("checks", Json::Arr(checks))
        .put("all_match", all_match);
    std::fs::write(out, report.pretty()).map_err(|e| e.to_string())?;
    Ok(report)
}

fn find_case<'a>(document: &'a Json, name: &str) -> Option<&'a Json> {
    document
        .get("cases")
        .and_then(Json::as_arr)?
        .iter()
        .find(|case| case.get("case").and_then(Json::as_str) == Some(name))
}

fn find_bench_case<'a>(
    document: &'a Json,
    arm: &str,
    inventory: &str,
    workload: &str,
) -> Option<&'a Json> {
    document
        .get("cases")
        .and_then(Json::as_arr)?
        .iter()
        .find(|case| {
            case.get("arm").and_then(Json::as_str) == Some(arm)
                && case.get("inventory").and_then(Json::as_str) == Some(inventory)
                && case.get("workload").and_then(Json::as_str) == Some(workload)
        })
}

fn compare(name: &str, recomputed: &str, parity: Option<&Json>, bench: Option<&Json>) -> Json {
    let parity_hash = parity.and_then(Json::as_str).unwrap_or("");
    let bench_hash = bench.and_then(Json::as_str).unwrap_or("");
    Json::obj()
        .put("case", name)
        .put("recomputed_sha256", recomputed)
        .put("parity_reference_sha256", parity_hash)
        .put("bench_optimized_sha256", bench_hash)
        .put(
            "match",
            !recomputed.is_empty() && recomputed == parity_hash && recomputed == bench_hash,
        )
}

// ---------------------------------------------------------------------------
// Small helpers used by the reports
// ---------------------------------------------------------------------------

pub fn inventory_table(corpus: &Corpus, size: usize) -> Json {
    let patterns = population::benchmark_population(corpus, size);
    let df = corpus.freq_map();
    let pset = PatternSet::compile(patterns, &df, corpus.vocab_len());
    let mut groups: BTreeMap<&str, u64> = BTreeMap::new();
    for pattern in &pset.patterns {
        *groups.entry(pattern.group).or_insert(0) += 1;
    }
    let group_json = groups
        .into_iter()
        .fold(Json::obj(), |acc, (name, count)| acc.put(name, count));
    Json::obj()
        .put(
            "inventory",
            match size {
                16 => "P16",
                64 => "P64",
                _ => "P256",
            },
        )
        .put("patterns", pset.len() as u64)
        .put("anchors", pset.anchor_count() as u64)
        .put("compiled_bytes", pset.compiled_bytes() as u64)
        .put("groups", group_json)
        .put(
            "manifest",
            population::manifest(
                match size {
                    16 => "P16",
                    64 => "P64",
                    _ => "P256",
                },
                &pset.patterns,
                corpus,
            ),
        )
}

pub fn entity_kind_name(kind: EntityKind) -> &'static str {
    kind.as_str()
}

#[allow(dead_code)]
fn _assert_path(_: &PathBuf) {}
