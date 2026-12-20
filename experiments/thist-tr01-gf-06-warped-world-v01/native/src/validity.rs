//! Continued validity of rankings across revisions of a warped forest. Every sound engine must return exactly
//! the ranking of stateless recomputation. `LowerBound { unsound_immunity: true }` is the deliberate negative
//! control that treats an immune query as validating every cached pair.

use crate::forest::{direct, distance, eval_front, fronts_from, via, Field, Tree, NONE};
use crate::route::homogeneous_cost;
use std::collections::BTreeMap;

#[derive(Clone, Debug)]
pub struct Query {
    pub p: u32,
    pub cands: Vec<(u32, f64)>,
    pub k: usize,
}

pub type Ranking = Vec<(f64, u32)>;

pub fn top_k(values: impl Iterator<Item = (f64, u32)>, k: usize) -> Ranking {
    let mut best: Ranking = Vec::with_capacity(k + 1);
    for (v, i) in values {
        // an undefined distance has no place in an order; refuse it rather than rank it
        assert!(!v.is_nan(), "undefined distance for candidate {i}");
        if best.len() == k && (v, i) >= (best[k - 1].0, best[k - 1].1) {
            continue;
        }
        let pos = best.partition_point(|&(x, j)| x < v || (x == v && j < i));
        best.insert(pos, (v, i));
        best.truncate(k);
    }
    best
}

#[derive(Default, Clone, Debug)]
pub struct Work {
    /// itinerary cost (or path length) evaluations
    pub itineraries: u64,
    pub immune: u64,
    pub repaired: u64,
    pub full: u64,
    pub candidate_rescans: u64,
}

pub fn stateless_enum(t: &Tree, f: &Field, q: &Query, w: &mut Work) -> Ranking {
    w.full += 1;
    w.itineraries += (q.cands.len() * (f.hubs().len() + 1)) as u64;
    top_k(q.cands.iter().enumerate().map(|(i, &(v, th))| (distance(t, f, q.p, v, th).0, i as u32)), q.k)
}

pub fn stateless_front(t: &Tree, f: &Field, q: &Query, w: &mut Work) -> Ranking {
    w.full += 1;
    let fronts = fronts_from(t, f, q.p);
    w.itineraries += q.cands.iter().map(|&(v, _)| fronts[v as usize].len() as u64 + 1).sum::<u64>();
    top_k(
        q.cands
            .iter()
            .enumerate()
            .map(|(i, &(v, th))| (eval_front(&fronts[v as usize], direct(t, f, q.p, v, th), 0.0, f.w, th), i as u32)),
        q.k,
    )
}

/// Net point changes since a cursor as (vertex, cost at the cursor). Entries that returned to their old value
/// are dropped.
pub fn net_changes(journal: &[(u32, f64)], f: &Field, cursor: usize) -> Vec<(u32, f64)> {
    let mut first: BTreeMap<u32, f64> = BTreeMap::new();
    for &(v, old) in &journal[cursor..] {
        first.entry(v).or_insert(old);
    }
    first.into_iter().filter(|&(v, old)| f.well[v as usize] != old).collect()
}

/// No path touching an edited vertex can reach the kth value: the decision (not every pair) survives.
fn immune(t: &Tree, q: &Query, rank: &Ranking, z: u32) -> bool {
    rank.len() == q.k && t.dist(q.p, z) > rank[q.k - 1].0
}

fn all_immune(t: &Tree, q: &Query, rank: &Ranking, unseen: &[(u32, f64)]) -> bool {
    unseen.iter().all(|&(c, _)| immune(t, q, rank, c))
}

// ---------------------------------------------------------------- witness floor

/// Per-pair evidence: the two cheapest wells seen and a lower bound (`floor`) on all the others.
#[derive(Clone, Copy, Debug)]
pub struct Slot {
    direct: f64,
    v: [f64; 2],
    h: [u32; 2],
    floor: f64,
}

