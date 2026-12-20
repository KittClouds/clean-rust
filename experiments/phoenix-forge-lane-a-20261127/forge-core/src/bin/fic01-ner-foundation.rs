//! FIC-01 · Incremental NER foundation qualification (Complete Enoch only).
//!
//! Claims under test:
//! 1. Content-addressed keys reproduce frozen B08 exactly on the pristine source.
//! 2. Each edit scenario's incremental output equals an independent clean
//!    full rebuild (bit-exact), and recomputes exactly the regions whose
//!    content is new (no unnecessary recomputation).
//! 3. Identical content is computed once (within a pass and across revisions),
//!    while every instance keeps its own occurrence identity and coordinates.
//! 4. Numerical-execution dependence: thread count / worker count effects on
//!    region output are measured, not assumed.
//! 5. Every dependency component changes the compute key.
//!
//! Synthetic revisions are built in-process from the pinned source only.
//! Receipt is metadata only: counts, hashes, timings, boundaries.

use anyhow::{bail, ensure, Context, Result as AnyResult};
use forge_core::{
    assemble::{b08_fingerprint, full_fingerprint},
    cache::ContentCache,
    keys::{ner_dependency, NerConfig, NerDependency},
    ner::{clean, incremental, plan_misses, PassStats},
    pins::{self, RuntimePins},
    pool::{ExtractConfig, ModelPool, NerJob, Order},
    revision::{build_revision, Revision},
    structure::RegionKind,
    util::{elapsed_micros, hex, peak_working_set_bytes, sha256_hex, write_receipt_new},
};
use phoenix_gliner25::features::RawMention;
use serde_json::{json, Value};
use std::{path::PathBuf, sync::Arc, time::Instant};

#[path = "../../../src/enoch_structure.rs"]
#[allow(dead_code)]
mod enoch_structure;

type Result<T> = AnyResult<T>;
fn invalid(message: impl Into<String>) -> anyhow::Error {
    anyhow::anyhow!(message.into())
}

const SCHEMA: &str = "phoenix_forge_fic01_ner_foundation_v01";
const WORKERS: usize = 2;
const THREADS: usize = 4;

fn main() -> Result<()> {
    let args = std::env::args_os().skip(1).map(PathBuf::from).collect::<Vec<_>>();
    if args.len() != 5 {
        bail!("usage: fic01-ner-foundation SOURCE MODEL_ROOT ORT_DLL B08_RECEIPT OUTPUT");
    }
    ensure!(!args[4].exists(), "refusing to overwrite an existing receipt");
    match run(&args) {
        Ok(receipt) => {
            write_receipt_new(&args[4], &receipt)?;
            println!("{}", receipt["status"]);
            Ok(())
        }
        Err(error) => {
            let detail = format!("{error:#}");
            let _ = write_receipt_new(
                &args[4],
                &json!({"schema":SCHEMA,"status":"FAIL","failure_detail":detail,
                    "retention":{"source_text_persisted":false,"mentions_persisted":false,"payloads_persisted":false}}),
            );
            Err(error)
        }
    }
}

