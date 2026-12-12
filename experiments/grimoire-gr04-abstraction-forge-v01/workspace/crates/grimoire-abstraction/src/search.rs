//! Enumeration of the universe in minimum component cost under a library, evaluation through the
//! kernel's `ask`, complete-level stopping, and fixed recruitment policies.

use std::collections::{HashMap, HashSet};

use grimoire_k0::algebra::Status;
use grimoire_k0::eval::{Completion, ask};
use grimoire_k0::ident::DEFAULT_BUDGET;
use grimoire_k0::registry::Registry;
use grimoire_k0::store::Store;
use grimoire_k0::types::Type;

use crate::def::Library;
use crate::equiv::{Domains, classes};
use crate::node::{Node, T};
use crate::universe::Universe;

/// What the learner sees of a task. It does not contain the hidden program.
pub struct View<'a> {
    pub registry: &'a Registry,
    pub store: &'a Store,
    pub generation: u64,
    /// Context names, one per evidence world.
    pub worlds: &'a [String],
    pub observed: &'a [Status],
    pub universe: &'a Universe,
    pub domains: &'a Domains,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Outcome {
    MinimalConsistent,
    MinimalAmbiguous,
    Incomplete,
    Exhausted,
}

impl Outcome {
    pub fn name(self) -> &'static str {
        match self {
            Outcome::MinimalConsistent => "MINIMAL_CONSISTENT",
            Outcome::MinimalAmbiguous => "MINIMAL_AMBIGUOUS",
            Outcome::Incomplete => "INCOMPLETE",
            Outcome::Exhausted => "EXHAUSTED",
        }
    }
}

#[derive(Debug, Clone)]
pub struct Report {
    pub outcome: Outcome,
    pub level: Option<usize>,
    /// Every consistent program at the minimum level.
    pub survivors: Vec<Node>,
    /// One representative per semantic class of the survivors.
    pub classes: Vec<Node>,
    pub classes_sampled: bool,
    /// Compositions produced, including duplicates and rejected instances.
    pub generated: u64,
    /// Distinct programs admitted, open ones included.
    pub admitted: u64,
    /// Distinct closed candidates evaluated through the end of the stopping level.
    pub evaluated: u64,
    /// Expected number evaluated up to the first consistent one under uniform order in its level.
    pub expected_first_rank: f64,
    pub k0_steps: u64,
    pub expansions: u64,
    pub degenerate: u64,
    /// Distinct closed candidates per cost level, from cost 1.
    pub level_counts: Vec<u64>,
}

#[derive(Clone)]
enum Shape {
    Atom(Node),
    Not(usize),
    And(Vec<usize>),
    Or(Vec<usize>),
    Quant(bool, String, usize),
}

struct Entry {
    text: String,
    shape: Shape,
    size: usize,
    /// Bit `i` set when de Bruijn index `i` is used.
    free: u32,
    /// Set once the program has been reached at its minimum cost.
    placed: bool,
}

/// Programs under `depth` binders. One entry per canonical text, whether or not yet placed.
#[derive(Default)]
struct Scope {
    index: HashMap<String, usize>,
    /// `levels[c]` holds entry ids whose minimum cost is `c`.
    levels: Vec<Vec<usize>>,
    /// Entry ids whose minimum encoding is an inline `AND` or `OR`.
    inline: HashSet<usize>,
}

pub struct Enumerator<'a> {
    universe: &'a Universe,
    library: &'a Library,
    entries: Vec<Entry>,
    scopes: Vec<Scope>,
    pub generated: u64,
    pub admitted: u64,
    pub expansions: u64,
    pub degenerate: u64,
    cap: u64,
    pub capped: bool,
}

impl<'a> Enumerator<'a> {
    pub fn new(universe: &'a Universe, library: &'a Library, cap: u64) -> Self {
        let depth = if universe.domains.is_empty() { 0 } else { universe.max_quantifiers };
        let mut scopes: Vec<Scope> = (0..=depth).map(|_| Scope::default()).collect();
        for s in &mut scopes {
            s.levels = vec![Vec::new(); universe.max_size + 1];
        }
        Enumerator {
            universe,
            library,
            entries: Vec::new(),
            scopes,
            generated: 0,
            admitted: 0,
            expansions: 0,
            degenerate: 0,
            cap,
            capped: false,
        }
    }

