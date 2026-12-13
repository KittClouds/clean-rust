//! Instrumented minimum-cost search over the GR-04 universe, without quantifiers.
//!
//! `Mode::Eager` reproduces the GR-04 enumeration order and admission rules, with each program's
//! observed behaviour held as a packed four-valued signature instead of being asked of K0 once per
//! world. `Mode::Demand` returns the same consistent set at the same minimum cost, but builds only
//! the programs that can still be part of a solution: an operand of a conjunction must cover the
//! target, an operand of a disjunction must be covered by it. `Mode::Factored` is `Demand` with the
//! operand combinations computed once per distinct (cost, signature) pair; every program that shares
//! a signature is still produced. `Mode::Goal` is `Demand` that also keeps, on the last intermediate
//! level, only the programs that can be an operand of a solution. `Mode::Lazy` is `Goal` that reads a
//! call's signature straight from the definition body and expands the call only when it can be used.
//! All four return the same consistent set at the same minimum cost as `Eager` under the same gate.

use std::collections::{HashMap, HashSet};
use std::time::Instant;

use grimoire_abstraction::def::Library;
use grimoire_abstraction::node::{Node, T};
use grimoire_abstraction::universe::Universe;

/// Two-plane signature over at most 64 worlds: `p` = positive support, `q` = no negative support.
/// Conjunction and disjunction act identically on both planes.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default)]
pub struct Sig {
    pub p: u64,
    pub q: u64,
}

impl Sig {
    pub fn from_status(pos: u64, neg: u64, mask: u64) -> Sig {
        Sig { p: pos & mask, q: !neg & mask }
    }
    pub fn and(self, o: Sig) -> Sig {
        Sig { p: self.p & o.p, q: self.q & o.q }
    }
    pub fn or(self, o: Sig) -> Sig {
        Sig { p: self.p | o.p, q: self.q | o.q }
    }
    pub fn not(self, mask: u64) -> Sig {
        Sig { p: !self.q & mask, q: !self.p & mask }
    }
    /// Every coordinate set in `o` is set in `self`.
    pub fn covers(self, o: Sig) -> bool {
        o.p & !self.p == 0 && o.q & !self.q == 0
    }
}

/// What the search may read: the target's observed signature and the signature of each ground atom.
pub struct Problem<'a> {
    pub universe: &'a Universe,
    pub target: Sig,
    pub mask: u64,
    /// Canonical atom text to signature.
    pub atoms: HashMap<String, Sig>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mode {
    Eager,
    Demand,
    Factored,
    Goal,
    Lazy,
}

/// Which applications of an active definition enter the search.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Gate {
    /// Every admissible binding (the GR-04 behaviour).
    All,
    /// Bindings whose signature covers the target or is covered by it.
    Compatible,
    /// Bindings whose signature equals the target.
    Direct,
    /// Every binding of a definition that has at least one compatible binding.
    Definition,
}

impl Gate {
    fn passes(self, s: Sig, t: Sig) -> bool {
        match self {
            Gate::All => true,
            Gate::Compatible | Gate::Definition => s.covers(t) || t.covers(s),
            Gate::Direct => s == t,
        }
    }
}

#[derive(Debug, Clone, Default)]
pub struct Work {
    pub bindings_attempted: u64,
    pub bindings_degenerate: u64,
    pub bindings_rejected: u64,
    /// Admitted applications that added a program not already present.
    pub calls_distinct: u64,
    pub calls_gated_out: u64,
    /// Distinct programs constructed (interned).
    pub constructed: u64,
    /// Operand combinations whose signature was computed.
    pub sig_ops: u64,
    /// Combinations turned into a program text.
    pub materialized: u64,
    /// Time spent building level 1: atoms and library applications.
    pub base_us: f64,
    /// Admissible calls left unexpanded because they could not be an operand of a solution.
    pub calls_deferred: u64,
}

impl Work {
    /// Charges the work of an earlier attempt to this one.
    fn add(&mut self, o: &Work) {
        self.bindings_attempted += o.bindings_attempted;
        self.bindings_degenerate += o.bindings_degenerate;
        self.bindings_rejected += o.bindings_rejected;
        self.calls_distinct += o.calls_distinct;
        self.calls_gated_out += o.calls_gated_out;
        self.calls_deferred += o.calls_deferred;
        self.constructed += o.constructed;
        self.sig_ops += o.sig_ops;
        self.materialized += o.materialized;
        self.base_us += o.base_us;
    }
}

