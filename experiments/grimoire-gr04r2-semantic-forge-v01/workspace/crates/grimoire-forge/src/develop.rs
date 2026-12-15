//! Rung V: the acquisition arms, on the same histories.
//!
//! | rule | pool | code | holds before selecting |
//! |------|------|------|------------------------|
//! | preq | flat candidates | flat | nothing, or A's |
//! | nest | flat candidates | hierarchical | nothing, or A's |
//! | two | what Pass I holds, and what its rewrite yields | hierarchical | Pass I |
//! | scratch | the same pool | hierarchical | nothing, or A's |
//! | three | what `two` holds, and what its rewrite yields | hierarchical | `two` |
//! | more | flat candidates, carried on to the size of `two` | flat | nothing, or A's |
//! | each | as `two`, from every single application | hierarchical | Pass I |
//!
//! Everything here is a function of the histories alone, so it can be recomputed rather than loaded.

use std::collections::{BTreeMap, BTreeSet};
use std::time::Instant;

use grimoire_abstraction::def::{Def, Library};
use grimoire_gr04r::History;
use serde_json::{Value, json};

use crate::accept::{Frequencies, Plan};
use crate::aligned::corpora;
use crate::controls::Named;
use crate::economics::{Acquired, Code, Corpus, acquire};
use crate::hierarchy::{Covering, Extracted, closure, extract, fold, nest};
use crate::recruit::Policy;
use crate::study::THREADS;
use crate::transfer::Loaded;

pub fn with_pool(h: &History, pool: Vec<Def>) -> History {
    History { programs: h.programs.clone(), tables: h.tables.clone(), signatures: h.signatures.clone(), candidates: pool }
}

pub fn pool_of(extracted: &Extracted, held: &Library) -> Vec<Def> {
    let mut pool: Vec<Def> = extracted.defs.iter().chain(held.defs()).cloned().collect();
    pool.sort_by(|a, b| a.id.cmp(&b.id));
    pool.dedup_by(|a, b| a.id == b.id);
    pool
}

/// One hierarchical pass: rewrite the history with `held`, take candidates from the rewrite, select
/// under the hierarchical code. `keep` is held before selecting.
pub fn pass(h: &History, held: &Library, keep: &[Def]) -> (Acquired, Corpus, Extracted) {
    let extracted = extract(&fold(&h.programs, held, &h.tables, Covering::Bits), held, &h.signatures);
    let corpus = Corpus::nested(&with_pool(h, pool_of(&extracted, held)), keep);
    let got = acquire(&corpus, keep, Code::Prequential, false, THREADS);
    (got, corpus, extracted)
}

/// `from`, then the candidate that lengthens the description least, one at a time, until `size`.
fn carried(corpus: &Corpus, from: &Acquired, size: usize) -> Acquired {
    let mut members = from.members.clone();
    let mut scored = from.scored;
    while members.len() < size {
        let mut trial = members.clone();
        let best = (0..corpus.pool.len())
            .filter(|c| !members.contains(c))
            .map(|c| {
                trial.push(c);
                let bits = corpus.score(&trial, Code::Prequential).bits;
                trial.pop();
                (bits, c)
            })
            .min_by(|a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)));
        let Some((_, c)) = best else { break };
        scored += (corpus.pool.len() - members.len()) as u64;
        members.push(c);
    }
    Acquired {
        new: members[from.members.len() - from.new.len()..].to_vec(),
        library: corpus.library(&members),
        before: from.before,
        after: corpus.score(&members, Code::Prequential),
        members,
        scored,
        micros: from.micros,
    }
}

fn ids(library: &Library) -> BTreeSet<String> {
    library.defs().iter().map(|d| d.id.clone()).collect()
}

/// What a selection holds, described the same way whatever chose it.
fn describe(name: &str, h: &History, got: &Acquired, held: usize, micros: f64) -> Value {
    let defs: Vec<Def> = got.library.defs().to_vec();
    let flat = Corpus::new(&with_pool(h, defs.clone()), &[]);
    let nested = Corpus::nested(&with_pool(h, defs.clone()), &[]);
    let members: Vec<usize> = (0..flat.pool.len()).collect();
    let (as_flat, as_nested) = (
        flat.score(&members, Code::Prequential),
        nested.score(&members, Code::Prequential),
    );
    let written = nest(&defs, &h.tables, &h.signatures);
    assert_eq!(written.bits, nested.library_bits(&members), "two encoders, one length");
    let mut depth = [0usize; 6];
    written.depth.iter().for_each(|&d| depth[d.min(5)] += 1);
    let atoms: usize = defs.iter().map(|d| d.body.cost()).sum();
    let mut parameters = [0usize; 9];
    defs.iter().for_each(|d| parameters[d.params.len()] += 1);
    json!({"selection": name, "definitions": defs.len(), "new_definitions": defs.len() - held,
        "parameters": parameters,
        "history_programs": h.programs.len(), "expanded_atoms": atoms,
        "library_bits_flat": as_flat.library_bits, "library_bits_nested": as_nested.library_bits,
        "total_bits_flat": as_flat.bits, "total_bits_nested": as_nested.bits,
        "depth": depth, "calls_in_bodies": written.calls,
        "calls_in_history": as_flat.counts.iter().sum::<u32>(),
        "libraries_scored": got.scored, "select_micros": got.micros, "micros": micros,
        "ids": defs.iter().map(|d| d.id.clone()).collect::<Vec<_>>()})
}