impl Slot {
    fn insert(&mut self, val: f64, hub: u32) {
        if val < self.v[0] {
            self.floor = self.floor.min(self.v[1]);
            self.v = [val, self.v[0]];
            self.h = [hub, self.h[0]];
        } else if val < self.v[1] {
            self.floor = self.floor.min(self.v[1]);
            self.v[1] = val;
            self.h[1] = hub;
        } else {
            self.floor = self.floor.min(val);
        }
    }
    fn remove(&mut self, hub: u32) {
        if self.h[0] == hub {
            self.v = [self.v[1], f64::INFINITY];
            self.h = [self.h[1], NONE];
        } else if self.h[1] == hub {
            self.v[1] = f64::INFINITY;
            self.h[1] = NONE;
        }
    }
    fn upper(&self) -> f64 {
        self.direct.min(self.v[0])
    }
    /// exact distance when the best held value is not above the floor
    fn value(&self) -> Option<f64> {
        let best = self.direct.min(self.v[0]);
        (best <= self.floor).then_some(best)
    }
}

fn scan(t: &Tree, f: &Field, p: u32, v: u32, theta: f64, w: &mut Work) -> Slot {
    let mut s = Slot { direct: direct(t, f, p, v, theta), v: [f64::INFINITY; 2], h: [NONE; 2], floor: f64::INFINITY };
    for &z in f.hubs() {
        s.insert(via(t, f, p, v, z, f.well[z as usize], theta), z);
    }
    w.itineraries += f.hubs().len() as u64 + 1;
    s
}

pub struct Witness {
    pub slots: Vec<Slot>,
    pub rank: Ranking,
    cursor: usize,
    /// journal position up to which `rank` has been shown current
    seen: usize,
    pub use_immunity: bool,
    /// rescan an unresolved pair only if its certified lower bound can reach the current kth upper bound
    pub lazy: bool,
    /// reseed every pair from one front pass when rescanning would cost more than this many itineraries per
    /// vertex (None disables the fallback)
    pub reseed_above: Option<f64>,
}

impl Witness {
    pub fn new(t: &Tree, f: &Field, q: &Query, journal_len: usize, use_immunity: bool, w: &mut Work) -> Witness {
        let slots: Vec<Slot> = q.cands.iter().map(|&(v, th)| scan(t, f, q.p, v, th, w)).collect();
        let rank = top_k(slots.iter().enumerate().map(|(i, s)| (s.value().expect("fresh"), i as u32)), q.k);
        Witness { slots, rank, cursor: journal_len, seen: journal_len, use_immunity, lazy: false, reseed_above: None }
    }

    /// Every edit must already be applied to `f` and appended to `journal`. The caller may skip any number of
    /// observations: immunity is decided over every entry the ranking has not yet been shown current for.
    pub fn update(&mut self, t: &Tree, f: &Field, q: &Query, journal: &[(u32, f64)], w: &mut Work) -> &Ranking {
        if self.use_immunity && all_immune(t, q, &self.rank, &journal[self.seen..]) {
            self.seen = journal.len();
            w.immune += 1;
            return &self.rank;
        }
        self.seen = journal.len();
        w.repaired += 1;
        let changes = net_changes(journal, f, self.cursor);
        self.cursor = journal.len();
        for (i, s) in self.slots.iter_mut().enumerate() {
            let (v, th) = q.cands[i];
            for &(c, _) in &changes {
                s.remove(c);
                let m = f.well[c as usize];
                if m < f.w {
                    s.insert(via(t, f, q.p, v, c, m, th), c);
                    w.itineraries += 1;
                }
            }
            if !self.lazy && s.value().is_none() {
                w.candidate_rescans += 1;
                *s = scan(t, f, q.p, v, th, w);
            }
        }
        if self.lazy {
            // every held value is feasible, so the kth smallest of them bounds the new kth distance
            let ub = top_k(self.slots.iter().enumerate().map(|(i, s)| (s.upper(), i as u32)), q.k);
            let u = if ub.len() == q.k { ub[q.k - 1].0 } else { f64::INFINITY };
            if let Some(limit) = self.reseed_above {
                let need = self.slots.iter().filter(|s| s.value().is_none() && s.floor <= u).count();
                if need as f64 * f.hubs().len() as f64 > limit * t.n() as f64 {
                    w.full += 1;
                    self.reseed(t, f, q, w);
                }
            }
            for (i, s) in self.slots.iter_mut().enumerate() {
                if s.value().is_none() && s.floor <= u {
                    let (v, th) = q.cands[i];
                    w.candidate_rescans += 1;
                    *s = scan(t, f, q.p, v, th, w);
                }
            }
        }
        // pairs still unresolved are certified to lie above the kth distance
        self.rank = top_k(self.slots.iter().enumerate().filter_map(|(i, s)| s.value().map(|v| (v, i as u32))), q.k);
        &self.rank
    }
}

