use std::fs;
use std::path::Path;

use orraea_foundation::*;
use orraea_recall::lexical_index::{
    clear_process_cache_for_tests, search_lexical_generation_indexed,
};
use orraea_recall::organs::score_bm25f;
use orraea_recall::planner::tokenize_lower;
use orraea_recall::*;
use tempfile::TempDir;

fn setup_domain(db: &mut Database, domain: &str) -> (RequestActor, RequestActor, RequestActor) {
    db.create_domain(&DomainDefinition {
        domain_id: domain.into(),
        kind: DomainKind::ScientistNotebook,
        display_name: domain.into(),
        isolation: IsolationMode::SharedDatabase,
        policy_version: 1,
        owner_principal_id: "owner".into(),
        owner_kind: PrincipalKind::Human,
        idempotency_key: format!("dom-{domain}"),
        commit_id: format!("c-dom-{domain}"),
    })
    .unwrap();
    let owner = RequestActor {
        domain_id: domain.into(),
        principal_id: "owner".into(),
    };
    for (p, role) in [("agent", MemberRole::Editor), ("custodian", MemberRole::Custodian)] {
        db.change_membership(
            &owner,
            &MembershipChange {
                event_id: format!("ev-{domain}-{p}"),
                domain_id: domain.into(),
                principal_id: p.into(),
                principal_kind: PrincipalKind::Agent,
                role,
                scopes: vec!["notebook:read".into(), "notebook:write".into()],
                active: true,
                idempotency_key: format!("mem-{domain}-{p}"),
                commit_id: format!("c-mem-{domain}-{p}"),
            },
        )
        .unwrap();
    }
    let agent = RequestActor {
        domain_id: domain.into(),
        principal_id: "agent".into(),
    };
    let custodian = RequestActor {
        domain_id: domain.into(),
        principal_id: "custodian".into(),
    };
    (owner, agent, custodian)
}

#[allow(clippy::too_many_arguments)]
fn publish_doc(
    db: &mut Database,
    actor: &RequestActor,
    local_id: &str,
    rev: &str,
    expected_rev: Option<&str>,
    title: &str,
    body: &str,
    access: AccessTier,
    branch: Option<&str>,
    family_data: FamilyData,
    temporal: Vec<TemporalCoordinate>,
    commit_tag: &str,
) {
    db.publish(
        actor,
        &TypedChangeSet {
            commit_id: format!("c-{commit_tag}"),
            idempotency_key: format!("k-{commit_tag}"),
            records: vec![RecordMutation {
                key: RecordKey::new(&actor.domain_id, local_id),
                revision_id: format!("{local_id}-{rev}"),
                expected_current_revision_id: expected_rev.map(|e| format!("{local_id}-{e}")),
                format_id: "text/utf-8".into(),
                schema_id: "test/doc/v1".into(),
                payload: body.as_bytes().to_vec(),
                envelope: RecordEnvelope {
                    schema_version: 1,
                    lifecycle: Lifecycle::Working,
                    access_tier: access,
                    owner_principal_id: actor.principal_id.clone(),
                    branch_id: branch.map(str::to_owned),
                    title: title.into(),
                    family_data,
                    authority_evidence: None,
                    authority_rationale: None,
                },
                source_bindings: vec![],
                temporal_coordinates: temporal,
            }],
            relations: vec![],
            cross_domain_grants: vec![],
            external_references: vec![],
            legacy_mappings: vec![],
        },
    )
    .unwrap();
}

fn collab_family(author: &str) -> FamilyData {
    FamilyData::Collaborative {
        kind: CollaborativeKind::NotebookEntry,
        author_id: author.into(),
        target: None,
        review_state: None,
        checkpoint: None,
        obligation_state: None,
        due_coordinate: None,
    }
}

