//! Revision safety for cached observations, partial realizers and the chain index.

use crate::chains::{Cover, Thresholds, UNREACHED};
use crate::dag::Dag;

#[derive(Clone, Copy, Debug)]
pub struct Cached {
    pub x: u32,
    pub y: u32,
    pub reaches: bool,
    pub revision: u64,
}

/// Insertions can only add relations and deletions can only remove them. So a cached "yes" survives any run of
/// insertions and a cached "no" survives any run of deletions. Stamps are kept per source element.
pub struct RevisionGuard {
    pub revision: u64,
    /// Last revision at which the element's successor set could have grown.
    pub grew: Vec<u64>,
    /// Last revision at which it could have shrunk.
    pub shrank: Vec<u64>,
}

impl RevisionGuard {
    pub fn new(n: usize) -> Self {
        RevisionGuard { revision: 0, grew: vec![0; n], shrank: vec![0; n] }
    }
    /// Call after a successful insertion or deletion of `u -> v`.
    pub fn changed(&mut self, g: &Dag, u: u32, inserted: bool) {
        self.revision += 1;
        let stamps = if inserted { &mut self.grew } else { &mut self.shrank };
        for x in g.cone(u, false) {
            stamps[x as usize] = self.revision;
        }
    }
    pub fn sound(&self, c: &Cached) -> bool {
        let stamps = if c.reaches { &self.shrank } else { &self.grew };
        stamps[c.x as usize] <= c.revision
    }
}

/// A linear extension stays one after inserting `u -> v` iff it already orders them; deletion never breaks it.
pub fn extension_survives_insert(pos: &[u32], u: u32, v: u32) -> bool {
    pos[u as usize] < pos[v as usize]
}

/// Chain thresholds maintained under edge insertion and deletion, without recomputing the closure.
pub struct LiveChains {
    pub cover: Cover,
    pub th: Thresholds,
    pub rows_written: u64,
    pub splits: u64,
}

impl LiveChains {
    pub fn new(g: &Dag, cover: Cover) -> Self {
        let th = Thresholds::build(g, &cover);
        LiveChains { cover, th, rows_written: 0, splits: 0 }
    }

    /// `g` already contains `u -> v`. Chains stay chains; only predecessors of `u` change.
    pub fn inserted(&mut self, g: &Dag, u: u32, v: u32) {
        let w = self.th.w;
        let mut gain: Vec<u32> = self.th.t[v as usize * w..(v as usize + 1) * w].to_vec();
        let j = self.cover.chain_of[v as usize] as usize;
        gain[j] = gain[j].min(self.cover.rank[v as usize]);
        for x in g.cone(u, false) {
            for (t, &g) in self.th.t[x as usize * w..(x as usize + 1) * w].iter_mut().zip(&gain) {
                *t = (*t).min(g);
            }
            self.rows_written += 1;
        }
    }

    /// `g` no longer contains `u -> v`.
    pub fn deleted(&mut self, g: &Dag, u: u32, v: u32) {
        let affected = g.cone(u, false);
        let mut is_affected = vec![false; g.n()];
        for &x in &affected {
            is_affected[x as usize] = true;
        }
        // Only a consecutive pair straddling the removed edge can stop being comparable.
        let mut below_v = vec![false; g.n()];
        for y in g.cone(v, true) {
            below_v[y as usize] = true;
        }
        let mut broken: Vec<(u32, u32)> = Vec::new();
        for c in &self.cover.chains {
            for p in c.windows(2) {
                if is_affected[p[0] as usize] && below_v[p[1] as usize] && !g.reaches(p[0], p[1]) {
                    broken.push((p[0], p[1]));
                }
            }
        }
        for (_, b) in broken {
            self.split_before(b);
        }
        // Successors first: restrict a topological order to the affected rows.
        for &x in g.topo().expect("acyclic").iter().rev() {
            if is_affected[x as usize] {
                self.th.recompute_row(g, &self.cover, x);
                self.rows_written += 1;
            }
        }
    }

    /// Cuts the chain of `b` just below it. Rows whose reachable set did not change remap exactly.
    fn split_before(&mut self, b: u32) {
        let j = self.cover.chain_of[b as usize] as usize;
        let cut = self.cover.rank[b as usize];
        let tail = self.cover.chains[j].split_off(cut as usize);
        let new = self.cover.chains.len();
        for (r, &e) in tail.iter().enumerate() {
            self.cover.chain_of[e as usize] = new as u32;
            self.cover.rank[e as usize] = r as u32;
        }
        self.cover.chains.push(tail);
        let (n, w) = (self.th.n, self.th.w);
        let mut t = vec![UNREACHED; n * (w + 1)];
        for x in 0..n {
            let old = &self.th.t[x * w..(x + 1) * w];
            let row = &mut t[x * (w + 1)..(x + 1) * (w + 1)];
            row[..w].copy_from_slice(old);
            if old[j] != UNREACHED {
                row[new] = old[j].max(cut) - cut;
                if old[j] >= cut {
                    row[j] = UNREACHED;
                }
            }
        }
        self.th = Thresholds { n, w: w + 1, t };
        self.splits += 1;
    }
}
