//! GR-00 hardening H04: boundary tests for every declared limit (amendment 02, section 11).
//! Each limit is tested at minus-one, boundary and plus-one. Nothing is truncated, and no limit is
//! changed to make a fixture pass. Expectations are derived from the declared limit values.

use grimoire_k0::eval;
use grimoire_k0::ident::{DEFAULT_BUDGET, MAX_CANONICAL_BYTES, MAX_DOMAIN};
use grimoire_k0::registry::Member;
use grimoire_k0::types::{hex_encode, Literal};
use grimoire_k0::validate::validate_closed;
use grimoire_k0::{Registry, Signature, Store, Type};

fn registry_with(entities: &[String]) -> Registry {
    let mut r = Registry::new();
    r.declare_concept("c").unwrap();
    for e in entities {
        r.declare_entity(e).unwrap();
    }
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
    r.declare_domain("ctx", "people", Type::Entity, true, vec![])
        .unwrap();
    r.publish().unwrap();
    r
}

/// Validates against the latest generation in context `ctx`.
fn check(r: &Registry, src: &str) -> Result<usize, String> {
    let snap = r.snapshot(r.latest()).unwrap();
    validate_closed(src, snap, "ctx")
        .map(|cp| cp.canonical().len())
        .map_err(|e| e.to_string())
}

// ---------- nodes: 4096 counted atoms and lists (minus-one, boundary, plus-one) ----------

#[test]
fn node_limit_is_4096_atoms_and_lists() {
    let r = registry_with(&[]);
    // `(and true ... true)`: one list, one `and` atom, then k `true` atoms = 2 + k nodes.
    let and_with = |k: usize| format!("(and {})", vec!["true"; k].join(" "));
    assert!(
        check(&r, &and_with(4094)).is_ok(),
        "4096 nodes is the boundary"
    );
    let plus_one = check(&r, &and_with(4095)).unwrap_err();
    assert!(plus_one.contains("NODES"), "{plus_one}");
    let minus_one = and_with(4093);
    assert!(check(&r, &minus_one).is_ok());
}

// ---------- depth: 128 open lists (minus-one, boundary, plus-one) ----------

#[test]
fn depth_limit_is_128_open_lists() {
    let r = registry_with(&[]);
    let nest = |n: usize| format!("{}true{}", "(not ".repeat(n), ")".repeat(n));
    assert!(check(&r, &nest(127)).is_ok());
    assert!(check(&r, &nest(128)).is_ok(), "128 lists is the boundary");
    let plus_one = check(&r, &nest(129)).unwrap_err();
    assert!(plus_one.contains("DEPTH"), "{plus_one}");
}

// ---------- arity: 32 roles (minus-one, boundary, plus-one) ----------

#[test]
fn arity_limit_is_32_roles() {
    let roles = |n: usize| -> Vec<(String, Type)> {
        (0..n).map(|i| (format!("r{i:02}"), Type::Entity)).collect()
    };
    assert!(Signature::new("W", 1, roles(31)).is_ok());
    assert!(
        Signature::new("W", 1, roles(32)).is_ok(),
        "32 roles is the boundary"
    );
    let e = Signature::new("W", 1, roles(33)).unwrap_err();
    assert_eq!(e.to_string(), "ResourceLimit(ARITY)");
}

// ---------- identifier bytes: 64 (minus-one, boundary, plus-one) ----------

#[test]
fn identifier_limit_is_64_bytes() {
    let mut r = Registry::new();
    assert!(r.declare_entity(&"a".repeat(63)).is_ok());
    assert!(
        r.declare_entity(&"a".repeat(64)).is_ok(),
        "64 bytes is the boundary"
    );
    let e = r.declare_entity(&"a".repeat(65)).unwrap_err();
    assert_eq!(e.to_string(), "ResourceLimit(IDENTIFIER)");
}

// ---------- string literal bytes: 256 (minus-one, boundary, plus-one) ----------

fn hex_of_bytes(n: usize) -> String {
    hex_encode(&vec![b'x'; n])
}

#[test]
fn literal_limit_is_256_decoded_bytes() {
    assert!(Literal::parse("str", &hex_of_bytes(255)).is_ok());
    assert!(
        Literal::parse("str", &hex_of_bytes(256)).is_ok(),
        "256 bytes is the boundary"
    );
    let e = Literal::parse("str", &hex_of_bytes(257)).unwrap_err();
    assert_eq!(e.to_string(), "ResourceLimit(LITERAL)");
    // The limit counts decoded bytes: a 256-byte literal is 512 digits and is accepted.
    assert_eq!(hex_of_bytes(256).len(), 512);
}

// ---------- binder depth: 32 nested binders (minus-one, boundary, plus-one) ----------

fn nested_exists(n: usize) -> String {
    let mut s = String::from("true");
    for i in (0..n).rev() {
        s = format!("(exists $v{i} people {s})");
    }
    s
}

#[test]
fn binder_depth_limit_is_32_nested_binders() {
    let r = registry_with(&[]);
    assert!(check(&r, &nested_exists(31)).is_ok());
    assert!(
        check(&r, &nested_exists(32)).is_ok(),
        "32 binders is the boundary"
    );
    let plus_one = check(&r, &nested_exists(33)).unwrap_err();
    assert!(plus_one.contains("BINDER_DEPTH"), "{plus_one}");
}

// ---------- domain cardinality: 4096 (minus-one, boundary, plus-one) ----------

