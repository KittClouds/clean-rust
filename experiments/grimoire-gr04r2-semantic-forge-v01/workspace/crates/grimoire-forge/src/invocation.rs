//! Rung V closeout: the wide-definition invocation pathology, measured on the recorded library.
//!
//! The library is the one `dv-grow-a003` recorded for the arm `revise-hier`, order [4], episode 4, rebuilt
//! from the five development histories exactly as the probe did. The stream is the scoring set that the
//! probe used, which is development data by the ledger. Nothing here is evaluation evidence.

use std::collections::BTreeMap;

use grimoire_abstraction::def::Library;
use grimoire_gr04r::engine::Gate;
use grimoire_gr04r::problem;
use serde_json::{Value, json};

use crate::cross::history_from;
use crate::grow::Stream;
use grimoire_gr04r::verdict;

use crate::guided::{DefProfile, Invocation, Options, PROBE, probe_with, profile_lazy, search_to_with};
use crate::transfer::{self, CAP, Loaded};

const HISTORIES: [&str; 5] = ["7300001", "7310001", "7310002", "7310003", "7310004"];

/// The recorded library: the definitions named by `dv-grow-a003` in the row under study.
pub fn recorded_library(root: &str) -> Library {
    let text = std::fs::read_to_string(format!("{root}/receipts/dv-grow-a003/episodes.jsonl")).expect("episodes");
    let row = text
        .lines()
        .map(|l| serde_json::from_str::<Value>(l).expect("json"))
        .find(|v| v["arm"] == "revise-hier" && v["order"][0] == 4 && v["episode"] == 4)
        .expect("row");
    let ids: Vec<String> =
        row["library"]["ids"].as_array().expect("ids").iter().map(|i| i.as_str().expect("id").to_string()).collect();
    let mut pool: BTreeMap<String, grimoire_abstraction::def::Def> = BTreeMap::new();
    let mut sigs = Default::default();
    for f in HISTORIES {
        let programs: Vec<_> = transfer::load_file(&format!("{root}/populations/history-b-{f}.jsonl"))
            .iter()
            .map(|t| t.task.hidden.clone())
            .collect();
        let h = history_from(&programs);
        sigs = h.signatures;
        for d in h.candidates {
            pool.insert(d.id.clone(), d);
        }
    }
    let defs: Vec<_> = ids.iter().filter_map(|i| pool.get(i).cloned()).collect();
    assert_eq!(defs.len(), ids.len(), "every recorded definition is rebuilt");
    Library::from_defs(&defs, &sigs).expect("library")
}

/// The stream the probe measured: two scoring sets of B and the scoring compositions.
pub fn stream(root: &str) -> Vec<Loaded> {
    let mut all = transfer::load_file(&format!("{root}/populations/score-b-7320001.jsonl"));
    all.extend(transfer::load_file(&format!("{root}/populations/score-b-7320002.jsonl")));
    all.extend(transfer::compositions(7320006, 16));
    all
}

/// Sums the per-definition profile over every task of the stream, keeping the library's order.
pub fn profile(library: &Library, tasks: &[Loaded]) -> Vec<DefProfile> {
    let mut total: BTreeMap<String, DefProfile> = BTreeMap::new();
    for loaded in tasks {
        let pb = problem(&loaded.task);
        for p in profile_lazy(&pb, library, Gate::Compatible) {
            let e = total.entry(p.id.clone()).or_insert_with(|| DefProfile { id: p.id.clone(), params: p.params, ..Default::default() });
            e.bindings += p.bindings;
            e.sig_ops += p.sig_ops;
            e.passes += p.passes;
            e.invoked += p.invoked;
            e.deferred += p.deferred;
            e.built += p.built;
            e.distinct += p.distinct;
            e.eval_us += p.eval_us;
            e.invoke_us += p.invoke_us;
        }
    }
    library.defs().iter().filter_map(|d| total.remove(&d.id)).collect()
}

pub fn run(root: &str, out: &str) {
    let library = recorded_library(root);
    let tasks = stream(root);
    let profiles = profile(&library, &tasks);
    let mut lines = vec![json!({"stream_tasks": tasks.len(), "definitions": library.len()}).to_string()];
    for p in &profiles {
        lines.push(
            json!({"id": p.id, "params": p.params, "bindings": p.bindings, "sig_ops": p.sig_ops, "passes": p.passes,
                "invoked": p.invoked, "deferred": p.deferred, "built": p.built, "distinct": p.distinct,
                "eval_us": p.eval_us as u64, "invoke_us": p.invoke_us as u64})
            .to_string(),
        );
    }
    std::fs::write(format!("{out}/profile.jsonl"), lines.join("\n") + "\n").expect("write");
    for p in &profiles {
        println!(
            "params {} bindings {:>9} passes {:>8} invoked {:>8} deferred {:>7} distinct {:>7} eval {:>8} us invoke {:>8} us",
            p.params, p.bindings, p.passes, p.invoked, p.deferred, p.distinct, p.eval_us, p.invoke_us
        );
    }
}