fn run(args: &[PathBuf]) -> Result<Value> {
    let total = Instant::now();
    let runtime = pins::verify_runtime(&args[1], &args[2], &args[3])?;
    let source = pins::read_pinned_source(&args[0])?;
    let config = NerConfig::reference(THREADS);
    let labels: Arc<[String]> = Arc::from(config.labels.clone());
    let dependency = ner_dependency(&runtime, &config);
    let pristine = revision(&source, &dependency)?;
    check_reference_segmentation(&source, &pristine)?;

    let mut pool = ModelPool::start(WORKERS, THREADS, args[1].clone(), extract(&labels))?;
    let mut generation = 1u64;

    // ---- G0: cold build through the content-addressed path == frozen B08.
    let mut baseline_cache = ContentCache::default();
    let (cold, cold_stats) = incremental(&mut pool, &mut baseline_cache, &pristine, &labels, generation)?;
    let (b08, counts, validity) = b08_fingerprint(&pristine, &cold, &labels);
    ensure!(b08 == pins::B08_NER_FINGERPRINT, "cold content-addressed build does not match frozen B08");
    ensure!(
        validity.invalid_source_spans == 0 && validity.outside_regions == 0
            && validity.invalid_labels == 0 && validity.non_finite_scores == 0,
        "cold build returned invalid spans, labels or scores"
    );
    let pristine_full = full_fingerprint(&cold);

    // ---- Scenarios: each starts from a clone of the warmed baseline cache.
    let chapters: Vec<usize> = pristine
        .regions
        .iter()
        .enumerate()
        .filter(|(_, r)| r.kind == RegionKind::ChapterBody)
        .map(|(i, _)| i)
        .collect();
    ensure!(chapters.len() == 25, "pristine chapter count changed");
    let nl = if source.contains("\r\n") { "\r\n" } else { "\n" };
    let merge_at = (16..chapters.len())
        .find(|&c| pristine.regions[chapters[c] - 1].end == pristine.regions[chapters[c]].heading_start.unwrap())
        .context("no chapter with a contiguous predecessor chapter for merge")?;

    let edits = Edits { s: &source, rev: &pristine, ch: &chapters, nl };
    let scenarios: Vec<(&str, String, usize, &str)> = vec![
        ("unchanged_refresh", source.clone(), 0, "no content changes"),
        ("character_substitution", edits.substitute_char(12)?, 1, "one letter inside one chapter"),
        ("line_insertion", edits.insert_line(6)?, 1, "one line inserted inside one chapter; downstream offsets shift"),
        ("chapter_insertion_new_content", edits.insert_new_chapter(10)?, 1, "new chapter with previously unseen content"),
        ("chapter_insertion_duplicate", edits.insert_duplicate_chapter(5, 20), 0, "repeated identical chapter content in a second location"),
        ("chapter_deletion", edits.delete_chapter(9), 0, "one chapter removed"),
        ("chapter_move", edits.move_chapter(4, 18), 0, "one chapter moved later"),
        ("chapter_split", edits.split_chapter(14)?, 2, "heading inserted mid-chapter; two new regions"),
        ("chapter_merge", edits.merge_into_previous(merge_at), 1, "heading removed; two chapters become one region"),
    ];

    let mut results = Vec::new();
    let mut duplicate_clean: Option<(String, Revision)> = None;
    for (name, text, expected_misses, description) in scenarios {
        generation += 1;
        let rev = revision(&text, &dependency)?;
        let mut cache = baseline_cache.clone();
        let planned = plan_misses(&cache, &rev).len();
        let (inc, stats) = incremental(&mut pool, &mut cache, &rev, &labels, generation)?;
        let (cln, clean_micros) = clean(&mut pool, &rev)?;
        let row = compare(name, description, &rev, &inc, &cln, &stats, clean_micros, planned, expected_misses, &labels)?;
        if name == "unchanged_refresh" {
            ensure!(row["incremental_full_fingerprint"] == pristine_full.as_str(), "unchanged refresh changed output");
        }
        if name == "chapter_insertion_duplicate" {
            duplicate_clean = Some((full_fingerprint(&cln), rev));
        }
        results.push(row);
    }

    // ---- Duplicate content on an empty cache: computed once, served twice.
    generation += 1;
    let (dup_clean_fp, dup_rev) = duplicate_clean.context("duplicate scenario missing")?;
    let mut empty = ContentCache::default();
    let (dup_inc, dup_stats) = incremental(&mut pool, &mut empty, &dup_rev, &labels, generation)?;
    let dup_exact = full_fingerprint(&dup_inc) == dup_clean_fp;
    ensure!(dup_exact, "cold duplicate-content build differs from its clean rebuild");
    ensure!(
        dup_stats.instances == dup_stats.unique_compute_keys + 1 && dup_stats.instances_deduplicated_in_pass == 1,
        "duplicate content was not computed exactly once"
    );
    let duplicate_instances = dup_rev
        .regions
        .iter()
        .filter(|r| r.occurrence.rank > 0)
        .map(|r| json!({"ordinal":r.ordinal,"occurrence_rank":r.occurrence.rank,"start":r.start}))
        .collect::<Vec<_>>();
    drop(empty);

    // ---- Dependency invalidation (key derivation; no execution needed).
    let invalidation = dependency_invalidation(&runtime, &source, &baseline_cache)?;

    // ---- Numerical-execution dependence on region output.
    drop(pool);
    let numerics = numerical_dependence(args, &labels, &pristine, &mut baseline_cache, generation)?;

    let status = if results.iter().all(|r| r["pass"] == true) && dup_exact {
        "PASS_FIC01_INCREMENTAL_NER_FOUNDATION"
    } else {
        "FAIL_FIC01"
    };
    let cache_payload_bytes = baseline_cache.payload_bytes();
    let cache_entries = baseline_cache.len();
    baseline_cache.clear();
    Ok(json!({
        "schema": SCHEMA,
        "benchmark_id": "PHOENIX_FORGE_FIC01_NER_FOUNDATION",
        "status": status,
        "claim_scope": "Complete Enoch only; CPU reference path; content-addressed region NER cache with instance identity separated from computation identity; exact equivalence to independent clean rebuilds across edit scenarios; no semantic-quality claim",
        "source": {"basename": pins::SOURCE_BASENAME, "bytes": pins::SOURCE_BYTES, "sha256": pins::SOURCE_SHA256, "text_persisted": false},
        "runtime": runtime_json(&runtime),
        "dependency_contract": dependency.contract,
        "dependency_digest_blake3": hex(&dependency.digest),
        "pool": {"workers": WORKERS, "threads_per_worker": THREADS},
        "segmentation_check": {"regions": pristine.regions.len(), "chapters": 25, "equals_frozen_reference_parser": true},
        "cold_build": {"b08_fingerprint": b08, "exact_frozen_b08": true, "full_output_fingerprint": pristine_full,
            "mentions": cold.len(), "by_label": counts, "validity": validity, "stats": cold_stats},
        "scenarios": results,
        "duplicate_content_cold": {"instances": dup_stats.instances, "unique_compute_keys": dup_stats.unique_compute_keys,
            "unique_computed": dup_stats.unique_computed, "instances_deduplicated_in_pass": dup_stats.instances_deduplicated_in_pass,
            "duplicate_instances": duplicate_instances, "exact_to_clean_rebuild": dup_exact, "stats": dup_stats},
        "dependency_invalidation": invalidation,
        "numerical_execution_dependence": numerics,
        "cache": {"entries_after_runs": cache_entries, "payload_bytes": cache_payload_bytes, "keyed_by": "compute key only (content + dependency digest)", "position_free": true},
        "peak_working_set_bytes": peak_working_set_bytes(),
        "end_to_end_micros": elapsed_micros(total),
        "authority_boundary": {"ner_mentions": "unresolved candidate evidence", "production_bridge_modified": false, "published_ids_changed": false, "graph_written": false},
        "retention": {"source_text_persisted": false, "synthetic_revisions_persisted": false, "mentions_persisted": false,
            "payloads_persisted": false, "receipt_contains_only_metadata_counts_hashes_timings": true},
        "build": {"executable_sha256": forge_core::util::hash_file(&std::env::current_exe()?)?,
            "runner_source_sha256": forge_core::util::hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src/bin/fic01-ner-foundation.rs"))?,
            "cargo_lock_sha256": forge_core::util::hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("Cargo.lock")).ok()},
    }))
}

