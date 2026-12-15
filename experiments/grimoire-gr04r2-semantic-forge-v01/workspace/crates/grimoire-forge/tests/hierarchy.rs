//! Independent controls for hierarchical definitions.

use std::collections::{BTreeMap, BTreeSet};

use grimoire_abstraction::code::{decode_library, encode_library};
use grimoire_abstraction::def::{Def, Library, Reject, dependency_order};
use grimoire_abstraction::node::{Node, T};
use grimoire_abstraction::rewrite::matches;
use grimoire_forge::body;
use grimoire_forge::cross::history_from;
use grimoire_forge::grow::{Stream, learn};
use grimoire_forge::guided::{self, Options, PROBE};
use grimoire_forge::hierarchy::{Covering, closure, extract, fold, from_atoms, nest, to_atoms};
use grimoire_forge::transfer::{self, CAP};
use grimoire_gr04_harness::{CTX, Env, Rng, and, atom, environment, not, or};
use grimoire_gr04r::engine::Gate;
use grimoire_gr04r::problem;
use grimoire_k0::types::{Literal, Type};

fn env() -> Env {
    let names: Vec<String> = ["a", "b", "c", "hub"].iter().map(|s| s.to_string()).collect();
    environment(&names, &names, &[CTX.to_string()])
}

fn def(env: &Env, body: &Node) -> Def {
    Def::new(body, &env.signatures).expect("definition")
}

fn param(i: usize) -> T {
    T::Param(i, Type::Entity)
}

fn call(d: &Def, args: &[usize]) -> Node {
    Node::Call { def: d.id.clone(), args: args.iter().map(|&i| param(i)).collect() }
}

fn library(env: &Env, defs: &[&Def]) -> Library {
    let mut out = Library::default();
    for d in defs {
        out.admit((*d).clone(), &env.signatures).expect("admitted");
    }
    out
}

fn random_program(rng: &mut Rng) -> Node {
    let names = ["a", "b", "c", "hub"];
    let literal = |rng: &mut Rng| {
        let x = names[rng.below(names.len())];
        let y = names[rng.below(names.len())];
        let a = match rng.below(3) {
            0 => atom("P", &[x]),
            1 => atom("Q", &[x, y]),
            _ => atom("R", &[x, y]),
        };
        if rng.below(5) == 0 { not(a) } else { a }
    };
    let n = 2 + rng.below(3);
    let ops: Vec<Node> = (0..n).map(|_| literal(rng)).collect();
    match rng.below(4) {
        0 => or(ops),
        1 if ops.len() > 2 => and(vec![or(ops[..2].to_vec()), ops[2].clone()]),
        _ => and(ops),
    }
}

/// No rewrite of a history with held definitions yields a candidate whose expansion flat
/// anti-unification of the same history does not already hold, on random small histories.
#[test]
fn rewriting_adds_no_candidate_outside_the_flat_closure() {
    let mut rng = Rng(0x6704_F001);
    let (mut histories, mut checked, mut with_calls, mut nested) = (0, 0, 0, 0);
    while histories < 300 {
        let programs: Vec<Node> = (0..2 + rng.below(4)).map(|_| random_program(&mut rng)).collect();
        let h = history_from(&programs);
        if h.candidates.is_empty() {
            continue;
        }
        histories += 1;
        let mut held = Library::default();
        for _ in 0..1 + rng.below(5) {
            let d = h.candidates[rng.below(h.candidates.len())].clone();
            held.admit(d, &h.signatures).expect("flat");
        }
        let (all, incomplete) = closure(&h.programs, &h.signatures);
        assert!(!incomplete);
        for how in [Covering::Bits, Covering::Components, Covering::Each] {
            let folded = fold(&h.programs, &held, &h.tables, how);
            for f in &folded {
                assert_eq!(&to_atoms(&from_atoms(f)), f, "atoms and calls are one to one");
            }
            let x = extract(&folded, &held, &h.signatures);
            for d in &x.defs {
                assert!(all.contains(&d.id), "new content {} from {programs:?}", d.body.encode());
                checked += 1;
            }
            with_calls += x.with_calls;
            if how == Covering::Each {
                // Writing hierarchically checks each expansion and the decodable length.
                let mut pool: Vec<Def> = x.defs.iter().chain(held.defs()).cloned().collect();
                pool.sort_by(|a, b| a.id.cmp(&b.id));
                pool.dedup_by(|a, b| a.id == b.id);
                pool.truncate(24);
                let written = nest(&pool, &h.tables, &h.signatures);
                let back = decode_library(&encode_library(&written.library, &h.tables), &h.tables, &h.signatures)
                    .expect("decodes");
                let ids = |l: &Library| l.defs().iter().map(|d| d.id.clone()).collect::<Vec<_>>();
                assert_eq!(ids(&back), ids(&written.library));
                nested += written.calls;
            }
        }
    }
    println!("histories {histories}, candidates checked {checked}, with calls {with_calls}, calls in bodies {nested}");
    assert!(with_calls > 100 && nested > 100);
}

