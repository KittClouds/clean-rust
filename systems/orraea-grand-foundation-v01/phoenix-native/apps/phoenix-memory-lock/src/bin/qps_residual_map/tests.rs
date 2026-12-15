use serde_json::json;

use super::*;

fn workload() -> Workload {
    serde_json::from_value(json!({
        "contract":"phoenix.qps.residual-workload/v1", "snapshot":"test", "kind":"fixture",
        "depths":[1,2,32,160], "primary_depth":2, "item_budget":2, "byte_budget":40,
        "shortlist_cap":4,
        "passages":[
            {"id":10,"locator":{"source":"one","version":"v1","start_byte":100},"text":"cobalt café", "attachment_bytes":20},
            {"id":20,"locator":{"source":"two","version":"v2","session":"b","start_byte":0},"text":"cobalt decoy", "attachment_bytes":0},
            {"id":30,"locator":{"source":"three","version":"v1","start_byte":0},"text":"topaz alternate", "attachment_bytes":0}
        ],
        "queries":[{"id":"q","family":"f","text":"cobalt","shape":"transition"}]
    })).unwrap()
}

fn gold() -> Witnesses {
    serde_json::from_value(json!({
        "contract":"phoenix.qps.residual-witnesses/v1", "snapshot":"test", "adjudication_ref":"fixture",
        "judgments":[{"query_id":"q","outcome":"supported","alternatives":[[{"passage_id":10,"start_byte":107,"end_byte":112,"requires_attachment":true}]],"semantic_foils":[{"passage_id":20,"kind":"wrong_state"}]}]
    })).unwrap()
}

fn corpus(w: &Workload) -> Corpus<'_> {
    w.passages.iter().map(|p| (p.id, p)).collect()
}

#[test]
fn qps_actual_depths_keep_same_menus_and_repeat_byte_identically() {
    let w = workload();
    let j = gold();
    let run = || evaluate(&w, &j, "work".into(), "gold".into()).unwrap();
    let r = run();
    assert_eq!(r.decision, "INSUFFICIENT_EVIDENCE");
    assert_eq!(r.counts_by_depth[&2].packing, 1);
    for d in &r.cases[0].depths {
        assert!(d.returned_menu.len() <= d.requested_depth);
        for arm in [
            &d.qps,
            &d.bm25f,
            &d.runtime_rules,
            &d.development_rules_diagnostic_only,
        ] {
            let mut a = arm.order.clone();
            let mut b = d.returned_menu.clone();
            a.sort_unstable();
            b.sort_unstable();
            assert_eq!(a, b);
        }
    }
    assert_eq!(
        serde_json::to_vec(&r).unwrap(),
        serde_json::to_vec(&run()).unwrap()
    );
}

#[test]
fn one_over_limit_query_preserves_gold_and_does_not_abort_the_following_query() {
    let mut w = workload();
    let mut g = gold();
    w.depths = vec![24, 32];
    w.primary_depth = 32;
    w.queries[0].text = ["cobalt"; 32].join(" ");
    let span = g.judgments[0].alternatives[0][0];
    w.queries.insert(
        0,
        Query {
            id: "over-limit".into(),
            family: "bound".into(),
            text: ["cobalt"; 33].join(" "),
            shape: Shape::Transition,
            hints: Default::default(),
        },
    );
    g.judgments.push(Judgment {
        query_id: "over-limit".into(),
        outcome: Outcome::ExplicitNegative,
        alternatives: vec![vec![span]],
        semantic_foils: vec![],
    });

    let r = evaluate(&w, &g, "work".into(), "gold".into()).unwrap();
    assert_eq!(r.cases.len(), 2);
    assert_eq!(
        r.cases[0].admission,
        Admission::QueryRejected {
            reason: AdmissionRejection::QueryTooLarge
        }
    );
    assert!(r.cases[0].outcome == Outcome::ExplicitNegative);
    assert_eq!(
        r.cases[0].witness_alternatives[0][0].passage_id,
        span.passage_id
    );
    assert!(r.cases[0].depths.is_empty());
    assert_eq!(r.cases[1].admission, Admission::Admitted);
    assert_eq!(r.cases[1].depths.len(), 2);
    for count in r
        .counts_by_depth
        .values()
        .chain(r.primary_counts_by_shape.values())
    {
        assert_eq!(count.queries, 2);
        assert_eq!(count.answerable, 2);
        assert_eq!(count.admitted_queries, 1);
        assert_eq!(count.admitted_answerable, 1);
        assert_eq!(count.query_rejected, 1);
        assert_eq!(count.discovery, 0);
    }
    assert_eq!(r.primary_family_counts.total, 2);
    assert_eq!(r.primary_family_counts.with_answerable, 2);
    assert_eq!(r.primary_family_counts.with_admitted, 1);
    assert_eq!(r.primary_family_counts.with_admitted_answerable, 1);
    assert_eq!(r.primary_family_counts.with_query_rejected, 1);
    assert_eq!(
        serde_json::to_value(r).unwrap()["cases"][0]["admission"],
        json!({"status":"query_rejected", "reason":"query_too_large"})
    );
}

