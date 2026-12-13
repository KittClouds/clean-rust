//! Learner against the independent reference on bounded populations, and the harness controls.

use std::collections::{BTreeMap, BTreeSet, HashSet};

use grimoire_abstraction::candidates::{minimal, relevant};
use grimoire_abstraction::code::{Tables, width};
use grimoire_abstraction::def::{Def, Library};
use grimoire_abstraction::equiv::equivalent;
use grimoire_abstraction::node::{Node, T};
use grimoire_abstraction::rewrite::{Cost, Rewriter, component_cost};
use grimoire_abstraction::search::{Enumerator, Outcome, Policy, recruit, search, status_of};
use grimoire_abstraction::select::{
    SearchScorer, description_length, greedy_description, optimal_description, placebo, search_aware,
};
use grimoire_abstraction::universe::Universe;
use grimoire_abstraction_ref as reference;
use grimoire_gr04_harness::*;

/// A small random history: `n` programs over R, Q and P and `names` entities.
fn small_history(seed: u64, n: usize) -> Vec<Node> {
    let mut rng = Rng(seed);
    let names: Vec<String> = ["a", "b", "c"].iter().map(|s| s.to_string()).collect();
    let mut out: Vec<Node> = Vec::new();
    let literal = |rng: &mut Rng| {
        let a = match rng.below(3) {
            0 => atom("P", &[&rng.pick(&names)]),
            1 => atom("R", &[&rng.pick(&names), &rng.pick(&names)]),
            _ => atom("Q", &[&rng.pick(&names), &rng.pick(&names)]),
        };
        if rng.below(4) == 0 {
            not(a)
        } else {
            a
        }
    };
    while out.len() < n {
        let k = 2 + rng.below(2);
        let ops: Vec<Node> = (0..k).map(|_| literal(&mut rng)).collect();
        let p = if rng.below(4) == 0 { or(ops) } else { and(ops) };
        if p.cost() >= 3 && !out.contains(&p) {
            out.push(p);
        }
    }
    out
}

fn env3() -> Env {
    let names: Vec<String> = ["a", "b", "c", "d", "hub"].iter().map(|s| s.to_string()).collect();
    environment(&names, &names[..2], &[CTX.to_string()])
}

fn populations(env: &Env) -> Vec<Vec<Node>> {
    let mut out: Vec<Vec<Node>> = (0..6).map(|s| small_history(100 + s, 4)).collect();
    // Template-shaped histories, including outer variables under a quantifier.
    out.push(vec![
        hidden_template(0, "a", "b", "hub"),
        hidden_template(0, "c", "d", "hub"),
        hidden_template(2, "a", "c", "hub"),
        hidden_template(2, "b", "d", "hub"),
    ]);
    out.push(vec![
        exists(and(vec![atom("R", &["#0", "a"]), atom("Q", &["b", "#0"])])),
        exists(and(vec![atom("R", &["#0", "c"]), atom("Q", &["d", "#0"])])),
    ]);
    out.into_iter()
        .map(|h| h.iter().map(|p| env.canonicalize(p)).collect())
        .collect()
}

fn kernel(env: &Env) -> reference::Kernel<'_> {
    reference::Kernel {
        snap: env.registry.snapshot(env.generation).unwrap(),
        ctx: CTX,
        domain: DOMAIN,
    }
}

fn canonical_set(k: &reference::Kernel, defs: &[Def]) -> BTreeSet<String> {
    templates(defs)
        .iter()
        .map(|t| reference::canonical_template(k, t).expect("template accepted by the kernel"))
        .collect()
}