#[test]
fn a_reference_cycle_or_a_missing_dependency_is_refused() {
    let env = env();
    let base = def(&env, &and(vec![atom("P", &["?0"]), atom("Q", &["?0", "?0"])]));
    let user = def(&env, &and(vec![call(&base, &[0]), atom("R", &["?0", "?1"])]));
    let mut empty = Library::default();
    assert_eq!(empty.admit(user.clone(), &env.signatures), Err(Reject::UnknownDependency));
    let graph = BTreeMap::from([
        ("x".to_string(), Node::Call { def: "y".into(), args: vec![] }),
        ("y".to_string(), Node::Call { def: "x".into(), args: vec![] }),
    ]);
    assert_eq!(dependency_order(&graph), Err(Reject::DependencyCycle));
    let own = BTreeMap::from([("x".to_string(), Node::Call { def: "x".into(), args: vec![] })]);
    assert_eq!(dependency_order(&own), Err(Reject::DependencyCycle));
}

#[test]
fn a_stale_revision_changes_every_identity_above_it() {
    let env = env();
    let old = def(&env, &and(vec![atom("P", &["?0"]), atom("Q", &["?0", "?0"])]));
    let new = def(&env, &and(vec![atom("P", &["?0"]), atom("R", &["?0", "?0"])]));
    let over_old = def(&env, &and(vec![call(&old, &[0]), atom("R", &["?0", "?1"])]));
    let over_new = def(&env, &and(vec![call(&new, &[0]), atom("R", &["?0", "?1"])]));
    assert_ne!(over_old.id, over_new.id);
    let mut revised = library(&env, &[&new]);
    assert_eq!(revised.admit(over_old.clone(), &env.signatures), Err(Reject::UnknownDependency));
    let mut changed = env.signatures.clone();
    changed.values_mut().for_each(|v| v.push('x'));
    let mut lib = Library::default();
    assert_eq!(lib.admit(old, &changed), Err(Reject::IdentityMismatch));
}

#[test]
fn bad_substitutions_are_refused() {
    let env = env();
    let pair = def(&env, &and(vec![atom("P", &["?0"]), atom("P", &["?1"])]));
    let lib = library(&env, &[&pair]);
    let a = T::Ref("a".into());
    assert_eq!(lib.instantiate(&pair.id, std::slice::from_ref(&a)), Err(Reject::ArgumentCount));
    let wrong = T::Lit(Literal::I64(1));
    assert_eq!(lib.instantiate(&pair.id, &[a.clone(), wrong]), Err(Reject::ArgumentType));
    // Giving both parameters one value loses an operand: refused, not silently narrowed.
    assert_eq!(lib.instantiate(&pair.id, &[a.clone(), a]), Err(Reject::Degenerate));
}

