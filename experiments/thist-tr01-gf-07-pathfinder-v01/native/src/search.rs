//! Stateless Pathfinder search arms over the homogeneous-edge vertex-well model.
//!
//! Objective: D(p,x) = min{ C0 = hypot(d(p,x) e, W theta), min_v C_v = F((a_v + d(v,x)) e, m_v, theta) },
//! a_v = d(p,v), ranked over distinct identities (minimum over admitted occurrences), ties by identity id,
//! winning occurrence by (value, occurrence id).
//!
//! Canonical evaluator (`Ctx::exact`): wells in (a_v, index) order, a well is skipped when its structural
//! length alone already reaches the running minimum (F >= l). Every arm reports values from this evaluator,
//! so rankings agree bit-for-bit; bounds are used only to decide what needs evaluating, and exclusion needs
//! a margin of `route::GUARD` (relative) over the incumbent kth value.

use crate::pop::{Field, Pop, Query};
use crate::route::{excluded, Warp};
use crate::tree::{Tree, NONE};
use crate::util::angle;
use std::cmp::Ordering;
use std::collections::BinaryHeap;

#[derive(Default, Clone, Debug)]
pub struct Work {
    /// tree nodes whose distance from a source was computed (traversals, balls, transforms count per node)
    pub visits: u64,
    /// semantic observations (one 768-d dot product each)
    pub dots: u64,
    /// well route lengths obtained by LCA (one tree-distance query each)
    pub route_tests: u64,
    /// warped well-route evaluations F
    pub route_evals: u64,
    /// direct-route evaluations
    pub direct: u64,
    /// cheap lower-bound evaluations (relaxed, grouped, frontier)
    pub bounds: u64,
    /// candidates resolved by the canonical evaluator
    pub exact: u64,
    /// sorted-access pops from any stream or bound heap
    pub pops: u64,
}

impl Work {
    pub fn json(&self) -> serde_json::Value {
        serde_json::json!({"visits": self.visits, "dots": self.dots, "route_tests": self.route_tests, "route_evals": self.route_evals,
            "direct": self.direct, "bounds": self.bounds, "exact": self.exact, "pops": self.pops})
    }
    pub fn add(&mut self, o: &Work) {
        self.visits += o.visits;
        self.dots += o.dots;
        self.route_tests += o.route_tests;
        self.route_evals += o.route_evals;
        self.direct += o.direct;
        self.bounds += o.bounds;
        self.exact += o.exact;
        self.pops += o.pops;
    }
}

/// (value, identity, occurrence)
pub type Ranking = Vec<(f64, u32, u32)>;

#[derive(Clone, Debug)]
pub struct Outcome {
    pub ranking: Ranking,
    /// certified lower bound on every admitted identity outside the ranking (infinity if none remain)
    pub floor: f64,
}

/// Per-query context shared by all arms: well order and query-side well distances.
pub struct Ctx<'a> {
    pub t: &'a Tree,
    pub pop: &'a Pop,
    pub f: &'a Field,
    pub q: &'a Query,
    /// wells sorted by (a_v, index): (node, m, b, a_v)
    pub wells: Vec<(u32, f64, f64, u64)>,
    pub m_star: f64,
    pub warp: Warp,
}

