#![forbid(unsafe_code)]
//! GR-04 campaign runner.
//!
//! `grimoire-gr04-harness <mode> <output-dir> [worlds] [earlier-run-dir] [--seeds h,t,p]`
//!
//! Without `--seeds` the development seeds are used. The terminal driver
//! (`scripts/run_terminal.py`) always passes seeds; no terminal seed is written in this source.

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::io::Write;
use std::path::Path;
use std::time::Instant;

use grimoire_abstraction::candidates::{Candidates, lifted, minimal, refinements, relevant};
use grimoire_abstraction::code::Tables;
use grimoire_abstraction::def::{Def, Library};
use grimoire_abstraction::equiv::equivalent;
use grimoire_abstraction::node::Node;
use grimoire_abstraction::rewrite::{Cost, Rewriter};
use grimoire_abstraction::search::{Outcome, Policy, Report, recruit, search};
use grimoire_abstraction::select::{
    SearchScorer, Selection, description_length, greedy_description, optimal_description, placebo, search_aware,
};
use grimoire_abstraction::universe::Universe;
use grimoire_gr04_harness::*;
use serde_json::{Value, json};

const DEVELOPMENT_SEEDS: [u64; 3] = [0x6704_0001, 0x6704_0002, 0x6704_0003];
/// History, task and placebo seeds of this process.
static SEEDS: std::sync::OnceLock<[u64; 3]> = std::sync::OnceLock::new();

fn seed(i: usize) -> u64 {
    SEEDS.get().expect("seeds set")[i]
}
fn history_seed() -> u64 {
    seed(0)
}
fn task_seed() -> u64 {
    seed(1)
}
fn placebo_seed() -> u64 {
    seed(2)
}
const PER_CLASS: usize = 32;
/// Worlds per task. Run a001 used 12, which left most tasks unidentified.
static WORLDS: std::sync::OnceLock<usize> = std::sync::OnceLock::new();

fn worlds() -> usize {
    *WORLDS.get().expect("worlds set")
}
const MAX_SIZE: usize = 5;
const K: usize = 4;
const SEARCH_BUDGET: u64 = 3_000_000;
const OPTIMUM_BUDGET: u64 = 400_000;
/// Node budget of the separate exhaustive run that certifies the bounded optimum.
const CERTIFY_BUDGET: u64 = 50_000_000;

struct History {
    env: Env,
    programs: Vec<Node>,
    tables: Tables,
    universe: Universe,
}

fn history_env() -> Env {
    let names = history_entities();
    environment(&names, &names, &[CTX.to_string()])
}

fn history_of(env: Env, raw: Vec<Node>, preds: &[&str]) -> History {
    let programs: Vec<Node> = raw.iter().map(|p| env.canonicalize(p)).collect();
    let tables = Tables::from_programs(&programs, env.registry.snapshot(env.generation).expect("snapshot"), CTX);
    let max = programs.iter().map(Node::cost).max().unwrap_or(1);
    let universe = universe_over(preds, &history_entities(), max);
    History { env, programs, tables, universe }
}

/// Candidate identifiers of the history without each program in turn.
fn leave_one_out(h: &History, extend: impl Fn(Vec<Def>) -> Vec<Def>) -> Vec<BTreeSet<String>> {
    (0..h.programs.len())
        .map(|p| {
            let rest: Vec<Node> = h
                .programs
                .iter()
                .enumerate()
                .filter(|(i, _)| *i != p)
                .map(|x| x.1.clone())
                .collect();
            extend(minimal(&rest, &h.env.signatures).defs).into_iter().map(|d| d.id).collect()
        })
        .collect()
}

fn describe(library: &Library) -> Value {
    Value::Array(
        library
            .defs()
            .iter()
            .map(|d| json!({"id": &d.id[..12], "arity": d.params.len(), "body": d.body.encode()}))
            .collect(),
    )
}

struct Acquired {
    history: History,
    candidates: Candidates,
    relevant: Vec<Def>,
    /// Arm name to library.
    libraries: BTreeMap<&'static str, Library>,
    seconds: BTreeMap<&'static str, f64>,
}

fn entry(h: &History, name: &str, s: &Selection, seconds: f64) -> Value {
    let (lib_bits, body) = description_length(&h.programs, &s.library, &h.tables);
    json!({
        "method": name, "definitions": describe(&s.library), "library_bits": lib_bits,
        "program_bits": body, "total_bits": lib_bits + body, "score": s.score,
        "search_incomplete": s.incomplete, "seconds": seconds,
        "libraries_scored": s.ledger.libraries_scored, "rewrites": s.ledger.rewrites,
        "universe_programs_counted": s.ledger.programs_counted,
    })
}

