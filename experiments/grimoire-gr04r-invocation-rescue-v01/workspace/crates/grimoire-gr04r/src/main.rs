#![forbid(unsafe_code)]
//! GR-04R runner: `grimoire-gr04r <census|arms> <experiments-dir> <populations.json> <out-dir>`, or
//! `grimoire-gr04r stress <out-dir> <repeats> <population> [arm]` for the harder development workloads.

use std::collections::{BTreeMap, HashMap};
use std::fs;
use std::io::{BufWriter, Write};
use std::path::Path;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Instant;

use grimoire_abstraction::candidates::lifted;
use grimoire_abstraction::def::{Def, Library};
use grimoire_abstraction::node::Node;
use grimoire_abstraction::rewrite::{Cost, Rewriter};
use grimoire_abstraction::search::cumulative_counts;
use grimoire_abstraction::select::placebo;
use grimoire_gr04_harness::{Rng, Task, certify, history_entities, tasks_w4, universe_over};
use grimoire_gr04r::engine::{adaptive, minimum_costs, probe, search};
use grimoire_gr04r::*;
use serde_json::{Value, json};

const CAP: u64 = 3_000_000;
const K: usize = 4;
const WORLDS: usize = 48;
const MAX_SIZE: usize = 5;
const PORTFOLIO_NONE: usize = 0;

struct Population {
    name: String,
    history_seed: u64,
    history: History,
    library: Library,
    placebo: Library,
    tasks: Vec<Task>,
    /// The fixed definition subset under test, chosen on the exposed populations.
    fixed: Library,
    /// Larger acquired libraries: greedy selection of eight, and every relevant candidate.
    eight: Library,
    every: Library,
    /// Engine bound on constructed programs; a search that reaches it is reported incomplete.
    cap: u64,
    identified: BTreeMap<String, bool>,
    /// (arm, task) to distinct candidates evaluated, as GR-04 recorded them.
    recorded: HashMap<(String, String), u64>,
}

fn read_lines(path: &Path) -> Vec<Value> {
    fs::read_to_string(path)
        .expect("receipt")
        .lines()
        .map(|l| serde_json::from_str(l).expect("json line"))
        .collect()
}

fn population(root: &Path, p: &Value) -> Population {
    let seed = |k: &str| p[k].as_u64().expect("seed");
    let history = history(seed("history"));
    let library = acquire(&history, K);
    let universe = {
        let max = history.programs.iter().map(Node::cost).max().unwrap_or(1);
        universe_over(&["P", "Q", "R"], &history_entities(), max)
    };
    let placebo = placebo(&library, &universe, &history.signatures, seed("placebo"));
    let certs: Vec<Value> = serde_json::from_str(
        &fs::read_to_string(root.join(p["certificates"].as_str().expect("path"))).expect("certificates"),
    )
    .expect("json");
    let identified = certs
        .iter()
        .map(|c| (c["task"].as_str().unwrap().to_string(), c["identified"].as_bool().unwrap()))
        .collect();
    let recorded = p["rows"].as_str().map_or_else(HashMap::new, |r| {
        read_lines(&root.join(r))
            .into_iter()
            .map(|v| {
                let key = (v["arm"].as_str().unwrap().to_string(), v["task"].as_str().unwrap().to_string());
                (key, v["evaluated"].as_u64().unwrap())
            })
            .collect()
    });
    let tasks = tasks_w4(seed("tasks"), 32, WORLDS, MAX_SIZE);
    // The regenerated workload must be the certified one.
    for (t, c) in tasks.iter().zip(&certs) {
        assert_eq!(c["task"].as_str(), Some(t.id.as_str()), "task order");
        assert_eq!(c["hidden"].as_str(), Some(t.hidden.encode().as_str()), "{} differs from its certificate", t.id);
    }
    let fixed = fixed_subset(&library);
    let (eight, every) = larger(&history);
    Population {
        eight,
        every,
        fixed,
        cap: CAP,
        name: p["name"].as_str().unwrap().to_string(),
        history_seed: seed("history"),
        history,
        library,
        placebo,
        tasks,
        identified,
        recorded,
    }
}