fn extract(labels: &Arc<[String]>) -> ExtractConfig {
    ExtractConfig {
        labels: Arc::clone(labels),
        chunk_words: pins::CHUNK_WORDS,
        overlap_words: pins::OVERLAP_WORDS,
        threshold: pins::THRESHOLD,
    }
}

fn revision(text: &str, dependency: &NerDependency) -> Result<Revision> {
    build_revision(Arc::from(text), dependency, pins::CHUNK_WORDS, pins::OVERLAP_WORDS)
}

fn runtime_json(r: &RuntimePins) -> Value {
    serde_json::to_value(r).unwrap_or(Value::Null)
}

fn check_reference_segmentation(source: &str, rev: &Revision) -> Result<()> {
    let s = enoch_structure::parse_reference(source)?;
    ensure!(s == enoch_structure::parse_memchr(source)?, "reference parsers disagree");
    enoch_structure::validate_structure(source, &s)?;
    let mut reference = Vec::new();
    if s.preamble_bytes > 0 {
        reference.push((0usize, s.preamble_bytes, 0u8));
    }
    for c in &s.chapters {
        reference.push((c.body_start, c.end, 3u8));
    }
    let ours = rev.regions.iter().map(|r| (r.start, r.end, r.kind as u8)).collect::<Vec<_>>();
    ensure!(reference.len() == 26 && ours == reference, "edit-tolerant segmentation differs from frozen reference");
    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn compare(
    name: &str,
    description: &str,
    rev: &Revision,
    inc: &[RawMention],
    cln: &[RawMention],
    stats: &PassStats,
    clean_micros: u64,
    planned: usize,
    expected: usize,
    labels: &[String],
) -> Result<Value> {
    let inc_fp = full_fingerprint(inc);
    let cln_fp = full_fingerprint(cln);
    let (b08_inc, _, v_inc) = b08_fingerprint(rev, inc, labels);
    let (b08_cln, _, _) = b08_fingerprint(rev, cln, labels);
    let exact = inc_fp == cln_fp && b08_inc == b08_cln && inc.len() == cln.len();
    let valid = v_inc.invalid_source_spans == 0 && v_inc.outside_regions == 0 && v_inc.invalid_labels == 0 && v_inc.non_finite_scores == 0;
    let recompute_ok = stats.unique_computed == expected && planned == expected;
    Ok(json!({
        "scenario": name,
        "description": description,
        "revision_sha256": hex(&rev.source_sha256),
        "regions": rev.regions.len(),
        "empty_chapter_bodies": rev.segmentation.empty_chapter_bodies,
        "expected_new_computations": expected,
        "planned_misses": planned,
        "unique_computed": stats.unique_computed,
        "unnecessary_recomputations": stats.unique_computed.saturating_sub(expected),
        "windows_total": stats.windows_total,
        "windows_executed": stats.windows_executed,
        "windows_avoided": stats.windows_avoided,
        "instance_cache_hits": stats.instance_cache_hits,
        "incremental_micros": stats.elapsed_micros,
        "incremental_model_micros": stats.model_micros,
        "incremental_assemble_micros": stats.assemble_micros,
        "clean_rebuild_micros": clean_micros,
        "clean_rebuild_order": "smallest-first, no cache, no deduplication",
        "incremental_mentions": inc.len(),
        "clean_mentions": cln.len(),
        "incremental_full_fingerprint": inc_fp,
        "clean_full_fingerprint": cln_fp,
        "exact_to_clean_rebuild": exact,
        "valid_spans_labels_scores": valid,
        "recompute_exactly_expected": recompute_ok,
        "pass": exact && valid && recompute_ok,
    }))
}

fn dependency_invalidation(runtime: &RuntimePins, source: &str, cache: &ContentCache) -> Result<Value> {
    let mut rows = Vec::new();
    let mut variant = |name: &str, r: RuntimePins, c: NerConfig| -> Result<()> {
        let dep = ner_dependency(&r, &c);
        let rev = revision(source, &dep)?;
        let misses = plan_misses(cache, &rev).len();
        rows.push(json!({"changed": name, "regions": rev.regions.len(), "planned_misses": misses, "full_invalidation": misses == rev.regions.len()}));
        Ok(())
    };
    let mut c = NerConfig::reference(THREADS);
    c.threshold = 0.51;
    variant("threshold 0.50 -> 0.51", runtime.clone(), c)?;
    let mut c = NerConfig::reference(THREADS);
    c.labels.retain(|l| l != "event");
    variant("label set (drop event)", runtime.clone(), c)?;
    let mut c = NerConfig::reference(THREADS);
    c.chunk_words = 256;
    variant("window size 384 -> 256", runtime.clone(), c)?;
    variant("intra-op threads 4 -> 8", runtime.clone(), NerConfig::reference(8))?;
    let mut r = runtime.clone();
    r.model_manifest_sha256 = sha256_hex(b"hypothetical-other-model");
    variant("model manifest", r, NerConfig::reference(THREADS))?;
    let mut r = runtime.clone();
    r.onnxruntime_sha256 = sha256_hex(b"hypothetical-other-runtime");
    variant("onnxruntime binary", r, NerConfig::reference(THREADS))?;
    let mut r = runtime.clone();
    r.extractor_source_sha256 = sha256_hex(b"hypothetical-extractor-edit");
    variant("extractor source", r, NerConfig::reference(THREADS))?;
    let all = rows.iter().all(|r| r["full_invalidation"] == true);
    Ok(json!({"method": "derive keys for the pristine revision under each changed dependency and probe the warmed cache", "variants": rows, "all_fully_invalidated": all}))
}

fn numerical_dependence(
    args: &[PathBuf],
    labels: &Arc<[String]>,
    pristine: &Revision,
    baseline: &mut ContentCache,
    generation: u64,
) -> Result<Value> {
    // Three smallest chapter regions keep this probe short.
    let mut probe: Vec<_> = pristine.regions.iter().filter(|r| r.kind == RegionKind::ChapterBody).collect();
    probe.sort_by_key(|r| (r.words, r.ordinal));
    probe.truncate(3);
    let jobs = probe
        .iter()
        .map(|r| NerJob { body: Arc::from(&pristine.source[r.start..r.end]), estimated_words: r.words, tie_break: r.ordinal })
        .collect::<Vec<_>>();
    let reference = probe
        .iter()
        .map(|r| baseline.get(&r.compute_key, generation).context("baseline payload missing"))
        .collect::<Result<Vec<_>>>()?;
    let mut rows = Vec::new();
    for (workers, threads) in [(1usize, 4usize), (1, 2), (1, 8)] {
        let started = Instant::now();
        let mut pool = ModelPool::start(workers, threads, args[1].clone(), extract(labels))?;
        let (outputs, _) = pool.run(&jobs, Order::LargestFirst)?;
        drop(pool);
        let mut identical = 0usize;
        let mut differing = Vec::new();
        for ((region, out), base) in probe.iter().zip(&outputs).zip(&reference) {
            let same = out.len() == base.mentions.len()
                && out.iter().zip(base.mentions.iter()).all(|(m, b)| {
                    m.char_start == b.char_start as usize && m.char_end == b.char_end as usize
                        && m.word_start == b.word_start as usize && m.word_end == b.word_end as usize
                        && m.query_id == b.query_id as usize
                        && m.score.to_bits() == b.score.to_bits() && m.logit.to_bits() == b.logit.to_bits()
                        && labels[b.label_index as usize] == m.field
                });
            if same {
                identical += 1;
            } else {
                differing.push(json!({"ordinal": region.ordinal, "mentions": out.len(), "baseline_mentions": base.mentions.len()}));
            }
        }
        rows.push(json!({"workers": workers, "threads_per_worker": threads, "regions": probe.len(),
            "bit_identical_to_2x4_baseline": identical, "differing": differing, "elapsed_micros": elapsed_micros(started)}));
    }
    Ok(json!({
        "probe_regions": probe.iter().map(|r| json!({"ordinal": r.ordinal, "words": r.words, "windows": r.windows})).collect::<Vec<_>>(),
        "runs": rows,
        "window_batch_shape": "fixed at 1 by the CPU reference extractor (one encoder trace per window); batch-shape dependence on this path is excluded by construction and pinned in the dependency contract (window_batch=1). CUDA batching remains a separate unqualified candidate.",
        "key_policy": "intra-op thread count stays in the compute key regardless of this probe's outcome",
    }))
}

/// Synthetic revision builders (operate on the pinned source only).
struct Edits<'a> {
    s: &'a str,
    rev: &'a Revision,
    ch: &'a [usize],
    nl: &'a str,
}