fn acquire(with_b4: bool, with_lifted: bool) -> (Acquired, Value) {
    let history = history_of(history_env(), history_w1(history_seed(), 6), &["P", "Q", "R"]);
    let sigs = history.env.signatures.clone();
    let mut libraries = BTreeMap::new();
    let mut seconds = BTreeMap::new();
    let mut rows = Vec::new();

    let t = Instant::now();
    let candidates = minimal(&history.programs, &sigs);
    let relevant_defs = relevant(&candidates.defs, &history.programs);
    let discovery = t.elapsed().as_secs_f64();
    eprintln!("candidates {} ({discovery:.1}s)", relevant_defs.len());

    let none = description_length(&history.programs, &Library::default(), &history.tables);
    rows.push(json!({"method": "B0", "total_bits": none.0 + none.1, "library_bits": none.0, "program_bits": none.1}));

    let keep = |name: &'static str, s: Selection, secs: f64, rows: &mut Vec<Value>, libraries: &mut BTreeMap<&'static str, Library>, seconds: &mut BTreeMap<&'static str, f64>| {
        rows.push(entry(&history, name, &s, secs));
        eprintln!("{name}: {} definitions, score {} ({secs:.1}s)", s.library.len(), s.score);
        libraries.insert(name, s.library);
        seconds.insert(name, secs + discovery);
    };
    let exact: Vec<Def> = relevant_defs.iter().filter(|d| d.params.is_empty()).cloned().collect();
    let t = Instant::now();
    let b1 = greedy_description(&history.programs, &exact, K, &history.tables, &sigs);
    keep("B1", b1, t.elapsed().as_secs_f64(), &mut rows, &mut libraries, &mut seconds);
    let t = Instant::now();
    let b2 = greedy_description(&history.programs, &relevant_defs, K, &history.tables, &sigs);
    keep("B2", b2, t.elapsed().as_secs_f64(), &mut rows, &mut libraries, &mut seconds);
    let t = Instant::now();
    let b3 = optimal_description(&history.programs, &relevant_defs, K, &history.tables, &sigs, OPTIMUM_BUDGET);
    keep("B3", b3, t.elapsed().as_secs_f64(), &mut rows, &mut libraries, &mut seconds);

    if with_b4 {
        let t = Instant::now();
        let loo = leave_one_out(&history, |d| d);
        let scorer = SearchScorer::new(&history.programs, &history.universe, loo);
        let mut ledger = Default::default();
        let base = scorer.score(&Library::default(), &mut ledger);
        let b4 = search_aware(&scorer, &relevant_defs, K, &sigs);
        rows.push(json!({"method": "B4-baseline", "score": base}));
        keep("B4", b4, t.elapsed().as_secs_f64(), &mut rows, &mut libraries, &mut seconds);

        if with_lifted {
            let t = Instant::now();
            let broad = relevant(&lifted(&relevant_defs, &sigs), &history.programs);
            let loo = leave_one_out(&history, |d| lifted(&d, &sigs));
            let scorer = SearchScorer::new(&history.programs, &history.universe, loo);
            let l = search_aware(&scorer, &broad, K, &sigs);
            rows.push(json!({"method": "lifted-candidates", "count": broad.len()}));
            keep("B4-lifted", l, t.elapsed().as_secs_f64(), &mut rows, &mut libraries, &mut seconds);
        }

        let p = placebo(&libraries["B4"], &history.universe, &sigs, placebo_seed());
        let (a, b) = description_length(&history.programs, &p, &history.tables);
        rows.push(json!({"method": "P", "definitions": describe(&p), "total_bits": a + b}));
        libraries.insert("P", p);
        seconds.insert("P", 0.0);
    }

    let report = json!({
        "history_programs": history.programs.iter().map(Node::encode).collect::<Vec<_>>(),
        "candidates_all": candidates.defs.len(), "candidates_relevant": relevant_defs.len(),
        "candidate_incomplete": candidates.incomplete,
        "alignments_attempted": candidates.alignments_attempted,
        "discovery_seconds": discovery, "methods": rows,
    });
    (Acquired { history, candidates, relevant: relevant_defs, libraries, seconds }, report)
}

struct Row {
    class: Class,
    kind: &'static str,
    task: String,
    arm: String,
    report: Report,
    correct: bool,
    holds_target: bool,
    wall: f64,
    recruit: f64,
    recruited: usize,
}

fn run_arm(task: &Task, arm: &str, library: &Library, policy: &Policy) -> Row {
    let t = Instant::now();
    let chosen = recruit(&task.view(), library, policy);
    let recruit_seconds = t.elapsed().as_secs_f64();
    let t = Instant::now();
    let report = search(&task.view(), &chosen, SEARCH_BUDGET);
    let wall = t.elapsed().as_secs_f64();
    let holds_target = report
        .classes
        .iter()
        .any(|c| equivalent(c, &task.hidden, &task.env.domains).equal);
    let correct = report.outcome == Outcome::MinimalConsistent && holds_target;
    Row {
        class: task.class,
        kind: task.kind,
        task: task.id.clone(),
        arm: arm.to_string(),
        report,
        correct,
        holds_target,
        wall,
        recruit: recruit_seconds,
        recruited: chosen.len(),
    }
}