#[test]
fn a_nested_definition_keeps_the_sharing_of_its_expansion() {
    let env = env();
    let h = history_from(&[and(vec![atom("R", &["a", "b"]), atom("P", &["a"]), atom("R", &["b", "a"])])]);
    let part = def(&env, &and(vec![atom("R", &["?0", "?1"]), atom("P", &["?0"])]));
    let shared = def(&env, &and(vec![atom("R", &["?0", "?1"]), atom("P", &["?0"]), atom("R", &["?1", "?0"])]));
    let loose = def(&env, &and(vec![atom("R", &["?0", "?1"]), atom("P", &["?0"]), atom("R", &["?2", "?0"])]));
    assert_ne!(shared.id, loose.id);
    // `nest` asserts that every nested definition expands to the definition it was written from.
    let written = nest(&[part, shared.clone(), loose], &h.tables, &env.signatures);
    assert_eq!(written.calls, 2);
    let nested = &written.pairs.iter().find(|p| p.0 == shared.id).expect("written").1;
    assert_ne!(nested, &shared.id, "a derivation has its own identity");
    let expansion = written.library.expand(&written.library.get(nested).expect("held").body).expect("expands");
    assert_eq!(def(&env, &expansion).id, shared.id);
}

#[test]
fn an_outer_variable_passed_under_a_binder_is_shifted() {
    let env = env();
    let exists = |body: Node| Node::Quant {
        forall: false,
        domain: grimoire_gr04_harness::DOMAIN.into(),
        var_ty: Type::Entity,
        body: Box::new(body),
    };
    let inner = def(&env, &exists(atom("R", &["?0", "#0"])));
    let lib = library(&env, &[&inner]);
    let outer = exists(and(vec![
        atom("P", &["#0"]),
        Node::Call { def: inner.id.clone(), args: vec![T::Var(0, Type::Entity)] },
    ]));
    let expected = exists(and(vec![atom("P", &["#0"]), exists(atom("R", &["#1", "#0"]))]));
    assert_eq!(lib.expand(&outer).expect("expands"), expected.normalize().0);
}

/// A short chain of calls can denote more than the kernel admits; its bounds are computed without
/// building the expansion, and it is refused.
#[test]
fn expansion_growth_is_bounded_without_expanding() {
    let env = env();
    let mut defs = vec![def(&env, &and(vec![atom("R", &["?0", "?1"]), atom("R", &["?2", "?3"])]))];
    let mut lib = library(&env, &[&defs[0]]);
    let mut refused = None;
    for level in 1..16 {
        let below = defs[level - 1].clone();
        let next = def(
            &env,
            &and(vec![
                not(call(&below, &[0, 1, 2, 3])),
                or(vec![call(&below, &[1, 2, 3, 0]), call(&below, &[3, 2, 1, 0])]),
            ]),
        );
        lib.admit(next.clone(), &env.signatures).expect("syntactically small");
        let written = next.body.encode().len();
        match lib.check_bounds(&next.id, env.registry.snapshot(env.generation).expect("snapshot"), CTX) {
            Ok(_) => {}
            Err(Reject::ResourceRefused(what)) => {
                refused = Some((level, what, written));
                break;
            }
            Err(e) => panic!("{e:?}"),
        }
        defs.push(next);
    }
    let (level, what, written) = refused.expect("growth is caught");
    println!("refused at level {level} ({what}); the refused body is {written} bytes as written");
    assert!(written < 600);
}