impl<'a> Ctx<'a> {
    pub fn new(t: &'a Tree, pop: &'a Pop, f: &'a Field, q: &'a Query, w: &mut Work) -> Ctx<'a> {
        let mut wells: Vec<(u32, f64, f64, u64, usize)> =
            f.wells.iter().enumerate().map(|(i, &(v, m))| (v, m, f.warp.b(m), t.dist(q.p, v), i)).collect();
        w.route_tests += wells.len() as u64;
        wells.sort_by(|a, b| a.3.cmp(&b.3).then(a.4.cmp(&b.4)));
        Ctx { t, pop, f, q, wells: wells.into_iter().map(|x| (x.0, x.1, x.2, x.3)).collect(), m_star: f.m_star(), warp: f.warp }
    }

    #[inline]
    pub fn theta(&self, o: usize, w: &mut Work) -> f64 {
        w.dots += 1;
        angle(&self.q.u, self.pop.row(o))
    }

    /// canonical exact value of occurrence o, given its structural distance dp and angle th
    pub fn exact(&self, o: usize, dp: u64, th: f64, w: &mut Work) -> f64 {
        w.exact += 1;
        w.direct += 1;
        let e = self.f.e;
        let x = self.pop.node[o];
        let mut cur = self.warp.direct(dp as f64 * e, th);
        for &(v, m, b, a) in &self.wells {
            if a as f64 * e >= cur {
                break;
            }
            w.route_tests += 1;
            let l = (a + self.t.dist(v, x)) as f64 * e;
            if l >= cur {
                continue;
            }
            w.route_evals += 1;
            let c = self.warp.f(l, m, b, th);
            if c < cur {
                cur = c;
            }
        }
        cur
    }

    /// relaxed lower bound F(d, m*, theta) (cheapest well available along the direct itinerary)
    #[inline]
    pub fn relaxed(&self, dp: u64, th: f64, w: &mut Work) -> f64 {
        w.bounds += 1;
        self.warp.fm(dp as f64 * self.f.e, self.m_star, th)
    }
}

/// Distinct-identity top-k with per-identity best occurrence.
pub struct TopK {
    pub k: usize,
    pub items: Vec<(f64, u32, u32)>,
    best: Vec<(f64, u32)>,
}

impl TopK {
    pub fn new(k: usize, n_ident: usize) -> TopK {
        TopK { k, items: Vec::with_capacity(k + 1), best: vec![(f64::INFINITY, NONE); n_ident] }
    }
    #[inline]
    pub fn u(&self) -> f64 {
        if self.items.len() == self.k { self.items[self.k - 1].0 } else { f64::INFINITY }
    }
    pub fn best(&self, ident: u32) -> f64 {
        self.best[ident as usize].0
    }
    pub fn offer(&mut self, val: f64, ident: u32, occ: u32) {
        let b = &mut self.best[ident as usize];
        if (val, occ) >= (b.0, b.1) && b.1 != NONE {
            return;
        }
        *b = (val, occ);
        if let Some(i) = self.items.iter().position(|x| x.1 == ident) {
            self.items[i] = (val, ident, occ);
        } else if self.items.len() < self.k || cmp(&(val, ident, occ), self.items.last().unwrap()) == Ordering::Less {
            self.items.push((val, ident, occ));
        } else {
            return;
        }
        self.items.sort_by(cmp);
        self.items.truncate(self.k);
    }
    /// minimum known value among identities outside the ranking
    pub fn outside_min(&self) -> f64 {
        let mut m = f64::INFINITY;
        for (i, &(v, o)) in self.best.iter().enumerate() {
            if o != NONE && v < m && !self.items.iter().any(|x| x.1 == i as u32) {
                m = v;
            }
        }
        m
    }
}

pub fn cmp(a: &(f64, u32, u32), b: &(f64, u32, u32)) -> Ordering {
    a.0.total_cmp(&b.0).then(a.1.cmp(&b.1))
}

/// min-heap entry keyed by (bound, occurrence)
#[derive(PartialEq)]
struct H(f64, u32);
impl Eq for H {}
impl PartialOrd for H {
    fn partial_cmp(&self, o: &Self) -> Option<Ordering> {
        Some(self.cmp(o))
    }
}
impl Ord for H {
    fn cmp(&self, o: &Self) -> Ordering {
        o.0.total_cmp(&self.0).then(o.1.cmp(&self.1))
    }
}

