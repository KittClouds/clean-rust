//! Factorial comparison: search mechanism (inherited or guided), acquired definitions (no or yes)
//! and confirmation (K0 once per world, or the certified body). Every arm's search and both
//! confirmations are timed for every task; the arm order is shuffled per task.

use std::time::Instant;

use grimoire_abstraction::def::Library;
use grimoire_gr04_harness::{Rng, Task};
use grimoire_gr04r::engine::{Gate, Mode, probe, search};
use grimoire_gr04r::{kernel_confirms, problem, verdict};
use serde_json::{Value, json};

use crate::body;
use crate::family;
use crate::guided::{self, Options};
use crate::populations::Population;
use crate::support::Literals;

pub const ARMS: [&str; 9] = ["G0", "G1", "L1", "S0", "S1", "SL1", "SLall", "F0", "F1"];

struct Found {
    level: Option<usize>,
    survivors: Vec<String>,
    incomplete: bool,
    obstructed: bool,
    constructed: u64,
    sig_ops: u64,
    unviable: u64,
    cover_us: f64,
    minimal_covers: u64,
}

fn run(p: &Population, task: &Task, arm: &str) -> Found {
    let pb = problem(task);
    let none = Library::default();
    let inherited = |o: grimoire_gr04r::Outcome| Found {
        level: o.level,
        survivors: o.survivors,
        incomplete: o.incomplete,
        obstructed: false,
        constructed: o.work.constructed,
        sig_ops: o.work.sig_ops,
        unviable: 0,
        cover_us: 0.0,
        minimal_covers: 0,
    };
    let new = |o: guided::Outcome| Found {
        level: o.level,
        survivors: o.survivors,
        incomplete: o.incomplete,
        obstructed: o.obstructed,
        constructed: o.work.constructed,
        sig_ops: o.work.sig_ops,
        unviable: o.work.unviable,
        cover_us: o.work.cover_us,
        minimal_covers: o.work.minimal_covers,
    };
    let o = |lazy, gate| Options { lazy, guided: true, gate, cap: p.cap };
    match arm {
        // Inherited: goal-directed primitive search, the bounded probe, and lazy four-definition search.
        "G0" => inherited(search(&pb, &none, Gate::All, Mode::Goal, p.cap)),
        "G1" => inherited(probe(&pb, &p.every, Gate::Compatible, p.cap)),
        "L1" => inherited(search(&pb, &p.library, Gate::All, Mode::Lazy, p.cap)),
        "S0" => new(guided::search(&pb, &none, o(false, Gate::All))),
        "S1" => new(guided::probe(&pb, &p.every, o(true, Gate::Compatible))),
        "SL1" => new(guided::search(&pb, &p.library, o(true, Gate::All))),
        "SLall" => new(guided::search(&pb, &p.every, o(true, Gate::Compatible))),
        // The flat levels as literal families, then as S0 (or S1's bounded library attempt).
        "F0" | "F1" => {
            let lits = Literals::new(&pb);
            if let Some((level, survivors)) = family::flat_search(&pb, &lits) {
                return Found {
                    level: Some(level),
                    survivors,
                    incomplete: false,
                    obstructed: false,
                    constructed: 0,
                    sig_ops: 0,
                    unviable: 0,
                    cover_us: 0.0,
                    minimal_covers: 0,
                };
            }
            if arm == "F1" && pb.universe.max_size > guided::PRIMITIVE_FIRST {
                let tried = guided::search_to(&pb, &p.every, o(true, Gate::Compatible), guided::PROBE);
                if tried.level.is_some() {
                    return new(tried);
                }
            }
            new(guided::search(&pb, &none, o(false, Gate::All)))
        }
        other => panic!("unknown arm {other}"),
    }
}

fn median(mut v: Vec<f64>) -> f64 {
    v.sort_by(f64::total_cmp);
    v[v.len() / 2]
}

/// One row per task and arm. `shadow` asks K0 again, outside every timing, to compare each
/// certificate's statuses and step counts.
pub fn run_population(p: &Population, arms: &[&str], repeats: usize) -> Vec<Value> {
    let mut rows = Vec::new();
    for (t, task) in p.tasks.iter().enumerate() {
        let mut order: Vec<&str> = arms.to_vec();
        let mut rng = Rng(t as u64 + 1);
        for i in (1..order.len()).rev() {
            order.swap(i, rng.below(i + 1));
        }
        let reference = run(p, task, "G0");
        for arm in order {
            let (mut search_us, mut k0_us, mut cert_us) = (Vec::new(), Vec::new(), Vec::new());
            let mut last = None;
            for _ in 0..repeats {
                let started = Instant::now();
                let f = run(p, task, arm);
                search_us.push(started.elapsed().as_secs_f64() * 1e6);
                let started = Instant::now();
                let mut steps = 0;
                let mut all = true;
                for s in &f.survivors {
                    let (ok, n) = kernel_confirms(task, s);
                    all &= ok;
                    steps += n;
                }
                k0_us.push(started.elapsed().as_secs_f64() * 1e6);
                let started = Instant::now();
                let certified = body::confirm(task, &f.survivors);
                cert_us.push(started.elapsed().as_secs_f64() * 1e6);
                assert_eq!(certified, (all, steps), "{} {}: the certified body disagrees with K0", p.name, task.id);
                assert!(all, "{} {}: K0 rejects a survivor", p.name, task.id);
                last = Some((f, steps));
            }
            let (f, steps) = last.expect("ran");
            // Shadow: each certificate against K0, world by world.
            let mut shared = body::Body::new(task);
            let shadowed = f.survivors.iter().all(|s| shared.certify(s).is_ok_and(|c| body::shadow(task, &c)));
            assert!(shadowed, "{} {}: shadow evaluation differs", p.name, task.id);
            let v = verdict(task, &f.survivors);
            rows.push(json!({
                "population": p.name, "task": task.id, "kind": task.kind, "class": task.class.name(), "arm": arm,
                "level": f.level, "survivors": f.survivors.len(), "classes": v.classes,
                "holds_target": v.holds_target, "correct": v.correct, "same_as_G0": f.survivors == reference.survivors,
                "incomplete": f.incomplete, "obstructed": f.obstructed, "constructed": f.constructed,
                "sig_ops": f.sig_ops, "unviable": f.unviable, "minimal_covers": f.minimal_covers,
                "k0_steps": steps, "k0_calls": f.survivors.len() * task.worlds.len(),
                "search_us": median(search_us), "k0_us": median(k0_us), "cert_us": median(cert_us),
                "cover_us": f.cover_us,
            }));
        }
    }
    rows
}
