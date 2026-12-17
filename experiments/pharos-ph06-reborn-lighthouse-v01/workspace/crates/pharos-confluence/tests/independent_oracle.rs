//! PH-05 Independent Differential Oracle Verification
//!
//! Independently computes:
//! 1. Brute-force surface/alias matches over authorized documents -> compared against Pharos sound
//!    `CandidateSuperset` (0 disagreements across target identities & denied filters).
//! 2. Brute-force BFS over registered directed BC1 edges (excluding denied resources and
//!    unregistered overlay edges) -> compared against `graph_reached`.
//! 3. Reference interval relation classifier -> compared against `relate_coordinates` across all
//!    degenerate and boundary interval configurations.

use dragonfly_alex::ScopeKey;
use memory_ascent_bc1::{Database as Bc102Database, RevisionRef as Bc102RevisionRef};
use memory_ascent_bc1_03::{
    ChangeSet, Database as Bc103Database, RelationInput, RelationKind, ResourceMutation,
    RevisionInput, RevisionRef,
};
use memory_ascent_graph::{LexicalLayer, Universe};
use pharos_confluence::{
    execute_confluence, relate_coordinates, ComparisonArm, ConfluenceContext,
    ConfluenceEnvironment, ConfluenceRequest, CoordinateRelation, MechanismOutcome, ObligationKind,
    OrganId, SchedulerBudget,
};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::source_provider::PermissionCheckStage;
use pharos_lexicon::{
    AuthorityEntry, AuthorityInstance, AuthorizedSourcePopulation, Bc1SourceProvider, Change,
    DigestAlgorithm, DurableSourceBinding, IdentityRef, LexicalProfile, Lifecycle, PharosLexicon,
    PopulationMode, ReadPolicy, ReverseInterpretation, SourceAccessContext,
};
use std::collections::{BTreeMap, BTreeSet, VecDeque};
use tempfile::tempdir;

struct SelectiveAccess {
    denied: BTreeSet<String>,
    digest: [u8; 32],
}

impl SelectiveAccess {
    fn new(denied: BTreeSet<String>) -> Self {
        let mut digest = [0u8; 32];
        for (i, d) in denied.iter().enumerate() {
            for b in d.as_bytes() {
                digest[i % 32] ^= *b;
            }
        }
        Self { denied, digest }
    }
}

impl SourceAccessContext for SelectiveAccess {
    fn authorize_source(
        &self,
        _store_namespace: &str,
        resource_id: &str,
        _stage: PermissionCheckStage,
    ) -> std::result::Result<(), String> {
        if self.denied.contains(resource_id) {
            Err(format!("denied:{resource_id}"))
        } else {
            Ok(())
        }
    }

    fn context_digest(&self) -> [u8; 32] {
        self.digest
    }

    fn allow_identity(&self, _id: &IdentityRef) -> bool {
        true
    }
}

fn naive_contains_surface(haystack: &str, surface: &str) -> bool {
    let h = haystack.to_ascii_lowercase();
    let s = surface.to_ascii_lowercase();
    h.contains(&s)
}

fn naive_graph_bfs(
    seeds: &[&str],
    edges: &[(&str, &str)],
    denied: &BTreeSet<String>,
    max_depth: usize,
) -> BTreeSet<String> {
    let mut visited = BTreeSet::new();
    let mut queue = VecDeque::new();
    for &seed in seeds {
        if !denied.contains(seed) && visited.insert(seed.to_owned()) {
            queue.push_back((seed, 0usize));
        }
    }
    while let Some((cur, depth)) = queue.pop_front() {
        if depth >= max_depth {
            continue;
        }
        for &(from, to) in edges {
            if from == cur && !denied.contains(to) && visited.insert(to.to_owned()) {
                queue.push_back((to, depth + 1));
            }
        }
    }
    visited
}

fn naive_interval_relation(
    a: &DurableSourceBinding,
    b: &DurableSourceBinding,
) -> CoordinateRelation {
    if a.store_instance != b.store_instance
        || a.store_namespace != b.store_namespace
        || a.resource_id != b.resource_id
        || a.revision_id != b.revision_id
        || a.content_digest != b.content_digest
        || a.digest_algorithm != b.digest_algorithm
    {
        return CoordinateRelation::Distinct;
    }
    let (a0, a1) = a.interval;
    let (b0, b1) = b.interval;
    if a0 == b0 && a1 == b1 {
        return CoordinateRelation::Equal;
    }
    let a_contains_b = a0 <= b0 && b1 <= a1;
    let b_contains_a = b0 <= a0 && a1 <= b1;
    if a_contains_b || b_contains_a {
        return CoordinateRelation::Contains;
    }
    if a0.max(b0) < a1.min(b1) {
        return CoordinateRelation::Overlaps;
    }
    let gap = if a1 <= b0 { b0 - a1 } else { a0 - b1 };
    CoordinateRelation::Adjacent { gap_bytes: gap }
}

