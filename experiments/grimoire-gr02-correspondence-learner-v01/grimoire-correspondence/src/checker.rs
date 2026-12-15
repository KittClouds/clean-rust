//! Independent identifiability checker (publication contract, experimental contract section 2).
//!
//! It calls K0 directly on hand-formatted atoms and never calls the GR-01 transducer, so it shares
//! no code path with the learner. The oracle uses it to decide which trials are identifiable.

use crate::learner::{World, CONTEXT};
use crate::oracle::{pair_ids, NPAIRS};
use crate::rng::Rng;
use grimoire_k0::algebra::Status;
use grimoire_k0::eval::{ask, Completion};
use grimoire_k0::registry::Registry;
use std::ops::Range;

const BUDGET: u64 = 1_000_000;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Probe {
    pub world: usize,
    pub pair: usize,
}

pub fn atom(key: &str, pair: usize) -> String {
    let (s, o) = pair_ids(pair);
    format!("(rel {key} (owner (ref {s})) (property (ref {o})))")
}

/// Status of one atom in one world, evaluated directly by the kernel.
pub fn status(reg: &Registry, world: &World, key: &str, pair: usize) -> Status {
    match ask(reg, &world.store, CONTEXT, reg.latest(), BUDGET, &atom(key, pair), "gr02-checker") {
        Ok(r) => match r.completion {
            Completion::Complete(s) => s,
            Completion::Incomplete(_) => panic!("checker budget exhausted"),
        },
        Err(e) => panic!("checker rejected an atom: {e:?}"),
    }
}

/// Candidates whose status matches the truth on every probe.
pub fn alive(reg: &Registry, worlds: &[World], truth: &str, candidates: &[String], probes: &[Probe]) -> Vec<String> {
    candidates
        .iter()
        .filter(|c| {
            probes.iter().all(|p| {
                let w = &worlds[p.world];
                status(reg, w, c, p.pair) == status(reg, w, truth, p.pair)
            })
        })
        .cloned()
        .collect()
}

pub fn random_probe(rng: &mut Rng, worlds: Range<usize>, avoid: &[usize]) -> Probe {
    loop {
        let pair = rng.below(NPAIRS);
        if !avoid.contains(&pair) {
            return Probe {
                world: worlds.start + rng.below(worlds.len()),
                pair,
            };
        }
    }
}

/// Searches random probe sequences for one whose prefix meets `goal` on the alive set.
/// `forced`, when given, is appended as the last probe of every sequence.
/// Statuses are computed once per sequence, so each prefix costs no further kernel calls.
pub fn find_sequence(
    reg: &Registry,
    worlds: &[World],
    truth: &str,
    candidates: &[String],
    rng: &mut Rng,
    max_len: usize,
    range: Range<usize>,
    forced: Option<Probe>,
    goal: &dyn Fn(&[String]) -> bool,
) -> Option<Vec<Probe>> {
    for _ in 0..200 {
        let free = max_len - usize::from(forced.is_some());
        let mut seq: Vec<Probe> = (0..free).map(|_| random_probe(rng, range.clone(), &[])).collect();
        if let Some(f) = forced {
            seq.push(f);
        }
        let truth_row: Vec<Status> = seq.iter().map(|p| status(reg, &worlds[p.world], truth, p.pair)).collect();
        let rows: Vec<Vec<Status>> = candidates
            .iter()
            .map(|c| seq.iter().map(|p| status(reg, &worlds[p.world], c, p.pair)).collect())
            .collect();
        for l in 1..=seq.len() {
            let alive: Vec<String> = candidates
                .iter()
                .zip(&rows)
                .filter(|(_, row)| (0..l).all(|i| row[i] == truth_row[i]))
                .map(|(c, _)| c.clone())
                .collect();
            if goal(&alive) {
                return Some(seq[..l].to_vec());
            }
        }
    }
    None
}
