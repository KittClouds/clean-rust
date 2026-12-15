use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs::{self, File};
use std::io::{BufWriter, Write};
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{Context, Result};
use blake3::Hasher as Blake3;
use clap::{Parser, Subcommand, ValueEnum};
use gliner25_fast_runner::chunk::chapter_windows;
use gliner25_fast_runner::fast_engine::{
    BatchStageTimings, DeviceKind, ExtractedMention, FastBoundaryEngine, FastConfig, FastPrecision,
    ProviderPlacementSummary,
};
use gliner25_fast_runner::rescue::DeterministicRegistryMatcher;
use gliner25_rs::{BoundaryConfig, BoundaryEngine, BoundaryParams, Precision, SchemaTask};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

#[derive(Parser)]
#[command(
    version,
    about = "GLiNER 2.5 Base & Small Optimized Rust Runner & Comparator"
)]
struct Cli {
    #[command(subcommand)]
    command: Command,
}

#[derive(Clone, Copy, ValueEnum)]
enum DeviceArg {
    Cpu,
    Cuda,
}

#[derive(Clone, Copy, ValueEnum)]
enum FastPrecisionArg {
    Fp32,
    Fp16Io,
    Fp16EncFp32Head,
}

#[derive(Clone, Copy, ValueEnum)]
enum PipelineModeArg {
    Full,
    Rescue,
    Selective,
}

#[derive(Subcommand)]
enum Command {
    /// Arm A: Baseline unmodified gliner25-rs::BoundaryEngine over original ONNX export
    BaselineCensus {
        #[arg(long)]
        model: PathBuf,
        #[arg(long)]
        schema: PathBuf,
        #[arg(long)]
        document: PathBuf,
        #[arg(long)]
        output_jsonl: PathBuf,
        #[arg(long)]
        receipt: PathBuf,
        #[arg(long, default_value_t = 384)]
        chunk_words: usize,
        #[arg(long, default_value_t = 64)]
        overlap_words: usize,
        #[arg(long, default_value_t = 0.5)]
        threshold: f32,
        #[arg(long, default_value_t = 8)]
        threads: usize,
        #[arg(long, default_value_t = 1)]
        warmup: usize,
        #[arg(long, default_value_t = 3)]
        runs: usize,
        #[arg(long, default_value = "fp32")]
        precision: String,
    },
    /// Arms B/C/D/E: Custom optimized FastBoundaryEngine (Base or Small)
    FastCensus {
        #[arg(long)]
        arm: String,
        #[arg(long)]
        model: PathBuf,
        #[arg(long)]
        schema: PathBuf,
        #[arg(long)]
        document: PathBuf,
        #[arg(long)]
        output_jsonl: PathBuf,
        #[arg(long)]
        receipt: PathBuf,
        #[arg(long, value_enum, default_value_t = DeviceArg::Cuda)]
        device: DeviceArg,
        #[arg(long, default_value_t = 0)]
        device_id: i32,
        #[arg(long, value_enum, default_value_t = FastPrecisionArg::Fp16Io)]
        precision: FastPrecisionArg,
        #[arg(long, default_value_t = false)]
        tf32: bool,
        #[arg(long, default_value_t = true, action = clap::ArgAction::Set)]
        io_binding: bool,
        #[arg(long, default_value_t = false)]
        cuda_graph: bool,
        #[arg(long, default_value_t = 8)]
        threads: usize,
        #[arg(long, default_value_t = 1)]
        batch_size: usize,
        #[arg(long, default_value_t = 384)]
        chunk_words: usize,
        #[arg(long, default_value_t = 64)]
        overlap_words: usize,
        #[arg(long, default_value_t = 0.5)]
        threshold: f32,
        #[arg(long, default_value_t = 1)]
        warmup: usize,
        #[arg(long, default_value_t = 3)]
        runs: usize,
        #[arg(long)]
        profile_dir: Option<PathBuf>,
        #[arg(long)]
        registry: Option<PathBuf>,
        #[arg(long, value_enum, default_value_t = PipelineModeArg::Full)]
        mode: PipelineModeArg,
        #[arg(long, default_value_t = 1)]
        min_novel_to_route: usize,
    },
    /// Run a model over the frozen 36-passage gold probe (probe/passages.jsonl)
    GoldProbe {
        #[arg(long)]
        arm: String,
        #[arg(long)]
        model: PathBuf,
        #[arg(long)]
        passages: PathBuf,
        #[arg(long)]
        output_jsonl: PathBuf,
        #[arg(long)]
        receipt: PathBuf,
        #[arg(long, value_enum, default_value_t = DeviceArg::Cuda)]
        device: DeviceArg,
        #[arg(long, value_enum, default_value_t = FastPrecisionArg::Fp16Io)]
        precision: FastPrecisionArg,
        #[arg(long, default_value_t = false)]
        tf32: bool,
        #[arg(long, default_value_t = true, action = clap::ArgAction::Set)]
        io_binding: bool,
        #[arg(long, default_value_t = 4)]
        batch_size: usize,
        #[arg(long, default_value_t = 0.5)]
        threshold: f32,
        #[arg(long)]
        registry: Option<PathBuf>,
        #[arg(long, value_enum, default_value_t = PipelineModeArg::Full)]
        mode: PipelineModeArg,
        #[arg(long, default_value_t = 1)]
        min_novel_to_route: usize,
    },
    /// Compare two JSONL mention outputs for exact span/label/score parity
    ParityCheck {
        #[arg(long)]
        reference: PathBuf,
        #[arg(long)]
        candidate: PathBuf,
        #[arg(long)]
        output: PathBuf,
    },
}