/// The two definitions that formed the best fixed portfolio of census-a003.
fn fixed_subset(library: &Library) -> Library {
    library.subset(|d| d.id.starts_with("8e98d1") || d.id.starts_with("a2b5d7"))
}

fn larger(h: &History) -> (Library, Library) {
    (acquire(h, 8), Library::from_defs(&h.candidates, &h.signatures).expect("candidates"))
}

const STRESS_HISTORY: u64 = 0x6704_0001;
const STRESS_PLACEBO: u64 = 0x6704_5001;
/// History of the held-out confirmation (`held-*` populations), declared with its predictions.
const HELD_HISTORY: u64 = 0x6704_6001;
/// History of the second held-out confirmation (`fresh-*` populations).
const FRESH_HISTORY: u64 = 0x6704_7001;

/// One declared development population; each changes one dimension of the GR-04 workload.
/// Certificates enumerate the whole universe, so they are computed only where that is small.
fn stress_population(name: &str) -> Population {
    // Held-out populations use their own history, and task seeds offset by 0x1000 or 0x2000.
    let (history_seed, held, kind) = if let Some(k) = name.strip_prefix("held-") {
        (HELD_HISTORY, 0x1000, k)
    } else if let Some(k) = name.strip_prefix("fresh-") {
        (FRESH_HISTORY, 0x2000, k)
    } else {
        (STRESS_HISTORY, 0, name)
    };
    let make = |extra: &str, certified: bool, tasks: Vec<Task>| {
        let history = history(history_seed);
        let b2 = acquire(&history, K);
        let universe = {
            let max = history.programs.iter().map(Node::cost).max().unwrap_or(1);
            universe_over(&["P", "Q", "R"], &history_entities(), max)
        };
        let mut defs: Vec<Def> = b2.defs().to_vec();
        match extra {
            "placebo" => defs.extend(placebo(&b2, &universe, &history.signatures, STRESS_PLACEBO).defs().to_vec()),
            "arity3" => {
                let mut wide: Vec<Def> = history.candidates.clone();
                wide.extend(lifted(&history.candidates, &history.signatures));
                wide.retain(|d| d.params.len() >= 3);
                wide.sort_by(|a, b| a.id.cmp(&b.id));
                wide.dedup_by(|a, b| a.id == b.id);
                assert!(!wide.is_empty(), "no arity-3 definition");
                defs.extend(wide.into_iter().take(4));
            }
            _ => {}
        }
        let library = Library::from_defs(&defs, &history.signatures).expect("library");
        let placebo = placebo(&library, &universe, &history.signatures, STRESS_PLACEBO);
        let identified = if certified {
            parallel(&tasks, |t| (t.id.clone(), certify(t).identified)).into_iter().collect()
        } else {
            BTreeMap::new()
        };
        eprintln!("prepared {name}: {} tasks, {} definitions", tasks.len(), library.defs().len());
        let (eight, every) = larger(&history);
        Population {
            eight,
            every,
            name: name.to_string(),
            history_seed,
            fixed: fixed_subset(&library),
            cap: 20_000_000,
            history,
            library,
            placebo,
            tasks,
            identified,
            recorded: HashMap::new(),
        }
    };
    match kind {
        "w4" => make("", true, tasks_w4(0x6704_5100 + held, 32, WORLDS, MAX_SIZE)),
        "sparse8" => make("", true, tasks_w4(0x6704_5101 + held, 32, 8, MAX_SIZE)),
        "sparse16" => make("", true, tasks_w4(0x6704_5102 + held, 32, 16, MAX_SIZE)),
        "domain5" => make("", false, stress::w4_domain(0x6704_5103 + held, 8, 5)),
        "deep6" => make("", false, stress::deep(0x6704_5104 + held, 16)),
        "lib-placebo" => make("placebo", true, tasks_w4(0x6704_0002, 32, WORLDS, MAX_SIZE)),
        "lib-arity3" => make("arity3", true, tasks_w4(0x6704_0002, 32, WORLDS, MAX_SIZE)),
        "deep7" => make("", false, stress::deep7(0x6704_5105 + held, 16)),
        "dual7" => make("", false, stress::dual7(0x6704_5106 + held, 16)),
        _ => panic!("unknown stress population {name}"),
    }
}

