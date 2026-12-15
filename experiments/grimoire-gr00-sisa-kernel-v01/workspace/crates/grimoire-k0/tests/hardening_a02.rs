//! GR-00 hardening amendment 02 tests: canonical execution (H01-B), closed FIND query identity
//! (H01-C), trusted harness admission boundary (H01-D), identity sensitivity (H02) and publication
//! atomicity (H02). Expectations are hand-derived from the amendment, not read from the output.

use grimoire_k0::algebra::Status;
use grimoire_k0::canon::{self, tagged, Identities};
use grimoire_k0::eval::{self, Cause, Completion, FindCompletion};
use grimoire_k0::ident::DEFAULT_BUDGET;
use grimoire_k0::registry::{snapshot_digest, Member};
use grimoire_k0::store::{Admission, AdmitRequest, TrustedHarness};
use grimoire_k0::validate::validate_find;
use grimoire_k0::{Registry, Signature, Store, Type};

fn base() -> Registry {
    let mut r = Registry::new();
    for e in ["alice", "bob", "key", "lock"] {
        r.declare_entity(e).unwrap();
    }
    r.declare_concept("Owner").unwrap();
    let owns_roles = || {
        vec![
            ("owner".to_string(), Type::Entity),
            ("property".to_string(), Type::Entity),
        ]
    };
    r.declare_predicate(Signature::new("OWNS", 1, owns_roles()).unwrap())
        .unwrap();
    r.declare_predicate(Signature::new("OWNS", 2, owns_roles()).unwrap())
        .unwrap();
    r.declare_predicate(Signature::new("OWNS2", 1, owns_roles()).unwrap())
        .unwrap();
    r.declare_predicate(
        Signature::new(
            "AGE",
            1,
            vec![("person".into(), Type::Entity), ("years".into(), Type::U64)],
        )
        .unwrap(),
    )
    .unwrap();
    let ent = |s: &str| Member::Entity(s.to_string());
    for ctx in ["ctx", "ctx2"] {
        r.declare_domain(
            ctx,
            "people",
            Type::Entity,
            true,
            vec![ent("alice"), ent("bob")],
        )
        .unwrap();
        r.declare_domain(
            ctx,
            "things",
            Type::Entity,
            false,
            vec![ent("key"), ent("lock")],
        )
        .unwrap();
    }
    r.publish().unwrap();
    r
}

const OWNS_AK: &str = "(rel OWNS@1 (owner (ref alice)) (property (ref key)))";
const OWNS_BK: &str = "(rel OWNS@1 (owner (ref bob)) (property (ref key)))";
const FIND_X: &str = "(find $x people (rel OWNS@1 (owner $x) (property (ref key))))";

fn admit_positive(reg: &Registry, store: &mut Store, receipt: &str, atom: &str) -> Admission {
    store
        .admit(
            &TrustedHarness::acquire("test-harness"),
            reg,
            &AdmitRequest {
                context: "ctx",
                receipt,
                positive: true,
                atom,
                generation: reg.latest(),
                source: "owner:c",
            },
        )
        .unwrap()
}

fn ask_in(
    reg: &Registry,
    store: &Store,
    ctx: &str,
    generation: u64,
    src: &str,
    prov: &str,
) -> eval::AskReport {
    eval::ask(reg, store, ctx, generation, DEFAULT_BUDGET, src, prov).unwrap()
}

fn ask(reg: &Registry, store: &Store, src: &str) -> eval::AskReport {
    ask_in(reg, store, "ctx", reg.latest(), src, "test:prov")
}

fn find_ids(reg: &Registry, store: &Store, src: &str, prov: &str) -> Identities {
    eval::find(reg, store, "ctx", reg.latest(), DEFAULT_BUDGET, src, prov)
        .unwrap()
        .identities
}

// ---------- H01-B canonical execution ----------

#[test]
fn duplicate_and_reordered_operands_have_equal_steps_and_status() {
    let reg = base();
    let mut store = Store::default();
    admit_positive(&reg, &mut store, "h1", OWNS_AK);
    let p = OWNS_AK;
    let spellings = [
        format!("(and {p} true)"),
        format!("(and {p} {p} true)"),
        format!("(and true {p})"),
        format!("(and {p} (and true {p}))"),
    ];
    let first = ask(&reg, &store, &spellings[0]);
    assert_eq!(first.completion, Completion::Complete(Status::SUPPORTED));
    for src in &spellings {
        let r = ask(&reg, &store, src);
        assert_eq!(r.steps, first.steps, "steps differ for {src}");
        assert_eq!(r.completion, first.completion, "status differs for {src}");
        assert_eq!(r.identities.semantic, first.identities.semantic, "{src}");
    }
}