/// Rebuilds the libraries of an earlier run from its recorded definition identifiers. Acquisition
/// does not see the tasks, so a change of task workload does not require repeating it.
fn reuse(from: &Path) -> (Acquired, Value) {
    let history = history_of(history_env(), history_w1(history_seed(), 6), &["P", "Q", "R"]);
    let sigs = history.env.signatures.clone();
    let candidates = minimal(&history.programs, &sigs);
    let relevant_defs = relevant(&candidates.defs, &history.programs);
    let broad = relevant(&lifted(&relevant_defs, &sigs), &history.programs);
    let text = fs::read_to_string(from.join("w1-acquisition.json")).expect("earlier acquisition");
    let report: Value = serde_json::from_str(&text).expect("json");
    assert_eq!(report["seeds"]["history"].as_u64(), Some(history_seed()), "different history");
    let mut libraries = BTreeMap::new();
    let mut seconds = BTreeMap::new();
    for name in ["B1", "B2", "B3", "B4", "B4-lifted"] {
        let Some(row) = report["methods"].as_array().expect("methods").iter().find(|m| m["method"] == name)
        else {
            // A terminal run does not acquire the lifted library.
            assert_eq!(name, "B4-lifted", "missing method");
            continue;
        };
        let defs: Vec<Def> = row["definitions"]
            .as_array()
            .expect("definitions")
            .iter()
            .map(|d| {
                let id = d["id"].as_str().expect("id");
                let found = relevant_defs.iter().chain(&broad).find(|c| c.id.starts_with(id));
                found.expect("recorded definition is a candidate").clone()
            })
            .collect();
        libraries.insert(name, Library::from_defs(&defs, &sigs).expect("flat"));
        let discovery = report["discovery_seconds"].as_f64().expect("seconds");
        seconds.insert(name, row["seconds"].as_f64().expect("seconds") + discovery);
    }
    let p = placebo(&libraries["B4"], &history.universe, &sigs, placebo_seed());
    let (a, b) = description_length(&history.programs, &p, &history.tables);
    let note = json!({
        "reused_from": from.display().to_string().replace('\\', "/"),
        "placebo": {"definitions": describe(&p), "total_bits": a + b},
    });
    libraries.insert("P", p);
    seconds.insert("P", 0.0);
    (Acquired { history, candidates, relevant: relevant_defs, libraries, seconds }, note)
}

fn row_json(r: &Row) -> Value {
    json!({
        "task": r.task, "class": r.class.name(), "kind": r.kind, "arm": r.arm,
        "outcome": r.report.outcome.name(), "level": r.report.level, "correct": r.correct,
        "holds_target": r.holds_target, "classes": r.report.classes.len(),
        "classes_sampled": r.report.classes_sampled, "generated": r.report.generated,
        "admitted": r.report.admitted, "evaluated": r.report.evaluated,
        "first_rank": r.report.expected_first_rank, "k0_steps": r.report.k0_steps,
        "expansions": r.report.expansions, "degenerate": r.report.degenerate,
        "recruited": r.recruited, "recruit_seconds": r.recruit, "wall_seconds": r.wall,
    })
}