#[derive(Deserialize)]
struct Schema {
    schema_id: String,
    labels: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct MentionRow {
    document: String,
    document_sha256: String,
    schema_id: String,
    chunk_index: u32,
    chapter: u32,
    start: usize,
    end: usize,
    label: String,
    text: String,
    score: f32,
    provenance: String,
}

#[derive(Deserialize)]
struct PassageRow {
    id: String,
    text: String,
}

#[derive(Serialize)]
struct ProbePredictionRow {
    arm: String,
    id: String,
    entities: Vec<ProbeEntity>,
    invoked_neural: bool,
    rescued_count: usize,
}

#[derive(Serialize)]
struct ProbeEntity {
    text: String,
    label: String,
    score: f32,
    start: usize,
    end: usize,
    provenance: String,
}

fn peak_working_set_bytes() -> u64 {
    #[cfg(windows)]
    unsafe {
        use windows_sys::Win32::System::ProcessStatus::{
            GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS,
        };
        use windows_sys::Win32::System::Threading::GetCurrentProcess;
        let mut pmc: PROCESS_MEMORY_COUNTERS = std::mem::zeroed();
        pmc.cb = std::mem::size_of::<PROCESS_MEMORY_COUNTERS>() as u32;
        if GetProcessMemoryInfo(GetCurrentProcess(), &mut pmc, pmc.cb) != 0 {
            return pmc.PeakWorkingSetSize as u64;
        }
        0
    }
    #[cfg(not(windows))]
    {
        0
    }
}

fn sha256_bytes(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    format!("{:x}", h.finalize())
}

fn median(vals: &mut [f64]) -> f64 {
    vals.sort_by(|a, b| a.total_cmp(b));
    let n = vals.len();
    if n == 0 {
        0.0
    } else if n % 2 == 1 {
        vals[n / 2]
    } else {
        (vals[n / 2 - 1] + vals[n / 2]) * 0.5
    }
}

fn dedup_and_write_jsonl(
    doc_name: &str,
    doc_sha: &str,
    schema_id: &str,
    doc_text: &str,
    windows: &[gliner25_fast_runner::chunk::Chunk],
    per_window: &[Vec<ExtractedMention>],
    out_path: &Path,
) -> Result<(usize, usize, usize, String, BTreeMap<String, usize>)> {
    if let Some(parent) = out_path.parent() {
        fs::create_dir_all(parent)?;
    }
    let mut seen: HashSet<(usize, usize, String)> = HashSet::new();
    let mut rows: Vec<MentionRow> = Vec::new();
    let mut overlap_dups = 0usize;
    let mut invalid_ranges = 0usize;
    let mut by_label: BTreeMap<String, usize> = BTreeMap::new();

    for (win, mentions) in windows.iter().zip(per_window.iter()) {
        for m in mentions {
            let g_start = win.byte_start + m.byte_start;
            let g_end = win.byte_start + m.byte_end;
            if g_end > doc_text.len() || g_start >= g_end || &doc_text[g_start..g_end] != m.text {
                invalid_ranges += 1;
                continue;
            }
            if !seen.insert((g_start, g_end, m.label.clone())) {
                overlap_dups += 1;
                continue;
            }
            *by_label.entry(m.label.clone()).or_insert(0) += 1;
            rows.push(MentionRow {
                document: doc_name.to_owned(),
                document_sha256: doc_sha.to_owned(),
                schema_id: schema_id.to_owned(),
                chunk_index: win.index,
                chapter: win.chapter,
                start: g_start,
                end: g_end,
                label: m.label.clone(),
                text: m.text.clone(),
                score: m.score,
                provenance: m.provenance.clone(),
            });
        }
    }
    rows.sort_by(|a, b| {
        a.start
            .cmp(&b.start)
            .then_with(|| a.end.cmp(&b.end))
            .then_with(|| a.label.cmp(&b.label))
    });

    let mut f = BufWriter::new(File::create(out_path)?);
    let mut hasher = Blake3::new();
    for r in &rows {
        // Canonical identity hash (order-stable over start, end, label, text)
        let line = serde_json::to_string(r)?;
        writeln!(f, "{line}")?;
        let id_line = format!("{}:{}:{}:{}\n", r.start, r.end, r.label, r.text);
        hasher.update(id_line.as_bytes());
    }
    f.flush()?;
    let identity_blake3 = hasher.finalize().to_hex().to_string();
    Ok((
        rows.len(),
        overlap_dups,
        invalid_ranges,
        identity_blake3,
        by_label,
    ))
}

fn main() -> Result<()> {
    let cli = Cli::parse();
    let _ = ort::init().commit();

    match cli.command {
        Command::BaselineCensus {
            model,
            schema,
            document,
            output_jsonl,
            receipt,
            chunk_words,
            overlap_words,
            threshold,
            threads,
            warmup,
            runs,
            precision,
        } => {
            let schema_cfg: Schema = serde_json::from_slice(&fs::read(&schema)?)?;
            let doc_bytes = fs::read(&document)?;
            let doc_sha = sha256_bytes(&doc_bytes);
            let doc_text = String::from_utf8(doc_bytes)?;
            let doc_name = document
                .file_name()
                .map(|s| s.to_string_lossy().into_owned())
                .unwrap_or_default();
            let windows = chapter_windows(&doc_text, chunk_words, overlap_words);

            let prec = match precision.as_str() {
                "fp32" => Precision::Fp32,
                "fp16" => Precision::Fp16,
                "fp16_iobinding" => Precision::Fp16IoBinding,
                other => anyhow::bail!("unknown precision {other}"),
            };

            let t_load = Instant::now();
            let cfg = BoundaryConfig::new(&model)
                .with_precision(prec)
                .with_intra_threads(threads);
            let mut engine = BoundaryEngine::new(cfg)?;
            let load_ms = t_load.elapsed().as_secs_f64() * 1000.0;

            let tasks = vec![SchemaTask::Entities(schema_cfg.labels.clone())];
            let params = BoundaryParams {
                threshold,
                ..BoundaryParams::default()
            };

            // Warmup runs (also triggers lazy bucket loads so timed runs measure warm inference)
            for _ in 0..warmup {
                for w in &windows {
                    let _ = engine.extract_with(w.text(&doc_text), &tasks, &params)?;
                }
            }

            let mut run_ms_list = Vec::with_capacity(runs);
            let mut final_per_window: Vec<Vec<ExtractedMention>> = Vec::new();
            for _ in 0..runs {
                let t0 = Instant::now();
                let mut cur = Vec::with_capacity(windows.len());
                for w in &windows {
                    let out = engine.extract_with(w.text(&doc_text), &tasks, &params)?;
                    let converted: Vec<ExtractedMention> = out
                        .mentions
                        .into_iter()
                        .map(|m| ExtractedMention {
                            text: m.text,
                            label: m.field,
                            score: m.score,
                            byte_start: m.char_start,
                            byte_end: m.char_end,
                            word_start: m.word_start,
                            word_end: m.word_end,
                            provenance: "baseline_gliner25_rs".to_owned(),
                        })
                        .collect();
                    cur.push(converted);
                }
                run_ms_list.push(t0.elapsed().as_secs_f64() * 1000.0);
                final_per_window = cur;
            }

            let (retained, overlap_dups, invalid_ranges, id_hash, by_label) =
                dedup_and_write_jsonl(
                    &doc_name,
                    &doc_sha,
                    &schema_cfg.schema_id,
                    &doc_text,
                    &windows,
                    &final_per_window,
                    &output_jsonl,
                )?;
            let mut sorted_ms = run_ms_list.clone();
            let med_ms = median(&mut sorted_ms);
            let device_env = std::env::var("GLINER2_DEVICE").unwrap_or_else(|_| "auto".into());
            let out = serde_json::json!({
                "arm": format!("A_baseline_{device_env}_{precision}"),
                "runner": "gliner25-rs::BoundaryEngine (unmodified)",
                "model_dir": model.display().to_string(),
                "precision": precision,
                "device_env": device_env,
                "threads": threads,
                "document": doc_name,
                "document_sha256": doc_sha,
                "windows": windows.len(),
                "chunk_words": chunk_words,
                "overlap_words": overlap_words,
                "threshold": threshold,
                "load_ms": load_ms,
                "runs_ms": run_ms_list,
                "median_ms": med_ms,
                "ms_per_window": med_ms / (windows.len().max(1) as f64),
                "retained_mentions": retained,
                "overlap_duplicates_removed": overlap_dups,
                "invalid_ranges": invalid_ranges,
                "identity_blake3": id_hash,
                "label_counts": by_label,
                "peak_working_set_bytes": peak_working_set_bytes(),
            });
            if let Some(p) = receipt.parent() {
                fs::create_dir_all(p)?;
            }
            fs::write(&receipt, serde_json::to_string_pretty(&out)?)?;
            println!(
                "Baseline ({device_env}/{precision}): load={load_ms:.1}ms, median={med_ms:.2}ms ({:.2}ms/win), mentions={retained}, blake3={}",
                med_ms / (windows.len().max(1) as f64),
                &id_hash[..16]
            );
        }

        Command::FastCensus {
            arm,
            model,
            schema,
            document,
            output_jsonl,
            receipt,
            device,
            device_id,
            precision,
            tf32,
            io_binding,
            cuda_graph,
            threads,
            batch_size,
            chunk_words,
            overlap_words,
            threshold,
            warmup,
            runs,
            profile_dir,
            registry,
            mode,
            min_novel_to_route,
        } => {
            let schema_cfg: Schema = serde_json::from_slice(&fs::read(&schema)?)?;
            let doc_bytes = fs::read(&document)?;
            let doc_sha = sha256_bytes(&doc_bytes);
            let doc_text = String::from_utf8(doc_bytes)?;
            let doc_name = document
                .file_name()
                .map(|s| s.to_string_lossy().into_owned())
                .unwrap_or_default();
            let windows = chapter_windows(&doc_text, chunk_words, overlap_words);
            let window_texts: Vec<&str> = windows.iter().map(|w| w.text(&doc_text)).collect();

            let matcher = match registry {
                Some(ref rpath) => {
                    Some(DeterministicRegistryMatcher::from_registry_file(rpath, 1)?)
                }
                None => None,
            };

            let cfg = FastConfig {
                model_dir: model.clone(),
                device: match device {
                    DeviceArg::Cpu => DeviceKind::Cpu,
                    DeviceArg::Cuda => DeviceKind::Cuda,
                },
                device_id,
                precision: match precision {
                    FastPrecisionArg::Fp32 => FastPrecision::Fp32,
                    FastPrecisionArg::Fp16Io => FastPrecision::Fp16Io,
                    FastPrecisionArg::Fp16EncFp32Head => FastPrecision::Fp16EncFp32Head,
                },
                tf32,
                io_binding,
                cuda_graph,
                intra_threads: threads,
                batch_size,
                threshold,
                use_abstention: true,
                profile_dir,
            };

            let t_load = Instant::now();
            let mut engine = FastBoundaryEngine::new(cfg)?;
            let tasks = vec![SchemaTask::Entities(schema_cfg.labels.clone())];
            engine.warmup_buckets(&window_texts, &tasks)?;
            let load_ms = t_load.elapsed().as_secs_f64() * 1000.0;

            let prov_tag = format!("neural_{arm}");

            let run_once = |engine: &mut FastBoundaryEngine| -> Result<(
                Vec<Vec<ExtractedMention>>,
                BatchStageTimings,
                usize,
                usize,
                f64,
            )> {
                let t0 = Instant::now();
                let mut rescued_total = 0usize;
                let mut neural_windows = windows.len();
                let (mut per_win, timings) = match mode {
                    PipelineModeArg::Full => {
                        engine.extract_windows(&window_texts, &tasks, &prov_tag)?
                    }
                    PipelineModeArg::Rescue => {
                        let (mut raw, t) =
                            engine.extract_windows(&window_texts, &tasks, &prov_tag)?;
                        if let Some(ref m) = matcher {
                            for (idx, txt) in window_texts.iter().enumerate() {
                                let (merged, rcnt) =
                                    m.rescue_mentions(txt, std::mem::take(&mut raw[idx]));
                                raw[idx] = merged;
                                rescued_total += rcnt;
                            }
                        }
                        (raw, t)
                    }
                    PipelineModeArg::Selective => {
                        let m = matcher
                            .as_ref()
                            .context("--registry is required for --mode selective")?;
                        let mut route_indices = Vec::new();
                        let mut route_texts = Vec::new();
                        let mut out = vec![Vec::new(); window_texts.len()];
                        for (idx, &txt) in window_texts.iter().enumerate() {
                            let screen = m.screen_window(txt, min_novel_to_route);
                            if screen.invoke_neural {
                                route_indices.push(idx);
                                route_texts.push(txt);
                            } else {
                                let exact = m.scan_exact(txt);
                                rescued_total += exact.len();
                                out[idx] = exact;
                            }
                        }
                        neural_windows = route_texts.len();
                        let (neural_out, t) =
                            engine.extract_windows(&route_texts, &tasks, &prov_tag)?;
                        for (pos, &orig_idx) in route_indices.iter().enumerate() {
                            let (merged, rcnt) =
                                m.rescue_mentions(window_texts[orig_idx], neural_out[pos].clone());
                            rescued_total += rcnt;
                            out[orig_idx] = merged;
                        }
                        (out, t)
                    }
                };
                let e2e_ms = t0.elapsed().as_secs_f64() * 1000.0;
                // Ensure consistent empty vec length
                per_win.resize_with(windows.len(), Vec::new);
                Ok((per_win, timings, neural_windows, rescued_total, e2e_ms))
            };

            for _ in 0..warmup {
                let _ = run_once(&mut engine)?;
            }

            let mut run_ms_list = Vec::with_capacity(runs);
            let mut last_timings = BatchStageTimings::default();
            let mut last_neural_wins = 0usize;
            let mut last_rescued = 0usize;
            let mut final_per_window = Vec::new();

            for _ in 0..runs {
                let (pw, t, nw, rc, e2e) = run_once(&mut engine)?;
                run_ms_list.push(e2e);
                last_timings = t;
                last_neural_wins = nw;
                last_rescued = rc;
                final_per_window = pw;
            }

            let placement: ProviderPlacementSummary = engine.collect_provider_placement()?;

            let (retained, overlap_dups, invalid_ranges, id_hash, by_label) =
                dedup_and_write_jsonl(
                    &doc_name,
                    &doc_sha,
                    &schema_cfg.schema_id,
                    &doc_text,
                    &windows,
                    &final_per_window,
                    &output_jsonl,
                )?;
            let mut sorted_ms = run_ms_list.clone();
            let med_ms = median(&mut sorted_ms);

            let out = serde_json::json!({
                "arm": arm,
                "runner": "gliner25-fast-runner::FastBoundaryEngine",
                "manifest": engine.manifest(),
                "config": engine.config(),
                "document": doc_name,
                "document_sha256": doc_sha,
                "windows_total": windows.len(),
                "windows_neural": last_neural_wins,
                "windows_skipped_by_routing": windows.len().saturating_sub(last_neural_wins),
                "registry_surfaces": matcher.as_ref().map(|m| m.surface_count()).unwrap_or(0),
                "deterministic_rescued_window_hits": last_rescued,
                "load_ms": load_ms,
                "runs_ms": run_ms_list,
                "median_ms": med_ms,
                "ms_per_window": med_ms / (windows.len().max(1) as f64),
                "last_stage_timings": last_timings,
                "provider_placement": placement,
                "retained_mentions": retained,
                "overlap_duplicates_removed": overlap_dups,
                "invalid_ranges": invalid_ranges,
                "identity_blake3": id_hash,
                "label_counts": by_label,
                "peak_working_set_bytes": peak_working_set_bytes(),
            });
            if let Some(p) = receipt.parent() {
                fs::create_dir_all(p)?;
            }
            fs::write(&receipt, serde_json::to_string_pretty(&out)?)?;
            println!(
                "Fast [{arm}]: load={load_ms:.1}ms, median={med_ms:.2}ms ({:.2}ms/win, neural={last_neural_wins}/{}), mentions={retained}, blake3={}",
                med_ms / (windows.len().max(1) as f64),
                windows.len(),
                &id_hash[..16]
            );
        }

        Command::GoldProbe {
            arm,
            model,
            passages,
            output_jsonl,
            receipt,
            device,
            precision,
            tf32,
            io_binding,
            batch_size,
            threshold,
            registry,
            mode,
            min_novel_to_route,
        } => {
            let raw = fs::read_to_string(&passages)?;
            let rows: Vec<PassageRow> = raw
                .lines()
                .filter(|l| !l.trim().is_empty())
                .map(|l| serde_json::from_str(l).context("parse passage row"))
                .collect::<Result<Vec<_>>>()?;
            let texts: Vec<&str> = rows.iter().map(|r| r.text.as_str()).collect();

            // Use the exact 5 gold-aligned bare labels matching gold.json's coarse types!
            let labels = vec![
                "character".to_owned(),
                "faction".to_owned(),
                "location".to_owned(),
                "item".to_owned(),
                "concept".to_owned(),
            ];
            let tasks = vec![SchemaTask::Entities(labels)];
            let matcher = match registry {
                Some(ref rpath) => {
                    Some(DeterministicRegistryMatcher::from_registry_file(rpath, 1)?)
                }
                None => None,
            };

            let cfg = FastConfig {
                model_dir: model.clone(),
                device: match device {
                    DeviceArg::Cpu => DeviceKind::Cpu,
                    DeviceArg::Cuda => DeviceKind::Cuda,
                },
                device_id: 0,
                precision: match precision {
                    FastPrecisionArg::Fp32 => FastPrecision::Fp32,
                    FastPrecisionArg::Fp16Io => FastPrecision::Fp16Io,
                    FastPrecisionArg::Fp16EncFp32Head => FastPrecision::Fp16EncFp32Head,
                },
                tf32,
                io_binding,
                cuda_graph: false,
                intra_threads: 8,
                batch_size,
                threshold,
                use_abstention: true,
                profile_dir: None,
            };
            let t_load = Instant::now();
            let mut engine = FastBoundaryEngine::new(cfg)?;
            engine.warmup_buckets(&texts, &tasks)?;
            let load_ms = t_load.elapsed().as_secs_f64() * 1000.0;

            // Warmup once
            let _ = engine.extract_windows(&texts[..1.min(texts.len())], &tasks, &arm)?;

            let t0 = Instant::now();
            let mut invoked_flags = vec![true; rows.len()];
            let mut rescued_counts = vec![0usize; rows.len()];
            let per_passage = match mode {
                PipelineModeArg::Full => engine.extract_windows(&texts, &tasks, &arm)?.0,
                PipelineModeArg::Rescue => {
                    let mut raw_out = engine.extract_windows(&texts, &tasks, &arm)?.0;
                    if let Some(ref m) = matcher {
                        for (i, &txt) in texts.iter().enumerate() {
                            let (merged, rcnt) =
                                m.rescue_mentions(txt, std::mem::take(&mut raw_out[i]));
                            raw_out[i] = merged;
                            rescued_counts[i] = rcnt;
                        }
                    }
                    raw_out
                }
                PipelineModeArg::Selective => {
                    let m = matcher
                        .as_ref()
                        .context("--registry required for selective")?;
                    let mut r_idx = Vec::new();
                    let mut r_txt = Vec::new();
                    let mut out = vec![Vec::new(); rows.len()];
                    for (i, &txt) in texts.iter().enumerate() {
                        let scr = m.screen_window(txt, min_novel_to_route);
                        if scr.invoke_neural {
                            r_idx.push(i);
                            r_txt.push(txt);
                        } else {
                            invoked_flags[i] = false;
                            let exact = m.scan_exact(txt);
                            rescued_counts[i] = exact.len();
                            out[i] = exact;
                        }
                    }
                    let neural_out = engine.extract_windows(&r_txt, &tasks, &arm)?.0;
                    for (pos, &orig_i) in r_idx.iter().enumerate() {
                        let (merged, rcnt) =
                            m.rescue_mentions(texts[orig_i], neural_out[pos].clone());
                        rescued_counts[orig_i] = rcnt;
                        out[orig_i] = merged;
                    }
                    out
                }
            };
            let elapsed_ms = t0.elapsed().as_secs_f64() * 1000.0;

            if let Some(p) = output_jsonl.parent() {
                fs::create_dir_all(p)?;
            }
            let mut f = BufWriter::new(File::create(&output_jsonl)?);
            let mut total_entities = 0usize;
            for (i, row) in rows.iter().enumerate() {
                let ents: Vec<ProbeEntity> = per_passage[i]
                    .iter()
                    .map(|m| ProbeEntity {
                        text: m.text.clone(),
                        label: map_to_gold_label(&m.label).to_owned(),
                        score: m.score,
                        start: m.byte_start,
                        end: m.byte_end,
                        provenance: m.provenance.clone(),
                    })
                    .collect();
                total_entities += ents.len();
                let pred = ProbePredictionRow {
                    arm: arm.clone(),
                    id: row.id.clone(),
                    entities: ents,
                    invoked_neural: invoked_flags[i],
                    rescued_count: rescued_counts[i],
                };
                writeln!(f, "{}", serde_json::to_string(&pred)?)?;
            }
            f.flush()?;

            let neural_cnt = invoked_flags.iter().filter(|&&b| b).count();
            let rec = serde_json::json!({
                "arm": arm,
                "passages": rows.len(),
                "passages_invoked_neural": neural_cnt,
                "total_entities_predicted": total_entities,
                "load_ms": load_ms,
                "elapsed_ms": elapsed_ms,
                "ms_per_passage": elapsed_ms / (rows.len().max(1) as f64),
                "peak_working_set_bytes": peak_working_set_bytes(),
            });
            if let Some(p) = receipt.parent() {
                fs::create_dir_all(p)?;
            }
            fs::write(&receipt, serde_json::to_string_pretty(&rec)?)?;
            println!(
                "GoldProbe [{arm}]: {neural_cnt}/{} neural, {total_entities} preds in {elapsed_ms:.2}ms ({:.2}ms/passage)",
                rows.len(),
                elapsed_ms / (rows.len().max(1) as f64)
            );
        }

        Command::ParityCheck {
            reference,
            candidate,
            output,
        } => {
            let load_rows = |p: &Path| -> Result<Vec<MentionRow>> {
                fs::read_to_string(p)?
                    .lines()
                    .filter(|l| !l.trim().is_empty())
                    .map(|l| serde_json::from_str(l).context("parse mention row"))
                    .collect()
            };
            let ref_rows = load_rows(&reference)?;
            let cand_rows = load_rows(&candidate)?;

            let mut ref_map: HashMap<(usize, usize, String), &MentionRow> = HashMap::new();
            for r in &ref_rows {
                ref_map.insert((r.start, r.end, r.label.clone()), r);
            }
            let mut cand_map: HashMap<(usize, usize, String), &MentionRow> = HashMap::new();
            for c in &cand_rows {
                cand_map.insert((c.start, c.end, c.label.clone()), c);
            }

            let mut exact_matches = 0usize;
            let mut max_score_delta = 0.0_f32;
            let mut only_in_ref = 0usize;
            let mut only_in_cand = 0usize;
            let mut same_span_label_diff = 0usize;

            let ref_spans: HashMap<(usize, usize), Vec<&str>> = {
                let mut m: HashMap<(usize, usize), Vec<&str>> = HashMap::new();
                for r in &ref_rows {
                    m.entry((r.start, r.end)).or_default().push(&r.label);
                }
                m
            };
            let cand_spans: HashMap<(usize, usize), Vec<&str>> = {
                let mut m: HashMap<(usize, usize), Vec<&str>> = HashMap::new();
                for c in &cand_rows {
                    m.entry((c.start, c.end)).or_default().push(&c.label);
                }
                m
            };

            for (k, r) in &ref_map {
                if let Some(c) = cand_map.get(k) {
                    exact_matches += 1;
                    let d = (r.score - c.score).abs();
                    if d > max_score_delta {
                        max_score_delta = d;
                    }
                } else {
                    only_in_ref += 1;
                    if cand_spans.contains_key(&(k.0, k.1)) {
                        same_span_label_diff += 1;
                    }
                }
            }
            for k in cand_map.keys() {
                if !ref_map.contains_key(k) {
                    only_in_cand += 1;
                }
            }

            let span_exact = ref_spans
                .keys()
                .filter(|k| cand_spans.contains_key(*k))
                .count();
            let jaccard = (exact_matches as f64)
                / ((exact_matches + only_in_ref + only_in_cand).max(1) as f64);

            let report = serde_json::json!({
                "reference": reference.display().to_string(),
                "candidate": candidate.display().to_string(),
                "reference_count": ref_rows.len(),
                "candidate_count": cand_rows.len(),
                "exact_identity_matches": exact_matches,
                "only_in_reference": only_in_ref,
                "only_in_candidate": only_in_cand,
                "same_span_label_disagreements": same_span_label_diff,
                "exact_span_matches": span_exact,
                "identity_jaccard": jaccard,
                "exact_parity": only_in_ref == 0 && only_in_cand == 0,
                "max_matched_score_delta": max_score_delta,
            });
            if let Some(p) = output.parent() {
                fs::create_dir_all(p)?;
            }
            fs::write(&output, serde_json::to_string_pretty(&report)?)?;
            println!(
                "Parity: ref={} cand={} exact={exact_matches} only_ref={only_in_ref} only_cand={only_in_cand} jaccard={jaccard:.5} max_delta={max_score_delta:.6}",
                ref_rows.len(),
                cand_rows.len()
            );
        }
    }

    Ok(())
}

fn map_to_gold_label(label: &str) -> &str {
    match label {
        "person" => "character",
        "organization" | "group" => "faction",
        "location" => "location",
        "item" => "item",
        "concept" | "event" | "creature" => "concept",
        other => other,
    }
}
