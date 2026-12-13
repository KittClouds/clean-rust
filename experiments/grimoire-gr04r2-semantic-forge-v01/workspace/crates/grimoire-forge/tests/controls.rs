//! Deliberate failures that each instrument has to detect before its results are read.

use grimoire_abstraction::def::Library;
use grimoire_forge::body::{Body, Refusal, check, shadow};
use grimoire_forge::family::{FLAT_LEVELS, Zdd, flat_search};
use grimoire_forge::guided::{self, Options};
use grimoire_forge::interval::{bounded_core, obstruction};
use grimoire_forge::living::Family;
use grimoire_forge::populations::{Population, population};
use grimoire_forge::support::{Literals, Lits, covers, covers_over};
use grimoire_gr04r::engine::{Gate, Mode, minimum_costs, search};
use grimoire_gr04r::{Problem, Sig, kernel_confirms, parse, problem};
use grimoire_k0::store::{AdmitRequest, TrustedHarness};

fn load(name: &str) -> Population {
    population(name, &serde_json::Value::Null)
}

fn survivor(p: &Population, t: usize) -> String {
    search(&problem(&p.tasks[t]), &Library::default(), Gate::All, Mode::Goal, p.cap).survivors[0].clone()
}

#[test]
fn certificates_match_k0_and_forgeries_are_refused() {
    let p = load("w4");
    let task = &p.tasks[0];
    let source = survivor(&p, 0);
    let mut body = Body::new(task);
    let c = body.certify(&source).expect("admitted");
    assert!(body.matches_observed(&c) && shadow(task, &c));
    assert_eq!(check(task, &c), Ok(()));
    // A forged result, a support/opposition exchange, a wrong step count and a wrong identity.
    let mut forged = c.clone();
    forged.status.pos ^= 1;
    assert_eq!(check(task, &forged), Err(Refusal::NotPreserved));
    assert!(!shadow(task, &forged));
    let mut swapped = c.clone();
    std::mem::swap(&mut swapped.status.pos, &mut swapped.status.neg);
    assert_eq!(check(task, &swapped), Err(Refusal::NotPreserved));
    let mut cheap = c.clone();
    cheap.steps_per_world -= 1;
    assert_eq!(check(task, &cheap), Err(Refusal::NotPreserved));
    let mut renamed = c.clone();
    renamed.key.replace_range(0..1, if c.key.starts_with('0') { "1" } else { "0" });
    assert_eq!(check(task, &renamed), Err(Refusal::NotPreserved));
    // Another task has other entities: the source is not admissible there, and a certificate for it
    // is refused.
    assert!(check(&p.tasks[1], &c).is_err());
    assert!(matches!(Body::new(&p.tasks[1]).certify(&source), Err(Refusal::Inadmissible(_))));
}

#[test]
fn changed_evidence_and_scope_invalidate_an_evaluation() {
    let mut p = load("w4");
    let source = survivor(&p, 0);
    let c = Body::new(&p.tasks[0]).certify(&source).expect("admitted");
    let task = &mut p.tasks[0];
    let atom = grimoire_forge::forensics::atoms_of(&source)[0].clone();
    let harness = TrustedHarness::acquire("forge-controls");
    let context = task.worlds[0].clone();
    for positive in [true, false] {
        task.env
            .store
            .admit(&harness, &task.env.registry, &AdmitRequest {
                context: &context,
                receipt: &format!("control-{positive}"),
                positive,
                atom: &atom,
                generation: task.env.generation,
                source: "owner:forge-controls",
            })
            .expect("admission");
    }
    assert_eq!(check(task, &c), Err(Refusal::StaleEvidence));
    let again = Body::new(task).certify(&source).expect("admitted");
    assert_ne!(again.key, c.key, "an identity must not survive an evidence change");
    assert!(shadow(task, &again));
    // Fewer worlds is another authority scope.
    task.worlds.truncate(47);
    assert_eq!(check(task, &again), Err(Refusal::WrongScope));
}

