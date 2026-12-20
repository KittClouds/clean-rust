//! Transfer study: tasks from a separately written generator and from declared compositions of the
//! history's own templates, run against the history library and its controls.

use std::collections::{BTreeMap, HashMap};
use std::time::Instant;

use grimoire_abstraction::def::Library;
use grimoire_abstraction::node::Node;
use grimoire_abstraction::search::status_of;
use grimoire_gr04_harness::{
    CTX, Class, Rng, Task, TaskSpec, admit_worlds, and, atom, build_task, certify, environment, ground_atoms, hidden_template,
    not, or, tasks_w4, universe_over,
};
use grimoire_gr04r::engine::{Gate, Mode, search};
use grimoire_gr04r::{History, kernel_confirms, problem, stress, verdict};
use serde_json::{Value, json};

use crate::body;
use crate::controls::Named;
use crate::guided::{self, Options};
use crate::interval::meaning;
use crate::recruit;
use crate::support::Literals;

/// The adaptive rules, chosen on exposed data before any task here was generated.
pub const GUIDE_ATOMS: usize = 40;
pub const LIBRARY_SIZE: usize = 7;

pub const CAP: u64 = 5_000_000;

/// The reference crate enumerates the whole universe only up to this bound.
const CERTIFY_SIZE: usize = 5;
const CERTIFY_ATOMS: usize = 42;

pub struct Loaded {
    pub task: Task,
    pub stratum: String,
    pub family: String,
}

fn node(v: &Value) -> Result<Node, String> {
    let list = |v: &Value| v.as_array().ok_or("operand list")?.iter().map(node).collect::<Result<Vec<_>, String>>();
    let o = v.as_object().filter(|o| o.len() == 1).ok_or("expression object")?;
    let (key, v) = o.iter().next().expect("one key");
    Ok(match key.as_str() {
        "atom" => {
            let parts: Vec<&str> =
                v.as_array().ok_or("atom")?.iter().map(|x| x.as_str().ok_or("name")).collect::<Result<_, _>>()?;
            let (pred, args) = parts.split_first().ok_or("atom")?;
            atom(pred, args)
        }
        "not" => not(node(v)?),
        "and" => Node::And(list(v)?),
        "or" => Node::Or(list(v)?),
        other => return Err(format!("unknown operator {other}")),
    })
}

/// Builds one task from a generator record. Any breach of the declared grammar is an error.
fn load(line: &str) -> Result<Loaded, String> {
    let v: Value = serde_json::from_str(line).map_err(|e| e.to_string())?;
    let text = |k: &str| v[k].as_str().map(str::to_string).ok_or(format!("missing {k}"));
    let strings = |k: &str| -> Result<Vec<String>, String> {
        v[k].as_array().ok_or(format!("missing {k}"))?.iter().map(|x| x.as_str().map(str::to_string).ok_or("name".to_string())).collect()
    };
    let number = |k: &str| v[k].as_u64().ok_or(format!("missing {k}"));
    let (id, stratum, family) = (text("id")?, text("stratum")?, v["family"].as_str().unwrap_or("").to_string());
    let (preds, entities) = (strings("predicates")?, strings("entities")?);
    let worlds_n = number("worlds")? as usize;
    let max_size = number("max_size")? as usize;
    if !(1..=64).contains(&worlds_n) || !(5..=7).contains(&max_size) || preds.len() > 3 || entities.len() > 6 {
        return Err("bounds".into());
    }
    let worlds: Vec<String> = (0..worlds_n).map(|w| format!("w{w}")).collect();
    let mut contexts = worlds.clone();
    contexts.push(CTX.to_string());
    let mut env = environment(&entities, &entities, &contexts);
    let preds: Vec<&str> = preds.iter().map(String::as_str).collect();
    let universe = universe_over(&preds, &entities, max_size);
    let atoms = ground_atoms(&universe);
    let supplied = v["evidence"].as_object().ok_or("evidence")?;
    let mut values = BTreeMap::new();
    for (key, cells) in supplied {
        let mut parts = key.split_whitespace();
        let pred = parts.next().ok_or("atom key")?;
        let args: Vec<&str> = parts.collect();
        let cells = cells.as_str().ok_or("cells")?;
        let row = cells
            .chars()
            .map(|c| match c {
                'T' => Ok((true, false)),
                'F' => Ok((false, true)),
                'B' => Ok((true, true)),
                'N' => Ok((false, false)),
                _ => Err("cell".to_string()),
            })
            .collect::<Result<Vec<_>, _>>()?;
        if row.len() != worlds_n {
            return Err("cell count".into());
        }
        values.insert(atom(pred, &args).encode(), row);
    }
    if values.len() != atoms.len() || atoms.iter().any(|a| !values.contains_key(a)) {
        return Err(format!("evidence covers {} of {} atoms", values.len(), atoms.len()));
    }
    admit_worlds(&mut env, &worlds, &atoms, &values);
    let written = node(&v["target"])?;
    let hidden = env.canonicalize(&written);
    if hidden.cost() != written.cost() || hidden.cost() > max_size {
        return Err(format!("target cost {} written {} bound {max_size}", hidden.cost(), written.cost()));
    }
    let mut task = Task {
        id,
        class: Class::Beneficial,
        kind: "transfer",
        env,
        worlds,
        observed: vec![],
        universe,
        hidden,
        fresh: vec![],
    };
    let source = task.hidden.source();
    task.observed = (0..task.worlds.len())
        .map(|w| status_of(&task.view(), w, &source).map(|s| s.0).map_err(|e| format!("{e:?}")))
        .collect::<Result<_, _>>()?;
    Ok(Loaded { task, stratum, family })
}

