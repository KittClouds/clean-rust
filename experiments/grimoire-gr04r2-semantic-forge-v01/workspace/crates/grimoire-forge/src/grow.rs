//! Rung V: learning over episodes. How much new experience a learner needs with and without what it
//! already holds, what survives further learning, and what happens when the experience is the
//! learner's own answers.
//!
//! Screening measures here are counts of work and of answers on exposed tasks, not times.

use std::collections::BTreeMap;
use std::time::Instant;

use grimoire_abstraction::code::Tables;
use grimoire_abstraction::def::{Def, Library};
use grimoire_abstraction::node::{Node, T};
use grimoire_gr04_harness::{CTX, environment};
use grimoire_gr04r::engine::Gate;
use grimoire_gr04r::{History, parse, problem, verdict};
use serde_json::{Value, json};

use crate::accept;
use crate::cross::{history_from, spread};
use crate::develop::{pass, pool_of, with_pool};
use crate::economics::{Code, Corpus, acquire};
use crate::guided::{Options, PRIMITIVE_FIRST, PROBE, search_to};
use crate::hierarchy::{Covering, extract, fold};
use crate::recruit::{self, Policy};
use crate::study::THREADS;
use crate::transfer::{CAP, GUIDE_ATOMS, Loaded};

/// The exposed tasks the primitive levels do not answer: the only ones a library step can change.
pub struct Stream {
    tasks: Vec<(String, Loaded)>,
}

impl Stream {
    pub fn new(sets: Vec<(&str, Vec<Loaded>)>) -> Stream {
        let none = Library::default();
        let mut tasks = Vec::new();
        for (name, set) in sets {
            for loaded in set {
                let pb = problem(&loaded.task);
                let o = Options { lazy: false, guided: false, gate: Gate::All, cap: CAP };
                if pb.universe.max_size > PRIMITIVE_FIRST
                    && search_to(&pb, &none, o, PRIMITIVE_FIRST).level.is_none()
                {
                    tasks.push((name.to_string(), loaded));
                }
            }
        }
        Stream { tasks }
    }

    /// The tasks the primitive levels do not answer, with their set names.
    pub fn tasks(&self) -> &[(String, Loaded)] {
        &self.tasks
    }

    pub fn sizes(&self) -> Value {
        let mut out: BTreeMap<&str, usize> = BTreeMap::new();
        self.tasks.iter().for_each(|(s, _)| *out.entry(s).or_insert(0) += 1);
        json!(out)
    }

    /// Per task: whether the library's bounded step answers, and then whether it is correct.
    pub fn answers(&self, library: &Library) -> (Vec<Option<bool>>, u64) {
        let step = Options { lazy: true, guided: false, gate: Gate::Compatible, cap: CAP };
        let mut ops = 0;
        let out = self
            .tasks
            .iter()
            .map(|(_, loaded)| {
                let pb = problem(&loaded.task);
                let o = search_to(&pb, library, step, PROBE);
                ops += o.work.sig_ops;
                o.level.map(|_| verdict(&loaded.task, &o.survivors).correct)
            })
            .collect();
        (out, ops)
    }

    pub fn utility(&self, library: &Library) -> Value {
        let (answers, ops) = self.answers(library);
        let mut by: BTreeMap<&str, [usize; 2]> = BTreeMap::new();
        for ((set, _), a) in self.tasks.iter().zip(&answers) {
            let e = by.entry(set).or_insert([0, 0]);
            e[0] += usize::from(*a == Some(true));
            e[1] += usize::from(*a == Some(false));
        }
        json!({"correct": answers.iter().filter(|a| **a == Some(true)).count(),
            "wrong": answers.iter().filter(|a| **a == Some(false)).count(), "ops": ops, "by_set": by})
    }
}

