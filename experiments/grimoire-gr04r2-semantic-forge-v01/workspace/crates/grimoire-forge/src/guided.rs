//! GR-04R's goal-directed and lazy search with one added, exact pruning rule.
//!
//! Without a guide this returns what `grimoire_gr04r::engine::search` returns in `Mode::Goal` or
//! `Mode::Lazy` (tests/parity.rs). With a guide it returns the same programs at the same level while
//! building fewer of them: a consistent program's literals contain one of the minimal covers of
//! `support`, and its expanded size bounds how much literal weight it can hold. So an operand is
//! dropped when what it already holds plus what a cover still needs cannot fit.

use std::collections::{HashMap, HashSet};
use std::time::Instant;

use grimoire_abstraction::def::Library;
use grimoire_abstraction::node::{Node, T};
use grimoire_gr04r::engine::Gate;
use grimoire_gr04r::{Problem, Sig};

use crate::support::{Covers, Literals, Lits, covers};

/// The first level at which the guide is computed; below it the search is cheaper than the guide.
pub const GUIDE_FROM: usize = 6;
/// Search-node limit of the cover search; a truncated cover list is not used.
pub const COVER_NODES: u64 = 200_000;
/// Partial combinations are checked against the covers only when there are few of them.
const PARTIAL_CHECK: usize = 32;
/// As GR-04R: the primitive levels searched first, and the bounded library attempt.
pub const PRIMITIVE_FIRST: usize = 4;
pub const PROBE: usize = 3;

#[derive(Debug, Clone, Default)]
pub struct Work {
    pub constructed: u64,
    pub sig_ops: u64,
    pub calls_distinct: u64,
    /// Operands and calls dropped by the guide.
    pub unviable: u64,
    pub cover_nodes: u64,
    pub cover_us: f64,
    pub minimal_covers: u64,
}

impl Work {
    pub(crate) fn add(&mut self, o: &Work) {
        self.constructed += o.constructed;
        self.sig_ops += o.sig_ops;
        self.calls_distinct += o.calls_distinct;
        self.unviable += o.unviable;
        self.cover_nodes += o.cover_nodes;
        self.cover_us += o.cover_us;
        self.minimal_covers += o.minimal_covers;
    }
}

#[derive(Debug, Clone)]
pub struct Outcome {
    pub level: Option<usize>,
    /// Canonical texts of every consistent program at the minimum cost, sorted.
    pub survivors: Vec<String>,
    pub incomplete: bool,
    /// The guide showed that no program within the size bound is consistent.
    pub obstructed: bool,
    pub work: Work,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Kind {
    Atom,
    Not,
    And,
    Or,
}

struct Entry {
    text: String,
    kind: Kind,
    ops: Vec<u32>,
    size: usize,
    sig: Sig,
    lits: Lits,
    placed: bool,
    /// Minimum encoding is an inline connective (not an application).
    inline: bool,
}

#[derive(Clone, Copy)]
struct Item {
    id: u32,
    cost: usize,
    sig: Sig,
    lits: Lits,
}

struct Engine<'a> {
    pb: &'a Problem<'a>,
    lits: Literals,
    atom_at: HashMap<String, usize>,
    entries: Vec<Entry>,
    index: HashMap<String, u32>,
    levels: Vec<Vec<u32>>,
    work: Work,
    cap: u64,
    capped: bool,
    deferred: Vec<(String, Vec<usize>)>,
    guide: Option<Covers>,
    /// Largest program still wanted: the universe's bound, or less once an answer of that size is held.
    max: usize,
    invocation: Invocation,
}

impl<'a> Engine<'a> {
    fn new(pb: &'a Problem<'a>, cap: u64) -> Self {
        let lits = Literals::new(pb);
        let atom_at = lits.atoms.iter().enumerate().map(|(i, a)| (a.clone(), i)).collect();
        Engine {
            pb,
            lits,
            atom_at,
            entries: Vec::new(),
            index: HashMap::new(),
            levels: vec![Vec::new(); pb.universe.max_size + 1],
            work: Work::default(),
            cap,
            capped: false,
            deferred: Vec::new(),
            guide: None,
            max: pb.universe.max_size,
            invocation: Invocation::Full,
        }
    }

    fn compute_guide(&mut self) {
        let started = Instant::now();
        let c = covers(self.pb, &self.lits, self.max - 1, COVER_NODES);
        self.work.cover_us += started.elapsed().as_secs_f64() * 1e6;
        self.work.cover_nodes += c.nodes;
        self.work.minimal_covers += c.minimal.len() as u64;
        if !c.truncated {
            self.guide = Some(c);
        }
    }

