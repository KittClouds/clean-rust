//! The living forest: parent-relative edges that can be relocated, re-gauged and mutated transactionally.
//!
//! Contracts (kept separate, as the GO requires):
//! - Active relocation of subtree s to parent q replaces only edge(s) and the parent pointer of s.
//!   Internal edges are untouched, so internal pair distances are preserved exactly; pairs that cross the
//!   moving boundary may change. Cycle-producing moves are refused.
//! - Passive gauge change: edge(v) ↦ H(parent)⁻¹ · edge(v) · H(v); local point ℓ(v) ↦ H(v)⁻¹ ℓ(v). Intrinsic
//!   distances between nodes (their local points) are invariant.
//! - Semantic anchors are immutable byte strings with digests; no structural operation changes them.

use crate::frame::{Frame, FrameError};
use crate::tree::Tree;

#[derive(Debug, Clone, PartialEq)]
pub enum ForestError {
    NodeOutOfRange(usize),
    RootCannotMove,
    Cycle { subtree: usize, new_parent: usize },
    StaleRevision { node: usize, expected: u64, found: u64 },
    InvalidTransform(FrameError),
    DimensionMismatch { expected: usize, got: usize },
    InjectedFailure { after_ops: usize },
    Topology(String),
}

#[derive(Clone, Debug)]
pub struct Forest {
    pub tree: Tree,
    pub m: usize,
    /// edge[v] = G(parent(v) ← v); edge[root] = identity and unused.
    pub edge: Vec<Frame>,
    /// local[v] = node v's own point in its frame (hyperboloid coordinates).
    pub local: Vec<Vec<f64>>,
    pub revision: Vec<u64>,
    /// Immutable semantic anchor digests.
    pub anchor: Vec<String>,
    pub generation: u64,
}

#[derive(Clone, Debug, PartialEq)]
pub struct RelocationReceipt {
    pub subtree: usize,
    pub old_parent: usize,
    pub new_parent: usize,
    pub edges_written: usize,
    pub topology_nodes_touched: usize,
    pub generation: u64,
}

fn origin(m: usize) -> Vec<f64> {
    let mut o = vec![0.0; m + 1];
    o[0] = 1.0;
    o
}

impl Forest {
    pub fn new(tree: Tree, m: usize, edge: Vec<Frame>, anchor: Vec<String>) -> Result<Self, ForestError> {
        let n = tree.len();
        if edge.len() != n || anchor.len() != n {
            return Err(ForestError::Topology("edge/anchor length mismatch".into()));
        }
        for (v, e) in edge.iter().enumerate() {
            if e.m != m {
                return Err(ForestError::DimensionMismatch { expected: m, got: e.m });
            }
            if v != tree.root {
                let _ = Frame::from_matrix(m, e.g.clone()).map_err(ForestError::InvalidTransform)?;
            }
        }
        Ok(Forest { tree, m, edge, local: vec![origin(m); n], revision: vec![0; n], anchor, generation: 0 })
    }

    pub fn len(&self) -> usize {
        self.tree.len()
    }

    pub fn is_empty(&self) -> bool {
        self.tree.is_empty()
    }

    /// Ordered product G(a ← x) applied to ℓ_x, bottom up.
    pub fn to_ancestor(&self, v: usize, anc: usize) -> Vec<f64> {
        let mut x = self.local[v].clone();
        for c in self.tree.path_up(v, anc) {
            x = self.edge[c].apply(&x);
        }
        x
    }

    /// Eager absolute positions of every node, in the root frame. This is the geometric materialization that
    /// lazy relocation avoids.
    pub fn materialize_all(&self) -> Vec<Vec<f64>> {
        (0..self.len()).map(|v| self.to_ancestor(v, self.tree.root)).collect()
    }

    /// Active relocation of subtree s under q with a new attachment edge (expressed in q's frame).
    pub fn relocate(&mut self, s: usize, q: usize, new_edge: Frame, expected_rev: Option<u64>) -> Result<RelocationReceipt, ForestError> {
        let n = self.len();
        if s >= n {
            return Err(ForestError::NodeOutOfRange(s));
        }
        if q >= n {
            return Err(ForestError::NodeOutOfRange(q));
        }
        if s == self.tree.root {
            return Err(ForestError::RootCannotMove);
        }
        if self.tree.in_subtree(q, s) {
            return Err(ForestError::Cycle { subtree: s, new_parent: q });
        }
        if let Some(e) = expected_rev {
            if self.revision[s] != e {
                return Err(ForestError::StaleRevision { node: s, expected: e, found: self.revision[s] });
            }
        }
        if new_edge.m != self.m {
            return Err(ForestError::DimensionMismatch { expected: self.m, got: new_edge.m });
        }
        let checked = Frame::from_matrix(self.m, new_edge.g.clone()).map_err(ForestError::InvalidTransform)?;
        let old_parent = self.tree.parent[s];
        let touched = self.reattach(s, q)?;
        self.edge[s] = checked;
        self.revision[s] += 1;
        self.generation += 1;
        Ok(RelocationReceipt {
            subtree: s,
            old_parent,
            new_parent: q,
            edges_written: 1,
            topology_nodes_touched: touched,
            generation: self.generation,
        })
    }

