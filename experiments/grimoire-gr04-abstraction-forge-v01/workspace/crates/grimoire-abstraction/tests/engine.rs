//! Kernel behavior probes, engine fixtures (W0) and the restricted-model identities.

use std::collections::BTreeMap;

use grimoire_abstraction::antiunify::anti_unify;
use grimoire_abstraction::candidates::{lifted, minimal, refinements};
use grimoire_abstraction::code::{Tables, decode_library, decode_programs, encode_library, encode_programs};
use grimoire_abstraction::def::{Def, Library, Reject, dependency_order, signature_digests};
use grimoire_abstraction::node::{Node, T, program};
use grimoire_abstraction::rewrite::{Cost, Rewriter, component_cost};
use grimoire_abstraction::search::cumulative_counts;
use grimoire_abstraction::universe::Universe;
use grimoire_k0::eval::ask;
use grimoire_k0::registry::{Member, Registry};
use grimoire_k0::signature::Signature;
use grimoire_k0::store::Store;
use grimoire_k0::types::Type;
use grimoire_k0::validate::validate_closed;

const CTX: &str = "c0";

struct Fix {
    reg: Registry,
    g: u64,
    sigs: BTreeMap<String, String>,
}

impl Fix {
    /// Entities `a b c h y z` and `e0..e15`; unary `P Q S`, binary `R U`; `D` = {a, b}.
    fn new() -> Fix {
        let mut reg = Registry::new();
        let mut names: Vec<String> = ["a", "b", "c", "h", "y", "z"].iter().map(|s| s.to_string()).collect();
        names.extend((0..16).map(|i| format!("e{i}")));
        for n in &names {
            reg.declare_entity(n).unwrap();
        }
        let e = || ("x".to_string(), Type::Entity);
        for p in ["P", "Q", "S"] {
            reg.declare_predicate(Signature::new(p, "1", vec![e()]).unwrap()).unwrap();
        }
        for p in ["R", "U"] {
            reg.declare_predicate(Signature::new(p, "1", vec![e(), ("y".to_string(), Type::Entity)]).unwrap())
                .unwrap();
        }
        let d = vec![Member::Entity("a".into()), Member::Entity("b".into())];
        reg.declare_domain(CTX, "D", Type::Entity, true, d).unwrap();
        let g = reg.publish().unwrap();
        let sigs = signature_digests(reg.snapshot(g).unwrap());
        Fix { reg, g, sigs }
    }

    fn p(&self, src: &str) -> Node {
        program(src, self.reg.snapshot(self.g).unwrap(), CTX).unwrap()
    }

    fn def(&self, body: Node) -> Def {
        Def::new(&body, &self.sigs).unwrap()
    }

    fn steps(&self, src: &str) -> (u64, String) {
        let snap = self.reg.snapshot(self.g).unwrap();
        let canon = validate_closed(src, snap, CTX).unwrap().canonical().to_string();
        let r = ask(&self.reg, &Store::default(), CTX, self.g, 10_000, src, "probe").unwrap();
        (r.steps, canon)
    }

    fn verify(&self, n: &Node) {
        Library::verify(n, n, self.reg.snapshot(self.g).unwrap(), CTX).unwrap();
    }
}

fn param(i: usize) -> T {
    T::Param(i, Type::Entity)
}
fn r(x: T, y: T) -> Node {
    Node::Rel { pred: "R@1".into(), args: vec![("x".into(), x), ("y".into(), y)] }
}
fn un(pred: &str, x: T) -> Node {
    Node::Rel { pred: format!("{pred}@1"), args: vec![("x".into(), x)] }
}
fn e(n: &str) -> T {
    T::Ref(n.into())
}

fn atom(p: &str, x: &str) -> String {
    format!("(rel {p}@1 (x (ref {x})))")
}
fn bin(x: &str, y: &str) -> String {
    format!("(rel R@1 (x (ref {x})) (y (ref {y})))")
}