#[derive(Debug, Clone)]
pub struct Outcome {
    pub level: Option<usize>,
    /// Canonical texts of every consistent program at the minimum cost, sorted.
    pub survivors: Vec<String>,
    /// Programs examined for consistency per cost level, from cost 1.
    pub level_counts: Vec<u64>,
    pub incomplete: bool,
    pub work: Work,
}

impl Outcome {
    pub fn examined(&self) -> u64 {
        self.level_counts.iter().sum()
    }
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
    placed: bool,
    /// Minimum encoding is an inline connective (not an application).
    inline: bool,
}

pub struct Engine<'a> {
    pb: &'a Problem<'a>,
    entries: Vec<Entry>,
    index: HashMap<String, u32>,
    levels: Vec<Vec<u32>>,
    pub work: Work,
    cap: u64,
    capped: bool,
    /// Gate-passing bindings not yet expanded (`Mode::Lazy`): definition and argument positions.
    deferred: Vec<(String, Vec<usize>)>,
}

impl<'a> Engine<'a> {
    pub fn new(pb: &'a Problem<'a>, cap: u64) -> Self {
        Engine {
            pb,
            entries: Vec::new(),
            index: HashMap::new(),
            levels: vec![Vec::new(); pb.universe.max_size + 1],
            work: Work::default(),
            cap,
            capped: false,
            deferred: Vec::new(),
        }
    }

    fn intern(&mut self, text: String, kind: Kind, ops: Vec<u32>, size: usize, sig: Sig) -> u32 {
        if let Some(id) = self.index.get(&text) {
            return *id;
        }
        let id = self.entries.len() as u32;
        self.index.insert(text.clone(), id);
        self.entries.push(Entry { text, kind, ops, size, sig, placed: false, inline: false });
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
        let (kind, ops, size, sig) = match n {
            Node::Rel { .. } => {
                let sig = *self.pb.atoms.get(&text)?;
                (Kind::Atom, vec![], 1, sig)
            }
            Node::Not(q) => {
                if !u.negation || !matches!(**q, Node::Rel { .. }) {
                    return None;
                }
                let c = self.build(q)?;
                let s = self.entries[c as usize].sig.not(self.pb.mask);
                (Kind::Not, vec![c], 2, s)
            }
            Node::And(o) | Node::Or(o) => {
                let conj = matches!(n, Node::And(_));
                if !(if conj { u.and } else { u.or }) || o.len() > u.max_operands {
                    return None;
                }
                let ids = o.iter().map(|x| self.build(x)).collect::<Option<Vec<_>>>()?;
                let size = 1 + ids.iter().map(|&i| self.entries[i as usize].size).sum::<usize>();
                let sig = self.fold(conj, &ids);
                (if conj { Kind::And } else { Kind::Or }, ids, size, sig)
            }
            _ => return None,
        };
        if size > u.max_size {
            return None;
        }
        Some(self.intern(text, kind, ops, size, sig))
    }

    fn fold(&self, conj: bool, ids: &[u32]) -> Sig {
        let mut it = ids.iter().map(|&i| self.entries[i as usize].sig);
        let first = it.next().unwrap_or_default();
        it.fold(first, |a, b| if conj { a.and(b) } else { a.or(b) })
    }

    /// Cost 1: atoms, then the admitted applications of the active library.
    fn base(&mut self, library: &Library, gate: Gate) {
        for atom in self.pb.universe.atoms(0) {
            let text = atom.encode();
            let sig = self.pb.atoms[&text];
            let id = self.intern(text, Kind::Atom, vec![], 1, sig);
            self.place(1, id);
        }
        let t = self.pb.target;
        for def in library.defs() {
            let mut calls = Vec::new();
            for args in self.pb.universe.tuples(&def.params, 0) {
                self.work.bindings_attempted += 1;
                let Ok(n) = library.instantiate(&def.id, &args) else {
                    self.work.bindings_degenerate += 1;
                    continue;
                };
                if n.cost() > self.pb.universe.max_size {
                    self.work.bindings_rejected += 1;
                    continue;
                }
                // The signature is computed before anything is stored, so a gated call costs no entry.
                let Some(sig) = self.signature(&n) else {
                    self.work.bindings_rejected += 1;
                    continue;
                };
                calls.push((n, sig));
            }
            let compatible = calls.iter().any(|c| gate.passes(c.1, t));
            for (n, sig) in calls {
                let keep = match gate {
                    Gate::Definition => compatible,
                    g => g.passes(sig, t),
                };
                if !keep {
                    self.work.calls_gated_out += 1;
                    continue;
                }
                if let Some(id) = self.build(&n) {
                    if self.place(1, id) {
                        self.work.calls_distinct += 1;
                    }
                } else {
                    self.work.bindings_rejected += 1;
                }
            }
        }
    }

