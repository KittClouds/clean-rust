//! Two findings of the transfer study, isolated on the tasks that produced them: where the semantic
//! interval said "identified" and the reference did not, and where a library returned one wrong
//! program while primitive search returned several.

use grimoire_abstraction::def::Library;
use grimoire_abstraction::node::Node;
use grimoire_abstraction::rewrite::component_cost;
use grimoire_abstraction_ref as reference;
use grimoire_gr04_harness::{DOMAIN, certify, reference_spec};
use grimoire_gr04r::engine::Gate;
use grimoire_gr04r::{Problem, kernel_confirms, parse, problem, verdict};
use serde_json::{Value, json};

use crate::guided::{self, Options};
use crate::interval::{interval, meaning};
use crate::support::{Literals, Lits, covers};
use crate::transfer::{CAP, Loaded};

fn literal(lits: &Literals, l: usize) -> String {
    if l % 2 == 0 { lits.atoms[l / 2].clone() } else { format!("(not {})", lits.atoms[l / 2]) }
}

fn literal_set(lits: &Literals, s: Lits) -> Vec<String> {
    s.iter().map(|l| literal(lits, l)).collect()
}

/// The literals a program uses, negated atoms as their own literals.
fn literals_of(n: &Node, negated: bool, lits: &Literals, out: &mut Lits) {
    match n {
        Node::Rel { .. } => {
            let at = lits.atoms.iter().position(|a| *a == n.encode()).expect("atom");
            out.insert(2 * at + usize::from(negated));
        }
        Node::Not(q) => literals_of(q, !negated, lits, out),
        _ => n.children().iter().for_each(|c| literals_of(c, negated, lits, out)),
    }
}

fn cells(pb: &Problem, lits: &Literals, support: Lits, worlds: usize) -> Value {
    let show = |p: u64, q: u64| -> String {
        (0..worlds)
            .map(|w| match (p >> w & 1, q >> w & 1) {
                (1, 0) => 'T',
                (0, 1) => 'F',
                (1, 1) => 'B',
                _ => 'N',
            })
            .collect()
    };
    let mut rows = vec![json!({"literal": "target", "cells": show(pb.target.p, pb.target.q)})];
    rows.extend(support.iter().map(|l| json!({"literal": literal(lits, l), "cells": show(lits.sigs[l].p, lits.sigs[l].q)})));
    rows.into()
}

/// Every task within reach of the reference where the interval claims identification and the
/// reference does not.
pub fn interval_against_reference(tasks: &[Loaded]) -> Vec<Value> {
    let mut out = Vec::new();
    let (mut certified, mut claimed) = (0, 0);
    for loaded in tasks {
        let task = &loaded.task;
        let pb = problem(task);
        if pb.universe.max_size > 5 || pb.atoms.len() > 42 {
            continue;
        }
        certified += 1;
        let lits = Literals::new(&pb);
        let budget = pb.universe.max_size - 1;
        let claim = meaning(&pb, &lits, budget, 500_000);
        let certificate = certify(task);
        if claim.unique_over_minimal_supports && certificate.identified {
            claimed += 1;
        }
        if !claim.unique_over_minimal_supports || certificate.identified {
            continue;
        }
        claimed += 1;
        let cover = covers(&pb, &lits, budget, 500_000).minimal[0];
        let function = interval(&pb, &lits, cover);
        let members = task.env.domains[DOMAIN].clone();
        let items = reference::enumerate(&reference_spec(&task.universe, &members), &|a| task.ground_status(a));
        let mut want = (0u64, 0u64);
        for (w, s) in task.observed.iter().enumerate() {
            want.0 |= u64::from(s.pos) << w;
            want.1 |= u64::from(s.neg) << w;
        }
        let hidden = task.hidden.encode();
        let consistent: Vec<&reference::Item> = items[0].iter().filter(|i| i.status[0] == want).collect();
        let others: Vec<Value> = consistent
            .iter()
            .filter(|c| !reference::equivalent(&c.text, &hidden, &members).0)
            .map(|c| {
                let node = parse(task, &c.text);
                let mut used = Lits::default();
                literals_of(&node, false, &lits, &mut used);
                json!({"program": c.text, "size": c.size, "kernel_confirms": kernel_confirms(task, &c.text).0,
                    "literals": literal_set(&lits, used), "contains_the_cover": cover.subset_of(used),
                    "literals_beyond_the_cover": literal_set(&lits, used.minus(cover))})
            })
            .collect();
        out.push(json!({"task": task.id, "stratum": loaded.stratum, "family": loaded.family,
            "worlds": task.worlds.len(), "atoms": pb.atoms.len(), "max_size": pb.universe.max_size,
            "hidden": hidden, "cover_budget": budget, "minimal_covers": 1,
            "cover": literal_set(&lits, cover), "interval_open_inputs": function.open,
            "function_is_one_above": function.low.iter().map(|s| literal_set(&lits, *s)).collect::<Vec<_>>(),
            "consistent_programs": consistent.len(), "inequivalent_to_hidden": others.len(),
            "observations": cells(&pb, &lits, cover, task.worlds.len()),
            "witness_observations": others.first().map(|w| {
                let mut used = Lits::default();
                literals_of(&parse(task, w["program"].as_str().expect("text")), false, &lits, &mut used);
                cells(&pb, &lits, used.minus(cover), task.worlds.len())
            }),
            "witnesses": others.into_iter().take(12).collect::<Vec<_>>()}));
    }
    out.push(json!({"summary": true, "reference_certified_tasks": certified, "interval_claimed": claimed}));
    out
}

/// Each task where the library's single answer is wrong and primitive search's answer is not single.
pub fn wrong_selections(tasks: &[Loaded], library: &Library) -> Vec<Value> {
    let none = Library::default();
    let mut out = Vec::new();
    for loaded in tasks {
        let task = &loaded.task;
        let pb = problem(task);
        let options = |lazy, gate| Options { lazy, guided: true, gate, cap: CAP };
        let used = guided::probe(&pb, library, options(true, Gate::Compatible));
        let v = verdict(task, &used.survivors);
        if !(v.classes == 1 && !v.holds_target) {
            continue;
        }
        let plain = guided::search(&pb, &none, options(false, Gate::All));
        let p = verdict(task, &plain.survivors);
        let show = |s: &String| {
            let n = parse(task, s);
            json!({"program": s, "size": n.cost(), "cost_with_library": component_cost(library, &n),
                "kernel_confirms": kernel_confirms(task, s).0,
                "is_hidden_meaning": verdict(task, std::slice::from_ref(s)).correct})
        };
        out.push(json!({"task": task.id, "stratum": loaded.stratum, "family": loaded.family,
            "max_size": pb.universe.max_size, "hidden": task.hidden.encode(), "hidden_size": task.hidden.cost(),
            "hidden_cost_with_library": component_cost(library, &task.hidden),
            "library_level": used.level, "library_survivors": used.survivors.iter().map(show).collect::<Vec<_>>(),
            "primitive_level": plain.level, "primitive_classes": p.classes, "primitive_holds_target": p.holds_target,
            "primitive_survivors": plain.survivors.iter().map(show).collect::<Vec<_>>()}));
    }
    out
}