#[test]
fn kernel_probes() {
    let f = Fix::new();
    let (a, b, c) = (atom("P", "a"), atom("P", "b"), atom("P", "c"));
    let flat = f.steps(&format!("(and {a} {b} {c})"));
    let overlap = f.steps(&format!("(and (and {a} {b}) (and {b} {c}))"));
    assert_eq!(flat, overlap);
    assert_eq!(flat.0, 4);
    assert_eq!(f.steps(&format!("(and {a} {a})")), (1, a.clone()));
    // Operand order follows the constants.
    let one = f.steps(&format!("(and {} {})", bin("a", "c"), bin("b", "a"))).1;
    let two = f.steps(&format!("(and {} {})", bin("b", "c"), bin("a", "a"))).1;
    assert!(one.starts_with("(and (rel R@1 (x (ref a)) (y (ref c)))"));
    assert!(two.starts_with("(and (rel R@1 (x (ref a)) (y (ref a)))"));
    assert_eq!(f.steps(&format!("(and false {a})")).0, 3);
    assert_eq!(f.steps("(forall $v D (rel P@1 (x $v)))").0, 5);
    assert_eq!(f.steps("(forall $v D (exists $w D (rel R@1 (x $v) (y $w))))").0, 13);
    let n = f.p("(forall $v D (exists $w D (rel R@1 (x $v) (y $w))))");
    assert_eq!(n.steps(&|_| 2), 13);
}

#[test]
fn outer_variable_argument_is_shifted_under_binders() {
    let f = Fix::new();
    let v = |i| T::Var(i, Type::Entity);
    // d(x) = exists w. R(x, w) and P(w)
    let body = Node::Quant {
        forall: false,
        domain: "D".into(),
        var_ty: Type::Entity,
        body: Box::new(Node::And(vec![r(param(0), v(0)), un("P", v(0))])),
    };
    let d = f.def(body);
    let lib = Library::from_defs(std::slice::from_ref(&d), &f.sigs).unwrap();
    let call = Node::Quant {
        forall: true,
        domain: "D".into(),
        var_ty: Type::Entity,
        body: Box::new(Node::Call { def: d.id.clone(), args: vec![v(0)] }),
    };
    let expanded = lib.expand(&call).unwrap();
    let expected =
        f.p("(forall $u D (exists $w D (and (rel R@1 (x $u) (y $w)) (rel P@1 (x $w)))))");
    assert_eq!(expanded, expected);
    f.verify(&expanded);
}

#[test]
fn internal_degeneracy_is_rejected_and_external_overlap_is_permitted() {
    let f = Fix::new();
    let a = f.def(Node::And(vec![un("P", param(0)), un("P", param(1))]));
    let b = f.def(Node::And(vec![un("P", e("a")), un("Q", e("a"))]));
    let c = f.def(Node::And(vec![un("Q", e("a")), un("S", e("a"))]));
    let lib = Library::from_defs(&[a.clone(), b.clone(), c.clone()], &f.sigs).unwrap();
    assert_eq!(lib.instantiate(&a.id, &[e("b"), e("b")]), Err(Reject::Degenerate));
    assert!(lib.instantiate(&a.id, &[e("a"), e("b")]).is_ok());
    let both = Node::And(vec![
        Node::Call { def: b.id, args: vec![] },
        Node::Call { def: c.id, args: vec![] },
    ]);
    let expanded = lib.expand(&both).unwrap();
    assert_eq!(
        expanded,
        f.p(&format!("(and {} {} {})", atom("P", "a"), atom("Q", "a"), atom("S", "a")))
    );
}

#[test]
fn alignment_searches_every_bijection() {
    let f = Fix::new();
    let one = f.p(&format!("(and {} {})", bin("a", "h"), bin("h", "a")));
    let two = f.p(&format!("(and {} {})", bin("z", "h"), bin("h", "z")));
    let g = anti_unify(&one, &two);
    let best = f.def(Node::And(vec![r(param(0), e("h")), r(e("h"), param(0))]));
    assert!(g.templates.iter().any(|t| f.def(t.clone()).id == best.id));
}

#[test]
fn identical_columns_share_a_parameter() {
    let f = Fix::new();
    let one = f.p(&format!("(and {} {})", bin("a", "a"), atom("P", "a")));
    let two = f.p(&format!("(and {} {})", bin("b", "b"), atom("P", "b")));
    let g = anti_unify(&one, &two);
    assert_eq!(g.templates.len(), 1);
    assert_eq!(f.def(g.templates[0].clone()).params.len(), 1);
}

#[test]
fn constants_that_never_vary_are_retained_and_lifting_is_separate() {
    let f = Fix::new();
    let history: Vec<Node> = ["a", "b", "c"]
        .iter()
        .map(|x| f.p(&format!("(and {} {})", bin(x, "h"), atom("P", x))))
        .collect();
    let c = minimal(&history, &f.sigs);
    let narrow = f.def(Node::And(vec![r(param(0), e("h")), un("P", param(0))]));
    let broad = f.def(Node::And(vec![r(param(0), param(1)), un("P", param(0))]));
    assert!(c.defs.iter().any(|d| d.id == narrow.id));
    assert!(!c.defs.iter().any(|d| d.id == broad.id));
    assert!(lifted(&c.defs, &f.sigs).iter().any(|d| d.id == broad.id));
    // Splitting the shared parameter recovers independent positions.
    let split = f.def(Node::And(vec![r(param(0), e("h")), un("P", param(1))]));
    assert!(refinements(&narrow, &f.sigs).iter().any(|d| d.id == split.id));
}