/// Bound-ordered refinement: candidates (occ, dp, theta, lower) are resolved in increasing lower bound until
/// the next bound is excluded by the incumbent kth value. Returns the floor for unresolved candidates.
fn refine(cx: &Ctx, cands: Vec<(u32, u64, f64, f64)>, top: &mut TopK, w: &mut Work) -> f64 {
    let mut data = Vec::with_capacity(cands.len());
    let mut heap = BinaryHeap::with_capacity(cands.len());
    for (i, c) in cands.into_iter().enumerate() {
        heap.push(H(c.3, i as u32));
        data.push(c);
    }
    while let Some(H(lb, i)) = heap.pop() {
        w.pops += 1;
        if excluded(lb, top.u()) {
            return lb;
        }
        let (o, dp, th, _) = data[i as usize];
        let v = cx.exact(o as usize, dp, th, w);
        top.offer(v, cx.pop.ident[o as usize], o);
    }
    f64::INFINITY
}

fn finish(top: TopK, floor: f64) -> Outcome {
    let f = floor.min(top.outside_min());
    Outcome { ranking: top.items, floor: f }
}

/// A0: every admitted occurrence, every well term, one full traversal per well (the vectorised exhaustive
/// baseline). Same skip rule as the canonical evaluator, so values are identical.
pub fn exhaustive(t: &Tree, pop: &Pop, f: &Field, q: &Query, w: &mut Work) -> Outcome {
    let cx = Ctx::new(t, pop, f, q, w);
    let e = f.e;
    let dp = t.sssp(q.p);
    w.visits += t.n as u64;
    let occ: Vec<usize> = (0..pop.len()).filter(|&o| q.admits(o)).collect();
    let th: Vec<f64> = occ.iter().map(|&o| cx.theta(o, w)).collect();
    let mut cur: Vec<f64> = occ.iter().zip(&th).map(|(&o, &t)| cx.warp.direct(dp[pop.node[o] as usize] as f64 * e, t)).collect();
    w.direct += occ.len() as u64;
    for &(v, m, b, a) in &cx.wells {
        let dv = t.sssp(v);
        w.visits += t.n as u64;
        for (i, &o) in occ.iter().enumerate() {
            w.route_tests += 1;
            let l = (a + dv[pop.node[o] as usize]) as f64 * e;
            if l >= cur[i] {
                continue;
            }
            w.route_evals += 1;
            let c = cx.warp.f(l, m, b, th[i]);
            if c < cur[i] {
                cur[i] = c;
            }
        }
    }
    let mut top = TopK::new(q.k, pop.n_ident);
    for (i, &o) in occ.iter().enumerate() {
        top.offer(cur[i], pop.ident[o], o as u32);
    }
    w.exact += occ.len() as u64;
    finish(top, f64::INFINITY)
}

/// A0': every admitted occurrence through the canonical evaluator (LCA per well route, early break).
pub fn scan(t: &Tree, pop: &Pop, f: &Field, q: &Query, w: &mut Work) -> Outcome {
    let cx = Ctx::new(t, pop, f, q, w);
    let dp = t.sssp(q.p);
    w.visits += t.n as u64;
    let mut top = TopK::new(q.k, pop.n_ident);
    for o in 0..pop.len() {
        if q.admits(o) {
            let th = cx.theta(o, w);
            let v = cx.exact(o, dp[pop.node[o] as usize], th, w);
            top.offer(v, pop.ident[o], o as u32);
        }
    }
    finish(top, f64::INFINITY)
}

/// RelaxedRouteScreen, bound-ordered: one semantic pass, one structural pass, relaxed lower bounds for all,
/// then exact resolution in bound order until the next bound is excluded.
pub fn relaxed(t: &Tree, pop: &Pop, f: &Field, q: &Query, w: &mut Work) -> Outcome {
    let cx = Ctx::new(t, pop, f, q, w);
    let dp = t.sssp(q.p);
    w.visits += t.n as u64;
    let mut cands = Vec::with_capacity(pop.len());
    for o in 0..pop.len() {
        if q.admits(o) {
            let th = cx.theta(o, w);
            let d = dp[pop.node[o] as usize];
            cands.push((o as u32, d, th, cx.relaxed(d, th, w)));
        }
    }
    let mut top = TopK::new(q.k, pop.n_ident);
    let fl = refine(&cx, cands, &mut top, w);
    finish(top, fl)
}