#[test]
fn all_rejected_queries_emit_zero_admitted_denominators_at_every_depth() {
    let mut w = workload();
    let g = gold();
    w.queries[0].text = "...?".into();
    let r = evaluate(&w, &g, "work".into(), "gold".into()).unwrap();
    assert_eq!(
        r.cases[0].admission,
        Admission::QueryRejected {
            reason: AdmissionRejection::EmptyQuery
        }
    );
    assert_eq!(r.counts_by_depth.len(), w.depths.len());
    for c in r.counts_by_depth.values() {
        assert_eq!((c.queries, c.query_rejected, c.admitted_queries), (1, 1, 0));
        assert_eq!(c.qps.sufficient_claims, 0);
        assert_eq!(c.qps.false_sufficiency, 0);
    }
}

#[test]
fn discovery_item_limit_selection_and_packing_are_distinct() {
    let mut w = workload();
    let g = gold();
    let j = &g.judgments[0];
    let q = &w.queries[0];
    let c = corpus(&w);
    assert_eq!(
        arm(&[20], j, q, &c, &w, false, false).class,
        Failure::Discovery
    );
    assert_eq!(
        arm(&[10, 20], j, q, &c, &w, true, true).class,
        Failure::Packing
    );
    assert_eq!(minimum_bytes(j, &[10, 20], &c, 1), Some(32));
    assert_eq!(
        arm(&[10, 20], j, q, &c, &w, true, false).class,
        Failure::ContextCannotFit
    );
    drop(c);
    w.item_budget = 1;
    let q = &w.queries[0];
    let c = corpus(&w);
    assert_eq!(
        arm(&[20, 10], j, q, &c, &w, true, true).class,
        Failure::Selection
    );
    assert_eq!(
        arm(&[10, 20], j, q, &c, &w, true, true).class,
        Failure::Complete
    );
}

#[test]
fn ideal_ceiling_considers_alternatives_and_charges_same_passage_once() {
    let w = workload();
    let mut g = gold();
    let j = &mut g.judgments[0];
    j.alternatives[0].push(Witness {
        passage_id: 10,
        start_byte: 100,
        end_byte: 106,
        requires_attachment: false,
    });
    j.alternatives.push(vec![Witness {
        passage_id: 30,
        start_byte: 0,
        end_byte: 6,
        requires_attachment: false,
    }]);
    let c = corpus(&w);
    assert_eq!(minimum_bytes(j, &[10, 20], &c, 1), Some(32));
    assert_eq!(minimum_bytes(j, &[10, 20, 30], &c, 1), Some(15));
    assert_eq!(minimum_bytes(j, &[10, 20, 30], &c, 0), None);
}

#[test]
fn insufficient_is_not_negative_and_wrong_attachment_can_trigger_false_sufficiency() {
    let mut w = workload();
    let mut j = gold().judgments.remove(0);
    j.outcome = Outcome::Insufficient;
    j.alternatives.clear();
    let p = &mut w.passages[0];
    p.runtime.entities = vec!["project".into()];
    p.runtime.validity = Some(Validity {
        from_ms: 1,
        to_ms: Some(5),
    });
    let q = &mut w.queries[0];
    q.shape = Shape::SingleState;
    q.hints.entity = Some("project".into());
    q.hints.as_of_ms = Some(4);
    let a = arm(&[10], &j, &w.queries[0], &corpus(&w), &w, false, false);
    assert_eq!(a.class, Failure::InsufficientInSnapshot);
    assert!(a.false_sufficiency);
    w.queries[0].hints.as_of_ms = Some(5);
    let a = arm(&[10], &j, &w.queries[0], &corpus(&w), &w, false, false);
    assert!(!a.sufficient_claim);
}

#[test]
fn rejects_non_boundary_span_mixed_snapshot_and_missing_custody() {
    let mut w = workload();
    let mut g = gold();
    assert!(validate(&w, &g).is_ok());
    g.judgments[0].alternatives[0][0].end_byte = 111;
    assert!(validate(&w, &g).is_err());
    let mut g = gold();
    g.snapshot = "elsewhere".into();
    assert!(validate(&w, &g).is_err());
    w.kind = Kind::Authorized;
    assert!(validate(&w, &gold()).is_err());
}