fn candidates_note(
    name: &str,
    h: &History,
    how: &str,
    x: &Extracted,
    flat: &BTreeSet<String>,
    unpruned: &(BTreeSet<String>, bool),
) -> Value {
    let found: BTreeSet<&str> = x.defs.iter().map(|d| d.id.as_str()).collect();
    let shared = found.iter().filter(|i| flat.contains(**i)).count();
    let pruned = found.iter().filter(|i| !flat.contains(**i) && unpruned.0.contains(**i)).count();
    let absent = found.iter().filter(|i| !flat.contains(**i) && !unpruned.0.contains(**i)).count();
    let collisions = x.derivations.values().filter(|d| d.len() > 1).count();
    json!({"candidates": name, "rewrite": how, "found": found.len(), "flat_candidates": flat.len(),
        "shared_with_flat": shared, "pruned_by_flat": pruned, "absent_from_flat_closure": absent,
        "closure": unpruned.0.len(), "closure_incomplete": unpruned.1, "with_calls": x.with_calls,
        "degenerate": x.degenerate, "several_derivations": collisions, "incomplete": x.incomplete,
        "alignments": x.alignments, "micros": x.micros, "history_programs": h.programs.len()})
}

/// Every arm for one history, with `outer` held where the arm holds prior knowledge from elsewhere.
pub fn source(
    source: &str,
    h: &History,
    outer: &[Def],
    notes: &mut Vec<Value>,
    detail: bool,
) -> Vec<Named> {
    let mut out = Vec::new();
    let mut keep = |rule: &str, got: &Acquired, held: usize, micros: f64, notes: &mut Vec<Value>| {
        let name = format!("{source}.{rule}");
        let note = describe(&name, h, got, held, micros);
        eprintln!(
            "{name}: {} definitions, depth {}, flat {:.0} nested {:.0} bits",
            note["definitions"], note["depth"], note["total_bits_flat"].as_f64().expect("bits"),
            note["total_bits_nested"].as_f64().expect("bits")
        );
        notes.push(note);
        out.push(Named { name, library: got.library.clone() });
    };
    let timed = |f: &dyn Fn() -> Acquired| {
        let started = Instant::now();
        let got = f();
        (got, started.elapsed().as_secs_f64() * 1e6)
    };

    let flat_pool = Corpus::new(h, outer);
    let (first, us) = timed(&|| acquire(&flat_pool, outer, Code::Prequential, false, THREADS));
    keep("preq", &first, outer.len(), us, notes);
    // A second flat pass has nothing to add: greedy selection stopped because nothing helped.
    let again = acquire(&flat_pool, first.library.defs(), Code::Prequential, false, THREADS);
    assert!(again.new.is_empty(), "flat selection is not at a fixed point");

    let (nest_only, us) = timed(&|| {
        acquire(&Corpus::nested(h, outer), outer, Code::Prequential, false, THREADS)
    });
    keep("nest", &nest_only, outer.len(), us, notes);

    let started = Instant::now();
    let (second, _, x1) = pass(h, &first.library, first.library.defs());
    let us = started.elapsed().as_secs_f64() * 1e6;
    keep("two", &second, outer.len(), us, notes);

    let (scratch, us) = timed(&|| {
        let pool = pool_of(&x1, &first.library);
        acquire(&Corpus::nested(&with_pool(h, pool), outer), outer, Code::Prequential, false, THREADS)
    });
    keep("scratch", &scratch, outer.len(), us, notes);

    // Pass II shown every single application, not only the cheapest rewrite.
    let started = Instant::now();
    let each = extract(&fold(&h.programs, &first.library, &h.tables, Covering::Each), &first.library, &h.signatures);
    let pool = pool_of(&each, &first.library);
    let widest = acquire(
        &Corpus::nested(&with_pool(h, pool), first.library.defs()),
        first.library.defs(),
        Code::Prequential,
        false,
        THREADS,
    );
    let us = started.elapsed().as_secs_f64() * 1e6;
    keep("each", &widest, outer.len(), us, notes);

    // The size control: flat selection carried past its stopping point to as many definitions as Pass II
    // holds, so that "more definitions" is told apart from "other definitions".
    let (more, us) = timed(&|| carried(&flat_pool, &first, second.members.len()));
    keep("more", &more, outer.len(), us, notes);

    let started = Instant::now();
    let (third, _, x2) = pass(h, &second.library, second.library.defs());
    let us = started.elapsed().as_secs_f64() * 1e6;
    keep("three", &third, outer.len(), us, notes);

    if detail {
        let pruned: BTreeSet<String> = h.candidates.iter().map(|d| d.id.clone()).collect();
        let unpruned = closure(&h.programs, &h.signatures);
        notes.push(candidates_note(source, h, "bits", &x1, &pruned, &unpruned));
        notes.push(candidates_note(source, h, "pass-three", &x2, &pruned, &unpruned));
        let mut union: BTreeMap<String, ()> = x1.defs.iter().map(|d| (d.id.clone(), ())).collect();
        for (how, name) in [(Covering::Components, "components"), (Covering::Each, "each")] {
            let folded = fold(&h.programs, &first.library, &h.tables, how);
            let x = extract(&folded, &first.library, &h.signatures);
            notes.push(candidates_note(source, h, name, &x, &pruned, &unpruned));
            let mine: BTreeSet<&str> = x.defs.iter().map(|d| d.id.as_str()).collect();
            let base: BTreeSet<&str> = x1.defs.iter().map(|d| d.id.as_str()).collect();
            notes.push(json!({"rewrites": source, "against_bits": name,
                "both": mine.intersection(&base).count(), "only_here": mine.difference(&base).count(),
                "only_bits": base.difference(&mine).count()}));
            union.extend(x.defs.iter().map(|d| (d.id.clone(), ())));
        }
        notes.push(json!({"rewrites": source, "union_of_three": union.len(),
            "held_after_pass_one": first.library.len(),
            "two_equals_preq": ids(&second.library) == ids(&first.library)}));
    }
    out
}

