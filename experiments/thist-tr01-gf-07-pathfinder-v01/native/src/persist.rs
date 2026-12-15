//! S2-5 persistent search: revision-aware reuse of a certified ranking.
//!
//! Journal: every published edit (well node z, old warp, new warp; NONE warp = absent) gets a revision number.
//! Each reader holds its own cursor and must validate every entry after it (a reader may skip revisions).
//!
//! Immunity (no retained state beyond the ranking): an edit at z cannot change any ranking whose kth value U
//! satisfies d(p,z) e > U, because every route through z costs at least d(p,z) e.
//! Outsider frontier (Failure Frolic Camp 00): with winners W, kth value U and outsider floor f,
//!   D_new(x) >= min(f, min_{j in J-} C'_j(x))  for outsiders, J- = wells decreased or added since the cursor,
//! and immune decreases lower the floor to min(f, d(p,z) e).

use crate::pop::{Field, Pop, Query};
use crate::route::excluded;
use crate::search::{self, Ctx, Outcome, TopK, Work};
use crate::tree::Tree;

#[derive(Clone, Copy, Debug)]
pub struct Edit {
    pub z: u32,
    /// warp before and after; f64::INFINITY = no well
    pub old: f64,
    pub new: f64,
}

pub fn apply(f: &mut Field, e: &Edit) {
    if let Some(i) = f.wells.iter().position(|w| w.0 == e.z) {
        if e.new.is_finite() {
            f.wells[i].1 = e.new;
        } else {
            f.wells.remove(i);
        }
    } else if e.new.is_finite() {
        f.wells.push((e.z, e.new));
    }
}

pub fn current(f: &Field, z: u32) -> f64 {
    f.wells.iter().find(|w| w.0 == z).map_or(f64::INFINITY, |w| w.1)
}

/// stateless planner used by every engine for (re)computation: capped incremental ball, else relaxed scan
pub fn stateless(t: &Tree, pop: &Pop, f: &Field, q: &Query, w: &mut Work) -> Outcome {
    search::adaptive(t, pop, f, q, 0.5, w).0
}

pub struct Immune {
    pub last: Outcome,
    pub cursor: usize,
    /// broken-instrument control: validates only the newest journal entry (a reader that skipped revisions)
    pub latest_only: bool,
    pub immune: u64,
    pub recomputed: u64,
}

impl Immune {
    pub fn read(&mut self, t: &Tree, pop: &Pop, f: &Field, q: &Query, journal: &[Edit], w: &mut Work) -> &Outcome {
        let u = self.last.ranking.last().map_or(f64::INFINITY, |x| x.0);
        let full = self.last.ranking.len() == q.k;
        let from = if self.latest_only { journal.len().saturating_sub(1).max(self.cursor) } else { self.cursor };
        let ok = full && journal[from..].iter().all(|e| {
            w.route_tests += 1;
            excluded(t.dist(q.p, e.z) as f64 * f.e, u)
        });
        if ok {
            self.immune += 1;
        } else {
            self.last = stateless(t, pop, f, q, w);
            self.recomputed += 1;
        }
        self.cursor = journal.len();
        &self.last
    }
}

/// occurrences per identity (CSR)
pub struct ByIdent {
    pub off: Vec<u32>,
    pub occ: Vec<u32>,
}

impl ByIdent {
    pub fn new(pop: &Pop) -> ByIdent {
        let mut off = vec![0u32; pop.n_ident + 1];
        for &i in &pop.ident {
            off[i as usize + 1] += 1;
        }
        for i in 0..pop.n_ident {
            off[i + 1] += off[i];
        }
        let mut fill = off.clone();
        let mut occ = vec![0u32; pop.len()];
        for (o, &i) in pop.ident.iter().enumerate() {
            occ[fill[i as usize] as usize] = o as u32;
            fill[i as usize] += 1;
        }
        ByIdent { off, occ }
    }
    pub fn of(&self, i: u32) -> &[u32] {
        &self.occ[self.off[i as usize] as usize..self.off[i as usize + 1] as usize]
    }
}

