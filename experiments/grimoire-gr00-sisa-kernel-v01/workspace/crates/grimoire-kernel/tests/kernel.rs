//! Conformance tests for the GR-00 kernel. Gate mapping: `GR00-CONFORMANCE-CONTRACT-V01.md` section 2.

use grimoire_kernel::algebra::Evidence;
use grimoire_kernel::eval::{ask, evaluate, Env};
use grimoire_kernel::fixture::run_text;
use grimoire_kernel::formula::parse;
use grimoire_kernel::ledger::Polarity;
use grimoire_kernel::model::Model;
use grimoire_kernel::KernelError;

const VALUES: [Evidence; 4] = [
    Evidence::UNKNOWN,
    Evidence::SUPPORTED,
    Evidence::REFUTED,
    Evidence::BOTH,
];

fn strings(items: &[&str]) -> Vec<String> {
    items.iter().map(|s| s.to_string()).collect()
}

fn base_model(entities: &[&str]) -> Model {
    let mut m = Model::new();
    m.registry.register("p1", 1).unwrap();
    m.registry.register("p2", 2).unwrap();
    m.declare_domain("dAll", true, &strings(entities)).unwrap();
    m
}

fn eval_str(m: &Model, context: &str, src: &str) -> Result<Evidence, KernelError> {
    let formula = parse(src, &m.registry)?;
    evaluate(m, context, &formula, &Env::new())
}

// G1: algebra laws over all 64 triples.
#[test]
fn algebra_laws() {
    for a in VALUES {
        for b in VALUES {
            for c in VALUES {
                assert_eq!(a.and(b), b.and(a));
                assert_eq!(a.or(b), b.or(a));
                assert_eq!(a.and(b).and(c), a.and(b.and(c)));
                assert_eq!(a.or(b).or(c), a.or(b.or(c)));
                assert_eq!(a.and(Evidence::SUPPORTED), a);
                assert_eq!(a.or(Evidence::REFUTED), a);
                assert_eq!(a.not().not(), a);
                assert_eq!(a.not().and(b.not()), a.or(b).not());
                assert_eq!(a.not().or(b.not()), a.and(b).not());
            }
        }
    }
    // Belnap known values.
    assert_eq!(Evidence::BOTH.and(Evidence::UNKNOWN), Evidence::REFUTED);
    assert_eq!(
        Evidence::SUPPORTED.and(Evidence::UNKNOWN),
        Evidence::UNKNOWN
    );
    assert_eq!(Evidence::REFUTED.or(Evidence::UNKNOWN), Evidence::UNKNOWN);
}

// G2: empty-domain identities.
#[test]
fn empty_domain_identities() {
    let mut m = Model::new();
    m.registry.register("p1", 1).unwrap();
    m.declare_domain("dNone", true, &[]).unwrap();
    m.declare_domain("dNoneInc", false, &[]).unwrap();
    assert_eq!(
        eval_str(&m, "c", "(exists $x dNone (apply p1 $x))").unwrap(),
        Evidence::REFUTED
    );
    assert_eq!(
        eval_str(&m, "c", "(forall $x dNone (apply p1 $x))").unwrap(),
        Evidence::SUPPORTED
    );
    assert_eq!(
        eval_str(&m, "c", "(exists $x dNoneInc (apply p1 $x))").unwrap(),
        Evidence::UNKNOWN
    );
    assert_eq!(
        eval_str(&m, "c", "(forall $x dNoneInc (apply p1 $x))").unwrap(),
        Evidence::UNKNOWN
    );
}

// G2: incomplete domains never claim absence.
#[test]
fn incomplete_never_claims_absence() {
    let mut m = Model::new();
    m.registry.register("p1", 1).unwrap();
    m.declare_domain("dInc", false, &strings(&["e0", "e1"]))
        .unwrap();
    m.assert_fact("c", Polarity::Negative, "p1", &strings(&["e0"]))
        .unwrap();
    m.assert_fact("c", Polarity::Negative, "p1", &strings(&["e1"]))
        .unwrap();
    // Every witness is refuted, but EXISTS must not claim that no other member exists.
    assert_eq!(
        eval_str(&m, "c", "(exists $x dInc (apply p1 $x))").unwrap(),
        Evidence::UNKNOWN
    );
    // FOR_ALL may report a refuted member.
    assert_eq!(
        eval_str(&m, "c", "(forall $x dInc (apply p1 $x))").unwrap(),
        Evidence::REFUTED
    );
    m.assert_fact("c", Polarity::Positive, "p1", &strings(&["e0"]))
        .unwrap();
    assert_eq!(
        eval_str(&m, "c", "(exists $x dInc (apply p1 $x))").unwrap(),
        Evidence::SUPPORTED
    );
}