/// Structural seeds: occurrences met by a best-first traversal from p until k distinct identities are seen
/// (all occurrences at the last distance level are included, so ties are not cut arbitrarily).
fn seeds(cx: &Ctx, w: &mut Work) -> Vec<(u32, u64)> {
    let t = cx.t;
    let mut heap = BinaryHeap::new();
    let mut seen = std::collections::HashSet::new();
    let mut idents = std::collections::HashSet::new();
    let mut out = vec![];
    heap.push(std::cmp::Reverse((0u64, cx.q.p)));
    seen.insert(cx.q.p);
    let mut stop_at = u64::MAX;
    while let Some(std::cmp::Reverse((d, v))) = heap.pop() {
        w.pops += 1;
        if d > stop_at {
            break;
        }
        w.visits += 1;
        for &o in cx.pop.occ_at(v) {
            if cx.q.admits(o as usize) {
                out.push((o, d));
                idents.insert(cx.pop.ident[o as usize]);
            }
        }
        if idents.len() >= cx.q.k && stop_at == u64::MAX {
            stop_at = d;
        }
        for &(u, wu) in &t.adj[t.off[v as usize] as usize..t.off[v as usize + 1] as usize] {
            if seen.insert(u) {
                heap.push(std::cmp::Reverse((d + wu as u64, u)));
            }
        }
    }
    out
}

/// Integer structural budget admitting every distance d with d e not excluded against U.
pub fn budget(u: f64, e: f64) -> u64 {
    if !u.is_finite() {
        return u64::MAX;
    }
    let mut h = ((u * (1.0 + crate::route::GUARD)) / e).floor() as u64;
    while excluded(h as f64 * e, u) && h > 0 {
        h -= 1;
    }
    while !excluded((h + 1) as f64 * e, u) {
        h += 1;
    }
    h
}

/// Single competitive ball: structural seeds give U0; one pruned traversal of B(p, U0) admits every
/// candidate that any well could make competitive (B(v, U - a_v) is inside B(p, U)); bound-ordered refinement
/// inside the ball with relaxed bounds.
pub fn ball(t: &Tree, pop: &Pop, f: &Field, q: &Query, w: &mut Work) -> Outcome {
    let cx = Ctx::new(t, pop, f, q, w);
    let mut top = TopK::new(q.k, pop.n_ident);
    let sd = seeds(&cx, w);
    let mut done = std::collections::HashSet::new();
    for &(o, d) in &sd {
        let th = cx.theta(o as usize, w);
        let v = cx.exact(o as usize, d, th, w);
        top.offer(v, pop.ident[o as usize], o);
        done.insert(o);
    }
    let mut nodes = vec![];
    let bud = budget(top.u(), f.e);
    t.ball(q.p, bud, &mut nodes, &mut w.visits);
    let mut cands = vec![];
    for &(v, d) in &nodes {
        for &o in pop.occ_at(v) {
            if q.admits(o as usize) && !done.contains(&o) {
                let th = cx.theta(o as usize, w);
                cands.push((o, d, th, cx.relaxed(d, th, w)));
            }
        }
    }
    let fl = refine(&cx, cands, &mut top, w);
    // everything outside the ball lies at integer structural distance > bud, so D >= (bud + 1) e there
    let outside = if bud == u64::MAX { f64::INFINITY } else { (bud + 1) as f64 * f.e };
    finish(top, fl.min(outside))
}

