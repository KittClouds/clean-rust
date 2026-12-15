#![forbid(unsafe_code)]
//! GR-04R invocation rescue. Development research only: nothing here qualifies or releases anything.

pub mod engine;
pub mod stress;

use std::collections::BTreeMap;

use grimoire_abstraction::candidates::{minimal, relevant};
use grimoire_abstraction::code::Tables;
use grimoire_abstraction::def::{Def, Library};
use grimoire_abstraction::equiv::{classes, equivalent};
use grimoire_abstraction::node::Node;
use grimoire_abstraction::search::status_of;
use grimoire_abstraction::select::greedy_description;
use grimoire_gr04_harness::{CTX, Task, environment, history_entities, history_w1};

pub use engine::{Gate, Mode, Outcome, Problem, Sig, Work};

pub fn mask(worlds: usize) -> u64 {
    if worlds >= 64 { u64::MAX } else { (1u64 << worlds) - 1 }
}

/// The learner's view of a task as signatures: atom behaviour and the target's observed behaviour.
pub fn problem(task: &Task) -> Problem<'_> {
    let m = mask(task.worlds.len());
    let atoms = task
        .universe
        .atoms(0)
        .iter()
        .map(|a| {
            let key = a.encode();
            let (pos, neg) = task.ground_status(&key);
            (key, Sig::from_status(pos, neg, m))
        })
        .collect();
    let mut want = (0u64, 0u64);
    for (w, s) in task.observed.iter().enumerate() {
        want.0 |= u64::from(s.pos) << w;
        want.1 |= u64::from(s.neg) << w;
    }
    Problem { universe: &task.universe, target: Sig::from_status(want.0, want.1, m), mask: m, atoms }
}

pub struct History {
    pub programs: Vec<Node>,
    pub tables: Tables,
    pub signatures: BTreeMap<String, String>,
    /// Least-general definitions found in the history, as GR-04 computes them.
    pub candidates: Vec<Def>,
}

pub fn history(seed: u64) -> History {
    let names = history_entities();
    let env = environment(&names, &names, &[CTX.to_string()]);
    let programs: Vec<Node> = history_w1(seed, 6).iter().map(|p| env.canonicalize(p)).collect();
    let tables = Tables::from_programs(&programs, env.registry.snapshot(env.generation).expect("snapshot"), CTX);
    let candidates = relevant(&minimal(&programs, &env.signatures).defs, &programs);
    History { programs, tables, signatures: env.signatures.clone(), candidates }
}

/// The GR-04 primary arm's library: greedy description selection of `k` definitions.
pub fn acquire(h: &History, k: usize) -> Library {
    greedy_description(&h.programs, &h.candidates, k, &h.tables, &h.signatures).library
}

/// Every subset of `library`, indexed by bit mask over its definition order.
pub fn portfolios(library: &Library) -> Vec<Library> {
    let ids: Vec<String> = library.defs().iter().map(|d| d.id.clone()).collect();
    (0..1u32 << ids.len())
        .map(|bits| {
            library.subset(|d| ids.iter().position(|i| *i == d.id).is_some_and(|at| bits & (1 << at) != 0))
        })
        .collect()
}

/// How a set of survivors reads against the hidden program (scoring only).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Verdict {
    pub classes: usize,
    pub holds_target: bool,
    pub correct: bool,
}

pub fn verdict(task: &Task, survivors: &[String]) -> Verdict {
    let nodes: Vec<Node> = survivors.iter().map(|s| parse(task, s)).collect();
    if nodes.is_empty() {
        return Verdict { classes: 0, holds_target: false, correct: false };
    }
    let (reps, _) = classes(&nodes, &task.env.domains);
    let holds_target = reps.iter().any(|c| equivalent(c, &task.hidden, &task.env.domains).equal);
    Verdict { classes: reps.len(), holds_target, correct: reps.len() == 1 && holds_target }
}

/// Canonical program text back to a tree, through the kernel.
pub fn parse(task: &Task, text: &str) -> Node {
    task.env.parse(text)
}

/// Asks K0 for the program's status in every world; returns whether it matches and the steps spent.
pub fn kernel_confirms(task: &Task, text: &str) -> (bool, u64) {
    let source = parse(task, text).source();
    let view = task.view();
    let mut steps = 0;
    for w in 0..task.worlds.len() {
        let (s, n) = status_of(&view, w, &source).expect("admitted program");
        steps += n;
        if s != task.observed[w] {
            return (false, steps);
        }
    }
    (true, steps)
}
