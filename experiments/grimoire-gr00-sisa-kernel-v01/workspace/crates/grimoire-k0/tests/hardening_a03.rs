//! GR-00 final readiness amendment 03 conformance (H10-B and A03-C1, A03-C2, A03-C3).
//! Expectations are written from the amendment, not from observed output.

use grimoire_k0::eval;
use grimoire_k0::fixture;
use grimoire_k0::ident::DEFAULT_BUDGET;
use grimoire_k0::registry::{snapshot_digest, Member};
use grimoire_k0::store::{AdmitRequest, TrustedHarness};
use grimoire_k0::{Registry, Signature, Store, Type};

const CTX: &str = "ctx";

fn owns() -> Signature {
    Signature::new(
        "OWNS",
        1,
        vec![
            ("owner".into(), Type::Entity),
            ("property".into(), Type::Entity),
        ],
    )
    .unwrap()
}

fn published_base() -> Registry {
    let mut r = Registry::new();
    for e in ["alice", "bob", "key"] {
        r.declare_entity(e).unwrap();
    }
    r.declare_concept("Owner").unwrap();
    r.declare_predicate(owns()).unwrap();
    r.declare_domain(
        CTX,
        "people",
        Type::Entity,
        true,
        vec![Member::Entity("alice".into()), Member::Entity("bob".into())],
    )
    .unwrap();
    assert_eq!(r.publish().unwrap(), 1);
    r
}

/// A batch that cannot publish: its domain names an entity that is never declared (UNKNOWN_ENTITY).
fn queue_failing_batch(r: &mut Registry) {
    r.declare_entity("newbie").unwrap();
    r.declare_domain(
        CTX,
        "bad",
        Type::Entity,
        true,
        vec![Member::Entity("zed".into())],
    )
    .unwrap();
}

fn admit_alice_owns_key(store: &mut Store, r: &Registry) {
    let harness = TrustedHarness::acquire("hardening-a03");
    store
        .admit(
            &harness,
            r,
            &AdmitRequest {
                context: CTX,
                receipt: "r1",
                positive: true,
                atom: "(rel OWNS@1 (owner (ref alice)) (property (ref key)))",
                generation: r.latest(),
                source: "owner:test",
            },
        )
        .unwrap();
}

fn store_state(store: &Store) -> (usize, u64, Vec<(String, String)>) {
    match store.context(CTX) {
        Some(s) => (
            s.admitted().len(),
            s.evidence_generation(),
            s.receipts()
                .into_iter()
                .map(|(k, d)| (k.to_string(), d.to_string()))
                .collect(),
        ),
        None => (0, 0, Vec::new()),
    }
}