/// GroupedWellDistanceTransform: g warp-sorted groups; per group one two-pass tree transform gives
/// l_G(x) = min_{v in G} a_v + d(v,x); F(l_G, m_G^-) <= min_G C_v <= F(l_G, m_G^+). Upper bounds give the
/// incumbent, lower bounds order and exclude; unresolved candidates go to the canonical evaluator.
pub fn grouped(t: &Tree, pop: &Pop, f: &Field, q: &Query, groups: usize, w: &mut Work) -> Outcome {
    let cx = Ctx::new(t, pop, f, q, w);
    let e = f.e;
    let dp = t.sssp(q.p);
    w.visits += t.n as u64;
    // groups: equal-count buckets of wells sorted by warp
    let mut by_m: Vec<usize> = (0..cx.wells.len()).collect();
    by_m.sort_by(|&a, &b| cx.wells[a].1.total_cmp(&cx.wells[b].1).then(a.cmp(&b)));
    let g = groups.max(1).min(by_m.len().max(1));
    let mut lg: Vec<(Vec<u64>, f64, f64)> = vec![];
    for gi in 0..g {
        let part = &by_m[gi * by_m.len() / g..(gi + 1) * by_m.len() / g];
        if part.is_empty() {
            continue;
        }
        let mut init = vec![u64::MAX; t.n];
        let (mut lo, mut hi) = (f64::INFINITY, 0.0f64);
        for &i in part {
            let (v, m, _, a) = cx.wells[i];
            init[v as usize] = init[v as usize].min(a);
            lo = lo.min(m);
            hi = hi.max(m);
        }
        t.transform(&mut init);
        w.visits += 2 * t.n as u64;
        lg.push((init, lo, hi));
    }
    let mut top = TopK::new(q.k, pop.n_ident);
    let mut cands = Vec::with_capacity(pop.len());
    let mut uppers = vec![];
    for o in 0..pop.len() {
        if !q.admits(o) {
            continue;
        }
        let th = cx.theta(o, w);
        let x = pop.node[o] as usize;
        let d = dp[x];
        let direct = cx.warp.direct(d as f64 * e, th);
        let (mut lo, mut hi) = (direct, direct);
        for (l, mlo, mhi) in &lg {
            let len = l[x] as f64 * e;
            w.bounds += 2;
            lo = lo.min(cx.warp.fm(len, *mlo, th));
            hi = hi.min(cx.warp.fm(len, *mhi, th));
        }
        let lo = lo.max(cx.relaxed(d, th, w));
        cands.push((o as u32, d, th, lo));
        uppers.push((hi, pop.ident[o]));
    }
    // incumbent from upper bounds: kth smallest distinct-identity upper bound is a valid U
    let u0 = kth_identity(&mut uppers, q.k);
    let mut fl = f64::INFINITY;
    let mut keep = Vec::with_capacity(cands.len());
    for c in cands {
        if excluded(c.3, u0) {
            fl = fl.min(c.3);
        } else {
            keep.push(c);
        }
    }
    let r = refine(&cx, keep, &mut top, w);
    finish(top, fl.min(r))
}

fn kth_identity(v: &mut Vec<(f64, u32)>, k: usize) -> f64 {
    v.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)));
    let mut seen = std::collections::HashSet::new();
    for &(x, i) in v.iter() {
        if seen.insert(i) && seen.len() == k {
            return x;
        }
    }
    f64::INFINITY
}

/// Prefix-minimum well envelope for unseen-candidate bounds: wells by a_v ascending, keeping only strictly
/// cheaper warps. Valid for the frontier bound only, not as per-candidate route dominance.
pub fn envelope(wells: &[(u32, f64, f64, u64)]) -> Vec<(u64, f64, f64)> {
    let mut out = vec![];
    let mut best = f64::INFINITY;
    for &(_, m, b, a) in wells {
        if m < best {
            best = m;
            out.push((a, m, b));
        }
    }
    out
}

/// unseen-candidate lower bound given stream frontiers d0 (structural, integer) and t0 (angle)
pub fn unseen_bound(cx: &Ctx, env: &[(u64, f64, f64)], d0: u64, t0: f64, w: &mut Work) -> f64 {
    let e = cx.f.e;
    let mut l = cx.warp.direct(d0 as f64 * e, t0);
    for &(a, m, b) in env {
        w.bounds += 1;
        let c = cx.warp.f(a.max(d0) as f64 * e, m, b, t0);
        if c < l {
            l = c;
        }
    }
    l
}