#[test]
fn inadmissible_sources_are_not_rescued_by_their_meaning() {
    let p = load("w4");
    let task = &p.tasks[0];
    let atom = grimoire_forge::forensics::atoms_of(&survivor(&p, 0))[0].clone();
    // Means just the atom, but is far beyond K0's limits: it must stay rejected.
    let huge = format!("(and {})", vec![atom.as_str(); 20_000].join(" "));
    assert!(matches!(Body::new(task).certify(&huge), Err(Refusal::Inadmissible(_))));
    // A quantified source is admissible to K0 and outside this body: refused, not approximated.
    let quantified = "(exists $x D (rel P@1 (x $x)))";
    assert_eq!(Body::new(task).certify(quantified), Err(Refusal::Unsupported));
}

#[test]
fn the_family_loses_and_invents_no_alternative() {
    let p = load("sparse8");
    let mut nonempty = 0;
    for task in p.tasks.iter().step_by(8) {
        let pb = problem(task);
        let lits = Literals::new(&pb);
        let z = Zdd::conjunctions(&pb, &lits, 3, 2_000_000);
        let t = pb.target;
        let usable: Vec<usize> = (0..lits.sigs.len()).filter(|&l| lits.sigs[l].covers(t)).collect();
        let mut brute = Vec::new();
        for (i, &a) in usable.iter().enumerate() {
            for (j, &b) in usable.iter().enumerate().skip(i) {
                for &c in usable.iter().skip(j) {
                    let mut s = Lits::single(a);
                    s.insert(b);
                    s.insert(c);
                    if s.iter().map(|l| lits.sigs[l]).reduce(Sig::and) == Some(t) {
                        brute.push(s);
                    }
                }
            }
        }
        brute.sort();
        brute.dedup();
        assert_eq!(z.count(), brute.len() as u128, "{}", task.id);
        assert!(brute.iter().all(|&s| z.contains(s)));
        assert_eq!(z.least().map(|x| x.0), brute.iter().map(|s| s.weight()).min());
        if let Some(first) = brute.first() {
            nonempty += 1;
            // A set outside the family is not reported as a member.
            let outside = (0..lits.sigs.len()).find(|l| !usable.contains(l)).map(|l| first.union(Lits::single(l)));
            assert!(outside.is_none_or(|s| !z.contains(s)));
        }
    }
    assert!(nonempty > 0);
}

#[test]
fn flat_families_give_the_inherited_answers_at_the_flat_levels() {
    let mut compared = 0;
    for name in ["w4", "sparse8", "sparse16", "deep6"] {
        let p = load(name);
        for task in &p.tasks {
            let pb = problem(task);
            let want = search(&pb, &Library::default(), Gate::All, Mode::Goal, p.cap);
            let got = flat_search(&pb, &Literals::new(&pb));
            match want.level {
                Some(c) if c <= FLAT_LEVELS => {
                    assert_eq!(got, Some((c, want.survivors.clone())), "{name} {}", task.id);
                    compared += 1;
                }
                _ => assert_eq!(got, None, "{name} {}", task.id),
            }
        }
    }
    assert!(compared > 200);
}

#[test]
fn observations_alike_are_not_meanings_alike() {
    // Few worlds leave several inequivalent programs with one observed signature.
    let p = load("sparse8");
    let found = p.tasks.iter().find_map(|task| {
        let s = search(&problem(task), &Library::default(), Gate::All, Mode::Goal, p.cap).survivors;
        (s.len() > 1).then_some((task, s))
    });
    let (task, survivors) = found.expect("an ambiguous task");
    let mut body = Body::new(task);
    let a = body.certify(&survivors[0]).expect("admitted");
    let b = body.certify(&survivors[1]).expect("admitted");
    assert_eq!(a.status, b.status);
    assert_ne!(a.canonical, b.canonical);
    assert_ne!(a.key, b.key, "equal observations must not merge identities");
    assert!(survivors.iter().all(|s| kernel_confirms(task, s).0));
    let verdict = grimoire_gr04r::verdict(task, &survivors);
    assert!(verdict.classes > 1);
}