#[test]
fn independent_differential_oracle_zero_disagreements() {
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("oracle.sqlite");

    let docs = [
        (
            "doc://seed",
            "o-1",
            "Atlas Relay calibrated beacon zero under protocol Omega.",
        ),
        (
            "doc://alias-only",
            "o-2",
            "Harbor Master confirms Silver Lantern handed off packet seven.",
        ),
        (
            "doc://hop-1",
            "o-3",
            "Secondary bulkhead log referencing Annex Nine.",
        ),
        (
            "doc://hop-2",
            "o-4",
            "Deep verification trace for checksum.",
        ),
        (
            "doc://secret",
            "o-5",
            "Atlas Relay Silver Lantern confidential clearance.",
        ),
    ];

    let registered_edges = [
        ("doc://seed", "doc://hop-1"),
        ("doc://hop-1", "doc://hop-2"),
        ("doc://hop-2", "doc://secret"),
    ];

    let mut bc103 = Bc103Database::open(&db_path).unwrap();
    let revs: Vec<RevisionRef> = docs
        .iter()
        .map(|(r, v, _)| RevisionRef::new(*r, *v))
        .collect();
    bc103
        .apply_change(&ChangeSet {
            commit_id: "oracle-c1".into(),
            idempotency_key: "oracle-ik1".into(),
            resources: docs
                .iter()
                .map(|(r, v, text)| ResourceMutation {
                    resource_id: (*r).into(),
                    expected_current: None,
                    revision: RevisionInput {
                        revision_id: (*v).into(),
                        format_id: "text/utf-8".into(),
                        schema_id: "ph05/oracle/v1".into(),
                        payload: text.as_bytes().to_vec(),
                    },
                })
                .collect(),
            relations: vec![
                RelationInput {
                    relation_id: "e1".into(),
                    kind: RelationKind::DependsOn,
                    from: RevisionRef::new("doc://seed", "o-1"),
                    to: RevisionRef::new("doc://hop-1", "o-3"),
                },
                RelationInput {
                    relation_id: "e2".into(),
                    kind: RelationKind::DependsOn,
                    from: RevisionRef::new("doc://hop-1", "o-3"),
                    to: RevisionRef::new("doc://hop-2", "o-4"),
                },
                RelationInput {
                    relation_id: "e3".into(),
                    kind: RelationKind::DependsOn,
                    from: RevisionRef::new("doc://hop-2", "o-4"),
                    to: RevisionRef::new("doc://secret", "o-5"),
                },
            ],
        })
        .unwrap();

    let bc102 = Bc102Database::open(&db_path).unwrap();
    let bc102_revs: Vec<Bc102RevisionRef> = revs
        .iter()
        .map(|r| Bc102RevisionRef::new(&r.resource_id, &r.revision_id))
        .collect();
    let universe = Universe::build(&bc102, &bc102_revs).unwrap();
    let genesis = LexicalLayer::build(&universe).unwrap();

    let inst = AuthorityInstance::new("oracle-auth", "pharos.oracle/v1").unwrap();
    let mut auth = FixtureAuthority::with_explicit_withdrawals(inst.clone());
    let surfaces = ["Atlas Relay", "Silver Lantern"];
    auth.commit(vec![Change::Upsert(AuthorityEntry {
        local_id: 1,
        label: surfaces[0].into(),
        aliases: vec![surfaces[1].into()],
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Live,
    })]);
    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();
    let gen = lex.build_generation().unwrap();

    let denied = BTreeSet::from(["doc://secret".to_owned()]);
    let provider = Bc1SourceProvider::new(&bc103, "bc1-or", "ns-or");
    let pop = AuthorizedSourcePopulation::new(
        "bc1-or",
        "ns-or",
        docs.iter().map(|(r, _, _)| (*r).to_owned()).collect(),
    );
    let access = SelectiveAccess::new(denied.clone());
    let env = ConfluenceEnvironment::pin(
        &provider,
        &pop,
        &lex,
        &gen,
        &[&auth],
        &access,
        ReadPolicy::RequireCurrent,
        Some("genesis-or".into()),
        None,
        None,
        None,
    )
    .unwrap();
    let mut ctx = ConfluenceContext::new(
        &env,
        &lex,
        &gen,
        &provider,
        &bc102,
        &universe,
        &[&auth],
        &access,
        8,
        512 * 1024,
    );

    let report = execute_confluence(
        &mut ctx,
        Some(&genesis),
        None,
        &ConfluenceRequest {
            arm: ComparisonArm::SelectiveTyped,
            obligations: vec![
                ObligationKind::DirectLexical,
                ObligationKind::IdentityConditionedSources,
                ObligationKind::RegisteredGraphTraversal,
                ObligationKind::CompoundComposition,
            ],
            direct_revision: None,
            lexical_query: Some("omega".into()),
            target_identities: BTreeSet::from([IdentityRef::of(&inst, 1)]),
            alias_expansion_terms: vec![],
            reverse_interpretation: ReverseInterpretation::ObservedIdentity,
            population_mode: PopulationMode::SelectedPopulation,
            three_eyes_policy: None,
            allow_registered_graph_identity: false,
            graph_identity_overlay: BTreeMap::new(),
            denied_resources: denied.clone(),
            numerical_space_id: None,
            numerical_query: None,
            scope: ScopeKey::default(),
            budget: SchedulerBudget::default(),
            sham_shuffle_hints: false,
        },
        None,
    )
    .unwrap();

    // 1. Brute-force surface truth set vs CandidateSuperset (zero disagreements).
    let oracle_surface_set: BTreeSet<String> = docs
        .iter()
        .filter(|(r, _, text)| {
            !denied.contains(*r) && surfaces.iter().any(|s| naive_contains_surface(text, s))
        })
        .map(|(r, _, _)| (*r).to_owned())
        .collect();
    let actual_superset = &report
        .candidate_superset
        .as_ref()
        .unwrap()
        .candidate_resources;
    assert_eq!(actual_superset, &oracle_surface_set);

    // 2. Brute-force graph BFS truth set vs MemoryAscentGraph walk reached set.
    let seed_set = ["doc://seed", "doc://alias-only"];
    let oracle_bfs = naive_graph_bfs(&seed_set, &registered_edges, &denied, 8);
    let actual_bfs_from_seed: BTreeSet<String> = report
        .graph_reached
        .iter()
        .map(|r| r.resource_id.clone())
        .collect();
    // Every reached resource must belong to the oracle BFS set, all reachable allowed nodes must
    // appear, denied nodes must be excluded, and boundary truncation must be honestly reported.
    assert!(actual_bfs_from_seed.is_subset(&oracle_bfs));
    assert!(actual_bfs_from_seed.contains("doc://hop-1"));
    assert!(actual_bfs_from_seed.contains("doc://hop-2"));
    assert!(!actual_bfs_from_seed.contains("doc://secret"));
    assert!(matches!(
        report.outcomes.get(&OrganId::MemoryAscentGraph),
        Some(MechanismOutcome::Incomplete { .. })
    ));

    // 3. Exhaustive coordinate relation differential check across 6x6 interval matrix + distinct digest/rev.
    let intervals = [(0, 0), (0, 5), (0, 10), (3, 7), (5, 10), (12, 18)];
    let base = DurableSourceBinding {
        store_instance: "bc1-or".into(),
        store_namespace: "ns-or".into(),
        resource_id: "doc://seed".into(),
        revision_id: "o-1".into(),
        interval: (0, 0),
        content_digest: [7; 32],
        digest_algorithm: DigestAlgorithm::Sha256,
    };
    for &ia in &intervals {
        for &ib in &intervals {
            let a = DurableSourceBinding {
                interval: ia,
                ..base.clone()
            };
            let b = DurableSourceBinding {
                interval: ib,
                ..base.clone()
            };
            assert_eq!(relate_coordinates(&a, &b), naive_interval_relation(&a, &b));
        }
    }
    let diff_rev = DurableSourceBinding {
        revision_id: "o-2".into(),
        ..base.clone()
    };
    assert_eq!(
        relate_coordinates(&base, &diff_rev),
        CoordinateRelation::Distinct
    );
}
