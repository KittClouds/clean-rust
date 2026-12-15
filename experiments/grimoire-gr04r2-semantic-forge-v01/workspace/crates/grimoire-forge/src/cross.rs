//! Cross-environment acquisition: one mechanism, histories from two environments.
//!
//! The mechanism is GR-04's, unchanged: least-general anti-unification of the history's sites, the
//! candidates that match the history, and greedy selection by description length. What is added is a
//! choice of history, a choice of already-held definitions, and selection run until nothing more
//! reduces the description length.

use std::collections::BTreeSet;
use std::time::Instant;

use grimoire_abstraction::candidates::{minimal, relevant};
use grimoire_abstraction::code::Tables;
use grimoire_abstraction::def::{Def, Library};
use grimoire_abstraction::node::{Node, T};
use grimoire_abstraction::select::description_length;
use grimoire_gr04_harness::{CTX, environment};
use grimoire_gr04r::History;

fn entities(programs: &[Node]) -> Vec<String> {
    let mut names = BTreeSet::from(["hub".to_string()]);
    for p in programs {
        p.visit_terms(0, &mut |_, t| {
            if let T::Ref(e) = t {
                names.insert(e.clone());
            }
        });
    }
    names.into_iter().collect()
}

/// A history over any programs: canonical, without repeats, in the order given.
pub fn history_from(programs: &[Node]) -> History {
    let names = entities(programs);
    let env = environment(&names, &names, &[CTX.to_string()]);
    let mut seen = BTreeSet::new();
    let programs: Vec<Node> =
        programs.iter().map(|p| env.canonicalize(p)).filter(|p| seen.insert(p.encode())).collect();
    let tables = Tables::from_programs(&programs, env.registry.snapshot(env.generation).expect("snapshot"), CTX);
    let candidates = relevant(&minimal(&programs, &env.signatures).defs, &programs);
    History { programs, tables, signatures: env.signatures.clone(), candidates }
}

/// Every subset of `n` programs spread evenly over the list, so strata stay mixed.
pub fn spread(programs: &[Node], n: usize) -> Vec<Node> {
    let n = n.min(programs.len());
    (0..n).map(|i| programs[i * programs.len() / n].clone()).collect()
}

pub struct Selected {
    /// Held definitions followed by the newly retained ones.
    pub library: Library,
    pub new: Vec<Def>,
    /// Description length of the history before and after the new definitions, held ones present.
    pub bits_before: u64,
    pub bits_after: u64,
    pub libraries_scored: u64,
    pub micros: f64,
}

fn library_of(held: &[Def], new: &[Def], h: &History) -> Library {
    let mut sorted: Vec<Def> = held.iter().chain(new).cloned().collect();
    sorted.sort_by(|a, b| a.id.cmp(&b.id));
    sorted.dedup_by(|a, b| a.id == b.id);
    Library::from_defs(&sorted, &h.signatures).expect("flat candidates")
}

/// Greedy description-length selection over `candidates`, starting from `held`, keeping at most `k`
/// new definitions and stopping when none reduces the length. Ties go to the smaller identifier, as
/// in `greedy_description`.
pub fn select(h: &History, held: &[Def], candidates: &[Def], k: usize, threads: usize) -> Selected {
    greedy(h, held, candidates, k, threads, false)
}

/// `select`, except that it does not give up at a step of the code. A call is written as a
/// fixed-width index into the library, so the definition that takes the library past a power of two
/// adds a bit to every call, which one definition seldom repays. When no single definition helps,
/// this goes on adding the best one up to the next power of two, and keeps what was added as soon as
/// the length falls below the best so far.
pub fn select_across(h: &History, held: &[Def], candidates: &[Def], threads: usize) -> Selected {
    greedy(h, held, candidates, usize::MAX, threads, true)
}

fn greedy(h: &History, held: &[Def], candidates: &[Def], k: usize, threads: usize, across: bool) -> Selected {
    let started = Instant::now();
    let score = |new: &[Def]| {
        let (lib, body) = description_length(&h.programs, &library_of(held, new, h), &h.tables);
        lib + body
    };
    let mut new: Vec<Def> = Vec::new();
    let before = score(&new);
    let (mut best, mut scored) = (before, 1u64);
    // Definitions of `new` that have shortened the history; the rest are on trial.
    let mut kept = 0;
    // While on trial, the library size at which the call index would widen again.
    let mut limit: Option<usize> = None;
    while new.len() < k {
        if limit.is_some_and(|l| library_of(held, &new, h).len() >= l) {
            break;
        }
        let open: Vec<&Def> =
            candidates.iter().filter(|c| !held.iter().chain(&new).any(|d| d.id == c.id)).collect();
        scored += open.len() as u64;
        // The least (length, identifier) is the same however the candidates are divided.
        let step = std::thread::scope(|scope| {
            let workers: Vec<_> = open
                .chunks(open.len().div_ceil(threads.max(1)).max(1))
                .map(|chunk| {
                    let (score, new) = (&score, &new);
                    scope.spawn(move || {
                        let mut new = new.clone();
                        chunk
                            .iter()
                            .map(|&c| {
                                new.push(c.clone());
                                let s = score(&new);
                                new.pop();
                                (s, c)
                            })
                            .min_by_key(|x| (x.0, &x.1.id))
                    })
                })
                .collect();
            workers.into_iter().filter_map(|w| w.join().expect("scorer")).min_by_key(|x| (x.0, &x.1.id))
        });
        let Some((s, d)) = step else { break };
        if s < best {
            best = s;
            new.push(d.clone());
            kept = new.len();
            limit = None;
        } else if across {
            if limit.is_none() {
                // The first library of the next width, and the end of that width.
                let next = library_of(held, &new, h).len() + 1;
                limit = Some(next.next_power_of_two());
            }
            new.push(d.clone());
        } else {
            break;
        }
    }
    new.truncate(kept);
    Selected {
        library: library_of(held, &new, h),
        new,
        bits_before: before,
        bits_after: best,
        libraries_scored: scored,
        micros: started.elapsed().as_secs_f64() * 1e6,
    }
}
