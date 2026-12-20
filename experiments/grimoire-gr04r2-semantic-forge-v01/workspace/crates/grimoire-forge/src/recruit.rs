//! Rung III: which acquired knowledge to bring to a task, and when.
//!
//! Recruitment reads a task's observations and what the primitive search has built so far. It reads no
//! hidden program, no reference answer and no family label.

use std::borrow::Cow;
use std::collections::{BTreeMap, HashMap, HashSet};
use std::time::Instant;

use grimoire_abstraction::def::Library;
use grimoire_abstraction::node::Node;
use grimoire_gr04r::engine::{Gate, Problem, Sig};
use grimoire_gr04r::{problem, verdict};
use serde_json::{Map, Value, json};

use crate::aligned::{a_tasks, corpora, reload};
use crate::body;
use crate::controls::Named;
use crate::economics::Corpus;
use crate::guided::{Options, Outcome, PRIMITIVE_FIRST, PROBE, Staged, Work, cost_one, search_to};
use crate::study::THREADS;
use crate::transfer::{self, CAP, GUIDE_ATOMS, Loaded};
use crate::utility::{Evidence, ScoreTask, scoring, usage};

/// Rules whose definitions make up the retained archive of one source.
const ARCHIVE_OF: [&str; 6] = ["preq", "across", "fan4", "joint3", "util", "safe"];
/// The rules among them that need no scoring tasks, only the history.
const PLAIN_OF: [&str; 3] = ["preq", "across", "fan4"];

/// The rung II libraries, with bodies of knowledge built from them: `archive`, every definition any
/// rule acquired from the source; `plain`, those of the rules that need no scoring tasks; and `used`/`used2`, the definitions of `preq` that took part in
/// an answer on at least one or two tasks of an ordinary stream. Returns lines for `reload`.
pub fn bodies(b: &[Vec<Loaded>], path: &str, stream: &[&str], familiar: u64, compositions: u64) -> Vec<Value> {
    let (held, mut notes) = reload(b, path, &ARCHIVE_OF, &[]);
    let b_stream: Vec<Loaded> = stream.iter().flat_map(|f| transfer::load_file(f)).collect();
    let n_b = b_stream.len();
    let tasks = scoring(vec![(0, b_stream), (1, a_tasks(familiar, compositions))], 1);
    let (a, found) = corpora(b);
    let a_corpus = Corpus::new(&a, &[]);

    let ids = |name: &str| -> Vec<String> {
        held.iter().find(|l| l.name == name).map_or_else(Vec::new, |l| l.library.defs().iter().map(|d| d.id.clone()).collect())
    };
    let mut add = |source: &str, corpus: &Corpus, seen: &[ScoreTask], inherit: &[(&str, Vec<String>)]| {
        for (name, rules) in [("archive", &ARCHIVE_OF[..]), ("plain", &PLAIN_OF[..])] {
            let mut union: Vec<String> = rules.iter().flat_map(|r| ids(&format!("{source}.{r}"))).collect();
            union.sort();
            union.dedup();
            notes.push(json!({"selection": format!("{source}.{name}"), "definitions": union.len(), "ids": union}));
        }
        let started = Instant::now();
        let members: Vec<usize> = ids(&format!("{source}.preq")).iter().map(|i| corpus.index_of(i)).collect();
        let evidence = Evidence::new(seen, corpus, THREADS);
        let counts = usage(&evidence, &members);
        let micros = started.elapsed().as_secs_f64() * 1e6;
        let preq = ids(&format!("{source}.preq"));
        for (rule, least) in [("used", 1), ("used2", 2)] {
            let mut kept: Vec<String> =
                preq.iter().zip(&counts).filter(|x| *x.1 >= least).map(|x| x.0.clone()).collect();
            for (other, extra) in inherit {
                if *other == rule {
                    kept.extend(extra.iter().filter(|i| !kept.contains(i)).cloned().collect::<Vec<_>>());
                }
            }
            notes.push(json!({"selection": format!("{source}.{rule}"), "definitions": kept.len(), "ids": kept,
                "stream": seen.len(), "attribution_us": micros}));
            eprintln!("{source}.{rule}: {} of {} definitions", kept.len(), preq.len());
        }
        let kept = |rule: &str| -> Vec<String> {
            let note = notes.iter().rev().find(|n| n["selection"] == format!("{source}.{rule}").as_str());
            note.map_or_else(Vec::new, |n| {
                n["ids"].as_array().expect("ids").iter().map(|i| i.as_str().expect("id").to_string()).collect()
            })
        };
        (kept("used"), kept("used2"))
    };
    let (a_used, a_used2) = add("A", &a_corpus, &tasks[n_b..], &[]);
    let inherit = [("used", a_used), ("used2", a_used2)];
    let a_held: Vec<grimoire_abstraction::def::Def> =
        held.iter().find(|l| l.name == "A.preq").map_or_else(Vec::new, |l| l.library.defs().to_vec());
    for (i, (own, across)) in found.iter().enumerate() {
        add(&format!("B{i}"), &Corpus::new(own, &[]), &tasks[..n_b], &[]);
        add(&format!("AB{i}"), &Corpus::new(across, &a_held), &tasks, &inherit);
    }
    notes
}