    /// Level 1 for `Mode::Lazy`: every binding's signature is computed from the definition body, and
    /// only calls that cover the target or are covered by it are expanded now.
    fn base_lazy(&mut self, library: &Library, gate: Gate) {
        for atom in self.pb.universe.atoms(0) {
            let text = atom.encode();
            let sig = self.pb.atoms[&text];
            let id = self.intern(text, Kind::Atom, vec![], 1, sig);
            self.place(1, id);
        }
        if library.defs().is_empty() {
            return;
        }
        let table = AtomTable::new(self.pb);
        let t = self.pb.target;
        let n_terms = self.pb.universe.terms.len();
        let mut bound = Vec::new();
        let mut calls: Vec<Sig> = Vec::new();
        for def in library.defs() {
            let code = table.compile(&def.body);
            let total = n_terms.pow(def.params.len() as u32);
            // Binding `k` assigns parameter `i` the `i`-th base-`n_terms` digit, most significant first.
            let decode = |k: usize, bound: &mut Vec<usize>| {
                bound.clear();
                bound.resize(def.params.len(), 0);
                let mut rest = k;
                for slot in bound.iter_mut().rev() {
                    *slot = rest % n_terms;
                    rest /= n_terms;
                }
            };
            calls.clear();
            let mut unbound = vec![false; total];
            for k in 0..total {
                self.work.bindings_attempted += 1;
                decode(k, &mut bound);
                match code.as_ref().and_then(|c| table.eval(c, &bound, self.pb.mask, &mut self.work.sig_ops)) {
                    Some(s) => calls.push(s),
                    None => {
                        self.work.bindings_rejected += 1;
                        unbound[k] = true;
                        calls.push(Sig::default());
                    }
                }
            }
            let any = calls.iter().zip(&unbound).any(|(s, u)| !u && gate.passes(*s, t));
            for (k, &sig) in calls.iter().enumerate() {
                if unbound[k] {
                    continue;
                }
                if !(if gate == Gate::Definition { any } else { gate.passes(sig, t) }) {
                    self.work.calls_gated_out += 1;
                    continue;
                }
                let usable = sig.covers(t) || t.covers(sig);
                decode(k, &mut bound);
                if !usable {
                    self.work.calls_deferred += 1;
                    self.deferred.push((def.id.clone(), bound.clone()));
                    continue;
                }
                self.invoke(library, &def.id, &bound);
            }
        }
    }

    /// Expands one binding and admits it at cost 1.
    fn invoke(&mut self, library: &Library, def: &str, bound: &[usize]) {
        let args: Vec<T> = bound.iter().map(|&i| self.pb.universe.terms[i].clone()).collect();
        let Ok(n) = library.instantiate(def, &args) else {
            self.work.bindings_degenerate += 1;
            return;
        };
        if n.cost() > self.pb.universe.max_size {
            self.work.bindings_rejected += 1;
        } else {
            self.expand_call(&n);
        }
    }

    fn expand_call(&mut self, n: &Node) {
        if let Some(id) = self.build(n) {
            if self.place(1, id) {
                self.work.calls_distinct += 1;
            }
        } else {
            self.work.bindings_rejected += 1;
        }
    }

    /// Signature of an expanded program if every atom is admitted by the task.
    fn signature(&mut self, n: &Node) -> Option<Sig> {
        Some(match n {
            Node::Rel { .. } => *self.pb.atoms.get(&n.encode())?,
            Node::Not(q) => self.signature(q)?.not(self.pb.mask),
            Node::And(o) | Node::Or(o) => {
                let conj = matches!(n, Node::And(_));
                let mut acc: Option<Sig> = None;
                for x in o {
                    let s = self.signature(x)?;
                    acc = Some(match acc {
                        None => s,
                        Some(a) => {
                            self.work.sig_ops += 1;
                            if conj { a.and(s) } else { a.or(s) }
                        }
                    });
                }
                acc?
            }
            _ => return None,
        })
    }

