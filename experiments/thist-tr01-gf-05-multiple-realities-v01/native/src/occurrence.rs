//! Occurrences of an identity under unfolding, addressed without materialising the unfolded tree.
//!
//! An occurrence of `v` is a path from a root to `v`. With the number of such paths known per element, the
//! occurrence of rank `r` is decoded by walking predecessors, so nothing is stored per occurrence.

use crate::dag::Dag;

pub struct PathCounts {
    /// Number of root-to-element paths, `None` once it exceeds `u128`.
    pub count: Vec<Option<u128>>,
}

impl PathCounts {
    pub fn build(g: &Dag) -> PathCounts {
        let mut count: Vec<Option<u128>> = vec![Some(1); g.n()];
        for v in g.topo().expect("acyclic") {
            let preds = &g.pred[v as usize];
            if !preds.is_empty() {
                count[v as usize] =
                    preds.iter().try_fold(0u128, |acc, &p| count[p as usize].and_then(|c| acc.checked_add(c)));
            }
        }
        PathCounts { count }
    }

    /// Size of the fully unfolded forest, `None` on overflow.
    pub fn unfolded_size(&self) -> Option<u128> {
        self.count.iter().try_fold(0u128, |acc, c| c.and_then(|c| acc.checked_add(c)))
    }

    /// Path of occurrence `r` of `v`, root first. `None` if `r` is out of range or the count overflowed.
    pub fn decode(&self, g: &Dag, v: u32, mut r: u128) -> Option<Vec<u32>> {
        if r >= self.count[v as usize]? {
            return None;
        }
        let mut path = vec![v];
        let mut at = v;
        while !g.pred[at as usize].is_empty() {
            for &p in &g.pred[at as usize] {
                let c = self.count[p as usize]?;
                if r < c {
                    at = p;
                    break;
                }
                r -= c;
            }
            path.push(at);
        }
        path.reverse();
        Some(path)
    }

    /// Rank of a root-to-element path: the inverse of `decode`.
    pub fn encode(&self, g: &Dag, path: &[u32]) -> Option<u128> {
        let mut r = 0u128;
        if !g.pred[*path.first()? as usize].is_empty() {
            return None;
        }
        for step in path.windows(2) {
            let mut found = false;
            for &p in &g.pred[step[1] as usize] {
                if p == step[0] {
                    found = true;
                    break;
                }
                r = r.checked_add(self.count[p as usize]?)?;
            }
            if !found {
                return None;
            }
        }
        Some(r)
    }
}