    /// Update the parent pointer, child lists and depths of s's subtree (the only topology that changes).
    fn reattach(&mut self, s: usize, q: usize) -> Result<usize, ForestError> {
        let mut parent = self.tree.parent.clone();
        let weight = self.tree.weight.clone();
        let names = self.tree.names.clone();
        parent[s] = q;
        // Rebuild through the same validating constructor, so every invariant is rechecked.
        let rebuilt = Tree::from_parents(names, parent, weight).map_err(|e| ForestError::Topology(format!("{e:?}")))?;
        let touched = rebuilt.subtree_nodes(s).len();
        self.tree = rebuilt;
        Ok(touched)
    }

    /// Passive gauge change with per-node isometries h[v] (h[root] acts only on the root's local point).
    pub fn gauge(&mut self, h: &[Frame]) -> Result<(), ForestError> {
        let n = self.len();
        if h.len() != n {
            return Err(ForestError::Topology("gauge list length".into()));
        }
        for hv in h {
            if hv.m != self.m {
                return Err(ForestError::DimensionMismatch { expected: self.m, got: hv.m });
            }
        }
        let mut new_edge = self.edge.clone();
        for v in 0..n {
            if v == self.tree.root {
                continue;
            }
            let p = self.tree.parent[v];
            new_edge[v] = h[p].inverse().compose(&self.edge[v]).compose(&h[v]);
        }
        let new_local: Vec<Vec<f64>> = (0..n).map(|v| h[v].inverse().apply(&self.local[v])).collect();
        self.edge = new_edge;
        self.local = new_local;
        self.generation += 1;
        Ok(())
    }

    /// Set the local point of a node (used to test non-origin local points under gauge).
    pub fn set_local(&mut self, v: usize, x: Vec<f64>) {
        self.local[v] = x;
    }
}

/// One operation of a structural transaction.
#[derive(Clone, Debug)]
pub enum Op {
    Relocate { s: usize, q: usize, edge: Frame, expected_rev: Option<u64> },
}

/// A transaction runs on a private copy. Commit replaces the forest atomically; rollback drops the copy.
pub struct Transaction {
    base: Forest,
    work: Forest,
    pub ops_applied: usize,
    pub receipts: Vec<RelocationReceipt>,
}

impl Transaction {
    pub fn begin(base: &Forest) -> Self {
        Transaction { base: base.clone(), work: base.clone(), ops_applied: 0, receipts: Vec::new() }
    }

    /// Apply one operation to the private copy. `fail_after` injects a failure after that many successful ops.
    pub fn apply(&mut self, op: &Op, fail_after: Option<usize>) -> Result<(), ForestError> {
        if let Some(k) = fail_after {
            if self.ops_applied >= k {
                return Err(ForestError::InjectedFailure { after_ops: k });
            }
        }
        match op {
            Op::Relocate { s, q, edge, expected_rev } => {
                let r = self.work.relocate(*s, *q, edge.clone(), *expected_rev)?;
                self.receipts.push(r);
            }
        }
        self.ops_applied += 1;
        Ok(())
    }

    /// Commit: the work copy replaces the base, all or nothing.
    pub fn commit(self) -> Forest {
        let _ = self.base;
        self.work
    }

    /// Roll back: discard the work copy; the base is returned unchanged.
    pub fn rollback(self) -> Forest {
        self.base
    }
}

/// Run a list of operations as one transaction. On any error the base is returned unchanged.
pub fn run_transaction(base: &Forest, ops: &[Op], fail_after: Option<usize>) -> Result<Forest, (ForestError, Forest)> {
    let mut tx = Transaction::begin(base);
    for op in ops {
        if let Err(e) = tx.apply(op, fail_after) {
            return Err((e, tx.rollback()));
        }
    }
    Ok(tx.commit())
}

/// Boundary invalidation for intrinsic pair distances.
///
/// A pair's distance depends exactly on the edges of its path (both sides up to the LCA). Under an active rigid
/// relocation of subtree s only edge(s) changes, so a cached pair is potentially stale iff its path contains
/// edge(s): iff exactly one endpoint lies in s.
pub fn pair_depends_on_edge(tree: &Tree, x: usize, y: usize, e: usize) -> bool {
    let a = tree.lca(x, y);
    tree.path_up(x, a).contains(&e) || tree.path_up(y, a).contains(&e)
}

/// Number of unordered pairs crossing the boundary of subtree s, computed from the tree.
pub fn crossing_pairs(tree: &Tree, s: usize) -> u64 {
    let n = tree.len() as u64;
    let k = tree.subtree_nodes(s).len() as u64;
    k * (n - k)
}

/// Displacement of the subtree root s measured in its parent's frame, between two attachment states.
/// A root-based dependency rule would invalidate only when this is nonzero. Under a root-fixed rotation it is
/// zero while descendants move, so that rule would wrongly keep stale pairs (the GO's counterexample).
pub fn root_displacement(before_in_parent: &[f64], after_in_parent: &[f64]) -> f64 {
    crate::frame::stable_distance(before_in_parent, after_in_parent)
}
