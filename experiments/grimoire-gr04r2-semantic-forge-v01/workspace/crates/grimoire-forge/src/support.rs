//! Which literals can explain the observations at all.
//!
//! A task's two signature planes are one truth table over `2W` points: for every literal and for the
//! target, bit `w` of `p` and bit `w` of `q`. A program without constants is a monotone function of
//! its literals on those points, so a literal set `S` admits a consistent program over `S` alone iff
//! for every point `a` where the target is one and every point `b` where it is zero some literal of
//! `S` is one at `a` and zero at `b` (checked exhaustively in `math/verify_forge_math.py`). Every
//! consistent program's literals therefore form such a cover.
//!
//! A program without constants is also zero when all its literals are zero and one when all are one
//! (`math/verify_constant_free.py`), so the all-one input joins the target-one points and the
//! all-zero input the target-zero points.

use grimoire_gr04r::{Problem, Sig};

/// Atoms of a task in canonical text order; literal `2i` is atom `i`, literal `2i + 1` its negation.
pub struct Literals {
    pub atoms: Vec<String>,
    pub sigs: Vec<Sig>,
}

impl Literals {
    pub fn new(pb: &Problem) -> Self {
        let mut atoms: Vec<String> = pb.atoms.keys().cloned().collect();
        atoms.sort();
        assert!(atoms.len() <= 128, "at most 128 atoms");
        let sigs = atoms.iter().flat_map(|a| [pb.atoms[a], pb.atoms[a].not(pb.mask)]).collect();
        Literals { atoms, sigs }
    }

    /// Expanded-program cost of one literal: an atom is 1, a negated atom 2.
    pub fn weight(l: usize) -> usize {
        1 + l % 2
    }
}

/// A set of literals.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, PartialOrd, Ord)]
pub struct Lits(pub [u64; 4]);

impl Lits {
    pub fn single(l: usize) -> Lits {
        let mut s = Lits::default();
        s.insert(l);
        s
    }
    pub fn insert(&mut self, l: usize) {
        self.0[l / 64] |= 1 << (l % 64);
    }
    pub fn contains(&self, l: usize) -> bool {
        self.0[l / 64] >> (l % 64) & 1 == 1
    }
    pub fn union(self, o: Lits) -> Lits {
        Lits(std::array::from_fn(|i| self.0[i] | o.0[i]))
    }
    pub fn minus(self, o: Lits) -> Lits {
        Lits(std::array::from_fn(|i| self.0[i] & !o.0[i]))
    }
    pub fn subset_of(self, o: Lits) -> bool {
        self.minus(o) == Lits::default()
    }
    pub fn count(self) -> u32 {
        self.0.iter().map(|w| w.count_ones()).sum()
    }
    pub fn iter(self) -> impl Iterator<Item = usize> {
        let mut words = self.0;
        let mut at = 0;
        std::iter::from_fn(move || {
            while at < 4 && words[at] == 0 {
                at += 1;
            }
            (at < 4).then(|| {
                let bit = words[at].trailing_zeros() as usize;
                words[at] &= words[at] - 1;
                at * 64 + bit
            })
        })
    }
    /// Summed literal weights.
    pub fn weight(self) -> usize {
        let odd: u32 = self.0.iter().map(|w| (w & 0xAAAA_AAAA_AAAA_AAAA).count_ones()).sum();
        let all: u32 = self.0.iter().map(|w| w.count_ones()).sum();
        (all + odd) as usize
    }
}

/// Every inclusion-minimal cover of weight at most `budget`.
#[derive(Debug, Clone)]
pub struct Covers {
    pub minimal: Vec<Lits>,
    pub budget: usize,
    /// The node limit was reached: the list may be incomplete and must not be used to prune.
    pub truncated: bool,
    pub nodes: u64,
}

impl Covers {
    /// Least literal weight any consistent program can have, when it is within the budget.
    pub fn least_weight(&self) -> Option<usize> {
        self.minimal.iter().map(|c| c.weight()).min()
    }

    /// Least weight that must be added to `have` to reach a cover; `None` if beyond the budget.
    pub fn missing(&self, have: Lits) -> Option<usize> {
        self.minimal.iter().map(|c| c.minus(have).weight()).min()
    }

    pub fn union(&self) -> Lits {
        self.minimal.iter().fold(Lits::default(), |a, c| a.union(*c))
    }
}

/// Target-zero points still unsplit, per target-one point. Points are `p` bits 0..64, `q` bits 64..128.
struct Search {
    /// Literals that are one at each point.
    at: Vec<Lits>,
    /// Points at which each literal is one.
    on: Vec<u128>,
    ones: Vec<usize>,
    budget: usize,
    found: Vec<Lits>,
    nodes: u64,
    limit: u64,
}

fn points(s: Sig) -> u128 {
    u128::from(s.p) | u128::from(s.q) << 64
}

