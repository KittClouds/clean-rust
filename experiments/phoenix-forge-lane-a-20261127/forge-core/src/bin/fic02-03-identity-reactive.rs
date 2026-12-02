//! FIC-02 + FIC-03a · Revision identity over a real edit history, and the
//! measured integrated baseline (cached NER + full downstream reconstruction).
//!
//! One resident session walks a chain of synthetic revisions of Complete
//! Enoch. Per revision it measures: incremental NER, identity
//! reconciliation, and full downstream compilation (ALEX → substrate →
//! Dynamic Chunking → graph). Every revision is also rebuilt clean (no cache,
//! no history) and compared stage by stage. Identity continuity is checked
//! against the declared edit; semantic parity against the clean rebuild.
//!
//! Receipt is metadata only.

use anyhow::{bail, ensure, Context, Result};
use forge_core::{
    assemble::full_fingerprint,
    cache::{ContentCache, RegionPayload},
    downstream::{self, Dictionary, DownstreamOutput},
    edits::Edits,
    identity::{genesis, reconcile, IdentityState, ReconcileReport, RegionLink},
    keys::{ner_dependency, NerConfig, NerDependency},
    ner::{clean, incremental},
    pins,
    pool::{ExtractConfig, ModelPool},
    revision::{build_revision, Revision},
    util::{elapsed_micros, hex, peak_working_set_bytes, write_receipt_new},
};
use phoenix_types::EntityKind;
use serde_json::{json, Value};
use std::{path::PathBuf, sync::Arc, time::Instant};

const SCHEMA: &str = "phoenix_forge_fic02_fic03a_identity_reactive_v01";
const WORKERS: usize = 2;
const THREADS: usize = 4;
const DOWNSTREAM_REPEATS: usize = 3;