/// Whether no application of the definition can be compatible with the target, shown from bounds on
/// each predicate's atom signatures. Sound, and reads nothing but the task's observations.
fn excluded(pb: &Problem, body: &Node, bounds: &HashMap<String, (Sig, Sig)>) -> bool {
    fn range(pb: &Problem, n: &Node, bounds: &HashMap<String, (Sig, Sig)>) -> Option<(Sig, Sig)> {
        match n {
            Node::Rel { pred, .. } => bounds.get(pred.as_str()).copied(),
            Node::Not(q) => range(pb, q, bounds).map(|(lo, hi)| (hi.not(pb.mask), lo.not(pb.mask))),
            Node::And(o) | Node::Or(o) => {
                let conj = matches!(n, Node::And(_));
                let mut parts = o.iter().map(|c| range(pb, c, bounds));
                let mut acc = parts.next()??;
                for part in parts {
                    let part = part?;
                    acc = if conj {
                        (acc.0.and(part.0), acc.1.and(part.1))
                    } else {
                        (acc.0.or(part.0), acc.1.or(part.1))
                    };
                }
                Some(acc)
            }
            _ => None,
        }
    }
    match range(pb, body, bounds) {
        // No signature between the bounds covers the target, and none is covered by it.
        Some((lo, hi)) => !hi.covers(pb.target) && !pb.target.covers(lo),
        None => true,
    }
}

fn bounds(pb: &Problem) -> HashMap<String, (Sig, Sig)> {
    let mut out: HashMap<String, (Sig, Sig)> = HashMap::new();
    for atom in pb.universe.atoms(0) {
        let Node::Rel { pred, .. } = &atom else { continue };
        let s = pb.atoms[&atom.encode()];
        out.entry(pred.clone()).and_modify(|b| *b = (b.0.and(s), b.1.or(s))).or_insert((s, s));
    }
    out
}

/// What recruitment may look at once the primitive levels have failed.
pub fn features(pb: &Problem, constructed: u64) -> Value {
    let t = pb.target;
    let compatible = pb.atoms.values().filter(|s| s.covers(t) || t.covers(**s)).count();
    json!({"constructed": constructed, "atoms": pb.atoms.len(), "max_size": pb.universe.max_size,
        "terms": pb.universe.terms.len(), "preds": pb.universe.preds.len(),
        "target_p": t.p.count_ones(), "target_q": t.q.count_ones(), "worlds": pb.mask.count_ones(),
        "compatible_atoms": compatible})
}

fn median(mut v: Vec<f64>) -> f64 {
    v.sort_by(f64::total_cmp);
    v[v.len() / 2]
}

struct Judge<'a> {
    loaded: &'a Loaded,
    seen: HashMap<Vec<String>, Value>,
}