/// Bindings of each definition that are admitted, compatible with the target and equal to it.
fn features(pb: &Problem, library: &Library) -> Value {
    Value::Array(
        library
            .defs()
            .iter()
            .map(|d| {
                let one = library.subset(|x| x.id == d.id);
                let count = |gate| search_base(pb, &one, gate);
                json!({"admitted": count(Gate::All), "compatible": count(Gate::Compatible), "direct": count(Gate::Direct)})
            })
            .collect(),
    )
}

/// Distinct level-1 programs a definition adds under a gate.
fn search_base(pb: &Problem, one: &Library, gate: Gate) -> u64 {
    // Level 1 alone would suffice; the full search is cheap at this size.
    let out = search(pb, one, gate, Mode::Eager, 1_000_000);
    out.work.calls_distinct
}

/// Rows, mismatches, identity checks and recorded-row checks for one task.
fn census_task(p: &Population, subsets: &[Library], task: &Task) -> (Vec<Value>, Vec<Value>, u64, u64) {
    let (mut rows, mut mismatches) = (Vec::new(), Vec::new());
    let (mut identity_checked, mut recorded_checked) = (0u64, 0u64);
    let pb = problem(task);
    let base = search(&pb, &subsets[PORTFOLIO_NONE], Gate::All, Mode::Eager, CAP);
    // No portfolio stops later than the empty one, so the baseline is computed once to d0.
    let base_top = base.level.expect("resolved");
    let base_cost = minimum_costs(&pb, &subsets[PORTFOLIO_NONE], base_top);
    let frozen_base = cumulative_counts(&task.universe, &subsets[PORTFOLIO_NONE], base_top);
    let feats = features(&pb, &p.library);
    for (bits, lib) in subsets.iter().enumerate() {
        let o = search(&pb, lib, Gate::All, Mode::Eager, CAP);
        assert!(!o.incomplete, "census must be untruncated");
        let v = verdict(task, &o.survivors);
        let (d0, ds) = (base_top, o.level.expect("resolved"));
        // N_S(k) from the frozen enumerator, independently of this engine.
        let frozen_n = cumulative_counts(&task.universe, lib, ds);
        let cost = minimum_costs(&pb, lib, ds);
        let promoted = cost.iter().filter(|(t, &c)| c <= ds && base_cost.get(*t).is_none_or(|&b| b > ds)).count() as i64;
        let avoided = frozen_base[d0 - 1] as i64 - frozen_base[ds - 1] as i64;
        let change = o.examined() as i64 - base.examined() as i64;
        if change != promoted - avoided || frozen_n[ds - 1] != o.examined() || ds > d0 {
            mismatches.push(json!({"population": p.name, "task": task.id, "portfolio": bits,
                "change": change, "promoted": promoted, "avoided": avoided,
                "frozen": frozen_n[ds - 1], "examined": o.examined()}));
        }
        identity_checked += 1;
        let recorded_arm = match bits {
            0 => Some("B0"),
            b if b == subsets.len() - 1 => Some("B2"),
            _ => None,
        };
        if let Some(&want) = recorded_arm.and_then(|a| p.recorded.get(&(a.to_string(), task.id.clone()))) {
            recorded_checked += 1;
            if want != o.examined() {
                mismatches.push(json!({"population": p.name, "task": task.id, "portfolio": bits,
                    "recorded": want, "examined": o.examined()}));
            }
        }
        rows.push(json!({
            "population": p.name, "task": task.id, "class": task.class.name(), "kind": task.kind,
            "identified": p.identified[&task.id], "portfolio": bits, "level": ds,
            "classes": v.classes, "holds_target": v.holds_target, "correct": v.correct,
            "survivors": o.survivors.len(), "evaluated": o.examined(), "level_counts": o.level_counts,
            "promoted": promoted, "avoided": avoided, "bindings": o.work.bindings_attempted,
            "degenerate": o.work.bindings_degenerate, "rejected": o.work.bindings_rejected,
            "calls_distinct": o.work.calls_distinct, "constructed": o.work.constructed,
            "features": if bits == 0 { feats.clone() } else { Value::Null },
        }));
    }
    (rows, mismatches, identity_checked, recorded_checked)
}