impl Witness {
    /// Exact values for every pair from one front pass. Only the best well is retained, with the value itself
    /// as the floor for all other wells, so a later change of that well leaves the pair unresolved, not wrong.
    fn reseed(&mut self, t: &Tree, f: &Field, q: &Query, w: &mut Work) {
        let fronts = fronts_from(t, f, q.p);
        for (i, s) in self.slots.iter_mut().enumerate() {
            let (v, th) = q.cands[i];
            let mut best = (s.direct, NONE);
            let mut pathwise = f64::INFINITY;
            for &(l, m, z) in &fronts[v as usize] {
                let c = homogeneous_cost(l, f.w, m, th);
                if c < pathwise {
                    pathwise = c;
                }
                if c < best.0 {
                    best = (c, z);
                }
            }
            w.itineraries += fronts[v as usize].len() as u64 + 1;
            *s = if best.1 == NONE {
                Slot { direct: s.direct, v: [f64::INFINITY; 2], h: [NONE; 2], floor: pathwise.max(s.direct) }
            } else {
                Slot { direct: s.direct, v: [best.0, f64::INFINITY], h: [best.1, NONE], floor: best.0 }
            };
        }
    }
}

impl Witness {
    /// Cache built from one front pass instead of one scan per pair (one retained witness instead of two).
    pub fn from_front(t: &Tree, f: &Field, q: &Query, journal_len: usize, w: &mut Work) -> Witness {
        let slots = q
            .cands
            .iter()
            .map(|&(v, th)| Slot { direct: direct(t, f, q.p, v, th), v: [f64::INFINITY; 2], h: [NONE; 2], floor: f64::INFINITY })
            .collect();
        let mut me = Witness { slots, rank: vec![], cursor: journal_len, seen: journal_len, use_immunity: true, lazy: true, reseed_above: Some(4.0) };
        me.reseed(t, f, q, w);
        me.rank = top_k(me.slots.iter().enumerate().map(|(i, s)| (s.value().expect("reseeded"), i as u32)), q.k);
        me
    }
}

// ---------------------------------------------------------------- Pass III engine: lower-bound transport

#[derive(Clone, Copy)]
struct Pair {
    lower: f64,
    exact: bool,
}

pub struct LowerBound {
    pairs: Vec<Pair>,
    pub rank: Ranking,
    cursor: usize,
    /// journal position up to which `rank` has been shown current
    seen: usize,
    /// apply the structural term min(lambda, H_delta); without it only the ratio term remains
    pub use_structural: bool,
    pub unsound_immunity: bool,
    /// recompute everything when more than this fraction of candidates would need refinement
    pub bypass: f64,
}

impl LowerBound {
    pub fn new(t: &Tree, f: &Field, q: &Query, journal_len: usize, w: &mut Work) -> LowerBound {
        let pairs: Vec<Pair> = q
            .cands
            .iter()
            .map(|&(v, th)| {
                w.itineraries += f.hubs().len() as u64 + 1;
                Pair { lower: distance(t, f, q.p, v, th).0, exact: true }
            })
            .collect();
        let rank = top_k(pairs.iter().enumerate().map(|(i, p)| (p.lower, i as u32)), q.k);
        LowerBound { pairs, rank, cursor: journal_len, seen: journal_len, use_structural: true, unsound_immunity: false, bypass: 0.5 }
    }

