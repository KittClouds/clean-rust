//! Rung II: the same histories acquired by description length and by effect on search.
//!
//! No library, control or selection reads an evaluation task.

use std::collections::BTreeSet;
use std::time::Instant;

use grimoire_abstraction::def::{Def, Library};
use grimoire_abstraction::node::Node;
use grimoire_gr04r::History;
use serde_json::{Value, json};

use crate::controls::{HISTORY_SEED, Named};
use crate::cross::history_from;
use crate::economics::{Code, Corpus, acquire};
use crate::study::THREADS;
use crate::transfer::{self, Loaded};
use crate::utility::{Aim, Cost, Effect, Evidence, ScoreTask, calibrate, choose, fanout, scoring};

/// The scoring tasks: B's first, then A's.
pub struct Scoring {
    tasks: Vec<ScoreTask>,
    b: usize,
    familiar: u64,
    compositions: u64,
    pub cost: Cost,
    pub notes: Vec<Value>,
}

impl Scoring {
    fn all(&self) -> &[ScoreTask] {
        &self.tasks
    }
    fn b(&self) -> &[ScoreTask] {
        &self.tasks[..self.b]
    }
    fn a(&self) -> &[ScoreTask] {
        &self.tasks[self.b..]
    }
}

/// Times the library-free search on every scoring task and fits the time of the library step on
/// prefixes of one prequential selection and on random candidates of the same sizes.
pub fn prepare(b_files: &[&str], familiar: u64, compositions: u64, history: &[Loaded]) -> Scoring {
    let started = Instant::now();
    let b: Vec<Loaded> = b_files.iter().flat_map(|f| transfer::load_file(f)).collect();
    let n_b = b.len();
    let tasks = scoring(vec![(0, b), (1, a_tasks(familiar, compositions))], 3);
    let timing_us = started.elapsed().as_secs_f64() * 1e6;
    let programs: Vec<Node> = history.iter().map(|t| t.task.hidden.clone()).collect();
    let corpus = Corpus::new(&history_from(&programs), &[]);
    let order = acquire(&corpus, &[], Code::Prequential, false, THREADS).members;
    let mut libraries: Vec<Library> = Vec::new();
    let mut state = 0x6704_D000u64;
    for size in [1usize, 2, 4, 8, 16, 32, 44] {
        libraries.push(corpus.library(&order[..size.min(order.len())]));
        let mut random = BTreeSet::new();
        while random.len() < size {
            state = state.wrapping_mul(6_364_136_223_846_793_005).wrapping_add(1);
            random.insert((state >> 33) as usize % corpus.pool.len());
        }
        libraries.push(corpus.library(&random.into_iter().collect::<Vec<_>>()));
    }
    let (cost, explained, rows) = calibrate(&tasks, &libraries, 8);
    let invoked = tasks.iter().filter(|t| t.invoked).count();
    let notes = vec![json!({"scoring": {"tasks": tasks.len(), "b": n_b, "invoked": invoked,
        "timing_us": timing_us, "calibration_rows": rows, "explained": explained, "base_us": cost.base,
        "per_op_us": cost.per_op, "per_call_us": cost.per_call, "per_pair_us": cost.per_pair,
        "total_us": started.elapsed().as_secs_f64() * 1e6}})];
    eprintln!("{}", notes[0]);
    Scoring { tasks, b: n_b, familiar, compositions, cost, notes }
}

pub(crate) fn a_tasks(familiar: u64, compositions: u64) -> Vec<Loaded> {
    let mut a = transfer::familiar(familiar);
    a.extend(transfer::compositions(compositions, 16));
    a
}

fn aim(rule: &str) -> Option<Aim> {
    let number = |prefix: &str| rule.strip_prefix(prefix).map(|s| s.parse().expect("weight"));
    match rule {
        "util" | "util192" => Some(Aim::Time),
        "safe" => Some(Aim::SafeTime),
        _ => number("joint").map(Aim::Joint).or_else(|| number("fan").map(Aim::Fanout)),
    }
}

struct Got {
    library: Library,
    note: Value,
}

/// One rule on one corpus from `held`, scored on `tasks`; `history` supplies admission counts.
fn one(corpus: &Corpus, held: &[Def], rule: &str, tasks: &[ScoreTask], history: &[Loaded], cost: Cost) -> Got {
    let started = Instant::now();
    let (members, scored) = match aim(rule) {
        None => {
            let (code, look) = match rule {
                "preq" => (Code::Prequential, false),
                "across" => (Code::Fixed, true),
                other => panic!("unknown rule {other}"),
            };
            let got = acquire(corpus, held, code, look, THREADS);
            (got.members, got.scored)
        }
        Some(aim) => {
            // `util192` sees only the first scoring file, to show what more scoring buys.
            let tasks = if rule == "util192" { &tasks[..tasks.len().min(192)] } else { tasks };
            let evidence = Evidence::new(tasks, corpus, THREADS);
            let admitted = if matches!(aim, Aim::Fanout(_)) { fanout(corpus, history, THREADS) } else { Vec::new() };
            let got = choose(corpus, held, aim, &evidence, cost, &admitted, THREADS);
            (got.members, got.scored)
        }
    };
    let micros = started.elapsed().as_secs_f64() * 1e6;
    let library = corpus.library(&members);
    // Every rule's library is described the same two ways, whatever chose it.
    let evidence = Evidence::new(tasks, corpus, THREADS);
    let mut effect = Effect::new(&evidence, cost);
    members.iter().for_each(|&m| effect.add(m));
    let (log_ratio, hits, wrong) = effect.summary(members.is_empty());
    let mut params = [0usize; 9];
    library.defs().iter().for_each(|d| params[d.params.len()] += 1);
    let note = json!({"definitions": members.len(), "new_definitions": members.len() - held.len(),
        "parameters": params, "preq_bits": corpus.score(&members, Code::Prequential).bits,
        "predicted_ratio": log_ratio.exp(), "scoring_hits": hits, "scoring_wrong": wrong,
        "scored": scored, "micros": micros,
        "ids": library.defs().iter().map(|d| d.id.clone()).collect::<Vec<_>>()});
    Got { library, note }
}