    /// Whether a program holding `lits` in `size` inline components can be an operand, under a
    /// connective (`same`: its own), of a consistent program of at most `largest` components.
    fn viable(&self, lits: Lits, size: usize, same: bool, largest: usize) -> bool {
        let Some(g) = &self.guide else { return true };
        let Some(missing) = g.missing(lits) else { return false };
        // Another operand and, unless it flattens into the parent, the parent's own component.
        size + missing.max(usize::from(!same)) + usize::from(!same) <= largest
    }

    fn intern(&mut self, text: String, kind: Kind, ops: Vec<u32>, size: usize, sig: Sig, lits: Lits) -> u32 {
        if let Some(id) = self.index.get(&text) {
            return *id;
        }
        let id = self.entries.len() as u32;
        self.index.insert(text.clone(), id);
        self.entries.push(Entry { text, kind, ops, size, sig, lits, placed: false, inline: false });
        self.work.constructed += 1;
        if self.work.constructed >= self.cap {
            self.capped = true;
        }
        id
    }

    fn place(&mut self, c: usize, id: u32) -> bool {
        if self.entries[id as usize].placed {
            return false;
        }
        self.entries[id as usize].placed = true;
        self.levels[c].push(id);
        true
    }

    /// Interns an expanded application and its subterms under the universe's admission rules.
    fn build(&mut self, n: &Node) -> Option<u32> {
        let text = n.encode();
        if let Some(id) = self.index.get(&text) {
            return Some(*id);
        }
        let u = self.pb.universe;
        let (kind, ops, size, sig, lits) = match n {
            Node::Rel { .. } => {
                let sig = *self.pb.atoms.get(&text)?;
                (Kind::Atom, vec![], 1, sig, Lits::single(2 * self.atom_at[&text]))
            }
            Node::Not(q) => {
                if !u.negation || !matches!(**q, Node::Rel { .. }) {
                    return None;
                }
                let c = self.build(q)?;
                let s = self.entries[c as usize].sig.not(self.pb.mask);
                let l = Lits::single(2 * self.atom_at[&self.entries[c as usize].text] + 1);
                (Kind::Not, vec![c], 2, s, l)
            }
            Node::And(o) | Node::Or(o) => {
                let conj = matches!(n, Node::And(_));
                if !(if conj { u.and } else { u.or }) || o.len() > u.max_operands {
                    return None;
                }
                let ids = o.iter().map(|x| self.build(x)).collect::<Option<Vec<_>>>()?;
                let size = 1 + ids.iter().map(|&i| self.entries[i as usize].size).sum::<usize>();
                let (sig, lits) = self.fold(conj, &ids);
                (if conj { Kind::And } else { Kind::Or }, ids, size, sig, lits)
            }
            _ => return None,
        };
        if size > u.max_size {
            return None;
        }
        Some(self.intern(text, kind, ops, size, sig, lits))
    }

    fn fold(&self, conj: bool, ids: &[u32]) -> (Sig, Lits) {
        let mut it = ids.iter().map(|&i| &self.entries[i as usize]);
        let first = it.next().expect("operand");
        it.fold((first.sig, first.lits), |(s, l), e| {
            (if conj { s.and(e.sig) } else { s.or(e.sig) }, l.union(e.lits))
        })
    }

    fn atoms(&mut self) {
        for atom in self.pb.universe.atoms(0) {
            let text = atom.encode();
            let sig = self.pb.atoms[&text];
            let lits = Lits::single(2 * self.atom_at[&text]);
            let id = self.intern(text, Kind::Atom, vec![], 1, sig, lits);
            self.place(1, id);
        }
    }

    /// Cost 1 as GR-04R's goal search: atoms, then every admitted application passing the gate.
    fn base(&mut self, library: &Library, gate: Gate) {
        self.atoms();
        let t = self.pb.target;
        for def in library.defs() {
            for args in self.pb.universe.tuples(&def.params, 0) {
                let Ok(n) = library.instantiate(&def.id, &args) else { continue };
                if n.cost() > self.pb.universe.max_size {
                    continue;
                }
                let Some(id) = self.build(&n) else { continue };
                let s = self.entries[id as usize].sig;
                if passes(gate, s, t) && self.place(1, id) {
                    self.work.calls_distinct += 1;
                }
            }
        }
    }