/// Runs `f` over every task on all cores, keeping task order. Used only where nothing is timed.
fn parallel<T: Send>(tasks: &[Task], f: impl Fn(&Task) -> T + Sync) -> Vec<T> {
    let next = AtomicUsize::new(0);
    let threads = std::thread::available_parallelism().map_or(1, |n| n.get());
    let mut done: Vec<(usize, T)> = std::thread::scope(|scope| {
        let workers: Vec<_> = (0..threads)
            .map(|_| {
                scope.spawn(|| {
                    let mut mine = Vec::new();
                    loop {
                        let i = next.fetch_add(1, Ordering::Relaxed);
                        let Some(task) = tasks.get(i) else { break };
                        mine.push((i, f(task)));
                    }
                    mine
                })
            })
            .collect();
        workers.into_iter().flat_map(|w| w.join().expect("worker")).collect()
    });
    done.sort_by_key(|d| d.0);
    done.into_iter().map(|d| d.1).collect()
}

fn census(pops: &[Population], out: &Path) {
    let mut f = BufWriter::new(fs::File::create(out.join("census.jsonl")).expect("create"));
    let mut mismatches = Vec::new();
    let (mut identity_checked, mut recorded_checked) = (0u64, 0u64);
    for p in pops {
        let subsets = portfolios(&p.library);
        for (rows, bad, identity, recorded) in parallel(&p.tasks, |task| census_task(p, &subsets, task)) {
            for row in rows {
                writeln!(f, "{row}").expect("write");
            }
            mismatches.extend(bad);
            identity_checked += identity;
            recorded_checked += recorded;
        }
        f.flush().expect("flush");
        eprintln!("census {} done", p.name);
    }
    let summary = json!({"identity_checked": identity_checked, "recorded_rows_checked": recorded_checked,
        "mismatches": mismatches.len(), "first_mismatches": mismatches.iter().take(10).collect::<Vec<_>>()});
    fs::write(out.join("census-check.json"), format!("{summary:#}\n")).expect("write");
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum Schedule {
    Direct,
    /// `engine::adaptive`
    Adaptive,
    /// `engine::probe`
    Probe,
}

struct Arm {
    name: String,
    library: Library,
    gate: Gate,
    mode: Mode,
    /// Primitive search first; the library only if that finds nothing.
    schedule: Schedule,
}

/// Definitions applied in the cheapest rewriting of the hidden program (privileged diagnostic).
fn oracle(h: &History, hidden: &Node) -> Library {
    fn calls(n: &Node, out: &mut Vec<String>) {
        if let Node::Call { def, .. } = n {
            out.push(def.clone());
        }
        n.children().iter().for_each(|c| calls(c, out));
    }
    let all = Library::from_defs(&h.candidates, &h.signatures).expect("candidates");
    let mut ids = Vec::new();
    calls(&Rewriter::new(&all, Cost::Components).rewrite(hidden, 0).encoding, &mut ids);
    all.subset(|d: &Def| ids.contains(&d.id))
}

fn arms(p: &Population) -> Vec<Arm> {
    let empty = Library::default();
    let fixed = p.fixed.clone();
    let mut out = Vec::new();
    let mut add = |name: &str, library: &Library, gate, mode| {
        out.push(Arm { name: name.to_string(), library: library.clone(), gate, mode, schedule: Schedule::Direct });
    };
    add("E0", &empty, Gate::All, Mode::Eager);
    add("E1", &p.library, Gate::All, Mode::Eager);
    for (tag, mode) in [("D", Mode::Demand), ("F", Mode::Factored), ("G", Mode::Goal)] {
        add(&format!("{tag}0"), &empty, Gate::All, mode);
        add(&format!("{tag}1"), &p.library, Gate::All, mode);
    }
    // Lazy invocation has nothing to defer without a library, so G0 is its no-library comparator.
    add("L1", &p.library, Gate::All, Mode::Lazy);
    add("L8-compatible", &p.eight, Gate::Compatible, Mode::Lazy);
    add("Lall-compatible", &p.every, Gate::Compatible, Mode::Lazy);
    for (tag, mode) in [("E", Mode::Eager), ("L", Mode::Lazy)] {
        add(&format!("{tag}1-compatible"), &p.library, Gate::Compatible, mode);
        add(&format!("{tag}1-direct"), &p.library, Gate::Direct, mode);
        add(&format!("{tag}1-definition"), &p.library, Gate::Definition, mode);
        add(&format!("{tag}-placebo"), &p.placebo, Gate::All, mode);
        add(&format!("{tag}-placebo-compatible"), &p.placebo, Gate::Compatible, mode);
        add(&format!("{tag}-fixed"), &fixed, Gate::All, mode);
    }
    for (name, library, schedule) in [
        ("A-B2", &p.library, Schedule::Adaptive),
        ("A-every", &p.every, Schedule::Adaptive),
        ("A-probe-B2", &p.library, Schedule::Probe),
        ("A-probe-every", &p.every, Schedule::Probe),
    ] {
        out.push(Arm { name: name.into(), library: library.clone(), gate: Gate::Compatible, mode: Mode::Lazy, schedule });
    }
    out
}

fn run_arms(pops: &[Population], out: &Path, repeats: usize, only: Option<&str>) {
    let mut f = BufWriter::new(fs::File::create(out.join("arms.jsonl")).expect("create"));
    let mut index = 0u64;
    for p in pops {
        for task in &p.tasks {
            let mut all = arms(p);
            let privileged = oracle(&p.history, &task.hidden);
            for (name, mode) in [("E-oracle", Mode::Eager), ("L-oracle", Mode::Lazy)] {
                all.push(Arm {
                    name: name.into(),
                    library: privileged.clone(),
                    gate: Gate::All,
                    mode,
                    schedule: Schedule::Direct,
                });
            }
            if let Some(names) = only {
                let names: Vec<&str> = names.split(',').collect();
                all.retain(|a| names.contains(&a.name.as_str()));
                assert_eq!(all.len(), names.len(), "unknown arm in {names:?}");
            }
            // Untimed references for the two exact contracts; G equals eager search (tests/parity.rs).
            let exact = |library: &Library| search(&problem(task), library, Gate::All, Mode::Goal, p.cap).survivors;
            let (without, with) = (exact(&Library::default()), exact(&p.library));
            // The arm order is shuffled per task so that no arm keeps the same predecessor.
            index += 1;
            let mut order = Rng(index);
            for i in (1..all.len()).rev() {
                all.swap(i, order.below(i + 1));
            }
            for arm in &all {
                // Signature preparation is charged to every arm.
                let mut times = Vec::new();
                let mut result = None;
                for _ in 0..repeats {
                    let t = Instant::now();
                    let pb = problem(task);
                    let prepare_us = t.elapsed().as_secs_f64() * 1e6;
                    let t = Instant::now();
                    let o = match arm.schedule {
                        Schedule::Direct => search(&pb, &arm.library, arm.gate, arm.mode, p.cap),
                        Schedule::Adaptive => adaptive(&pb, &arm.library, arm.gate, p.cap),
                        Schedule::Probe => probe(&pb, &arm.library, arm.gate, p.cap),
                    };
                    let search_us = t.elapsed().as_secs_f64() * 1e6;
                    let t = Instant::now();
                    let mut steps = 0;
                    for s in &o.survivors {
                        let (ok, n) = kernel_confirms(task, s);
                        assert!(ok, "{} {}: K0 rejects a survivor", p.name, task.id);
                        steps += n;
                    }
                    times.push((prepare_us, search_us, t.elapsed().as_secs_f64() * 1e6, o.work.base_us));
                    result = Some((o, steps));
                }
                times.sort_by(|a, b| (a.0 + a.1).total_cmp(&(b.0 + b.1)));
                let (prepare_us, search_us, verify_us, base_us) = times[times.len() / 2];
                let (o, steps) = result.expect("ran");
                let v = verdict(task, &o.survivors);
                let row = json!({
                    "population": p.name, "task": task.id, "class": task.class.name(), "kind": task.kind,
                    "identified": p.identified.get(&task.id), "arm": arm.name, "level": o.level,
                    "incomplete": o.incomplete, "classes": v.classes, "holds_target": v.holds_target,
                    "correct": v.correct, "survivors": o.survivors.len(),
                    "same_as_E0": o.survivors == without, "same_as_E1": o.survivors == with,
                    "examined": o.examined(), "constructed": o.work.constructed, "sig_ops": o.work.sig_ops,
                    "materialized": o.work.materialized, "bindings": o.work.bindings_attempted,
                    "calls_distinct": o.work.calls_distinct, "gated_out": o.work.calls_gated_out,
                    "deferred": o.work.calls_deferred,
                    "k0_verify_calls": o.survivors.len() * task.worlds.len(), "k0_verify_steps": steps,
                    "prepare_us": prepare_us, "search_us": search_us, "base_us": base_us, "verify_us": verify_us,
                });
                writeln!(f, "{row}").expect("write");
            }
        }
        f.flush().expect("flush");
        eprintln!("arms {} done", p.name);
    }
}

fn write_libraries(pops: &[Population], out: &Path) {
    let libs: Vec<Value> = pops
        .iter()
        .map(|p| {
            let show = |l: &Library| {
                l.defs().iter().map(|d| json!({"id": &d.id[..12], "arity": d.params.len(), "body": d.body.encode()})).collect::<Vec<_>>()
            };
            // Acquisition cost of the library: history preparation and greedy selection, median of five.
            let timed = |k: Option<usize>| {
                let mut times: Vec<f64> = (0..5)
                    .map(|_| {
                        let started = Instant::now();
                        let h = history(p.history_seed);
                        match k {
                            Some(k) => drop(acquire(&h, k)),
                            None => drop(Library::from_defs(&h.candidates, &h.signatures)),
                        }
                        started.elapsed().as_secs_f64() * 1e6
                    })
                    .collect();
                times.sort_by(f64::total_cmp);
                times[2]
            };
            json!({"population": p.name, "B2": show(&p.library), "placebo": show(&p.placebo),
                "acquisition_us": timed(Some(K)), "acquisition_us_eight": timed(Some(8)),
                "acquisition_us_every": timed(None), "definitions_eight": p.eight.defs().len(),
                "definitions_every": p.every.defs().len()})
        })
        .collect();
    fs::write(out.join("libraries.json"), format!("{:#}\n", Value::Array(libs))).expect("write");
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let usage = "grimoire-gr04r <census|arms> <experiments-dir> <populations.json> <out-dir> [unused] [repeats] [arm]";
    if args.first().is_some_and(|a| a == "stress") {
        let out = Path::new(args.get(1).expect("out dir"));
        fs::create_dir_all(out).expect("out");
        let repeats = args.get(2).map_or(1, |s| s.parse().expect("repeats"));
        let pops = vec![stress_population(args.get(3).expect("population"))];
        write_libraries(&pops, out);
        run_arms(&pops, out, repeats, args.get(4).map(String::as_str));
        return;
    }
    assert!(args.len() >= 4, "{usage}");
    let root = Path::new(&args[1]);
    let config: Vec<Value> = serde_json::from_str(&fs::read_to_string(&args[2]).expect("populations")).expect("json");
    let out = Path::new(&args[3]);
    fs::create_dir_all(out).expect("out");
    let pops: Vec<Population> = config.iter().map(|p| population(root, p)).collect();
    write_libraries(&pops, out);
    match args[0].as_str() {
        "census" => census(&pops, out),
        "arms" => {
            let repeats: usize = args.get(5).map_or(1, |s| s.parse().expect("repeats"));
            run_arms(&pops, out, repeats, args.get(6).map(String::as_str));
        }
        _ => panic!("{usage}"),
    }
}
