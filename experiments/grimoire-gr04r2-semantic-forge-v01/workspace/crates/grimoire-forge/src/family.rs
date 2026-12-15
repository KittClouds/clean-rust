//! Canonical families of the restricted flat models.
//!
//! A flat conjunction or disjunction of distinct literals is identified by its literal set, so ACI
//! canonical identity is set identity. Two tools:
//! - `flat_search`: every program of cost at most 4 in the GR-04 universe is a literal, or one flat
//!   connective over distinct literals (a nested connective costs at least 5). Those levels can be
//!   enumerated as literal sets, with no program texts built for rejected candidates.
//! - `Zdd`: the whole family of consistent conjunctions as a zero-suppressed decision diagram, with
//!   exact cardinality, membership and least-weight queries. It preserves membership, not cost
//!   histories and not non-flat programs.

use std::collections::HashMap;

use grimoire_gr04r::{Problem, Sig};

use crate::support::{Literals, Lits};

/// The last level at which every program of the universe is a literal or one flat connective.
pub const FLAT_LEVELS: usize = 4;

fn text(lits: &Literals, l: usize) -> String {
    if l % 2 == 0 { lits.atoms[l / 2].clone() } else { format!("(not {})", lits.atoms[l / 2]) }
}

struct Flat<'a> {
    lits: &'a Literals,
    target: Sig,
    conj: bool,
    pool: Vec<usize>,
    found: Vec<Lits>,
}

impl Flat<'_> {
    fn go(&mut self, from: usize, left: usize, acc: Sig, chosen: &mut Vec<usize>) {
        if left == 0 {
            if chosen.len() >= 2 && acc == self.target {
                let mut s = Lits::default();
                chosen.iter().for_each(|&l| s.insert(l));
                self.found.push(s);
            }
            return;
        }
        if chosen.len() == 4 {
            return;
        }
        for i in from..self.pool.len() {
            let l = self.pool[i];
            let w = Literals::weight(l);
            if w > left {
                continue;
            }
            let s = self.lits.sigs[l];
            let next = if chosen.is_empty() { s } else if self.conj { acc.and(s) } else { acc.or(s) };
            chosen.push(l);
            self.go(i + 1, left - w, next, chosen);
            chosen.pop();
        }
    }
}

/// The minimum-cost consistent programs, when that cost is at most `FLAT_LEVELS`.
pub fn flat_search(pb: &Problem, lits: &Literals) -> Option<(usize, Vec<String>)> {
    let t = pb.target;
    for c in 1..=FLAT_LEVELS.min(pb.universe.max_size) {
        let mut out: Vec<String> = Vec::new();
        if c <= 2 {
            out.extend((0..lits.sigs.len()).filter(|&l| Literals::weight(l) == c && lits.sigs[l] == t).map(|l| text(lits, l)));
        } else {
            for conj in [true, false] {
                // An operand of a conjunction covers the target; of a disjunction, is covered by it.
                let pool = (0..lits.sigs.len())
                    .filter(|&l| if conj { lits.sigs[l].covers(t) } else { t.covers(lits.sigs[l]) })
                    .collect();
                let mut f = Flat { lits, target: t, conj, pool, found: Vec::new() };
                f.go(0, c - 1, Sig::default(), &mut Vec::new());
                out.extend(f.found.iter().map(|set| {
                    let mut ops: Vec<String> = set.iter().map(|l| text(lits, l)).collect();
                    ops.sort();
                    format!("({} {})", if conj { "and" } else { "or" }, ops.join(" "))
                }));
            }
        }
        if !out.is_empty() {
            out.sort();
            return Some((c, out));
        }
    }
    None
}

const EMPTY: u32 = 0;
const UNIT: u32 = 1;

/// A family of literal sets: node = (component index, sets without it, sets with it).
pub struct Zdd {
    nodes: Vec<(u32, u32, u32)>,
    unique: HashMap<(u32, u32, u32), u32>,
    pub root: u32,
    /// Component signatures and weights, in variable order.
    pub components: Vec<(usize, Sig, usize)>,
    /// Distinct construction states visited, which bounds construction work.
    pub states: usize,
    /// The state limit was reached: the diagram is not the family.
    pub truncated: bool,
}

impl Zdd {
    fn node(&mut self, var: u32, lo: u32, hi: u32) -> u32 {
        // Zero suppression: a variable no member uses is not a node.
        if hi == EMPTY {
            return lo;
        }
        *self.unique.entry((var, lo, hi)).or_insert_with(|| {
            self.nodes.push((var, lo, hi));
            self.nodes.len() as u32 + 1
        })
    }

    fn build(&mut self, i: usize, open: Sig, room: usize, memo: &mut HashMap<(usize, Sig, usize), u32>, limit: usize) -> u32 {
        if i == self.components.len() {
            return if open == Sig::default() { UNIT } else { EMPTY };
        }
        if let Some(&n) = memo.get(&(i, open, room)) {
            return n;
        }
        if memo.len() >= limit {
            self.truncated = true;
            return EMPTY;
        }
        let s = self.components[i].1;
        let lo = self.build(i + 1, open, room, memo, limit);
        let hi = if room == 0 {
            EMPTY
        } else {
            let rest = Sig { p: open.p & s.p, q: open.q & s.q };
            let next_room = if room == usize::MAX { room } else { room - 1 };
            self.build(i + 1, rest, next_room, memo, limit)
        };
        let n = self.node(i as u32, lo, hi);
        memo.insert((i, open, room), n);
        n
    }

