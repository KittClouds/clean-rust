//! What the observations determine about meaning, separately from what is cheapest to build.
//!
//! The observations are points of the doubled world set (`support`). Over a literal set `S` the
//! admissible functions form an interval: `low` is one exactly above some positive point, `high` is
//! zero exactly below some negative point. Meaning is identified relative to `S` when they agree on
//! all `2^|S|` inputs; where they differ, an observation at that input would resolve something.
//!
//! Programs have no constants, so every admissible function is one at the all-one input and zero at
//! the all-zero input: both count as given.

use grimoire_gr04r::{Problem, Sig};

use crate::support::{Literals, Lits, covers, covers_over};

fn points(s: Sig) -> u128 {
    u128::from(s.p) | u128::from(s.q) << 64
}

/// The literals that are one at each observation point, split by the target's value there.
pub fn observations(pb: &Problem, lits: &Literals) -> (Vec<Lits>, Vec<Lits>) {
    let at = |i: usize| {
        let mut s = Lits::default();
        (0..lits.sigs.len()).filter(|&l| points(lits.sigs[l]) >> i & 1 == 1).for_each(|l| s.insert(l));
        s
    };
    let (mut ones, mut zeros) = (Vec::new(), Vec::new());
    for i in (0..128).filter(|i| points(Sig { p: pb.mask, q: pb.mask }) >> i & 1 == 1) {
        if points(pb.target) >> i & 1 == 1 { ones.push(at(i)) } else { zeros.push(at(i)) }
    }
    (ones, zeros)
}

/// A pair of points no monotone function of any literals can tell apart: the unrestricted
/// obstruction. `None` when some function fits.
pub fn obstruction(pb: &Problem, lits: &Literals) -> Option<(Lits, Lits)> {
    let (mut ones, mut zeros) = observations(pb, lits);
    let all = (0..lits.sigs.len()).fold(Lits::default(), |mut s, l| {
        s.insert(l);
        s
    });
    ones.push(all);
    zeros.push(Lits::default());
    ones.iter().find_map(|&a| zeros.iter().find(|&&b| a.subset_of(b)).map(|&b| (a, b)))
}

/// For a task with no program within the size bound: a small set of observation points that already
/// has none. Returns (target-one points, target-zero points); the caller can re-check it.
pub fn bounded_core(pb: &Problem, lits: &Literals, budget: usize, limit: u64) -> Option<(Sig, Sig)> {
    let zero = Sig { p: !pb.target.p & pb.mask, q: !pb.target.q & pb.mask };
    let none = |one: Sig, zero: Sig| {
        let c = covers_over(pb, lits, one, zero, budget, limit);
        !c.truncated && c.minimal.is_empty()
    };
    if !none(pb.target, zero) {
        return None;
    }
    let (mut one, mut zero) = (pb.target, zero);
    for i in 0..128u32 {
        let drop = |s: Sig| Sig {
            p: if i < 64 { s.p & !(1 << i) } else { s.p },
            q: if i >= 64 { s.q & !(1 << (i - 64)) } else { s.q },
        };
        if drop(one) != one && none(drop(one), zero) {
            one = drop(one);
        }
        if drop(zero) != zero && none(one, drop(zero)) {
            zero = drop(zero);
        }
    }
    Some((one, zero))
}

/// The admissible functions over one literal set.
#[derive(Debug, Clone)]
pub struct Interval {
    pub support: Lits,
    /// Inclusion-minimal inputs on which every admissible function is one.
    pub low: Vec<Lits>,
    /// Inputs on which admissible functions disagree.
    pub open: usize,
    /// `2^|S|`.
    pub inputs: usize,
    /// One such input, if any: the observation that would decide it.
    pub query: Option<Lits>,
}

pub fn interval(pb: &Problem, lits: &Literals, support: Lits) -> Interval {
    let (ones, zeros) = observations(pb, lits);
    let inside = |p: Lits| support.minus(support.minus(p));
    let ones: Vec<Lits> = ones.into_iter().map(inside).chain([support]).collect();
    let zeros: Vec<Lits> = zeros.into_iter().map(inside).chain([Lits::default()]).collect();
    let members: Vec<usize> = support.iter().collect();
    assert!(members.len() <= 20, "support too wide to enumerate");
    let (mut open, mut query) = (0, None);
    for k in 0..1usize << members.len() {
        let mut x = Lits::default();
        members.iter().enumerate().filter(|(i, _)| k >> i & 1 == 1).for_each(|(_, &l)| x.insert(l));
        let low = ones.iter().any(|&a| a.subset_of(x));
        let high = !zeros.iter().any(|&b| x.subset_of(b));
        if low != high {
            open += 1;
            query.get_or_insert(x);
        }
    }
    let mut low: Vec<Lits> = ones.clone();
    low.sort_by_key(|s| (s.count(), *s));
    low.dedup();
    let mut minimal: Vec<Lits> = Vec::new();
    for s in low {
        if !minimal.iter().any(|m| m.subset_of(s)) {
            minimal.push(s);
        }
    }
    Interval { support, low: minimal, open, inputs: 1 << members.len(), query }
}

/// Summary over every minimal support within the size bound.
#[derive(Debug, Clone)]
pub struct Meaning {
    pub supports: usize,
    /// Supports whose interval is a single function.
    pub determined: usize,
    /// Exactly one minimal support and its interval is one function. This is NOT identification: a
    /// consistent program within the size bound may use literals beyond every minimal support and mean
    /// something else (`receipts/discrepancy-a001`, task `w4-harmful-04`).
    pub unique_over_minimal_supports: bool,
    pub truncated: bool,
}

pub fn meaning(pb: &Problem, lits: &Literals, budget: usize, limit: u64) -> Meaning {
    let c = covers(pb, lits, budget, limit);
    let determined =
        c.minimal.iter().filter(|s| s.count() <= 12 && interval(pb, lits, **s).open == 0).count();
    Meaning {
        supports: c.minimal.len(),
        determined,
        unique_over_minimal_supports: c.minimal.len() == 1 && determined == 1,
        truncated: c.truncated,
    }
}