#[test]
fn obstructions_are_witnessed_and_minimal() {
    let p = load("deep7");
    let task = &p.tasks[0];
    let pb = problem(task);
    let lits = Literals::new(&pb);
    assert_eq!(obstruction(&pb, &lits), None);
    // Too small a bound obstructs a solvable task, so the guide's bound must be the universe's.
    let tight = covers(&pb, &lits, 2, 1_000_000);
    assert!(tight.minimal.is_empty() && search(&pb, &Library::default(), Gate::All, Mode::Goal, p.cap).level.is_some());
    // A truncated cover list says so.
    assert!(covers(&pb, &lits, 6, 1).truncated);
    // Every minimal cover is a cover, and no literal of it is redundant.
    let c = covers(&pb, &lits, 6, 1_000_000);
    for cover in &c.minimal {
        for l in cover.iter() {
            let smaller = cover.minus(Lits::single(l));
            assert!(!c.minimal.iter().any(|m| m.subset_of(smaller)));
        }
    }
    // Not every corrupted task is obstructed within the bound; take the first that is.
    let (bad, lits, (one, zero)) = p
        .tasks
        .iter()
        .find_map(|task| {
            let pb = problem(task);
            let lits = Literals::new(&pb);
            let mut target = pb.target;
            target.p ^= 1;
            let bad = Problem { universe: pb.universe, target, mask: pb.mask, atoms: pb.atoms.clone() };
            let core = bounded_core(&bad, &lits, 6, 2_000_000)?;
            Some((bad, lits, core))
        })
        .expect("an obstructed task");
    assert!(covers_over(&bad, &lits, one, zero, 6, 2_000_000).minimal.is_empty());
    // Dropping any point of the witness admits a support again.
    for i in 0..128u32 {
        let drop = |s: Sig| Sig {
            p: if i < 64 { s.p & !(1 << i) } else { s.p },
            q: if i >= 64 { s.q & !(1 << (i - 64)) } else { s.q },
        };
        for (a, b) in [(drop(one), zero), (one, drop(zero))] {
            if (a, b) != (one, zero) {
                assert!(!covers_over(&bad, &lits, a, b, 6, 2_000_000).minimal.is_empty());
            }
        }
    }
    let o = Options { lazy: false, guided: true, gate: Gate::All, cap: p.cap };
    let out = guided::search(&bad, &Library::default(), o);
    assert!(out.obstructed && out.level.is_none());
    assert!(search(&bad, &Library::default(), Gate::All, Mode::Goal, p.cap).level.is_none());
}

#[test]
fn a_missed_dependency_is_visible_against_recomputation() {
    let mut p = load("w4");
    let task = &mut p.tasks[0];
    let mut programs: Vec<String> = minimum_costs(&problem(task), &Library::default(), 3).into_keys().collect();
    programs.sort();
    let (mut family, _) = Family::build(task, &programs);
    let atom = family.atom_keys()[0].clone();
    let harness = TrustedHarness::acquire("forge-controls");
    // Give the atom both kinds of support in every world, so its planes certainly change.
    for (w, context) in task.worlds.clone().iter().enumerate() {
        for positive in [true, false] {
            task.env
                .store
                .admit(&harness, &task.env.registry, &AdmitRequest {
                    context,
                    receipt: &format!("miss-{w}-{positive}"),
                    positive,
                    atom: &atom,
                    generation: task.env.generation,
                    source: "owner:forge-controls",
                })
                .expect("admission");
        }
    }
    let stale = family.values.clone();
    family.repair(task, &[]);
    assert_eq!(family.values, stale, "nothing was declared changed");
    let index = family.atom_index(&atom).expect("atom");
    family.repair(task, &[index]);
    let repaired = family.values.clone();
    family.recompute(task);
    assert_eq!(repaired, family.values);
    assert_ne!(repaired, stale);
    // And the repaired values are K0's.
    let mut body = Body::new(task);
    for p in programs.iter().step_by(97) {
        let c = body.certify(p).expect("admitted");
        assert!(shadow(task, &c));
        assert!(parse(task, p).cost() <= 3);
    }
}