#[test]
fn step_budget_exhaustion_is_identical_for_every_canonical_spelling() {
    let reg = base();
    let store = Store::default();
    let a = format!("(and {OWNS_AK} true)");
    let b = format!("(and true {OWNS_AK} true)");
    let needed = ask(&reg, &store, &b).steps;
    assert_eq!(needed, 3, "And(rel, true) evaluates as 1 + 1 + 1 steps");
    for src in [&a, &b] {
        let r = ask_in(&reg, &store, "ctx", reg.latest(), src, "t");
        assert_eq!(r.steps, 3, "{src}");
    }
    for src in [&a, &b] {
        let r = eval::ask(&reg, &store, "ctx", reg.latest(), needed - 1, src, "t").unwrap();
        assert_eq!(
            r.completion,
            Completion::Incomplete(Cause::BudgetExhausted),
            "{src}"
        );
    }
}

#[test]
fn negation_rewrites_keep_status_but_not_cost() {
    let reg = base();
    let mut store = Store::default();
    admit_positive(&reg, &mut store, "h1", OWNS_AK);
    let p = ask(&reg, &store, OWNS_AK);
    let nn = ask(&reg, &store, &format!("(not (not {OWNS_AK}))"));
    assert_eq!(nn.completion, p.completion);
    // Negation is not normalized (contract section 5): two extra NOT nodes cost two extra steps.
    assert_eq!(nn.steps, p.steps + 2);
}

// ---------- H01-C closed FIND query identity ----------

#[test]
fn closed_query_canonical_form_uses_index_zero_and_discards_the_name() {
    let reg = base();
    let snap = reg.snapshot(reg.latest()).unwrap();
    let q = validate_find(FIND_X, snap, "ctx").unwrap();
    assert_eq!(
        q.canonical(),
        "(find people (rel OWNS@1 (owner (var 0)) (property (ref key))))"
    );
    let renamed = validate_find(
        "(find $y people (rel OWNS@1 (owner $y) (property (ref key))))",
        snap,
        "ctx",
    )
    .unwrap();
    assert_eq!(renamed.canonical(), q.canonical());
}

#[test]
fn find_identities_follow_the_closed_query_rules() {
    let reg = base();
    let mut store = Store::default();
    admit_positive(&reg, &mut store, "h1", OWNS_AK);
    let i0 = find_ids(&reg, &store, FIND_X, "p");

    // Source identity uses the query tag over the trimmed text.
    assert_eq!(i0.source, tagged("grimoire.query.source.v3", FIND_X));

    // Binder name: alpha-equivalent queries share semantic and instance identity, not source.
    let alpha = find_ids(
        &reg,
        &store,
        "(find $y people (rel OWNS@1 (owner $y) (property (ref key))))",
        "p",
    );
    assert_ne!(i0.source, alpha.source);
    assert_eq!(i0.semantic, alpha.semantic);
    assert_eq!(i0.instance, alpha.instance);

    // Domain: a different domain changes the semantic identity.
    let things = find_ids(
        &reg,
        &store,
        "(find $x things (rel OWNS@1 (owner $x) (property (ref key))))",
        "p",
    );
    assert_ne!(i0.semantic, things.semantic);

    // Role reversal inside the body changes the semantic identity.
    let reversed = find_ids(
        &reg,
        &store,
        "(find $x people (rel OWNS@1 (owner (ref key)) (property $x)))",
        "p",
    );
    assert_ne!(i0.semantic, reversed.semantic);

    // Provenance changes only the instance identity.
    let other_prov = find_ids(&reg, &store, FIND_X, "q");
    assert_eq!(i0.semantic, other_prov.semantic);
    assert_ne!(i0.instance, other_prov.instance);

    // Evidence generation changes only the instance identity (an unrelated admission).
    admit_positive(&reg, &mut store, "h2", OWNS_BK);
    let later = find_ids(&reg, &store, FIND_X, "p");
    assert_eq!(i0.semantic, later.semantic);
    assert_ne!(i0.instance, later.instance);
}