/// H10-B: the ten-step pending-discard conformance sequence (amendment 03, section 3).
#[test]
fn pending_discard_conformance_sequence() {
    // 1. Valid published registry (generation 1).
    let mut r = published_base();
    let mut store = Store::default();
    admit_alice_owns_key(&mut store, &r);
    let before_digest = snapshot_digest(r.snapshot(1).unwrap());
    let before_gen0 = snapshot_digest(r.snapshot(0).unwrap());
    let before_store = store_state(&store);
    let before_status = {
        let rep = eval::ask(
            &r,
            &store,
            CTX,
            1,
            DEFAULT_BUDGET,
            "(rel OWNS@1 (owner (ref alice)) (property (ref key)))",
            "a03",
        )
        .unwrap();
        rep.steps
    };

    // 2. Queue a batch that fails publication.
    queue_failing_batch(&mut r);
    assert!(r.has_pending());

    // 3. The failed publication leaves the published registry and the pending batch unchanged.
    let err = r.publish().unwrap_err();
    assert_eq!(err.to_string(), "RegistryRejected(UNKNOWN_ENTITY)");
    assert_eq!(
        r.latest(),
        1,
        "failed publication must not advance the generation"
    );
    assert_eq!(snapshot_digest(r.snapshot(1).unwrap()), before_digest);
    assert!(
        r.has_pending(),
        "failed publication keeps the pending batch"
    );

    // 4. Discard the pending batch.
    r.discard_pending();
    assert!(!r.has_pending());

    // 5. Every published generation remains unchanged.
    assert_eq!(r.latest(), 1);
    assert_eq!(snapshot_digest(r.snapshot(1).unwrap()), before_digest);
    assert_eq!(snapshot_digest(r.snapshot(0).unwrap()), before_gen0);

    // 6. Assertion and evidence state remains unchanged.
    assert_eq!(store_state(&store), before_store);
    let after_status = eval::ask(
        &r,
        &store,
        CTX,
        1,
        DEFAULT_BUDGET,
        "(rel OWNS@1 (owner (ref alice)) (property (ref key)))",
        "a03",
    )
    .unwrap()
    .steps;
    assert_eq!(after_status, before_status);

    // 7. Repeated discard is idempotent.
    r.discard_pending();
    r.discard_pending();
    assert!(!r.has_pending());
    assert_eq!(r.latest(), 1);
    assert_eq!(snapshot_digest(r.snapshot(1).unwrap()), before_digest);
    assert_eq!(store_state(&store), before_store);

    // 8. Queue a new valid batch.
    r.declare_entity("carol").unwrap();
    assert!(r.has_pending());

    // 9. Publish succeeds as the next generation.
    assert_eq!(r.publish().unwrap(), 2);
    assert_eq!(r.latest(), 2);
    assert!(!r.has_pending());

    // 10. Historical generations replay unchanged; the discarded entity was never published.
    assert_eq!(snapshot_digest(r.snapshot(1).unwrap()), before_digest);
    assert!(!r.snapshot(1).unwrap().has_entity("newbie"));
    assert!(!r.snapshot(1).unwrap().has_entity("zed"));
    assert!(r.snapshot(2).unwrap().has_entity("carol"));
    assert!(!r.snapshot(2).unwrap().has_entity("newbie"));
    assert!(!r.snapshot(2).unwrap().has_entity("zed"));
    let replay = eval::ask(
        &r,
        &store,
        CTX,
        1,
        DEFAULT_BUDGET,
        "(rel OWNS@1 (owner (ref alice)) (property (ref key)))",
        "a03",
    )
    .unwrap();
    assert_eq!(replay.steps, before_status);
}

/// A03-C3: discard on a never-used builder is a no-op, and nothing is published by it.
#[test]
fn discard_on_fresh_registry_is_a_no_op() {
    let mut r = Registry::new();
    r.discard_pending();
    r.discard_pending();
    assert_eq!(r.latest(), 0);
    assert!(!r.has_pending());
    assert!(!r.snapshot(0).unwrap().has_entity("anything"));
}

/// A03-C1: every predicate yields Proposition; the canonical signature has no result field.
#[test]
fn signature_has_no_result_field_and_canonical_form_is_unchanged() {
    let sig = owns();
    let canonical = sig.canonical();
    assert!(!canonical.contains("result"), "{canonical}");
    assert_eq!(
        canonical, "(predicate OWNS 1 (role owner entity) (role property entity))",
        "canonical signature form (contract section 7) must be unchanged"
    );
}

/// A03-C2: reserved computational types are rejected at declaration, not silently accepted.
#[test]
fn reserved_computational_types_are_rejected_at_declaration() {
    for reserved in ["event", "time", "action", "effect"] {
        let text = format!("FIXTURE reserved\nPREDICATE P 1 r:{reserved}\n");
        assert!(
            fixture::run_text(&text).is_err(),
            "reserved type {reserved} must be rejected"
        );
    }
}

