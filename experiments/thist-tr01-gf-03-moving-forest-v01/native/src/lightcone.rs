//! Fixed-axis light-cone observer (O4), restricted to its admitted input contract.
//!
//! Light-cone coordinates u = t + x1, v = t − x1 diagonalise a boost along e1: u ↦ λu, v ↦ λ⁻¹v with
//! λ = (1+p)/(1−p). Each boost multiplies a scale, so a long collinear word needs no cancelling subtraction.
//! Contract: every boost is along e1; every rotation fixes e1 (acts on the transverse block only). Anything
//! else is refused as `OutsideContract`; the observer never guesses.

use crate::compile::Gen;

#[derive(Clone, Debug, PartialEq)]
pub enum LightConeResult {
    Value(f64),
    OutsideContract(String),
}

/// Distance from the origin of the point W·o, for W in the admitted family.
pub fn lightcone_distance_from_origin(word: &[Gen]) -> LightConeResult {
    let mut log_lambda_scale = 1.0_f64; // product of λ, kept multiplicatively
    let rest_norm2 = 0.0_f64; // the origin has no transverse component; transverse rotations keep it at 0
    for g in word.iter().rev() {
        match g {
            Gen::Boost { p } => {
                if p.iter().skip(1).any(|x| *x != 0.0) {
                    return LightConeResult::OutsideContract("boost not aligned with e1".into());
                }
                let lam = (1.0 + p[0]) / (1.0 - p[0]);
                log_lambda_scale *= lam;
            }
            Gen::Rot { m, r } => {
                // admitted only if e1 is fixed: first row and first column are e1
                let fixes_e1 = (0..*m).all(|j| r[j] == if j == 0 { 1.0 } else { 0.0 })
                    && (0..*m).all(|i| r[i * m] == if i == 0 { 1.0 } else { 0.0 });
                if !fixes_e1 {
                    return LightConeResult::OutsideContract("rotation moves e1".into());
                }
            }
        }
    }
    // u = Λ·1, v = 1/Λ, t = (u+v)/2, x1 = (u−v)/2; distance from origin = asinh(sqrt(x1² + |rest|²)).
    let u = log_lambda_scale;
    let v = 1.0 / log_lambda_scale;
    let x1 = 0.5 * (u - v);
    LightConeResult::Value((x1 * x1 + rest_norm2).sqrt().asinh())
}

/// Relative light-cone observer for a pair of words: W = W1⁻¹ W2 must be in the admitted family.
pub fn lightcone_pair(w1: &[Gen], w2: &[Gen]) -> LightConeResult {
    let mut w = crate::compile::invert_word(w1);
    w.extend_from_slice(w2);
    lightcone_distance_from_origin(&w)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn collinear_word_gives_sum_of_rapidities() {
        let p1 = 0.25;
        let p2 = 0.4;
        let w = vec![Gen::Boost { p: vec![p1, 0.0] }, Gen::Boost { p: vec![p2, 0.0] }];
        let LightConeResult::Value(d) = lightcone_distance_from_origin(&w) else { panic!() };
        let tau = 2.0 * p1.atanh() + 2.0 * p2.atanh();
        assert!((d - tau).abs() < 1e-12, "{d} vs {tau}");
    }

    #[test]
    fn transverse_boost_is_refused() {
        let w = vec![Gen::Boost { p: vec![0.0, 0.3] }];
        assert!(matches!(lightcone_distance_from_origin(&w), LightConeResult::OutsideContract(_)));
    }
}
