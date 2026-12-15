//! Synthetic cross-organ exercise (G3-G5). Every corpus, relation and identity
//! candidate here is constructed by this file, so the ground truth is known.
//! The numbers show the mechanism works, not how it performs on real material.

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::Path;

use genesis_graph::{GraphEdge, TraversalBudget};
use genesis_core::SUPPORTED_CONFIGURATION_ID;
use genesis_types::{NodeId, RelationType, SourceBinding, SourceByteSpan};
use memory_ascent_bc1::{
    ChangeSet, Database, RelationInput, RelationKind, ResourceMutation, RevisionInput, RevisionRef,
};
use serde_json::{json, Value};

use crate::{
    edge_id_of, first_line_span, walk, DbSource, DeniedResources, LexicalLayer, MaProvider,
    TraversalSummary, Universe,
};

pub const TOPIC_WORDS: [&str; 12] = [
    "amberglass",
    "brackenfall",
    "cindermoor",
    "dunevale",
    "embercrest",
    "fathomreach",
    "glimmerwell",
    "harrowgate",
    "ironveil",
    "juniperkeep",
    "kelpstrand",
    "lanternmere",
];
pub const TOPIC_COUNT: usize = 12;
pub const FORMAT_ID: &str = "text/utf-8";
pub const SCHEMA_ID: &str = "memory-ascent.graph-exercise.evidence.v1";
pub const BUDGET: TraversalBudget = TraversalBudget::new(10_000, 1_000, 10_000, 8);
pub const LEXICAL_LIMIT: usize = 5;

/// One synthetic topic. `a` is the only revision that contains the lexical query
/// word. `b` and `c` form a two-hop `depends_on` chain. `e` is an alias-only revision
/// linked to `a` by an identity candidate. `x` is a decoy linked by `contradicts`.
#[derive(Clone, Debug)]
pub struct Topic {
    pub index: usize,
    pub word: String,
    pub alias: String,
    pub a: RevisionRef,
    pub b: RevisionRef,
    pub c: RevisionRef,
    pub e: RevisionRef,
    pub x: RevisionRef,
    pub identity_registered: bool,
}

impl Topic {
    pub fn truth(&self) -> [RevisionRef; 4] {
        [self.a.clone(), self.b.clone(), self.c.clone(), self.e.clone()]
    }
}

pub fn fixture() -> Vec<Topic> {
    (0..TOPIC_COUNT)
        .map(|t| {
            let rr = |role: &str| {
                let resource = format!("t{t:02}-{role}");
                let revision = format!("{resource}-r1");
                RevisionRef::new(resource, revision)
            };
            Topic {
                index: t,
                word: TOPIC_WORDS[t].to_string(),
                alias: format!("{}relay", TOPIC_WORDS[t]),
                a: rr("a"),
                b: rr("b"),
                c: rr("c"),
                e: rr("e"),
                x: rr("x"),
                identity_registered: t % 2 == 0,
            }
        })
        .collect()
}

fn texts(topic: &Topic) -> Vec<(RevisionRef, String)> {
    let t = topic.index;
    let word = &topic.word;
    let alias = &topic.alias;
    vec![
        (
            topic.a.clone(),
            format!("Evidence: The {word} protocol governs lot {t:02} intake.\nAdministrative note for lot {t:02}.\n"),
        ),
        (
            topic.b.clone(),
            format!("Evidence: Retention window for lot {t:02} is ninety days.\nRetention annex for lot {t:02}.\n"),
        ),
        (
            topic.c.clone(),
            format!("Evidence: Audit sign-off for lot {t:02} was recorded by the review board.\nReview minutes for lot {t:02}.\n"),
        ),
        (
            topic.e.clone(),
            format!("Evidence: The {alias} label names lot {t:02} under an alternate surface form.\nAlias record for lot {t:02}.\n"),
        ),
        (
            topic.x.clone(),
            format!("Evidence: Decoy record for lot {t:02} asserts the opposite intake rule.\nDecoy minutes for lot {t:02}.\n"),
        ),
    ]
}

fn relation(id: String, kind: RelationKind, from: &RevisionRef, to: &RevisionRef) -> RelationInput {
    RelationInput {
        relation_id: id,
        kind,
        from: from.clone(),
        to: to.clone(),
    }
}