/// Uncovered pairs looked at when choosing what to branch on.
const SAMPLE: usize = 24;

impl Search {
    /// The narrowest of the sampled uncovered pairs, and how many pairwise independent ones they hold
    /// (each needs a literal of its own, so their number bounds the weight still required).
    fn choose(&self, left: &[u128], banned: Lits) -> Option<(Lits, usize)> {
        let mut best: Option<Lits> = None;
        let mut taken = Lits::default();
        let (mut independent, mut seen) = (0, 0);
        for (i, &open) in left.iter().enumerate() {
            if open == 0 {
                continue;
            }
            let a = self.ones[i];
            let mut open = open;
            // Two target-zero points per target-one point are enough for branching.
            for _ in 0..2 {
                if open == 0 {
                    break;
                }
                let b = open.trailing_zeros() as usize;
                open &= open - 1;
                let c = self.at[a].minus(self.at[b]).minus(banned);
                if c == Lits::default() {
                    return Some((c, 0));
                }
                if c.0.iter().zip(&taken.0).all(|(x, y)| x & y == 0) {
                    taken = taken.union(c);
                    independent += 1;
                }
                if best.is_none_or(|x| c.count() < x.count()) {
                    best = Some(c);
                }
                seen += 1;
            }
            if seen >= SAMPLE {
                break;
            }
        }
        best.map(|c| (c, independent))
    }

    /// `stack` holds one row of open target-zero points per depth.
    fn go(&mut self, chosen: &mut Vec<usize>, weight: usize, stack: &mut [u128], banned: Lits) {
        self.nodes += 1;
        if self.nodes > self.limit {
            return;
        }
        let width = self.ones.len();
        let (left, deeper) = stack.split_at_mut(width);
        let Some((candidates, independent)) = self.choose(left, banned) else {
            let mut s = Lits::default();
            chosen.iter().for_each(|&l| s.insert(l));
            self.found.push(s);
            return;
        };
        if weight + independent > self.budget {
            return;
        }
        let mut banned = banned;
        for l in candidates.iter() {
            let w = weight + Literals::weight(l);
            if w <= self.budget {
                let on = self.on[l];
                for ((open, &was), &a) in deeper.iter_mut().zip(left.iter()).zip(&self.ones) {
                    *open = if on >> a & 1 == 1 { was & on } else { was };
                }
                chosen.push(l);
                self.go(chosen, w, deeper, banned);
                chosen.pop();
            }
            // Later branches must split this pair some other way.
            banned.insert(l);
        }
    }
}

pub fn covers(pb: &Problem, lits: &Literals, budget: usize, limit: u64) -> Covers {
    let zero = Sig { p: !pb.target.p & pb.mask, q: !pb.target.q & pb.mask };
    covers_over(pb, lits, pb.target, zero, budget, limit)
}

/// The two inputs a constant-free program answers without any observation. They take the last bit of
/// each plane, so tasks with 64 worlds go without them (sound, only less pruning).
const ALL_ZERO: usize = 63;
const ALL_ONE: usize = 127;

/// `covers` over a chosen set of target-one and target-zero observation points.
pub fn covers_over(pb: &Problem, lits: &Literals, one: Sig, zero: Sig, budget: usize, limit: u64) -> Covers {
    let spare = pb.mask >> ALL_ZERO & 1 == 0;
    let mut on: Vec<u128> = lits.sigs.iter().map(|&s| points(s)).collect();
    if spare {
        on.iter_mut().for_each(|m| *m |= 1 << ALL_ONE);
    }
    let mut at = vec![Lits::default(); 128];
    for (l, &mask) in on.iter().enumerate() {
        (0..128).filter(|i| mask >> i & 1 == 1).for_each(|i| at[i].insert(l));
    }
    let mut one = points(one);
    let mut zero = points(zero);
    if spare {
        one |= 1 << ALL_ONE;
        zero |= 1 << ALL_ZERO;
    }
    let ones: Vec<usize> = (0..128).filter(|i| one >> i & 1 == 1).collect();
    // Every chosen literal weighs at least one, so no path is deeper than the budget.
    let mut stack = vec![zero; ones.len() * (budget + 1)];
    // With no target-one or no target-zero point every literal set separates vacuously, including
    // the empty one; a program still needs one literal.
    let mut s = Search { at, on, ones, budget, found: Vec::new(), nodes: 0, limit };
    s.go(&mut Vec::new(), 0, &mut stack, Lits::default());
    let truncated = s.nodes > s.limit;
    let mut found = s.found;
    found.sort_by_key(|c| (c.weight(), *c));
    let mut minimal: Vec<Lits> = Vec::new();
    for c in found {
        if !minimal.iter().any(|m| m.subset_of(c)) {
            minimal.push(c);
        }
    }
    Covers { minimal, budget, truncated, nodes: s.nodes }
}