#[test]
fn hierarchy_is_accounted_before_building() {
    let f = Fix::new();
    let v = |i| T::Var(i, Type::Entity);
    let mut lib = Library::default();
    let mut prev = f.def(Node::And(vec![un("P", param(0)), un("Q", param(0))]));
    lib.admit(prev.clone(), &f.sigs).unwrap();
    let snap = f.reg.snapshot(f.g).unwrap();
    let mut first_refused = None;
    for level in 2..=40 {
        let call = |a: T| Node::Call { def: prev.id.clone(), args: vec![a] };
        let next = f.def(Node::Quant {
            forall: true,
            domain: "D".into(),
            var_ty: Type::Entity,
            body: Box::new(Node::And(vec![call(v(0)), Node::Not(Box::new(call(param(0))))])),
        });
        lib.admit(next.clone(), &f.sigs).unwrap();
        prev = next;
        match lib.check_bounds(&prev.id, snap, CTX) {
            Ok(b) => {
                // A bound that passes must cover what is actually built.
                let built = lib.instantiate(&prev.id, &[e("a")]).unwrap();
                let src = built.source();
                let words = src.replace(['(', ')'], " ").split_whitespace().count();
                let nodes = (words + src.matches('(').count()) as u64;
                assert!(nodes <= b.syntax_nodes, "level {level}: {nodes} > {}", b.syntax_nodes);
                println!("level {level}: built {nodes} nodes, bound {}", b.syntax_nodes);
                assert!(built.steps(&|_| 2) <= b.steps, "pre-normalization bound");
                f.verify(&built);
            }
            Err(err) => {
                assert!(matches!(err, Reject::ResourceRefused(_)), "{err:?}");
                first_refused.get_or_insert(level);
            }
        }
    }
    let at = first_refused.expect("doubling expansion must be refused");
    println!("first refused hierarchy level: {at}");
    assert!(at <= 11);
}

#[test]
fn dependencies_are_validated_and_identities_are_immutable() {
    let f = Fix::new();
    let a = f.def(Node::And(vec![un("P", param(0)), un("Q", param(0))]));
    let user = f.def(Node::Not(Box::new(Node::Call { def: a.id.clone(), args: vec![param(0)] })));
    let mut lib = Library::default();
    assert_eq!(lib.admit(user.clone(), &f.sigs), Err(Reject::UnknownDependency));
    lib.admit(a.clone(), &f.sigs).unwrap();
    lib.admit(user, &f.sigs).unwrap();
    let mut forged = a.clone();
    forged.body = Node::And(vec![un("P", param(0)), un("S", param(0))]);
    assert_eq!(lib.admit(forged, &f.sigs), Err(Reject::IdentityMismatch));
    let call = |d: &str| Node::Not(Box::new(Node::Call { def: d.into(), args: vec![] }));
    let cycle = BTreeMap::from([("m".to_string(), call("n")), ("n".to_string(), call("m"))]);
    assert_eq!(dependency_order(&cycle), Err(Reject::DependencyCycle));
}

#[test]
fn overlapping_cover_beats_inline_and_disjoint() {
    let f = Fix::new();
    let b = f.def(Node::And(vec![un("P", e("a")), un("Q", e("a"))]));
    let c = f.def(Node::And(vec![un("Q", e("a")), un("S", e("a"))]));
    let lib = Library::from_defs(&[b, c], &f.sigs).unwrap();
    let p = f.p(&format!("(and {} {} {})", atom("P", "a"), atom("Q", "a"), atom("S", "a")));
    assert_eq!(p.cost(), 4);
    assert_eq!(component_cost(&lib, &p), 3);
    let rw = Rewriter::new(&lib, Cost::Components).rewrite(&p, 0);
    assert!(!rw.incomplete);
    assert_eq!(lib.expand(&rw.encoding).unwrap(), p);

    // Here only an overlapping cover helps: two three-operand definitions share `S a`.
    let b = f.def(Node::And(vec![un("P", e("a")), un("Q", e("a")), un("S", e("a"))]));
    let c = f.def(Node::And(vec![un("S", e("a")), un("P", e("b")), un("Q", e("b"))]));
    let lib = Library::from_defs(&[b, c], &f.sigs).unwrap();
    let five = f.p(&format!(
        "(and {} {} {} {} {})",
        atom("P", "a"),
        atom("Q", "a"),
        atom("S", "a"),
        atom("P", "b"),
        atom("Q", "b")
    ));
    // Overlapping: two calls, cost 3. Best disjoint: one call and two atoms, cost 4.
    assert_eq!(component_cost(&lib, &five), 3);
}