pub fn load_file(path: &str) -> Vec<Loaded> {
    let text = std::fs::read_to_string(path).expect("task file");
    text.lines()
        .filter(|l| !l.trim().is_empty())
        .enumerate()
        .map(|(n, l)| load(l).unwrap_or_else(|e| panic!("{path} line {}: {e}", n + 1)))
        .collect()
}

/// Compositions of the history's templates that the history does not contain. Written with knowledge
/// of those templates.
pub fn compositions(seed: u64, per_kind: usize) -> Vec<Loaded> {
    let mut rng = Rng(seed);
    let mut out = Vec::new();
    let mut n = 5000;
    for kind in ["guarded-disjunction", "flattened-union", "negated-union", "product-of-unions"] {
        for i in 0..per_kind {
            n += 1;
            let fresh: Vec<String> = ["m", "n"].iter().map(|s| format!("t{n}{s}")).collect();
            let xy = rng.distinct(&fresh, 2);
            let (x, y) = (xy[0].as_str(), xy[1].as_str());
            let t = |f: usize, a: &str, b: &str| hidden_template(f, a, b, "hub");
            let hidden = match kind {
                "guarded-disjunction" => and(vec![t(2, x, y), t([0, 3][i % 2], if i % 4 < 2 { x } else { y }, if i % 4 < 2 { y } else { x })]),
                "flattened-union" => or(vec![t([0, 3][i % 2], x, y), t(2, y, x)]),
                "negated-union" => or(vec![t(1, x, y), [atom("P", &[y]), atom("Q", &[y, y])][i % 2].clone()]),
                _ => and(vec![t(2, x, y), t(2, y, x)]),
            };
            let mut entities = fresh.clone();
            entities.push("hub".into());
            let task = build_task(TaskSpec {
                id: format!("{kind}-{i:02}"),
                class: Class::Beneficial,
                kind: "transfer",
                preds: &["P", "Q", "R"],
                entities,
                fresh,
                hidden,
                mimics: vec![],
                quantifiers: 0,
                max_size: 7,
                worlds: 48,
                seed: seed ^ (n as u64).wrapping_mul(0x9E37_79B9),
            });
            out.push(Loaded { task, stratum: "composition".into(), family: kind.into() });
        }
    }
    out
}

/// Fresh seeds of the generators the library was developed against.
pub fn familiar(seed: u64) -> Vec<Loaded> {
    let sets: [(&str, Vec<Task>); 5] = [
        ("w4", tasks_w4(seed, 8, 48, 5)),
        ("deep6", stress::deep(seed + 1, 6)),
        ("deep7", stress::deep7(seed + 2, 8)),
        ("dual7", stress::dual7(seed + 3, 8)),
        ("wide7", crate::populations::wide7(seed + 4, 4, 4)),
    ];
    sets.into_iter()
        .flat_map(|(family, tasks)| {
            tasks.into_iter().map(move |mut task| {
                task.id = format!("{family}-{}", task.id);
                Loaded { task, stratum: "familiar".into(), family: family.into() }
            })
        })
        .collect()
}

struct Found {
    level: Option<usize>,
    survivors: Vec<String>,
    incomplete: bool,
    constructed: u64,
    sig_ops: u64,
    calls: u64,
    guided: bool,
    trace: recruit::Trace,
}