#[test]
fn candidate_sets_match_the_brute_force_reference() {
    let env = env3();
    let k = kernel(&env);
    let mut total = 0;
    for (i, history) in populations(&env).iter().enumerate() {
        let learned = minimal(history, &env.signatures);
        assert!(!learned.incomplete, "population {i}");
        let texts: Vec<String> = history.iter().map(Node::encode).collect();
        let all = reference::generalizations(&k, &texts);
        let least: BTreeSet<String> =
            all.iter().filter(|g| g.least).map(|g| g.canonical.clone()).collect();
        let got = canonical_set(&k, &learned.defs);
        let missing: Vec<&String> = least.difference(&got).collect();
        let extra: Vec<&String> = got.difference(&least).collect();
        println!(
            "population {i}: all {} least {} learner {} missing {} extra {}",
            all.len(),
            least.len(),
            got.len(),
            missing.len(),
            extra.len()
        );
        assert!(missing.is_empty() && extra.is_empty(), "population {i}\nmissing {missing:#?}\nextra {extra:#?}");
        total += got.len();
    }
    assert!(total > 50);
}

/// Every candidate reconstructs every site it matches, through the kernel.
#[test]
fn applications_reconstruct_their_sites() {
    let env = env3();
    let snap = env.registry.snapshot(env.generation).unwrap();
    let mut checked = 0;
    for history in populations(&env) {
        for d in minimal(&history, &env.signatures).defs {
            let lib = Library::from_defs(std::slice::from_ref(&d), &env.signatures).unwrap();
            for (_, site) in grimoire_abstraction::candidates::sites(&history) {
                let Some(args) = grimoire_abstraction::rewrite::matches(&d.body, d.params.len(), &site) else {
                    continue;
                };
                let built = lib.instantiate(&d.id, &args).expect("matching application");
                assert_eq!(built, site);
                let mut open = false;
                site.visit_terms(0, &mut |depth, t| {
                    open |= matches!(t, grimoire_abstraction::node::T::Var(i, _) if *i >= depth);
                });
                if !open {
                    Library::verify(&built, &site, snap, CTX).unwrap();
                    checked += 1;
                }
            }
        }
    }
    assert!(checked > 100, "{checked}");
}

/// Some libraries over a population's candidates, including overlapping ones.
fn sample_libraries(env: &Env, history: &[Node], seed: u64) -> Vec<Library> {
    let defs = relevant(&minimal(history, &env.signatures).defs, history);
    let mut rng = Rng(seed);
    let mut out = vec![Library::default()];
    for _ in 0..8 {
        let mut chosen: Vec<Def> = Vec::new();
        for _ in 0..1 + rng.below(4) {
            let d = defs[rng.below(defs.len())].clone();
            if !chosen.iter().any(|c| c.id == d.id) {
                chosen.push(d);
            }
        }
        out.push(Library::from_defs(&chosen, &env.signatures).unwrap());
    }
    out
}

fn widths(t: &Tables) -> reference::Widths {
    reference::Widths {
        preds: t.preds.len(),
        concepts: t.concepts.len(),
        domains: t.domains.len(),
        entities: t.entities.len(),
        literals: t.literals.len(),
    }
}

/// Reference `J`: definition bits plus every program's cheapest cover.
fn reference_j(
    k: &reference::Kernel,
    programs: &[Node],
    defs: &[Def],
    tables: &Tables,
) -> u64 {
    let w = widths(tables);
    let ts = templates(defs);
    let expansions: Vec<Vec<reference::Expansions>> =
        (0..2).map(|d| reference::call_expansions(k, &ts, &tables.entities, d)).collect();
    let mut bits = reference::library_header_bits(defs.len());
    for t in &ts {
        bits += reference::definition_bits(&reference::canonical_template(k, t).unwrap(), t.arity, w);
    }
    let cheapest = reference::Cheapest {
        model: reference::Model::Bits(w),
        library_size: defs.len(),
        expansions: &expansions,
    };
    bits + programs.iter().map(|p| cheapest.cost(&reference::Sx::parse(&p.encode()), 0)).sum::<u64>()
}