    fn negations(&mut self) {
        if !self.pb.universe.negation || self.pb.universe.max_size < 2 {
            return;
        }
        for id in self.levels[1].clone() {
            let e = &self.entries[id as usize];
            if e.kind != Kind::Atom {
                continue;
            }
            let (text, sig) = (format!("(not {})", e.text), e.sig.not(self.pb.mask));
            self.work.sig_ops += 1;
            let n = self.intern(text, Kind::Not, vec![id], 2, sig);
            self.place(2, n);
        }
    }

    /// Flattens, orders and admits one combination. Returns the entry when it is a member.
    fn admit(&mut self, conj: bool, chosen: &[u32]) -> Option<u32> {
        self.work.materialized += 1;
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
        if size > u.max_size {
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
        let sig = self.fold(conj, &ops);
        Some(self.intern(text, if conj { Kind::And } else { Kind::Or }, ops, size, sig))
    }

    /// Operands of cost below `c - 1`, excluding inline children of the same connective.
    fn pool(&self, c: usize, conj: bool, keep: impl Fn(Sig) -> bool) -> Vec<(u32, usize, Sig)> {
        let mut out = Vec::new();
        for cost in 1..c.saturating_sub(1) {
            for &id in &self.levels[cost] {
                let e = &self.entries[id as usize];
                let same = (conj && e.kind == Kind::And) || (!conj && e.kind == Kind::Or);
                if !(same && e.inline) && keep(e.sig) {
                    out.push((id, cost, e.sig));
                }
            }
        }
        out
    }

    /// Calls `leaf(self, chosen, signature)` for every set of 2 to `max_operands` pool members whose
    /// costs sum to `left`.
    fn combine(
        &mut self,
        conj: bool,
        pool: &[(u32, usize, Sig)],
        from: usize,
        left: usize,
        acc: Option<Sig>,
        chosen: &mut Vec<u32>,
        leaf: &mut impl FnMut(&mut Self, &[u32], Sig),
    ) {
        if left == 0 {
            if chosen.len() >= 2 {
                leaf(self, chosen, acc.expect("two operands"));
            }
            return;
        }
        for i in from..pool.len() {
            let (id, cost, sig) = pool[i];
            if cost > left || self.capped || chosen.len() >= self.pb.universe.max_operands {
                break;
            }
            let next = match acc {
                None => sig,
                Some(a) => {
                    self.work.sig_ops += 1;
                    if conj { a.and(sig) } else { a.or(sig) }
                }
            };
            chosen.push(id);
            self.combine(conj, pool, i + 1, left - cost, Some(next), chosen, leaf);
            chosen.pop();
        }
    }

    /// All programs of minimum cost `c >= 3`. With `demanded`, only those that can still be an
    /// operand of a solution: a disjunction that covers the target (operand of a conjunction) or a
    /// conjunction covered by it (operand of a disjunction). Valid only for a level that no later eager
    /// composition reads.
    fn compose(&mut self, c: usize, demanded: bool) {
        for conj in [true, false] {
            if (conj && !self.pb.universe.and) || (!conj && !self.pb.universe.or) {
                continue;
            }
            let pool = self.pool(c, conj, |_| true);
            let mut chosen = Vec::new();
            let t = self.pb.target;
            self.combine(conj, &pool, 0, c - 1, None, &mut chosen, &mut |e, ids, sig| {
                if demanded && !(if conj { t.covers(sig) } else { sig.covers(t) }) {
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

    /// Programs of cost `c >= 3` whose signature is the target, built only from operands that can
    /// take part in one. Requires every lower level to be complete.
    fn compose_demanded(&mut self, c: usize) -> Vec<u32> {
        let t = self.pb.target;
        let mut found = Vec::new();
        let mut seen = HashSet::new();
        for conj in [true, false] {
            if (conj && !self.pb.universe.and) || (!conj && !self.pb.universe.or) {
                continue;
            }
            let pool = self.pool(c, conj, |s| if conj { s.covers(t) } else { t.covers(s) });
            let mut chosen = Vec::new();
            self.combine(conj, &pool, 0, c - 1, None, &mut chosen, &mut |e, ids, sig| {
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

    /// As `compose_demanded`, combining operands of equal cost and signature once.
    fn compose_factored(&mut self, c: usize) -> Vec<u32> {
        let t = self.pb.target;
        let mut found = Vec::new();
        let mut seen = HashSet::new();
        for conj in [true, false] {
            if (conj && !self.pb.universe.and) || (!conj && !self.pb.universe.or) {
                continue;
            }
            let pool = self.pool(c, conj, |s| if conj { s.covers(t) } else { t.covers(s) });
            let mut buckets: Vec<Bucket> = Vec::new();
            let mut at: HashMap<(usize, Sig), usize> = HashMap::new();
            for (id, cost, sig) in pool {
                let i = *at.entry((cost, sig)).or_insert_with(|| {
                    buckets.push(Bucket { cost, sig, ids: Vec::new() });
                    buckets.len() - 1
                });
                buckets[i].ids.push(id);
            }
            let mut picked = Vec::new();
            self.combine_buckets(conj, &buckets, 0, c - 1, 0, None, &mut picked, &mut |e, chosen| {
                if let Some(id) = e.admit(conj, chosen) {
                    if !e.entries[id as usize].placed && seen.insert(id) {
                        found.push(id);
                    }
                }
            });
        }
        found
    }

    /// Chooses how many members to take from each bucket; members are expanded only when the
    /// combined signature is the target.
    #[allow(clippy::too_many_arguments)]
    fn combine_buckets(
        &mut self,
        conj: bool,
        buckets: &[Bucket],
        from: usize,
        left: usize,
        count: usize,
        acc: Option<Sig>,
        picked: &mut Vec<(usize, usize)>,
        leaf: &mut impl FnMut(&mut Self, &[u32]),
    ) {
        if left == 0 {
            if count >= 2 && acc == Some(self.pb.target) {
                expand(self, buckets, picked, 0, &mut Vec::new(), leaf);
            }
            return;
        }
        for i in from..buckets.len() {
            let (cost, sig, have) = (buckets[i].cost, buckets[i].sig, buckets[i].ids.len());
            let most = have.min(self.pb.universe.max_operands.saturating_sub(count)).min(left / cost);
            if cost > left || self.capped {
                break;
            }
            if most == 0 {
                continue;
            }
            let next = match acc {
                None => sig,
                Some(a) => {
                    self.work.sig_ops += 1;
                    if conj { a.and(sig) } else { a.or(sig) }
                }
            };
            for m in 1..=most {
                picked.push((i, m));
                self.combine_buckets(conj, buckets, i + 1, left - m * cost, count + m, Some(next), picked, leaf);
                picked.pop();
            }
        }
    }
}

struct Bucket {
    cost: usize,
    sig: Sig,
    ids: Vec<u32>,
}

/// Every way of taking the picked number of distinct members from each picked bucket.
fn expand<'a>(
    e: &mut Engine<'a>,
    buckets: &[Bucket],
    picked: &[(usize, usize)],
    from: usize,
    chosen: &mut Vec<u32>,
    leaf: &mut impl FnMut(&mut Engine<'a>, &[u32]),
) {
    let Some(&(b, want)) = picked.first() else {
        leaf(e, chosen);
        return;
    };
    if want == 0 {
        expand(e, buckets, &picked[1..], 0, chosen, leaf);
        return;
    }
    let ids = &buckets[b].ids;
    for i in from..=ids.len().saturating_sub(want) {
        chosen.push(ids[i]);
        let mut rest = picked.to_vec();
        rest[0].1 -= 1;
        expand(e, buckets, &rest, i + 1, chosen, leaf);
        chosen.pop();
    }
}

/// Minimum-cost consistent programs under `library` with the given gate, completing that level.
pub fn search(pb: &Problem, library: &Library, gate: Gate, mode: Mode, cap: u64) -> Outcome {
    search_to(pb, library, gate, mode, cap, pb.universe.max_size)
}

/// The last level that a goal-directed search completes without materialising an intermediate one.
pub const PRIMITIVE_FIRST: usize = 4;

/// Searches the primitive grammar to `PRIMITIVE_FIRST`; only if nothing there fits does it search
/// again with the library. The result is the minimum primitive cost when that is at most
/// `PRIMITIVE_FIRST`, and otherwise the minimum cost under the gated library.
pub fn adaptive(pb: &Problem, library: &Library, gate: Gate, cap: u64) -> Outcome {
    let first = search_to(pb, &Library::default(), Gate::All, Mode::Goal, cap, PRIMITIVE_FIRST);
    if first.level.is_some() || first.incomplete || pb.universe.max_size <= PRIMITIVE_FIRST {
        return first;
    }
    let mut out = search(pb, library, gate, Mode::Lazy, cap);
    out.work.add(&first.work);
    out
}

/// The level a bounded library probe stops at: two operands, one of them possibly an application.
pub const PROBE: usize = 3;

/// `adaptive` with a bounded library attempt: primitive search to `PRIMITIVE_FIRST`, then the gated
/// library to `PROBE` only, then the full primitive search. The library's cost is bounded whatever it
/// holds, and a result above `PRIMITIVE_FIRST` is always the primitive minimum.
pub fn probe(pb: &Problem, library: &Library, gate: Gate, cap: u64) -> Outcome {
    let first = search_to(pb, &Library::default(), Gate::All, Mode::Goal, cap, PRIMITIVE_FIRST);
    if first.level.is_some() || first.incomplete || pb.universe.max_size <= PRIMITIVE_FIRST {
        return first;
    }
    let mut tried = search_to(pb, library, gate, Mode::Lazy, cap, PROBE);
    tried.work.add(&first.work);
    if tried.level.is_some() {
        return tried;
    }
    let mut out = search(pb, &Library::default(), Gate::All, Mode::Goal, cap);
    out.work.add(&tried.work);
    out
}

fn search_to(pb: &Problem, library: &Library, gate: Gate, mode: Mode, cap: u64, limit: usize) -> Outcome {
    let mut e = Engine::new(pb, cap);
    let max = pb.universe.max_size;
    let mut out =
        Outcome { level: None, survivors: Vec::new(), level_counts: Vec::new(), incomplete: false, work: Work::default() };
    for c in 1..=max.min(limit) {
        let consistent: Vec<u32>;
        let examined: u64;
        match (mode, c) {
            (_, 1) | (_, 2) => {
                if c == 1 {
                    let started = Instant::now();
                    if mode == Mode::Lazy {
                        e.base_lazy(library, gate);
                    } else {
                        e.base(library, gate);
                    }
                    e.work.base_us = started.elapsed().as_secs_f64() * 1e6;
                } else {
                    e.negations();
                }
                examined = e.levels[c].len() as u64;
                consistent =
                    e.levels[c].iter().copied().filter(|&i| e.entries[i as usize].sig == pb.target).collect();
            }
            (Mode::Eager, _) => {
                e.compose(c, false);
                examined = e.levels[c].len() as u64;
                consistent =
                    e.levels[c].iter().copied().filter(|&i| e.entries[i as usize].sig == pb.target).collect();
            }
            (Mode::Demand | Mode::Factored | Mode::Goal | Mode::Lazy, _) => {
                // Operands of cost c - 2 need the level c - 2 complete; it was deferred.
                if c >= 5 {
                    for (def, bound) in std::mem::take(&mut e.deferred) {
                        e.invoke(library, &def, &bound);
                    }
                    // Eager composition reads levels up to `max - 4` again; levels above that are only
                    // direct operands of a solution, so goal modes keep just the usable programs.
                    let demanded = c - 2 + 4 > max && matches!(mode, Mode::Goal | Mode::Lazy);
                    e.compose(c - 2, demanded);
                }
                consistent =
                    if mode == Mode::Factored { e.compose_factored(c) } else { e.compose_demanded(c) };
                examined = consistent.len() as u64;
            }
        }
        if e.capped {
            out.incomplete = true;
            break;
        }
        out.level_counts.push(examined);
        if !consistent.is_empty() {
            out.level = Some(c);
            out.survivors = consistent.iter().map(|&i| e.entries[i as usize].text.clone()).collect();
            out.survivors.sort();
            break;
        }
    }
    out.work = e.work.clone();
    out
}

/// Every program's minimum cost up to `upto`, by eager enumeration: text to cost.
pub fn minimum_costs(pb: &Problem, library: &Library, upto: usize) -> HashMap<String, usize> {
    let mut e = Engine::new(pb, u64::MAX);
    for c in 1..=upto.min(pb.universe.max_size) {
        match c {
            1 => e.base(library, Gate::All),
            2 => e.negations(),
            _ => e.compose(c, false),
        }
    }
    let mut out = HashMap::new();
    for (c, ids) in e.levels.iter().enumerate() {
        for &i in ids {
            out.insert(e.entries[i as usize].text.clone(), c);
        }
    }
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
    /// Per predicate, indexed by the argument terms read as a base-`terms` number.
    sigs: Vec<Vec<Option<Sig>>>,
}

impl<'a> AtomTable<'a> {
    fn new(pb: &'a Problem) -> Self {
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