/// Per arm and class: outcome counts and the paired evaluation ratio against B0 on tasks that the
/// reference identifies and both arms resolve correctly.
fn summarize(rows: &[Row], identified: &BTreeMap<String, bool>) -> Value {
    let base: BTreeMap<&str, &Row> = rows.iter().filter(|r| r.arm == "B0").map(|r| (r.task.as_str(), r)).collect();
    let mut groups: BTreeMap<(String, String), Vec<&Row>> = BTreeMap::new();
    for r in rows {
        for class in [r.class.name().to_string(), "all".to_string(), format!("{}:{}", r.class.name(), r.kind)] {
            groups.entry((r.arm.clone(), class)).or_default().push(r);
        }
    }
    let mut out = Vec::new();
    for ((arm, class), group) in groups {
        let count = |f: &dyn Fn(&Row) -> bool| group.iter().filter(|r| f(r)).count();
        let paired: Vec<f64> = group
            .iter()
            .filter_map(|r| {
                let b = base[r.task.as_str()];
                (identified[&r.task] && r.correct && b.correct)
                    .then(|| r.report.evaluated as f64 / b.report.evaluated as f64)
            })
            .collect();
        let geometric = (!paired.is_empty())
            .then(|| (paired.iter().map(|x| x.ln()).sum::<f64>() / paired.len() as f64).exp());
        let total = |f: &dyn Fn(&Row) -> f64| group.iter().map(|r| f(r)).sum::<f64>();
        out.push(json!({
            "arm": arm, "class": class, "tasks": group.len(),
            "identified": count(&|r| identified[&r.task]),
            "correct": count(&|r| r.correct),
            "wrong": count(&|r| r.report.outcome == Outcome::MinimalConsistent && !r.holds_target),
            "ambiguous_with_target": count(&|r| r.report.outcome == Outcome::MinimalAmbiguous && r.holds_target),
            "ambiguous_without_target": count(&|r| r.report.outcome == Outcome::MinimalAmbiguous && !r.holds_target),
            "incomplete": count(&|r| r.report.outcome == Outcome::Incomplete),
            "exhausted": count(&|r| r.report.outcome == Outcome::Exhausted),
            "lost_correct_resolution": count(&|r| base[r.task.as_str()].correct && !r.correct),
            "gained_correct_resolution": count(&|r| !base[r.task.as_str()].correct && r.correct),
            "paired_tasks": paired.len(), "paired_ratio_geometric": geometric,
            "paired_ratio_min": paired.iter().copied().reduce(f64::min),
            "paired_ratio_max": paired.iter().copied().reduce(f64::max),
            "paired_worse": paired.iter().filter(|x| **x > 1.0).count(),
            "evaluated": total(&|r| r.report.evaluated as f64),
            "generated": total(&|r| r.report.generated as f64),
            "expansions": total(&|r| r.report.expansions as f64),
            "k0_steps": total(&|r| r.report.k0_steps as f64),
            "wall_seconds": total(&|r| r.wall),
            "recruit_seconds": total(&|r| r.recruit),
        }));
    }
    Value::Array(out)
}

/// Definitions applied in the cheapest encoding of the target over all candidates (diagnostic only).
fn oracle_ids(all: &Library, hidden: &Node) -> Vec<String> {
    fn calls(n: &Node, out: &mut Vec<String>) {
        if let Node::Call { def, .. } = n {
            out.push(def.clone());
        }
        n.children().iter().for_each(|c| calls(c, out));
    }
    let mut out = Vec::new();
    calls(&Rewriter::new(all, Cost::Components).rewrite(hidden, 0).encoding, &mut out);
    out
}

fn certificates(tasks: &[Task]) -> (BTreeMap<String, bool>, Vec<Value>) {
    let mut identified = BTreeMap::new();
    let mut out = Vec::new();
    for t in tasks {
        let c = certify(t);
        identified.insert(t.id.clone(), c.identified);
        out.push(json!({
            "task": t.id, "class": t.class.name(), "kind": t.kind, "hidden": t.hidden.encode(),
            "universe": c.universe, "consistent": c.consistent, "identified": c.identified,
            "equivalence_sampled": c.sampled, "smallest": c.smallest,
        }));
    }
    (identified, out)
}

fn write(dir: &Path, name: &str, value: &Value) {
    fs::write(dir.join(name), serde_json::to_string_pretty(value).expect("json") + "\n").expect("write");
}

fn write_rows(dir: &Path, name: &str, rows: &[Row]) {
    let mut f = fs::File::create(dir.join(name)).expect("create");
    for r in rows {
        writeln!(f, "{}", row_json(r)).expect("write");
    }
}

fn transfer(dir: &Path, a: &Acquired) {
    let sigs = &a.history.env.signatures;
    let all = Library::from_defs(&a.relevant, sigs).expect("candidates");
    let tasks = tasks_w4(task_seed(), PER_CLASS, worlds(), MAX_SIZE);
    let t = Instant::now();
    let (identified, certs) = certificates(&tasks);
    let certify_seconds = t.elapsed().as_secs_f64();
    eprintln!("certified {} tasks ({certify_seconds:.0}s)", tasks.len());
    let empty = Library::default();
    let mut rows = Vec::new();
    for (i, task) in tasks.iter().enumerate() {
        rows.push(run_arm(task, "B0", &empty, &Policy::None));
        for (name, lib) in &a.libraries {
            rows.push(run_arm(task, name, lib, &Policy::All));
        }
        rows.push(run_arm(task, "B4-declared", &a.libraries["B4"], &Policy::Declared));
        rows.push(run_arm(task, "O", &all, &Policy::Oracle(oracle_ids(&all, &task.hidden))));
        if i % 16 == 15 {
            eprintln!("tasks {}/{}", i + 1, tasks.len());
        }
    }
    let summary = summarize(&rows, &identified);

    // Lifecycle: compatible units are wall seconds; "never" when nothing is saved.
    let mean = |arm: &str, class: Option<Class>, f: &dyn Fn(&Row) -> f64| {
        let v: Vec<f64> = rows.iter().filter(|r| r.arm == arm && class.is_none_or(|c| r.class == c)).map(f).collect();
        v.iter().sum::<f64>() / v.len() as f64
    };
    let lifecycle: Vec<Value> = a
        .libraries
        .keys()
        .map(|name| {
            let mut entry = json!({"arm": name, "acquisition_seconds": a.seconds[name]});
            for (label, class) in [("beneficial", Some(Class::Beneficial)), ("mixed", None)] {
                let saved = mean("B0", class, &|r| r.wall) - mean(name, class, &|r| r.wall + r.recruit);
                let saved_candidates = mean("B0", class, &|r| r.report.evaluated as f64)
                    - mean(name, class, &|r| r.report.evaluated as f64);
                entry[label] = json!({
                    "mean_seconds_saved_per_task": saved,
                    "mean_candidates_saved_per_task": saved_candidates,
                    "break_even_tasks": if saved > 0.0 { json!((a.seconds[name] / saved).ceil()) } else { json!("never") },
                });
            }
            entry
        })
        .collect();

    write_rows(dir, "w4-rows.jsonl", &rows);
    write(dir, "w4-certificates.json", &Value::Array(certs));
    write(dir, "w4-summary.json", &json!({
        "tasks": tasks.len(), "worlds": worlds(), "max_size": MAX_SIZE, "search_budget": SEARCH_BUDGET,
        "certify_seconds": certify_seconds, "groups": summary, "lifecycle": lifecycle,
    }));
}