fn base_changeset(topics: &[Topic]) -> ChangeSet {
    let mut resources = Vec::new();
    let mut relations = Vec::new();
    for topic in topics {
        for (reference, text) in texts(topic) {
            resources.push(ResourceMutation {
                resource_id: reference.resource_id.clone(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: reference.revision_id.clone(),
                    format_id: FORMAT_ID.into(),
                    schema_id: SCHEMA_ID.into(),
                    payload: text.into_bytes(),
                },
            });
        }
        let t = topic.index;
        relations.push(relation(
            format!("rel:t{t:02}:a-depends-b"),
            RelationKind::DependsOn,
            &topic.a,
            &topic.b,
        ));
        relations.push(relation(
            format!("rel:t{t:02}:b-depends-c"),
            RelationKind::DependsOn,
            &topic.b,
            &topic.c,
        ));
        relations.push(relation(
            format!("rel:t{t:02}:a-contradicts-x"),
            RelationKind::Contradicts,
            &topic.a,
            &topic.x,
        ));
    }
    ChangeSet {
        commit_id: "commit-base-v01".into(),
        idempotency_key: "ma-graph-exercise-base-v01".into(),
        resources,
        relations,
    }
}

/// Reference of the revision that supersedes `topic.b`. Revision ids are unique
/// across the database, so they carry the resource name.
pub fn superseding_revision(topic: &Topic) -> RevisionRef {
    let resource = topic.b.resource_id.clone();
    let revision = format!("{resource}-r2");
    RevisionRef::new(resource, revision)
}

/// Supersedes `topic.b` with a new revision. The old revision stays in place, and
/// the `depends_on` edge from `a` still points at the old revision.
fn supersede_changeset(topic: &Topic) -> ChangeSet {
    let t = topic.index;
    let new_revision = superseding_revision(topic);
    let text = format!(
        "Evidence: Retention window for lot {t:02} is one hundred twenty days.\nRetention annex revision two for lot {t:02}.\n"
    );
    ChangeSet {
        commit_id: format!("commit-supersede-t{t:02}"),
        idempotency_key: format!("ma-graph-exercise-supersede-t{t:02}-v01"),
        resources: vec![ResourceMutation {
            resource_id: topic.b.resource_id.clone(),
            expected_current: Some(topic.b.clone()),
            revision: RevisionInput {
                revision_id: new_revision.revision_id.clone(),
                format_id: FORMAT_ID.into(),
                schema_id: SCHEMA_ID.into(),
                payload: text.into_bytes(),
            },
        }],
        relations: vec![relation(
            format!("rel:t{t:02}:b2-supersedes-b1"),
            RelationKind::Supersedes,
            &new_revision,
            &topic.b,
        )],
    }
}

/// Registered identity overlay. Only topics whose candidate is registered enter the
/// overlay. Proposed candidates are left out, so the provider never serves them.
fn identity_overlay(
    universe: &Universe,
    topics: &[Topic],
) -> Result<BTreeMap<NodeId, Vec<GraphEdge>>, String> {
    let mut overlay: BTreeMap<NodeId, Vec<GraphEdge>> = BTreeMap::new();
    for topic in topics.iter().filter(|topic| topic.identity_registered) {
        let a = node(universe, &topic.a)?;
        let e = node(universe, &topic.e)?;
        let t = topic.index;
        overlay.entry(a).or_default().push(GraphEdge {
            from: a,
            to: e,
            edge_id: edge_id_of(&format!("identity:t{t:02}:a-e")),
            relation: RelationType::SameEntity,
        });
        overlay.entry(e).or_default().push(GraphEdge {
            from: e,
            to: a,
            edge_id: edge_id_of(&format!("identity:t{t:02}:e-a")),
            relation: RelationType::SameEntity,
        });
    }
    Ok(overlay)
}

fn node(universe: &Universe, reference: &RevisionRef) -> Result<NodeId, String> {
    universe
        .node_of(reference)
        .ok_or_else(|| format!("{}@{} not pinned", reference.resource_id, reference.revision_id))
}

fn topic_of(universe: &Universe, node: NodeId) -> Option<usize> {
    let revision = universe.revision(node)?;
    revision.reference.resource_id.get(1..3)?.parse().ok()
}

fn describe(universe: &Universe, node: NodeId) -> String {
    universe
        .revision(node)
        .map(|rev| format!("{}@{}", rev.reference.resource_id, rev.reference.revision_id))
        .unwrap_or_else(|| format!("node {}", node.0))
}