    /// Cost 1 as GR-04R's lazy search: a call's signature and literals are read from the definition
    /// body, and the call is expanded only when it can be used.
    fn base_lazy(&mut self, library: &Library, gate: Gate) {
        self.atoms();
        if library.defs().is_empty() {
            return;
        }
        let table = AtomTable::new(self.pb, &self.atom_at);
        let t = self.pb.target;
        let n_terms = self.pb.universe.terms.len();
        let demanded = match self.invocation {
            Invocation::Demand => Some(self.demanded_terms()),
            _ => None,
        };
        let mut bound = Vec::new();
        for def in library.defs() {
            let Some(code) = table.compile(&def.body) else { continue };
            let arity = def.params.len();
            let total = n_terms.pow(arity as u32);
            let budget = self.invocation.budget(arity);
            let mut admitted = 0u64;
            for k in 0..total {
                bound.clear();
                bound.resize(arity, 0);
                let mut rest = k;
                for slot in bound.iter_mut().rev() {
                    *slot = rest % n_terms;
                    rest /= n_terms;
                }
                if let Some(d) = &demanded {
                    if bound.iter().any(|&i| !d[i]) {
                        continue;
                    }
                }
                let Some(sig) = table.eval(&code, &bound, self.pb.mask, &mut self.work.sig_ops) else { continue };
                if !passes(gate, sig, t) {
                    continue;
                }
                if sig.covers(t) || t.covers(sig) {
                    if admitted == budget {
                        break;
                    }
                    admitted += 1;
                    self.invoke(library, &def.id, &bound);
                } else {
                    self.deferred.push((def.id.clone(), bound.clone()));
                }
            }
        }
    }

    /// Terms that occur in some atom with evidence on this task: the entities a demanded binding may use.
    fn demanded_terms(&self) -> Vec<bool> {
        let mut d = vec![false; self.pb.universe.terms.len()];
        for atom in self.pb.universe.atoms(0) {
            if let Node::Rel { args, .. } = &atom {
                let s = self.pb.atoms[&atom.encode()];
                if s.p != 0 || s.q != 0 {
                    for (_, t) in args {
                        if let Some(i) = self.pb.universe.terms.iter().position(|x| x == t) {
                            d[i] = true;
                        }
                    }
                }
            }
        }
        d
    }

    fn invoke(&mut self, library: &Library, def: &str, bound: &[usize]) {
        let args: Vec<T> = bound.iter().map(|&i| self.pb.universe.terms[i].clone()).collect();
        let Ok(n) = library.instantiate(def, &args) else { return };
        if n.cost() > self.pb.universe.max_size {
            return;
        }
        if let Some(g) = &self.guide {
            // A call no program could use is not expanded into the table.
            let mut held = Lits::default();
            node_lits(&n, false, &self.atom_at, &mut held);
            let size = n.cost();
            if g.missing(held).is_none_or(|m| m > 0 && size + m + 1 > self.pb.universe.max_size) {
                self.work.unviable += 1;
                return;
            }
        }
        if let Some(id) = self.build(&n) {
            if self.place(1, id) {
                self.work.calls_distinct += 1;
            }
        }
    }

    fn negations(&mut self) {
        if !self.pb.universe.negation || self.max < 2 {
            return;
        }
        for id in self.levels[1].clone() {
            let e = &self.entries[id as usize];
            if e.kind != Kind::Atom {
                continue;
            }
            let (text, sig) = (format!("(not {})", e.text), e.sig.not(self.pb.mask));
            let lits = Lits::single(2 * self.atom_at[&e.text] + 1);
            self.work.sig_ops += 1;
            let n = self.intern(text, Kind::Not, vec![id], 2, sig, lits);
            self.place(2, n);
        }
    }

    /// Flattens, orders and admits one combination.
    fn admit(&mut self, conj: bool, chosen: &[u32]) -> Option<u32> {
        let mut ops: Vec<u32> = Vec::with_capacity(8);
        for &id in chosen {
            let e = &self.entries[id as usize];
            if (conj && e.kind == Kind::And) || (!conj && e.kind == Kind::Or) {
                ops.extend_from_slice(&e.ops);
            } else {
                ops.push(id);
            }
        }
        ops.sort_by(|a, b| self.entries[*a as usize].text.cmp(&self.entries[*b as usize].text));
        ops.dedup();
        let u = self.pb.universe;
        if ops.len() < 2 || ops.len() > u.max_operands {
            return None;
        }
        let size = 1 + ops.iter().map(|&i| self.entries[i as usize].size).sum::<usize>();
        if size > self.max {
            return None;
        }
        let mut text = String::from(if conj { "(and" } else { "(or" });
        for &i in &ops {
            text.push(' ');
            text.push_str(&self.entries[i as usize].text);
        }
        text.push(')');
        if let Some(&id) = self.index.get(&text) {
            return Some(id);
        }
        let (sig, lits) = self.fold(conj, &ops);
        Some(self.intern(text, if conj { Kind::And } else { Kind::Or }, ops, size, sig, lits))
    }