/// Forward selection by description length continued past the point of improvement.
fn greedy_order(a: &Acquired, n: usize) -> Vec<Def> {
    let h = &a.history;
    let mut chosen: Vec<Def> = Vec::new();
    while chosen.len() < n.min(a.relevant.len()) {
        let next = a
            .relevant
            .iter()
            .filter(|d| !chosen.iter().any(|c| c.id == d.id))
            .map(|d| {
                let mut v = chosen.clone();
                v.push(d.clone());
                let lib = Library::from_defs(&v, &h.env.signatures).expect("flat");
                let (x, y) = description_length(&h.programs, &lib, &h.tables);
                (x + y, d.id.clone(), d.clone())
            })
            .min_by(|x, y| (x.0, &x.1).cmp(&(y.0, &y.1)));
        let Some(next) = next else { break };
        chosen.push(next.2);
    }
    chosen
}

/// Runs B0 and each named library over the tasks and summarizes.
fn compare(tasks: &[Task], libraries: &[(String, Library)]) -> (Vec<Row>, Value) {
    let (identified, _) = certificates(tasks);
    let empty = Library::default();
    let mut rows = Vec::new();
    for task in tasks {
        rows.push(run_arm(task, "B0", &empty, &Policy::None));
        for (name, lib) in libraries {
            rows.push(run_arm(task, name, lib, &Policy::All));
        }
    }
    let summary = summarize(&rows, &identified);
    (rows, summary)
}

fn lifecycle_curve(dir: &Path, a: &Acquired) {
    let order = greedy_order(a, 16);
    let libraries: Vec<(String, Library)> = [1usize, 2, 4, 8, 16]
        .iter()
        .map(|&n| {
            let defs = &order[..n.min(order.len())];
            (format!("size-{n:02}"), Library::from_defs(defs, &a.history.env.signatures).expect("flat"))
        })
        .collect();
    let tasks: Vec<Task> = tasks_w4(task_seed(), 16, worlds(), MAX_SIZE)
        .into_iter()
        .filter(|t| matches!(t.class, Class::Beneficial | Class::Harmful))
        .collect();
    let (rows, summary) = compare(&tasks, &libraries);
    write_rows(dir, "w6-rows.jsonl", &rows);
    write(dir, "w6-summary.json", &json!({"sizes": [1, 2, 4, 8, 16], "available": order.len(), "groups": summary}));
}

/// W5: many near-identical definitions.
fn near_identical(dir: &Path, a: &Acquired) {
    let p = |i| format!("?{i}");
    let (x, y) = (p(0), p(1));
    let (x, y) = (x.as_str(), y.as_str());
    let mut defs = Vec::new();
    for (second, swapped) in [("Q", true), ("Q", false), ("R", true)] {
        let other = |x, y| if swapped { atom(second, &[y, x]) } else { atom(second, &[x, y]) };
        for body in [
            and(vec![atom("R", &[x, y]), other(x, y)]),
            and(vec![atom("R", &[x, y]), not(other(x, y))]),
            or(vec![atom("R", &[x, y]), other(x, y)]),
            or(vec![atom("R", &[x, y]), not(other(x, y))]),
        ] {
            if let Ok(d) = Def::new(&body, &a.history.env.signatures) {
                if !defs.iter().any(|e: &Def| e.id == d.id) {
                    defs.push(d);
                }
            }
        }
    }
    let variants = Library::from_defs(&defs, &a.history.env.signatures).expect("flat");
    let tasks: Vec<Task> = tasks_w4(task_seed(), 16, worlds(), MAX_SIZE)
        .into_iter()
        .filter(|t| matches!(t.class, Class::Beneficial | Class::Harmful))
        .collect();
    let libraries = vec![("variants".to_string(), variants.clone()), ("B3".to_string(), a.libraries["B3"].clone())];
    let (rows, summary) = compare(&tasks, &libraries);
    let bits = |l: &Library| {
        let (x, y) = description_length(&a.history.programs, l, &a.history.tables);
        x + y
    };
    write_rows(dir, "w5-rows.jsonl", &rows);
    write(dir, "w5-summary.json", &json!({
        "variant_definitions": variants.len(),
        "history_bits": {"none": bits(&Library::default()), "variants": bits(&variants), "B3": bits(&a.libraries["B3"])},
        "groups": summary,
    }));
}