fn assert_bit_exact_parity(
    db: &Database,
    actor: &RequestActor,
    q: &EligibleContextQuery<'_>,
    gen_id: &str,
    entry_count: usize,
    terms: &[String],
    identities: &[String],
    max_hits: usize,
    label: &str,
) {
    let bf_entries = db.query_eligible_contextual_entries(actor, q).unwrap();
    let bf_hits = score_bm25f(&bf_entries, terms, identities, max_hits);
    let inv = search_lexical_generation_indexed(
        db,
        actor,
        q,
        gen_id,
        entry_count,
        terms,
        identities,
        max_hits,
    )
    .unwrap();

    assert_eq!(
        inv.eligible_scanned,
        bf_entries.len(),
        "[{label}] eligible_scanned mismatch"
    );
    assert_eq!(
        inv.candidates.len(),
        bf_hits.len(),
        "[{label}] candidate count mismatch"
    );
    for (i, (a, b)) in inv.candidates.iter().zip(bf_hits.iter()).enumerate() {
        assert_eq!(a.observation_id, b.observation_id, "[{label}] rank {i} entry_id");
        assert_eq!(a.key, b.key, "[{label}] rank {i} key");
        assert_eq!(a.revision_id, b.revision_id, "[{label}] rank {i} revision_id");
        assert_eq!(a.span, b.span, "[{label}] rank {i} span");
        assert_eq!(a.is_current, b.is_current, "[{label}] rank {i} is_current");
        let diff = (a.raw_score - b.raw_score).abs();
        assert!(
            diff < 1e-12,
            "[{label}] rank {i} score drift: inv={} bf={} diff={}",
            a.raw_score,
            b.raw_score,
            diff
        );
    }
}