fn main() -> Result<()> {
    let args = std::env::args_os().skip(1).map(PathBuf::from).collect::<Vec<_>>();
    if args.len() != 5 {
        bail!("usage: fic02-03-identity-reactive SOURCE MODEL_ROOT ORT_DLL B08_RECEIPT OUTPUT");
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

struct Step {
    name: &'static str,
    description: &'static str,
    expect: Expect,
}

#[derive(Clone, Copy)]
enum Expect {
    Edited,
    AllExact,
    DuplicateNew,
    Split,
    Merge,
    New,
    Ambiguous,
    DictionaryOnly,
}

fn run(args: &[PathBuf]) -> Result<Value> {
    let total = Instant::now();
    let runtime = pins::verify_runtime(&args[1], &args[2], &args[3])?;
    let source = pins::read_pinned_source(&args[0])?;
    let config = NerConfig::reference(THREADS);
    let labels: Arc<[String]> = Arc::from(config.labels.clone());
    let dependency = ner_dependency(&runtime, &config);
    let mut pool = ModelPool::start(
        WORKERS,
        THREADS,
        args[1].clone(),
        ExtractConfig { labels: Arc::clone(&labels), chunk_words: pins::CHUNK_WORDS, overlap_words: pins::OVERLAP_WORDS, threshold: pins::THRESHOLD },
    )?;
    let mut cache = ContentCache::default();
    let mut generation = 1u64;

    // ---- R0: pristine genesis.
    let r0 = revision(&source, &dependency)?;
    let (m0, s0) = incremental(&mut pool, &mut cache, &r0, &labels, generation)?;
    let (b08, _, _) = forge_core::assemble::b08_fingerprint(&r0, &m0, &labels);
    ensure!(b08 == pins::B08_NER_FINGERPRINT, "pristine NER does not match frozen B08");
    let bounds: Vec<(usize, usize)> = r0.regions.iter().map(|r| (r.start, r.end)).collect();
    let dictionary = Dictionary::induce(&m0, &bounds)?;
    let document: forge_core::identity::Id = *b"forge-enoch-doc1";
    let mut state = genesis(document, &r0, &payloads(&mut cache, &r0, generation)?);
    let d0 = timed_downstream(&r0, &m0, &dictionary)?;
    let downstream_determinism = {
        let again = downstream::compile(&r0.source, &m0, &dictionary)?;
        again.fingerprints == d0.0.fingerprints && again.counts == d0.0.counts
    };
    ensure!(downstream_determinism, "downstream compilation is not deterministic");

    let steps = [
        Step { name: "R1_character_substitution", description: "one letter changed inside chapter 12", expect: Expect::Edited },
        Step { name: "R2_line_insertion", description: "one line inserted inside chapter 6; downstream offsets shift", expect: Expect::Edited },
        Step { name: "R3_chapter_move", description: "chapter 4 moved after chapter 18", expect: Expect::AllExact },
        Step { name: "R4_duplicate_insertion", description: "chapter 5 content repeated before chapter 20", expect: Expect::DuplicateNew },
        Step { name: "R5_chapter_deletion", description: "chapter 9 deleted", expect: Expect::AllExact },
        Step { name: "R6_chapter_split", description: "heading inserted mid chapter 14", expect: Expect::Split },
        Step { name: "R7_chapter_merge", description: "first mergeable chapter from 16 joins its predecessor", expect: Expect::Merge },
        Step { name: "R8_new_chapter", description: "new chapter from halves of chapters 3 and 7 inserted before chapter 10", expect: Expect::New },
        Step { name: "R9_ambiguous_relocation", description: "both copies of the duplicated chapter removed; one copy reinserted before chapter 12 without neighbour evidence", expect: Expect::Ambiguous },
        Step { name: "R10_dictionary_revision", description: "text unchanged; ALEX dictionary drops all event entries", expect: Expect::DictionaryOnly },
    ];

    let mut current = r0;
    let mut current_dictionary = dictionary;
    let mut rows = Vec::new();
    let mut all_pass = true;
    for step in &steps {
        generation += 1;
        let (text, dict_next) = {
            let e = Edits::new(&current);
            let text = match step.expect {
                Expect::Edited if step.name.starts_with("R1") => e.substitute_char(12)?,
                Expect::Edited => e.insert_line(6)?,
                Expect::AllExact if step.name.starts_with("R3") => e.move_chapter(4, 18),
                Expect::AllExact => e.delete_chapter(9),
                Expect::DuplicateNew => e.insert_duplicate_chapter(5, 20),
                Expect::Split => e.split_chapter(14)?,
                Expect::Merge => e.merge_into_previous(e.mergeable_from(16).context("no mergeable chapter")?)?,
                Expect::New => e.insert_new_chapter(10, 3, 7)?,
                Expect::Ambiguous => e.relocate_duplicates(12)?,
                Expect::DictionaryOnly => current.source.to_string(),
            };
            let dict_next = if matches!(step.expect, Expect::DictionaryOnly) {
                Some(Dictionary::new(
                    current_dictionary.entries.iter().filter(|x| x.kind != Some(EntityKind::Event)).cloned().collect(),
                )?)
            } else {
                None
            };
            (text, dict_next)
        };
        if let Some(d) = dict_next {
            current_dictionary = d;
        }
        let rev = revision(&text, &dependency)?;
        // Incremental: NER through the session cache, reconcile, downstream.
        let (inc, ner_stats) = incremental(&mut pool, &mut cache, &rev, &labels, generation)?;
        let reconcile_started = Instant::now();
        let (next_state, report) = reconcile(&state, &rev, &payloads(&mut cache, &rev, generation)?);
        let reconcile_micros = elapsed_micros(reconcile_started);
        let (d_inc, d_median) = timed_downstream(&rev, &inc, &current_dictionary)?;
        // Clean: no cache, no history.
        let (cln, clean_ner_micros) = clean(&mut pool, &rev)?;
        let d_cln = downstream::compile(&rev.source, &cln, &current_dictionary)?;
        let ner_exact = full_fingerprint(&inc) == full_fingerprint(&cln);
        let downstream_exact = d_inc.fingerprints == d_cln.fingerprints && d_inc.counts == d_cln.counts;
        let identity_ok = check_identity(step.expect, &report, &next_state);
        let coords_ok = check_coordinates(&next_state, &rev, &inc, &labels);
        let pass = ner_exact && downstream_exact && identity_ok.0 && coords_ok && report.duplicate_ids == 0;
        all_pass &= pass;
        rows.push(json!({
            "revision": step.name,
            "description": step.description,
            "revision_sha256": hex(&rev.source_sha256),
            "regions": rev.regions.len(),
            "dictionary_sha256": current_dictionary.sha256,
            "ner": {"unique_computed": ner_stats.unique_computed, "windows_executed": ner_stats.windows_executed,
                "windows_avoided": ner_stats.windows_avoided, "incremental_micros": ner_stats.elapsed_micros,
                "clean_micros": clean_ner_micros, "exact_to_clean": ner_exact},
            "identity": {"report": report, "expectation": identity_ok.1, "pass": identity_ok.0, "absolute_coordinates_rebound_exactly": coords_ok},
            "identity_reconcile_micros": reconcile_micros,
            "downstream": {"times_median_of_3": d_median, "fingerprints": d_inc.fingerprints, "counts": d_inc.counts,
                "exact_to_clean": downstream_exact},
            "measured_edit_latency_micros": {
                "ner_incremental": ner_stats.elapsed_micros,
                "identity_reconcile": reconcile_micros,
                "downstream_full_reconstruction_median": d_median.total_micros,
                "total": ner_stats.elapsed_micros + reconcile_micros + d_median.total_micros,
            },
            "pass": pass,
        }));
        state = next_state;
        current = rev;
    }

    // ---- History-free rebuild of the final revision: parity yes, identity no.
    let fresh = genesis(document, &current, &payloads(&mut cache, &current, generation)?);
    let same_content = fresh.regions.iter().zip(&state.regions).all(|(a, b)| a.content_sha256 == b.content_sha256);
    let differing_region_ids = fresh.regions.iter().zip(&state.regions).filter(|(a, b)| a.id != b.id).count();
    let fresh_mentions: std::collections::HashSet<_> = fresh.mentions.iter().flatten().map(|m| m.id).collect();
    let carried_mentions = state.mentions.iter().flatten().filter(|m| fresh_mentions.contains(&m.id)).count();

    drop(pool);
    let payload_bytes = cache.payload_bytes();
    let entries = cache.len();
    cache.clear();
    Ok(json!({
        "schema": SCHEMA,
        "benchmark_id": "PHOENIX_FORGE_FIC02_FIC03A",
        "status": if all_pass { "PASS_FIC02_IDENTITY_AND_FIC03A_BASELINE" } else { "FAIL" },
        "claim_scope": "Complete Enoch only; CPU reference; persistent region/mention identity reconciled across a 10-revision synthetic edit history; integrated baseline = content-addressed NER + full downstream reconstruction; exact stage-wise parity with history-free clean rebuilds; no semantic-quality claim",
        "source": {"basename": pins::SOURCE_BASENAME, "sha256": pins::SOURCE_SHA256, "text_persisted": false},
        "runtime": serde_json::to_value(&runtime)?,
        "dependency_digest_blake3": hex(&dependency.digest),
        "downstream_schema": downstream::DOWNSTREAM_SCHEMA,
        "genesis": {"regions": state_regions(&current), "ner_cold_micros": s0.elapsed_micros, "b08_exact": true,
            "downstream_times_median_of_3": d0.1, "downstream_counts": d0.0.counts, "downstream_fingerprints": d0.0.fingerprints,
            "downstream_deterministic": downstream_determinism},
        "revisions": rows,
        "history_free_rebuild_of_final_revision": {"same_region_content": same_content,
            "region_ids_differing_from_history": differing_region_ids, "mention_ids_shared_with_history": carried_mentions,
            "interpretation": "semantic parity is history-free; persistent identity is history-dependent by design and is tested separately"},
        "identity_policy": {
            "document_id": "assigned outside Forge; never a content hash",
            "region": "exact content (unique, or disambiguated by neighbour agreement) > line-set similarity (edit) > split (largest-share child inherits) > merge (largest-share parent inherits); equal shares broken by position and counted; unresolvable multiplicity reported as ambiguous_new",
            "mention": "carried when label, surface and corresponding line position survive in a corresponding region; duplicates and ambiguous regions start new lineages",
            "candidate_entity_key": "H(document, label, normalised surface); grouping only, not resolution",
            "coordinates": "recomputed per revision from region bases; never part of an id"},
        "cache": {"entries": entries, "payload_bytes": payload_bytes},
        "peak_working_set_bytes": peak_working_set_bytes(),
        "end_to_end_micros": elapsed_micros(total),
        "authority_boundary": {"production_bridge_modified": false, "published_ids_changed": false, "graph_written": false, "semantic_facts_emitted": false},
        "retention": {"source_text_persisted": false, "synthetic_revisions_persisted": false, "mentions_persisted": false,
            "identity_ledger_persisted": false, "graph_persisted": false, "receipt_contains_only_metadata_counts_hashes_timings": true},
        "build": {"executable_sha256": forge_core::util::hash_file(&std::env::current_exe()?)?,
            "runner_source_sha256": forge_core::util::hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src/bin/fic02-03-identity-reactive.rs"))?,
            "identity_source_sha256": forge_core::util::hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src/identity.rs"))?,
            "downstream_source_sha256": forge_core::util::hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src/downstream.rs"))?},
    }))
}

fn state_regions(rev: &Revision) -> usize {
    rev.regions.len()
}

fn revision(text: &str, dependency: &NerDependency) -> Result<Revision> {
    build_revision(Arc::from(text), dependency, pins::CHUNK_WORDS, pins::OVERLAP_WORDS)
}

fn payloads(cache: &mut ContentCache, rev: &Revision, generation: u64) -> Result<Vec<Arc<RegionPayload>>> {
    rev.regions.iter().map(|r| cache.get(&r.compute_key, generation).context("payload missing")).collect()
}

fn timed_downstream(
    rev: &Revision,
    mentions: &[phoenix_gliner25::features::RawMention],
    dictionary: &Dictionary,
) -> Result<(DownstreamOutput, downstream::StageTimes)> {
    let mut outputs = Vec::new();
    for _ in 0..DOWNSTREAM_REPEATS {
        outputs.push(downstream::compile(&rev.source, mentions, dictionary)?);
    }
    ensure!(outputs.windows(2).all(|w| w[0].fingerprints == w[1].fingerprints), "downstream repeat changed output");
    let median = |f: fn(&downstream::StageTimes) -> u64| {
        let mut v: Vec<u64> = outputs.iter().map(|o| f(&o.times)).collect();
        v.sort_unstable();
        v[v.len() / 2]
    };
    let times = downstream::StageTimes {
        alex_scan_micros: median(|t| t.alex_scan_micros),
        substrate_micros: median(|t| t.substrate_micros),
        mention_binding_micros: median(|t| t.mention_binding_micros),
        lens_micros: median(|t| t.lens_micros),
        graph_input_micros: median(|t| t.graph_input_micros),
        graph_compile_micros: median(|t| t.graph_compile_micros),
        total_micros: median(|t| t.total_micros),
    };
    Ok((outputs.swap_remove(0), times))
}

fn count(report: &ReconcileReport, kind: &str) -> usize {
    report.links.get(kind).copied().unwrap_or(0)
}

/// Declared-edit expectations plus universal invariants.
fn check_identity(expect: Expect, r: &ReconcileReport, state: &IdentityState) -> (bool, Value) {
    let exact = count(r, "exact");
    let n = r.regions_after;
    let exact_mentions_kept = r.mentions_carried_in_exact_regions == r.mentions_in_exact_regions;
    let (ok, rule) = match expect {
        Expect::Edited => (exact == n - 1 && count(r, "edited") == 1 && r.region_ids_born == 0, "n-1 exact + 1 edited; no region born"),
        Expect::AllExact => (exact == n && r.region_ids_born == 0 && r.mention_ids_born == 0, "all exact; no ids born"),
        Expect::DuplicateNew => (exact == n - 1 && count(r, "duplicate_new") == 1 && r.region_ids_born == 1, "n-1 exact + 1 duplicate_new"),
        Expect::Split => (count(r, "split_inherit") == 1 && count(r, "split_child") == 1 && exact == n - 2 && r.region_ids_born == 1,
            "n-2 exact + split_inherit + split_child"),
        Expect::Merge => (count(r, "merge_inherit") == 1 && exact == n - 1 && r.region_ids_absorbed_by_merge == 1 && r.region_ids_born == 0,
            "n-1 exact + merge_inherit (1 absorbed)"),
        Expect::New => (count(r, "new") == 1 && exact == n - 1 && r.region_ids_born == 1, "n-1 exact + 1 new"),
        Expect::Ambiguous => (count(r, "ambiguous_new") == 1 && r.ambiguity_candidates == 2 && r.ambiguous_regions == 1,
            "1 ambiguous_new with 2 candidates reported; continuity not forced"),
        Expect::DictionaryOnly => (exact == n && r.mention_ids_born == 0 && r.mention_ids_retired == 0, "text unchanged: identity unchanged"),
    };
    let unique = {
        let ids: std::collections::HashSet<_> = state.mentions.iter().flatten().map(|m| m.id).collect();
        ids.len() == state.mentions.iter().map(Vec::len).sum::<usize>()
    };
    let _ = RegionLink::New;
    (ok && exact_mentions_kept && unique, json!({"rule": rule, "exact_region_mentions_all_carried": exact_mentions_kept, "mention_ids_unique": unique}))
}

/// Identity records + region bases reproduce the assembled absolute mentions.
fn check_coordinates(
    state: &IdentityState,
    rev: &Revision,
    assembled: &[phoenix_gliner25::features::RawMention],
    labels: &[String],
) -> bool {
    let mut from_ids: Vec<(usize, usize, &str)> = Vec::new();
    for (region, mentions) in rev.regions.iter().zip(&state.mentions) {
        for m in mentions {
            from_ids.push((region.start + m.local_start as usize, region.start + m.local_end as usize, labels[m.label_index as usize].as_str()));
        }
    }
    from_ids.sort();
    let mut direct: Vec<(usize, usize, &str)> = assembled.iter().map(|m| (m.char_start, m.char_end, m.field.as_str())).collect();
    direct.sort();
    from_ids == direct
}