impl Edits<'_> {
    fn region(&self, chapter: usize) -> (usize, usize, usize) {
        let r = &self.rev.regions[self.ch[chapter]];
        (r.heading_start.expect("chapter heading"), r.start, r.end)
    }

    /// Byte offsets where a line starts strictly inside the body.
    fn line_starts(&self, chapter: usize) -> Vec<usize> {
        let (_, start, end) = self.region(chapter);
        self.s[start..end]
            .match_indices('\n')
            .map(|(i, _)| start + i + 1)
            .filter(|&p| p < end)
            .collect()
    }

    fn middle_line_start(&self, chapter: usize) -> Result<usize> {
        let starts = self.line_starts(chapter);
        ensure!(!starts.is_empty(), "chapter has a single line");
        Ok(starts[starts.len() / 2])
    }

    fn substitute_char(&self, chapter: usize) -> Result<String> {
        let (_, start, end) = self.region(chapter);
        let bytes = self.s.as_bytes();
        let mid = start + (end - start) / 2;
        let at = (mid..end - 1)
            .find(|&i| bytes[i] == b'e' && bytes[i - 1].is_ascii_alphabetic() && bytes[i + 1].is_ascii_alphabetic())
            .context("no substitutable letter")?;
        let mut out = String::with_capacity(self.s.len());
        out.push_str(&self.s[..at]);
        out.push('a');
        out.push_str(&self.s[at + 1..]);
        Ok(out)
    }

    fn insert_line(&self, chapter: usize) -> Result<String> {
        let (_, start, _) = self.region(chapter);
        let at = self.middle_line_start(chapter)?;
        let first_line_end = self.s[start..].find('\n').context("no line end")? + start + 1;
        let mut out = String::with_capacity(self.s.len() + (first_line_end - start));
        out.push_str(&self.s[..at]);
        out.push_str(&self.s[start..first_line_end]);
        out.push_str(&self.s[at..]);
        Ok(out)
    }

    fn insert_new_chapter(&self, before: usize) -> Result<String> {
        let (_, s3, e3) = self.region(3);
        let (_, s7, _) = self.region(7);
        let half3 = self.middle_line_start(3)?;
        let half7 = self.middle_line_start(7)?;
        let (h, _, _) = self.region(before);
        let mut out = String::with_capacity(self.s.len() + (e3 - half3) + (half7 - s7) + 16);
        out.push_str(&self.s[..h]);
        out.push_str("Chapter 1");
        out.push_str(self.nl);
        out.push_str(&self.s[half3..e3]);
        out.push_str(&self.s[s7..half7]);
        out.push_str(&self.s[h..]);
        let _ = s3;
        Ok(out)
    }

    fn block(&self, chapter: usize) -> (usize, usize) {
        let (h, _, e) = self.region(chapter);
        (h, e)
    }

    fn insert_duplicate_chapter(&self, chapter: usize, before: usize) -> String {
        let (bh, be) = self.block(chapter);
        let (h, _, _) = self.region(before);
        let mut out = String::with_capacity(self.s.len() + (be - bh));
        out.push_str(&self.s[..h]);
        out.push_str(&self.s[bh..be]);
        out.push_str(&self.s[h..]);
        out
    }

    fn delete_chapter(&self, chapter: usize) -> String {
        let (bh, be) = self.block(chapter);
        format!("{}{}", &self.s[..bh], &self.s[be..])
    }

    fn move_chapter(&self, chapter: usize, after: usize) -> String {
        let (bh, be) = self.block(chapter);
        let (_, ae) = self.block(after);
        assert!(ae > be);
        format!("{}{}{}{}", &self.s[..bh], &self.s[be..ae], &self.s[bh..be], &self.s[ae..])
    }

    fn split_chapter(&self, chapter: usize) -> Result<String> {
        let at = self.middle_line_start(chapter)?;
        Ok(format!("{}Chapter 99{}{}", &self.s[..at], self.nl, &self.s[at..]))
    }

    fn merge_into_previous(&self, chapter: usize) -> String {
        let (h, body, _) = self.region(chapter);
        format!("{}{}", &self.s[..h], &self.s[body..])
    }
}
