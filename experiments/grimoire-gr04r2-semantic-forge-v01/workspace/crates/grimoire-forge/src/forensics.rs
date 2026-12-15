//! Measurements of the inherited search, taken from outside the frozen kernel.

use std::hint::black_box;
use std::time::Instant;

use grimoire_abstraction::def::Library;
use grimoire_abstraction::search::status_of;
use grimoire_gr04r::engine::{Gate, Mode, adaptive, search};
use grimoire_gr04r::{parse, problem, verdict};
use grimoire_k0::{canon, syntax, validate};
use serde_json::{Value, json};

use crate::populations::Population;
use crate::support::{Literals, covers};

/// Median microseconds of `repeats` runs.
fn timed(repeats: usize, mut f: impl FnMut()) -> f64 {
    let mut t: Vec<f64> = (0..repeats)
        .map(|_| {
            let s = Instant::now();
            f();
            s.elapsed().as_secs_f64() * 1e6
        })
        .collect();
    t.sort_by(f64::total_cmp);
    t[t.len() / 2]
}

/// Splits one task's GR-04R confirmation (parse the survivors, ask K0 once per world) into the
/// public K0 functions it is made of. `evaluation_us` is what remains of `ask` after validation,
/// identities and normalization, and contains the evidence lookups.
pub fn decompose(p: &Population, repeats: usize) -> Vec<Value> {
    let mut rows = Vec::new();
    for task in &p.tasks {
        let survivors = search(&problem(task), &Library::default(), Gate::All, Mode::Goal, p.cap).survivors;
        let snap = task.env.registry.snapshot(task.env.generation).expect("snapshot");
        let view = task.view();
        let sources: Vec<String> = survivors.iter().map(|s| parse(task, s).source()).collect();
        let checked: Vec<_> = sources
            .iter()
            .flat_map(|s| task.worlds.iter().map(move |w| (s, w)))
            .map(|(s, w)| validate::validate_closed(s, snap, w).expect("admitted"))
            .collect();
        let atoms: Vec<Vec<String>> = survivors.iter().map(|s| atoms_of(s)).collect();

        let prepare_us = timed(repeats, || {
            for s in &survivors {
                black_box(parse(task, s).source());
            }
        });
        let parse_us = timed(repeats, || {
            for s in &sources {
                for _ in &task.worlds {
                    black_box(syntax::parse_prop(s).expect("parses"));
                }
            }
        });
        let validate_us = timed(repeats, || {
            for s in &sources {
                for w in &task.worlds {
                    black_box(validate::validate_closed(s, snap, w).expect("admitted"));
                }
            }
        });
        let identity_us = timed(repeats, || {
            for cp in &checked {
                black_box(canon::identities(cp, snap, "gr04", 1));
            }
        });
        let normalize_us = timed(repeats, || {
            for cp in &checked {
                black_box(canon::normalize(cp.prop()));
            }
        });
        let lookup_us = timed(repeats, || {
            for keys in &atoms {
                for w in &task.worlds {
                    let c = task.env.store.context(w).expect("world");
                    for k in keys {
                        black_box(c.status(k, c.evidence_generation()));
                    }
                }
            }
        });
        let mut steps = 0;
        let ask_us = timed(repeats, || {
            steps = 0;
            for s in &sources {
                for w in 0..task.worlds.len() {
                    steps += status_of(&view, w, s).expect("admitted").1;
                }
            }
        });
        rows.push(json!({
            "population": p.name, "task": task.id, "survivors": survivors.len(), "worlds": task.worlds.len(),
            "k0_calls": survivors.len() * task.worlds.len(), "k0_steps": steps,
            "prepare_us": prepare_us, "ask_us": ask_us, "parse_us": parse_us, "validate_us": validate_us,
            "identity_us": identity_us, "normalize_us": normalize_us, "lookup_us": lookup_us,
            "evaluation_us": ask_us - validate_us - identity_us - normalize_us,
        }));
    }
    rows
}

/// Ground atom keys of a canonical program text.
pub fn atoms_of(text: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut rest = text;
    while let Some(at) = rest.find("(rel ") {
        let mut depth = 0;
        let end = rest[at..]
            .char_indices()
            .find(|&(_, c)| {
                depth += match c {
                    '(' => 1,
                    ')' => -1,
                    _ => 0,
                };
                depth == 0
            })
            .map(|(i, _)| at + i + 1)
            .expect("balanced");
        out.push(rest[at..end].to_string());
        rest = &rest[end..];
    }
    out
}

/// How narrow the observations make the literal choice, against the level the search stops at.
pub fn support_stats(p: &Population, limit: u64) -> Vec<Value> {
    let mut rows = Vec::new();
    for task in &p.tasks {
        let pb = problem(task);
        let found = search(&pb, &Library::default(), Gate::All, Mode::Goal, p.cap);
        let lits = Literals::new(&pb);
        let started = Instant::now();
        let c = covers(&pb, &lits, pb.universe.max_size - 1, limit);
        let us = started.elapsed().as_secs_f64() * 1e6;
        rows.push(json!({
            "population": p.name, "task": task.id, "literals": lits.sigs.len(), "level": found.level,
            "least_weight": c.least_weight(), "minimal_covers": c.minimal.len(),
            "least_covers": c.minimal.iter().filter(|m| Some(m.weight()) == c.least_weight()).count(),
            "literals_in_covers": c.union().iter().count(), "nodes": c.nodes, "truncated": c.truncated,
            "cover_us": us,
        }));
    }
    rows
}

/// The one GR-04R task where the library arm's answer was not correct: both contracts, spelled out.
pub fn lost_case(p: &Population, id: &str) -> Value {
    let task = p.tasks.iter().find(|t| t.id == id).expect("task");
    let pb = problem(task);
    let without = search(&pb, &Library::default(), Gate::All, Mode::Goal, p.cap);
    let with = adaptive(&pb, &p.every, Gate::Compatible, p.cap);
    let show = |o: &grimoire_gr04r::Outcome| {
        let v = verdict(task, &o.survivors);
        json!({"level": o.level, "classes": v.classes, "holds_target": v.holds_target,
            "programs": o.survivors.iter().map(|s| json!({"program": s, "expanded_size": parse(task, s).cost()})).collect::<Vec<_>>()})
    };
    json!({"population": p.name, "task": id, "hidden": task.hidden.encode(), "hidden_size": task.hidden.cost(),
        "without_library": show(&without), "with_library": show(&with)})
}