fn whole_revision_span(payload: &[u8]) -> Result<SourceByteSpan, String> {
    SourceByteSpan::new(0, payload.len() as u32).ok_or_else(|| "revision too large for a span".to_string())
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|byte| format!("{byte:02x}")).collect()
}

fn outcome_ok(summary: &TraversalSummary, universe: &Universe) -> Value {
    json!({
        "status": format!("{:?}", summary.status),
        "visited": summary.visited.iter().map(|(node, depth)| json!({
            "ref": describe(universe, *node), "depth": depth
        })).collect::<Vec<_>>(),
        "edges_examined": summary.edges_examined,
    })
}

fn outcome(result: &Result<TraversalSummary, genesis_graph::TraversalError>, universe: &Universe) -> Value {
    match result {
        Ok(summary) => outcome_ok(summary, universe),
        Err(error) => json!({ "error": format!("{error:?}") }),
    }
}

fn resolve_node(
    lexical: &LexicalLayer,
    universe: &Universe,
    db: &Database,
    node: NodeId,
) -> Result<usize, String> {
    let revision = universe
        .revision(node)
        .ok_or_else(|| "node outside universe".to_string())?;
    let requested = first_line_span(&revision.payload).ok_or_else(|| "no evidence line".to_string())?;
    // The binding names the whole revision; the requested span is the evidence line.
    let binding = SourceBinding {
        doc_id: node.0,
        revision_id: node.0,
        content_blake3: revision.content_blake3,
        span: whole_revision_span(&revision.payload)?,
    };
    let empty = BTreeSet::new();
    let gate = DeniedResources { denied: &empty };
    let source = DbSource { db, universe };
    let bytes = lexical
        .resolve(binding, requested, &gate, &source)
        .map_err(|error| format!("{error:?}"))?;
    if bytes.starts_with(b"Evidence:") {
        Ok(bytes.len())
    } else {
        Err("resolved bytes are not the evidence line".into())
    }
}

#[derive(Default)]
struct ArmTotals {
    truth_hits: usize,
    truth_total: usize,
    acquired_outside_lexical: usize,
    decoy_reached: usize,
    cross_topic_leaks: usize,
    identity_reached_registered: usize,
    identity_reached_proposed: usize,
    exhausted: usize,
    incomplete: usize,
    edges_examined: u64,
    resolved: usize,
    resolution_failures: usize,
}

impl ArmTotals {
    fn json(&self) -> Value {
        json!({
            "truth_recall": { "hits": self.truth_hits, "total": self.truth_total,
                "ratio": self.truth_hits as f64 / self.truth_total as f64 },
            "acquired_outside_lexical_truth": self.acquired_outside_lexical,
            "decoy_reached": self.decoy_reached,
            "cross_topic_leaks": self.cross_topic_leaks,
            "identity_alias_reached_registered_topics": self.identity_reached_registered,
            "identity_alias_reached_proposed_topics": self.identity_reached_proposed,
            "status_exhausted": self.exhausted,
            "status_incomplete": self.incomplete,
            "edges_examined": self.edges_examined,
            "acquired_evidence_resolved": self.resolved,
            "acquired_evidence_resolution_failures": self.resolution_failures,
        })
    }
}

