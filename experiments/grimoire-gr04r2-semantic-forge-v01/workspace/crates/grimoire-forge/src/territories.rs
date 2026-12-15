//! Measurements for the family, interval, obstruction, observation-query and incremental
//! territories. Each is reported on its own; none is pooled into the synthesis comparison.

use std::collections::{BTreeMap, BTreeSet};
use std::time::Instant;

use grimoire_abstraction::def::Library;
use grimoire_abstraction::node::Node;
use grimoire_abstraction::search::status_of;
use grimoire_abstraction::select::placebo;
use grimoire_gr04_harness::{Rng, Task, history_entities, universe_over};
use grimoire_gr04r::engine::{Gate, Mode, search};
use grimoire_gr04r::{Problem, Sig, parse, problem, verdict};
use grimoire_k0::store::{AdmitRequest, TrustedHarness};
use serde_json::{Value, json};

use crate::arms;
use crate::family::{Zdd, derivations};
use crate::guided::{self, Options};
use crate::interval::{bounded_core, interval, meaning, obstruction};
use crate::living;
use crate::populations::{Population, population};
use crate::support::{Literals, Lits, covers, covers_over};

/// The task as its first `worlds` worlds show it.
fn restricted<'a>(pb: &Problem<'a>, worlds: usize) -> Problem<'a> {
    let m = grimoire_gr04r::mask(worlds);
    let cut = |s: Sig| Sig { p: s.p & m, q: s.q & m };
    Problem {
        universe: pb.universe,
        target: cut(pb.target),
        mask: m,
        atoms: pb.atoms.iter().map(|(k, &s)| (k.clone(), cut(s))).collect(),
    }
}

/// Every consistent literal set of at most four, by enumeration: the comparator for the diagram.
fn explicit(pb: &Problem, lits: &Literals) -> Vec<Lits> {
    let t = pb.target;
    let usable: Vec<usize> = (0..lits.sigs.len()).filter(|&l| lits.sigs[l].covers(t)).collect();
    let mut out = Vec::new();
    fn go(usable: &[usize], lits: &Literals, t: Sig, from: usize, acc: Option<Sig>, set: Lits, out: &mut Vec<Lits>) {
        if acc == Some(t) {
            out.push(set);
        }
        if set.count() == 4 {
            return;
        }
        for (i, &l) in usable.iter().enumerate().skip(from) {
            let next = acc.map_or(lits.sigs[l], |a| a.and(lits.sigs[l]));
            go(usable, lits, t, i + 1, Some(next), set.union(Lits::single(l)), out);
        }
    }
    go(&usable, lits, t, 0, None, Lits::default(), &mut out);
    out
}

/// Component literal sets: single literals, and every admissible application of a definition whose
/// expansion is a flat conjunction of literals.
fn conjunctive_components(pb: &Problem, lits: &Literals, library: &Library) -> Vec<Lits> {
    let atom_at: BTreeMap<&str, usize> = lits.atoms.iter().enumerate().map(|(i, a)| (a.as_str(), i)).collect();
    let literal = |n: &Node| match n {
        Node::Rel { .. } => atom_at.get(n.encode().as_str()).map(|i| 2 * i),
        Node::Not(q) => atom_at.get(q.encode().as_str()).map(|i| 2 * i + 1),
        _ => None,
    };
    let mut out: Vec<Lits> = (0..lits.sigs.len()).map(Lits::single).collect();
    for def in library.defs() {
        for args in pb.universe.tuples(&def.params, 0) {
            let Ok(Node::And(o)) = library.instantiate(&def.id, &args) else { continue };
            let Some(ls) = o.iter().map(literal).collect::<Option<Vec<_>>>() else { continue };
            let mut set = Lits::default();
            ls.into_iter().for_each(|l| set.insert(l));
            out.push(set);
        }
    }
    out
}