/// Certified two-iterator threshold fusion. Structural stream: lazy best-first traversal from p (exact,
/// nondecreasing). Semantic stream: exact angles for all admitted occurrences, then lazy heap order (the
/// full scan and heap build are charged). `ratio` semantic pops per structural pop; 0 = adaptive (pop the
/// stream whose frontier bound term is currently binding).
pub fn ta(t: &Tree, pop: &Pop, f: &Field, q: &Query, ratio: usize, batch: usize, w: &mut Work) -> Outcome {
    let cx = Ctx::new(t, pop, f, q, w);
    let env = envelope(&cx.wells);
    let n = pop.len();
    // semantic stream
    let mut th = vec![f64::NAN; n];
    let mut sem = BinaryHeap::with_capacity(n);
    for o in 0..n {
        if q.admits(o) {
            th[o] = cx.theta(o, w);
            sem.push(H(th[o], o as u32));
        }
    }
    // structural stream
    let mut dist = vec![u64::MAX; t.n];
    let mut st = BinaryHeap::new();
    dist[q.p as usize] = 0;
    st.push(std::cmp::Reverse((0u64, q.p)));
    let mut seen = vec![false; n];
    let mut top = TopK::new(q.k, pop.n_ident);
    let mut floor_resolved = f64::INFINITY;
    let resolve = |o: usize, d: u64, top: &mut TopK, w: &mut Work, fr: &mut f64| {
        let lb = cx.relaxed(d, th[o], w);
        if excluded(lb, top.u()) {
            *fr = fr.min(lb);
            return;
        }
        let v = cx.exact(o, d, th[o], w);
        top.offer(v, pop.ident[o], o as u32);
    };
    let (mut d0, mut t0) = (0u64, 0f64);
    loop {
        let (ns, nt) = if ratio == 0 {
            // adaptive: advance the stream whose frontier is lower relative to its scale
            let sd = d0 as f64 * f.e;
            let tt = cx.warp.w * t0;
            if sd <= tt { (batch, 0) } else { (0, batch) }
        } else {
            (batch, batch * ratio)
        };
        for _ in 0..ns {
            match st.pop() {
                Some(std::cmp::Reverse((d, v))) => {
                    w.pops += 1;
                    if d > dist[v as usize] {
                        continue;
                    }
                    w.visits += 1;
                    for &o in pop.occ_at(v) {
                        let o = o as usize;
                        if q.admits(o) && !seen[o] {
                            seen[o] = true;
                            resolve(o, d, &mut top, w, &mut floor_resolved);
                        }
                    }
                    for &(u, wu) in &t.adj[t.off[v as usize] as usize..t.off[v as usize + 1] as usize] {
                        let du = d + wu as u64;
                        if du < dist[u as usize] {
                            dist[u as usize] = du;
                            st.push(std::cmp::Reverse((du, u)));
                        }
                    }
                }
                None => break,
            }
        }
        for _ in 0..nt {
            match sem.pop() {
                Some(H(_, o)) => {
                    w.pops += 1;
                    let o = o as usize;
                    if !seen[o] {
                        seen[o] = true;
                        w.route_tests += 1;
                        let d = t.dist(q.p, pop.node[o]);
                        resolve(o, d, &mut top, w, &mut floor_resolved);
                    }
                }
                None => break,
            }
        }
        // frontiers: the next unpopped keys (or infinity when exhausted)
        let next_d = st.peek().map(|x| x.0 .0);
        let next_t = sem.peek().map(|x| x.0);
        match (next_d, next_t) {
            (Some(d), Some(tt)) => {
                d0 = d;
                t0 = tt;
                let l = unseen_bound(&cx, &env, d0, t0, w);
                if excluded(l, top.u()) {
                    return finish(top, floor_resolved.min(l));
                }
            }
            _ => return finish(top, floor_resolved),
        }
    }
}

