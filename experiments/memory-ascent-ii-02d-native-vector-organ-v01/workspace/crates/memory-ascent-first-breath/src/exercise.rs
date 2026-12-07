//! The First Breath three-organ exercise over one Memory Ascent store.
//!
//! Stages: corpus commit, lexical and structural measurement, numerical publication and refined
//! activation, cross-organ measurement per topic, permission across all three organs, supersession
//! with consumer re-check, and release and reopen. Every corpus item is synthetic and known.

use std::collections::{BTreeMap, BTreeSet, HashSet};
use std::fs;
use std::path::Path;
use std::time::Instant;

use genesis_graph::GraphEdge;
use genesis_types::NodeId;
use memory_ascent_bc1::RevisionRef;
use memory_ascent_graph::exercise::BUDGET;
use memory_ascent_graph::{
    first_line_span, walk, DbSource, DeniedResources, LexicalLayer, MaProvider, Universe,
};
use memory_ascent_vector::{
    build_generation, publish_generation, AcquisitionMode, AcquisitionRequest, GenerationInput,
    NativeVectorOrgan, OrganError, Profile, ReadPolicy, Retention, ValidityState,
};
use serde_json::{json, Value};

use crate::consumer::{consumers_of, EvidenceConsumer, LEXICAL_LIMIT, SHORTLIST_DEPTH};
use crate::corpus::{self, Entry, TOPICS};
use crate::resources::{snapshot, Snapshot};

pub const TOP_K: usize = 5;
pub const DIRECTIVE: &str = "MEMORY-ASCENT-II-02D-V01 · THE FIRST BREATH";
pub const CAMPAIGN: &str = "memory-ascent-ii-02d-native-vector-organ-v01";

fn s(error: impl std::fmt::Display) -> String {
    error.to_string()
}

fn micros(started: Instant) -> u64 {
    u64::try_from(started.elapsed().as_micros()).unwrap_or(u64::MAX)
}

fn percentile(mut values: Vec<u64>, fraction: f64) -> u64 {
    if values.is_empty() {
        return 0;
    }
    values.sort_unstable();
    let index = ((values.len() - 1) as f64 * fraction).round() as usize;
    values[index]
}

fn first_line(text: &str) -> &str {
    text.split('\n').next().unwrap_or("")
}