pub fn family(p: &Population) -> Vec<Value> {
    let mut rows = Vec::new();
    for task in p.tasks.iter().step_by(4) {
        let pb = problem(task);
        for worlds in [4usize, 8, 16, 32, 48] {
            let pb = restricted(&pb, worlds);
            let lits = Literals::new(&pb);
            let started = Instant::now();
            let all = Zdd::conjunctions(&pb, &lits, usize::MAX, 2_000_000);
            let all_us = started.elapsed().as_secs_f64() * 1e6;
            let started = Instant::now();
            let four = Zdd::conjunctions(&pb, &lits, 4, 2_000_000);
            let four_us = started.elapsed().as_secs_f64() * 1e6;
            let started = Instant::now();
            let listed = explicit(&pb, &lits);
            let listed_us = started.elapsed().as_secs_f64() * 1e6;
            let exact = !four.truncated
                && four.count() == listed.len() as u128
                && listed.iter().all(|&s| four.contains(s))
                && four.least().map(|x| x.0) == listed.iter().map(|s| s.weight()).min();
            let (distinct, histories) =
                derivations(&pb, &conjunctive_components(&pb, &lits, &p.every), &lits, 4, 4);
            rows.push(json!({
                "population": p.name, "task": task.id, "worlds": worlds, "components": all.components.len(),
                "family_any_size": all.count().to_string(), "nodes_any_size": all.size(), "states_any_size": all.states,
                "us_any_size": all_us, "truncated": all.truncated,
                "family_four": four.count().to_string(), "nodes_four": four.size(), "states_four": four.states,
                "us_four": four_us, "us_enumerate_four": listed_us, "matches_enumeration": exact,
                "canonical_with_definitions": distinct, "derivations_with_definitions": histories,
            }));
        }
    }
    rows
}

/// Flip the first world's supporting bit of the target: an observation set nothing small explains.
fn perturbed<'a>(pb: &Problem<'a>) -> Problem<'a> {
    let mut target = pb.target;
    target.p ^= 1;
    Problem { universe: pb.universe, target, mask: pb.mask, atoms: pb.atoms.clone() }
}

/// The supporting status of a program when literal `2i` is atom `i`'s support and `2i + 1` its opposition.
fn supports(n: &Node, atom_at: &BTreeMap<String, usize>, x: Lits) -> (bool, bool) {
    match n {
        Node::Rel { .. } => {
            let i = atom_at[&n.encode()];
            (x.contains(2 * i), x.contains(2 * i + 1))
        }
        Node::Not(q) => {
            let (p, n) = supports(q, atom_at, x);
            (n, p)
        }
        Node::And(o) => o.iter().map(|c| supports(c, atom_at, x)).fold((true, false), |a, b| (a.0 && b.0, a.1 || b.1)),
        Node::Or(o) => o.iter().map(|c| supports(c, atom_at, x)).fold((false, true), |a, b| (a.0 || b.0, a.1 && b.1)),
        other => panic!("not propositional: {}", other.encode()),
    }
}

/// Construction cost against family size on random components: `points` observations to be
/// excluded, each component excluding a point with probability `density`.
pub fn family_synthetic() -> Vec<Value> {
    let mut rows = Vec::new();
    for components in [20usize, 40, 60] {
        for points in [8u32, 16, 24, 32, 48, 64] {
            for density in [10usize, 25, 50] {
                let mut rng = Rng(0x6704_9200 + components as u64 * 1000 + u64::from(points) * 10 + density as u64);
                let mask = grimoire_gr04r::mask(points as usize);
                let parts: Vec<(usize, Sig, usize)> = (0..components)
                    .map(|i| {
                        // A signature bit of zero excludes that point.
                        let p = (0..points).filter(|_| rng.below(100) >= density).fold(0u64, |a, b| a | 1 << b);
                        (i, Sig { p, q: 0 }, 1)
                    })
                    .collect();
                let started = Instant::now();
                let z = Zdd::over(parts, Sig { p: mask, q: 0 }, usize::MAX, 1_000_000);
                let us = started.elapsed().as_secs_f64() * 1e6;
                rows.push(json!({"components": components, "points": points, "density_percent": density,
                    "family": (!z.truncated).then(|| z.count().to_string()), "nodes": z.size(), "states": z.states,
                    "us": us, "truncated": z.truncated}));
            }
        }
    }
    rows
}

