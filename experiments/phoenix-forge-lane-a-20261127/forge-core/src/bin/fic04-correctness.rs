//! FIC-04 · Correctness qualification of the integrated reactive path.
//!
//! For every declared scenario, the incremental path (content-addressed NER
//! from a warmed session cache + full downstream compilation) is compared
//! with an independent clean full rebuild (no cache, different schedule)
//! for exact NER, ALEX, substrate, binding, meaning-frame and graph equality.
//! It also measures *where* each edit's effects land: elements outside the
//! edited byte window that change are counted per stage, separating
//! legitimate nonlocal propagation from local work.
//!
//! Adds to FIC-01/02: cross-region reference, executed dependency changes
//! (threshold, dictionary), and interrupted execution with recovery.
//! Receipt is metadata only.

use anyhow::{bail, ensure, Context, Result};
use forge_core::{
    assemble::{b08_fingerprint, full_fingerprint},
    cache::ContentCache,
    downstream::{self, Dictionary, DownstreamOutput},
    edits::Edits,
    keys::{ner_dependency, NerConfig, NerDependency},
    ner::{clean, incremental, incremental_interruptible, plan_misses},
    pins::{self, RuntimePins},
    pool::{ExtractConfig, ModelPool},
    revision::{build_revision, Revision},
    structure::RegionKind,
    util::{elapsed_micros, hex, peak_working_set_bytes, write_receipt_new},
};
use phoenix_gliner25::features::RawMention;
use phoenix_types::EntityKind;
use serde_json::{json, Value};
use std::{collections::BTreeSet, path::PathBuf, sync::Arc, time::Instant};

const SCHEMA: &str = "phoenix_forge_fic04_correctness_v01";
const WORKERS: usize = 2;
const THREADS: usize = 4;

fn main() -> Result<()> {
    let args = std::env::args_os().skip(1).map(PathBuf::from).collect::<Vec<_>>();
    if args.len() != 5 {
        bail!("usage: fic04-correctness SOURCE MODEL_ROOT ORT_DLL B08_RECEIPT OUTPUT");
    }
    ensure!(!args[4].exists(), "refusing to overwrite an existing receipt");
    match run(&args) {
        Ok(receipt) => {
            write_receipt_new(&args[4], &receipt)?;
            println!("{}", receipt["status"]);
            Ok(())
        }
        Err(error) => {
            let _ = write_receipt_new(&args[4], &json!({"schema":SCHEMA,"status":"FAIL","failure_detail":format!("{error:#}"),
                "retention":{"source_text_persisted":false,"mentions_persisted":false}}));
            Err(error)
        }
    }
}

fn extract(labels: &Arc<[String]>, threshold: f32) -> ExtractConfig {
    ExtractConfig { labels: Arc::clone(labels), chunk_words: pins::CHUNK_WORDS, overlap_words: pins::OVERLAP_WORDS, threshold }
}

fn revision(text: &str, dependency: &NerDependency) -> Result<Revision> {
    build_revision(Arc::from(text), dependency, pins::CHUNK_WORDS, pins::OVERLAP_WORDS)
}