/// Code tables covering both the new programs and whatever the held definitions were learned from.
pub fn joined(own: &History, elsewhere: &[Node]) -> History {
    let all: Vec<Node> = elsewhere.iter().chain(&own.programs).cloned().collect();
    let mut names = std::collections::BTreeSet::from(["hub".to_string()]);
    for p in &all {
        p.visit_terms(0, &mut |_, t| {
            if let T::Ref(e) = t {
                names.insert(e.clone());
            }
        });
    }
    let names: Vec<String> = names.into_iter().collect();
    let env = environment(&names, &names, &[CTX.to_string()]);
    let tables = Tables::from_programs(&all, env.registry.snapshot(env.generation).expect("snapshot"), CTX);
    History {
        programs: own.programs.clone(),
        tables,
        signatures: own.signatures.clone(),
        candidates: own.candidates.clone(),
    }
}

/// Learned from `h` alone, or with `held` kept. Returns the library and its selection time.
pub fn learn(arm: &str, h: &History, held: &Library) -> (Library, f64) {
    let started = Instant::now();
    let keep = held.defs();
    let library = match arm {
        "scratch-flat" => acquire(&Corpus::new(h, &[]), &[], Code::Prequential, false, THREADS).library,
        "scratch-nest" => acquire(&Corpus::nested(h, &[]), &[], Code::Prequential, false, THREADS).library,
        "kept-flat" => acquire(&Corpus::new(h, keep), keep, Code::Prequential, false, THREADS).library,
        "kept-hier" => pass(h, held, keep).0.library,
        "revise-flat" => {
            let pool: Vec<Def> = h.candidates.to_vec();
            let corpus = Corpus::new(&with_pool(h, pool), keep);
            acquire(&corpus, &[], Code::Prequential, false, THREADS).library
        }
        "revise-hier" => {
            let x = extract(&fold(&h.programs, held, &h.tables, Covering::Bits), held, &h.signatures);
            let corpus = Corpus::nested(&with_pool(h, pool_of(&x, held)), &[]);
            acquire(&corpus, &[], Code::Prequential, false, THREADS).library
        }
        other => panic!("unknown arm {other}"),
    };
    (library, started.elapsed().as_secs_f64() * 1e6)
}

/// What two learners hold between them, with nothing learned jointly: the comparison that separates
/// learning more from merely owning both vocabularies.
pub fn union(a: &Library, b: &Library, sigs: &BTreeMap<String, String>) -> Library {
    let mut defs: Vec<Def> = a.defs().iter().chain(b.defs()).cloned().collect();
    defs.sort_by(|x, y| x.id.cmp(&y.id));
    defs.dedup_by(|x, y| x.id == y.id);
    Library::from_defs(&defs, sigs).expect("flat")
}

fn shape(library: &Library) -> Value {
    let mut params = [0usize; 9];
    library.defs().iter().for_each(|d| params[d.params.len()] += 1);
    json!({"params": params, "ids": library.defs().iter().map(|d| d.id.clone()).collect::<Vec<_>>()})
}

fn hidden(h: &[Loaded]) -> Vec<Node> {
    h.iter().map(|t| t.task.hidden.clone()).collect()
}

/// A history, with the time candidate generation took. The hierarchical arms do not use the flat
/// candidates, so their callers must not charge it to them.
fn timed_history(programs: &[Node]) -> (History, f64) {
    let started = Instant::now();
    let h = history_from(programs);
    (h, started.elapsed().as_secs_f64() * 1e6)
}

