//! The cross-environment study: libraries acquired from environment A (the original generator) and
//! environment B (the separately written one), their controls, and the ways of holding both.
//!
//! No library, control or selection reads an evaluation task.

use std::time::Instant;

use grimoire_abstraction::def::{Def, Library};
use grimoire_abstraction::node::Node;
use grimoire_gr04r::{History, problem};
use serde_json::{Value, json};

use crate::controls::{HISTORY_SEED, Named, Redraw, describe, matched, unrelated_history};
use crate::cross::{Selected, history_from, select, select_across, spread};
use crate::guided::{self, Options};
use crate::transfer::{CAP, Loaded};

pub const THREADS: usize = 14;
const NARROW: usize = 4;
const RECURRING: [&str; 2] = ["families", "computation"];
const RANDOM_SHAPES: [&str; 3] = ["shallow", "deep", "evidence"];

pub struct Histories {
    pub a: History,
    pub b: History,
    /// Every program of both, one symbol table: needed to select across environments.
    pub both: History,
}

fn targets<'a>(tasks: impl IntoIterator<Item = &'a Loaded>) -> Vec<Node> {
    tasks.into_iter().map(|t| t.task.hidden.clone()).collect()
}

pub fn histories(b_tasks: &[Loaded]) -> Histories {
    let a = grimoire_gr04r::history(HISTORY_SEED);
    let b = history_from(&targets(b_tasks));
    let joined: Vec<Node> = a.programs.iter().chain(&b.programs).cloned().collect();
    Histories { a, b, both: history_from(&joined) }
}

/// The programs primitive search itself settles on for the history's tasks: a history learned from
/// the machine's own answers, right or wrong, with no hidden program read.
pub fn self_solved(tasks: &[Loaded]) -> (Vec<Node>, usize) {
    let none = Library::default();
    let mut out = Vec::new();
    let mut right = 0;
    for loaded in tasks {
        let task = &loaded.task;
        let pb = problem(task);
        let found = guided::search(&pb, &none, Options { lazy: false, guided: true, gate: grimoire_gr04r::engine::Gate::All, cap: CAP });
        if let [only] = found.survivors.as_slice() {
            right += usize::from(grimoire_gr04r::verdict(task, &found.survivors).correct);
            out.push(grimoire_gr04r::parse(task, only));
        }
    }
    (out, right)
}

fn every(h: &History) -> Library {
    Library::from_defs(&h.candidates, &h.signatures).expect("candidates")
}

fn exact(h: &History) -> Library {
    let constant: Vec<Def> = h.candidates.iter().filter(|d| d.params.is_empty()).cloned().collect();
    Library::from_defs(&constant, &h.signatures).expect("exact programs")
}

/// `a` and `b` together, one copy of a definition both hold.
fn union(a: &Library, b: &Library, h: &History) -> Library {
    let mut out = a.clone();
    for d in b.defs() {
        out.admit(d.clone(), &h.signatures).expect("flat definition");
    }
    out
}

fn record(name: &str, s: &Selected, candidates: usize, history: &History) -> Value {
    json!({"selection": name, "history_programs": history.programs.len(), "candidates": candidates,
        "new_definitions": s.new.len(), "bits_before": s.bits_before, "bits_after": s.bits_after,
        "libraries_scored": s.libraries_scored, "micros": s.micros, "threads": THREADS})
}

