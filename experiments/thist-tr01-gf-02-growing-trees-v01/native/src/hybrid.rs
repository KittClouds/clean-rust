//! Rescued hybrid: a frozen semantic anchor plus an independent structural coordinate.
//! Missing or incompatible structure is refused, never treated as zero. Intent scoring lives elsewhere.

use crate::builders::{in_frame, Embedding};
use crate::geom::polar_distance;
use crate::tree::Tree;

/// One admitted hierarchy with its coordinates. Distances exist only inside one frame.
pub struct Frame {
    pub id: String,
    pub tree: Tree,
    pub embedding: Embedding,
    pub tau_per_weight: f64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Membership {
    pub frame: String,
    pub node: usize,
}

#[derive(Debug, PartialEq)]
pub enum Refusal {
    MissingStructure,
    IncompatibleFrames,
    BadWeights,
}

/// Structural distance in tree-weight units, so that 1.0 means one unit edge.
pub fn structural_distance(frame: &Frame, a: Option<&Membership>, b: Option<&Membership>) -> Result<f64, Refusal> {
    let (a, b) = (a.ok_or(Refusal::MissingStructure)?, b.ok_or(Refusal::MissingStructure)?);
    if a.frame != frame.id || b.frame != frame.id {
        return Err(Refusal::IncompatibleFrames);
    }
    let l = frame.tree.lca(a.node, b.node);
    Ok(polar_distance(&in_frame(&frame.tree, &frame.embedding, l, a.node), &in_frame(&frame.tree, &frame.embedding, l, b.node)) / frame.tau_per_weight)
}

/// Spherical geodesic angle between unit anchors.
pub fn semantic_angle(a: &[f32], b: &[f32]) -> f64 {
    let dot: f64 = a.iter().zip(b).map(|(&x, &y)| x as f64 * y as f64).sum();
    dot.clamp(-1.0, 1.0).acos()
}

/// D^2 = alpha theta^2 + beta d_H^2: a fixed-weight product metric on two complete factors.
pub fn product_distance(theta: f64, structural: Option<f64>, alpha: f64, beta: f64) -> Result<f64, Refusal> {
    if !(alpha.is_finite() && beta.is_finite() && alpha >= 0.0 && beta >= 0.0 && alpha + beta > 0.0) {
        return Err(Refusal::BadWeights);
    }
    let h = if beta == 0.0 { 0.0 } else { structural.ok_or(Refusal::MissingStructure)? };
    Ok((alpha * theta * theta + beta * h * h).sqrt())
}

/// Declared DAG-to-tree projection: keep each node's first parent in (parent id) order.
/// Returns (kept, excluded); excluded edges are preserved for the caller, never dropped silently.
pub fn project_dag(edges: &[(String, String)]) -> (Vec<(String, String)>, Vec<(String, String)>) {
    let mut sorted = edges.to_vec();
    sorted.sort();
    let mut parent = std::collections::BTreeMap::new();
    let (mut kept, mut excluded) = (Vec::new(), Vec::new());
    for (p, c) in sorted {
        // walking up from p must not reach c, or the edge would close a cycle
        let mut x = Some(p.clone());
        let mut cycle = false;
        while let Some(n) = x {
            if n == c {
                cycle = true;
                break;
            }
            x = parent.get(&n).cloned();
        }
        if cycle || parent.contains_key(&c) {
            excluded.push((p, c));
        } else {
            parent.insert(c.clone(), p.clone());
            kept.push((p, c));
        }
    }
    (kept, excluded)
}