/// For each history and each number of its programs: what each learner holds afterwards. The prior
/// held by the `prior` arms comes from the next history, and by the `a` arms from environment A.
pub fn curves(b: &[Vec<Loaded>], stream: &Stream, sizes: &[usize]) -> Vec<Value> {
    let (a, _) = timed_history(&grimoire_gr04r::history(crate::controls::HISTORY_SEED).programs);
    let a_held = learn("scratch-flat", &a, &Library::default()).0;
    let priors: Vec<Library> = b
        .iter()
        .map(|h| learn("scratch-flat", &history_from(&hidden(h)), &Library::default()).0)
        .collect();
    let mut rows = Vec::new();
    for (i, h) in b.iter().enumerate() {
        let next = (i + 1) % b.len();
        let row = |n: usize, arm: &str, library: &Library, find: f64, select: f64| {
            let u = stream.utility(library);
            eprintln!("curve {i} n={n} {arm}: {} defs, {} correct, {} wrong", library.len(), u["correct"], u["wrong"]);
            json!({"curve": i, "n": n, "arm": arm, "definitions": library.len(), "candidates_us": find,
                "select_us": select, "utility": u, "library": shape(library)})
        };
        rows.push(row(0, "prior", &priors[next], 0.0, 0.0));
        rows.push(row(0, "a", &a_held, 0.0, 0.0));
        for &n in sizes {
            let (own, find) = timed_history(&spread(&hidden(h), n));
            let none = Library::default();
            let mut alone = Library::default();
            for arm in ["scratch-flat", "scratch-nest"] {
                let (l, us) = learn(arm, &own, &none);
                rows.push(row(n, arm, &l, find, us));
                if arm == "scratch-flat" {
                    alone = l;
                }
            }
            let elsewhere = history_from(&hidden(&b[next])).programs;
            for (source, held, programs) in [("prior", &priors[next], &elsewhere), ("a", &a_held, &a.programs)] {
                let j = joined(&own, programs);
                let both = union(held, &alone, &own.signatures);
                rows.push(row(n, &format!("{source}:union"), &both, 0.0, 0.0));
                for arm in ["kept-flat", "kept-hier"] {
                    let (l, us) = learn(arm, &j, held);
                    let find = if arm == "kept-flat" { find } else { 0.0 };
                    rows.push(row(n, &format!("{source}:{arm}"), &l, find, us));
                }
            }
        }
    }
    rows
}

/// The histories in turn, one episode each. Every learner starts from the flat library of the first.
pub fn episodes(b: &[Vec<Loaded>], stream: &Stream) -> Vec<Value> {
    let histories: Vec<History> = b.iter().map(|h| history_from(&hidden(h))).collect();
    let mut rows = Vec::new();
    for order in [[0usize, 1, 2, 3, 4], [4, 3, 2, 1, 0]] {
        let all: Vec<Node> = histories.iter().flat_map(|h| h.programs.clone()).collect();
        for arm in ["union", "kept-flat", "kept-hier", "revise-flat", "revise-hier"] {
            let (mut library, us) = learn("scratch-flat", &histories[order[0]], &Library::default());
            let mut before = stream.answers(&library).0;
            rows.push(json!({"episode": 0, "order": order, "arm": arm, "definitions": library.len(),
                "select_us": us, "utility": stream.utility(&library)}));
            for (t, &i) in order.iter().enumerate().skip(1) {
                let (next, us) = if arm == "union" {
                    let (alone, us) = learn("scratch-flat", &histories[i], &Library::default());
                    (union(&library, &alone, &histories[i].signatures), us)
                } else {
                    learn(arm, &joined(&histories[i], &all), &library)
                };
                let now = stream.answers(&next).0;
                let lost = before.iter().zip(&now).filter(|(a, b)| **a == Some(true) && **b != Some(true)).count();
                let gained = before.iter().zip(&now).filter(|(a, b)| **a != Some(true) && **b == Some(true)).count();
                let dropped = library.defs().iter().filter(|d| next.get(&d.id).is_none()).count();
                let u = stream.utility(&next);
                eprintln!("episode {t} {arm}: {} defs, {} correct, {} wrong, lost {lost}", next.len(), u["correct"], u["wrong"]);
                rows.push(json!({"episode": t, "order": order, "arm": arm, "definitions": next.len(),
                    "dropped": dropped, "lost": lost, "gained": gained, "select_us": us, "utility": u,
                    "library": shape(&next)}));
                library = next;
                before = now;
            }
        }
    }
    rows
}