#[test]
fn query_and_proposition_identities_use_disjoint_tags() {
    let reg = base();
    let store = Store::default();
    let q = find_ids(&reg, &store, FIND_X, "p");
    let p = ask(&reg, &store, OWNS_AK).identities;
    assert_ne!(q.semantic, p.semantic);
    assert_ne!(q.instance, p.instance);
    assert_ne!(q.source, p.source);
}

#[test]
fn find_reports_the_query_domain_generation_as_its_registry_generation() {
    let reg = base();
    let store = Store::default();
    let r = eval::find(
        &reg,
        &store,
        "ctx",
        reg.latest(),
        DEFAULT_BUDGET,
        FIND_X,
        "p",
    )
    .unwrap();
    assert_eq!(r.snapshot.domain_generation, r.snapshot.registry_generation);
    assert_eq!(r.completion, FindCompletion::Complete);
}

// ---------- H01-D trusted harness boundary ----------

#[test]
fn trusted_harness_label_is_recorded_for_audit_only() {
    let h = TrustedHarness::acquire("fixture-runner");
    assert_eq!(h.label(), "fixture-runner");
}

#[test]
fn ordinary_queries_admit_no_evidence() {
    let reg = base();
    let store = Store::default();
    let before = store.clone();
    let _ = ask(&reg, &store, OWNS_AK);
    let _ = eval::find(
        &reg,
        &store,
        "ctx",
        reg.latest(),
        DEFAULT_BUDGET,
        FIND_X,
        "p",
    )
    .unwrap();
    assert_eq!(before, store);
}

#[test]
fn source_identity_helper_is_the_proposition_tag_not_the_query_tag() {
    // Propositions keep grimoire.source.v2 (amendment 02, section 8).
    assert_eq!(
        canon::source_identity("true"),
        tagged("grimoire.source.v2", "true")
    );
}

// ---------- H02 identity sensitivity (amendment 02, section 10 coordinates) ----------

#[test]
fn source_only_coordinates_change_source_and_nothing_else() {
    let reg = base();
    let store = Store::default();
    let base_id = ask(&reg, &store, OWNS_AK).identities;

    // Row 1: internal whitespace changes the source identity only (the canonical form ignores it).
    let spaced = ask(
        &reg,
        &store,
        "(rel OWNS@1  (owner (ref alice)) (property (ref key)))",
    )
    .identities;
    assert_ne!(base_id.source, spaced.source);
    assert_eq!(base_id.semantic, spaced.semantic);
    assert_eq!(base_id.instance, spaced.instance);

    // Leading and trailing ASCII whitespace is trimmed by the source identity (contract section 7).
    let padded = ask(&reg, &store, &format!("  {OWNS_AK}  ")).identities;
    assert_eq!(base_id.source, padded.source);

    // Row 3: role input order is canonical (role ordering), so only the source changes.
    let reordered = ask(
        &reg,
        &store,
        "(rel OWNS@1 (property (ref key)) (owner (ref alice)))",
    )
    .identities;
    assert_ne!(base_id.source, reordered.source);
    assert_eq!(base_id.semantic, reordered.semantic);
    assert_eq!(base_id.instance, reordered.instance);
}

#[test]
fn meaning_coordinates_change_semantic_and_instance() {
    let reg = base();
    let store = Store::default();
    let base_id = ask(&reg, &store, OWNS_AK).identities;

    // Row 4: which entity fills which role.
    let other_owner = ask(&reg, &store, OWNS_BK).identities;
    assert_ne!(base_id.semantic, other_owner.semantic);
    assert_ne!(base_id.instance, other_owner.instance);

    // Row 5: literal value (the role type fixes the literal type, see C1).
    let age1 = ask(
        &reg,
        &store,
        "(rel AGE@1 (person (ref alice)) (years (value u64 1)))",
    )
    .identities;
    let age2 = ask(
        &reg,
        &store,
        "(rel AGE@1 (person (ref alice)) (years (value u64 2)))",
    )
    .identities;
    assert_ne!(age1.semantic, age2.semantic);
    assert_ne!(age1.instance, age2.instance);

    // Row 6: predicate identity, same role types.
    let other_pred = ask(
        &reg,
        &store,
        "(rel OWNS2@1 (owner (ref alice)) (property (ref key)))",
    )
    .identities;
    assert_ne!(base_id.semantic, other_pred.semantic);
    assert_ne!(base_id.instance, other_pred.instance);

    // Row 7: predicate version, same signature (the key includes the version, see C3).
    let other_version = ask(
        &reg,
        &store,
        "(rel OWNS@2 (owner (ref alice)) (property (ref key)))",
    )
    .identities;
    assert_ne!(base_id.semantic, other_version.semantic);
    assert_ne!(base_id.instance, other_version.instance);
}