/// re-evaluate every occurrence of the ranked identities exactly (the floor says nothing about a winner
/// identity's other occurrences)
pub fn reevaluate_winners(t: &Tree, pop: &Pop, by: &ByIdent, cx: &Ctx, q: &Query, last: &Outcome, top: &mut TopK, w: &mut Work) {
    for &(_, ident, _) in &last.ranking {
        for &o in by.of(ident) {
            let o = o as usize;
            if !q.admits(o) {
                continue;
            }
            let th = cx.theta(o, w);
            w.route_tests += 1;
            let d = t.dist(q.p, pop.node[o]);
            top.offer(cx.exact(o, d, th, w), ident, o as u32);
        }
    }
}

pub struct Frontier {
    pub last: Outcome,
    pub cursor: usize,
    /// the stale control never lowers its floor and ignores decreased wells
    pub stale: bool,
    pub immune: u64,
    pub repaired: u64,
    pub recomputed: u64,
}

impl Frontier {
    pub fn read(&mut self, t: &Tree, pop: &Pop, by: &ByIdent, f: &Field, q: &Query, journal: &[Edit], w: &mut Work) -> &Outcome {
        let pending = &journal[self.cursor..];
        self.cursor = journal.len();
        if pending.is_empty() {
            return &self.last;
        }
        let e = f.e;
        let u = self.last.ranking.last().map_or(f64::INFINITY, |x| x.0);
        let full = self.last.ranking.len() == q.k;
        let mut fl = self.last.floor;
        // net change per well over the pending window
        let mut net: Vec<(u32, f64, f64)> = vec![];
        for ed in pending {
            match net.iter_mut().find(|x| x.0 == ed.z) {
                Some(x) => x.2 = ed.new,
                None => net.push((ed.z, ed.old, ed.new)),
            }
        }
        let decreased: Vec<u32> = net.iter().filter(|x| x.2 < x.1).map(|x| x.0).collect();
        let all_immune = full && net.iter().all(|x| {
            w.route_tests += 1;
            excluded(t.dist(q.p, x.0) as f64 * e, u)
        });
        if all_immune {
            self.immune += 1;
            if !self.stale {
                for &z in &decreased {
                    fl = fl.min(t.dist(q.p, z) as f64 * e);
                }
            }
            self.last.floor = fl;
            return &self.last;
        }
        // re-evaluate the winners under the new field
        let cx = Ctx::new(t, pop, f, q, w);
        let mut top = TopK::new(q.k, pop.n_ident);
        reevaluate_winners(t, pop, by, &cx, q, &self.last, &mut top, w);
        if !self.stale {
            for &z in &decreased {
                let m = current(f, z);
                let a = t.dist(q.p, z);
                // only occurrences with (a + d(z,x)) e < f can have C'_z(x) < f: one pruned ball around z
                if (a as f64) * e >= fl {
                    continue;
                }
                let rad = ((fl / e) as u64).saturating_sub(a) + 1;
                let mut nodes = vec![];
                t.ball(z, rad, &mut nodes, &mut w.visits);
                for &(v, dz) in &nodes {
                    let l = (a + dz) as f64 * e;
                    if l >= fl {
                        continue;
                    }
                    for &o in pop.occ_at(v) {
                        let o = o as usize;
                        if !q.admits(o) {
                            continue;
                        }
                        let th = cx.theta(o, w);
                        w.route_evals += 1;
                        let c = cx.warp.fm(l, m, th);
                        if c < fl {
                            // exceptional outsider: its new value is below the old floor; resolve exactly
                            w.route_tests += 1;
                            let d = t.dist(q.p, v);
                            let val = cx.exact(o, d, th, w);
                            top.offer(val, pop.ident[o], o as u32);
                        }
                    }
                }
            }
        }
        let u_new = top.u();
        if excluded(fl, u_new) {
            // every non-exceptional outsider stays at >= fl > U': the repaired ranking is certified
            self.repaired += 1;
            let outside = top.outside_min();
            self.last = Outcome { ranking: top.items, floor: fl.min(outside) };
        } else if self.stale {
            // the stale control trusts its stored floor anyway
            self.repaired += 1;
            self.last = Outcome { ranking: top.items, floor: fl };
        } else {
            // the frontier no longer separates: circuit breaker, stateless recomputation
            self.recomputed += 1;
            self.last = stateless(t, pop, f, q, w);
        }
        &self.last
    }
}