#[test]
fn inverted_index_matches_brute_force_bm25f_bit_for_bit_across_filters() {
    let dir = TempDir::new().unwrap();
    let mut db = Database::open(dir.path().join("parity.sqlite")).unwrap();
    let (owner, agent, custodian) = setup_domain(&mut db, "lab");

    // 1. Shared, private, sealed, multi-revision, branch, temporal, and Foxglove-epistemic docs
    publish_doc(
        &mut db,
        &owner,
        "kestrel-report-01",
        "r1",
        None,
        "Kestrel II02 primary telemetry",
        "Kestrel II02 measured FF-LFM3-09 stability.\n\nSecond paragraph mentions Kestrel and Greenfield I.",
        AccessTier::DomainShared,
        Some("main"),
        collab_family("owner"),
        vec![TemporalCoordinate {
            coordinate_id: "tc1".into(),
            axis: TemporalAxis::EventValid,
            calendar_id: "gregorian".into(),
            precision: TemporalPrecision::Millisecond,
            lower_bound: Some(1_000),
            upper_bound: Some(2_000),
            value_label: Some("t1".into()),
            unknown_reason: None,
            branch_id: Some("main".into()),
            disclosure_ordinal: None,
        }],
        "doc1",
    );
    // Multi-revision doc (r1 superseded by r2)
    publish_doc(
        &mut db,
        &owner,
        "kestrel-evolving",
        "r1",
        None,
        "Kestrel old draft",
        "Legacy Kestrel token only in historical revision r1.",
        AccessTier::DomainShared,
        Some("main"),
        collab_family("owner"),
        vec![],
        "doc2-r1",
    );
    publish_doc(
        &mut db,
        &owner,
        "kestrel-evolving",
        "r2",
        Some("r1"),
        "Kestrel revised final",
        "Current revision mentions GLiNER and Kestrel II02 cleanly.",
        AccessTier::DomainShared,
        Some("main"),
        collab_family("owner"),
        vec![],
        "doc2-r2",
    );
    // Private owner doc (must NEVER leak to agent or affect agent's df/avg_dl!)
    publish_doc(
        &mut db,
        &owner,
        "owner-secret",
        "r1",
        None,
        "Kestrel private secret",
        "Kestrel II02 FF-LFM3-09 private owner-only payload.",
        AccessTier::Private,
        Some("main"),
        collab_family("owner"),
        vec![],
        "doc3",
    );
    // Sealed doc (published by custodian, visible ONLY to custodian!)
    publish_doc(
        &mut db,
        &custodian,
        "sealed-holdout",
        "r1",
        None,
        "Kestrel sealed holdout",
        "Kestrel II02 sealed confirmatory panel.",
        AccessTier::Sealed,
        Some("main"),
        collab_family("owner"),
        vec![],
        "doc4",
    );
    // Alternate branch & scientific family
    publish_doc(
        &mut db,
        &agent,
        "branch-sci-01",
        "r1",
        None,
        "ORRÆA CRYSTALLIS integration run",
        "orraea-crystallis-integration-v01 Kestrel benchmark on branch-alt.",
        AccessTier::DomainShared,
        Some("alt"),
        FamilyData::Scientific {
            kind: ScientificKind::Run,
            canonical_key: None,
            program_id: Some("orraea".into()),
            campaign_id: Some("orraea-crystallis-integration-v01".into()),
            experiment_id: None,
            attempt_id: Some("a001".into()),
            status: "completed".into(),
            source_manifest_digest: None,
            configuration_digest: None,
            result_digest: None,
            negative_reason: None,
        },
        vec![TemporalCoordinate {
            coordinate_id: "tc2".into(),
            axis: TemporalAxis::EventValid,
            calendar_id: "gregorian".into(),
            precision: TemporalPrecision::Millisecond,
            lower_bound: Some(5_000),
            upper_bound: Some(6_000),
            value_label: Some("t2".into()),
            unknown_reason: None,
            branch_id: Some("alt".into()),
            disclosure_ordinal: None,
        }],
        "doc5",
    );
    // Narrative world_truth & character_belief epistemic docs
    publish_doc(
        &mut db,
        &owner,
        "world-truth-01",
        "r1",
        None,
        "World truth Kestrel secret",
        "Kestrel true origin hidden from reader.",
        AccessTier::DomainShared,
        Some("main"),
        FamilyData::Narrative {
            kind: NarrativeKind::Canon,
            world_id: "hall".into(),
            branch_id: "main".into(),
            epistemic_layer: "world_truth".into(),
            holder_id: None,
            disclosure_chapter: Some(1),
            story_coordinate: None,
            alternate_of: None,
        },
        vec![],
        "doc6",
    );
    publish_doc(
        &mut db,
        &owner,
        "alice-belief-ch3",
        "r1",
        None,
        "Alice belief about Kestrel",
        "Alice believes Kestrel landed in chapter three.",
        AccessTier::DomainShared,
        Some("main"),
        FamilyData::Narrative {
            kind: NarrativeKind::CharacterPerspective,
            world_id: "hall".into(),
            branch_id: "main".into(),
            epistemic_layer: "character_belief".into(),
            holder_id: Some("alice".into()),
            disclosure_chapter: Some(3),
            story_coordinate: None,
            alternate_of: None,
        },
        vec![],
        "doc7",
    );
    // Tie-breaking pair: identical title and body, different local_ids
    for id in ["tie-beta", "tie-alpha"] {
        publish_doc(
            &mut db,
            &owner,
            id,
            "r1",
            None,
            "Identical tie document",
            "Exact same tiebreaker token quasar_pulse.",
            AccessTier::DomainShared,
            Some("main"),
            collab_family("owner"),
            vec![],
            id,
        );
    }

    let stats = build_domain_representations(&mut db, &owner, "p1", None, false).unwrap();
    let gen_id = &stats.lexical_generation_id;
    let ec = stats.contextual_entries;

    let base_q = |branch: Option<&'static str>,
                  fams: &'static [Family],
                  wt: bool,
                  holder: Option<&'static str>,
                  disc: Option<u64>,
                  hist: bool,
                  tmin: Option<i64>,
                  tmax: Option<i64>| EligibleContextQuery {
        domain_id: "lab",
        generation_id: Some(gen_id),
        families: fams,
        branch_id: branch,
        include_world_truth: wt,
        holder_id: holder,
        max_disclosure_ordinal: disc,
        allow_non_current: hist,
        temporal_min: tmin,
        temporal_max: tmax,
        limit: 50_000,
    };

    let q_kestrel = tokenize_lower("Kestrel II02");
    let q_legacy = tokenize_lower("Legacy Kestrel");
    let q_tie = tokenize_lower("quasar_pulse");
    let q_crys = tokenize_lower("orraea-crystallis-integration");
    let q_miss = tokenize_lower("nonexistent_xyzzy_token");

    assert_bit_exact_parity(&db, &agent, &base_q(None, &[], false, None, None, false, None, None), gen_id, ec, &q_kestrel, &[], 32, "agent-default");
    assert_bit_exact_parity(&db, &owner, &base_q(None, &[], true, None, None, false, None, None), gen_id, ec, &q_kestrel, &[], 32, "owner-world-truth");
    assert_bit_exact_parity(&db, &custodian, &base_q(None, &[], true, None, None, false, None, None), gen_id, ec, &q_kestrel, &[], 32, "custodian-sealed");
    assert_bit_exact_parity(&db, &agent, &base_q(Some("alt"), &[], false, None, None, false, None, None), gen_id, ec, &q_crys, &[], 32, "branch-alt");
    assert_bit_exact_parity(&db, &agent, &base_q(None, &[Family::Scientific], false, None, None, false, None, None), gen_id, ec, &q_kestrel, &[], 32, "family-scientific");
    assert_bit_exact_parity(&db, &agent, &base_q(None, &[], false, None, None, true, None, None), gen_id, ec, &q_legacy, &[], 32, "allow-historical");
    assert_bit_exact_parity(&db, &agent, &base_q(None, &[], false, Some("alice"), Some(3), false, None, None), gen_id, ec, &q_kestrel, &[], 32, "holder-alice-ch3");
    assert_bit_exact_parity(&db, &agent, &base_q(None, &[], false, Some("alice"), Some(2), false, None, None), gen_id, ec, &q_kestrel, &[], 32, "holder-alice-ch2-excluded");
    assert_bit_exact_parity(&db, &agent, &base_q(None, &[], false, None, None, false, Some(4_000), Some(7_000)), gen_id, ec, &q_kestrel, &[], 32, "temporal-window");
    assert_bit_exact_parity(&db, &agent, &base_q(None, &[], false, None, None, false, None, None), gen_id, ec, &q_tie, &[], 32, "tie-breaking");
    assert_bit_exact_parity(&db, &agent, &base_q(None, &[], false, None, None, false, None, None), gen_id, ec, &q_kestrel, &["FF-LFM3-09".into()], 32, "with-identities");
    assert_bit_exact_parity(&db, &agent, &base_q(None, &[], false, None, None, false, None, None), gen_id, ec, &q_miss, &[], 32, "zero-hit");
    assert_bit_exact_parity(&db, &agent, &base_q(None, &[], false, None, None, false, None, None), gen_id, ec, &[], &[], 5, "empty-terms");
}