    /// The family over arbitrary components, for scaling studies: every set of component indices
    /// whose signatures together clear `open`.
    pub fn over(components: Vec<(usize, Sig, usize)>, open: Sig, operands: usize, limit: usize) -> Zdd {
        let mut z = Zdd { nodes: vec![], unique: HashMap::new(), root: EMPTY, components, states: 0, truncated: false };
        let mut memo = HashMap::new();
        z.root = z.build(0, open, operands, &mut memo, limit);
        z.states = memo.len();
        z
    }

    /// Every set of at most `operands` literals whose conjunction has the target's signature
    /// (`usize::MAX`: any number).
    pub fn conjunctions(pb: &Problem, lits: &Literals, operands: usize, limit: usize) -> Zdd {
        let t = pb.target;
        let components: Vec<(usize, Sig, usize)> = (0..lits.sigs.len())
            .filter(|&l| lits.sigs[l].covers(t))
            .map(|l| (l, lits.sigs[l], Literals::weight(l)))
            .collect();
        let zero = Sig { p: !t.p & pb.mask, q: !t.q & pb.mask };
        let mut z = Zdd { nodes: vec![], unique: HashMap::new(), root: EMPTY, components, states: 0, truncated: false };
        let mut memo = HashMap::new();
        z.root = z.build(0, zero, operands, &mut memo, limit);
        z.states = memo.len();
        // A conjunction has at least one operand, also when nothing has to be excluded.
        z.root = z.without_empty(z.root);
        z
    }

    fn without_empty(&mut self, at: u32) -> u32 {
        if at < 2 {
            return EMPTY;
        }
        let (var, lo, hi) = self.nodes[at as usize - 2];
        let lo = self.without_empty(lo);
        self.node(var, lo, hi)
    }

    /// Nodes reachable from the root.
    pub fn size(&self) -> usize {
        let mut seen = vec![false; self.nodes.len() + 2];
        let mut stack = vec![self.root];
        let mut n = 0;
        while let Some(x) = stack.pop() {
            if x < 2 || std::mem::replace(&mut seen[x as usize], true) {
                continue;
            }
            n += 1;
            let (_, lo, hi) = self.nodes[x as usize - 2];
            stack.extend([lo, hi]);
        }
        n
    }

    /// Exact cardinality.
    pub fn count(&self) -> u128 {
        let mut c = vec![0u128, 1];
        for &(_, lo, hi) in &self.nodes {
            c.push(c[lo as usize] + c[hi as usize]);
        }
        c[self.root as usize]
    }

    /// Least total literal weight of a member, and how many members have it.
    pub fn least(&self) -> Option<(usize, u128)> {
        let mut best: Vec<Option<(usize, u128)>> = vec![None, Some((0, 1))];
        for &(var, lo, hi) in &self.nodes {
            let with = best[hi as usize].map(|(w, n)| (w + self.components[var as usize].2, n));
            let without = best[lo as usize];
            best.push(match (without, with) {
                (Some(a), Some(b)) if a.0 == b.0 => Some((a.0, a.1 + b.1)),
                (Some(a), Some(b)) => Some(if a.0 < b.0 { a } else { b }),
                (a, b) => a.or(b),
            });
        }
        best[self.root as usize]
    }

    pub fn contains(&self, set: Lits) -> bool {
        if set.iter().any(|l| !self.components.iter().any(|c| c.0 == l)) {
            return false;
        }
        let mut at = self.root;
        let mut left = set.count();
        while at >= 2 {
            let (var, lo, hi) = self.nodes[at as usize - 2];
            if set.contains(self.components[var as usize].0) {
                left -= 1;
                at = hi;
            } else {
                at = lo;
            }
        }
        // Skipped variables are absent from the member, so every element must have been taken.
        at == UNIT && left == 0
    }
}

/// Operand sets and derivation histories of flat conjunctions built from components that may
/// overlap (definitions expand to several literals): at most `parts` components, at most `operands`
/// distinct literals.
pub fn derivations(pb: &Problem, components: &[Lits], lits: &Literals, parts: usize, operands: u32) -> (u64, u64) {
    let t = pb.target;
    let sig = |set: Lits| {
        let mut it = set.iter().map(|l| lits.sigs[l]);
        let first = it.next().unwrap_or_default();
        it.fold(first, Sig::and)
    };
    let usable: Vec<Lits> = components.iter().copied().filter(|&c| sig(c).covers(t)).collect();
    // (literal set, components used) to the number of component subsets reaching it.
    let mut table: HashMap<(Lits, usize), u64> = HashMap::from([((Lits::default(), 0), 1)]);
    for &c in &usable {
        for ((set, used), n) in table.clone() {
            let union = set.union(c);
            if used < parts && union.count() <= operands {
                *table.entry((union, used + 1)).or_insert(0) += n;
            }
        }
    }
    let mut sets = HashMap::new();
    for ((set, used), n) in table {
        if used > 0 && sig(set) == t {
            *sets.entry(set).or_insert(0u64) += n;
        }
    }
    (sets.len() as u64, sets.values().sum())
}