/// What a learner's own answer on one history task is worth as a program to learn from.
struct Answer {
    program: Option<Node>,
    correct: bool,
    ambiguous: bool,
    identified: bool,
}

fn solve(loaded: &Loaded, library: &Library) -> Answer {
    let task = &loaded.task;
    let pb = problem(task);
    let policy = Policy::parse("all/4");
    let bodies: Vec<&Library> = if library.is_empty() { Vec::new() } else { vec![library] };
    let (out, _) = recruit::run(&pb, &policy, &bodies, pb.atoms.len() <= GUIDE_ATOMS);
    let Some(first) = out.survivors.first() else {
        return Answer { program: None, correct: false, ambiguous: false, identified: false };
    };
    let reading = accept::Reading::new(task);
    let members: Vec<accept::Tree> = out.survivors.iter().map(|s| reading.read(s)).collect();
    let disproved = reading.witness(&members, pb.universe.max_size).0.is_some();
    let reference = accept::identify("history", loaded);
    let classes = reference["classes"].as_array().expect("classes");
    let identified = reference["incomplete"] == false && classes.len() == 1;
    let correct = verdict(task, std::slice::from_ref(first)).correct;
    assert!(!(identified && disproved), "{}: a witness against an identified answer", task.id);
    assert!(!identified || correct, "{}: an identified answer is not the hidden meaning", task.id);
    Answer { program: Some(parse(task, first)), correct, ambiguous: disproved, identified }
}

/// Five episodes of learning from the learner's own answers, beside the same learner given the
/// programs. `preferred` learns from every answer, `unrefuted` only from those no competitor was
/// found against, `identified` only from those the exhaustive reference identifies.
pub fn taught(b: &[Vec<Loaded>], stream: &Stream) -> Vec<Value> {
    let mut rows = Vec::new();
    let all: Vec<Node> = b.iter().flat_map(|h| hidden(h)).collect();
    for arm in ["supplied", "preferred", "unrefuted", "identified"] {
        let mut library = Library::default();
        for (t, h) in b.iter().enumerate() {
            let mut tally = BTreeMap::from([("tasks", h.len()), ("answered", 0), ("correct", 0), ("wrong", 0),
                ("proved_ambiguous", 0), ("identified", 0), ("learned_from", 0), ("learned_wrong", 0)]);
            let mut programs = Vec::new();
            for loaded in h {
                if arm == "supplied" {
                    programs.push(loaded.task.hidden.clone());
                    continue;
                }
                let a = solve(loaded, &library);
                let Some(program) = a.program else { continue };
                *tally.get_mut("answered").expect("key") += 1;
                *tally.get_mut(if a.correct { "correct" } else { "wrong" }).expect("key") += 1;
                *tally.get_mut("proved_ambiguous").expect("key") += usize::from(a.ambiguous);
                *tally.get_mut("identified").expect("key") += usize::from(a.identified);
                let take = match arm {
                    "preferred" => true,
                    "unrefuted" => !a.ambiguous,
                    _ => a.identified,
                };
                if take {
                    *tally.get_mut("learned_from").expect("key") += 1;
                    *tally.get_mut("learned_wrong").expect("key") += usize::from(!a.correct);
                    programs.push(program);
                }
            }
            let own = history_from(&programs);
            let rule = if library.is_empty() { "scratch-nest" } else { "kept-hier" };
            let (next, us) = learn(rule, &joined(&own, &all), &library);
            library = next;
            let u = stream.utility(&library);
            eprintln!("taught {arm} {t}: {:?} -> {} defs, {} correct, {} wrong", tally, library.len(), u["correct"], u["wrong"]);
            rows.push(json!({"taught": arm, "episode": t, "answers": tally, "distinct_programs": own.programs.len(),
                "definitions": library.len(), "select_us": us, "utility": u,
                "ids": library.defs().iter().map(|d| d.id.clone()).collect::<Vec<_>>()}));
        }
    }
    rows
}
