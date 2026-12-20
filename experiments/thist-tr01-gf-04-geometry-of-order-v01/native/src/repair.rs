//! OrderRepairTransaction for the laminar body: move subtree s under new parent p with an affine boundary map
//! x → αx + β (an isometry of the half-plane) applied to the subtree's intervals. Graph mutation and geometric
//! repair are separate steps; observations are refused while unrepaired.

use crate::cone::qr;
use crate::oracle::{Forest, NONE};
use num_rational::BigRational;

pub type Q = BigRational;

#[derive(Debug, Clone, PartialEq)]
pub enum RepairError {
    CycleRefused,
    RootRefused,
    NoFreeGap,
    Validation(&'static str),
    InjectedFailure,
    PendingRepair,
}

#[derive(Clone)]
pub struct LaminarBody {
    pub parent: Vec<usize>,
    pub iv: Vec<(Q, Q)>,
    pub generation: u64,
    pending: Option<(usize, usize)>,
}

impl LaminarBody {
    pub fn new(f: &Forest, iv: &[(i64, i64)]) -> Self {
        LaminarBody {
            parent: f.parent.clone(),
            iv: iv.iter().map(|&(l, r)| (qr(l, 1), qr(r, 1))).collect(),
            generation: 0,
            pending: None,
        }
    }

    pub fn descendants(&self, s: usize) -> Vec<usize> {
        let mut out = vec![s];
        let mut i = 0;
        while i < out.len() {
            let v = out[i];
            out.extend((0..self.parent.len()).filter(|&c| self.parent[c] == v));
            i += 1;
        }
        out
    }

    /// Geometric ancestry. Refused while a graph mutation has not been repaired geometrically.
    pub fn observe(&self, a: usize, b: usize) -> Result<bool, RepairError> {
        if self.pending.is_some() {
            return Err(RepairError::PendingRepair);
        }
        Ok(a != b && self.iv[a].0 < self.iv[b].0 && self.iv[b].1 < self.iv[a].1)
    }

    /// Step 1: graph mutation only.
    pub fn reparent(&mut self, s: usize, p: usize) -> Result<(), RepairError> {
        if self.pending.is_some() {
            return Err(RepairError::PendingRepair);
        }
        if self.parent[s] == NONE {
            return Err(RepairError::RootRefused);
        }
        if self.descendants(s).contains(&p) {
            return Err(RepairError::CycleRefused);
        }
        self.pending = Some((s, self.parent[s]));
        self.parent[s] = p;
        self.generation += 1;
        Ok(())
    }

    /// Largest free gap among the children of `p`, excluding `s`.
    fn gap(&self, p: usize, s: usize) -> Option<(Q, Q)> {
        let mut kids: Vec<(Q, Q)> = (0..self.parent.len())
            .filter(|&c| self.parent[c] == p && c != s)
            .map(|c| self.iv[c].clone())
            .collect();
        kids.sort();
        kids.push((self.iv[p].1.clone(), self.iv[p].1.clone()));
        let mut lo = self.iv[p].0.clone();
        let mut best: Option<(Q, Q)> = None;
        for (l, r) in kids {
            if l > lo && best.as_ref().map_or(true, |(a, b)| &l - &lo > b - a) {
                best = Some((lo.clone(), l.clone()));
            }
            if r > lo {
                lo = r;
            }
        }
        best
    }

    /// Step 2: transport the moved subtree into the middle half of the free gap; validate; commit or roll back
    /// (both the graph edge and the regions).
    pub fn repair(&mut self, fail_after: Option<usize>) -> Result<usize, RepairError> {
        let (s, old_parent) = self.pending.ok_or(RepairError::Validation("nothing pending"))?;
        let p = self.parent[s];
        let moved = self.descendants(s);
        let rollback = |b: &mut LaminarBody, saved: Vec<(usize, (Q, Q))>| {
            for (v, iv) in saved {
                b.iv[v] = iv;
            }
            b.parent[s] = old_parent;
            b.pending = None;
            b.generation += 1;
        };
        let Some((gl, gr)) = self.gap(p, s) else {
            rollback(self, Vec::new());
            return Err(RepairError::NoFreeGap);
        };
        let quarter = (&gr - &gl) / qr(4, 1);
        let (nl, nr) = (&gl + &quarter, &gr - &quarter);
        let (ol, or) = self.iv[s].clone();
        let alpha = (&nr - &nl) / (&or - &ol);
        let beta = &nl - &alpha * &ol;
        let mut saved = Vec::with_capacity(moved.len());
        for (i, &v) in moved.iter().enumerate() {
            if fail_after == Some(i) {
                rollback(self, saved);
                return Err(RepairError::InjectedFailure);
            }
            saved.push((v, self.iv[v].clone()));
            let (l, r) = self.iv[v].clone();
            self.iv[v] = (&alpha * &l + &beta, &alpha * &r + &beta);
        }
        let ok = self.iv[p].0 < self.iv[s].0
            && self.iv[s].1 < self.iv[p].1
            && (0..self.parent.len())
                .filter(|&c| self.parent[c] == p && c != s)
                .all(|c| self.iv[c].1 < self.iv[s].0 || self.iv[s].1 < self.iv[c].0);
        if !ok {
            rollback(self, saved);
            return Err(RepairError::Validation("new region not nested or overlaps a sibling"));
        }
        self.pending = None;
        Ok(moved.len())
    }

    /// Largest numerator or denominator size over all interval endpoints.
    pub fn max_bits(&self) -> u64 {
        self.iv
            .iter()
            .flat_map(|(l, r)| [l, r])
            .map(|q| q.numer().bits().max(q.denom().bits()))
            .max()
            .unwrap_or(0)
    }
}