/// Every arm's library, with what each cost to find and what it holds.
pub fn libraries(b_tasks: &[Loaded]) -> (Vec<Named>, Vec<Value>) {
    let h = histories(b_tasks);
    let mut notes = Vec::new();
    let mut out: Vec<Named> = Vec::new();
    let mdl = |name: &str, hist: &History, held: &[Def], k: usize, notes: &mut Vec<Value>| {
        let s = select(hist, held, &hist.candidates, k, THREADS);
        notes.push(record(name, &s, hist.candidates.len(), hist));
        s.library
    };
    let add = |out: &mut Vec<Named>, name: &str, library: Library| {
        out.push(Named { name: name.to_string(), library });
    };

    let am = mdl("Am", &h.a, &[], usize::MAX, &mut notes);
    let bm = mdl("Bm", &h.b, &[], usize::MAX, &mut notes);
    add(&mut out, "Af", every(&h.a));
    let a4 = mdl("A4", &h.a, &[], 4, &mut notes);
    add(&mut out, "A4", a4);
    add(&mut out, "Am", am.clone());
    add(&mut out, "Bf", every(&h.b));
    // Chosen from the development curves, not part of the inherited configuration: no definition
    // with more parameters than the most any A definition has.
    let narrow: Vec<Def> = h.b.candidates.iter().filter(|d| d.params.len() <= NARROW).cloned().collect();
    add(&mut out, "Bfa", Library::from_defs(&narrow, &h.b.signatures).expect("narrow candidates"));
    let b4 = mdl("B4", &h.b, &[], 4, &mut notes);
    add(&mut out, "B4", b4);
    add(&mut out, "Bm", bm.clone());
    add(&mut out, "Ax", exact(&h.a));
    add(&mut out, "Bx", exact(&h.b));

    // The same number of programs as A's history.
    let b24 = history_from(&spread(&h.b.programs, h.a.programs.len()));
    let b24m = mdl("B24m", &b24, &[], usize::MAX, &mut notes);
    add(&mut out, "B24f", every(&b24));
    add(&mut out, "B24m", b24m);

    for (name, strata) in [("Bsm", &RECURRING[..]), ("Bum", &RANDOM_SHAPES[..])] {
        let part = history_from(&targets(b_tasks.iter().filter(|t| strata.contains(&t.stratum.as_str()))));
        let library = mdl(name, &part, &[], usize::MAX, &mut notes);
        add(&mut out, name, library);
    }

    let started = Instant::now();
    let (answers, right) = self_solved(b_tasks);
    let solve_us = started.elapsed().as_secs_f64() * 1e6;
    let own = history_from(&answers);
    notes.push(json!({"selection": "self-solved history", "unique_answers": answers.len(), "correct": right,
        "tasks": b_tasks.len(), "micros": solve_us}));
    let sm = mdl("Sm", &own, &[], usize::MAX, &mut notes);
    add(&mut out, "Sm", sm);
    add(&mut out, "Sf", every(&own));

    let mut control = |out: &mut Vec<Named>, name: String, of: &[Def], hist: &History, mode: Redraw, seed: u64| {
        let (library, missing) = matched(of, hist, mode, seed);
        notes.push(json!({"library": name.clone(), "unmatched_definitions": missing}));
        out.push(Named { name, library });
    };
    for draw in 0..2u64 {
        control(&mut out, format!("RPaf{draw}"), &h.a.candidates, &h.a, Redraw::Sharing, 0x6704_A200 + draw);
    }
    control(&mut out, "RPbf0".into(), &h.b.candidates, &h.b, Redraw::Sharing, 0x6704_C100);
    control(&mut out, "RPbfa0".into(), &narrow, &h.b, Redraw::Sharing, 0x6704_C500);
    for draw in 0..3u64 {
        control(&mut out, format!("RPam{draw}"), am.defs(), &h.a, Redraw::Sharing, 0x6704_C200 + draw);
        control(&mut out, format!("RPbm{draw}"), bm.defs(), &h.b, Redraw::Sharing, 0x6704_C300 + draw);
        control(&mut out, format!("RSbm{draw}"), bm.defs(), &h.b, Redraw::Skeleton, 0x6704_C400 + draw);
    }
    for draw in 0..2u64 {
        let u = unrelated_history(0x6704_A500 + draw);
        add(&mut out, &format!("U{draw}"), every(&u));
    }

    // Holding both.
    let across = History {
        programs: h.b.programs.clone(),
        tables: h.both.tables.clone(),
        signatures: h.b.signatures.clone(),
        candidates: h.b.candidates.clone(),
    };
    mdl("Bm under the joint symbol table", &across, &[], usize::MAX, &mut notes);
    let abm = mdl("ABm", &across, am.defs(), usize::MAX, &mut notes);
    add(&mut out, "ABm", abm);
    let abj = mdl("ABj", &h.both, &[], usize::MAX, &mut notes);
    add(&mut out, "ABj", abj);
    add(&mut out, "ABu", union(&am, &bm, &h.both));
    add(&mut out, "ABf", union(&every(&h.a), &every(&h.b), &h.both));
    add(&mut out, "ABjf", every(&h.both));

    for named in &out {
        let mut d = describe(named, &h.both);
        if named.library.len() <= 48 {
            d["bodies"] = named.library.defs().iter().map(|d| d.body.encode()).collect::<Vec<_>>().into();
        }
        notes.push(d);
    }
    (out, notes)
}

/// Added after the fresh sets had been run once: the arms that carry the conclusions, to be run
/// again, and random controls for the two of them that had none. The libraries are the same ones.
pub fn post_libraries(b_tasks: &[Loaded]) -> (Vec<Named>, Vec<Value>) {
    let (all, mut notes) = libraries(b_tasks);
    let keep = ["Af", "Am", "Bm", "Bsm", "B24f", "ABm"];
    let repeated = ["RPbm", "RPam", "RPaf"];
    let mut out: Vec<Named> = all
        .into_iter()
        .filter(|n| keep.contains(&n.name.as_str()) || repeated.iter().any(|r| n.name.starts_with(r)))
        .collect();
    let h = histories(b_tasks);
    let b24 = history_from(&spread(&h.b.programs, h.a.programs.len()));
    let part = history_from(&targets(b_tasks.iter().filter(|t| RECURRING.contains(&t.stratum.as_str()))));
    let bsm = out.iter().find(|n| n.name == "Bsm").expect("Bsm").library.defs().to_vec();
    for (name, of, hist, draws, seed) in
        [("RPb24f", &b24.candidates[..], &b24, 2u64, 0x6704_C600u64), ("RPbsm", &bsm[..], &part, 3, 0x6704_C700)]
    {
        for draw in 0..draws {
            let (library, missing) = matched(of, hist, Redraw::Sharing, seed + draw);
            notes.push(json!({"library": format!("{name}{draw}"), "unmatched_definitions": missing}));
            out.push(Named { name: format!("{name}{draw}"), library });
        }
    }
    (out, notes)
}

