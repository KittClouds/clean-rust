//! Native consumer example (GR-00 hardening amendment 02, section 13).
//!
//! Exercises each of the sixteen K0 instructions through the Rust API, plus the guarded ADMIT
//! operation through `TrustedHarness`. Every result is asserted against a hand-derived expectation,
//! so the example fails loudly if behaviour changes. Output is deterministic.
//!
//! Run: `cargo run --offline --example native_consumer`

use grimoire_k0::algebra::Status;
use grimoire_k0::eval::{self, Completion, FindCompletion};
use grimoire_k0::ident::DEFAULT_BUDGET;
use grimoire_k0::registry::Member;
use grimoire_k0::store::{AdmitRequest, TrustedHarness};
use grimoire_k0::{Registry, Signature, Store, Type};

const CTX: &str = "bank";
const BUDGET: u64 = DEFAULT_BUDGET;

fn status(report: &eval::AskReport) -> Status {
    match report.completion {
        Completion::Complete(s) => s,
        Completion::Incomplete(c) => panic!("unexpected incomplete result: {c:?}"),
    }
}

fn main() {
    // Declarations are pending until PUBLISH, so the registry generation is 1 after publish.
    let mut reg = Registry::new();
    reg.declare_entity("alice").unwrap(); // REF
    reg.declare_entity("bob").unwrap();
    reg.declare_entity("key").unwrap();
    reg.declare_concept("Owner").unwrap(); // TYPE target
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
    let ent = |s: &str| Member::Entity(s.to_string());
    reg.declare_domain(
        CTX,
        "people",
        Type::Entity,
        true,
        vec![ent("alice"), ent("bob")],
    )
    .unwrap();
    reg.publish().unwrap();
    let g = reg.latest();
    let mut store = Store::default();
    let mut lines = Vec::new();

    // ASSERT records an assertion and admits no evidence.
    let cp = Store::prepare_assertion(
        &reg,
        CTX,
        "(rel OWNS@1 (owner (ref alice)) (property (ref key)))",
    )
    .unwrap();
    let id = store.record_assertion(&cp, "native:assert");
    assert_eq!(id, "A1");
    assert_eq!(store.context(CTX).unwrap().admitted().len(), 0);
    lines.push("ASSERT\tRECORDED\tA1".to_string());

    // ADMIT is the guarded evidence operation. It is reachable only through a TrustedHarness.
    let harness = TrustedHarness::acquire("native-consumer");
    store
        .admit(
            &harness,
            &reg,
            &AdmitRequest {
                context: CTX,
                receipt: "r1",
                positive: true,
                atom: "(rel OWNS@1 (owner (ref alice)) (property (ref key)))",
                generation: g,
                source: "assertion:A1",
            },
        )
        .unwrap();
    lines.push("ADMIT\tACCEPTED\tr1".to_string());

    // REF, VAR, VALUE, TYPE, REL, EQUAL, TRUE, FALSE, NOT, AND, OR, EXISTS, FOR_ALL via ASK.
    let asks: [(&str, &str, Status); 12] = [
        // REF and REL: alice owns the key (admitted, SUPPORTED).
        (
            "rel",
            "(rel OWNS@1 (owner (ref alice)) (property (ref key)))",
            Status::SUPPORTED,
        ),
        // EQUAL over entity references and typed literals.
        (
            "ref-equal",
            "(equal (ref alice) (ref alice))",
            Status::SUPPORTED,
        ),
        (
            "value-equal",
            "(equal (value u64 7) (value u64 8))",
            Status::REFUTED,
        ),
        // The empty string is a valid str value (amendment 02, section 1).
        (
            "empty-str",
            "(equal (value str empty) (value str empty))",
            Status::SUPPORTED,
        ),
        // TYPE over a published concept: no evidence, so UNKNOWN.
        ("type", "(type (ref alice) Owner)", Status::UNKNOWN),
        // TRUE, FALSE, NOT, AND, OR.
        ("true", "true", Status::SUPPORTED),
        ("false", "false", Status::REFUTED),
        (
            "not",
            "(not (rel OWNS@1 (owner (ref alice)) (property (ref key))))",
            Status::REFUTED,
        ),
        (
            "and",
            "(and true (rel OWNS@1 (owner (ref alice)) (property (ref key))))",
            Status::SUPPORTED,
        ),
        (
            "or",
            "(or false (rel OWNS@1 (owner (ref bob)) (property (ref key))))",
            Status::UNKNOWN,
        ),
        // VAR and EXISTS: alice is a witness; bob has no evidence, so the domain is complete and
        // the existential is SUPPORTED.
        (
            "exists",
            "(exists $x people (rel OWNS@1 (owner $x) (property (ref key))))",
            Status::SUPPORTED,
        ),
        // FOR_ALL over a complete domain: bob is UNKNOWN, so the universal is UNKNOWN.
        (
            "for-all",
            "(forall $x people (rel OWNS@1 (owner $x) (property (ref key))))",
            Status::UNKNOWN,
        ),
    ];
    for (name, src, expected) in asks {
        let report = eval::ask(&reg, &store, CTX, g, BUDGET, src, "native:ask").unwrap();
        let s = status(&report);
        assert_eq!(s, expected, "{name}: {src}");
        lines.push(format!(
            "ASK\t{name}\t{}\tsteps={}",
            s.label(),
            report.steps
        ));
    }

    // FIND: the candidates with positive support, through the SUPPORTED-only view.
    let found = eval::find(
        &reg,
        &store,
        CTX,
        g,
        BUDGET,
        "(find $x people (rel OWNS@1 (owner $x) (property (ref key))))",
        "native:find",
    )
    .unwrap();
    assert_eq!(found.completion, FindCompletion::Complete);
    assert_eq!(found.supported(), vec!["alice"]);
    assert_eq!(found.bucket(Status::UNKNOWN), vec!["bob"]);
    lines.push(format!("FIND\tsupported\t{}", found.supported().join(",")));
    lines.push(format!(
        "FIND\tunknown\t{}",
        found.bucket(Status::UNKNOWN).join(",")
    ));

    for line in lines {
        println!("{line}");
    }
}