#[test]
fn live_acl_revocation_and_revision_update_invalidate_cache_immediately() {
    let dir = TempDir::new().unwrap();
    let db_path = dir.path().join("acl_live.sqlite");
    let mut db1 = Database::open(&db_path).unwrap();
    let (owner, agent, _) = setup_domain(&mut db1, "sec");

    publish_doc(
        &mut db1,
        &owner,
        "shared-note",
        "r1",
        None,
        "Zephyr orbital telemetry",
        "Zephyr orbital telemetry shared initially.",
        AccessTier::DomainShared,
        None,
        collab_family("owner"),
        vec![],
        "s1",
    );
    publish_doc(
        &mut db1,
        &owner,
        "other-note",
        "r1",
        None,
        "Zephyr secondary anchor",
        "Zephyr secondary anchor stays visible.",
        AccessTier::DomainShared,
        None,
        collab_family("owner"),
        vec![],
        "s2",
    );
    let stats = build_domain_representations(&mut db1, &owner, "s1", None, false).unwrap();

    let mut req = RecallRequest::simple("sec", "Zephyr");
    req.budgets.enable_numerical = false;
    req.budgets.enable_graph = false;
    req.budgets.enable_temporal = false;
    req.budgets.allow_raw_fallback = false;

    // 1. Warm cache on db1: agent sees both notes.
    let p1 = execute_recall(&db1, &agent, &req, None, None).unwrap();
    assert_eq!(p1.ranked_candidates.len(), 2);

    // 2. Same-connection revocation (changes local_changes, NOT PRAGMA data_version!):
    //    owner revises shared-note to Private on the SAME db1 connection.
    publish_doc(
        &mut db1,
        &owner,
        "shared-note",
        "r2",
        Some("r1"),
        "Zephyr orbital telemetry",
        "Zephyr now private.",
        AccessTier::Private,
        None,
        collab_family("owner"),
        vec![],
        "s3",
    );
    let p2 = execute_recall(&db1, &agent, &req, None, None).unwrap();
    assert_eq!(p2.ranked_candidates.len(), 1);
    assert_eq!(p2.ranked_candidates[0].key.local_id, "other-note");

    // Verify exact parity against brute force after same-connection revocation.
    let q = EligibleContextQuery {
        domain_id: "sec",
        generation_id: Some(&stats.lexical_generation_id),
        families: &[],
        branch_id: None,
        include_world_truth: false,
        holder_id: None,
        max_disclosure_ordinal: None,
        allow_non_current: false,
        temporal_min: None,
        temporal_max: None,
        limit: 50_000,
    };
    assert_bit_exact_parity(
        &db1,
        &agent,
        &q,
        &stats.lexical_generation_id,
        stats.contextual_entries,
        &tokenize_lower("Zephyr"),
        &[],
        32,
        "after-same-conn-revocation",
    );

    // 3. Cross-connection revocation (changes PRAGMA data_version on db1!):
    //    db2 revises other-note to Private.
    let mut db2 = Database::open(&db_path).unwrap();
    publish_doc(
        &mut db2,
        &owner,
        "other-note",
        "r2",
        Some("r1"),
        "Zephyr secondary anchor",
        "Zephyr secondary now private too.",
        AccessTier::Private,
        None,
        collab_family("owner"),
        vec![],
        "s4",
    );
    let p3 = execute_recall(&db1, &agent, &req, None, None).unwrap();
    assert!(
        p3.ranked_candidates.is_empty(),
        "cross-connection revocation must invalidate cached bitset immediately"
    );
}