/// A's history, and each B history alone and with its code tables drawn from A and B together.
pub(crate) fn corpora(b: &[Vec<Loaded>]) -> (History, Vec<(History, History)>) {
    let a = grimoire_gr04r::history(HISTORY_SEED);
    let found = b
        .iter()
        .map(|h| {
            let programs: Vec<Node> = h.iter().map(|t| t.task.hidden.clone()).collect();
            let own = history_from(&programs);
            let joined: Vec<Node> = a.programs.iter().chain(&own.programs).cloned().collect();
            let across = History {
                programs: own.programs.clone(),
                tables: history_from(&joined).tables,
                signatures: own.signatures.clone(),
                candidates: own.candidates.clone(),
            };
            (own, across)
        })
        .collect();
    (a, found)
}

/// The libraries a selection run recorded, rebuilt from the definition identifiers in its
/// `libraries.jsonl`. Selection reads measured times, so evaluation never selects again.
pub fn reload(b: &[Vec<Loaded>], path: &str, rules: &[&str], sources: &[&str]) -> (Vec<Named>, Vec<Value>) {
    let text = std::fs::read_to_string(path).expect("recorded selection");
    let notes: Vec<Value> = text
        .lines()
        .map(|l| serde_json::from_str::<Value>(l).expect("line"))
        .filter(|v| v["selection"].is_string())
        .collect();
    let (a, found) = corpora(b);
    let a_corpus = Corpus::new(&a, &[]);
    let rebuild = |corpus: &Corpus, held: &[Def], name: &str| -> Library {
        let note = notes.iter().find(|n| n["selection"] == name).unwrap_or_else(|| panic!("{name} not recorded"));
        let ids = note["ids"].as_array().expect("ids");
        let members: Vec<usize> = ids.iter().map(|i| corpus.index_of(i.as_str().expect("id"))).collect();
        debug_assert!(held.iter().all(|d| ids.iter().any(|i| i == d.id.as_str())));
        corpus.library(&members)
    };
    let want = |s: &str| sources.is_empty() || sources.contains(&s);
    let mut out = Vec::new();
    let mut kept = Vec::new();
    for &rule in rules {
        let from_a = rebuild(&a_corpus, &[], &format!("A.{rule}"));
        let held: Vec<Def> = from_a.defs().to_vec();
        let mut keep = |name: String, library: Library| {
            kept.extend(notes.iter().find(|n| n["selection"] == name.as_str()).cloned());
            out.push(Named { name, library });
        };
        if want("A") {
            keep(format!("A.{rule}"), from_a);
        }
        for (i, (own, across)) in found.iter().enumerate() {
            if want(&format!("B{i}")) {
                let name = format!("B{i}.{rule}");
                let library = rebuild(&Corpus::new(own, &[]), &[], &name);
                keep(name, library);
            }
            if want(&format!("AB{i}")) {
                let name = format!("AB{i}.{rule}");
                let library = rebuild(&Corpus::new(across, &held), &held, &name);
                keep(name, library);
            }
        }
    }
    (out, kept)
}

/// For each rule: what it takes from A, from each B history, and from each B history while holding
/// what it took from A. Libraries are named `<source>.<rule>` as in `knowledge`.
pub fn libraries(b: &[Vec<Loaded>], rules: &[&str], scoring: &Scoring, sources: &[&str]) -> (Vec<Named>, Vec<Value>) {
    let (a, found) = corpora(b);
    let a_corpus = Corpus::new(&a, &[]);
    let want = |s: &str| sources.is_empty() || sources.contains(&s);
    let mut notes = scoring.notes.clone();
    let mut out = Vec::new();
    let mut keep = |name: String, got: Got, out: &mut Vec<Named>| {
        let mut note = got.note;
        note["selection"] = name.clone().into();
        eprintln!(
            "{name}: {} definitions, predicted {:.3}, hits {}, wrong {}, {:.1}s",
            note["definitions"],
            note["predicted_ratio"].as_f64().expect("ratio"),
            note["scoring_hits"],
            note["scoring_wrong"],
            note["micros"].as_f64().expect("time") / 1e6
        );
        notes.push(note);
        out.push(Named { name, library: got.library });
    };
    for &rule in rules {
        // A has programs but no history tasks, so its admission counts come from A scoring tasks.
        let counted = a_tasks(scoring.familiar, scoring.compositions);
        let from_a = one(&a_corpus, &[], rule, scoring.a(), &counted, scoring.cost);
        let held: Vec<Def> = from_a.library.defs().to_vec();
        if want("A") {
            keep(format!("A.{rule}"), from_a, &mut out);
        }
        for (i, (own, across)) in found.iter().enumerate() {
            if want(&format!("B{i}")) {
                let corpus = Corpus::new(own, &[]);
                let got = one(&corpus, &[], rule, scoring.b(), &b[i], scoring.cost);
                keep(format!("B{i}.{rule}"), got, &mut out);
            }
            if want(&format!("AB{i}")) {
                let corpus = Corpus::new(across, &held);
                let got = one(&corpus, &held, rule, scoring.all(), &b[i], scoring.cost);
                keep(format!("AB{i}.{rule}"), got, &mut out);
            }
        }
    }
    (out, notes)
}