/// What the two libraries cost to acquire: history preparation and definition selection.
pub fn acquisition(p: &Population, repeats: usize) -> Value {
    let time = |four: bool| {
        let mut t: Vec<f64> = (0..repeats)
            .map(|_| {
                let started = Instant::now();
                let h = grimoire_gr04r::history(p.history_seed);
                if four {
                    drop(grimoire_gr04r::acquire(&h, 4));
                } else {
                    drop(Library::from_defs(&h.candidates, &h.signatures));
                }
                started.elapsed().as_secs_f64() * 1e6
            })
            .collect();
        t.sort_by(f64::total_cmp);
        t[t.len() / 2]
    };
    json!({"population": p.name, "history_seed": p.history_seed, "definitions_every": p.every.defs().len(),
        "acquisition_us_four": time(true), "acquisition_us_every": time(false)})
}

/// Post hoc control for the all-candidates probe: as many definitions of the same arities and body
/// costs, drawn at random instead of lifted from history.
pub fn placebo_control(name: &str, exposed: &Value, repeats: usize) -> Vec<Value> {
    let mut rows = Vec::new();
    for draw in 0..3u64 {
        let mut p = population(name, exposed);
        let largest = p.history.programs.iter().map(Node::cost).max().unwrap_or(1);
        let universe = universe_over(&["P", "Q", "R"], &history_entities(), largest);
        p.every = placebo(&p.every, &universe, &p.history.signatures, 0x6704_9300 + draw);
        p.name = format!("{name}~placebo{draw}");
        let definitions = p.every.defs().len();
        for mut row in arms::run_population(&p, &["G0", "S0", "S1"], repeats) {
            row["definitions"] = json!(definitions);
            rows.push(row);
        }
    }
    rows
}

pub fn semantic(p: &Population) -> Vec<Value> {
    let mut rows = Vec::new();
    for task in &p.tasks {
        let pb = problem(task);
        let lits = Literals::new(&pb);
        let atom_at: BTreeMap<String, usize> = lits.atoms.iter().cloned().enumerate().map(|(i, a)| (a, i)).collect();
        let budget = pb.universe.max_size - 1;
        let started = Instant::now();
        let m = meaning(&pb, &lits, budget, 2_000_000);
        let meaning_us = started.elapsed().as_secs_f64() * 1e6;
        // When identified, does the cheapest program also agree on inputs never observed?
        let agrees = m.unique_over_minimal_supports.then(|| {
            let c = covers(&pb, &lits, budget, 2_000_000);
            let i = interval(&pb, &lits, c.minimal[0]);
            let found = search(&pb, &Library::default(), Gate::All, Mode::Goal, p.cap);
            let members: Vec<usize> = i.support.iter().collect();
            found.survivors.iter().all(|s| {
                let n = parse(task, s);
                (0..1usize << members.len()).all(|k| {
                    let mut x = Lits::default();
                    members.iter().enumerate().filter(|(j, _)| k >> j & 1 == 1).for_each(|(_, &l)| x.insert(l));
                    supports(&n, &atom_at, x).0 == i.low.iter().any(|t| t.subset_of(x))
                })
            })
        });
        // A perturbed observation set: the obstruction against exhaustive search for it.
        let bad = perturbed(&pb);
        let started = Instant::now();
        let core = bounded_core(&bad, &lits, budget, 2_000_000);
        let core_us = started.elapsed().as_secs_f64() * 1e6;
        let started = Instant::now();
        let guided = guided::search(&bad, &Library::default(), Options { lazy: false, guided: true, gate: Gate::All, cap: p.cap });
        let guided_us = started.elapsed().as_secs_f64() * 1e6;
        let started = Instant::now();
        let plain = search(&bad, &Library::default(), Gate::All, Mode::Goal, p.cap);
        let plain_us = started.elapsed().as_secs_f64() * 1e6;
        let core_checks = core.map(|(one, zero)| {
            let c = covers_over(&bad, &lits, one, zero, budget, 2_000_000);
            !c.truncated && c.minimal.is_empty() && plain.level.is_none()
        });
        rows.push(json!({
            "population": p.name, "task": task.id, "worlds": task.worlds.len(),
            "unrestricted_obstruction": obstruction(&pb, &lits).is_some(),
            "supports": m.supports, "determined_supports": m.determined, "identified": m.unique_over_minimal_supports,
            "cheapest_agrees_on_unobserved": agrees, "meaning_us": meaning_us,
            "perturbed_unrestricted_obstruction": obstruction(&bad, &lits).is_some(),
            "perturbed_level": plain.level, "perturbed_bounded_obstruction": core.is_some(),
            "core_points": core.map(|(a, b)| a.p.count_ones() + a.q.count_ones() + b.p.count_ones() + b.q.count_ones()),
            "core_rechecks": core_checks, "core_us": core_us, "guided_us": guided_us, "guided_obstructed": guided.obstructed,
            "exhaustive_us": plain_us, "guided_matches": guided.level == plain.level && guided.survivors == plain.survivors,
        }));
    }
    rows
}