#[test]
fn rewrite_costs_match_the_reference() {
    let env = env3();
    let k = kernel(&env);
    let mut compared = 0;
    for (i, history) in populations(&env).iter().enumerate() {
        let tables = Tables::from_programs(history, env.registry.snapshot(env.generation).unwrap(), CTX);
        let entities = entities_of(history);
        for lib in sample_libraries(&env, history, i as u64) {
            let ts = templates(lib.defs());
            let expansions: Vec<Vec<reference::Expansions>> =
                (0..2).map(|d| reference::call_expansions(&k, &ts, &entities, d)).collect();
            let comp = reference::Cheapest {
                model: reference::Model::Components,
                library_size: lib.len(),
                expansions: &expansions,
            };
            for p in history {
                let x = reference::Sx::parse(&p.encode());
                assert_eq!(component_cost(&lib, p), comp.cost(&x, 0), "population {i} {}", p.encode());
                compared += 1;
            }
            let (lib_bits, body) = description_length(history, &lib, &tables);
            assert_eq!(lib_bits + body, reference_j(&k, history, lib.defs(), &tables), "population {i}");
        }
    }
    println!("compared {compared} program costs");
}

#[test]
fn bounded_optimum_matches_exhaustive_subsets() {
    let env = env3();
    let k = kernel(&env);
    let mut greedy_gaps = 0;
    for (i, history) in populations(&env).iter().enumerate() {
        let tables = Tables::from_programs(history, env.registry.snapshot(env.generation).unwrap(), CTX);
        let defs = relevant(&minimal(history, &env.signatures).defs, history);
        let limit = if defs.len() > 40 { 2 } else { 3 };
        let got = optimal_description(history, &defs, limit, &tables, &env.signatures, u64::MAX);
        let greedy = greedy_description(history, &defs, limit, &tables, &env.signatures);
        assert!(!got.incomplete);
        // Every subset, scored by the learner's cost and, for the winner, by the reference.
        let mut best = description_length(history, &Library::default(), &tables);
        let mut best_total = best.0 + best.1;
        let mut stack: Vec<usize> = Vec::new();
        fn visit(from: usize, limit: usize, n: usize, stack: &mut Vec<usize>, f: &mut impl FnMut(&[usize])) {
            for i in from..n {
                stack.push(i);
                f(stack);
                if stack.len() < limit {
                    visit(i + 1, limit, n, stack, f);
                }
                stack.pop();
            }
        }
        let mut best_set: Vec<Def> = vec![];
        visit(0, limit, defs.len(), &mut stack, &mut |ids| {
            let chosen: Vec<Def> = ids.iter().map(|&x| defs[x].clone()).collect();
            let lib = Library::from_defs(&chosen, &env.signatures).unwrap();
            best = description_length(history, &lib, &tables);
            if best.0 + best.1 < best_total {
                best_total = best.0 + best.1;
                best_set = chosen;
            }
        });
        println!("population {i}: candidates {} optimum {} greedy {}", defs.len(), best_total, greedy.score);
        assert_eq!(got.score, best_total, "population {i}");
        assert_eq!(best_total, reference_j(&k, history, &best_set, &tables), "population {i}");
        greedy_gaps += u64::from(greedy.score > got.score);
        let _ = width(1);
    }
    println!("greedy was suboptimal on {greedy_gaps} populations");
}

fn level_sets(universe: &Universe, lib: &Library) -> Vec<BTreeSet<String>> {
    let mut e = Enumerator::new(universe, lib, u64::MAX);
    (1..=universe.max_size)
        .map(|c| {
            e.level(c);
            e.closed_at(c).iter().map(|&id| e.node(id, 0).encode()).collect()
        })
        .collect()
}