fn run(task: &Task, arm: &str, libraries: &[Named]) -> Found {
    let pb = problem(task);
    let none = Library::default();
    let adaptive_guide = pb.atoms.len() <= GUIDE_ATOMS;
    let o = |lazy, gate, guided| Options { lazy, guided, gate, cap: CAP };
    let new = |out: guided::Outcome, guided| Found {
        level: out.level,
        survivors: out.survivors,
        incomplete: out.incomplete,
        constructed: out.work.constructed,
        sig_ops: out.work.sig_ops,
        calls: out.work.calls_distinct,
        guided,
        trace: Default::default(),
    };
    let library = |name: &str| &libraries.iter().find(|l| l.name == name).expect("library").library;
    match arm {
        "G0" => {
            let out = search(&pb, &none, Gate::All, Mode::Goal, CAP);
            Found {
                level: out.level,
                survivors: out.survivors,
                incomplete: out.incomplete,
                constructed: out.work.constructed,
                sig_ops: out.work.sig_ops,
                calls: 0,
                guided: false,
                trace: Default::default(),
            }
        }
        "S0" => new(guided::search(&pb, &none, o(false, Gate::All, true)), true),
        // `N0b` is `N0` again under another name: what timing alone can move.
        "N0" | "N0b" => new(guided::search(&pb, &none, o(false, Gate::All, adaptive_guide)), adaptive_guide),
        "A" => {
            let out = if pb.universe.max_size >= LIBRARY_SIZE {
                guided::probe(&pb, library("H109"), o(true, Gate::Compatible, adaptive_guide))
            } else {
                guided::search(&pb, &none, o(false, Gate::All, adaptive_guide))
            };
            new(out, adaptive_guide)
        }
        // `@<policy>:<body>,...`: a recruitment policy and the bodies it names, in order.
        name if name.starts_with('@') => {
            let (spec, names) = name[1..].split_once(':').expect("policy:bodies");
            let bodies: Vec<&Library> = names.split(',').map(library).collect();
            let (out, trace) = recruit::run(&pb, &recruit::Policy::parse(spec), &bodies, adaptive_guide);
            Found { trace, ..new(out, adaptive_guide) }
        }
        // A trailing `*`: the same library under the guide setting `N0` uses.
        name => match name.strip_suffix('*') {
            // A selection that kept nothing does not run the library step at all.
            Some(base) if library(base).defs().is_empty() => {
                new(guided::search(&pb, &none, o(false, Gate::All, adaptive_guide)), adaptive_guide)
            }
            Some(base) => new(guided::probe(&pb, library(base), o(true, Gate::Compatible, adaptive_guide)), adaptive_guide),
            None => new(guided::probe(&pb, library(name), o(true, Gate::Compatible, true)), true),
        },
    }
}

/// What an answer may be called. Every survivor is confirmed consistent with the evidence before
/// this is asked. One surviving class is a preference under the search's cost unless the reference
/// certifies that only one program in its bounded universe fits; the Semantic Interval never does.
pub fn claim(classes: usize, reference: &str) -> &'static str {
    match (classes, reference) {
        (0, _) => "none",
        (1, "identified") => "identified",
        (1, _) => "preferred",
        _ => "ambiguous",
    }
}

/// One row per task and arm. Every survivor is confirmed by K0 and by the certified body.
pub fn run_tasks(set: &str, tasks: &[Loaded], libraries: &[Named], repeats: usize, progress: bool) -> Vec<Value> {
    run_arms(set, tasks, libraries, &["G0", "S0", "N0", "A"], repeats, progress)
}

/// `run_tasks` with a chosen list of arms that need no library of their own name.
pub fn run_arms(
    set: &str,
    tasks: &[Loaded],
    libraries: &[Named],
    base: &[&str],
    repeats: usize,
    progress: bool,
) -> Vec<Value> {
    let mut arms: Vec<String> = base.iter().map(|s| s.to_string()).collect();
    arms.extend(libraries.iter().map(|l| l.name.clone()));
    run_exact(set, tasks, libraries, &arms, repeats, progress)
}