/// The scientist's stale-outsider sequence: A wins at 1.079444 (structural 1, theta 0.8, well m = 0.1),
/// B costs hypot(2, 3) = 3.605551; a remote decrease puts a well of warp 0.1 at B (2.098889) without changing
/// the winner; then A's well is removed (A = hypot(1, 2.4) = 2.6) and B must win.
pub fn stale_outsider_case() -> (Tree, Pop, Field, Query, Vec<Edit>) {
    use crate::tree::NONE;
    // nodes: 0 = p, 1 = A, 2 = c, 3 = B ; edges p-A, p-c, c-B, unit
    let t = Tree::new(vec![NONE, 0, 0, 2], vec![0, 1, 1, 1]);
    // 2-d anchors: query along x; A at angle 0.8, B at angle 1.0; the query's own node holds no occurrence
    let ang = |a: f64| vec![a.cos() as f32, a.sin() as f32];
    let mut vecs = ang(0.8);
    vecs.extend(ang(1.0));
    let pop = Pop::new(2, vecs, vec![1, 3], vec![0, 1], 4);
    let f = Field { warp: crate::route::Warp { w: 3.0 }, e: 1.0, wells: vec![(1, 0.1)] };
    let q = Query { p: 0, u: vec![1.0, 0.0], k: 1, scope: None };
    let edits = vec![Edit { z: 3, old: f64::INFINITY, new: 0.1 }, Edit { z: 1, old: 0.1, new: f64::INFINITY }];
    (t, pop, f, q, edits)
}

/// Query motion: a structural move of delta (integer length) and a semantic move of alpha (radians) change
/// every D(p, x) by at most delta e + W alpha (D is 1-Lipschitz in each route length and W-Lipschitz in theta
/// when every warp is <= W). If 2 (delta e + W alpha) < floor - U, the ranked identity set is unchanged and
/// only the winner identities need exact re-evaluation; the new floor is floor - (delta e + W alpha).
pub fn motion_reuse(t: &Tree, pop: &Pop, by: &ByIdent, f: &Field, q: &Query, last: &Outcome, shift: f64, w: &mut Work) -> Option<Outcome> {
    let u = last.ranking.last().map_or(f64::INFINITY, |x| x.0);
    if last.ranking.len() < q.k || !(2.0 * shift * (1.0 + 1e-9) < last.floor - u) {
        return None;
    }
    let cx = Ctx::new(t, pop, f, q, w);
    let mut top = TopK::new(q.k, pop.n_ident);
    reevaluate_winners(t, pop, by, &cx, q, last, &mut top, w);
    let fl = (last.floor - shift * (1.0 + 1e-9)).min(top.outside_min());
    Some(Outcome { ranking: top.items, floor: fl })
}

/// Largest |‖v‖ − 1| over the rows (computed in f64 from the stored f32 values).
pub fn norm_dev(vecs: &[f32], dim: usize) -> f64 {
    vecs.chunks_exact(dim).map(|r| (r.iter().map(|&x| (x as f64) * (x as f64)).sum::<f64>().sqrt() - 1.0).abs()).fold(0.0, f64::max)
}

/// Semantic part of a query move, for the computed angle theta_c = acos(clamp(dot)). The computed angle is not
/// a metric when stored vectors are only approximately unit: with every norm within 1 ± eta,
/// |theta_c − theta| <= acos((1 − eta)^2 − 1e-13) for each computed angle. A move from u to u2 changes every
/// computed angle by at most theta(u, u2) + 2 delta <= theta_c(u, u2) + 3 delta.
pub fn motion_alpha(eta_pop: f64, u: &[f32], u2: &[f32]) -> f64 {
    // post-hoc (after confirmation): a bit-identical query vector gives bit-identical computed angles
    if u == u2 {
        return 0.0;
    }
    let eta = eta_pop.max(norm_dev(u, u.len())).max(norm_dev(u2, u2.len()));
    let delta = ((1.0 - eta) * (1.0 - eta) - 1e-13).clamp(-1.0, 1.0).acos() + 1e-12;
    crate::util::angle(u, u2) + 3.0 * delta
}