/// The enumerator's minimum-cost levels equal the reference's, computed program by program.
fn check_universe(env: &Env, universe: &Universe, libs: &[Library], label: &str) {
    let k = kernel(env);
    let members = env.domains[DOMAIN].clone();
    let spec = reference_spec(universe, &members);
    let items = reference::enumerate(&spec, &|_| (0, 0));
    let entities: Vec<String> = universe.terms.iter().map(|t| t.encode()[5..t.encode().len() - 1].to_string()).collect();
    for (n, lib) in libs.iter().enumerate() {
        let ts = templates(lib.defs());
        let expanded: Vec<HashSet<String>> = (0..items.len())
            .map(|d| {
                reference::call_expansions(&k, &ts, &entities, d)
                    .into_iter()
                    .flat_map(|m| m.into_keys())
                    .collect()
            })
            .collect();
        let cost = reference::minimum_costs(&items, &expanded);
        let mut want: Vec<BTreeSet<String>> = vec![BTreeSet::new(); universe.max_size];
        for (item, c) in items[0].iter().zip(&cost[0]) {
            want[c - 1].insert(item.text.clone());
        }
        let got = level_sets(universe, lib);
        for c in 0..universe.max_size {
            assert_eq!(
                got[c],
                want[c],
                "{label} library {n} level {}: only learner {:?}; only reference {:?}",
                c + 1,
                got[c].difference(&want[c]).take(3).collect::<Vec<_>>(),
                want[c].difference(&got[c]).take(3).collect::<Vec<_>>()
            );
        }
        let counts: Vec<usize> = got.iter().map(BTreeSet::len).collect();
        println!("{label} library {n} ({} definitions): levels {counts:?}", lib.len());
    }
}

#[test]
fn minimum_cost_levels_match_the_reference() {
    let env = env3();
    let names: Vec<String> = ["a", "b", "c"].iter().map(|s| s.to_string()).collect();
    let flat = universe_over(&["R", "P"], &names, 5);
    let history = small_history(7, 6);
    let history: Vec<Node> = history.iter().map(|p| env.canonicalize(p)).collect();
    let mut libs = sample_libraries(&env, &history, 3);
    libs.truncate(5);
    check_universe(&env, &flat, &libs, "ground");

    let two: Vec<String> = vec!["a".into(), "b".into()];
    let mut quantified = universe_over(&["R", "Q"], &two, 4);
    quantified.domains = vec![DOMAIN.into()];
    quantified.max_quantifiers = 1;
    let h: Vec<Node> = vec![
        exists(and(vec![atom("R", &["#0", "a"]), atom("Q", &["b", "#0"])])),
        exists(and(vec![atom("R", &["#0", "b"]), atom("Q", &["a", "#0"])])),
        and(vec![atom("R", &["a", "a"]), atom("Q", &["a", "b"])]),
        and(vec![atom("R", &["b", "b"]), atom("Q", &["b", "a"])]),
    ]
    .iter()
    .map(|p| env.canonicalize(p))
    .collect();
    let mut libs = sample_libraries(&env, &h, 11);
    libs.truncate(5);
    check_universe(&env, &quantified, &libs, "quantified");
}

#[test]
fn equivalence_and_static_steps_agree() {
    let env = env3();
    let members = env.domains[DOMAIN].clone();
    let programs: Vec<Node> = small_history(5, 40).iter().map(|p| env.canonicalize(p)).collect();
    let mut equal = 0;
    for a in &programs {
        for b in programs.iter().take(12) {
            let l = equivalent(a, b, &env.domains);
            let r = reference::equivalent(&a.encode(), &b.encode(), &members);
            assert_eq!(l.equal, r.0, "{} vs {}", a.encode(), b.encode());
            equal += u64::from(l.equal);
        }
    }
    assert!(equal > 0);
    // Absorption is an equivalence the canonical form does not apply.
    let x = env.canonicalize(&atom("P", &["a"]));
    let y = env.canonicalize(&or(vec![atom("P", &["a"]), and(vec![atom("P", &["a"]), atom("P", &["b"])])]));
    assert_ne!(x, y);
    assert!(equivalent(&x, &y, &env.domains).equal);
    let task = &tasks_w4(1, 1, 8, 4)[0];
    for p in small_history(9, 20) {
        let p = p.map_terms(0, &mut |_, _| grimoire_abstraction::node::T::Ref("hub".into())).normalize().0;
        let (_, steps) = status_of(&task.view(), 0, &p.source()).unwrap();
        assert_eq!(steps, p.steps(&|_| 4));
    }
}