#[test]
fn shortlist_residual_is_withdrawn_when_development_metadata_rescues_it() {
    let mut w = workload();
    let g = gold();
    w.item_budget = 1;
    w.passages[1].text = "cobalt cobalt cobalt cobalt".into();
    w.queries[0].hints.entity = Some("subject".into());
    let r = evaluate(&w, &g, "work".into(), "gold".into()).unwrap();
    let d = &r.cases[0].depths[1];
    assert_eq!(d.runtime_rules.class, Failure::Selection);
    assert!(d.affordable_semantic_residual);
    w.passages[0].development.entities = vec!["subject".into()];
    let r = evaluate(&w, &g, "work".into(), "gold".into()).unwrap();
    let d = &r.cases[0].depths[1];
    assert!(d.metadata_only_rescue);
    assert!(!d.affordable_semantic_residual);
}

#[test]
#[ignore = "manual synthetic diagnostic timing, not a serving benchmark"]
fn synthetic_diagnostic_timing() {
    use std::time::Instant;
    let mut w = workload();
    let mut g = gold();
    for id in 100..2_148 {
        w.passages.push(Passage {
            id,
            locator: Locator {
                source: format!("fixture-{id}"),
                version: "v1".into(),
                session: None,
                start_byte: 0,
            },
            text: format!("cobalt synthetic fixture passage {id}"),
            attachment_bytes: 0,
            runtime: Default::default(),
            development: Default::default(),
        });
    }
    for id in 0..64 {
        let query_id = format!("fixture-{id}");
        w.queries.push(Query {
            id: query_id.clone(),
            family: query_id.clone(),
            text: "cobalt".into(),
            shape: Shape::Other,
            hints: Default::default(),
        });
        g.judgments.push(Judgment {
            query_id,
            outcome: Outcome::Insufficient,
            alternatives: vec![],
            semantic_foils: vec![],
        });
    }
    let start = Instant::now();
    let r = evaluate(&w, &g, "work".into(), "gold".into()).unwrap();
    let encoded = serde_json::to_vec(&r).unwrap();
    assert_eq!(r.cases.len(), 65);
    println!(
        "fixture: {} passages, {} queries × {} depths, {} serialized bytes, {:?}",
        w.passages.len(),
        w.queries.len(),
        w.depths.len(),
        encoded.len(),
        start.elapsed()
    );
}

#[test]
fn engineering_decisions_require_dominance_and_fixture_never_promotes() {
    let c = Counts {
        answerable: 15,
        runtime_rules: ArmCounts {
            complete: 15,
            ..ArmCounts::default()
        },
        ..Counts::default()
    };
    let mut f = FamilyCounts {
        total: 20,
        with_answerable: 15,
        with_admitted: 20,
        with_admitted_answerable: 15,
        with_insufficient: 5,
        with_affordable_semantic_residual: 5,
        ..FamilyCounts::default()
    };
    assert_eq!(
        decision(Kind::Authorized, &f, &c).0,
        "ULTRABERT_SHADOW_PROTOTYPE"
    );
    assert_eq!(decision(Kind::Fixture, &f, &c).0, "INSUFFICIENT_EVIDENCE");
    f.with_discovery = 6;
    assert_eq!(decision(Kind::Authorized, &f, &c).0, "DISCOVERY_FIRST");
    f.with_packing_or_unfit = 7;
    assert_eq!(decision(Kind::Authorized, &f, &c).0, "PACKING_FIRST");
    assert_eq!(
        decision(
            Kind::Authorized,
            &FamilyCounts {
                total: 20,
                with_answerable: 15,
                with_admitted: 20,
                with_admitted_answerable: 15,
                with_insufficient: 5,
                ..FamilyCounts::default()
            },
            &c
        )
        .0,
        "CHEAP_METHOD_SUFFICIENT"
    );
}

#[test]
fn admitted_family_floor_and_full_coverage_gate_decisions() {
    let mut c = Counts {
        answerable: 15,
        runtime_rules: ArmCounts {
            complete: 15,
            ..Default::default()
        },
        query_rejected: 1,
        ..Default::default()
    };
    let mut f = FamilyCounts {
        total: 21,
        with_answerable: 15,
        with_insufficient: 6,
        with_admitted: 19,
        with_admitted_answerable: 15,
        with_discovery: 6,
        ..Default::default()
    };
    assert_eq!(
        decision(Kind::Authorized, &f, &c).0,
        "INSUFFICIENT_EVIDENCE"
    );
    f.with_admitted = 20;
    assert_eq!(decision(Kind::Authorized, &f, &c).0, "DISCOVERY_FIRST");
    f.with_discovery = 0;
    assert_eq!(
        decision(Kind::Authorized, &f, &c).0,
        "INSUFFICIENT_EVIDENCE"
    );
    c.query_rejected = 0;
    assert_eq!(
        decision(Kind::Authorized, &f, &c).0,
        "CHEAP_METHOD_SUFFICIENT"
    );
}