impl Judge<'_> {
    fn answer(&mut self, survivors: &[String]) -> Value {
        let task = &self.loaded.task;
        self.seen
            .entry(survivors.to_vec())
            .or_insert_with(|| {
                let v = verdict(task, survivors);
                let started = Instant::now();
                let ok = survivors.is_empty() || body::confirm(task, survivors).0;
                let cert_us = started.elapsed().as_secs_f64() * 1e6;
                assert!(ok, "{}: a survivor is not confirmed", task.id);
                json!({"survivors": survivors.len(), "classes": v.classes, "holds_target": v.holds_target,
                    "correct": v.correct, "cert_us": cert_us})
            })
            .clone()
    }
}

/// Whether a task is eligible for recruitment at all.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Eligible {
    Every,
    /// The declared size bound is at least this.
    Size(usize),
    /// The predicted primitive-search time in microseconds exceeds this.
    Work(f64),
}

/// When to bring bodies of knowledge to a task, and after which primitive level.
#[derive(Debug, Clone, PartialEq)]
pub struct Policy {
    pub eligible: Eligible,
    pub trigger: usize,
    /// Drop first the definitions shown unable to participate.
    pub exclude: bool,
}

/// Weights of log primitive-search microseconds on 1, log entries through level 4, log atoms, size
/// bound at least 6 and size bound at least 7: least squares over the rung III scoring tasks.
pub const WORK: [f64; 5] = [-7.709, 3.451, -0.531, 1.58, 2.392];

pub fn predicted_work(constructed: u64, atoms: usize, max_size: usize) -> f64 {
    let terms = [1.0, (constructed as f64).ln(), (atoms as f64).ln(), f64::from(max_size >= 6), f64::from(max_size >= 7)];
    WORK.iter().zip(terms).map(|(w, x)| w * x).sum::<f64>().exp()
}

impl Policy {
    /// `<eligible>/<trigger>[/x]`, where eligible is `all`, `s<size>` or `w<microseconds>`.
    pub fn parse(spec: &str) -> Policy {
        let mut parts = spec.split('/');
        let eligible = parts.next().expect("eligibility");
        let eligible = if eligible == "all" {
            Eligible::Every
        } else if let Some(n) = eligible.strip_prefix('s') {
            Eligible::Size(n.parse().expect("size"))
        } else {
            Eligible::Work(eligible.strip_prefix('w').expect("eligibility").parse().expect("work"))
        };
        let trigger = parts.next().expect("trigger").parse().expect("level");
        Policy { eligible, trigger, exclude: parts.next() == Some("x") }
    }
}

/// What recruitment did on one task.
#[derive(Debug, Clone, Copy, Default)]
pub struct Trace {
    /// Bodies whose step was run.
    pub tried: usize,
    /// Which of them answered, counted from 1; 0 when none did.
    pub hit: usize,
    /// Definitions held by the bodies tried.
    pub active: usize,
    /// Time spent deciding and filtering.
    pub decide_us: f64,
}

/// Primitive search with the policy's bodies tried between its levels. A body that misses costs its
/// own time only: the primitive search is taken up where it stopped.
pub fn run(pb: &Problem, policy: &Policy, bodies: &[&Library], guided: bool) -> (Outcome, Trace) {
    let none = Library::default();
    let mut d = discover(pb, &none, policy, bodies, guided);
    let out = match d.hit.take() {
        Some(mut out) => {
            out.work.add(&d.spent);
            out.work.add(&d.primitive.outcome().work);
            out
        }
        None => d.finish(),
    };
    (out, d.trace)
}

/// Where recruitment stands once a body has answered or all have missed: the primitive search can
/// still be taken up, whatever happened.
pub struct Discovery<'a> {
    pub primitive: Staged<'a>,
    /// The answer of the body that had one. `None` also when the primitive levels already had it.
    pub hit: Option<Outcome>,
    pub trace: Trace,
    spent: Work,
}

impl Discovery<'_> {
    /// The primitive search's own answer, the steps that missed charged to it.
    pub fn finish(&mut self) -> Outcome {
        self.primitive.advance(usize::MAX);
        let mut out = self.primitive.outcome();
        out.work.add(&self.spent);
        out
    }
}