/// Selection as inherited against selection that looks across a step of the call code
/// (`select_across`, names ending `+`), with random controls matched to the latter.
pub fn repair_libraries(b_tasks: &[Loaded]) -> (Vec<Named>, Vec<Value>) {
    let h = histories(b_tasks);
    let part = history_from(&targets(b_tasks.iter().filter(|t| RECURRING.contains(&t.stratum.as_str()))));
    let across = History {
        programs: h.b.programs.clone(),
        tables: h.both.tables.clone(),
        signatures: h.b.signatures.clone(),
        candidates: h.b.candidates.clone(),
    };
    let mut notes = Vec::new();
    let mut out = vec![Named { name: "Af".into(), library: every(&h.a) }];
    let mut pair = |name: &str, hist: &History, held: &[Def], notes: &mut Vec<Value>, out: &mut Vec<Named>| {
        let plain = select(hist, held, &hist.candidates, usize::MAX, THREADS);
        let beyond = select_across(hist, held, &hist.candidates, THREADS);
        notes.push(record(name, &plain, hist.candidates.len(), hist));
        notes.push(record(&format!("{name}+"), &beyond, hist.candidates.len(), hist));
        out.push(Named { name: name.to_string(), library: plain.library });
        out.push(Named { name: format!("{name}+"), library: beyond.library.clone() });
        beyond.library
    };
    let am = pair("Am", &h.a, &[], &mut notes, &mut out);
    let am_plain = out.iter().find(|n| n.name == "Am").expect("Am").library.defs().to_vec();
    let bm = pair("Bm", &h.b, &[], &mut notes, &mut out);
    let bsm = pair("Bsm", &part, &[], &mut notes, &mut out);
    // Given what was learned from A by each rule, in turn.
    for (name, held, beyond) in [("ABm", &am_plain[..], false), ("ABm+", am.defs(), true)] {
        let s = if beyond {
            select_across(&across, held, &across.candidates, THREADS)
        } else {
            select(&across, held, &across.candidates, usize::MAX, THREADS)
        };
        notes.push(record(name, &s, across.candidates.len(), &across));
        out.push(Named { name: name.to_string(), library: s.library });
    }
    for (name, of, hist, seed) in [
        ("RPam+", am.defs(), &h.a, 0x6704_C800u64),
        ("RPbm+", bm.defs(), &h.b, 0x6704_C900),
        ("RPbsm+", bsm.defs(), &part, 0x6704_CA00),
    ] {
        for draw in 0..3u64 {
            let (library, missing) = matched(of, hist, Redraw::Sharing, seed + draw);
            notes.push(json!({"library": format!("{name}{draw}"), "unmatched_definitions": missing}));
            out.push(Named { name: format!("{name}{draw}"), library });
        }
    }
    for named in &out {
        let mut d = describe(named, &h.both);
        if named.library.len() <= 48 {
            d["bodies"] = named.library.defs().iter().map(|d| d.body.encode()).collect::<Vec<_>>().into();
        }
        notes.push(d);
    }
    (out, notes)
}

/// How what is learned changes with the amount of history, from each environment.
pub fn curve_libraries(b_tasks: &[Loaded]) -> (Vec<Named>, Vec<Value>) {
    let h = histories(b_tasks);
    let mut notes = Vec::new();
    let mut out = Vec::new();
    let mut point = |name: String, programs: &[Node], notes: &mut Vec<Value>| {
        let started = Instant::now();
        let hist = history_from(programs);
        let find_us = started.elapsed().as_secs_f64() * 1e6;
        let full = every(&hist);
        // Single-threaded, so that acquisition time compares across sizes.
        let s = select(&hist, &[], &hist.candidates, usize::MAX, 1);
        let mut note = record(&name, &s, hist.candidates.len(), &hist);
        note["find_us"] = find_us.into();
        note["threads"] = 1.into();
        notes.push(note);
        out.push(Named { name: format!("{name}m"), library: s.library });
        out.push(Named { name: format!("{name}f"), library: full });
    };
    for per_family in [2, 4, 6, 9, 12] {
        let programs = grimoire_gr04_harness::history_w1(HISTORY_SEED, per_family);
        point(format!("A{}", programs.len()), &history_from(&programs).programs, &mut notes);
    }
    for n in [24, 48, 96, 192, 384] {
        point(format!("B{n}"), &spread(&h.b.programs, n), &mut notes);
    }
    for named in &out {
        notes.push(describe(named, &h.both));
    }
    (out, notes)
}