#[test]
fn context_and_provenance_change_only_the_instance_identity() {
    let reg = base();
    let store = Store::default();
    let here = ask_in(&reg, &store, "ctx", reg.latest(), OWNS_AK, "p").identities;

    // Row 10: context identity.
    let other_ctx = ask_in(&reg, &store, "ctx2", reg.latest(), OWNS_AK, "p").identities;
    assert_eq!(here.source, other_ctx.source);
    assert_eq!(here.semantic, other_ctx.semantic);
    assert_ne!(here.instance, other_ctx.instance);

    // Row 14: provenance.
    let other_prov = ask_in(&reg, &store, "ctx", reg.latest(), OWNS_AK, "q").identities;
    assert_eq!(here.semantic, other_prov.semantic);
    assert_ne!(here.instance, other_prov.instance);
}

#[test]
fn evidence_and_registry_generation_change_only_the_instance_identity() {
    let mut reg = base();
    let mut store = Store::default();
    let g1 = reg.latest();
    let before = ask_in(&reg, &store, "ctx", g1, OWNS_AK, "p");

    // Row 12: evidence generation (an unrelated admission).
    admit_positive(&reg, &mut store, "h1", OWNS_BK);
    let after_evidence = ask_in(&reg, &store, "ctx", g1, OWNS_AK, "p");
    assert_eq!(before.identities.source, after_evidence.identities.source);
    assert_eq!(
        before.identities.semantic,
        after_evidence.identities.semantic
    );
    assert_ne!(
        before.identities.instance,
        after_evidence.identities.instance
    );

    // Row 11 and row 9 (A02-C1): a new unrelated declaration needs a new generation. The semantic
    // identity of OWNS_AK is preserved; the instance identity changes through the generation.
    reg.declare_entity("carol").unwrap();
    reg.publish().unwrap();
    let g2 = reg.latest();
    let at_g2 = ask_in(&reg, &store, "ctx", g2, OWNS_AK, "p");
    assert_eq!(before.identities.semantic, at_g2.identities.semantic);
    assert_ne!(
        after_evidence.identities.instance,
        at_g2.identities.instance
    );
    assert_eq!(
        at_g2.snapshot.domain_generation,
        at_g2.snapshot.registry_generation
    );
}

// ---------- H02 historical generations and publication atomicity ----------

#[test]
fn historical_generations_are_immutable_and_remain_valid_targets() {
    let mut reg = base();
    let store = Store::default();
    let g1 = reg.latest();
    let digest_g1 = snapshot_digest(reg.snapshot(g1).unwrap());
    let first = ask_in(&reg, &store, "ctx", g1, OWNS_AK, "p");

    reg.declare_entity("carol").unwrap();
    reg.publish().unwrap();

    // The earlier generation is unchanged and still evaluates to the same result and identities.
    assert_eq!(snapshot_digest(reg.snapshot(g1).unwrap()), digest_g1);
    let again = ask_in(&reg, &store, "ctx", g1, OWNS_AK, "p");
    assert_eq!(first, again);
    // An unpublished generation is refused, not evaluated.
    let e = eval::ask(
        &reg,
        &store,
        "ctx",
        reg.latest() + 1,
        DEFAULT_BUDGET,
        OWNS_AK,
        "p",
    )
    .unwrap_err();
    assert_eq!(e.to_string(), "GenerationMismatch");
}

#[test]
fn invalid_publication_installs_nothing_and_keeps_the_pending_builder() {
    let mut reg = base();
    let g = reg.latest();
    let digest = snapshot_digest(reg.snapshot(g).unwrap());

    // A domain member that is not a declared entity passes declaration and fails at publish.
    reg.declare_domain(
        "ctx",
        "bad",
        Type::Entity,
        true,
        vec![Member::Entity("nobody_declared".to_string())],
    )
    .unwrap();
    let e = reg.publish().unwrap_err();
    assert_eq!(e.to_string(), "RegistryRejected(UNKNOWN_ENTITY)");
    assert_eq!(reg.latest(), g, "no generation is installed");
    assert_eq!(snapshot_digest(reg.snapshot(g).unwrap()), digest);
    assert!(reg.snapshot(g).unwrap().domain("ctx", "bad").is_none());

    // The pending builder is unchanged (contract section 9): the same failure recurs.
    let again = reg.publish().unwrap_err();
    assert_eq!(again.to_string(), "RegistryRejected(UNKNOWN_ENTITY)");
    assert_eq!(reg.latest(), g);
}