/// `none` is an empty library, held by the caller for the primitive search.
pub fn discover<'a>(
    pb: &'a Problem<'a>,
    none: &'a Library,
    policy: &Policy,
    bodies: &[&Library],
    guided: bool,
) -> Discovery<'a> {
    let max = pb.universe.max_size;
    let mut primitive = Staged::new(pb, none, Options { lazy: false, guided, gate: Gate::All, cap: CAP });
    let mut trace = Trace::default();
    primitive.advance(PRIMITIVE_FIRST);
    let mut spent = Work::default();
    if !primitive.done() {
        let started = Instant::now();
        let eligible = match policy.eligible {
            Eligible::Every => true,
            Eligible::Size(least) => max >= least,
            Eligible::Work(least) => predicted_work(primitive.constructed(), pb.atoms.len(), max) > least,
        };
        trace.decide_us = started.elapsed().as_secs_f64() * 1e6;
        if eligible {
            primitive.advance(policy.trigger);
        }
        if eligible && !primitive.done() {
            for &body in bodies {
                let started = Instant::now();
                let held = if policy.exclude {
                    let spans = bounds(pb);
                    Cow::Owned(body.subset(|d| !excluded(pb, &d.body, &spans)))
                } else {
                    Cow::Borrowed(body)
                };
                trace.decide_us += started.elapsed().as_secs_f64() * 1e6;
                if held.defs().is_empty() {
                    continue;
                }
                trace.tried += 1;
                trace.active += held.defs().len();
                let step = Options { lazy: true, guided: false, gate: Gate::Compatible, cap: CAP };
                let out = search_to(pb, &held, step, PROBE);
                if out.level.is_some() {
                    trace.hit = trace.tried;
                    return Discovery { primitive, hit: Some(out), trace, spent };
                }
                spent.add(&out.work);
            }
        }
    }
    Discovery { primitive, hit: None, trace, spent }
}

/// The arms an arm list names, over `histories` acquisition histories. A line is either a body, run as
/// GR-04R runs a library, or `@<policy> <body>,<body>...`, the bodies in the order they are tried. A
/// source `B` or `AB` stands for each history's `B<i>` or `AB<i>`; `A` is the one first environment.
pub fn arms(list: &str, histories: usize) -> Vec<String> {
    let of = |body: &str, i: usize| {
        let (source, rule) = body.split_once('.').expect("source.rule");
        if source == "A" { body.to_string() } else { format!("{source}{i}.{rule}") }
    };
    let mut out: Vec<String> = Vec::new();
    for line in list.lines().map(str::trim).filter(|l| !l.is_empty() && !l.starts_with('#')) {
        for i in 0..histories {
            let arm = match line.split_once(' ') {
                Some((spec, bodies)) => {
                    let bodies: Vec<String> = bodies.split(',').map(|b| of(b.trim(), i)).collect();
                    format!("{spec}:{}", bodies.join(","))
                }
                None => format!("{}*", of(line, i)),
            };
            if !out.contains(&arm) {
                out.push(arm);
            }
        }
    }
    out
}