/// `run_arms` with every arm named: nothing is added for the libraries held.
pub fn run_exact(
    set: &str,
    tasks: &[Loaded],
    libraries: &[Named],
    arms: &[String],
    repeats: usize,
    progress: bool,
) -> Vec<Value> {
    let mut rows = Vec::new();
    for (t, loaded) in tasks.iter().enumerate() {
        let task = &loaded.task;
        let mut order = arms.to_vec();
        let mut rng = Rng(t as u64 + 1);
        for i in (1..order.len()).rev() {
            order.swap(i, rng.below(i + 1));
        }
        let pb = problem(task);
        let lits = Literals::new(&pb);
        let m = meaning(&pb, &lits, pb.universe.max_size - 1, 500_000);
        // Independent identification, where enumerating the universe is affordable.
        let reference = if pb.universe.max_size <= CERTIFY_SIZE && pb.atoms.len() <= CERTIFY_ATOMS {
            if certify(task).identified { "identified" } else { "insufficient" }
        } else {
            "uncertified"
        };
        let mut judged: HashMap<Vec<String>, (bool, u64, usize, bool, bool)> = HashMap::new();
        for arm in order {
            let mut search_us = Vec::new();
            let mut cert_us = Vec::new();
            let mut last = None;
            for _ in 0..repeats {
                let started = Instant::now();
                let f = run(task, &arm, libraries);
                search_us.push(started.elapsed().as_secs_f64() * 1e6);
                let started = Instant::now();
                let certified = body::confirm(task, &f.survivors);
                cert_us.push(started.elapsed().as_secs_f64() * 1e6);
                last = Some((f, certified));
                // Very slow searches are timed once.
                if search_us[0] > 2e6 {
                    break;
                }
            }
            let (f, certified) = last.expect("ran");
            let (all, steps, classes, holds_target, correct) = {
                let j = *judged.entry(f.survivors.clone()).or_insert_with(|| {
                    let mut all = true;
                    let mut steps = 0;
                    for s in &f.survivors {
                        let (ok, n) = kernel_confirms(task, s);
                        all &= ok;
                        steps += n;
                    }
                    let v = verdict(task, &f.survivors);
                    (all, steps, v.classes, v.holds_target, v.correct)
                });
                j
            };
            assert_eq!(certified, (all, steps), "{set} {} {arm}: the certified body disagrees with K0", task.id);
            assert!(all, "{set} {} {arm}: K0 rejects a survivor", task.id);
            assert!(
                claim(classes, reference) != "identified" || correct,
                "{set} {} {arm}: an identified answer is not the hidden program",
                task.id
            );
            search_us.sort_by(f64::total_cmp);
            cert_us.sort_by(f64::total_cmp);
            rows.push(json!({
                "set": set, "task": task.id, "stratum": loaded.stratum, "family": loaded.family, "arm": arm,
                "claim": claim(classes, reference),
                "cost_basis": if matches!(arm.as_str(), "G0" | "S0" | "N0" | "N0b") { "primitive" } else { "library" },
                "atoms": pb.atoms.len(), "worlds": task.worlds.len(), "max_size": pb.universe.max_size,
                "target_cost": task.hidden.cost(), "unique_over_minimal_supports": m.unique_over_minimal_supports, "supports": m.supports,
                "interval_truncated": m.truncated, "reference": reference, "level": f.level, "survivors": f.survivors.len(), "classes": classes,
                "holds_target": holds_target, "correct": correct, "incomplete": f.incomplete,
                "constructed": f.constructed, "sig_ops": f.sig_ops, "calls": f.calls, "guided": f.guided,
                "tried": f.trace.tried, "hit_body": f.trace.hit, "active": f.trace.active, "decide_us": f.trace.decide_us,
                "search_us": search_us[search_us.len() / 2], "cert_us": cert_us[cert_us.len() / 2],
                "survivor_key": format!("{:x}", key(&f.survivors)),
            }));
        }
        if progress && t % 16 == 15 {
            eprintln!("{set} {}/{}", t + 1, tasks.len());
        }
    }
    rows
}

fn key(survivors: &[String]) -> u64 {
    use std::hash::{Hash, Hasher};
    let mut h = std::collections::hash_map::DefaultHasher::new();
    survivors.hash(&mut h);
    h.finish()
}

/// Confirmation of the no-library answer by the kernel, world by world, against the certified body.
pub fn confirm_cost(loaded: &Loaded) -> Value {
    let task = &loaded.task;
    let pb = problem(task);
    let found = guided::search(&pb, &Library::default(), Options { lazy: false, guided: false, gate: Gate::All, cap: CAP });
    let time = |f: &dyn Fn()| {
        let mut t: Vec<f64> = (0..5)
            .map(|_| {
                let started = Instant::now();
                f();
                started.elapsed().as_secs_f64() * 1e6
            })
            .collect();
        t.sort_by(f64::total_cmp);
        t[t.len() / 2]
    };
    let k0_us = time(&|| found.survivors.iter().for_each(|s| assert!(kernel_confirms(task, s).0)));
    let cert_us = time(&|| assert!(body::confirm(task, &found.survivors).0));
    json!({"task": task.id, "stratum": loaded.stratum, "survivors": found.survivors.len(), "worlds": task.worlds.len(),
        "k0_us": k0_us, "cert_us": cert_us})
}

pub fn acquisition_cost(h: &History, repeats: usize) -> Value {
    let time = |four: bool| {
        let mut t: Vec<f64> = (0..repeats)
            .map(|_| {
                let started = Instant::now();
                let h = grimoire_gr04r::history(crate::controls::HISTORY_SEED);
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
    json!({"history_programs": h.programs.len(), "candidates": h.candidates.len(),
        "acquisition_us_every": time(false), "acquisition_us_four": time(true)})
}