/// Incremental competitive ball: one best-first structural stream from p; every popped occurrence gets its
/// angle, relaxed bound and (if not excluded) its exact value; stop when the next structural distance alone
/// is excluded (D >= d(p,x) e). The ball shrinks with the incumbent instead of being fixed by the seeds.
/// `theta0` is a certified angle floor for occurrences not yet observed (0 when no semantic frontier is known).
pub fn ball_inc_with(t: &Tree, pop: &Pop, f: &Field, q: &Query, theta0: f64, pre: &[(u32, f64)], w: &mut Work) -> Outcome {
    let cx = Ctx::new(t, pop, f, q, w);
    let mut top = TopK::new(q.k, pop.n_ident);
    let mut done = std::collections::HashSet::new();
    // pre-acquired occurrences with known angles (e.g. a First Breath shortlist), resolved first
    for &(o, th) in pre {
        if q.admits(o as usize) && done.insert(o) {
            w.route_tests += 1;
            let d = t.dist(q.p, pop.node[o as usize]);
            let v = cx.exact(o as usize, d, th, w);
            top.offer(v, pop.ident[o as usize], o);
        }
    }
    let mut dist = std::collections::HashMap::new();
    let mut heap = BinaryHeap::new();
    heap.push(std::cmp::Reverse((0u64, q.p)));
    dist.insert(q.p, 0u64);
    let mut floor = f64::INFINITY;
    while let Some(std::cmp::Reverse((d, v))) = heap.pop() {
        w.pops += 1;
        if dist.get(&v).map_or(false, |&x| x < d) {
            continue;
        }
        // every occurrence not yet observed lies at distance >= d and angle >= theta0
        let l = cx.warp.fm(d as f64 * f.e, cx.m_star, theta0);
        w.bounds += 1;
        if excluded(l, top.u()) {
            floor = floor.min(l);
            break;
        }
        w.visits += 1;
        for &o in pop.occ_at(v) {
            if !q.admits(o as usize) || done.contains(&o) {
                continue;
            }
            let th = cx.theta(o as usize, w);
            let lb = cx.relaxed(d, th, w);
            if excluded(lb, top.u()) {
                floor = floor.min(lb);
                continue;
            }
            let val = cx.exact(o as usize, d, th, w);
            top.offer(val, pop.ident[o as usize], o);
        }
        for &(u, wu) in &t.adj[t.off[v as usize] as usize..t.off[v as usize + 1] as usize] {
            let du = d + wu as u64;
            let e = dist.entry(u).or_insert(u64::MAX);
            if du < *e {
                *e = du;
                heap.push(std::cmp::Reverse((du, u)));
            }
        }
    }
    finish(top, floor)
}

pub fn ball_inc(t: &Tree, pop: &Pop, f: &Field, q: &Query, w: &mut Work) -> Outcome {
    ball_inc_with(t, pop, f, q, 0.0, &[], w)
}

/// Adaptive planner (no tuned thresholds): run the incremental ball with a visit cap; if the cap is reached
/// before the stopping rule fires, abandon it and run the full relaxed scan. The abandoned work is charged.
pub fn adaptive(t: &Tree, pop: &Pop, f: &Field, q: &Query, cap_frac: f64, w: &mut Work) -> (Outcome, bool) {
    let cap = ((t.n as f64) * cap_frac) as u64;
    let mut probe = Work::default();
    let out = ball_capped(t, pop, f, q, cap, &mut probe);
    w.add(&probe);
    match out {
        Some(o) => (o, false),
        None => (relaxed(t, pop, f, q, w), true),
    }
}