fn run(args: &[PathBuf]) -> Result<Value> {
    let total = Instant::now();
    let runtime = pins::verify_runtime(&args[1], &args[2], &args[3])?;
    let source = pins::read_pinned_source(&args[0])?;
    let config = NerConfig::reference(THREADS);
    let labels: Arc<[String]> = Arc::from(config.labels.clone());
    let dependency = ner_dependency(&runtime, &config);
    let mut pool = ModelPool::start(WORKERS, THREADS, args[1].clone(), extract(&labels, pins::THRESHOLD))?;
    let mut generation = 1u64;

    // ---- Interrupted execution and recovery (cold, empty cache).
    let pristine = revision(&source, &dependency)?;
    let mut cache = ContentCache::default();
    let interrupted = incremental_interruptible(&mut pool, &mut cache, &pristine, &labels, generation, Some(5));
    let interruption_error = match interrupted {
        Ok(_) => bail!("injected interruption did not interrupt"),
        Err(e) => format!("{e:#}"),
    };
    let committed_before_recovery = cache.len();
    generation += 1;
    let (recovered, recovery_stats) = incremental(&mut pool, &mut cache, &pristine, &labels, generation)?;
    let (b08, _, _) = b08_fingerprint(&pristine, &recovered, &labels);
    ensure!(b08 == pins::B08_NER_FINGERPRINT, "recovered build does not match frozen B08");
    let recovery = json!({
        "interrupted_after_completed_jobs": 5,
        "interruption": interruption_error.split(" (").next().unwrap_or_default(),
        "published_output_from_interrupted_pass": false,
        "computations_committed_before_interruption": committed_before_recovery,
        "recovery_unique_computed": recovery_stats.unique_computed,
        "recovery_cache_hits": recovery_stats.unique_cache_hits,
        "stale_completions_discarded": recovery_stats.schedule.stale_completions_discarded,
        "recovery_exact_frozen_b08": true,
        "no_recomputation_of_committed_work": recovery_stats.unique_cache_hits == committed_before_recovery
            && recovery_stats.unique_computed + committed_before_recovery == pristine.regions.len(),
        "process_crash_note": "cache is transient by policy; after a process crash recovery is a clean rebuild, which FIC-01/04 qualify as exact",
    });
    let baseline_cache = cache;
    let pristine_mentions = recovered;
    let bounds: Vec<(usize, usize)> = pristine.regions.iter().map(|r| (r.start, r.end)).collect();
    let dictionary = Dictionary::induce(&pristine_mentions, &bounds)?;
    let pristine_downstream = downstream::compile(&pristine.source, &pristine_mentions, &dictionary)?;

    // ---- Scenarios.
    let e = Edits::new(&pristine);
    let cross_line = cross_region_line(&pristine, &pristine_mentions, 20)?;
    let insert_at = {
        let r = &pristine.regions[e.ordinal(2)];
        let body = &source[r.start..r.end];
        let starts: Vec<usize> = body.match_indices('\n').map(|(i, _)| r.start + i + 1).filter(|&p| p < r.end).collect();
        starts[starts.len() / 2]
    };
    let cross_text = format!("{}{}{}", &source[..insert_at], &source[cross_line.0..cross_line.1], &source[insert_at..]);
    let merge_at = e.mergeable_from(16).context("no mergeable chapter")?;
    let scenarios: Vec<(&str, String, usize, &str)> = vec![
        ("unchanged_refresh", source.clone(), 0, "no change"),
        ("character_edit", e.substitute_char(12)?, 1, "one letter inside chapter 12"),
        ("paragraph_edit", e.insert_line(6)?, 1, "one line inserted inside chapter 6"),
        ("chapter_insertion", e.insert_new_chapter(10, 3, 7)?, 1, "new chapter inserted before chapter 10"),
        ("chapter_deletion", e.delete_chapter(9), 0, "chapter 9 removed"),
        ("chapter_move", e.move_chapter(4, 18), 0, "chapter 4 moved after chapter 18"),
        ("duplicate_content", e.insert_duplicate_chapter(5, 20), 0, "chapter 5 repeated before chapter 20"),
        ("region_split", e.split_chapter(14)?, 2, "chapter 14 split by a heading"),
        ("region_merge", e.merge_into_previous(merge_at)?, 1, "a chapter heading removed; two regions merge"),
        ("cross_region_reference", cross_text, 1, "a mention-bearing line from chapter 20 inserted into chapter 2"),
    ];
    let mut rows = Vec::new();
    for (name, text, expected, description) in scenarios {
        generation += 1;
        let rev = revision(&text, &dependency)?;
        let mut cache = baseline_cache.clone();
        rows.push(qualify(name, description, &source, &pristine_mentions, &pristine_downstream, &rev, &mut pool, &mut cache,
            &labels, &dictionary, &dictionary, expected, generation)?);
    }

    // ---- Executed dependency change: dictionary revision (text unchanged).
    generation += 1;
    let dict2 = Dictionary::new(dictionary.entries.iter().filter(|x| x.kind != Some(EntityKind::Event)).cloned().collect())?;
    {
        let mut cache = baseline_cache.clone();
        rows.push(qualify("dictionary_change", "ALEX dictionary drops event entries", &source, &pristine_mentions, &pristine_downstream,
            &pristine, &mut pool, &mut cache, &labels, &dictionary, &dict2, 0, generation)?);
    }
    drop(pool);

    // ---- Executed dependency change: model threshold 0.50 -> 0.51.
    generation += 1;
    let mut config_t = NerConfig::reference(THREADS);
    config_t.threshold = 0.51;
    let dep_t = ner_dependency(&runtime, &config_t);
    let rev_t = revision(&source, &dep_t)?;
    let mut pool_t = ModelPool::start(WORKERS, THREADS, args[1].clone(), extract(&labels, 0.51))?;
    {
        let mut cache = baseline_cache.clone();
        rows.push(qualify("threshold_change", "model decision threshold 0.50 -> 0.51 (all regions must recompute)", &source,
            &pristine_mentions, &pristine_downstream, &rev_t, &mut pool_t, &mut cache, &labels, &dictionary, &dictionary,
            rev_t.regions.len(), generation)?);
    }
    drop(pool_t);

    let all = rows.iter().all(|r| r["pass"] == true) && recovery["no_recomputation_of_committed_work"] == true;
    Ok(json!({
        "schema": SCHEMA,
        "benchmark_id": "PHOENIX_FORGE_FIC04_CORRECTNESS",
        "status": if all { "PASS_FIC04_CORRECTNESS" } else { "FAIL_FIC04" },
        "claim_scope": "Complete Enoch only; CPU reference; integrated incremental path vs independent clean rebuild, exact at every stage; effect locality measured per stage; no semantic-quality claim",
        "source": {"basename": pins::SOURCE_BASENAME, "sha256": pins::SOURCE_SHA256, "text_persisted": false},
        "runtime": runtime_json(&runtime),
        "dependency_digest_blake3": hex(&dependency.digest),
        "dictionary_sha256": dictionary.sha256,
        "interruption_and_recovery": recovery,
        "scenarios": rows,
        "locality_method": "common prefix/suffix of old vs new text defines the edited byte window; elements wholly outside it are mapped (suffix side shifted by the length delta) and compared as sets; nonlocal_changed = size of the symmetric difference",
        "peak_working_set_bytes": peak_working_set_bytes(),
        "end_to_end_micros": elapsed_micros(total),
        "authority_boundary": {"production_bridge_modified": false, "published_ids_changed": false, "graph_written": false},
        "retention": {"source_text_persisted": false, "synthetic_revisions_persisted": false, "mentions_persisted": false,
            "graph_persisted": false, "receipt_contains_only_metadata_counts_hashes_timings": true},
        "build": {"executable_sha256": forge_core::util::hash_file(&std::env::current_exe()?)?,
            "runner_source_sha256": forge_core::util::hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src/bin/fic04-correctness.rs"))?},
    }))
}

fn runtime_json(r: &RuntimePins) -> Value {
    serde_json::to_value(r).unwrap_or(Value::Null)
}

/// Byte range of the line holding the first mention of chapter `c`.
fn cross_region_line(rev: &Revision, mentions: &[RawMention], c: usize) -> Result<(usize, usize)> {
    let chapters: Vec<_> = rev.regions.iter().filter(|r| r.kind == RegionKind::ChapterBody).collect();
    let r = chapters.get(c).context("chapter missing")?;
    let m = mentions.iter().find(|m| m.char_start >= r.start && m.char_end <= r.end).context("chapter has no mention")?;
    let s = rev.source[..m.char_start].rfind('\n').map_or(0, |i| i + 1);
    let e = rev.source[m.char_end..].find('\n').map_or(rev.source.len(), |i| m.char_end + i + 1);
    ensure!(s >= r.start && e <= r.end, "mention line leaves its chapter");
    Ok((s, e))
}

#[allow(clippy::too_many_arguments)]
fn qualify(
    name: &str,
    description: &str,
    old_text: &str,
    old_mentions: &[RawMention],
    old_downstream: &DownstreamOutput,
    rev: &Revision,
    pool: &mut ModelPool,
    cache: &mut ContentCache,
    labels: &[String],
    old_dictionary: &Dictionary,
    dictionary: &Dictionary,
    expected: usize,
    generation: u64,
) -> Result<Value> {
    let planned = plan_misses(cache, rev).len();
    let started = Instant::now();
    let (inc, stats) = incremental(pool, cache, rev, labels, generation)?;
    let d_inc = downstream::compile(&rev.source, &inc, dictionary)?;
    let incremental_micros = elapsed_micros(started);
    let started = Instant::now();
    let (cln, _) = clean(pool, rev)?;
    let d_cln = downstream::compile(&rev.source, &cln, dictionary)?;
    let clean_micros = elapsed_micros(started);
    let ner_exact = full_fingerprint(&inc) == full_fingerprint(&cln);
    let stages_exact = json!({
        "alex_hits": d_inc.fingerprints.alex_hits == d_cln.fingerprints.alex_hits,
        "substrate": d_inc.fingerprints.substrate == d_cln.fingerprints.substrate,
        "mentions_bound": d_inc.fingerprints.mentions_bound == d_cln.fingerprints.mentions_bound,
        "lens_frames": d_inc.fingerprints.lens_frames == d_cln.fingerprints.lens_frames,
        "graph": d_inc.fingerprints.graph == d_cln.fingerprints.graph,
        "counts": d_inc.counts == d_cln.counts,
    });
    let downstream_exact = stages_exact.as_object().unwrap().values().all(|v| v == true);
    let recompute_ok = stats.unique_computed == expected && planned == expected;
    let locality = locality(old_text, &rev.source, old_mentions, &inc, old_downstream, &d_inc);
    let pass = ner_exact && downstream_exact && recompute_ok && d_inc.counts.invariant_failures == 0;
    Ok(json!({
        "scenario": name,
        "description": description,
        "revision_sha256": hex(&rev.source_sha256),
        "dictionary_changed": old_dictionary.sha256 != dictionary.sha256,
        "regions": rev.regions.len(),
        "ner": {"expected_new_computations": expected, "planned": planned, "computed": stats.unique_computed,
            "unnecessary_recomputations": stats.unique_computed.saturating_sub(expected),
            "windows_executed": stats.windows_executed, "windows_total": stats.windows_total, "exact_to_clean": ner_exact},
        "downstream_exact_to_clean": stages_exact,
        "graph_invariant_failures": d_inc.counts.invariant_failures,
        "counts": d_inc.counts,
        "locality": locality,
        "incremental_total_micros": incremental_micros,
        "downstream_micros": d_inc.times.total_micros,
        "clean_total_micros": clean_micros,
        "pass": pass,
    }))
}

fn locality(
    old: &str,
    new: &str,
    old_m: &[RawMention],
    new_m: &[RawMention],
    old_d: &DownstreamOutput,
    new_d: &DownstreamOutput,
) -> Value {
    let (ob, nb) = (old.as_bytes(), new.as_bytes());
    let max = ob.len().min(nb.len());
    let p = (0..max).take_while(|&i| ob[i] == nb[i]).count();
    let s = (0..max - p).take_while(|&i| ob[ob.len() - 1 - i] == nb[nb.len() - 1 - i]).count();
    let (old_end, new_end) = (ob.len() - s, nb.len() - s);
    let delta = nb.len() as i64 - ob.len() as i64;
    let map_old = |a: usize, b: usize| -> Option<(usize, usize)> {
        if b <= p {
            Some((a, b))
        } else if a >= old_end {
            Some(((a as i64 + delta) as usize, (b as i64 + delta) as usize))
        } else {
            None
        }
    };
    let keep_new = |a: usize, b: usize| b <= p || a >= new_end;
    fn diff<T: Ord + Clone>(o: BTreeSet<T>, n: BTreeSet<T>) -> Value {
        json!({"outside_old": o.len(), "outside_new": n.len(), "nonlocal_changed": o.symmetric_difference(&n).count()})
    }
    let spans = |o: &[(usize, usize)], n: &[(usize, usize)]| {
        diff(
            o.iter().filter_map(|&(a, b)| map_old(a, b)).collect(),
            n.iter().copied().filter(|&(a, b)| keep_new(a, b)).collect(),
        )
    };
    let mentions = diff(
        old_m.iter().filter_map(|m| map_old(m.char_start, m.char_end).map(|r| (r, m.field.clone(), m.score.to_bits()))).collect(),
        new_m.iter().filter(|m| keep_new(m.char_start, m.char_end)).map(|m| ((m.char_start, m.char_end), m.field.clone(), m.score.to_bits())).collect(),
    );
    let tagged = |o: &[(usize, usize, u64)], n: &[(usize, usize, u64)]| {
        diff(
            o.iter().filter_map(|&(a, b, t)| map_old(a, b).map(|r| (r, t))).collect(),
            n.iter().filter(|&&(a, b, _)| keep_new(a, b)).map(|&(a, b, t)| ((a, b), t)).collect(),
        )
    };
    let frames = diff(
        old_d.details.frames.iter().filter_map(|(a, b, k)| map_old(*a, *b).map(|r| (r, k.clone()))).collect(),
        new_d.details.frames.iter().filter(|(a, b, _)| keep_new(*a, *b)).map(|(a, b, k)| ((*a, *b), k.clone())).collect(),
    );
    let edges = diff(
        old_d.details.same_surface_edges.iter().filter_map(|(l, r)| Some((map_old(l.0, l.1)?, map_old(r.0, r.1)?))).collect(),
        new_d.details.same_surface_edges.iter().filter(|(l, r)| keep_new(l.0, l.1) && keep_new(r.0, r.1)).copied().collect(),
    );
    json!({
        "edited_window_old": [p, old_end], "edited_window_new": [p, new_end], "length_delta": delta,
        "ner_mentions": mentions,
        "alex_hits": tagged(&old_d.details.alex_hits, &new_d.details.alex_hits),
        "sentences": spans(&old_d.details.sentences, &new_d.details.sentences),
        "base_chunks": spans(&old_d.details.base_chunks, &new_d.details.base_chunks),
        "same_surface_edges": edges,
        "meaning_frames": frames,
    })
}