    /// Operands of cost below `c - 1`, excluding inline children of the same connective.
    fn pool(&mut self, c: usize, conj: bool, largest: usize, keep: impl Fn(Sig) -> bool) -> Vec<Item> {
        let mut out = Vec::new();
        let mut dropped = 0;
        for cost in 1..c.saturating_sub(1) {
            for &id in &self.levels[cost] {
                let e = &self.entries[id as usize];
                let same = (conj && e.kind == Kind::And) || (!conj && e.kind == Kind::Or);
                if (same && e.inline) || !keep(e.sig) {
                    continue;
                }
                if self.viable(e.lits, e.size, same, largest) {
                    out.push(Item { id, cost, sig: e.sig, lits: e.lits });
                } else {
                    dropped += 1;
                }
            }
        }
        self.work.unviable += dropped;
        out
    }

    /// Calls `leaf` for every set of 2 to `max_operands` pool members whose costs sum to `left`.
    /// `inline` says that costs are expanded sizes, which holds without a library.
    #[allow(clippy::too_many_arguments)]
    fn combine(
        &mut self,
        conj: bool,
        pool: &[Item],
        from: usize,
        left: usize,
        acc: Option<(Sig, Lits)>,
        chosen: &mut Vec<u32>,
        inline: bool,
        leaf: &mut impl FnMut(&mut Self, &[u32], Sig, Lits),
    ) {
        if left == 0 {
            if chosen.len() >= 2 {
                let (sig, lits) = acc.expect("two operands");
                leaf(self, chosen, sig, lits);
            }
            return;
        }
        for i in from..pool.len() {
            let item = pool[i];
            if item.cost > left || self.capped || chosen.len() >= self.pb.universe.max_operands {
                break;
            }
            let next = match acc {
                None => (item.sig, item.lits),
                Some((s, l)) => {
                    self.work.sig_ops += 1;
                    (if conj { s.and(item.sig) } else { s.or(item.sig) }, l.union(item.lits))
                }
            };
            let rest = left - item.cost;
            if inline && rest > 0 {
                if let Some(g) = &self.guide {
                    // The operands still to come hold at most `rest` of literal weight.
                    if g.minimal.len() <= PARTIAL_CHECK && g.missing(next.1).is_none_or(|m| m > rest) {
                        continue;
                    }
                }
            }
            chosen.push(item.id);
            self.combine(conj, pool, i + 1, rest, Some(next), chosen, inline, leaf);
            chosen.pop();
        }
    }

    fn connectives(&self) -> impl Iterator<Item = bool> {
        let u = self.pb.universe;
        [(true, u.and), (false, u.or)].into_iter().filter(|x| x.1).map(|x| x.0)
    }

    /// All programs of minimum cost `c >= 3` that can still take part in a solution.
    fn compose(&mut self, c: usize, demanded: bool, library: bool) {
        // These entries serve every later level, so they are bounded by the largest program.
        let largest = self.max;
        for conj in self.connectives().collect::<Vec<_>>() {
            let pool = self.pool(c, conj, largest, |_| true);
            let t = self.pb.target;
            self.combine(conj, &pool, 0, c - 1, None, &mut Vec::new(), false, &mut |e, ids, sig, lits| {
                if demanded && !(if conj { t.covers(sig) } else { sig.covers(t) }) {
                    return;
                }
                // Refused before its text is built. Under a library, flattening can make a program
                // smaller than its cost, so only what its literals weigh is certain.
                let size = if library { lits.weight() + 1 } else { c };
                if !e.viable(lits, size, false, largest) {
                    e.work.unviable += 1;
                    return;
                }
                if let Some(id) = e.admit(conj, ids) {
                    if e.place(c, id) {
                        e.entries[id as usize].inline = true;
                    }
                }
            });
        }
    }

    /// Programs of cost `c >= 3` whose signature is the target.
    fn compose_demanded(&mut self, c: usize, library: bool) -> Vec<u32> {
        let t = self.pb.target;
        let largest = if library { self.max } else { c };
        let mut found = Vec::new();
        let mut seen = HashSet::new();
        for conj in self.connectives().collect::<Vec<_>>() {
            let pool = self.pool(c, conj, largest, |s| if conj { s.covers(t) } else { t.covers(s) });
            self.combine(conj, &pool, 0, c - 1, None, &mut Vec::new(), !library, &mut |e, ids, sig, _| {
                if sig == t {
                    if let Some(id) = e.admit(conj, ids) {
                        if !e.entries[id as usize].placed && seen.insert(id) {
                            found.push(id);
                        }
                    }
                }
            });
        }
        found
    }
}