    /// Same starting values as `new`, from one front pass.
    pub fn from_front(t: &Tree, f: &Field, q: &Query, journal_len: usize, w: &mut Work) -> LowerBound {
        let fronts = fronts_from(t, f, q.p);
        let pairs: Vec<Pair> = q
            .cands
            .iter()
            .map(|&(v, th)| {
                w.itineraries += fronts[v as usize].len() as u64 + 1;
                Pair { lower: eval_front(&fronts[v as usize], direct(t, f, q.p, v, th), 0.0, f.w, th), exact: true }
            })
            .collect();
        let rank = top_k(pairs.iter().enumerate().map(|(i, p)| (p.lower, i as u32)), q.k);
        LowerBound { pairs, rank, cursor: journal_len, seen: journal_len, use_structural: true, unsound_immunity: false, bypass: 0.5 }
    }

    pub fn update(&mut self, t: &Tree, f: &Field, q: &Query, journal: &[(u32, f64)], w: &mut Work) -> &Ranking {
        if all_immune(t, q, &self.rank, &journal[self.seen..]) {
            self.seen = journal.len();
            w.immune += 1;
            if self.unsound_immunity {
                self.cursor = journal.len();
            }
            return &self.rank;
        }
        self.seen = journal.len();
        let changes = net_changes(journal, f, self.cursor);
        self.cursor = journal.len();
        // global lower ratio of the net change; the base metric is unscaled so it can never exceed 1
        let a = changes.iter().fold(1.0f64, |a, &(c, old)| {
            let new = f.well[c as usize].min(f.w);
            a.min(new / old.min(f.w))
        });
        for (i, pr) in self.pairs.iter_mut().enumerate() {
            let (v, _) = q.cands[i];
            let h = changes.iter().fold(f64::INFINITY, |h, &(c, _)| h.min(t.dist(q.p, c) + t.dist(c, v)));
            w.itineraries += changes.len() as u64;
            if h > pr.lower {
                continue; // no changed path can undercut the stored value: exactness is preserved
            }
            let structural = if self.use_structural { pr.lower.min(h) } else { 0.0 };
            pr.lower = (a * pr.lower).max(structural);
            pr.exact = false;
        }
        let refresh = |i: usize, pairs: &mut Vec<Pair>, w: &mut Work| {
            if !pairs[i].exact {
                let (v, th) = q.cands[i];
                pairs[i] = Pair { lower: distance(t, f, q.p, v, th).0, exact: true };
                w.itineraries += f.hubs().len() as u64 + 1;
                w.candidate_rescans += 1;
            }
        };
        // a feasible kth upper bound for the new generation: the old winners, recomputed
        let old: Vec<usize> = self.rank.iter().map(|&(_, i)| i as usize).collect();
        for &i in &old {
            refresh(i, &mut self.pairs, w);
        }
        let u = if old.len() == q.k { old.iter().map(|&i| self.pairs[i].lower).fold(0.0, f64::max) } else { f64::INFINITY };
        let need: Vec<usize> = (0..self.pairs.len()).filter(|&i| !self.pairs[i].exact && self.pairs[i].lower <= u).collect();
        if need.len() as f64 > self.bypass * self.pairs.len() as f64 {
            w.full += 1;
            for i in 0..self.pairs.len() {
                refresh(i, &mut self.pairs, w);
            }
        } else {
            w.repaired += 1;
            for i in need {
                refresh(i, &mut self.pairs, w);
            }
        }
        self.rank = top_k(self.pairs.iter().enumerate().filter(|(_, p)| p.exact).map(|(i, p)| (p.lower, i as u32)), q.k);
        &self.rank
    }

    /// Stored values that exceed the true current distance (diagnostic; must be zero when sound).
    pub fn bound_violations(&self, t: &Tree, f: &Field, q: &Query) -> usize {
        self.pairs
            .iter()
            .enumerate()
            .filter(|(i, p)| {
                let (v, th) = q.cands[*i];
                p.lower > distance(t, f, q.p, v, th).0 * (1.0 + 1e-12)
            })
            .count()
    }
}