// G3: closed-world defect injection. An absent assertion is UNKNOWN, never REFUTED.
#[test]
fn absent_is_unknown_not_refuted() {
    let m = base_model(&["e0", "e1"]);
    assert_eq!(
        eval_str(&m, "c", "(apply p1 e0)").unwrap(),
        Evidence::UNKNOWN
    );
    assert_eq!(
        eval_str(&m, "c", "(not (apply p1 e0))").unwrap(),
        Evidence::UNKNOWN
    );
    assert_eq!(
        eval_str(&m, "c", "(exists $x dAll (apply p1 $x))").unwrap(),
        Evidence::UNKNOWN
    );
}

// G4: duality NOT(EXISTS) = FOR_ALL NOT on a complete domain, over all 64 assertion states.
#[test]
fn duality_complete_domain_exhaustive() {
    let ents = ["e0", "e1", "e2"];
    let left_src = "(not (exists $x dAll (apply p1 $x)))";
    let right_src = "(forall $x dAll (not (apply p1 $x)))";
    for state in 0..64u32 {
        let mut m = base_model(&ents);
        for (i, e) in ents.iter().enumerate() {
            let bits = (state >> (2 * i)) & 3;
            if bits & 1 == 1 {
                m.assert_fact("c", Polarity::Positive, "p1", &strings(&[e]))
                    .unwrap();
            }
            if bits & 2 == 2 {
                m.assert_fact("c", Polarity::Negative, "p1", &strings(&[e]))
                    .unwrap();
            }
        }
        let left = eval_str(&m, "c", left_src).unwrap();
        let right = eval_str(&m, "c", right_src).unwrap();
        assert_eq!(left, right, "state {state}");
    }
}

// G5: context isolation and append-only history that keeps both polarities.
#[test]
fn context_isolation_and_history() {
    let mut m = base_model(&["e0"]);
    let s1 = m
        .assert_fact("ctxA", Polarity::Positive, "p1", &strings(&["e0"]))
        .unwrap();
    let s2 = m
        .assert_fact("ctxA", Polarity::Negative, "p1", &strings(&["e0"]))
        .unwrap();
    assert_eq!((s1, s2), (1, 2));
    assert_eq!(
        eval_str(&m, "ctxA", "(apply p1 e0)").unwrap(),
        Evidence::BOTH
    );
    assert_eq!(
        eval_str(&m, "ctxB", "(apply p1 e0)").unwrap(),
        Evidence::UNKNOWN
    );
    let history = m.ledger.history();
    assert_eq!(history.len(), 2);
    assert_eq!(history[0].polarity, Polarity::Positive);
    assert_eq!(history[1].polarity, Polarity::Negative);
}