/// One program of cost 1 under a library: an atom, or an admitted application.
#[derive(Debug, Clone)]
pub struct CostOne {
    pub hash: u64,
    /// `Some(true)` for a conjunction, `Some(false)` for a disjunction.
    pub connective: Option<bool>,
    pub size: usize,
    pub sig: Sig,
    /// The operands this contributes when combined under its own connective, with their sizes.
    pub operands: Vec<(u64, usize)>,
    /// Its meaning as minimal sets of literals (`2 * atom`, plus 1 when negated). Without
    /// quantifiers two programs are equivalent exactly when these are equal.
    pub meaning: Vec<Vec<u16>>,
}

/// Keeps only the minimal sets, in order.
pub fn minimal_sets(mut sets: Vec<Vec<u16>>) -> Vec<Vec<u16>> {
    sets.sort_by(|a, b| a.len().cmp(&b.len()).then_with(|| a.cmp(b)));
    sets.dedup();
    let mut out: Vec<Vec<u16>> = Vec::new();
    for s in sets {
        if !out.iter().any(|m| m.iter().all(|x| s.binary_search(x).is_ok())) {
            out.push(s);
        }
    }
    out.sort();
    out
}

/// The meaning of a conjunction or disjunction of two meanings.
pub fn combine_meaning(conj: bool, a: &[Vec<u16>], b: &[Vec<u16>]) -> Vec<Vec<u16>> {
    let sets = if conj {
        a.iter()
            .flat_map(|x| {
                b.iter().map(|y| {
                    let mut s: Vec<u16> = x.iter().chain(y).copied().collect();
                    s.sort_unstable();
                    s.dedup();
                    s
                })
            })
            .collect()
    } else {
        a.iter().chain(b).cloned().collect()
    };
    minimal_sets(sets)
}

fn text_hash(text: &str) -> u64 {
    use std::hash::{Hash, Hasher};
    let mut h = std::collections::hash_map::DefaultHasher::new();
    text.hash(&mut h);
    h.finish()
}

impl Engine<'_> {
    fn meaning_of(&self, id: u32) -> Vec<Vec<u16>> {
        let e = &self.entries[id as usize];
        match e.kind {
            Kind::Atom => vec![vec![2 * self.atom_at[&e.text] as u16]],
            Kind::Not => vec![vec![2 * self.atom_at[&self.entries[e.ops[0] as usize].text] as u16 + 1]],
            Kind::And | Kind::Or => {
                let conj = e.kind == Kind::And;
                let mut parts = e.ops.iter().map(|&i| self.meaning_of(i));
                let first = parts.next().expect("operand");
                parts.fold(first, |a, b| combine_meaning(conj, &a, &b))
            }
        }
    }

    fn cost_one_item(&self, id: u32) -> CostOne {
        let e = &self.entries[id as usize];
        let connective = match e.kind {
            Kind::And => Some(true),
            Kind::Or => Some(false),
            _ => None,
        };
        let operands = if connective.is_some() {
            e.ops.iter().map(|&i| (text_hash(&self.entries[i as usize].text), self.entries[i as usize].size)).collect()
        } else {
            vec![(text_hash(&e.text), e.size)]
        };
        CostOne { hash: text_hash(&e.text), connective, size: e.size, sig: e.sig, operands, meaning: self.meaning_of(id) }
    }
}

/// The programs of cost 1 that the bounded library step works with: the atoms, then every
/// application the lazy search admits. Also returns the number of atoms and the signature
/// operations spent reading bindings.
pub fn cost_one(pb: &Problem, library: &Library) -> (Vec<CostOne>, usize, u64) {
    let mut e = Engine::new(pb, u64::MAX);
    e.atoms();
    let atoms = e.levels[1].len();
    e.levels[1].clear();
    e.entries.iter_mut().for_each(|x| x.placed = false);
    e.base_lazy(library, Gate::Compatible);
    let items = e.levels[1].iter().map(|&i| e.cost_one_item(i)).collect();
    (items, atoms, e.work.sig_ops)
}

fn passes(gate: Gate, s: Sig, t: Sig) -> bool {
    match gate {
        Gate::All => true,
        Gate::Direct => s == t,
        Gate::Compatible | Gate::Definition => s.covers(t) || t.covers(s),
    }
}