#[test]
fn conflicting_redeclaration_is_refused_without_changing_the_registry() {
    let mut reg = base();
    let g = reg.latest();
    let digest = snapshot_digest(reg.snapshot(g).unwrap());
    // Owner decision V05-1: the conflict is raised at publication and the batch stays pending.
    reg.declare_predicate(Signature::new("OWNS", 1, vec![("owner".into(), Type::Entity)]).unwrap())
        .unwrap();
    assert_eq!(
        reg.publish().unwrap_err().to_string(),
        "RegistryRejected(CONFLICTING_DEFINITION)"
    );
    assert_eq!(reg.latest(), g);
    reg.discard_pending();
    // Identical redeclaration is a no-op.
    reg.declare_predicate(
        Signature::new(
            "OWNS",
            1,
            vec![
                ("owner".into(), Type::Entity),
                ("property".into(), Type::Entity),
            ],
        )
        .unwrap(),
    )
    .unwrap();
    reg.publish().unwrap();
    assert_eq!(reg.latest(), g + 1);
    assert_eq!(snapshot_digest(reg.snapshot(g).unwrap()), digest);
}

// ---------- H03 multi-context bank and rejection atomicity ----------

const H03: &str = include_str!("../../../../fixtures/h03-contexts-v03.gr00");

fn h03_lines() -> Vec<String> {
    grimoire_k0::fixture::run_text(H03).expect("well-formed fixture")
}

fn lines_with(lines: &[String], needle: &str) -> Vec<String> {
    lines
        .iter()
        .filter(|l| l.contains(needle))
        .cloned()
        .collect()
}

#[test]
fn h03_rejected_operations_leave_every_state_line_unchanged() {
    let lines = h03_lines();
    let state_at: Vec<usize> = lines
        .iter()
        .enumerate()
        .filter(|(_, l)| l.contains("STATE\t"))
        .map(|(i, _)| i)
        .collect();
    // Six STATE statements: start, after admissions and queries, after the rejected admissions.
    assert_eq!(state_at.len(), 6, "{lines:#?}");
    // Compare the state payload, without the fixture and `line:<n>` prefix fields.
    let payload = |l: &str| l.splitn(3, '\t').nth(2).unwrap_or_default().to_string();
    for k in 0..2 {
        assert_eq!(
            payload(&lines[state_at[2 + k]]),
            payload(&lines[state_at[4 + k]]),
            "state changed across rejected admissions"
        );
    }
    // The rejected operations report their error codes, one each.
    for code in [
        "RECEIPT_CONFLICT",
        "SOURCE_MISMATCH",
        "BAD_SOURCE",
        "NOT_GROUND_ATOMIC",
        "UNKNOWN_ENTITY",
    ] {
        assert_eq!(lines_with(&lines, code).len(), 1, "expected one {code}");
    }
}

#[test]
fn h03_queries_follow_context_isolated_evidence() {
    let lines = h03_lines();
    // alice is positive in ctx and has no evidence in ctx2.
    let q1 = lines_with(&lines, "q1");
    assert!(q1.iter().any(|l| l.contains("SUPPORTED")), "{q1:?}");
    let q2 = lines_with(&lines, "q2");
    assert!(q2.iter().any(|l| l.contains("UNKNOWN")), "{q2:?}");
    // bob is negative in ctx2 only.
    let q3 = lines_with(&lines, "q3");
    assert!(q3.iter().any(|l| l.contains("REFUTED")), "{q3:?}");
}

#[test]
fn h03_duplicate_admission_is_replayed_and_counts_once() {
    let lines = h03_lines();
    assert_eq!(lines_with(&lines, "REPLAYED").len(), 1);
    let last_ctx = lines_with(&lines, "STATE\tctx\t").pop().unwrap();
    assert!(last_ctx.contains("admitted=1"), "{last_ctx}");
    assert!(last_ctx.contains("evidence=1"), "{last_ctx}");
    assert!(last_ctx.contains("assertions=A1"), "{last_ctx}");
    let last_ctx2 = lines_with(&lines, "STATE\tctx2\t").pop().unwrap();
    assert!(last_ctx2.contains("admitted=1"), "{last_ctx2}");
    assert!(last_ctx2.contains("assertions=A1"), "{last_ctx2}");
}
