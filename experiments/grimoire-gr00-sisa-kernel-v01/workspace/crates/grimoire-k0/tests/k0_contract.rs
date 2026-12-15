//! Direct expected-result tests written from `GR00-K0-CONTRACT-V02.md` and the Owner GO
//! Phases A1 to A3. These expectations are derived by hand from the mathematics and the
//! contract, not from the implementation output. Agreement with the Python reference is
//! checked separately and is not a substitute for these tests.

use grimoire_k0::algebra::Status;
use grimoire_k0::canon;
use grimoire_k0::eval::{self, Cause, Completion, FindCompletion};
use grimoire_k0::ident::DEFAULT_BUDGET;
use grimoire_k0::registry::Member;
use grimoire_k0::store::{Admission, AdmitRequest, TrustedHarness};
use grimoire_k0::validate::{validate_closed, validate_find};
use grimoire_k0::{Class, Literal, Registry, Signature, Store, Type};
use sha2::{Digest, Sha256};

// ---------- fixtures shared by the tests ----------

fn base() -> Registry {
    let mut r = Registry::new();
    for e in ["alice", "bob", "key", "lock"] {
        r.declare_entity(e).unwrap();
    }
    r.declare_concept("Owner").unwrap();
    r.declare_predicate(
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
    r.declare_domain(
        "ctx",
        "people",
        Type::Entity,
        true,
        vec![ent("alice"), ent("bob")],
    )
    .unwrap();
    r.declare_domain(
        "ctx",
        "things",
        Type::Entity,
        false,
        vec![ent("key"), ent("lock")],
    )
    .unwrap();
    r.declare_domain("ctx", "nobody", Type::Entity, true, vec![])
        .unwrap();
    r.declare_domain("ctx", "unknown", Type::Entity, false, vec![])
        .unwrap();
    r.publish().unwrap();
    r
}

fn run(reg: &Registry, store: &Store, src: &str) -> eval::AskReport {
    eval::ask(
        reg,
        store,
        "ctx",
        reg.latest(),
        DEFAULT_BUDGET,
        src,
        "test:prov",
    )
    .unwrap()
}

fn status(reg: &Registry, store: &Store, src: &str) -> Status {
    match run(reg, store, src).completion {
        Completion::Complete(s) => s,
        Completion::Incomplete(c) => panic!("expected complete, got {c:?} for {src}"),
    }
}

fn admit(
    reg: &Registry,
    store: &mut Store,
    receipt: &str,
    positive: bool,
    atom: &str,
    source: &str,
) -> Result<Admission, grimoire_k0::Error> {
    // The test harness is the trusted caller for admission (amendment 02, section 4).
    store.admit(
        &TrustedHarness::acquire("test-harness"),
        reg,
        &AdmitRequest {
            context: "ctx",
            receipt,
            positive,
            atom,
            generation: reg.latest(),
            source,
        },
    )
}

fn err_of(reg: &Registry, src: &str) -> String {
    match eval::ask(
        reg,
        &Store::default(),
        "ctx",
        reg.latest(),
        DEFAULT_BUDGET,
        src,
        "t",
    ) {
        Err(e) => e.to_string(),
        Ok(r) => panic!("expected an outcome error, got {:?}", r.completion),
    }
}

const OWNS_AK: &str = "(rel OWNS@1 (owner (ref alice)) (property (ref key)))";
const OWNS_KA: &str = "(rel OWNS@1 (owner (ref key)) (property (ref alice)))";
const OWNS_BK: &str = "(rel OWNS@1 (owner (ref bob)) (property (ref key)))";
const OWNS_BL: &str = "(rel OWNS@1 (owner (ref bob)) (property (ref lock)))";

// ---------- known answers for primitives ----------

#[test]
fn sha256_known_answer_matches_standard_vector() {
    assert_eq!(
        canon::sha256_hex(b"abc"),
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    );
}

#[test]
fn source_identity_is_sha256_of_tag_and_trimmed_source() {
    let reg = base();
    let cp = validate_closed("  true  ", reg.snapshot(1).unwrap(), "ctx").unwrap();
    assert_eq!(cp.source(), "true");
    let mut h = Sha256::new();
    h.update(b"grimoire.source.v2\ntrue");
    let expect: String = h.finalize().iter().map(|b| format!("{b:02x}")).collect();
    let got = canon::identities(&cp, reg.snapshot(1).unwrap(), "p", 0).source;
    assert_eq!(got, expect);
}

// ---------- four-valued algebra (contract section 12) ----------

#[test]
fn algebra_truth_tables_are_exact() {
    use Status as S;
    let all = [S::UNKNOWN, S::SUPPORTED, S::REFUTED, S::BOTH];
    // NOT swaps polarity.
    assert_eq!(S::SUPPORTED.not(), S::REFUTED);
    assert_eq!(S::BOTH.not(), S::BOTH);
    assert_eq!(S::UNKNOWN.not(), S::UNKNOWN);
    // AND: positive needs both, negative needs either.
    assert_eq!(S::SUPPORTED.and(S::REFUTED), S::REFUTED);
    assert_eq!(S::UNKNOWN.and(S::SUPPORTED), S::UNKNOWN);
    assert_eq!(S::BOTH.and(S::SUPPORTED), S::BOTH);
    // OR: positive needs either, negative needs both.
    assert_eq!(S::SUPPORTED.or(S::REFUTED), S::SUPPORTED);
    assert_eq!(S::UNKNOWN.or(S::REFUTED), S::UNKNOWN);
    assert_eq!(S::REFUTED.or(S::REFUTED), S::REFUTED);
    assert_eq!(S::BOTH.or(S::REFUTED), S::BOTH);
    for a in all {
        for b in all {
            assert_eq!(a.and(b), b.and(a));
            assert_eq!(a.or(b), b.or(a));
            assert_eq!(a.not().not(), a);
            assert_eq!(a.not().and(b.not()), a.or(b).not(), "de Morgan AND");
            assert_eq!(a.not().or(b.not()), a.and(b).not(), "de Morgan OR");
        }
    }
}

#[test]
fn absent_atom_is_unknown_not_refuted() {
    let reg = base();
    let store = Store::default();
    assert_eq!(status(&reg, &store, OWNS_AK), Status::UNKNOWN);
    assert_eq!(
        status(&reg, &store, &format!("(not {OWNS_AK})")),
        Status::UNKNOWN
    );
}

// ---------- A1: typed terms, registry, validation ----------

#[test]
fn canonical_form_matches_contract_grammar() {
    let reg = base();
    let cp = validate_closed(OWNS_AK, reg.snapshot(1).unwrap(), "ctx").unwrap();
    assert_eq!(
        cp.canonical(),
        "(rel OWNS@1 (owner (ref alice)) (property (ref key)))"
    );
    let eq = validate_closed(
        "(equal (value u64 7) (value u64 7))",
        reg.snapshot(1).unwrap(),
        "ctx",
    )
    .unwrap();
    assert_eq!(eq.canonical(), "(equal (value u64 7) (value u64 7))");
    let s = validate_closed(
        "(equal (value str 61) (value str 61))",
        reg.snapshot(1).unwrap(),
        "ctx",
    )
    .unwrap();
    assert_eq!(s.canonical(), "(equal (value str 61) (value str 61))");
    let q = validate_closed(
        "(exists $x people (equal $x (ref alice)))",
        reg.snapshot(1).unwrap(),
        "ctx",
    )
    .unwrap();
    assert_eq!(q.canonical(), "(exists people (equal (var 0) (ref alice)))");
}

#[test]
fn role_order_in_input_does_not_change_canonical_identity() {
    let reg = base();
    let a = "(rel OWNS@1 (owner (ref alice)) (property (ref key)))";
    let b = "(rel OWNS@1 (property (ref key)) (owner (ref alice)))";
    let snap = reg.snapshot(1).unwrap();
    let ca = validate_closed(a, snap, "ctx").unwrap();
    let cb = validate_closed(b, snap, "ctx").unwrap();
    assert_eq!(ca.canonical(), cb.canonical());
    let (ia, ib) = (
        canon::identities(&ca, snap, "p", 0),
        canon::identities(&cb, snap, "p", 0),
    );
    // Source identity is over the written text, so different spellings differ (contract section 7).
    assert_ne!(ia.source, ib.source);
    assert_eq!(ia.semantic, ib.semantic);
    assert_eq!(ia.instance, ib.instance);
}

#[test]
fn role_reversal_is_not_equivalent() {
    let reg = base();
    let snap = reg.snapshot(1).unwrap();
    let ca = validate_closed(OWNS_AK, snap, "ctx").unwrap();
    let cb = validate_closed(OWNS_KA, snap, "ctx").unwrap();
    assert_ne!(ca.canonical(), cb.canonical());
    assert_ne!(
        canon::identities(&ca, snap, "p", 0).semantic,
        canon::identities(&cb, snap, "p", 0).semantic
    );
}

#[test]
fn bindings_missing_duplicate_undeclared_and_mistyped_are_rejected() {
    let reg = base();
    assert_eq!(
        err_of(&reg, "(rel OWNS@1 (owner (ref alice)))"),
        "InvalidExpression(MISSING_ROLE)"
    );
    assert_eq!(
        err_of(
            &reg,
            "(rel OWNS@1 (owner (ref alice)) (owner (ref bob)) (property (ref key)))"
        ),
        "InvalidExpression(DUPLICATE_ROLE)"
    );
    assert_eq!(
        err_of(
            &reg,
            "(rel OWNS@1 (owner (ref alice)) (property (ref key)) (colour (ref key)))"
        ),
        "InvalidExpression(UNDECLARED_ROLE)"
    );
    assert_eq!(
        err_of(
            &reg,
            "(rel OWNS@1 (owner (value u64 3)) (property (ref key)))"
        ),
        "TypeMismatch(ROLE_TYPE)"
    );
}

#[test]
fn predicate_arity_and_type_violations_are_rejected_before_evaluation() {
    let reg = base();
    assert_eq!(
        err_of(&reg, "(rel AGE@1 (person (ref alice)) (years (ref bob)))"),
        "TypeMismatch(ROLE_TYPE)"
    );
    assert_eq!(
        err_of(&reg, "(rel NOPE@1 (x (ref alice)))"),
        "InvalidExpression(UNKNOWN_PREDICATE)"
    );
    assert_eq!(
        err_of(
            &reg,
            "(rel OWNS@2 (owner (ref alice)) (property (ref key)))"
        ),
        "InvalidExpression(UNKNOWN_PREDICATE)"
    );
}

#[test]
fn unknown_entity_and_concept_are_rejected() {
    let reg = base();
    assert_eq!(
        err_of(&reg, "(rel OWNS@1 (owner (ref zed)) (property (ref key)))"),
        "InvalidExpression(UNKNOWN_ENTITY)"
    );
    assert_eq!(
        err_of(&reg, "(type (ref alice) Missing)"),
        "InvalidExpression(UNKNOWN_CONCEPT)"
    );
}

#[test]
fn published_concept_type_membership_is_evidence_based() {
    let mut reg = base();
    reg.declare_concept("Auditor").unwrap();
    reg.publish().unwrap();
    let mut store = Store::default();
    let g = reg.latest();
    assert_eq!(
        status(&reg, &store, "(type (ref alice) Auditor)"),
        Status::UNKNOWN,
        "absent membership is UNKNOWN"
    );
    let cp = Store::prepare_assertion(&reg, "ctx", "(type (ref alice) Auditor)").unwrap();
    assert_eq!(cp.generation(), g);
    store.record_assertion(&cp, "p");
    admit(
        &reg,
        &mut store,
        "r1",
        true,
        "(type (ref alice) Auditor)",
        "owner:registrar",
    )
    .unwrap();
    assert_eq!(
        status(&reg, &store, "(type (ref alice) Auditor)"),
        Status::SUPPORTED
    );
}

#[test]
fn equality_is_exact_and_typed() {
    let reg = base();
    let store = Store::default();
    assert_eq!(
        status(&reg, &store, "(equal (ref alice) (ref alice))"),
        Status::SUPPORTED
    );
    assert_eq!(
        status(&reg, &store, "(equal (ref alice) (ref bob))"),
        Status::REFUTED
    );
    assert_eq!(
        status(&reg, &store, "(equal (value i64 0) (value i64 0))"),
        Status::SUPPORTED
    );
    assert_eq!(
        status(&reg, &store, "(equal (value str 61) (value str 62))"),
        Status::REFUTED
    );
    assert_eq!(
        err_of(&reg, "(equal (value i64 0) (value u64 0))"),
        "TypeMismatch(EQUAL_TYPES)"
    );
    assert_eq!(
        err_of(&reg, "(equal (ref alice) (value u64 0))"),
        "TypeMismatch(EQUAL_TYPES)"
    );
}

#[test]
fn literal_rules_are_exact() {
    let reg = base();
    assert_eq!(
        err_of(&reg, "(equal (value i64 -0) (value i64 0))"),
        "InvalidExpression(BAD_LITERAL)"
    );
    assert_eq!(
        err_of(&reg, "(equal (value i64 007) (value i64 7))"),
        "InvalidExpression(BAD_LITERAL)"
    );
    assert_eq!(
        err_of(&reg, "(equal (value u64 -1) (value u64 1))"),
        "InvalidExpression(BAD_LITERAL)"
    );
    assert_eq!(
        err_of(&reg, "(equal (value str ) (value str 61))"),
        "InvalidExpression(SYNTAX)"
    );
    assert_eq!(
        err_of(&reg, "(equal (value str ff) (value str 61))"),
        "InvalidExpression(BAD_UTF8)"
    );
}

#[test]
fn empty_string_is_a_valid_str_value() {
    let reg = base();
    // Amendment 02 section 1: `(value str empty)` is a valid str literal, equal only to itself.
    let empty = Literal::Str(String::new());
    assert_eq!(empty.canonical(), "(value str empty)");
    assert_eq!(empty.token(), "str:empty");
    assert_eq!(Literal::parse("str", "empty").unwrap(), empty);
    // Non-empty strings never collide with the empty payload.
    assert_eq!(Literal::Str("e".into()).canonical(), "(value str 65)");
    assert_ne!(
        Literal::Str(String::new()).canonical(),
        Literal::Str("e".into()).canonical()
    );
    // The empty payload must not be hex: `""` and `emptyX` are rejected.
    assert!(Literal::parse("str", "").is_err());
    assert!(Literal::parse("str", "emptyX").is_err());
    // Equality of two empty strings is TRUE; empty vs non-empty is FALSE.
    let store = Store::default();
    assert_eq!(
        status(&reg, &store, "(equal (value str empty) (value str empty))"),
        Status::SUPPORTED
    );
    assert_eq!(
        status(&reg, &store, "(equal (value str empty) (value str 61))"),
        Status::REFUTED
    );
}

#[test]
fn lexical_scope_rejects_unbound_variables_even_in_empty_domains() {
    let reg = base();
    assert_eq!(
        err_of(
            &reg,
            "(exists $x nobody (rel OWNS@1 (owner $y) (property (ref key))))"
        ),
        "ScopeViolation(UNBOUND_VARIABLE)"
    );
    assert_eq!(
        err_of(
            &reg,
            "(and (exists $x people true) (rel OWNS@1 (owner $x) (property (ref key))))"
        ),
        "ScopeViolation(UNBOUND_VARIABLE)"
    );
}

#[test]
fn type_errors_are_rejected_inside_empty_domain_bodies() {
    let reg = base();
    assert_eq!(
        err_of(&reg, "(exists $x nobody (equal $x (value i64 1)))"),
        "TypeMismatch(EQUAL_TYPES)"
    );
}

#[test]
fn quantifier_binder_takes_domain_member_type() {
    let reg = base();
    let store = Store::default();
    assert_eq!(
        status(&reg, &store, "(exists $x people (equal $x (ref alice)))"),
        Status::SUPPORTED
    );
}

#[test]
fn reserved_and_unknown_heads_are_distinct() {
    let reg = base();
    assert_eq!(
        err_of(&reg, "(believes (ref alice) true)"),
        "UnsupportedInstruction(believes)"
    );
    assert_eq!(
        err_of(&reg, "(frobnicate true)"),
        "InvalidExpression(SYNTAX)"
    );
}

#[test]
fn nested_quantifier_and_shadowing_resolve_to_innermost_binder() {
    let reg = base();
    let store = Store::default();
    let src = "(exists $x people (exists $x people (equal $x (ref bob))))";
    assert_eq!(status(&reg, &store, src), Status::SUPPORTED);
}

#[test]
fn alpha_equivalent_binders_have_identical_identity() {
    let reg = base();
    let snap = reg.snapshot(1).unwrap();
    let a = validate_closed(
        "(exists $x people (rel OWNS@1 (owner $x) (property (ref key))))",
        snap,
        "ctx",
    )
    .unwrap();
    let b = validate_closed(
        "(exists $y people (rel OWNS@1 (owner $y) (property (ref key))))",
        snap,
        "ctx",
    )
    .unwrap();
    assert_eq!(a.canonical(), b.canonical());
    let (ia, ib) = (
        canon::identities(&a, snap, "p", 0),
        canon::identities(&b, snap, "p", 0),
    );
    assert_eq!(ia.semantic, ib.semantic);
    assert_eq!(ia.instance, ib.instance);
    assert_ne!(
        ia.source, ib.source,
        "binder names are part of the written source only"
    );
}

#[test]
fn source_text_changes_source_identity_but_not_semantic_identity() {
    let reg = base();
    let snap = reg.snapshot(1).unwrap();
    let p = validate_closed(
        "(and (rel OWNS@1 (owner (ref alice)) (property (ref key))) true)",
        snap,
        "ctx",
    )
    .unwrap();
    let q = validate_closed(
        "(and true (rel OWNS@1 (owner (ref alice)) (property (ref key))))",
        snap,
        "ctx",
    )
    .unwrap();
    let ip = canon::identities(&p, snap, "p", 0);
    let iq = canon::identities(&q, snap, "p", 0);
    assert_ne!(ip.source, iq.source);
    assert_eq!(ip.semantic, iq.semantic);
}

// ---------- canonicalization (contract section 5) ----------

#[test]
fn and_is_commutative_flattened_and_deduplicated() {
    let reg = base();
    let snap = reg.snapshot(1).unwrap();
    let c = |s: &str| {
        validate_closed(s, snap, "ctx")
            .unwrap()
            .canonical()
            .to_string()
    };
    let p = "(rel OWNS@1 (owner (ref alice)) (property (ref key)))";
    let q = "(rel AGE@1 (person (ref bob)) (years (value u64 30)))";
    assert_eq!(c(&format!("(and {p} {q})")), c(&format!("(and {q} {p})")));
    assert_eq!(
        c(&format!("(and (and {p} {q}) {p})")),
        c(&format!("(and {p} {q})")),
        "flatten and dedupe"
    );
    assert_eq!(
        c(&format!("(and {p} {p})")),
        c(p),
        "single operand collapses"
    );
    assert_eq!(c(&format!("(or {p} {q})")), c(&format!("(or {q} {p})")));
}

#[test]
fn negation_is_not_canonicalized() {
    let reg = base();
    let snap = reg.snapshot(1).unwrap();
    let c = |s: &str| {
        validate_closed(s, snap, "ctx")
            .unwrap()
            .canonical()
            .to_string()
    };
    let p = "(rel OWNS@1 (owner (ref alice)) (property (ref key)))";
    assert_ne!(
        c(&format!("(not (not {p}))")),
        c(p),
        "double negation is only logically equivalent"
    );
}

#[test]
fn distinct_expressions_keep_distinct_canonical_forms() {
    // Guards defect D12: the encoding must be injective on the cases below.
    let reg = base();
    let snap = reg.snapshot(1).unwrap();
    let c = |s: &str| {
        validate_closed(s, snap, "ctx")
            .unwrap()
            .canonical()
            .to_string()
    };
    assert_ne!(c("(exists $x people true)"), c("(exists $x things true)"));
    assert_ne!(
        c("(equal (ref alice) (ref bob))"),
        c("(equal (ref bob) (ref alice))")
    );
    assert_ne!(
        c("(equal (value u64 1) (value u64 1))"),
        c("(equal (value i64 1) (value i64 1))")
    );
}

// ---------- A2: assertions, admission, context isolation ----------

#[test]
fn assert_does_not_admit_evidence() {
    let reg = base();
    let mut store = Store::default();
    let cp = Store::prepare_assertion(&reg, "ctx", OWNS_AK).unwrap();
    store.record_assertion(&cp, "p");
    assert_eq!(status(&reg, &store, OWNS_AK), Status::UNKNOWN);
    assert_eq!(store.context("ctx").unwrap().evidence_generation(), 0);
}

#[test]
fn positive_admission_gives_supported_and_negative_gives_both() {
    let reg = base();
    let mut store = Store::default();
    admit(&reg, &mut store, "r1", true, OWNS_AK, "owner:curator").unwrap();
    assert_eq!(status(&reg, &store, OWNS_AK), Status::SUPPORTED);
    admit(&reg, &mut store, "r2", false, OWNS_AK, "owner:curator").unwrap();
    assert_eq!(status(&reg, &store, OWNS_AK), Status::BOTH);
    assert_eq!(
        status(&reg, &store, &format!("(not {OWNS_AK})")),
        Status::BOTH
    );
    assert_eq!(
        status(&reg, &store, OWNS_BL),
        Status::UNKNOWN,
        "unrelated atom stays UNKNOWN"
    );
}

#[test]
fn contradiction_does_not_infer_unrelated_propositions() {
    let reg = base();
    let mut store = Store::default();
    admit(&reg, &mut store, "r1", true, OWNS_AK, "owner:c").unwrap();
    admit(&reg, &mut store, "r2", false, OWNS_AK, "owner:c").unwrap();
    // An unrelated atom is never inferred from a contradiction.
    assert_eq!(status(&reg, &store, OWNS_BL), Status::UNKNOWN);
    // Declared algebra: AND takes negative support from either operand, so BOTH AND UNKNOWN is REFUTED.
    assert_eq!(
        status(&reg, &store, &format!("(and {OWNS_AK} {OWNS_BL})")),
        Status::REFUTED
    );
}

#[test]
fn assertion_source_must_match_atom() {
    let reg = base();
    let mut store = Store::default();
    let cp = Store::prepare_assertion(&reg, "ctx", OWNS_AK).unwrap();
    store.record_assertion(&cp, "p");
    let err = admit(&reg, &mut store, "r1", true, OWNS_BL, "assertion:A1").unwrap_err();
    assert_eq!(err.to_string(), "AdmissionRejected(SOURCE_MISMATCH)");
    let err = admit(&reg, &mut store, "r1", true, OWNS_AK, "assertion:A9").unwrap_err();
    assert_eq!(err.to_string(), "AdmissionRejected(SOURCE_MISMATCH)");
    assert_eq!(
        store.context("ctx").unwrap().evidence_generation(),
        0,
        "rejections mutate nothing"
    );
}

#[test]
fn admission_requires_ground_atomic_and_valid_source() {
    let reg = base();
    let mut store = Store::default();
    let e = admit(&reg, &mut store, "r1", true, "(and true true)", "owner:c").unwrap_err();
    assert_eq!(e.to_string(), "AdmissionRejected(NOT_GROUND_ATOMIC)");
    let e = admit(&reg, &mut store, "r1", true, OWNS_AK, "carol").unwrap_err();
    assert_eq!(e.to_string(), "AdmissionRejected(BAD_SOURCE)");
    let e = admit(&reg, &mut store, "r1", true, OWNS_AK, "owner:bad label").unwrap_err();
    assert_eq!(e.to_string(), "AdmissionRejected(BAD_SOURCE)");
}

#[test]
fn receipt_replay_is_idempotent_and_conflicts_are_refused() {
    let reg = base();
    let mut store = Store::default();
    assert_eq!(
        admit(&reg, &mut store, "r1", true, OWNS_AK, "owner:c").unwrap(),
        Admission::Accepted { sequence: 1 }
    );
    assert_eq!(
        admit(&reg, &mut store, "r1", true, OWNS_AK, "owner:c").unwrap(),
        Admission::Replayed { sequence: 1 }
    );
    let e = admit(&reg, &mut store, "r1", false, OWNS_AK, "owner:c").unwrap_err();
    assert_eq!(e.to_string(), "AdmissionRejected(RECEIPT_CONFLICT)");
    assert_eq!(store.context("ctx").unwrap().admitted().len(), 1);
}

#[test]
fn contexts_are_isolated() {
    let reg = base();
    let mut store = Store::default();
    admit(&reg, &mut store, "r1", true, OWNS_AK, "owner:c").unwrap();
    let other = eval::ask(
        &reg,
        &store,
        "other",
        reg.latest(),
        DEFAULT_BUDGET,
        OWNS_AK,
        "t",
    )
    .unwrap();
    assert_eq!(other.completion, Completion::Complete(Status::UNKNOWN));
}

#[test]
fn evidence_generation_snapshot_excludes_later_records() {
    let reg = base();
    let mut store = Store::default();
    admit(&reg, &mut store, "r1", true, OWNS_AK, "owner:c").unwrap();
    let before = run(&reg, &store, OWNS_BK);
    admit(&reg, &mut store, "r2", true, OWNS_BK, "owner:c").unwrap();
    assert_eq!(before.completion, Completion::Complete(Status::UNKNOWN));
    assert_eq!(
        before.snapshot.evidence_generation, 1,
        "snapshot taken before r2 was admitted"
    );
    assert_eq!(status(&reg, &store, OWNS_BK), Status::SUPPORTED);
}

// ---------- A3: quantification (contract section 13) ----------

#[test]
fn complete_domain_empty_identities() {
    let reg = base();
    let store = Store::default();
    assert_eq!(
        status(&reg, &store, "(exists $x nobody false)"),
        Status::REFUTED
    );
    assert_eq!(
        status(&reg, &store, "(forall $x nobody false)"),
        Status::SUPPORTED
    );
}

#[test]
fn incomplete_empty_domain_is_unknown() {
    let reg = base();
    let store = Store::default();
    assert_eq!(
        status(&reg, &store, "(exists $x unknown true)"),
        Status::UNKNOWN
    );
    assert_eq!(
        status(&reg, &store, "(forall $x unknown false)"),
        Status::UNKNOWN
    );
}

#[test]
fn known_existential_witness_is_supported() {
    let reg = base();
    let mut store = Store::default();
    admit(&reg, &mut store, "r1", true, OWNS_AK, "owner:c").unwrap();
    assert_eq!(
        status(
            &reg,
            &store,
            "(exists $x people (rel OWNS@1 (owner $x) (property (ref key))))"
        ),
        Status::SUPPORTED
    );
}

#[test]
fn complete_domain_existential_refutation() {
    let reg = base();
    let mut store = Store::default();
    admit(&reg, &mut store, "r1", false, OWNS_AK, "owner:c").unwrap();
    admit(&reg, &mut store, "r2", false, OWNS_BK, "owner:c").unwrap();
    assert_eq!(
        status(
            &reg,
            &store,
            "(exists $x people (rel OWNS@1 (owner $x) (property (ref key))))"
        ),
        Status::REFUTED
    );
}

#[test]
fn known_universal_counterexample_refutes_complete_forall() {
    let reg = base();
    let mut store = Store::default();
    admit(&reg, &mut store, "r1", true, OWNS_AK, "owner:c").unwrap();
    admit(&reg, &mut store, "r2", false, OWNS_BK, "owner:c").unwrap();
    assert_eq!(
        status(
            &reg,
            &store,
            "(forall $x people (rel OWNS@1 (owner $x) (property (ref key))))"
        ),
        Status::REFUTED
    );
}

#[test]
fn complete_domain_universal_support() {
    let reg = base();
    let mut store = Store::default();
    admit(&reg, &mut store, "r1", true, OWNS_AK, "owner:c").unwrap();
    admit(&reg, &mut store, "r2", true, OWNS_BK, "owner:c").unwrap();
    assert_eq!(
        status(
            &reg,
            &store,
            "(forall $x people (rel OWNS@1 (owner $x) (property (ref key))))"
        ),
        Status::SUPPORTED
    );
}

#[test]
fn incomplete_domain_never_refutes_existential() {
    let reg = base();
    let mut store = Store::default();
    // Negative evidence for every member of an incomplete domain never refutes EXISTS.
    admit(
        &reg,
        &mut store,
        "r1",
        false,
        "(rel OWNS@1 (owner (ref alice)) (property (ref key)))",
        "owner:c",
    )
    .unwrap();
    admit(
        &reg,
        &mut store,
        "r2",
        false,
        "(rel OWNS@1 (owner (ref alice)) (property (ref lock)))",
        "owner:c",
    )
    .unwrap();
    assert_eq!(
        status(
            &reg,
            &store,
            "(exists $x things (rel OWNS@1 (owner (ref alice)) (property $x)))"
        ),
        Status::UNKNOWN
    );
}

#[test]
fn incomplete_domain_never_supports_universal() {
    let reg = base();
    let mut store = Store::default();
    // Positive evidence for every member of an incomplete domain never supports FOR_ALL.
    admit(
        &reg,
        &mut store,
        "r1",
        true,
        "(rel OWNS@1 (owner (ref alice)) (property (ref key)))",
        "owner:c",
    )
    .unwrap();
    admit(
        &reg,
        &mut store,
        "r2",
        true,
        "(rel OWNS@1 (owner (ref alice)) (property (ref lock)))",
        "owner:c",
    )
    .unwrap();
    assert_eq!(
        status(
            &reg,
            &store,
            "(forall $x things (rel OWNS@1 (owner (ref alice)) (property $x)))"
        ),
        Status::UNKNOWN
    );
}

#[test]
fn incomplete_domain_existential_witness_supports() {
    let reg = base();
    let mut store = Store::default();
    admit(
        &reg,
        &mut store,
        "r1",
        true,
        "(rel OWNS@1 (owner (ref alice)) (property (ref lock)))",
        "owner:c",
    )
    .unwrap();
    assert_eq!(
        status(
            &reg,
            &store,
            "(exists $x things (rel OWNS@1 (owner (ref alice)) (property $x)))"
        ),
        Status::SUPPORTED
    );
}

#[test]
fn incomplete_domain_universal_counterexample_refutes() {
    let reg = base();
    let mut store = Store::default();
    admit(
        &reg,
        &mut store,
        "r1",
        false,
        "(rel OWNS@1 (owner (ref alice)) (property (ref lock)))",
        "owner:c",
    )
    .unwrap();
    assert_eq!(
        status(
            &reg,
            &store,
            "(forall $x things (rel OWNS@1 (owner (ref alice)) (property $x)))"
        ),
        Status::REFUTED
    );
}

#[test]
fn budget_exhaustion_yields_incomplete_not_unknown() {
    let reg = base();
    let store = Store::default();
    let src = "(exists $x people (rel OWNS@1 (owner $x) (property (ref key))))";
    // Steps: EXISTS node 1, then per member 1 for the iteration and 1 for the body.
    let short = eval::ask(&reg, &store, "ctx", 1, 4, src, "t").unwrap();
    assert_eq!(
        short.completion,
        Completion::Incomplete(Cause::BudgetExhausted)
    );
    assert_eq!(short.steps, 4);
    let exact = eval::ask(&reg, &store, "ctx", 1, 5, src, "t").unwrap();
    assert_eq!(exact.completion, Completion::Complete(Status::UNKNOWN));
    assert_eq!(exact.steps, 5);
}

#[test]
fn budget_above_declared_maximum_is_refused() {
    let reg = base();
    let store = Store::default();
    let e = eval::ask(&reg, &store, "ctx", 1, DEFAULT_BUDGET + 1, "true", "t").unwrap_err();
    assert_eq!(e.to_string(), "ResourceLimit(STEPS)");
}

#[test]
fn nested_quantification_is_evaluated() {
    let reg = base();
    let mut store = Store::default();
    // alice owns herself and bob; nobody else is recorded.
    admit(
        &reg,
        &mut store,
        "r1",
        true,
        "(rel OWNS@1 (owner (ref alice)) (property (ref alice)))",
        "owner:c",
    )
    .unwrap();
    admit(
        &reg,
        &mut store,
        "r2",
        true,
        "(rel OWNS@1 (owner (ref alice)) (property (ref bob)))",
        "owner:c",
    )
    .unwrap();
    // For a = alice, every person is owned by alice: SUPPORTED. The outer EXISTS inherits it.
    let alice_owns_all =
        "(exists $a people (forall $p people (rel OWNS@1 (owner $a) (property $p))))";
    assert_eq!(status(&reg, &store, alice_owns_all), Status::SUPPORTED);
    // For a = bob nothing is recorded, so the universal over people is UNKNOWN, and so is the
    // outer universal over people.
    let everyone_owns_all =
        "(forall $a people (forall $p people (rel OWNS@1 (owner $a) (property $p))))";
    assert_eq!(status(&reg, &store, everyone_owns_all), Status::UNKNOWN);
}

#[test]
fn shadowed_binder_in_nested_forall_uses_inner_value() {
    let reg = base();
    let store = Store::default();
    // Inner $x shadows outer $x. Both are over the complete people domain. Equality of a member
    // with itself is SUPPORTED and of distinct members REFUTED, so FOR_ALL over people is REFUTED.
    let src = "(forall $x people (forall $x people (equal $x (ref alice))))";
    assert_eq!(status(&reg, &store, src), Status::REFUTED);
}

// ---------- queries: ASK and FIND (contract section 15) ----------

#[test]
fn find_classifies_each_candidate() {
    let reg = base();
    let mut store = Store::default();
    admit(&reg, &mut store, "r1", true, OWNS_AK, "owner:c").unwrap();
    admit(&reg, &mut store, "r2", false, OWNS_BK, "owner:c").unwrap();
    let r = eval::find(
        &reg,
        &store,
        "ctx",
        1,
        DEFAULT_BUDGET,
        "(find $x people (rel OWNS@1 (owner $x) (property (ref key))))",
        "test:prov",
    )
    .unwrap();
    assert_eq!(r.completion, FindCompletion::Complete);
    assert_eq!(
        r.classes,
        vec![
            ("alice".to_string(), Status::SUPPORTED),
            ("bob".to_string(), Status::REFUTED)
        ]
    );
    assert_eq!(r.bucket(Status::SUPPORTED), vec!["alice"]);
}

#[test]
fn find_reports_contradictions_as_both() {
    let reg = base();
    let mut store = Store::default();
    admit(&reg, &mut store, "r1", true, OWNS_AK, "owner:c").unwrap();
    admit(&reg, &mut store, "r2", false, OWNS_AK, "owner:c").unwrap();
    let r = eval::find(
        &reg,
        &store,
        "ctx",
        1,
        DEFAULT_BUDGET,
        "(find $x people (rel OWNS@1 (owner $x) (property (ref key))))",
        "test:prov",
    )
    .unwrap();
    assert_eq!(r.bucket(Status::BOTH), vec!["alice"]);
}

#[test]
fn find_interrupted_by_budget_lists_next_candidate() {
    let reg = base();
    let store = Store::default();
    // FIND candidate costs 1 plus body 1, so budget 2 classifies alice (2 steps) and stops at bob.
    let r = eval::find(
        &reg,
        &store,
        "ctx",
        1,
        2,
        "(find $x people (rel OWNS@1 (owner $x) (property (ref key))))",
        "test:prov",
    )
    .unwrap();
    assert_eq!(r.classes.len(), 1);
    assert_eq!(
        r.completion,
        FindCompletion::Incomplete {
            cause: Cause::BudgetExhausted,
            next: "bob".to_string()
        }
    );
}

#[test]
fn find_is_read_only() {
    let reg = base();
    let mut store = Store::default();
    admit(&reg, &mut store, "r1", true, OWNS_AK, "owner:c").unwrap();
    let before = store.clone();
    let _ = eval::find(
        &reg,
        &store,
        "ctx",
        1,
        DEFAULT_BUDGET,
        "(find $x people (rel OWNS@1 (owner $x) (property (ref key))))",
        "test:prov",
    );
    let _ = eval::ask(&reg, &store, "ctx", 1, DEFAULT_BUDGET, OWNS_AK, "t");
    assert_eq!(
        before, store,
        "queries change no receipts, evidence or assertions"
    );
}

#[test]
fn find_validates_its_variable_scope() {
    let reg = base();
    let snap = reg.snapshot(1).unwrap();
    let e = validate_find(
        "(find $x people (rel OWNS@1 (owner $y) (property (ref key))))",
        snap,
        "ctx",
    )
    .unwrap_err();
    assert_eq!(e.to_string(), "ScopeViolation(UNBOUND_VARIABLE)");
}

// ---------- A1: registry generations ----------

#[test]
fn published_generations_are_immutable_and_replayable() {
    let mut reg = base();
    let g1 = reg.latest();
    reg.declare_entity("carol").unwrap();
    let g2 = reg.publish().unwrap();
    assert_eq!(g2, g1 + 1);
    let store = Store::default();
    let on_old = eval::ask(
        &reg,
        &store,
        "ctx",
        g1,
        DEFAULT_BUDGET,
        "(rel OWNS@1 (owner (ref carol)) (property (ref key)))",
        "t",
    );
    assert_eq!(
        on_old.unwrap_err().to_string(),
        "InvalidExpression(UNKNOWN_ENTITY)"
    );
    let on_new = eval::ask(
        &reg,
        &store,
        "ctx",
        g2,
        DEFAULT_BUDGET,
        "(rel OWNS@1 (owner (ref carol)) (property (ref key)))",
        "t",
    )
    .unwrap();
    assert_eq!(on_new.completion, Completion::Complete(Status::UNKNOWN));
    assert_eq!(on_new.snapshot.registry_generation, g2);
    assert_eq!(on_new.snapshot.domain_generation, g2);
}

#[test]
fn unpublished_generation_is_a_mismatch() {
    let reg = base();
    let e = eval::ask(
        &reg,
        &Store::default(),
        "ctx",
        reg.latest() + 5,
        DEFAULT_BUDGET,
        "true",
        "t",
    )
    .unwrap_err();
    assert_eq!(e.to_string(), "GenerationMismatch");
    assert_eq!(e.class(), Class::GenerationMismatch);
}

#[test]
fn conflicting_redeclaration_is_refused_and_identical_is_a_no_op() {
    let mut reg = base();
    let same = Signature::new(
        "OWNS",
        1,
        vec![
            ("owner".into(), Type::Entity),
            ("property".into(), Type::Entity),
        ],
    )
    .unwrap();
    reg.declare_predicate(same).unwrap();
    let different = Signature::new("OWNS", 1, vec![("owner".into(), Type::Entity)]).unwrap();
    reg.declare_predicate(different).unwrap();
    assert_eq!(
        reg.publish().unwrap_err().to_string(),
        "RegistryRejected(CONFLICTING_DEFINITION)"
    );
}

#[test]
fn failed_publish_installs_nothing_and_keeps_pending() {
    let mut reg = base();
    let before = reg.latest();
    reg.declare_domain(
        "ctx",
        "ghosts",
        Type::Entity,
        true,
        vec![Member::Entity("nobody".into())],
    )
    .unwrap();
    assert_eq!(
        reg.publish().unwrap_err().to_string(),
        "RegistryRejected(UNKNOWN_ENTITY)"
    );
    assert_eq!(reg.latest(), before, "no generation installed");
    reg.declare_entity("nobody").unwrap();
    assert_eq!(
        reg.publish().unwrap(),
        before + 1,
        "pending batch still intact"
    );
}

#[test]
fn duplicate_domain_members_and_wrong_member_type_are_refused() {
    let mut reg = Registry::new();
    let twice = vec![Member::Entity("a".into()), Member::Entity("a".into())];
    reg.declare_domain("c", "d", Type::Entity, true, twice)
        .unwrap();
    assert_eq!(
        reg.publish().unwrap_err().to_string(),
        "RegistryRejected(DUPLICATE_MEMBER)"
    );
    reg.discard_pending();
    reg.declare_domain("c", "d", Type::Bool, true, vec![Member::Entity("a".into())])
        .unwrap();
    assert_eq!(
        reg.publish().unwrap_err().to_string(),
        "RegistryRejected(MEMBER_TYPE)"
    );
    assert_eq!(reg.latest(), 0);
}

#[test]
fn value_domains_support_quantification() {
    let mut reg = base();
    reg.declare_domain(
        "ctx",
        "ages",
        Type::U64,
        true,
        vec![
            Member::Lit(grimoire_k0::Literal::U64(30)),
            Member::Lit(grimoire_k0::Literal::U64(40)),
        ],
    )
    .unwrap();
    reg.publish().unwrap();
    let mut store = Store::default();
    admit(
        &reg,
        &mut store,
        "r1",
        true,
        "(rel AGE@1 (person (ref alice)) (years (value u64 40)))",
        "owner:c",
    )
    .unwrap();
    assert_eq!(
        status(
            &reg,
            &store,
            "(exists $n ages (rel AGE@1 (person (ref alice)) (years $n)))"
        ),
        Status::SUPPORTED
    );
    assert_eq!(
        status(
            &reg,
            &store,
            "(forall $n ages (rel AGE@1 (person (ref alice)) (years $n)))"
        ),
        Status::UNKNOWN
    );
}

// ---------- reserved heads and resource limits (sections 8, 10) ----------

#[test]
fn depth_and_node_limits_are_declared_outcomes() {
    let reg = base();
    let deep = format!("{}true{}", "(not ".repeat(130), ")".repeat(130));
    assert_eq!(err_of(&reg, &deep), "ResourceLimit(DEPTH)");
    let wide = format!("(and {})", "true ".repeat(4100));
    assert_eq!(err_of(&reg, &wide), "ResourceLimit(NODES)");
}

#[test]
fn arity_identifier_and_literal_limits_are_declared_outcomes() {
    let reg = base();
    let long_id = "a".repeat(65);
    assert_eq!(
        err_of(&reg, &format!("(equal (ref {long_id}) (ref alice))")),
        "ResourceLimit(IDENTIFIER)"
    );
    let big = format!(
        "(equal (value str {}) (value str {}))",
        "61".repeat(257),
        "61".repeat(257)
    );
    assert_eq!(err_of(&reg, &big), "ResourceLimit(LITERAL)");
}

#[test]
fn unknown_domain_in_quantifier_is_rejected() {
    let reg = base();
    assert_eq!(
        err_of(&reg, "(exists $x nowhere true)"),
        "InvalidExpression(UNKNOWN_DOMAIN)"
    );
}

#[test]
fn connective_arity_below_two_is_rejected() {
    let reg = base();
    assert_eq!(err_of(&reg, "(and true)"), "InvalidExpression(ARITY)");
}

// Negation must change a non-fixed status. UNKNOWN and BOTH are fixed points of NOT, so tests
// that only use them cannot detect a NOT that does nothing (defect D04).
#[test]
fn negation_swaps_supported_and_refuted_in_evaluation() {
    let reg = base();
    let mut store = Store::default();
    admit(&reg, &mut store, "r1", true, OWNS_AK, "owner:c").unwrap();
    admit(&reg, &mut store, "r2", false, OWNS_BL, "owner:c").unwrap();
    assert_eq!(status(&reg, &store, OWNS_AK), Status::SUPPORTED);
    assert_eq!(
        status(&reg, &store, &format!("(not {OWNS_AK})")),
        Status::REFUTED
    );
    assert_eq!(status(&reg, &store, OWNS_BL), Status::REFUTED);
    assert_eq!(
        status(&reg, &store, &format!("(not {OWNS_BL})")),
        Status::SUPPORTED
    );
}

// Exhaustive algebra laws over all four statuses (contract section 12), checked on every triple.
#[test]
fn algebra_laws_hold_exhaustively() {
    use Status as S;
    let all = [S::UNKNOWN, S::SUPPORTED, S::REFUTED, S::BOTH];
    // Information order: componentwise implication of polarities.
    let below = |a: S, b: S| (!a.pos || b.pos) && (!a.neg || b.neg);
    for a in all {
        assert_eq!(a.and(a), a, "AND idempotent");
        assert_eq!(a.or(a), a, "OR idempotent");
        assert_eq!(a.and(a.or(S::BOTH)), a, "absorption with BOTH");
        assert_eq!(a.or(a.and(S::UNKNOWN)), a, "absorption with UNKNOWN");
        assert_eq!(a.and(S::SUPPORTED), a, "SUPPORTED is the AND identity");
        assert_eq!(a.or(S::REFUTED), a, "REFUTED is the OR identity");
        assert_eq!(a.not().not(), a, "double negation");
        for b in all {
            for c in all {
                assert_eq!(a.and(b).and(c), a.and(b.and(c)), "AND associative");
                assert_eq!(a.or(b).or(c), a.or(b.or(c)), "OR associative");
                if below(a, b) {
                    assert!(
                        below(a.and(c), b.and(c)),
                        "AND monotone in the information order"
                    );
                    assert!(
                        below(a.or(c), b.or(c)),
                        "OR monotone in the information order"
                    );
                    assert!(
                        below(a.not(), b.not()),
                        "NOT monotone in the information order"
                    );
                }
            }
        }
    }
    // NOT(P) AND P never yields SUPPORTED unless P is SUPPORTED and NOT(P) is SUPPORTED: no
    // classical inference; contradiction stays BOTH.
    assert_eq!(S::BOTH.and(S::BOTH.not()), S::BOTH);
    assert_eq!(S::UNKNOWN.and(S::UNKNOWN.not()), S::UNKNOWN);
}

// Static scope boundaries (contract section 4): a free variable is rejected wherever it occurs,
// including at the expression root, under nested quantifiers, and in branches that would never
// be evaluated. Expression validity is decided statically, not by reachability.
#[test]
fn free_variable_at_expression_root_is_rejected() {
    let reg = base();
    assert_eq!(
        err_of(&reg, "(rel OWNS@1 (owner $x) (property (ref key)))"),
        "ScopeViolation(UNBOUND_VARIABLE)"
    );
}

#[test]
fn free_variable_in_short_circuitable_branch_is_rejected() {
    let reg = base();
    assert_eq!(
        err_of(
            &reg,
            "(or true (rel OWNS@1 (owner $z) (property (ref key))))"
        ),
        "ScopeViolation(UNBOUND_VARIABLE)"
    );
}

#[test]
fn free_variable_in_nested_quantification_is_rejected() {
    let reg = base();
    assert_eq!(
        err_of(
            &reg,
            "(exists $x people (forall $y people (rel OWNS@1 (owner $x) (property $z))))"
        ),
        "ScopeViolation(UNBOUND_VARIABLE)"
    );
}

// NOT(NOT(P)) gives the same status as P in evaluation (contract section 25: logical equivalence
// by evaluation agreement, without identical canonical identity).
#[test]
fn double_negation_agrees_in_evaluation_for_every_status() {
    let reg = base();
    let mut store = Store::default();
    admit(&reg, &mut store, "r1", true, OWNS_AK, "owner:c").unwrap();
    admit(&reg, &mut store, "r2", false, OWNS_AK, "owner:c").unwrap();
    admit(&reg, &mut store, "r3", false, OWNS_BK, "owner:c").unwrap();
    for p in [OWNS_AK, OWNS_BK, OWNS_BL] {
        let nn = format!("(not (not {p}))");
        assert_eq!(status(&reg, &store, &nn), status(&reg, &store, p), "{p}");
    }
}

// CT-05e: a variable used after its binder has closed is outside scope and is rejected.
#[test]
fn variable_escaping_its_binder_is_rejected() {
    let reg = base();
    assert_eq!(
        err_of(
            &reg,
            "(and (exists $x people (rel OWNS@1 (owner $x) (property (ref key)))) (rel OWNS@1 (owner $x) (property (ref key))))"
        ),
        "ScopeViolation(UNBOUND_VARIABLE)"
    );
}

// CT-05f: an ill-typed operand inside a branch that short-circuiting would skip is still rejected.
#[test]
fn type_error_in_unevaluated_branch_is_rejected() {
    let reg = base();
    assert_eq!(
        err_of(&reg, "(or true (equal (ref alice) (value u64 1)))"),
        "TypeMismatch(EQUAL_TYPES)"
    );
}

// Explicit AND and OR tables over all sixteen ordered pairs (contract section 12). Each cell is
// derived by hand from the definitions: AND pos = a.pos & b.pos, neg = a.neg | b.neg;
// OR pos = a.pos | b.pos, neg = a.neg & b.neg. Rows are the left operand, columns the right,
// in the order UNKNOWN, SUPPORTED, REFUTED, BOTH.
#[test]
fn and_table_matches_definition_for_all_sixteen_cases() {
    use Status as S;
    let order = [S::UNKNOWN, S::SUPPORTED, S::REFUTED, S::BOTH];
    let expected = [
        [S::UNKNOWN, S::UNKNOWN, S::REFUTED, S::REFUTED],
        [S::UNKNOWN, S::SUPPORTED, S::REFUTED, S::BOTH],
        [S::REFUTED, S::REFUTED, S::REFUTED, S::REFUTED],
        [S::REFUTED, S::BOTH, S::REFUTED, S::BOTH],
    ];
    for (i, a) in order.iter().enumerate() {
        for (j, b) in order.iter().enumerate() {
            assert_eq!(a.and(*b), expected[i][j], "AND row {i} column {j}");
        }
    }
}

#[test]
fn or_table_matches_definition_for_all_sixteen_cases() {
    use Status as S;
    let order = [S::UNKNOWN, S::SUPPORTED, S::REFUTED, S::BOTH];
    let expected = [
        [S::UNKNOWN, S::SUPPORTED, S::UNKNOWN, S::SUPPORTED],
        [S::SUPPORTED, S::SUPPORTED, S::SUPPORTED, S::SUPPORTED],
        [S::UNKNOWN, S::SUPPORTED, S::REFUTED, S::BOTH],
        [S::SUPPORTED, S::SUPPORTED, S::BOTH, S::BOTH],
    ];
    for (i, a) in order.iter().enumerate() {
        for (j, b) in order.iter().enumerate() {
            assert_eq!(a.or(*b), expected[i][j], "OR row {i} column {j}");
        }
    }
}