#[test]
fn description_code_round_trips() {
    let f = Fix::new();
    let programs = vec![
        f.p(&format!("(and {} {})", bin("a", "h"), atom("P", "a"))),
        f.p(&format!("(or (not {}) (equal (ref a) (ref b)))", atom("Q", "b"))),
        f.p("(forall $v D (exists $w D (and (rel R@1 (x $v) (y $w)) (rel P@1 (x $w)))))"),
    ];
    let tables = Tables::from_programs(&programs, f.reg.snapshot(f.g).unwrap(), CTX);
    let d = f.def(Node::And(vec![r(param(0), e("h")), un("P", param(0))]));
    let lib = Library::from_defs(std::slice::from_ref(&d), &f.sigs).unwrap();
    for library in [Library::default(), lib] {
        let bits = encode_library(&library, &tables);
        let back = decode_library(&bits, &tables, &f.sigs).unwrap();
        assert_eq!(back.defs(), library.defs());
        let mut rw = Rewriter::new(&library, Cost::Bits(&tables));
        let encoded: Vec<Node> = programs.iter().map(|p| rw.rewrite(p, 0).encoding).collect();
        let bits = encode_programs(&encoded, &library, &tables);
        let decoded = decode_programs(&bits, &library, &tables).unwrap();
        assert_eq!(decoded, encoded);
        for (d, p) in decoded.iter().zip(&programs) {
            assert_eq!(&library.expand(d).unwrap(), p);
        }
        // The rewriter's cost is the encoded length, apart from the program-count header.
        let total: u64 = programs.iter().map(|p| rw.rewrite(p, 0).cost).sum();
        assert_eq!(bits.0.len() as u64, total + 5);
    }
}

/// Sixteen atoms, conjunctions of at most four, one definition for one pair (A1 section 3).
#[test]
fn restricted_model_identities() {
    let f = Fix::new();
    let universe = Universe {
        preds: vec![("P@1".into(), vec![("x".into(), Type::Entity)])],
        terms: (0..16).map(|i| e(&format!("e{i}"))).collect(),
        and: true,
        // Larger than the four-atom targets: a library harms only by pulling bigger programs below
        // the target's level, so a universe that stops at the target size hides the harm.
        max_size: 6,
        max_operands: 5,
        ..Universe::default()
    };
    let pair = f.def(Node::And(vec![un("P", e("e0")), un("P", e("e1"))]));
    let with = Library::from_defs(&[pair], &f.sigs).unwrap();
    let base = cumulative_counts(&universe, &Library::default(), 5);
    let abst = cumulative_counts(&universe, &with, 5);
    assert_eq!(base, [16, 16, 136, 696, 2516]);
    assert_eq!(abst, [17, 17, 150, 787, 2880]);
    // With the universe cut at the target size, the complete-level harm vanishes.
    let tight = Universe { max_size: 5, max_operands: 4, ..universe.clone() };
    assert_eq!(cumulative_counts(&tight, &with, 5), [17, 17, 150, 787, 2516]);
    // Complete level: reusable targets stop at cost 4, the others at cost 5.
    let (reusable, other, baseline) = (abst[3], abst[4], base[4]);
    assert_eq!((baseline, reusable, other), (2516, 787, 2880));
    assert_eq!((other - baseline) * 23, (other - reusable) * 4, "threshold 4/23");
    // First target, uniform order within its level.
    let rank = |c: &[u64], at: usize| c[at - 1] as f64 + (c[at] - c[at - 1] + 1) as f64 / 2.0;
    let (r0, r1, r2) = (rank(&base, 4), rank(&abst, 3), rank(&abst, 4));
    assert_eq!((r0, r1, r2), (1606.5, 469.0, 1834.0));
    assert!(((r2 - r0) / (r2 - r1) - 1.0 / 6.0).abs() < 1e-12);
    let p = 91.0 / 1820.0;
    let first = (p * r1 + (1.0 - p) * r2) / r0 - 1.0;
    let complete = (p * reusable as f64 + (1.0 - p) * other as f64) / baseline as f64 - 1.0;
    assert!((first - 0.0991).abs() < 5e-5, "{first}");
    assert!((complete - 0.103080286).abs() < 5e-7, "{complete}");
}