/// Runs the full exercise under `work` and returns the receipt as JSON.
pub fn run(work: &Path) -> Result<Value, String> {
    if work.exists() {
        fs::remove_dir_all(work).map_err(|error| error.to_string())?;
    }
    fs::create_dir_all(work).map_err(|error| error.to_string())?;

    let topics = fixture();
    let base_refs: Vec<RevisionRef> = topics
        .iter()
        .flat_map(|topic| texts(topic).into_iter().map(|(reference, _)| reference))
        .collect();

    // G1: the provider reads a pinned Memory Ascent database.
    let mut db = Database::open(work.join("base.sqlite")).map_err(|error| format!("{error:?}"))?;
    let base_receipt = db
        .apply_change(&base_changeset(&topics))
        .map_err(|error| format!("{error:?}"))?;
    let universe = Universe::build(&db, &base_refs)?;
    let no_denial = BTreeSet::new();
    let overlay = identity_overlay(&universe, &topics)?;
    let provider = MaProvider::new(&db, &universe, &no_denial, &overlay)?;
    let topology_pre = universe.topology_digest(&db)?;

    // G2: ordinal table. Every pinned revision maps to one node and back.
    let ordinal_roundtrip = universe
        .revisions()
        .iter()
        .all(|rev| universe.node_of(&rev.reference) == Some(rev.node));

    // G4: the Confluence GENESIS core supplies the lexical seeds.
    let lexical = LexicalLayer::build(&universe)?;

    // G3 and G4: three arms per topic.
    let mut lexical_arm = ArmTotals::default();
    let mut graph_arm = ArmTotals::default();
    let mut identity_arm = ArmTotals::default();
    let mut per_topic = Vec::new();
    let mut seed_hits_total = 0_usize;
    let mut seed_is_truth_only_a = true;

    for topic in &topics {
        let hits = lexical.search(&topic.word, LEXICAL_LIMIT)?;
        let mut seeds: Vec<NodeId> = hits.iter().map(|hit| NodeId(hit.doc_id)).collect();
        seeds.sort();
        seeds.dedup();
        seed_hits_total += seeds.len();
        let a_node = node(&universe, &topic.a)?;
        if seeds != vec![a_node] {
            seed_is_truth_only_a = false;
        }
        let lexical_set: BTreeSet<NodeId> = seeds.iter().copied().collect();
        let truth: Vec<NodeId> = topic
            .truth()
            .iter()
            .map(|reference| node(&universe, reference))
            .collect::<Result<_, _>>()?;
        let x_node = node(&universe, &topic.x)?;
        let e_node = node(&universe, &topic.e)?;

        let graph_visits = walk(&provider, &seeds, false, BUDGET).map_err(|e| format!("{e:?}"))?;
        let identity_visits = walk(&provider, &seeds, true, BUDGET).map_err(|e| format!("{e:?}"))?;

        for (arm, visited_nodes, summary) in [
            (&mut lexical_arm, lexical_set.clone(), None),
            (
                &mut graph_arm,
                graph_visits.visited.iter().map(|(n, _)| *n).collect(),
                Some(&graph_visits),
            ),
            (
                &mut identity_arm,
                identity_visits.visited.iter().map(|(n, _)| *n).collect(),
                Some(&identity_visits),
            ),
        ] {
            let visited: BTreeSet<NodeId> = visited_nodes;
            arm.truth_total += truth.len();
            arm.truth_hits += truth.iter().filter(|n| visited.contains(n)).count();
            arm.acquired_outside_lexical += visited
                .difference(&lexical_set)
                .filter(|n| truth.contains(n))
                .count();
            if visited.contains(&x_node) {
                arm.decoy_reached += 1;
            }
            arm.cross_topic_leaks += visited
                .iter()
                .filter(|n| topic_of(&universe, **n) != Some(topic.index))
                .count();
            if visited.contains(&e_node) {
                if topic.identity_registered {
                    arm.identity_reached_registered += 1;
                } else {
                    arm.identity_reached_proposed += 1;
                }
            }
            if let Some(summary) = summary {
                match summary.status {
                    genesis_graph::SearchStatus::Exhausted => arm.exhausted += 1,
                    _ => arm.incomplete += 1,
                }
                arm.edges_examined += summary.edges_examined;
            }
            for acquired in visited.difference(&lexical_set).filter(|n| truth.contains(n)) {
                match resolve_node(&lexical, &universe, &db, *acquired) {
                    Ok(_) => arm.resolved += 1,
                    Err(_) => arm.resolution_failures += 1,
                }
            }
        }

        per_topic.push(json!({
            "topic": topic.index,
            "word": topic.word,
            "identity_registered": topic.identity_registered,
            "lexical_seeds": seeds.iter().map(|n| describe(&universe, *n)).collect::<Vec<_>>(),
            "graph_visited": graph_visits.visited.iter().map(|(n, d)| json!({"ref": describe(&universe, *n), "depth": d})).collect::<Vec<_>>(),
            "identity_visited": identity_visits.visited.iter().map(|(n, d)| json!({"ref": describe(&universe, *n), "depth": d})).collect::<Vec<_>>(),
        }));
    }

    let environment_pre = provider.environment();

    // G5a: permission. A denied target truncates; a denied source fails the query.
    let topic0 = &topics[0];
    let a0 = node(&universe, &topic0.a)?;
    let c0 = node(&universe, &topic0.c)?;
    let denied_c: BTreeSet<String> = [topic0.c.resource_id.clone()].into_iter().collect();
    let denied_a: BTreeSet<String> = [topic0.a.resource_id.clone()].into_iter().collect();
    let (perm_target, perm_source, perm_resolve) = {
        let provider_c = MaProvider::new(&db, &universe, &denied_c, &overlay)?;
        let target = walk(&provider_c, &[a0], false, BUDGET);
        let provider_a = MaProvider::new(&db, &universe, &denied_a, &overlay)?;
        let source = walk(&provider_a, &[a0], false, BUDGET);
        let gate = DeniedResources { denied: &denied_c };
        let source_view = DbSource { db: &db, universe: &universe };
        let c0_rev = universe.revision(c0).ok_or("c0 missing")?;
        let binding = SourceBinding {
            doc_id: c0.0,
            revision_id: c0.0,
            content_blake3: c0_rev.content_blake3,
            span: whole_revision_span(&c0_rev.payload)?,
        };
        let requested = first_line_span(&c0_rev.payload).ok_or("no span")?;
        let resolve = lexical
            .resolve(binding, requested, &gate, &source_view)
            .map_err(|error| format!("{error:?}"));
        (outcome(&target, &universe), outcome(&source, &universe), format!("{resolve:?}"))
    };

    // G5b: restoration point taken before any supersession.
    let backup_path = work.join("pre-supersede.sqlite");
    db.create_backup(&backup_path)
        .map_err(|error| format!("{error:?}"))?;
    let visited_pre = walk(&provider, &[a0], true, BUDGET).map_err(|e| format!("{e:?}"))?;
    let pre_outcome = outcome_ok(&visited_pre, &universe);
    let payload_b1_pre = universe
        .node_of(&topic0.b)
        .and_then(|n| universe.revision(n))
        .map(|rev| rev.payload.clone())
        .ok_or("b1 missing")?;
    drop(provider);

    // G5c: supersede topic 0's middle revision.
    let supersede_receipt = db
        .apply_change(&supersede_changeset(topic0))
        .map_err(|error| format!("{error:?}"))?;
    let mut post_refs = base_refs.clone();
    post_refs.push(superseding_revision(topic0));
    let universe_post = Universe::build(&db, &post_refs)?;
    let overlay_post = identity_overlay(&universe_post, &topics)?;
    let provider_post = MaProvider::new(&db, &universe_post, &no_denial, &overlay_post)?;
    let environment_post = provider_post.environment();
    let a0_post = node(&universe_post, &topic0.a)?;
    let visited_post = walk(&provider_post, &[a0_post], true, BUDGET).map_err(|e| format!("{e:?}"))?;
    let post_outcome = outcome_ok(&visited_post, &universe_post);
    let b1_still_readable = db
        .get_revision(&topic0.b)
        .map(|rev| rev.payload == payload_b1_pre)
        .unwrap_or(false);
    let head_after = db
        .get_resource(&topic0.b.resource_id)
        .map_err(|error| format!("{error:?}"))?
        .map(|resource| resource.current_revision_id)
        .unwrap_or_default();
    let pre_result_is_stale = environment_pre.topology != environment_post.topology;
    let new_revision_reached_from_a = visited_post.visited.iter().any(|(n, _)| {
        universe_post
            .revision(*n)
            .is_some_and(|rev| rev.reference.revision_id.ends_with("-r2"))
    });
    drop(provider_post);

    // G5d: restoration. Reopen the pre-supersession backup and rebuild the same pin.
    let restored_db = Database::open(&backup_path).map_err(|error| format!("{error:?}"))?;
    let universe_restored = Universe::build(&restored_db, &base_refs)?;
    let overlay_restored = identity_overlay(&universe_restored, &topics)?;
    let provider_restored =
        MaProvider::new(&restored_db, &universe_restored, &no_denial, &overlay_restored)?;
    let environment_restored = provider_restored.environment();
    let a0_restored = node(&universe_restored, &topic0.a)?;
    let visited_restored =
        walk(&provider_restored, &[a0_restored], true, BUDGET).map_err(|e| format!("{e:?}"))?;
    let restored_outcome = outcome_ok(&visited_restored, &universe_restored);
    let restored_matches_pre = restored_outcome == pre_outcome
        && environment_restored.topology == environment_pre.topology
        && environment_restored.authority == environment_pre.authority;

    let lexical_recall = lexical_arm.truth_hits as f64 / lexical_arm.truth_total as f64;
    let graph_recall = graph_arm.truth_hits as f64 / graph_arm.truth_total as f64;
    let identity_recall = identity_arm.truth_hits as f64 / identity_arm.truth_total as f64;
    let registered = topics.iter().filter(|t| t.identity_registered).count();

    Ok(json!({
        "contract": "memory-ascent-graph.cross-organ-exercise/v01",
        "synthetic_fixture": true,
        "claim_scope": "mechanism check on a constructed corpus with known ground truth; not a measure of real-world retrieval quality",
        "core": {
            "lexical_core": "genesis-core (genesis-confluence-physical-v01/workspace)",
            "configuration_id": SUPPORTED_CONFIGURATION_ID,
        },
        "g1_g2_substrate": {
            "pinned_revisions": universe.len(),
            "relations": topics.len() * 3,
            "base_commit_id": base_receipt.commit_id,
            "base_revisions_created": base_receipt.revisions_created,
            "base_relations_created": base_receipt.relations_created,
            "ordinal_roundtrip_ok": ordinal_roundtrip,
            "topology_digest": hex(&topology_pre.0),
            "authority_digest_pre": hex(&environment_pre.authority.generation_hash.0),
            "identity_candidates": { "total": topics.len(), "registered": registered, "proposed": topics.len() - registered },
        },
        "g3_g4_arms": {
            "budget": { "edges": BUDGET.max_edges_examined, "frontier": BUDGET.max_frontier, "states": BUDGET.max_states, "depth": BUDGET.max_depth },
            "policy": "breadth-first",
            "lexical_seed_hits_total": seed_hits_total,
            "lexical_seeds_are_only_the_a_revision": seed_is_truth_only_a,
            "lexical_only": lexical_arm.json(),
            "lexical_plus_lineage": graph_arm.json(),
            "lexical_plus_lineage_plus_registered_identity": identity_arm.json(),
            "recall_summary": { "lexical": lexical_recall, "lineage": graph_recall, "lineage_plus_identity": identity_recall },
            "per_topic": per_topic,
        },
        "g5_lifecycle_and_permissions": {
            "denied_target_c0": { "traversal": perm_target },
            "denied_source_a0": { "traversal": perm_source },
            "denied_c0_resolution": perm_resolve,
            "pre_environment": { "topology": hex(&environment_pre.topology.generation_hash.0), "authority": hex(&environment_pre.authority.generation_hash.0) },
            "pre_traversal": pre_outcome,
            "supersede_commit": { "commit_id": supersede_receipt.commit_id, "revisions_created": supersede_receipt.revisions_created, "relations_created": supersede_receipt.relations_created },
            "post_environment": { "topology": hex(&environment_post.topology.generation_hash.0) },
            "post_traversal": post_outcome,
            "pre_result_flagged_stale_after_supersede": pre_result_is_stale,
            "superseding_revision_reached_from_old_pointer": new_revision_reached_from_a,
            "old_revision_payload_unchanged": b1_still_readable,
            "resource_head_after_supersede": head_after,
            "restore_from_backup": {
                "restored_matches_pre": restored_matches_pre,
                "restored_topology": hex(&environment_restored.topology.generation_hash.0),
                "restored_traversal": restored_outcome,
            },
        },
        "limits": [
            "Corpus, relations and identity candidates are synthetic and built by exercise.rs.",
            "Traversal is outgoing-only. A superseding revision is not reached from the revision it supersedes unless an incoming index exists; none is part of this provider.",
            "Identity candidates are overlay edges inside the authority digest. Proposed candidates are excluded, not down-weighted.",
            "Relations with no shared-vocabulary tag (supports, contradicts) enter as explicit Unknown tags and are rejected by the automaton.",
            "Node ordinals are generation-local. Stable identity is the resource and revision pair; ordinals change when the pinned set changes.",
            "Restoration is a reopened pre-change backup of the same database, not a Memory Ascent generation activation or rollback.",
            "Parity of the Confluence core with Frozen GENESIS is taken from the existing Confluence receipts; it is not re-run here.",
        ],
        "db_files": {
            "base": "base.sqlite",
            "pre_supersede_backup": "pre-supersede.sqlite",
        },
    }))
}