// G6: stable error codes.
#[test]
fn error_codes_are_stable() {
    let mut m = base_model(&["e0", "e1"]);
    let code = |r: Result<Evidence, KernelError>| r.unwrap_err().code();
    assert_eq!(code(eval_str(&m, "c", "(and true)")), "SYNTAX");
    assert_eq!(code(eval_str(&m, "c", "(apply p1 e0) x")), "SYNTAX");
    assert_eq!(code(eval_str(&m, "c", "(exists x dAll true)")), "SYNTAX");
    assert_eq!(code(eval_str(&m, "c", "(apply p1 $)")), "BAD_IDENTIFIER");
    assert_eq!(
        code(eval_str(&m, "c", "(apply nope e0)")),
        "UNKNOWN_PREDICATE"
    );
    assert_eq!(code(eval_str(&m, "c", "(apply p2 e0)")), "ARITY_MISMATCH");
    assert_eq!(code(eval_str(&m, "c", "(apply p1 $x)")), "UNBOUND_VARIABLE");
    assert_eq!(
        code(eval_str(&m, "c", "(exists $x nope true)")),
        "UNKNOWN_DOMAIN"
    );
    assert_eq!(
        m.registry.register("p1", 2).unwrap_err().code(),
        "ARITY_CONFLICT"
    );
    assert_eq!(
        m.declare_domain("dAll", true, &[]).unwrap_err().code(),
        "DUPLICATE_DOMAIN"
    );
    assert_eq!(
        m.declare_domain("dDup", true, &strings(&["e0", "e0"]))
            .unwrap_err()
            .code(),
        "DUPLICATE_MEMBER"
    );
    assert_eq!(
        m.assert_fact("c", Polarity::Positive, "p2", &strings(&["e0"]))
            .unwrap_err()
            .code(),
        "ARITY_MISMATCH"
    );
    assert_eq!(
        m.assert_fact("bad!ctx", Polarity::Positive, "p1", &strings(&["e0"]))
            .unwrap_err()
            .code(),
        "BAD_IDENTIFIER"
    );
    assert_eq!(
        m.assert_fact("c", Polarity::Positive, "p1", &strings(&["bad!"]))
            .unwrap_err()
            .code(),
        "BAD_IDENTIFIER"
    );
}

// G7: canonical fixed point and whitespace invariance of the digest.
#[test]
fn canonical_fixed_point() {
    let m = base_model(&["e0"]);
    let a = parse("  (and   (apply p1 e0)\n true) ", &m.registry).unwrap();
    let b = parse("(and (apply p1 e0) true)", &m.registry).unwrap();
    assert_eq!(a.canonical(), "(and (apply p1 e0) true)");
    assert_eq!(a.canonical(), b.canonical());
    let reparsed = parse(&a.canonical(), &m.registry).unwrap();
    assert_eq!(reparsed.canonical(), a.canonical());
    let answer_a = ask(&m, "c", &a).unwrap();
    let answer_b = ask(&m, "c", &b).unwrap();
    assert_eq!(answer_a.digest, answer_b.digest);
    assert_eq!(answer_a.digest.len(), 64);
}

// Known answers on a small fixture, written by hand from the contract.
#[test]
fn fixture_small_known_answers() {
    let text = "FIXTURE t1\n\
                PRED p1 1\n\
                DOMAIN dAll complete e0 e1\n\
                ASSERT ctxA positive p1 e0\n\
                QUERY q1 ctxA (apply p1 e0)\n\
                QUERY q2 ctxA (not (apply p1 e0))\n\
                QUERY q3 ctxA (forall $x dAll (apply p1 $x))\n\
                QUERY q4 ctxA (exists $x dAll (apply p1 $x))\n\
                QUERY q5 ctxB (apply p1 e0)\n";
    let lines = run_text(text).unwrap();
    let expected = [
        ("q1", "SUPPORTED", "1", "0"),
        ("q2", "REFUTED", "0", "1"),
        ("q3", "UNKNOWN", "0", "0"),
        ("q4", "SUPPORTED", "1", "0"),
        ("q5", "UNKNOWN", "0", "0"),
    ];
    assert_eq!(lines.len(), expected.len());
    for (line, (qid, label, pos, neg)) in lines.iter().zip(expected) {
        let parts: Vec<&str> = line.split('\t').collect();
        assert_eq!(parts[0], "t1");
        assert_eq!(parts[1], qid);
        assert_eq!(parts[2], "RESULT");
        assert_eq!(parts[3], label);
        assert_eq!(parts[4], pos);
        assert_eq!(parts[5], neg);
        assert_eq!(parts[6].len(), 64);
    }
}

// Operation errors are recorded and the run continues. Format errors stop the run.
#[test]
fn operation_errors_recorded_format_errors_stop() {
    let lines = run_text("FIXTURE f\nPRED p1 1\nPRED p1 2\n").unwrap();
    assert_eq!(
        lines,
        vec!["f\tline3\tOP_ERROR\tARITY_CONFLICT".to_string()]
    );
    let err = run_text("FIXTURE f\nFROBNICATE p1\n").unwrap_err();
    assert_eq!(err.line, 2);
}
