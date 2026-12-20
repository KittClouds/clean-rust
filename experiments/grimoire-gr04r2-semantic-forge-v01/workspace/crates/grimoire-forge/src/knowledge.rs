//! The economics of knowledge: the same histories acquired under each reference code.
//!
//! No library, control or selection reads an evaluation task.

use std::time::Instant;

use grimoire_abstraction::def::Def;
use grimoire_abstraction::node::Node;
use grimoire_gr04r::History;
use serde_json::{Value, json};

use crate::controls::{HISTORY_SEED, Named};
use crate::cross::history_from;
use crate::economics::{Acquired, Code, Corpus, acquire};
use crate::study::THREADS;
use crate::transfer::Loaded;

/// The acquisition rules compared: a code, and whether the fixed code looks across its steps.
pub const RULES: [(&str, Code, bool); 5] = [
    ("fixed", Code::Fixed, false),
    ("across", Code::Fixed, true),
    ("stable", Code::Stable, false),
    ("prequential", Code::Prequential, false),
    ("smoothed", Code::Smoothed, false),
];

fn record(name: &str, rule: &str, a: &Acquired, corpus: &Corpus, history: &History) -> Value {
    let mut params = [0usize; 9];
    a.new.iter().for_each(|&m| params[corpus.pool[m].params.len()] += 1);
    let ids: Vec<&str> = a.library.defs().iter().map(|d| d.id.as_str()).collect();
    json!({"selection": name, "rule": rule, "history_programs": history.programs.len(),
        "candidates": history.candidates.len(), "definitions": a.members.len(), "new_definitions": a.new.len(),
        "new_parameters": params, "bits_before": a.before, "bits_after": a.after.bits,
        "library_bits": a.after.library_bits, "index_bits": a.after.index_bits,
        "calls": a.after.counts.iter().sum::<u32>(), "unused": a.after.counts.iter().filter(|&&c| c == 0).count(),
        "libraries_scored": a.scored, "micros": a.micros, "threads": THREADS, "ids": ids})
}

/// For each rule named: what is learned from A, from each B history, and from each B history by a
/// learner that already holds what that rule learned from A. A library is named
/// `<source>.<rule>`, where the source is `A`, `B<i>` or `AB<i>`.
pub fn libraries(b: &[Vec<Loaded>], rules: &[&str]) -> (Vec<Named>, Vec<Value>) {
    let a = grimoire_gr04r::history(HISTORY_SEED);
    let targets: Vec<Vec<Node>> = b.iter().map(|h| h.iter().map(|t| t.task.hidden.clone()).collect()).collect();
    let mut notes = Vec::new();
    let mut out = Vec::new();
    let found: Vec<(History, History, f64)> = targets
        .iter()
        .map(|programs| {
            let started = Instant::now();
            let own = history_from(programs);
            let find_us = started.elapsed().as_secs_f64() * 1e6;
            // Selecting with A held needs one symbol table covering both.
            let joined: Vec<Node> = a.programs.iter().chain(&own.programs).cloned().collect();
            let across = History { tables: history_from(&joined).tables, ..clone(&own) };
            (own, across, find_us)
        })
        .collect();
    let a_corpus = Corpus::new(&a, &[]);
    for (rule, code, look) in RULES.into_iter().filter(|r| rules.contains(&r.0)) {
        let from_a = acquire(&a_corpus, &[], code, look, THREADS);
        notes.push(record(&format!("A.{rule}"), rule, &from_a, &a_corpus, &a));
        let held: Vec<Def> = from_a.library.defs().to_vec();
        out.push(Named { name: format!("A.{rule}"), library: from_a.library });
        for (i, (own, across, find_us)) in found.iter().enumerate() {
            for (source, history, held) in [("B", own, &[][..]), ("AB", across, &held[..])] {
                let name = format!("{source}{i}.{rule}");
                let started = Instant::now();
                let corpus = Corpus::new(history, held);
                let index_us = started.elapsed().as_secs_f64() * 1e6;
                let got = acquire(&corpus, held, code, look, THREADS);
                let mut note = record(&name, rule, &got, &corpus, history);
                note["find_us"] = (*find_us).into();
                note["index_us"] = index_us.into();
                eprintln!(
                    "{name}: {} definitions, {:.0} bits, {:.2}s",
                    got.members.len(),
                    got.after.bits,
                    (index_us + got.micros) / 1e6
                );
                notes.push(note);
                out.push(Named { name, library: got.library });
            }
        }
    }
    (out, notes)
}

/// The first `k` definitions of one selection, in the order they were taken, for each `k` in
/// `sizes`; larger sizes than the selection has are the whole of it.
pub fn prefixes(b: &[Loaded], rule: &str, sizes: &[usize]) -> Vec<Named> {
    let programs: Vec<Node> = b.iter().map(|t| t.task.hidden.clone()).collect();
    let history = history_from(&programs);
    let corpus = Corpus::new(&history, &[]);
    let (_, code, look) = RULES.into_iter().find(|r| r.0 == rule).expect("rule");
    let got = acquire(&corpus, &[], code, look, THREADS);
    let mut seen = std::collections::BTreeSet::new();
    sizes
        .iter()
        .map(|&k| k.min(got.members.len()))
        .filter(|&k| seen.insert(k))
        .map(|k| Named { name: format!("k{k}"), library: corpus.library(&got.members[..k]) })
        .collect()
}

fn clone(h: &History) -> History {
    History {
        programs: h.programs.clone(),
        tables: h.tables.clone(),
        signatures: h.signatures.clone(),
        candidates: h.candidates.clone(),
    }
}