    fn intern(&mut self, d: usize, text: String, shape: Shape, size: usize, free: u32) -> usize {
        if let Some(id) = self.scopes[d].index.get(&text) {
            return *id;
        }
        let id = self.entries.len();
        self.scopes[d].index.insert(text.clone(), id);
        self.entries.push(Entry { text, shape, size, free, placed: false });
        id
    }

    /// Records that `id` is reachable at cost `c`, unless a lower cost already reached it.
    fn place(&mut self, d: usize, c: usize, id: usize) -> bool {
        if self.entries[id].placed {
            return false;
        }
        self.entries[id].placed = true;
        self.scopes[d].levels[c].push(id);
        self.admitted += 1;
        if self.admitted >= self.cap {
            self.capped = true;
        }
        true
    }

    fn is_placed(&self, d: usize, text: &str) -> bool {
        self.scopes[d].index.get(text).is_some_and(|id| self.entries[*id].placed)
    }

    pub fn node(&self, id: usize, d: usize) -> Node {
        match &self.entries[id].shape {
            Shape::Atom(n) => n.clone(),
            Shape::Not(c) => Node::Not(Box::new(self.node(*c, d))),
            Shape::And(o) => Node::And(o.iter().map(|c| self.node(*c, d)).collect()),
            Shape::Or(o) => Node::Or(o.iter().map(|c| self.node(*c, d)).collect()),
            Shape::Quant(forall, domain, c) => Node::Quant {
                forall: *forall,
                domain: domain.clone(),
                var_ty: Type::Entity,
                body: Box::new(self.node(*c, d + 1)),
            },
        }
    }

    /// Interns an expanded application and its subterms, checking universe membership. Subterms get
    /// no level here: they keep their own minimum costs and are placed when composed.
    fn build(&mut self, n: &Node, d: usize) -> Option<usize> {
        let text = n.encode();
        if let Some(id) = self.scopes[d].index.get(&text) {
            return Some(*id);
        }
        let (shape, size, free) = match n {
            Node::Rel { .. } => {
                if !self.universe.admits_atom(n, d) {
                    return None;
                }
                (Shape::Atom(n.clone()), 1, atom_free(n))
            }
            Node::Not(q) => {
                if !self.universe.negation || !matches!(**q, Node::Rel { .. }) {
                    return None;
                }
                let child = self.build(q, d)?;
                (Shape::Not(child), 2, self.entries[child].free)
            }
            Node::And(o) | Node::Or(o) => {
                let conj = matches!(n, Node::And(_));
                let allowed = if conj { self.universe.and } else { self.universe.or };
                if !allowed || o.len() > self.universe.max_operands {
                    return None;
                }
                let ops = o.iter().map(|x| self.build(x, d)).collect::<Option<Vec<_>>>()?;
                let size = 1 + ops.iter().map(|i| self.entries[*i].size).sum::<usize>();
                let free = ops.iter().fold(0, |f, i| f | self.entries[*i].free);
                (if conj { Shape::And(ops) } else { Shape::Or(ops) }, size, free)
            }
            Node::Quant { forall, domain, body, .. } => {
                if d + 1 >= self.scopes.len() || !self.universe.domains.contains(domain) {
                    return None;
                }
                let child = self.build(body, d + 1)?;
                let (size, free) = (self.entries[child].size + 1, self.entries[child].free);
                if free & 1 == 0 {
                    return None;
                }
                (Shape::Quant(*forall, domain.clone(), child), size, free >> 1)
            }
            _ => return None,
        };
        if size > self.universe.max_size {
            return None;
        }
        Some(self.intern(d, text, shape, size, free))
    }