#[test]
fn domain_cardinality_limit_is_4096_members() {
    assert_eq!(MAX_DOMAIN, 4096);
    let names: Vec<String> = (0..MAX_DOMAIN + 1).map(|i| format!("e{i:05}")).collect();
    let mut r = Registry::new();
    for n in &names {
        r.declare_entity(n).unwrap();
    }
    let members = |k: usize| -> Vec<Member> {
        names[..k]
            .iter()
            .map(|n| Member::Entity(n.clone()))
            .collect()
    };
    r.declare_domain("ctx", "minus", Type::Entity, true, members(MAX_DOMAIN - 1))
        .unwrap();
    r.declare_domain("ctx", "boundary", Type::Entity, true, members(MAX_DOMAIN))
        .unwrap();
    let e = r
        .declare_domain("ctx", "plus", Type::Entity, true, members(MAX_DOMAIN + 1))
        .unwrap_err();
    assert_eq!(e.to_string(), "ResourceLimit(DOMAIN)");
}

#[test]
fn results_limit_cannot_be_exceeded_because_the_domain_limit_bounds_it() {
    // FIND returns one result per domain member. With MAX_DOMAIN == MAX_RESULTS == 4096 the RESULTS
    // check is unreachable (amendment 02, section 11): a 4096-member domain yields exactly 4096.
    let names: Vec<String> = (0..MAX_DOMAIN).map(|i| format!("e{i:05}")).collect();
    let mut r = Registry::new();
    for n in &names {
        r.declare_entity(n).unwrap();
    }
    let members: Vec<Member> = names.iter().map(|n| Member::Entity(n.clone())).collect();
    r.declare_domain("ctx", "all", Type::Entity, true, members)
        .unwrap();
    r.publish().unwrap();
    let report = eval::find(
        &r,
        &Store::default(),
        "ctx",
        r.latest(),
        DEFAULT_BUDGET,
        "(find $x all true)",
        "p",
    )
    .unwrap();
    assert_eq!(report.classes.len(), MAX_DOMAIN);
}

// ---------- canonical bytes: 65,536 (minus-one, boundary, plus-one) ----------

/// Builds an accepted proposition whose canonical form has exactly `target` bytes.
///
/// `(and op_1 ... op_n)` with `q` full operands `(equal (value str H) (value str H))` of 256 bytes each,
/// one variable-width literal operand, and one `(type (ref NAME) c)` operand. Payloads are distinct, so
/// normalization does not remove operands. The total is solved from the operand widths.
fn canonical_of_length(target: usize) -> (String, Vec<String>) {
    let names: Vec<String> = (1..=64)
        .map(|m| format!("m{}", "0".repeat(m - 1)))
        .collect();
    let payload = |idx: usize, bytes: usize| -> String {
        let text = format!("{idx:05}{}", "x".repeat(300));
        hex_encode(&text.as_bytes()[..bytes])
    };
    // Total = 55 + 1058 q + 2 s + m, with s = b1 + b2 and m the padding name length.
    let q = (target - 61) / 1058;
    let r = target - 55 - 1058 * q;
    let (m, s) = (1..=64usize)
        .find_map(|m| {
            (r >= m && (r - m).is_multiple_of(2))
                .then(|| (r - m) / 2)
                .filter(|s| (2..=512).contains(s))
                .map(|s| (m, s))
        })
        .expect("a padding width exists for every target");
    let mut ops = Vec::new();
    for i in 0..q {
        let h = payload(i, 256);
        ops.push(format!("(equal (value str {h}) (value str {h}))"));
    }
    let b1 = (s - 1).min(256);
    let b2 = s - b1;
    let (h1, h2) = (payload(q, b1), payload(q + 1, b2));
    ops.push(format!("(equal (value str {h1}) (value str {h2}))"));
    let pad = names[m - 1].clone();
    ops.push(format!("(type (ref {pad}) c)"));
    let src = format!("(and {})", ops.join(" "));
    (src, names)
}

#[test]
fn canonical_limit_is_65536_bytes() {
    assert_eq!(MAX_CANONICAL_BYTES, 65536);
    for (target, accepted) in [
        (MAX_CANONICAL_BYTES - 1, true),
        (MAX_CANONICAL_BYTES, true),
        (MAX_CANONICAL_BYTES + 1, false),
    ] {
        let (src, names) = canonical_of_length(target);
        let r = registry_with(&names);
        let got = check(&r, &src);
        if accepted {
            assert_eq!(
                got,
                Ok(target),
                "canonical length {target} must be accepted exactly"
            );
        } else {
            let e = got.unwrap_err();
            assert!(e.contains("CANONICAL"), "{e}");
        }
    }
}

// ---------- evaluation steps: DEFAULT_BUDGET (minus-one, boundary, plus-one) ----------

#[test]
fn step_budget_boundary_is_one_million() {
    let r = registry_with(&[]);
    let store = Store::default();
    let ok = |budget: u64| eval::ask(&r, &store, "ctx", r.latest(), budget, "true", "p");
    assert!(ok(DEFAULT_BUDGET - 1).is_ok());
    assert!(
        ok(DEFAULT_BUDGET).is_ok(),
        "1,000,000 steps is the boundary"
    );
    let e = ok(DEFAULT_BUDGET + 1).unwrap_err();
    assert_eq!(e.to_string(), "ResourceLimit(STEPS)");
}