#[test]
fn compound_hyphen_and_underscore_tokens_match_prefixes_and_exact_ids() {
    let dir = TempDir::new().unwrap();
    let mut db = Database::open(dir.path().join("compound.sqlite")).unwrap();
    let (owner, agent, _) = setup_domain(&mut db, "cmp");

    publish_doc(
        &mut db,
        &owner,
        "orraea-crystallis-integration-v01",
        "r1",
        None,
        "ORRÆA x CRYSTALLIS Integration Run",
        "Campaign orraea-crystallis-integration-v01 completed.",
        AccessTier::DomainShared,
        None,
        collab_family("owner"),
        vec![],
        "c1",
    );
    publish_doc(
        &mut db,
        &owner,
        "greenfield-chimera-engineering-first-directive-v01",
        "r1",
        None,
        "GREENFIELD Chimera Owner scope correction",
        "Document greenfield-chimera-engineering-first-directive-v01.",
        AccessTier::DomainShared,
        None,
        collab_family("owner"),
        vec![],
        "c2",
    );
    publish_doc(
        &mut db,
        &owner,
        "ff-lfm3-09-report",
        "r1",
        None,
        "FF-LFM3-09 qualification",
        "Exact FF-LFM3-09 compound identifier.",
        AccessTier::DomainShared,
        None,
        collab_family("owner"),
        vec![],
        "c3",
    );
    build_domain_representations(&mut db, &owner, "c1", None, false).unwrap();

    for (query, expected_id) in [
        ("orraea-crystallis-integration", "orraea-crystallis-integration-v01"),
        (
            "greenfield-chimera-engineering-first-directive",
            "greenfield-chimera-engineering-first-directive-v01",
        ),
        ("FF-LFM3-09", "ff-lfm3-09-report"),
    ] {
        let mut req = RecallRequest::simple("cmp", query);
        req.budgets.enable_numerical = false;
        req.budgets.enable_graph = false;
        req.budgets.enable_temporal = false;
        req.budgets.allow_raw_fallback = false;
        let pkt = execute_recall(&db, &agent, &req, None, None).unwrap();
        assert!(
            !pkt.ranked_candidates.is_empty(),
            "expected hit for compound query {query}"
        );
        assert_eq!(
            pkt.ranked_candidates[0].key.local_id, expected_id,
            "top hit mismatch for {query}"
        );
    }
}