/// Obstruction of each task's observations as they stand: unrestricted, within the bound (with the
/// witness rechecked), and against what exhaustive search finds.
pub fn obstructions(p: &Population) -> Vec<Value> {
    p.tasks
        .iter()
        .map(|task| {
            let pb = problem(task);
            let lits = Literals::new(&pb);
            let budget = pb.universe.max_size - 1;
            let started = Instant::now();
            let core = bounded_core(&pb, &lits, budget, 2_000_000);
            let core_us = started.elapsed().as_secs_f64() * 1e6;
            let truncated = covers(&pb, &lits, budget, 2_000_000).truncated;
            let found = search(&pb, &Library::default(), Gate::All, Mode::Goal, p.cap);
            let rechecks = core.map(|(one, zero)| {
                let c = covers_over(&pb, &lits, one, zero, budget, 2_000_000);
                !c.truncated && c.minimal.is_empty() && found.level.is_none()
            });
            json!({"population": p.name, "task": task.id, "unrestricted_obstruction": obstruction(&pb, &lits).is_some(),
                "exhaustive_level": found.level, "bounded_obstruction": core.is_some(), "cover_truncated": truncated,
                "core_points": core.map(|(a, b)| a.p.count_ones() + a.q.count_ones() + b.p.count_ones() + b.q.count_ones()),
                "core_rechecks": rechecks, "core_us": core_us})
        })
        .collect()
}

/// Admits one new world with the given atom statuses and asks K0 for the hidden program's status.
fn observe(task: &mut Task, values: &BTreeMap<String, (bool, bool)>) {
    let harness = TrustedHarness::acquire("forge-queries");
    let w = task.worlds.len();
    let context = format!("w{w}");
    for (i, (atom, &(pos, neg))) in values.iter().enumerate() {
        for (on, positive) in [(pos, true), (neg, false)] {
            if on {
                let receipt = format!("q{i}-{}", u8::from(positive));
                task.env
                    .store
                    .admit(&harness, &task.env.registry, &AdmitRequest {
                        context: &context,
                        receipt: &receipt,
                        positive,
                        atom,
                        generation: task.env.generation,
                        source: "owner:forge-queries",
                    })
                    .expect("admission");
            }
        }
    }
    task.worlds.push(context);
    let source = task.hidden.source();
    let status = status_of(&task.view(), w, &source).expect("hidden program").0;
    task.observed.push(status);
}

fn random_world(task: &Task, rng: &mut Rng) -> BTreeMap<String, (bool, bool)> {
    task.universe
        .atoms(0)
        .iter()
        .map(|a| {
            let k = rng.below(10);
            (a.encode(), (matches!(k, 0..=3 | 8), matches!(k, 4..=7 | 8)))
        })
        .collect()
}