/// Runs the exercise in `work`, which is recreated. Returns the receipt as JSON.
pub fn run(work: &Path) -> Result<Value, String> {
    if work.exists() {
        fs::remove_dir_all(work).map_err(s)?;
    }
    fs::create_dir_all(work).map_err(s)?;
    let scratch = work.join("scratch");
    let db_path = work.join("memory-ascent.sqlite");
    let started = Instant::now();
    let mut phases: Vec<Snapshot> = vec![snapshot("start", started)];

    // Corpus and organs.
    let mut organ = NativeVectorOrgan::open(&db_path).map_err(s)?;
    let base_commit = organ
        .database_mut()
        .apply_change(&corpus::base_changeset())
        .map_err(|error| format!("{error:?}"))?;
    phases.push(snapshot("corpus_committed", started));
    let space = corpus::space();
    let space_id = space.id().map_err(s)?;
    let base_refs = corpus::base_references();
    let universe = Universe::build(organ.database(), &base_refs)?;
    let lexical = LexicalLayer::build(&universe)?;
    phases.push(snapshot("universe_and_lexical_built", started));

    let no_denial: BTreeSet<String> = BTreeSet::new();
    let overlay: BTreeMap<NodeId, Vec<GraphEdge>> = BTreeMap::new();
    let entries = corpus::base_entries();
    let denied_none: HashSet<RevisionRef> = HashSet::new();

    // Lexical and structural measurement, before any numerical state exists.
    let mut topic_rows: Vec<Value> = Vec::new();
    let mut lexical_seed_is_a_only = 0_usize;
    let mut structural_reaches_b_and_c = 0_usize;
    let mut structural_reached: Vec<BTreeSet<String>> = Vec::new();
    let mut walk_micros: Vec<u64> = Vec::new();
    {
        let provider = MaProvider::new(organ.database(), &universe, &no_denial, &overlay)?;
        for topic in 0..TOPICS {
            let word = corpus::WORDS[topic];
            let hits = lexical.search(word, LEXICAL_LIMIT)?;
            let mut seeds: Vec<NodeId> = hits.iter().map(|hit| NodeId(hit.doc_id)).collect();
            seeds.sort();
            seeds.dedup();
            let a_node = universe
                .node_of(&corpus::reference(topic, "a", 1))
                .ok_or_else(|| "revision a is outside the universe".to_string())?;
            let a_only = seeds == vec![a_node];
            if a_only {
                lexical_seed_is_a_only += 1;
            }
            let walk_started = Instant::now();
            let summary =
                walk(&provider, &seeds, false, BUDGET).map_err(|error| format!("{error:?}"))?;
            walk_micros.push(micros(walk_started));
            let reached: BTreeSet<String> = summary
                .visited
                .iter()
                .filter_map(|(node, _)| universe.revision(*node))
                .map(|revision| revision.reference.revision_id.clone())
                .collect();
            let b_id = corpus::reference(topic, "b", 1).revision_id;
            let c_id = corpus::reference(topic, "c", 1).revision_id;
            let reaches = reached.contains(&b_id) && reached.contains(&c_id);
            if reaches {
                structural_reaches_b_and_c += 1;
            }
            topic_rows.push(json!({
                "topic": topic,
                "word": word,
                "lexical_seeds": seeds.len(),
                "lexical_seed_is_revision_a_only": a_only,
                "structural_visited": reached.len(),
                "structural_status": format!("{:?}", summary.status),
                "structural_reaches_b_and_c": reaches,
            }));
            structural_reached.push(reached);
        }
    }
    phases.push(snapshot("lexical_and_structural_measured", started));

    // Numerical generation: build outside publication, publish atomically, activate refined.
    let build_input = GenerationInput {
        label: "first-breath-base".into(),
        space: space.clone(),
        bits: 4,
        retention: Retention::ExactBacked,
        occurrences: corpus::occurrences(&entries),
        vectors: corpus::embeddings(&entries),
    };
    let build_started = Instant::now();
    let built = build_generation(organ.database(), &build_input, &scratch).map_err(s)?;
    let build_micros = micros(build_started);
    let publish_started = Instant::now();
    let published = publish_generation(organ.database_mut(), &built).map_err(s)?;
    let publish_micros = micros(publish_started);
    let generation = published.generation.clone();
    phases.push(snapshot("generation_published", started));
    let activation = organ
        .activate(&generation, Profile::Refined, ReadPolicy::RequireCurrent)
        .map_err(s)?;
    phases.push(snapshot("generation_activated_refined", started));

    // Cross-organ measurement per topic. The query is revision a's own synthetic vector.
    let mut approx_latency = Vec::new();
    let mut refined_latency = Vec::new();
    let mut approx_same_topic = 0_usize;
    let mut refined_same_topic = 0_usize;
    let mut refined_total = 0_usize;
    let mut refined_in_structural = 0_usize;
    let mut evidence_checked = 0_usize;
    let mut evidence_matches = 0_usize;
    let mut bytes_checked = 0_usize;
    let mut bytes_agree = 0_usize;
    // `topic` is the corpus identity: it selects the word, the embedding and the structural result together.
    #[allow(clippy::needless_range_loop)]
    for topic in 0..TOPICS {
        let word = corpus::WORDS[topic];
        let query = corpus::embedding(topic, "a", 1);
        let prefix = format!("t{topic:02}-");
        let approximate = AcquisitionRequest {
            space: space_id,
            query: query.clone(),
            top_k: TOP_K,
            mode: AcquisitionMode::Approximate,
            policy: ReadPolicy::RequireCurrent,
            denied_sources: HashSet::new(),
        };
        let approx_started = Instant::now();
        let approx = organ.acquire(&approximate).map_err(s)?;
        approx_latency.push(micros(approx_started));
        let refined_request = AcquisitionRequest {
            mode: AcquisitionMode::ShortlistExactRefined {
                depth: SHORTLIST_DEPTH,
            },
            ..approximate.clone()
        };
        let refined_started = Instant::now();
        let refined = organ.acquire(&refined_request).map_err(s)?;
        refined_latency.push(micros(refined_started));

        approx_same_topic += approx
            .hits
            .iter()
            .filter(|hit| hit.source.resource_id.starts_with(&prefix))
            .count();
        refined_same_topic += refined
            .hits
            .iter()
            .filter(|hit| hit.source.resource_id.starts_with(&prefix))
            .count();
        refined_total += refined.hits.len();
        refined_in_structural += refined
            .hits
            .iter()
            .filter(|hit| structural_reached[topic].contains(&hit.source.revision_id))
            .count();
        for hit in approx.hits.iter().chain(refined.hits.iter()) {
            let resolved = organ
                .resolve(
                    &generation,
                    hit.ordinal,
                    ReadPolicy::RequireCurrent,
                    &denied_none,
                )
                .map_err(s)?;
            let entry: &Entry = &entries[hit.ordinal as usize];
            let text = corpus::text(entry.topic, entry.role, entry.revision);
            let expected = first_line(&text);
            evidence_checked += 1;
            if resolved.evidence == expected {
                evidence_matches += 1;
            }
        }

        // Cross-organ bytes: lexical and numerical evidence for revision a must be the same bytes.
        let a_node = universe
            .node_of(&corpus::reference(topic, "a", 1))
            .ok_or_else(|| "revision a is outside the universe".to_string())?;
        let binding = lexical
            .search(word, LEXICAL_LIMIT)?
            .into_iter()
            .find(|candidate| candidate.doc_id == a_node.0);
        if let Some(binding) = binding {
            let revision = universe
                .revision(a_node)
                .ok_or_else(|| "revision a is outside the universe".to_string())?;
            let span =
                first_line_span(&revision.payload).ok_or_else(|| "no evidence line".to_string())?;
            let lexical_bytes = lexical
                .resolve(
                    binding,
                    span,
                    &DeniedResources { denied: &no_denial },
                    &DbSource {
                        db: organ.database(),
                        universe: &universe,
                    },
                )
                .map_err(|error| format!("{error:?}"))?;
            let a_ordinal = corpus::ordinal_of(&entries, topic, "a")
                .ok_or_else(|| "no ordinal for a".to_string())?;
            let numerical = organ
                .resolve(
                    &generation,
                    a_ordinal,
                    ReadPolicy::RequireCurrent,
                    &denied_none,
                )
                .map_err(s)?;
            bytes_checked += 1;
            if lexical_bytes == numerical.evidence.as_bytes() {
                bytes_agree += 1;
            }
        }
    }
    phases.push(snapshot("cross_organ_measured", started));

    // Permission across all three organs. Topic 0's decoy revision x is denied.
    let denied_name = corpus::resource(0, "x");
    let denied_ref = corpus::reference(0, "x", 1);
    let denied_organ: HashSet<RevisionRef> = [denied_ref.clone()].into_iter().collect();
    let denied_names: BTreeSet<String> = [denied_name.clone()].into_iter().collect();
    let query0 = corpus::embedding(0, "a", 1);
    let permitted = organ
        .acquire(&AcquisitionRequest {
            space: space_id,
            query: query0.clone(),
            top_k: 10,
            mode: AcquisitionMode::Approximate,
            policy: ReadPolicy::RequireCurrent,
            denied_sources: denied_organ.clone(),
        })
        .map_err(s)?;
    let numerical_denied_hits = permitted
        .hits
        .iter()
        .filter(|hit| hit.source == denied_ref)
        .count();
    let numerical_completeness = permitted.completeness.clone();
    let numerical_resolve_refused = matches!(
        organ.resolve(
            &generation,
            corpus::ordinal_of(&entries, 0, "x").ok_or_else(|| "no ordinal for x".to_string())?,
            ReadPolicy::RequireCurrent,
            &denied_organ,
        ),
        Err(OrganError::PermissionDenied)
    );
    let a_node = universe
        .node_of(&corpus::reference(0, "a", 1))
        .ok_or_else(|| "revision a is outside the universe".to_string())?;
    let a_binding = lexical
        .search(corpus::WORDS[0], LEXICAL_LIMIT)?
        .into_iter()
        .find(|candidate| candidate.doc_id == a_node.0)
        .ok_or_else(|| "lexical search did not return revision a".to_string())?;
    let a_span = first_line_span(
        &universe
            .revision(a_node)
            .ok_or_else(|| "no a revision".to_string())?
            .payload,
    )
    .ok_or_else(|| "no evidence line".to_string())?;
    let denied_a: BTreeSet<String> = [corpus::resource(0, "a")].into_iter().collect();
    let lexical_gate_refused = lexical
        .resolve(
            a_binding,
            a_span,
            &DeniedResources { denied: &denied_a },
            &DbSource {
                db: organ.database(),
                universe: &universe,
            },
        )
        .is_err();
    let denied_b: BTreeSet<String> = [corpus::resource(0, "b")].into_iter().collect();
    let graph_denied = {
        let provider = MaProvider::new(organ.database(), &universe, &denied_b, &overlay)?;
        let summary =
            walk(&provider, &[a_node], false, BUDGET).map_err(|error| format!("{error:?}"))?;
        let reached: BTreeSet<String> = summary
            .visited
            .iter()
            .filter_map(|(node, _)| universe.revision(*node))
            .map(|revision| revision.reference.revision_id.clone())
            .collect();
        json!({
            "denied_target": corpus::resource(0, "b"),
            "status": format!("{:?}", summary.status),
            "reaches_c_through_denied_b": reached.contains(&corpus::reference(0, "c", 1).revision_id),
        })
    };
    // Consumer-level answers: one with a denial, one without.
    let (denied_answer, open_answer) = {
        let consumer = EvidenceConsumer {
            organ: &organ,
            space: space_id,
            generation: &generation,
            universe: &universe,
            lexical: &lexical,
        };
        let denied = consumer.answer(corpus::WORDS[0], &query0, TOP_K, &denied_names)?;
        let open_query = corpus::embedding(4, "a", 1);
        let open = consumer.answer(corpus::WORDS[4], &open_query, TOP_K, &no_denial)?;
        (denied, open)
    };
    let consumer_denied_items = denied_answer
        .items
        .iter()
        .filter(|item| item.resource_id == denied_name)
        .count();
    phases.push(snapshot("permission_checked", started));

    // Supersession: revision b of topic 0 is replaced. Consumers are re-identified, the old
    // generation becomes stale, and a successor generation is published and activated.
    let consumers_of_old_b = consumers_of(organ.database(), &corpus::reference(0, "b", 1))?;
    organ
        .database_mut()
        .apply_change(&corpus::supersession_changeset(0))
        .map_err(|error| format!("{error:?}"))?;
    let old_state = organ.inspect(&generation).map_err(s)?;
    let stale_refusal = match organ.acquire(&AcquisitionRequest {
        space: space_id,
        query: query0.clone(),
        top_k: TOP_K,
        mode: AcquisitionMode::Approximate,
        policy: ReadPolicy::RequireCurrent,
        denied_sources: HashSet::new(),
    }) {
        Err(OrganError::NotReadable(message)) => message,
        Err(other) => format!("unexpected refusal: {other}"),
        Ok(_) => "unexpectedly accepted".into(),
    };
    let successor_entries = corpus::superseded_entries(0);
    let successor_input = GenerationInput {
        label: "first-breath-successor".into(),
        space: space.clone(),
        bits: 4,
        retention: Retention::ExactBacked,
        occurrences: corpus::occurrences(&successor_entries),
        vectors: corpus::embeddings(&successor_entries),
    };
    let successor_built =
        build_generation(organ.database(), &successor_input, &scratch).map_err(s)?;
    let successor = publish_generation(organ.database_mut(), &successor_built)
        .map_err(s)?
        .generation;
    let successor_activation = organ
        .activate(&successor, Profile::Refined, ReadPolicy::RequireCurrent)
        .map_err(s)?;
    let successor_b_ordinal = corpus::ordinal_of(&successor_entries, 0, "b")
        .ok_or_else(|| "no ordinal for successor b".to_string())?;
    let successor_b = organ
        .resolve(
            &successor,
            successor_b_ordinal,
            ReadPolicy::RequireCurrent,
            &denied_none,
        )
        .map_err(s)?;
    let historical = organ
        .activate(&generation, Profile::Refined, ReadPolicy::AllowHistorical)
        .map_err(s)?;
    organ
        .activate(&successor, Profile::Refined, ReadPolicy::RequireCurrent)
        .map_err(s)?;
    let mut post_refs = corpus::base_references();
    post_refs.retain(|reference| *reference != corpus::reference(0, "b", 1));
    post_refs.push(corpus::reference(0, "b", 2));
    let post_universe = Universe::build(organ.database(), &post_refs)?;
    let post_overlay: BTreeMap<NodeId, Vec<GraphEdge>> = BTreeMap::new();
    let post_walk = {
        let provider =
            MaProvider::new(organ.database(), &post_universe, &no_denial, &post_overlay)?;
        let post_a = post_universe
            .node_of(&corpus::reference(0, "a", 1))
            .ok_or_else(|| "revision a is outside the successor universe".to_string())?;
        let summary =
            walk(&provider, &[post_a], false, BUDGET).map_err(|error| format!("{error:?}"))?;
        let reached: BTreeSet<String> = summary
            .visited
            .iter()
            .filter_map(|(node, _)| post_universe.revision(*node))
            .map(|revision| revision.reference.revision_id.clone())
            .collect();
        json!({
            "status": format!("{:?}", summary.status),
            "reaches_superseding_b_r2": reached.contains(&corpus::reference(0, "b", 2).revision_id),
            "reaches_c_r1": reached.contains(&corpus::reference(0, "c", 1).revision_id),
            "visited": reached.len(),
        })
    };
    phases.push(snapshot("supersession_published", started));

    // Lifecycle: release, integrity, reopen, and the same answer after restart.
    let lifecycle_query = corpus::embedding(3, "a", 1);
    let before_release = organ
        .acquire(&AcquisitionRequest {
            space: space_id,
            query: lifecycle_query.clone(),
            top_k: TOP_K,
            mode: AcquisitionMode::ShortlistExactRefined {
                depth: SHORTLIST_DEPTH,
            },
            policy: ReadPolicy::RequireCurrent,
            denied_sources: HashSet::new(),
        })
        .map_err(s)?;
    let release = organ.release();
    let integrity_ok = organ.database().integrity_check().is_ok();
    organ = NativeVectorOrgan::open(&db_path).map_err(s)?;
    let reopened_state = organ.inspect(&successor).map_err(s)?.state;
    organ
        .activate(&successor, Profile::Refined, ReadPolicy::RequireCurrent)
        .map_err(s)?;
    let after_restart = organ
        .acquire(&AcquisitionRequest {
            space: space_id,
            query: lifecycle_query,
            top_k: TOP_K,
            mode: AcquisitionMode::ShortlistExactRefined {
                depth: SHORTLIST_DEPTH,
            },
            policy: ReadPolicy::RequireCurrent,
            denied_sources: HashSet::new(),
        })
        .map_err(s)?;
    let restart_identical = before_release
        .hits
        .iter()
        .map(|hit| (hit.ordinal, hit.score_bits))
        .eq(after_restart
            .hits
            .iter()
            .map(|hit| (hit.ordinal, hit.score_bits)));
    phases.push(snapshot("released_and_reopened", started));

    let refined_latency_p50 = percentile(refined_latency.clone(), 0.5);
    let refined_latency_p95 = percentile(refined_latency, 0.95);
    let approx_latency_p50 = percentile(approx_latency.clone(), 0.5);
    let approx_latency_p95 = percentile(approx_latency, 0.95);
    let corpus_rows = entries.len();
    let report = json!({
        "directive": DIRECTIVE,
        "campaign": CAMPAIGN,
        "exercise": "three-organ cross-organ integration over a synthetic, fully known corpus",
        "corpus": {
            "topics": TOPICS,
            "source_revisions": base_refs.len(),
            "relations": 3 * TOPICS,
            "rows": corpus_rows,
            "dimension": corpus::DIMENSION,
            "bits": 4,
            "retention": "exact_backed",
            "sha256_of_base_payloads": corpus::corpus_digest(),
            "numerical_space_id": space_id.to_hex(),
            "base_commit_id": base_commit.commit_id,
        },
        "activation": {
            "base": {
                "generation": generation.resource_id,
                "profile": "refined",
                "activation_micros": activation.activation_micros,
                "estimated_bytes": activation.estimated_bytes,
            },
            "successor": {
                "generation": successor.resource_id,
                "profile": "refined",
                "activation_micros": successor_activation.activation_micros,
                "estimated_bytes": successor_activation.estimated_bytes,
            },
        },
        "timings_micros": {
            "build_base": build_micros,
            "publish_base": publish_micros,
            "approximate_acquire_p50": approx_latency_p50,
            "approximate_acquire_p95": approx_latency_p95,
            "refined_acquire_p50": refined_latency_p50,
            "refined_acquire_p95": refined_latency_p95,
            "structural_walk_p50": percentile(walk_micros.clone(), 0.5),
            "structural_walk_p95": percentile(walk_micros, 0.95),
            "note": "shared machine; wall-clock medians and tails over one run, not a benchmark",
        },
        "cross_organ": {
            "lexical_seed_is_revision_a_only_topics": lexical_seed_is_a_only,
            "structural_reaches_b_and_c_topics": structural_reaches_b_and_c,
            "approximate_same_topic_fraction": approx_same_topic as f64 / (TOPICS * TOP_K) as f64,
            "refined_same_topic_fraction": refined_same_topic as f64 / refined_total.max(1) as f64,
            "refined_hits_inside_structural_closure": refined_in_structural,
            "refined_hits_total": refined_total,
            "evidence_checked": evidence_checked,
            "evidence_matches_stored_first_line": evidence_matches,
            "lexical_numerical_bytes_checked": bytes_checked,
            "lexical_numerical_bytes_agree": bytes_agree,
        },
        "per_topic": topic_rows,
        "permission": {
            "denied_resource": denied_name,
            "numerical_denied_hits_returned": numerical_denied_hits,
            "numerical_completeness": numerical_completeness,
            "numerical_resolve_refused": numerical_resolve_refused,
            "lexical_gate_refused_resolution_of_denied_revision": lexical_gate_refused,
            "graph_denied_target": graph_denied,
            "consumer_denied_items_returned": consumer_denied_items,
            "consumer_withheld_by_consumer": denied_answer.withheld_by_consumer,
        },
        "consumer": {
            "denied_answer": denied_answer,
            "open_answer": open_answer,
        },
        "supersession": {
            "superseded_resource": corpus::resource(0, "b"),
            "consumers_of_superseded_revision": consumers_of_old_b,
            "old_generation_state": format!("{:?}", old_state.state),
            "old_generation_reasons": old_state.reasons,
            "stale_refusal": stale_refusal,
            "successor_b_resolves_to_second_revision": successor_b.evidence.contains("one hundred twenty days"),
            "old_generation_historical_activation": historical.historical,
            "successor_structural_walk": post_walk,
        },
        "lifecycle": {
            "released": release.released,
            "database_changed_by_release": release.database_changed,
            "integrity_check_passed": integrity_ok,
            "reopened_successor_state": format!("{reopened_state:?}"),
            "restart_identical_hits": restart_identical,
            "current_is_current": reopened_state == ValidityState::Current,
        },
        "resources": phases,
        "limitations": [
            "synthetic corpus and geometry; no real source, model or embedding is used",
            "refined scores are exact over the approximate shortlist only; global exactness is not claimed",
            "lexical candidates are not permission-filtered by the engine; the consumer and resolver enforce permission",
            "the depends_on edge names the superseded revision, so the structural walk cannot follow to the successor without re-pointing",
            "timings are wall-clock on a shared machine and are not a benchmark",
            "the successor generation is registered beside the base generation, not in place of it",
        ],
    });
    Ok(report)
}