/// A03-C5: direct expected-result fixtures for nested FIND and quantifier combinations.
/// Each expectation was derived by hand from contract section 12 and 13 in fixtures/h10-binders-v04.gr00
/// before the fixture was run.
#[test]
fn nested_binder_fixture_matches_hand_derived_expectations() {
    let text = include_str!("../../../../fixtures/h10-binders-v04.gr00");
    let lines = fixture::run_text(text).expect("fixture is well formed");
    let line_of = |id: &str| -> String {
        lines
            .iter()
            .find(|l| l.split('\t').nth(1) == Some(id))
            .unwrap_or_else(|| panic!("no output for {id}"))
            .clone()
    };
    // ASK expectations: COMPLETE with the stated status.
    for (id, status) in [
        ("q1", "SUPPORTED"),
        ("q2", "UNKNOWN"),
        ("q3", "REFUTED"),
        ("q4", "REFUTED"),
        ("q5", "SUPPORTED"),
        ("q6", "REFUTED"),
        ("q7", "UNKNOWN"),
        ("q8", "UNKNOWN"),
        ("q9", "REFUTED"),
        ("q10", "SUPPORTED"),
        ("q10b", "SUPPORTED"),
    ] {
        let l = line_of(id);
        assert!(
            l.contains(&format!("\tCOMPLETE\t{status}\t")),
            "{id} expected COMPLETE {status}: {l}"
        );
    }
    // FIND expectations: complete execution and the stated candidate classes.
    for (id, classes) in [
        ("f1", "alice=SUPPORTED,bob=UNKNOWN"),
        ("f2", "alice=REFUTED,bob=REFUTED"),
        ("f3", "bell=REFUTED,key=SUPPORTED,lock=BOTH,pen=UNKNOWN"),
        ("f4", "alice=SUPPORTED,bob=REFUTED"),
        ("f5", "alice=SUPPORTED,bob=UNKNOWN"),
        ("f6", "alice=UNKNOWN,bob=REFUTED"),
        ("f7", "alice=SUPPORTED,bob=UNKNOWN"),
    ] {
        let l = line_of(id);
        assert!(
            l.contains("\tFIND\tCOMPLETE\t"),
            "{id} must be complete: {l}"
        );
        assert!(
            l.contains(&format!("classes={classes}")),
            "{id} expected classes {classes}: {l}"
        );
    }
    // Alpha-equivalent queries: same semantic identity, different source identity (f1 and f7).
    let field = |l: &str, key: &str| -> String {
        l.split('\t')
            .find_map(|p| p.strip_prefix(key).map(str::to_string))
            .unwrap_or_default()
    };
    let (f1, f7) = (line_of("f1"), line_of("f7"));
    assert_eq!(field(&f1, "semantic="), field(&f7, "semantic="));
    assert_ne!(field(&f1, "source="), field(&f7, "source="));
}

/// A04-C1 case R4 in term position: a reserved head is unsupported wherever a term is expected.
#[test]
fn reserved_head_in_term_position_is_unsupported() {
    use grimoire_k0::validate::validate_closed;
    let r = published_base();
    let snap = r.snapshot(1).unwrap();
    for (src, head) in [
        (
            "(rel OWNS@1 (owner (property (ref key))) (property (ref key)))",
            "property",
        ),
        ("(equal (event e) (ref key))", "event"),
        ("(type (believes alice) Owner)", "believes"),
    ] {
        let err = validate_closed(src, snap, CTX).unwrap_err();
        assert_eq!(err.class().name(), "UnsupportedInstruction", "{src}");
        assert_eq!(err.code(), head, "{src}");
    }
}

/// Owner decisions B2 and B3 (2026-12-08): term form in proposition position, and bare reserved word.
#[test]
fn position_errors_follow_owner_decisions() {
    use grimoire_k0::validate::validate_closed;
    let r = published_base();
    let snap = r.snapshot(1).unwrap();
    for (src, class, code) in [
        ("(not (ref alice))", "TypeMismatch", "TYPE_TERM"),
        ("(and true (value u64 1))", "TypeMismatch", "TYPE_TERM"),
        ("(ref alice)", "TypeMismatch", "TYPE_TERM"),
        ("(not event)", "InvalidExpression", "SYNTAX"),
        ("property", "InvalidExpression", "SYNTAX"),
        ("(not (event e))", "UnsupportedInstruction", "event"),
        (
            "(equal (not true) (ref alice))",
            "TypeMismatch",
            "TYPE_TERM",
        ),
        ("(type (and true true) Owner)", "TypeMismatch", "TYPE_TERM"),
        ("(type alice Owner)", "InvalidExpression", "SYNTAX"),
    ] {
        let err = validate_closed(src, snap, CTX).unwrap_err();
        assert_eq!((err.class().name(), err.code()), (class, code), "{src}");
    }
}