    fn compose(&mut self, d: usize, c: usize) {
        if c == 1 {
            for atom in self.universe.atoms(d) {
                self.generated += 1;
                if self.universe.max_size >= 1 {
                    let free = atom_free(&atom);
                    let id = self.intern(d, atom.encode(), Shape::Atom(atom), 1, free);
                    self.place(d, 1, id);
                }
            }
            self.calls(d);
            return;
        }
        if c == 2 && self.universe.negation && self.universe.max_size >= 2 {
            for id in self.scopes[d].levels[1].clone() {
                if !matches!(self.entries[id].shape, Shape::Atom(_)) {
                    continue;
                }
                self.generated += 1;
                let text = format!("(not {})", self.entries[id].text);
                let free = self.entries[id].free;
                let n = self.intern(d, text, Shape::Not(id), 2, free);
                self.place(d, 2, n);
            }
        }
        if d + 1 < self.scopes.len() {
            let bodies = self.scopes[d + 1].levels[c - 1].clone();
            for forall in [false, true] {
                for domain in &self.universe.domains {
                    for &body in &bodies {
                        let e = &self.entries[body];
                        if e.free & 1 == 0 || e.size + 1 > self.universe.max_size {
                            continue;
                        }
                        self.generated += 1;
                        let (size, free) = (e.size + 1, e.free >> 1);
                        let text = format!(
                            "({} {domain} {})",
                            if forall { "forall" } else { "exists" },
                            e.text
                        );
                        let n = self.intern(d, text, Shape::Quant(forall, domain.clone(), body), size, free);
                        self.place(d, c, n);
                        if self.capped {
                            return;
                        }
                    }
                }
            }
        }
        for conj in [true, false] {
            if (conj && self.universe.and) || (!conj && self.universe.or) {
                // Children are chosen in increasing position within the concatenated lower levels.
                // An inline child of the same connective is never a minimum-cost encoding.
                let scope = &self.scopes[d];
                let entries = &self.entries;
                let pool: Vec<(usize, usize)> = (1..c.saturating_sub(1))
                    .flat_map(|cost| scope.levels[cost].iter().map(move |id| (*id, cost)))
                    .filter(|(id, _)| {
                        let same = match entries[*id].shape {
                            Shape::And(_) => conj,
                            Shape::Or(_) => !conj,
                            _ => false,
                        };
                        !(same && scope.inline.contains(id))
                    })
                    .collect();
                let mut chosen = Vec::new();
                self.combine(d, c, conj, &pool, 0, c - 1, &mut chosen);
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn combine(
        &mut self,
        d: usize,
        c: usize,
        conj: bool,
        pool: &[(usize, usize)],
        from: usize,
        left: usize,
        chosen: &mut Vec<usize>,
    ) {
        if left == 0 {
            if chosen.len() >= 2 {
                self.emit(d, c, conj, chosen);
            }
            return;
        }
        for i in from..pool.len() {
            let (id, cost) = pool[i];
            // The pool is in cost order, so no later child fits either.
            if cost > left || self.capped || chosen.len() >= self.universe.max_operands {
                break;
            }
            chosen.push(id);
            self.combine(d, c, conj, pool, i + 1, left - cost, chosen);
            chosen.pop();
        }
    }

    fn emit(&mut self, d: usize, c: usize, conj: bool, chosen: &[usize]) {
        self.generated += 1;
        let mut ops: Vec<usize> = Vec::with_capacity(8);
        for &id in chosen {
            match &self.entries[id].shape {
                Shape::And(o) if conj => ops.extend_from_slice(o),
                Shape::Or(o) if !conj => ops.extend_from_slice(o),
                _ => ops.push(id),
            }
        }
        ops.sort_by(|a, b| self.entries[*a].text.cmp(&self.entries[*b].text));
        ops.dedup();
        if ops.len() < 2 || ops.len() > self.universe.max_operands {
            return;
        }
        let size = 1 + ops.iter().map(|i| self.entries[*i].size).sum::<usize>();
        if size > self.universe.max_size {
            return;
        }
        let mut text = String::from(if conj { "(and" } else { "(or" });
        for &i in &ops {
            text.push(' ');
            text.push_str(&self.entries[i].text);
        }
        text.push(')');
        if self.is_placed(d, &text) {
            return;
        }
        let free = ops.iter().fold(0, |f, i| f | self.entries[*i].free);
        let shape = if conj { Shape::And(ops) } else { Shape::Or(ops) };
        let id = self.intern(d, text, shape, size, free);
        self.place(d, c, id);
        self.scopes[d].inline.insert(id);
    }

    /// Applications cost one component whatever their expansion contains.
    fn calls(&mut self, d: usize) {
        let library = self.library;
        for def in library.defs() {
            for args in self.universe.tuples(&def.params, d) {
                self.generated += 1;
                self.expansions += 1;
                let Ok(n) = library.instantiate(&def.id, &args) else {
                    self.degenerate += 1;
                    continue;
                };
                if n.cost() <= self.universe.max_size {
                    if let Some(id) = self.build(&n, d) {
                        self.place(d, 1, id);
                    }
                }
                if self.capped {
                    return;
                }
            }
        }
    }

    /// Composes every program of minimum cost `c`.
    pub fn level(&mut self, c: usize) {
        for d in (0..self.scopes.len()).rev() {
            if !self.capped {
                self.compose(d, c);
            }
        }
    }

    pub fn closed_at(&self, c: usize) -> &[usize] {
        &self.scopes[0].levels[c]
    }
}

fn atom_free(n: &Node) -> u32 {
    let mut f = 0;
    n.visit_terms(0, &mut |_, t| {
        if let T::Var(i, _) = t {
            f |= 1 << i;
        }
    });
    f
}

/// Distinct closed programs with minimum cost at most `c`, for `c` from 1 to `upto`.
pub fn cumulative_counts(universe: &Universe, library: &Library, upto: usize) -> Vec<u64> {
    let mut e = Enumerator::new(universe, library, u64::MAX);
    let mut total = 0;
    (1..=upto.min(universe.max_size))
        .map(|c| {
            e.level(c);
            total += e.closed_at(c).len() as u64;
            total
        })
        .collect()
}

pub fn status_of(view: &View, world: usize, source: &str) -> Result<(Status, u64), grimoire_k0::Error> {
    let r = ask(
        view.registry,
        view.store,
        &view.worlds[world],
        view.generation,
        DEFAULT_BUDGET,
        source,
        "gr04",
    )?;
    match r.completion {
        Completion::Complete(s) => Ok((s, r.steps)),
        Completion::Incomplete(_) => Ok((Status::UNKNOWN, r.steps)),
    }
}

/// Searches by increasing minimum cost and finishes the level of the first consistent program.
/// `budget` bounds distinct admitted programs.
pub fn search(view: &View, library: &Library, budget: u64) -> Report {
    let mut e = Enumerator::new(view.universe, library, budget);
    let mut report = Report {
        outcome: Outcome::Exhausted,
        level: None,
        survivors: Vec::new(),
        classes: Vec::new(),
        classes_sampled: false,
        generated: 0,
        admitted: 0,
        evaluated: 0,
        expected_first_rank: 0.0,
        k0_steps: 0,
        expansions: 0,
        degenerate: 0,
        level_counts: Vec::new(),
    };
    for c in 1..=view.universe.max_size {
        e.level(c);
        if e.capped {
            report.outcome = Outcome::Incomplete;
            break;
        }
        let ids = e.closed_at(c).to_vec();
        for id in &ids {
            let node = e.node(*id, 0);
            let source = node.source();
            let mut consistent = true;
            for w in 0..view.worlds.len() {
                let (s, steps) = status_of(view, w, &source).expect("enumerated programs are valid");
                report.k0_steps += steps;
                if s != view.observed[w] {
                    consistent = false;
                    break;
                }
            }
            if consistent {
                report.survivors.push(node);
            }
        }
        let n = ids.len() as u64;
        report.level_counts.push(n);
        report.evaluated += n;
        if !report.survivors.is_empty() {
            report.level = Some(c);
            report.expected_first_rank = (report.evaluated - n) as f64
                + (n + 1) as f64 / (report.survivors.len() + 1) as f64;
            let (reps, sampled) = classes(&report.survivors, view.domains);
            report.outcome = if reps.len() == 1 {
                Outcome::MinimalConsistent
            } else {
                Outcome::MinimalAmbiguous
            };
            report.classes = reps;
            report.classes_sampled = sampled;
            break;
        }
    }
    report.generated = e.generated;
    report.admitted = e.admitted;
    report.expansions = e.expansions;
    report.degenerate = e.degenerate;
    report
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Policy {
    None,
    All,
    /// Definitions whose predicates and constants are all declared by the task.
    Declared,
    /// Diagnostic upper bound: identifiers chosen with knowledge of the target.
    Oracle(Vec<String>),
}

/// Fixed recruitment. It reads the view and the library only.
pub fn recruit(view: &View, library: &Library, policy: &Policy) -> Library {
    library.subset(|d| match policy {
        Policy::None => false,
        Policy::All => true,
        Policy::Declared => declared(&d.body, view.universe),
        Policy::Oracle(ids) => ids.contains(&d.id),
    })
}

fn declared(n: &Node, u: &Universe) -> bool {
    let mut ok = declared_preds(n, u);
    n.visit_terms(0, &mut |_, t| {
        if matches!(t, T::Ref(_) | T::Lit(_)) {
            ok &= u.terms.contains(t);
        }
    });
    ok
}

fn declared_preds(n: &Node, u: &Universe) -> bool {
    match n {
        Node::Rel { pred, .. } => u.preds.iter().any(|p| p.0 == *pred),
        _ => n.children().iter().all(|c| declared_preds(c, u)),
    }
}
