use crate::triangulation::complex_inner_paired;

/// Computes the gauge-invariant l-cycle Bargmann invariant:
/// `B_l = prod_{j=0}^{l-1} z_j^dagger z_{(j+1) mod l}` -> `(Re, Im, magnitude, phase_rad)`.
pub fn bargmann_cycle_paired(vertices: &[&[f32]]) -> (f64, f64, f64, f64) {
    if vertices.is_empty() {
        return (1.0, 0.0, 1.0, 0.0);
    }
    let l = vertices.len();
    let mut prod = (1.0_f64, 0.0_f64);
    for j in 0..l {
        let edge = complex_inner_paired(vertices[j], vertices[(j + 1) % l]);
        prod = (
            prod.0 * edge.0 - prod.1 * edge.1,
            prod.0 * edge.1 + prod.1 * edge.0,
        );
    }
    let mag = prod.0.hypot(prod.1);
    let phase = prod.1.atan2(prod.0);
    (prod.0, prod.1, mag, phase)
}