/// GR-04 admits a definition whose calls share an operand and then cannot use it: `instantiate`
/// calls every instance degenerate and `flat_body`, which does not normalize, matches no program.
/// The forge therefore writes definition bodies with disjoint calls only.
#[test]
fn a_definition_with_overlapping_calls_is_admitted_but_unusable() {
    let env = env();
    let left = def(&env, &and(vec![atom("P", &["?0"]), atom("Q", &["?0", "?0"])]));
    let right = def(&env, &and(vec![atom("P", &["?0"]), atom("R", &["?0", "?0"])]));
    let both = def(&env, &and(vec![call(&left, &[0]), call(&right, &[0])]));
    let lib = library(&env, &[&left, &right, &both]);
    let program = and(vec![atom("P", &["a"]), atom("Q", &["a", "a"]), atom("R", &["a", "a"])]);
    let unnormalized = lib.flat_body(&both.id).expect("inlined");
    let normalized = lib.expand(&both.body).expect("expands");
    assert!(matches(&unnormalized, both.params.len(), &program).is_none());
    assert!(matches(&normalized, both.params.len(), &program).is_some());
    assert_eq!(lib.instantiate(&both.id, &[T::Ref("a".into())]), Err(Reject::Degenerate));
}

#[test]
fn a_certificate_does_not_transfer_to_another_expansion() {
    let env = env();
    let pair = def(&env, &and(vec![atom("P", &["?0"]), atom("Q", &["?0", "?0"])]));
    let lib = library(&env, &[&pair]);
    let snap = env.registry.snapshot(env.generation).expect("snapshot");
    let a = lib.instantiate(&pair.id, &[T::Ref("a".into())]).expect("instance");
    let b = lib.instantiate(&pair.id, &[T::Ref("b".into())]).expect("instance");
    assert!(Library::verify(&a, &a, snap, CTX).is_ok());
    assert!(Library::verify(&b, &a, snap, CTX).is_err());
}

/// Knowledge taken from wrong programs can change which answer is preferred, never whether the
/// answer is consistent with the evidence.
#[test]
fn a_library_learned_from_wrong_programs_cannot_give_an_inconsistent_answer() {
    let tasks = transfer::familiar(7_390_011);
    // The hidden programs with every binary atom's arguments exchanged: wrong on purpose.
    let wrong: Vec<Node> = tasks
        .iter()
        .map(|t| {
            fn swap(n: &Node) -> Node {
                match n {
                    Node::Rel { pred, args } if args.len() == 2 => Node::Rel {
                        pred: pred.clone(),
                        args: vec![(args[0].0.clone(), args[1].1.clone()), (args[1].0.clone(), args[0].1.clone())],
                    },
                    Node::Not(q) => not(swap(q)),
                    Node::And(o) => and(o.iter().map(swap).collect()),
                    Node::Or(o) => or(o.iter().map(swap).collect()),
                    other => other.clone(),
                }
            }
            swap(&t.task.hidden)
        })
        .collect();
    let h = history_from(&wrong);
    let (lib, _) = learn("scratch-nest", &h, &Library::default());
    assert!(!lib.is_empty());
    let step = Options { lazy: true, guided: false, gate: Gate::Compatible, cap: CAP };
    let mut answered = 0;
    for loaded in &tasks {
        let out = guided::search_to(&problem(&loaded.task), &lib, step, PROBE);
        if out.level.is_some() {
            assert!(body::confirm(&loaded.task, &out.survivors).0, "{}", loaded.task.id);
            answered += 1;
        }
    }
    let stream = Stream::new(vec![("familiar", transfer::familiar(7_390_011))]);
    println!("answered {answered} of {}, stream {}", tasks.len(), stream.sizes());
}

/// Distinct canonical bodies have distinct identifiers over everything the histories offer.
#[test]
fn identities_do_not_collide_across_histories() {
    let mut seen: BTreeMap<String, String> = BTreeMap::new();
    let mut bodies = BTreeSet::new();
    let mut rng = Rng(0x6704_F002);
    for _ in 0..200 {
        let programs: Vec<Node> = (0..3).map(|_| random_program(&mut rng)).collect();
        for d in history_from(&programs).candidates {
            let body = format!("{:?}{}", d.params, d.body.encode());
            bodies.insert(body.clone());
            let old = seen.insert(d.id.clone(), body.clone());
            assert!(old.is_none_or(|o| o == body), "collision at {}", d.id);
        }
    }
    assert_eq!(seen.len(), bodies.len());
}