#[test]
fn binary_sidecar_roundtrip_integrity_and_corruption_fallback() {
    let dir = TempDir::new().unwrap();
    let db_path = dir.path().join("sidecar.sqlite");
    let mut db = Database::open(&db_path).unwrap();
    let (owner, agent, _) = setup_domain(&mut db, "sc");

    // Publish 270 docs (>= MIN_DOCS_FOR_SIDECAR = 256) so sidecar persistence activates.
    for i in 0..270 {
        let body = if i % 15 == 0 {
            format!("Doc {i} contains pulsar_beacon and Kestrel-II02 harmonic {i}.")
        } else {
            format!("Doc {i} routine background log entry number {i}.")
        };
        publish_doc(
            &mut db,
            &owner,
            &format!("doc-{i:03}"),
            "r1",
            None,
            &format!("Title {i:03}"),
            &body,
            AccessTier::DomainShared,
            None,
            collab_family("owner"),
            vec![],
            &format!("sc-{i}"),
        );
    }
    let stats = build_domain_representations(&mut db, &owner, "sc1", None, false).unwrap();
    assert!(stats.contextual_entries >= 270);

    let q = EligibleContextQuery {
        domain_id: "sc",
        generation_id: Some(&stats.lexical_generation_id),
        families: &[],
        branch_id: None,
        include_world_truth: false,
        holder_id: None,
        max_disclosure_ordinal: None,
        allow_non_current: false,
        temporal_min: None,
        temporal_max: None,
        limit: 50_000,
    };
    let terms = tokenize_lower("pulsar_beacon Kestrel-II02");

    // 1. First call builds index and writes sidecar file.
    assert_bit_exact_parity(
        &db,
        &agent,
        &q,
        &stats.lexical_generation_id,
        stats.contextual_entries,
        &terms,
        &[],
        32,
        "initial-build",
    );
    let cache_dir = dir.path().join(".orraenix-lex-cache");
    let sidecars: Vec<_> = fs::read_dir(&cache_dir)
        .unwrap()
        .filter_map(Result::ok)
        .map(|e| e.path())
        .filter(|p| p.extension().and_then(|s| s.to_str()) == Some("lexidx"))
        .collect();
    assert_eq!(sidecars.len(), 1, "expected 1 sidecar file in {cache_dir:?}");

    // 2. Clear RAM cache -> loads directly from binary sidecar -> must match brute force bit-for-bit.
    clear_process_cache_for_tests();
    assert_bit_exact_parity(
        &db,
        &agent,
        &q,
        &stats.lexical_generation_id,
        stats.contextual_entries,
        &terms,
        &[],
        32,
        "sidecar-reload",
    );

    // 3. Corrupt 1 byte inside sidecar -> SHA-256 check rejects it -> transparent SQLite rebuild -> exact parity!
    let sc_file: &Path = &sidecars[0];
    let mut bytes = fs::read(sc_file).unwrap();
    let mid = bytes.len() / 2;
    bytes[mid] ^= 0xFF;
    fs::write(sc_file, &bytes).unwrap();

    clear_process_cache_for_tests();
    assert_bit_exact_parity(
        &db,
        &agent,
        &q,
        &stats.lexical_generation_id,
        stats.contextual_entries,
        &terms,
        &[],
        32,
        "corrupted-sidecar-fallback",
    );
}

#[test]
fn lazy_weaver_preserves_exact_budget_dropped_count_and_continuation() {
    let dir = TempDir::new().unwrap();
    let mut db = Database::open(dir.path().join("weaver_lazy.sqlite")).unwrap();
    let (owner, agent, _) = setup_domain(&mut db, "wv");

    for i in 0..16 {
        let body = format!(
            "Document {i:02} discusses quantum_lattice convergence and detail payload {}",
            "alpha ".repeat(120)
        );
        publish_doc(
            &mut db,
            &owner,
            &format!("wv-{i:02}"),
            "r1",
            None,
            &format!("Lattice study {i:02}"),
            &body,
            AccessTier::DomainShared,
            None,
            collab_family("owner"),
            vec![],
            &format!("wv-{i}"),
        );
    }
    build_domain_representations(&mut db, &owner, "wv1", None, false).unwrap();

    let mut req = RecallRequest::simple("wv", "quantum_lattice");
    req.budgets.enable_numerical = false;
    req.budgets.enable_graph = false;
    req.budgets.enable_temporal = false;
    req.output_budget.max_items = 3;
    req.output_budget.max_bytes = 7_000;

    let page1 = execute_recall(&db, &agent, &req, None, None).unwrap();
    assert_eq!(page1.context_blocks.len(), 3);
    assert_eq!(page1.source_handles.len(), 3);
    assert_eq!(page1.completeness, RecallCompleteness::PartialBudgetExhausted);
    assert_eq!(page1.stage_metrics.context_constructed, 16);
    assert_eq!(page1.stage_metrics.final_delivered, 3);
    assert!(
        page1
            .warnings
            .iter()
            .any(|w| w.contains("13 authorized context block(s) deferred")),
        "expected exact deferred count warning, got {:?}",
        page1.warnings
    );
    let cont = page1.continuation.clone().expect("expected continuation token");
    assert_eq!(cont.cursor_offset, 3);

    req.continuation = Some(cont);
    let page2 = execute_recall(&db, &agent, &req, None, None).unwrap();
    assert_eq!(page2.context_blocks.len(), 3);
    let ids1: Vec<_> = page1.context_blocks.iter().map(|b| &b.key.local_id).collect();
    let ids2: Vec<_> = page2.context_blocks.iter().map(|b| &b.key.local_id).collect();
    for id in &ids2 {
        assert!(!ids1.contains(id), "page2 overlapped page1 on {id}");
    }
}