/// The stream as three named sets, the ones the probe measured, filtered as `Stream` filters them.
pub fn named_stream(root: &str) -> Stream {
    Stream::new(vec![
        ("b1", transfer::load_file(&format!("{root}/populations/score-b-7320001.jsonl"))),
        ("b2", transfer::load_file(&format!("{root}/populations/score-b-7320002.jsonl"))),
        ("compositions", transfer::compositions(7320006, 16)),
    ])
}

/// One invocation strategy over the stream: the answers the library gives, the work it costs, and the time.
pub fn answers(library: &Library, tasks: &[(String, Loaded)], inv: Invocation, fallback: bool) -> Value {
    let step = Options { lazy: true, guided: false, gate: Gate::Compatible, cap: CAP };
    let mut by: BTreeMap<&str, [usize; 2]> = BTreeMap::new();
    let mut ops = 0u64;
    let started = std::time::Instant::now();
    for (name, loaded) in tasks {
        let pb = problem(&loaded.task);
        let o = if fallback {
            probe_with(&pb, library, step, inv)
        } else {
            search_to_with(&pb, library, step, PROBE, inv)
        };
        ops += o.work.sig_ops;
        let e = by.entry(name.as_str()).or_insert([0, 0]);
        match o.level.map(|_| verdict(&loaded.task, &o.survivors).correct) {
            Some(true) => e[0] += 1,
            Some(false) => e[1] += 1,
            None => {}
        }
    }
    let correct: usize = by.values().map(|e| e[0]).sum();
    let wrong: usize = by.values().map(|e| e[1]).sum();
    json!({"correct": correct, "wrong": wrong, "ops": ops, "seconds": started.elapsed().as_secs_f64(), "by_set": by})
}

/// Each invocation strategy on the recorded library: the reference, the library without the wide
/// definition, budgets, arity-dependent budgets, demand-compatible selection, and two with the primitive fallback.
pub fn variants(root: &str, out: &str) {
    let stream = named_stream(root);
    run_variants(root, out, &stream);
}

/// The same comparison on sets given as `name=path` or `compositions=seed` / `familiar=seed`.
pub fn variants_on(root: &str, out: &str, spec: &str) {
    let sets: Vec<(&str, Vec<Loaded>)> = spec
        .split(',')
        .map(|item| {
            let (name, source) = item.split_once('=').expect("name=source");
            let tasks = match name {
                "compositions" => transfer::compositions(source.parse().expect("seed"), 16),
                "familiar" => transfer::familiar(source.parse().expect("seed")),
                _ => transfer::load_file(&format!("{root}/{source}")),
            };
            (name, tasks)
        })
        .collect();
    let stream = Stream::new(sets);
    run_variants(root, out, &stream);
}

fn run_variants(root: &str, out: &str, stream: &Stream) {
    let library = recorded_library(root);
    let sets = stream.tasks();
    println!("{}", stream.sizes());
    let wide = library.defs().iter().find(|d| d.params.len() == 5).expect("the wide definition").id.clone();
    let without = library.subset(|d| d.id != wide);
    let mut lines = Vec::new();
    let runs: Vec<(&str, &Library, Invocation, bool)> = vec![
        ("full", &library, Invocation::Full, false),
        ("without-wide", &without, Invocation::Full, false),
        ("cap-1000", &library, Invocation::Cap { per_def: 1000 }, false),
        ("cap-100", &library, Invocation::Cap { per_def: 100 }, false),
        ("arity-1000", &library, Invocation::ArityCap { per_def: 1000 }, false),
        ("arity-100", &library, Invocation::ArityCap { per_def: 100 }, false),
        ("demand", &library, Invocation::Demand, false),
        ("full+fallback", &library, Invocation::Full, true),
        ("cap-100+fallback", &library, Invocation::Cap { per_def: 100 }, true),
    ];
    for (name, lib, inv, fallback) in runs {
        let mut v = answers(lib, sets, inv, fallback);
        v["variant"] = json!(name);
        println!("{}", v);
        lines.push(v.to_string());
    }
    std::fs::write(format!("{out}/variants.jsonl"), lines.join("\n") + "\n").expect("write");
}