/// An assignment on which two of the surviving programs differ, if two of them do anywhere.
fn distinguishing(task: &Task, survivors: &[String]) -> Option<BTreeMap<String, (bool, bool)>> {
    let nodes: Vec<Node> = survivors.iter().map(|s| parse(task, s)).collect();
    let mut atoms = BTreeSet::new();
    nodes.iter().for_each(|n| crate::forensics::atoms_of(&n.encode()).into_iter().for_each(|a| {
        atoms.insert(a);
    }));
    let atoms: Vec<String> = atoms.into_iter().take(8).collect();
    let atom_at: BTreeMap<String, usize> = atoms.iter().cloned().enumerate().map(|(i, a)| (a, i)).collect();
    for k in 0..1usize << (2 * atoms.len()) {
        let mut x = Lits::default();
        (0..2 * atoms.len()).filter(|&l| k >> l & 1 == 1).for_each(|l| x.insert(l));
        let mut values = nodes.iter().filter(|n| crate::forensics::atoms_of(&n.encode()).iter().all(|a| atom_at.contains_key(a)))
            .map(|n| supports(n, &atom_at, x));
        let first = values.next()?;
        if values.any(|v| v != first) {
            return Some(atoms.iter().enumerate().map(|(i, a)| (a.clone(), (x.contains(2 * i), x.contains(2 * i + 1)))).collect());
        }
    }
    None
}

/// Worlds added until the cheapest consistent programs are one class equivalent to the hidden one:
/// worlds chosen to split the survivors, against worlds drawn at random.
pub fn queries(name: &str, exposed: &Value) -> Vec<Value> {
    let mut rows = Vec::new();
    for active in [true, false] {
        let mut p = population(name, exposed);
        for (t, task) in p.tasks.iter_mut().enumerate().step_by(2) {
            let start = task.worlds.len();
            let mut rng = Rng(0x6704_9000 + t as u64);
            let mut solved_at = None;
            let mut splits = 0;
            let mut initial_classes = 0;
            while task.worlds.len() < 64 {
                let found = {
                    let pb = problem(task);
                    guided::search(&pb, &Library::default(), Options { lazy: false, guided: true, gate: Gate::All, cap: p.cap })
                };
                let v = verdict(task, &found.survivors);
                if task.worlds.len() == start {
                    initial_classes = v.classes;
                }
                if v.correct {
                    solved_at = Some(task.worlds.len() - start);
                    break;
                }
                let chosen = if active && v.classes > 1 { distinguishing(task, &found.survivors) } else { None };
                let world = match chosen {
                    Some(mut w) => {
                        splits += 1;
                        // Atoms the survivors do not mention are drawn as the generator draws them.
                        let mut rest = random_world(task, &mut rng);
                        rest.append(&mut w);
                        rest
                    }
                    None => random_world(task, &mut rng),
                };
                observe(task, &world);
            }
            rows.push(json!({"population": name, "task": task.id, "kind": task.kind, "active": active,
                "start_worlds": start, "initial_classes": initial_classes, "added": solved_at,
                "chosen_worlds": splits}));
        }
    }
    rows
}

pub fn incremental(p: &mut Population) -> Vec<Value> {
    let mut rows = Vec::new();
    for t in [0usize, 24, 40, 56, 72] {
        for bits in [1usize, 4, 16, 64] {
            let mut fresh = population(&p.name, &Value::Null);
            let task = &mut fresh.tasks[t];
            let r = living::trial(task, 5, bits, 15, 0x6704_9100 + t as u64);
            rows.push(json!({"population": p.name, "task": task.id, "bits": r.bits, "programs": r.programs,
                "nodes": r.nodes, "build_us": r.build_us, "repair_us": r.repair_us, "recompute_us": r.recompute_us,
                "nodes_visited": r.visited, "programs_changed": r.roots_changed, "mismatches": r.mismatches,
                "stale_certificate_refused": r.stale_refused, "k0_agrees_on_sample": r.k0_agrees,
                "k0_recompute_us_extrapolated": r.k0_us}));
        }
    }
    rows
}