fn node_lits(n: &Node, negated: bool, atom_at: &HashMap<String, usize>, out: &mut Lits) {
    match n {
        Node::Rel { .. } => {
            if let Some(&i) = atom_at.get(&n.encode()) {
                out.insert(2 * i + usize::from(negated));
            }
        }
        Node::Not(q) => node_lits(q, !negated, atom_at, out),
        _ => n.children().iter().for_each(|c| node_lits(c, negated, atom_at, out)),
    }
}

/// How the lazy cost-one step admits the calls of a definition. `Full` is the rule of record; the others
/// are the invocation strategies compared in the rung V closeout.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Invocation {
    /// Every binding whose signature passes the gate is admitted.
    Full,
    /// At most `per_def` admitted bindings of each definition; the rest are not invoked.
    Cap { per_def: u64 },
    /// As `Cap`, with the budget divided by arity above three: `per_def / (arity - 2)`.
    ArityCap { per_def: u64 },
    /// Only bindings whose entities occur in an atom with evidence on this task.
    Demand,
}

impl Invocation {
    fn budget(self, arity: usize) -> u64 {
        match self {
            Invocation::Full | Invocation::Demand => u64::MAX,
            Invocation::Cap { per_def } => per_def,
            Invocation::ArityCap { per_def } if arity <= 3 => per_def,
            Invocation::ArityCap { per_def } => per_def / (arity as u64 - 2),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Options {
    pub lazy: bool,
    pub guided: bool,
    pub gate: Gate,
    pub cap: u64,
}

/// A search that can be stopped after a level and taken up again, keeping what it has built.
pub struct Staged<'a> {
    e: Engine<'a>,
    library: &'a Library,
    o: Options,
    next: usize,
    done: bool,
    out: Outcome,
    /// Set by `enumerate`: go on past the first level, keeping every consistent program with its level.
    every: Option<Vec<(usize, String)>>,
}

impl<'a> Staged<'a> {
    pub fn new(pb: &'a Problem<'a>, library: &'a Library, o: Options) -> Staged<'a> {
        let out =
            Outcome { level: None, survivors: Vec::new(), incomplete: false, obstructed: false, work: Work::default() };
        Staged { e: Engine::new(pb, o.cap), library, o, next: 1, done: false, out, every: None }
    }

    /// Wants no program above `size` from here on. Without a library, and with `size` no smaller than
    /// the least consistent program, the minimum-cost programs found are unchanged (tests/accept.rs).
    pub fn bound(&mut self, size: usize) {
        assert!(self.library.defs().is_empty() && self.e.guide.is_none(), "bound before the guide, without a library");
        self.e.max = size.min(self.e.max);
    }

    /// Goes on past the first level that has a consistent program and records them all.
    pub fn enumerate(&mut self) {
        self.every = Some(Vec::new());
    }

    /// Every consistent program recorded since `enumerate`, with its level.
    pub fn every(&self) -> &[(usize, String)] {
        self.every.as_deref().unwrap_or(&[])
    }

    /// Whether there is nothing left to search: found, obstructed, capped or past the size bound.
    pub fn done(&self) -> bool {
        self.done || self.next > self.e.max
    }

    /// Expressions built so far.
    pub fn constructed(&self) -> u64 {
        self.e.work.constructed
    }

    /// Searches the levels up to `limit` that have not been searched.
    pub fn advance(&mut self, limit: usize) {
        let (e, library, o) = (&mut self.e, self.library, self.o);
        let pb = e.pb;
        let max = e.max;
        let has_library = !library.defs().is_empty();
        while !self.done && self.next <= max.min(limit) {
            let c = self.next;
            self.next += 1;
            let consistent: Vec<u32> = if c <= 2 {
                match c {
                    1 if o.lazy => e.base_lazy(library, o.gate),
                    1 => e.base(library, o.gate),
                    _ => e.negations(),
                }
                e.levels[c].iter().copied().filter(|&i| e.entries[i as usize].sig == pb.target).collect()
            } else {
                if o.guided && c == GUIDE_FROM {
                    e.compute_guide();
                    if e.guide.as_ref().is_some_and(|g| g.minimal.is_empty()) {
                        self.out.obstructed = true;
                        self.done = true;
                        break;
                    }
                }
                if c >= 5 {
                    for (def, bound) in std::mem::take(&mut e.deferred) {
                        e.invoke(library, &def, &bound);
                    }
                    // Levels above `max - 4` are only direct operands of a solution.
                    e.compose(c - 2, c - 2 + 4 > max, has_library);
                }
                // Below the least size any cover needs, the level holds no consistent program.
                let largest = if has_library { max } else { c };
                let too_small = e.guide.as_ref().is_some_and(|g| {
                    g.minimal.iter().all(|m| m.weight() + usize::from(m.count() >= 2) > largest)
                });
                if too_small { Vec::new() } else { e.compose_demanded(c, has_library) }
            };
            if e.capped {
                self.out.incomplete = true;
                self.done = true;
            } else if let Some(every) = &mut self.every {
                every.extend(consistent.iter().map(|&i| (c, e.entries[i as usize].text.clone())));
                self.out.level = self.out.level.or((!consistent.is_empty()).then_some(c));
            } else if !consistent.is_empty() {
                self.out.level = Some(c);
                self.out.survivors = consistent.iter().map(|&i| e.entries[i as usize].text.clone()).collect();
                self.out.survivors.sort();
                self.done = true;
            }
        }
    }

    /// The outcome of what has been searched.
    pub fn outcome(&self) -> Outcome {
        let mut out = self.out.clone();
        out.work = self.e.work.clone();
        out
    }
}

/// Minimum-cost consistent programs, completing that level, searched no further than `limit`.
pub fn search_to(pb: &Problem, library: &Library, o: Options, limit: usize) -> Outcome {
    let mut s = Staged::new(pb, library, o);
    s.advance(limit);
    s.outcome()
}

/// As `search_to`, with the lazy cost-one step's invocation rule given.
pub fn search_to_with(pb: &Problem, library: &Library, o: Options, limit: usize, inv: Invocation) -> Outcome {
    let mut s = Staged::new(pb, library, o);
    s.e.invocation = inv;
    s.advance(limit);
    s.outcome()
}

/// As `probe`, with the invocation rule given; the primitive fallback is unchanged.
pub fn probe_with(pb: &Problem, library: &Library, o: Options, inv: Invocation) -> Outcome {
    let none = Library::default();
    let primitive = Options { lazy: false, gate: Gate::All, ..o };
    let first = search_to(pb, &none, primitive, PRIMITIVE_FIRST);
    if first.level.is_some() || first.incomplete || pb.universe.max_size <= PRIMITIVE_FIRST {
        return first;
    }
    let mut tried = search_to_with(pb, library, Options { lazy: true, ..o }, PROBE, inv);
    tried.work.add(&first.work);
    if tried.level.is_some() {
        return tried;
    }
    let mut out = search(pb, &none, primitive);
    out.work.add(&tried.work);
    out
}

pub fn search(pb: &Problem, library: &Library, o: Options) -> Outcome {
    search_to(pb, library, o, pb.universe.max_size)
}

/// GR-04R's bounded probe: primitive levels, then the library to two operands, then primitive search.
pub fn probe(pb: &Problem, library: &Library, o: Options) -> Outcome {
    let none = Library::default();
    let primitive = Options { lazy: false, gate: Gate::All, ..o };
    let first = search_to(pb, &none, primitive, PRIMITIVE_FIRST);
    if first.level.is_some() || first.incomplete || pb.universe.max_size <= PRIMITIVE_FIRST {
        return first;
    }
    let mut tried = search_to(pb, library, Options { lazy: true, ..o }, PROBE);
    tried.work.add(&first.work);
    if tried.level.is_some() {
        return tried;
    }
    let mut out = search(pb, &none, primitive);
    out.work.add(&tried.work);
    out
}

enum Slot {
    Param(usize),
    Term(usize),
}

enum Code {
    Atom(usize, Vec<Slot>),
    Not(Box<Code>),
    And(Vec<Code>),
    Or(Vec<Code>),
}

/// Ground atom signatures of one task, addressed by predicate and term positions.
struct AtomTable<'a> {
    terms: &'a [T],
    preds: Vec<&'a str>,
    sigs: Vec<Vec<Option<Sig>>>,
}

impl<'a> AtomTable<'a> {
    fn new(pb: &'a Problem, _atoms: &HashMap<String, usize>) -> Self {
        let mut t = AtomTable {
            terms: &pb.universe.terms,
            preds: pb.universe.preds.iter().map(|p| p.0.as_str()).collect(),
            sigs: pb.universe.preds.iter().map(|p| vec![None; pb.universe.terms.len().pow(p.1.len() as u32)]).collect(),
        };
        for atom in pb.universe.atoms(0) {
            if let Node::Rel { pred, args } = &atom {
                let at = args.iter().try_fold(0, |at, a| Some(at * t.terms.len() + t.term(&a.1)?));
                if let (Some(p), Some(at)) = (t.preds.iter().position(|x| x == pred), at) {
                    t.sigs[p][at] = Some(pb.atoms[&atom.encode()]);
                }
            }
        }
        t
    }

    fn term(&self, t: &T) -> Option<usize> {
        self.terms.iter().position(|x| x == t)
    }

    fn compile(&self, n: &Node) -> Option<Code> {
        let all = |o: &[Node]| o.iter().map(|c| self.compile(c)).collect::<Option<Vec<_>>>();
        Some(match n {
            Node::Rel { pred, args } => {
                let p = self.preds.iter().position(|x| x == pred)?;
                let slots = args
                    .iter()
                    .map(|a| match &a.1 {
                        T::Param(i, _) => Some(Slot::Param(*i)),
                        t => self.term(t).map(Slot::Term),
                    })
                    .collect::<Option<Vec<_>>>()?;
                Code::Atom(p, slots)
            }
            Node::Not(q) => Code::Not(Box::new(self.compile(q)?)),
            Node::And(o) => Code::And(all(o)?),
            Node::Or(o) => Code::Or(all(o)?),
            _ => return None,
        })
    }

    fn eval(&self, c: &Code, bound: &[usize], mask: u64, ops: &mut u64) -> Option<Sig> {
        match c {
            Code::Atom(p, slots) => {
                let at = slots.iter().fold(0, |at, s| {
                    at * self.terms.len()
                        + match s {
                            Slot::Param(i) => bound[*i],
                            Slot::Term(t) => *t,
                        }
                });
                self.sigs[*p][at]
            }
            Code::Not(q) => Some(self.eval(q, bound, mask, ops)?.not(mask)),
            Code::And(o) | Code::Or(o) => {
                let conj = matches!(c, Code::And(_));
                let mut acc: Option<Sig> = None;
                for x in o {
                    let s = self.eval(x, bound, mask, ops)?;
                    acc = Some(match acc {
                        None => s,
                        Some(a) => {
                            *ops += 1;
                            if conj { a.and(s) } else { a.or(s) }
                        }
                    });
                }
                acc
            }
        }
    }
}

/// Diagnostic of the lazy cost-one step, one definition at a time: bindings enumerated, bindings whose
/// signature passes the gate, those that invoke or defer, the distinct expansions they build, and the
/// time spent evaluating signatures apart from the time spent invoking. Changes no search.
#[derive(Debug, Clone, Default)]
pub struct DefProfile {
    pub id: String,
    pub params: usize,
    pub bindings: u64,
    pub sig_ops: u64,
    pub passes: u64,
    pub invoked: u64,
    pub deferred: u64,
    pub built: u64,
    pub distinct: u64,
    pub eval_us: u128,
    pub invoke_us: u128,
}

pub fn profile_lazy<'a>(pb: &'a Problem<'a>, library: &Library, gate: Gate) -> Vec<DefProfile> {
    let mut e = Engine::new(pb, u64::MAX);
    e.atoms();
    let table = AtomTable::new(pb, &e.atom_at);
    let t = pb.target;
    let n_terms = pb.universe.terms.len();
    let mut out = Vec::new();
    for def in library.defs() {
        let Some(code) = table.compile(&def.body) else { continue };
        let k = def.params.len();
        let total = n_terms.pow(k as u32);
        let mut p = DefProfile { id: def.id.clone(), params: k, bindings: total as u64, ..Default::default() };
        let mut bound = vec![0usize; k];
        let mut chosen: Vec<Vec<usize>> = Vec::new();
        let started = Instant::now();
        for idx in 0..total {
            let mut rest = idx;
            for slot in bound.iter_mut().rev() {
                *slot = rest % n_terms;
                rest /= n_terms;
            }
            let Some(sig) = table.eval(&code, &bound, pb.mask, &mut p.sig_ops) else { continue };
            if !passes(gate, sig, t) {
                continue;
            }
            p.passes += 1;
            if sig.covers(t) || t.covers(sig) {
                p.invoked += 1;
                chosen.push(bound.clone());
            } else {
                p.deferred += 1;
            }
        }
        p.eval_us = started.elapsed().as_micros();
        let started = Instant::now();
        let mut texts: HashSet<String> = HashSet::new();
        for b in &chosen {
            let args: Vec<T> = b.iter().map(|&i| pb.universe.terms[i].clone()).collect();
            let Ok(n) = library.instantiate(&def.id, &args) else { continue };
            if n.cost() > pb.universe.max_size {
                continue;
            }
            if e.build(&n).is_some() {
                p.built += 1;
                texts.insert(n.encode());
            }
        }
        p.invoke_us = started.elapsed().as_micros();
        p.distinct = texts.len() as u64;
        out.push(p);
    }
    out
}