fn ball_capped(t: &Tree, pop: &Pop, f: &Field, q: &Query, cap: u64, w: &mut Work) -> Option<Outcome> {
    let cx = Ctx::new(t, pop, f, q, w);
    let mut top = TopK::new(q.k, pop.n_ident);
    let mut dist = std::collections::HashMap::new();
    let mut heap = BinaryHeap::new();
    heap.push(std::cmp::Reverse((0u64, q.p)));
    dist.insert(q.p, 0u64);
    let mut floor = f64::INFINITY;
    let mut visited = 0u64;
    while let Some(std::cmp::Reverse((d, v))) = heap.pop() {
        w.pops += 1;
        if dist.get(&v).map_or(false, |&x| x < d) {
            continue;
        }
        if excluded(d as f64 * f.e, top.u()) {
            floor = floor.min(d as f64 * f.e);
            break;
        }
        visited += 1;
        if visited > cap {
            return None;
        }
        w.visits += 1;
        for &o in pop.occ_at(v) {
            if !q.admits(o as usize) {
                continue;
            }
            let th = cx.theta(o as usize, w);
            let lb = cx.relaxed(d, th, w);
            if excluded(lb, top.u()) {
                floor = floor.min(lb);
                continue;
            }
            let val = cx.exact(o as usize, d, th, w);
            top.offer(val, pop.ident[o as usize], o);
        }
        for &(u, wu) in &t.adj[t.off[v as usize] as usize..t.off[v as usize + 1] as usize] {
            let du = d + wu as u64;
            let e = dist.entry(u).or_insert(u64::MAX);
            if du < *e {
                *e = du;
                heap.push(std::cmp::Reverse((du, u)));
            }
        }
    }
    Some(finish(top, floor))
}

/// §38 planner (bypassable, one frozen constant): structural seeds give U0 and the integer budget of the
/// competitive ball; the ball's nodes are collected with an abort once `cap_frac` of the tree has been
/// visited. Small ball: the single-ball arm on the collected nodes. Large ball: the relaxed scan, with the
/// probe charged. Exactness never depends on the choice.
pub fn planner(t: &Tree, pop: &Pop, f: &Field, q: &Query, cap_frac: f64, w: &mut Work) -> (Outcome, bool) {
    let cx = Ctx::new(t, pop, f, q, w);
    let mut top = TopK::new(q.k, pop.n_ident);
    let sd = seeds(&cx, w);
    let mut done = std::collections::HashSet::new();
    for &(o, d) in &sd {
        let th = cx.theta(o as usize, w);
        let v = cx.exact(o as usize, d, th, w);
        top.offer(v, pop.ident[o as usize], o);
        done.insert(o);
    }
    let bud = budget(top.u(), f.e);
    let cap = ((t.n as f64) * cap_frac).max(1.0) as usize;
    // bounded best-first collection with abort
    let mut nodes: Vec<(u32, u64)> = vec![];
    let mut dist = vec![u64::MAX; t.n];
    let mut heap = BinaryHeap::new();
    heap.push(std::cmp::Reverse((0u64, q.p)));
    dist[q.p as usize] = 0;
    let mut aborted = false;
    while let Some(std::cmp::Reverse((d, v))) = heap.pop() {
        if dist[v as usize] < d {
            continue;
        }
        w.visits += 1;
        nodes.push((v, d));
        if nodes.len() > cap {
            aborted = true;
            break;
        }
        for &(u, wu) in &t.adj[t.off[v as usize] as usize..t.off[v as usize + 1] as usize] {
            let du = d + wu as u64;
            if du > bud {
                continue;
            }
            if du < dist[u as usize] {
                dist[u as usize] = du;
                heap.push(std::cmp::Reverse((du, u)));
            }
        }
    }
    if aborted {
        return (relaxed(t, pop, f, q, w), true);
    }
    let mut cands = vec![];
    for &(v, d) in &nodes {
        for &o in pop.occ_at(v) {
            if q.admits(o as usize) && !done.contains(&o) {
                let th = cx.theta(o as usize, w);
                cands.push((o, d, th, cx.relaxed(d, th, w)));
            }
        }
    }
    let fl = refine(&cx, cands, &mut top, w);
    let outside = if bud == u64::MAX { f64::INFINITY } else { (bud + 1) as f64 * f.e };
    (finish(top, fl.min(outside)), false)
}
