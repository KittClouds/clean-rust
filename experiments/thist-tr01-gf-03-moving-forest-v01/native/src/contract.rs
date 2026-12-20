//! Frame contracts. O+(1,m) is the time-orientation-preserving Lorentz group, which includes reflections
//! (det −1). SO+(1,m) additionally requires det +1. A det −1 transformation is classified as an O+ reflection
//! and is never labelled SO+; `admit` refuses it under the SO+ contract.

use crate::frame::{Frame, FrameError};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Contract {
    SoPlus,
    OPlus,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Class {
    SoPlus,
    OPlusReflection,
}

#[derive(Debug, Clone, PartialEq)]
pub enum ContractError {
    NotSoPlus { det: f64 },
    Frame(FrameError),
}

/// Determinant sign classification. Assumes the input is a Lorentz isometry (checked by `admit`).
pub fn classify(f: &Frame) -> Class {
    if f.det() > 0.0 { Class::SoPlus } else { Class::OPlusReflection }
}

/// Admit a frame under a contract. Refuses non-isometries (|det| must be 1 within 1e-9) and, under
/// `SoPlus`, every reflection.
pub fn admit(f: &Frame, c: Contract) -> Result<Class, ContractError> {
    let det = f.det();
    if !((det.abs() - 1.0).abs() <= 1e-9) {
        return Err(ContractError::Frame(FrameError::NotLorentz { residual: (det.abs() - 1.0).abs() }));
    }
    let class = classify(f);
    match (c, class) {
        (Contract::SoPlus, Class::OPlusReflection) => Err(ContractError::NotSoPlus { det }),
        _ => Ok(class),
    }
}

/// Signed spatial diagonal gauge H = diag(1, …, 1, s) with s = ±1 on the last spatial axis. It is in O+ and
/// self-inverse. Applying it changes the local coordinates of nodes but no intrinsic distance.
pub fn sign_gauge(m: usize, s: f64) -> Frame {
    let mut f = Frame::identity(m);
    let n = m + 1;
    f.g[n * n - 1] = s;
    f
}

/// Gauge matrices H_v that make every edge of a rooted tree SO+, given the edges G_v = G(parent(v) ← v).
/// Recurrence from the root (H_root = I): det(H_v) = det(H_parent) · sign(det G_v), so det G'_v = +1 with
/// G'_v = H_parent⁻¹ · G_v · H_v. `top_down` lists every node with its parent before it.
pub fn so_plus_gauge(m: usize, parent: &[usize], root: usize, top_down: &[usize], edge: &[Frame]) -> Vec<Frame> {
    let n = parent.len();
    let mut h = vec![Frame::identity(m); n];
    let mut det_h = vec![1.0_f64; n];
    for &v in top_down {
        if v == root {
            continue;
        }
        let p = parent[v];
        let want = det_h[p] * if edge[v].det() > 0.0 { 1.0 } else { -1.0 };
        det_h[v] = want;
        h[v] = sign_gauge(m, want);
    }
    h
}

/// Apply the gauge to edges: G'_v = H_parent⁻¹ · G_v · H_v.
pub fn gauge_edges(parent: &[usize], root: usize, edge: &[Frame], h: &[Frame]) -> Vec<Frame> {
    (0..edge.len())
        .map(|v| {
            if v == root {
                edge[v].clone()
            } else {
                h[parent[v]].inverse().compose(&edge[v]).compose(&h[v])
            }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reflection_is_o_plus_not_so_plus() {
        let r = Frame::rotation(&[1.0, 0.0, 0.0, -1.0], 2).unwrap();
        assert_eq!(classify(&r), Class::OPlusReflection);
        assert!(admit(&r, Contract::OPlus).is_ok());
        assert!(matches!(admit(&r, Contract::SoPlus), Err(ContractError::NotSoPlus { .. })));
        assert_eq!(admit(&Frame::identity(2), Contract::SoPlus), Ok(Class::SoPlus));
    }

    #[test]
    fn sign_gauge_is_self_inverse_o_plus() {
        let h = sign_gauge(3, -1.0);
        let hh = h.compose(&h);
        for (k, v) in hh.g.iter().enumerate() {
            let want = if k / 4 == k % 4 { 1.0 } else { 0.0 };
            assert!((v - want).abs() < 1e-15);
        }
        assert!(h.lorentz_residual() < 1e-15);
        assert!(h.det() < 0.0);
    }
}