/// W2: a constant that never varies against one that sometimes does.
fn lifting(dir: &Path) {
    let mut out = Vec::new();
    let names = ["a", "b", "c", "d"];
    for differ in [0usize, 1, 2, 4, 6] {
        // `differ` of twelve instances use a second constant other than the usual one.
        let raw: Vec<Node> = (0..12)
            .map(|i| {
                let x = names[i % 4];
                let second = if i < differ { names[(i + 1) % 4] } else { "hub" };
                and(vec![atom("R", &[x, second]), atom("P", &[x]), atom("Q", &[names[i / 4], names[i / 4]])])
            })
            .collect();
        let h = history_of(history_env(), raw, &["P", "Q", "R"]);
        let sigs = &h.env.signatures;
        let def = |b: Node| Def::new(&b, sigs).expect("definition").id;
        let narrow = def(and(vec![atom("R", &["?0", "hub"]), atom("P", &["?0"])]));
        let broad = def(and(vec![atom("R", &["?0", "?1"]), atom("P", &["?0"])]));
        let cands = relevant(&minimal(&h.programs, sigs).defs, &h.programs);
        let lifted_cands = relevant(&lifted(&cands, sigs), &h.programs);
        for (condition, set) in [("minimal", &cands), ("lifted", &lifted_cands)] {
            let best = optimal_description(&h.programs, set, 2, &h.tables, sigs, OPTIMUM_BUDGET);
            out.push(json!({
                "differ_of_12": differ, "condition": condition, "candidates": set.len(),
                "narrow_is_candidate": set.iter().any(|d| d.id == narrow),
                "broad_is_candidate": set.iter().any(|d| d.id == broad),
                "narrow_selected": best.library.get(&narrow).is_some(),
                "broad_selected": best.library.get(&broad).is_some(),
                "bits": best.score, "definitions": describe(&best.library),
            }));
        }
    }
    write(dir, "w2-lifting.json", &Value::Array(out));
}

/// D2 diagnostic: positions that always varied together, then tasks that separate them.
fn sharing(dir: &Path) {
    let names = ["a", "b", "c", "d"];
    let together: Vec<Node> = names.iter().map(|x| and(vec![atom("R", &[x, x]), atom("P", &[x])])).collect();
    let mut separated = together.clone();
    separated.push(and(vec![atom("R", &["a", "b"]), atom("P", &["a"])]));
    separated.push(and(vec![atom("R", &["c", "d"]), atom("P", &["c"])]));
    let learn = |raw: Vec<Node>| {
        let h = history_of(history_env(), raw, &["P", "R"]);
        let c = relevant(&minimal(&h.programs, &h.env.signatures).defs, &h.programs);
        let lib = greedy_description(&h.programs, &c, K, &h.tables, &h.env.signatures).library;
        (h, lib)
    };
    let (h, shared) = learn(together);
    let (_, reacquired) = learn(separated);
    let mut refined: Vec<Def> = shared.defs().to_vec();
    for d in shared.defs() {
        refined.extend(refinements(d, &h.env.signatures));
    }
    let refined = Library::from_defs(&refined, &h.env.signatures).expect("flat");
    let mut tasks = Vec::new();
    let mut rng = Rng(task_seed() ^ 0x5A);
    for i in 0..24 {
        let fresh = fresh_entities(500 + i);
        let xy = rng.distinct(&fresh, 2);
        let independent = i % 2 == 0;
        let second = if independent { &xy[1] } else { &xy[0] };
        tasks.push(build_task(TaskSpec {
            id: format!("sharing-{i:02}"),
            class: Class::Beneficial,
            kind: if independent { "independent-positions" } else { "shared-positions" },
            preds: &["P", "R"],
            entities: fresh.clone(),
            fresh: fresh.clone(),
            hidden: and(vec![atom("R", &[&xy[0], second]), atom("P", &[&xy[0]])]),
            mimics: vec![],
            quantifiers: 0,
            max_size: 5,
            worlds: worlds(),
            seed: task_seed() ^ (i as u64) << 8,
        }));
    }
    let libraries = vec![
        ("shared-minimal".to_string(), shared.clone()),
        ("refined-prior".to_string(), refined.clone()),
        ("reacquired".to_string(), reacquired.clone()),
    ];
    let (rows, summary) = compare(&tasks, &libraries);
    write_rows(dir, "sharing-rows.jsonl", &rows);
    write(dir, "sharing-summary.json", &json!({
        "libraries": {"shared-minimal": describe(&shared), "refined-prior": describe(&refined), "reacquired": describe(&reacquired)},
        "groups": summary,
    }));
}