/// Times the pieces a recruitment policy is made of, on every task: the primitive search after each
/// level, and each library's bounded step with what it returns.
pub fn measure(set: &str, tasks: &[Loaded], libraries: &[Named], repeats: usize) -> Vec<Value> {
    let none = Library::default();
    // Libraries with the same definitions are measured once.
    let mut first: BTreeMap<Vec<String>, usize> = BTreeMap::new();
    let same: Vec<usize> = libraries
        .iter()
        .enumerate()
        .map(|(i, l)| *first.entry(l.library.defs().iter().map(|d| d.id.clone()).collect()).or_insert(i))
        .collect();
    let mut rows = Vec::new();
    for (t, loaded) in tasks.iter().enumerate() {
        let pb = problem(&loaded.task);
        let guided = pb.atoms.len() <= GUIDE_ATOMS;
        let primitive = Options { lazy: false, guided, gate: Gate::All, cap: CAP };
        let step = Options { lazy: true, guided: false, gate: Gate::Compatible, cap: CAP };
        let mut judge = Judge { loaded, seen: HashMap::new() };
        let max = pb.universe.max_size;

        let mut times: Vec<Vec<f64>> = vec![Vec::new(); 4];
        let mut constructed = [0u64; 3];
        let mut last = None;
        for _ in 0..repeats {
            let started = Instant::now();
            let mut s = Staged::new(&pb, &none, primitive);
            for (at, level) in [PRIMITIVE_FIRST, 5, 6, 7].into_iter().enumerate() {
                s.advance(level.min(max));
                times[at].push(started.elapsed().as_secs_f64() * 1e6);
                if at < 3 {
                    constructed[at] = s.constructed();
                }
            }
            last = Some(s.outcome());
        }
        let full = last.expect("ran");
        let t_us: Vec<f64> = times.into_iter().map(median).collect();
        let mut row = json!({"set": set, "task": loaded.task.id, "stratum": loaded.stratum, "family": loaded.family,
            "level": full.level, "t4": t_us[0], "t5": t_us[1], "t6": t_us[2], "full": t_us[3],
            "n4": constructed[0], "n5": constructed[1], "n6": constructed[2],
            "features": features(&pb, constructed[0]), "answer": judge.answer(&full.survivors),
            "invoked": full.level.is_none_or(|l| l > PRIMITIVE_FIRST) && max > PRIMITIVE_FIRST});
        if row["invoked"] == true {
            let spans = bounds(&pb);
            let (atom_items, atoms, _) = cost_one(&pb, &none);
            drop(atom_items);
            let mut steps: Vec<Value> = Vec::with_capacity(libraries.len());
            for (i, named) in libraries.iter().enumerate() {
                if same[i] != i {
                    let copy = steps[same[i]].clone();
                    steps.push(copy);
                    continue;
                }
                let library = &named.library;
                let mut us = Vec::new();
                let mut out = None;
                for _ in 0..repeats {
                    let started = Instant::now();
                    let o = search_to(&pb, library, step, PROBE);
                    us.push(started.elapsed().as_secs_f64() * 1e6);
                    out = Some(o);
                }
                let out = out.expect("ran");
                // What an exact prediction of the step costs: the calls it would read.
                let started = Instant::now();
                let (items, ..) = cost_one(&pb, library);
                let predict_us = started.elapsed().as_secs_f64() * 1e6;
                let raw: usize =
                    library.defs().iter().map(|d| pb.universe.terms.len().pow(d.params.len() as u32)).sum();
                let out_of_reach: Vec<bool> =
                    library.defs().iter().map(|d| excluded(&pb, &d.body, &spans)).collect();
                let mut per_definition = 0;
                for (d, out_of) in library.defs().iter().zip(&out_of_reach) {
                    let one = library.subset(|x| x.id == d.id);
                    let n = cost_one(&pb, &one).0.len() - atoms;
                    assert!(!(*out_of && n > 0), "{}: an excluded definition has a compatible call", loaded.task.id);
                    per_definition += n;
                }
                let distinct: HashSet<u64> = items.iter().skip(atoms).map(|x| x.hash).collect();
                let mut entry = judge.answer(&out.survivors);
                entry["us"] = median(us).into();
                entry["level"] = json!(out.level);
                entry["predict_us"] = predict_us.into();
                entry["calls"] = distinct.len().into();
                entry["duplicates"] = per_definition.saturating_sub(distinct.len()).into();
                entry["raw"] = raw.into();
                entry["definitions"] = library.defs().len().into();
                entry["excluded"] = out_of_reach.iter().filter(|x| **x).count().into();
                steps.push(entry);
            }
            let mut map = Map::new();
            libraries.iter().zip(steps).for_each(|(l, s)| {
                map.insert(l.name.clone(), s);
            });
            row["steps"] = map.into();
        }
        rows.push(row);
        if t % 64 == 63 {
            eprintln!("{set} {}/{}", t + 1, tasks.len());
        }
    }
    rows
}