#[test]
fn greedy_is_not_reported_as_the_optimum() {
    // Found by a seeded search (first gap at seed 168): greedy takes a broad definition first.
    let env = env3();
    let history: Vec<Node> = small_history(1168, 6).iter().map(|p| env.canonicalize(p)).collect();
    let tables = Tables::from_programs(&history, env.registry.snapshot(env.generation).unwrap(), CTX);
    let defs = relevant(&minimal(&history, &env.signatures).defs, &history);
    let greedy = greedy_description(&history, &defs, 3, &tables, &env.signatures);
    let best = optimal_description(&history, &defs, 3, &tables, &env.signatures, u64::MAX);
    println!("greedy {} optimum {}", greedy.score, best.score);
    assert!(best.score < greedy.score);
}

/// Tasks that differ only in the hidden program present the same view to recruitment.
#[test]
fn the_view_does_not_depend_on_the_hidden_program() {
    let build = |hidden: Node| {
        build_task(TaskSpec {
            id: "v".into(),
            class: Class::Beneficial,
            kind: "control",
            preds: &["P", "Q", "R"],
            entities: vec!["m".into(), "n".into(), "hub".into()],
            fresh: vec!["m".into(), "n".into()],
            hidden,
            mimics: vec![],
            quantifiers: 0,
            max_size: 4,
            worlds: 6,
            seed: 5,
        })
    };
    let a = build(and(vec![atom("R", &["m", "n"]), atom("Q", &["n", "m"])]));
    let b = build(atom("P", &["m"]));
    assert_eq!(a.universe.preds, b.universe.preds);
    assert_eq!(a.universe.terms, b.universe.terms);
}

#[test]
fn task_entities_are_absent_from_history() {
    let history: BTreeSet<String> = history_entities().into_iter().collect();
    for t in tasks_w4(3, 4, 8, 4) {
        assert!(t.fresh.iter().all(|e| !history.contains(e)), "{}", t.id);
        for e in entities_of(std::slice::from_ref(&t.hidden)) {
            // Only the anchor constant persists from history.
            assert!(e == "hub" || !history.contains(&e), "{}: {e}", t.id);
        }
    }
}

#[test]
fn recruitment_cannot_see_the_hidden_program() {
    let history = history_w1(11, 3);
    let env = env3();
    let history: Vec<Node> = history.iter().map(|p| env.canonicalize(p)).collect();
    let all = minimal(&history, &env.signatures).defs;
    let library = Library::from_defs(&relevant(&all, &history), &env.signatures).unwrap();
    let tasks = tasks_w4(3, 4, 8, 4);
    let a = &tasks[0];
    for policy in [Policy::None, Policy::All, Policy::Declared] {
        let before = recruit(&a.view(), &library, &policy).len();
        for other in &tasks {
            // Same view, different hidden program: recruitment must not change.
            let swapped = Task { hidden: other.hidden.clone(), ..clone_view(a) };
            assert_eq!(recruit(&swapped.view(), &library, &policy).len(), before);
        }
    }
}

fn clone_view(t: &Task) -> Task {
    Task {
        id: t.id.clone(),
        class: t.class,
        kind: t.kind,
        env: Env {
            registry: t.env.registry.clone(),
            generation: t.env.generation,
            store: t.env.store.clone(),
            signatures: t.env.signatures.clone(),
            domains: t.env.domains.clone(),
        },
        worlds: t.worlds.clone(),
        observed: t.observed.clone(),
        universe: t.universe.clone(),
        hidden: t.hidden.clone(),
        fresh: t.fresh.clone(),
    }
}

#[test]
fn constructed_mimics_are_not_reported_solved() {
    let tasks = tasks_w4(3, 6, 12, 5);
    let empty = Library::default();
    let mut ambiguous = 0;
    for t in tasks.iter().filter(|t| t.class == Class::Ambiguous).take(3) {
        let cert = certify(t);
        assert!(!cert.identified, "{}", t.id);
        let r = search(&t.view(), &empty, u64::MAX);
        assert_eq!(r.outcome, Outcome::MinimalAmbiguous, "{}", t.id);
        ambiguous += 1;
    }
    assert_eq!(ambiguous, 3);
}