/// `B<i>` alone and `AB<i>` holding what the flat rule takes from A, then A holding what the flat
/// rule takes from the first B history.
pub fn libraries(b: &[Vec<Loaded>], detail: bool) -> (Vec<Named>, Vec<Value>) {
    let (a, found) = corpora(b);
    let mut notes = Vec::new();
    let a_corpus = Corpus::new(&a, &[]);
    let from_a = acquire(&a_corpus, &[], Code::Prequential, false, THREADS);
    let a_held: Vec<Def> = from_a.library.defs().to_vec();
    let mut out = source("A", &a, &[], &mut notes, detail);
    for (i, (own, across)) in found.iter().enumerate() {
        out.extend(source(&format!("B{i}"), own, &[], &mut notes, detail));
        out.extend(source(&format!("AB{i}"), across, &a_held, &mut notes, detail && i == 0));
    }
    (out, notes)
}

/// The arms of the native study. `R` is rung III's staged recruitment unchanged. `F`, `W`, `H` and `M`
/// try A's definitions and then the history's: flat, hierarchically coded, after Pass II, and the
/// size control. `P`, `T` and `Q` bring the flat, Pass II and control libraries to every task.
pub fn plan<'l>(libraries: &'l [Named], histories: &[Vec<Loaded>]) -> Plan<'l> {
    let of = |name: String| &libraries.iter().find(|l| l.name == name).unwrap_or_else(|| panic!("{name}")).library;
    let staged = Policy::parse("s7/4");
    let every = Policy::parse("all/4");
    let mut arms = Vec::new();
    let mut bodies = Vec::new();
    for i in 0..histories.len() {
        let a = of("A.preq".into());
        let flat = of(format!("AB{i}.preq"));
        let coded = of(format!("AB{i}.nest"));
        let two = of(format!("AB{i}.two"));
        let more = of(format!("AB{i}.more"));
        let util = of(format!("AB{i}.util"));
        let archive = of(format!("AB{i}.archive"));
        arms.push((format!("R{i}"), staged.clone(), vec![a, util, archive], i));
        arms.push((format!("F{i}"), staged.clone(), vec![a, flat], i));
        arms.push((format!("W{i}"), staged.clone(), vec![a, coded], i));
        arms.push((format!("H{i}"), staged.clone(), vec![a, two], i));
        arms.push((format!("M{i}"), staged.clone(), vec![a, more], i));
        arms.push((format!("P{i}"), every.clone(), vec![flat], i));
        arms.push((format!("Q{i}"), every.clone(), vec![more], i));
        arms.push((format!("T{i}"), every.clone(), vec![two], i));
        bodies.push((format!("AB{i}.preq"), flat, i));
        bodies.push((format!("AB{i}.nest"), coded, i));
        bodies.push((format!("AB{i}.two"), two, i));
        bodies.push((format!("AB{i}.more"), more, i));
    }
    Plan { arms, bodies, weights: histories.iter().map(|h| Frequencies::from_history(h)).collect() }
}