/// W3: templates with one quantifier and outer-variable arguments.
fn quantified(dir: &Path) {
    let names = ["a", "b", "c", "d"];
    let q = |x: &str, y: &str| exists(and(vec![atom("R", &["#0", x]), atom("Q", &[y, "#0"])]));
    let s = |x: &str, y: &str| exists(and(vec![atom("Q", &["#0", x]), not(atom("R", &["#0", y]))]));
    let mut raw = Vec::new();
    for i in 0..4 {
        raw.push(q(names[i], names[(i + 1) % 4]));
        raw.push(s(names[i], names[(i + 2) % 4]));
    }
    let h = history_of(history_env(), raw, &["Q", "R"]);
    let sigs = &h.env.signatures;
    let t = Instant::now();
    let c = relevant(&minimal(&h.programs, sigs).defs, &h.programs);
    let b3 = optimal_description(&h.programs, &c, K, &h.tables, sigs, OPTIMUM_BUDGET);
    let seconds = t.elapsed().as_secs_f64();
    let mut tasks = Vec::new();
    let mut rng = Rng(task_seed() ^ 0x33);
    for i in 0..24 {
        let fresh = fresh_entities(700 + i);
        let xy = rng.distinct(&fresh, 2);
        let (x, y) = (xy[0].as_str(), xy[1].as_str());
        let (class, kind, hidden) = match i % 3 {
            0 => (Class::Beneficial, "quantified-instance", q(x, y)),
            1 => (Class::Beneficial, "quantified-instance", s(x, y)),
            _ => {
                let body = and(vec![atom("R", &["#0", x]), atom("Q", &[y, "#0"])]);
                let forall = Node::Quant {
                    forall: true,
                    domain: DOMAIN.into(),
                    var_ty: grimoire_k0::types::Type::Entity,
                    body: Box::new(body),
                };
                (Class::Harmful, "other-quantifier", forall)
            }
        };
        tasks.push(build_task(TaskSpec {
            id: format!("quantified-{i:02}"),
            class,
            kind,
            preds: &["Q", "R"],
            entities: fresh.clone(),
            fresh: fresh.clone(),
            hidden,
            mimics: vec![],
            quantifiers: 1,
            max_size: 5,
            worlds: worlds(),
            seed: task_seed() ^ (i as u64) << 16,
        }));
    }
    let libraries = vec![("B3".to_string(), b3.library.clone())];
    let (rows, summary) = compare(&tasks, &libraries);
    write_rows(dir, "w3-rows.jsonl", &rows);
    write(dir, "w3-summary.json", &json!({
        "history": h.programs.iter().map(Node::encode).collect::<Vec<_>>(),
        "candidates": c.len(), "acquisition_seconds": seconds, "search_incomplete": b3.incomplete,
        "library": describe(&b3.library), "groups": summary,
    }));
}

/// The bounded optimum with a node budget large enough to visit every subset of K candidates.
fn optimum(dir: &Path) {
    let h = history_of(history_env(), history_w1(history_seed(), 6), &["P", "Q", "R"]);
    let sigs = &h.env.signatures;
    let c = relevant(&minimal(&h.programs, sigs).defs, &h.programs);
    let t = Instant::now();
    let best = optimal_description(&h.programs, &c, K, &h.tables, sigs, CERTIFY_BUDGET);
    write(dir, "b3-optimum.json", &json!({
        "candidates": c.len(), "k": K, "node_budget": CERTIFY_BUDGET, "history_seed": history_seed(),
        "libraries_scored": best.ledger.libraries_scored, "search_incomplete": best.incomplete,
        "score": best.score, "seconds": t.elapsed().as_secs_f64(), "definitions": describe(&best.library),
    }));
    eprintln!("optimum {} incomplete {}", best.score, best.incomplete);
}