/// The search returns the reference's smallest consistent program when no library is used.
#[test]
fn baseline_search_agrees_with_the_certificate() {
    let tasks = tasks_w4(21, 3, 12, 5);
    let mut levels = BTreeMap::new();
    for t in &tasks {
        let cert = certify(t);
        let r = search(&t.view(), &Library::default(), u64::MAX);
        assert_eq!(r.level, Some(cert.smallest), "{}", t.id);
        *levels.entry(cert.smallest).or_insert(0) += 1;
    }
    println!("smallest consistent sizes {levels:?}");
    let _ = Cost::Components;
    let _: Option<Rewriter> = None;
}

/// A placebo that names a constant the tasks do not contain can never be applied to them.
#[test]
fn placebo_uses_only_the_reference_constants() {
    let env = env3();
    let sigs = &env.signatures;
    let reference = Library::from_defs(
        &[
            Def::new(&and(vec![atom("R", &["?0", "?1"]), atom("Q", &["?1", "a"])]), sigs).unwrap(),
            Def::new(&or(vec![atom("Q", &["?0", "a"]), atom("R", &["?1", "?0"])]), sigs).unwrap(),
        ],
        sigs,
    )
    .unwrap();
    let universe = universe_over(&["P", "Q", "R"], &["a".into(), "b".into()], 4);
    let p = placebo(&reference, &universe, sigs, 11);
    assert_eq!(p.len(), reference.len());
    for d in p.defs() {
        d.body.visit_terms(0, &mut |_, t| {
            if let T::Ref(e) = t {
                assert_eq!(e, "a");
            }
        });
    }
}

/// Skipping candidates that lower no program's cost must not change what forward selection picks.
#[test]
fn search_aware_shortcut_matches_unshortened_selection() {
    let env = env3();
    let sigs = &env.signatures;
    for seed in [3, 4, 5] {
        let history: Vec<Node> = small_history(seed, 5).iter().map(|p| env.canonicalize(p)).collect();
        let defs = relevant(&minimal(&history, sigs).defs, &history);
        let largest = history.iter().map(Node::cost).max().unwrap();
        let universe = universe_over(&["P", "Q", "R"], &["a".into(), "b".into(), "c".into()], largest);
        let allowed: BTreeSet<String> = defs.iter().map(|d| d.id.clone()).collect();
        let scorer = SearchScorer::new(&history, &universe, vec![allowed; history.len()]);

        let mut ledger = Default::default();
        let mut chosen: Vec<Def> = Vec::new();
        let mut best = scorer.score(&Library::default(), &mut ledger);
        while chosen.len() < 2 {
            let step = defs
                .iter()
                .filter(|c| !chosen.iter().any(|d| d.id == c.id))
                .map(|c| {
                    let mut v = chosen.clone();
                    v.push(c.clone());
                    let s = scorer.score(&Library::from_defs(&v, sigs).unwrap(), &mut ledger);
                    (s, c.id.clone(), c.clone())
                })
                .min_by(|x, y| (x.0, &x.1).cmp(&(y.0, &y.1)));
            let Some((s, _, d)) = step.filter(|x| x.0 < best) else { break };
            best = s;
            chosen.push(d);
        }

        let fast = search_aware(&scorer, &defs, 2, sigs);
        let ids = |v: &[Def]| v.iter().map(|d| d.id.clone()).collect::<BTreeSet<_>>();
        println!("seed {seed}: score {} with {} definitions", fast.score, fast.library.len());
        assert_eq!(fast.score, best, "seed {seed}");
        assert_eq!(ids(&fast.library.defs().into_iter().cloned().collect::<Vec<_>>()), ids(&chosen));
    }
}