/// Every history program, rewritten under each arm's library and expanded again, must be accepted
/// by the kernel as the same canonical program.
fn reconstruction(dir: &Path, a: &Acquired) {
    let h = &a.history;
    let snap = h.env.registry.snapshot(h.env.generation).expect("snapshot");
    let mut out = Vec::new();
    for (name, library) in &a.libraries {
        let mut ok = 0;
        for model in [Cost::Components, Cost::Bits(&h.tables)] {
            let mut rewriter = Rewriter::new(library, model);
            for program in &h.programs {
                let encoding = rewriter.rewrite(program, 0).encoding;
                let same = library
                    .expand(&encoding)
                    .is_ok_and(|x| Library::verify(&x, program, snap, CTX).is_ok());
                ok += usize::from(same);
            }
        }
        out.push(json!({"arm": name, "definitions": library.len(), "checks": 2 * h.programs.len(), "passed": ok}));
    }
    write(dir, "reconstruction.json", &Value::Array(out));
}

/// Reference certificates of the transfer tasks alone. No library is built and no arm runs, so
/// seed validity can be decided before any arm result exists.
fn certify_only(dir: &Path) {
    let tasks = tasks_w4(task_seed(), PER_CLASS, worlds(), MAX_SIZE);
    let (_, certs) = certificates(&tasks);
    write(dir, "w4-certificates.json", &Value::Array(certs));
}

/// One arm over the transfer tasks in its own process and without the reference certificates, so
/// that the process's peak memory belongs to that arm.
fn single_arm(dir: &Path, from: &Path, arm: &str) {
    let (a, _) = reuse(from);
    let all = Library::from_defs(&a.relevant, &a.history.env.signatures).expect("candidates");
    let empty = Library::default();
    let rows: Vec<Row> = tasks_w4(task_seed(), PER_CLASS, worlds(), MAX_SIZE)
        .iter()
        .map(|task| match arm {
            "B0" => run_arm(task, arm, &empty, &Policy::None),
            "O" => run_arm(task, arm, &all, &Policy::Oracle(oracle_ids(&all, &task.hidden))),
            _ => run_arm(task, arm, &a.libraries[arm], &Policy::All),
        })
        .collect();
    write_rows(dir, &format!("arm-{arm}.jsonl"), &rows);
}

fn main() {
    let mut args: Vec<String> = std::env::args().collect();
    let mut seeds = DEVELOPMENT_SEEDS;
    if let Some(at) = args.iter().position(|a| a == "--seeds") {
        let list: Vec<u64> = args
            .get(at + 1)
            .expect("--seeds history,tasks,placebo")
            .split(',')
            .map(|s| s.parse().expect("decimal seed"))
            .collect();
        seeds = list.try_into().expect("three seeds");
        args.drain(at..at + 2);
    }
    SEEDS.set(seeds).expect("set once");
    let (Some(mode), Some(dir)) = (args.get(1), args.get(2)) else {
        eprintln!("usage: grimoire-gr04-harness <acquire|certify|terminal|transfer|diagnostics|all|optimum|arm:NAME> <output-dir> [worlds] [earlier-run-dir] [--seeds h,t,p]");
        std::process::exit(2);
    };
    const MODES: [&str; 7] = ["acquire", "certify", "terminal", "transfer", "diagnostics", "all", "optimum"];
    assert!(MODES.contains(&mode.as_str()) || mode.starts_with("arm:"), "unknown mode {mode}");
    let dir = Path::new(dir);
    fs::create_dir_all(dir).expect("output directory");
    let started = Instant::now();
    let n: usize = args.get(3).map_or(48, |s| s.parse().expect("worlds"));
    assert!((1..=64).contains(&n), "worlds are recorded in 64-bit masks");
    WORLDS.set(n).expect("set once");
    if mode == "optimum" {
        return optimum(dir);
    }
    if mode == "certify" {
        return certify_only(dir);
    }
    if let Some(arm) = mode.strip_prefix("arm:") {
        return single_arm(dir, Path::new(args.get(4).expect("earlier run")), arm);
    }
    let need_b4 = mode != "diagnostics";
    let (acquired, mut report) = match args.get(4) {
        Some(from) => reuse(Path::new(from)),
        None => acquire(need_b4, mode != "terminal"),
    };
    report["seeds"] = json!({"history": history_seed(), "tasks": task_seed(), "placebo": placebo_seed()});
    report["candidate_total"] = json!(acquired.candidates.defs.len());
    if need_b4 {
        write(dir, "w1-acquisition.json", &report);
    }
    if mode == "terminal" {
        reconstruction(dir, &acquired);
    }
    if mode == "transfer" || mode == "all" || mode == "terminal" {
        transfer(dir, &acquired);
        eprintln!("W4 done ({:.0}s)", started.elapsed().as_secs_f64());
    }
    if mode == "diagnostics" || mode == "all" {
        lifting(dir);
        eprintln!("W2 done");
        sharing(dir);
        eprintln!("sharing done");
        quantified(dir);
        eprintln!("W3 done");
    }
    if mode == "all" {
        near_identical(dir, &acquired);
        eprintln!("W5 done");
        lifecycle_curve(dir, &acquired);
        eprintln!("W6 done");
    }
    eprintln!("finished in {:.0}s", started.elapsed().as_secs_f64());
}
