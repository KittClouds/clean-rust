//! Exact Boolean-lattice Mobius inversion (Harsanyi dividends) and Shapley contributions (`EXP-3C`).

use anyhow::{ensure, Result};
use serde::Serialize;

#[derive(Clone, Debug, Serialize)]
pub struct MobiusShapleyReport {
    pub endpoint: String,
    pub baseline_v0: f64,
    pub full_v15: f64,
    pub total_gain: f64,
    pub shapley: [(String, f64); 4],
    pub mobius_terms: Vec<MobiusTerm>,
    pub max_inverse_residual: f64,
    pub shapley_efficiency_residual: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct MobiusTerm {
    pub mask: usize,
    pub subset_label: String,
    pub order: u32,
    pub dividend: f64,
}

pub fn analyze_2p4(endpoint: &str, factors: [&str; 4], vals: &[f64; 16]) -> Result<MobiusShapleyReport> {
    // Exact Mobius transform: m(T) = sum_{S subseteq T} (-1)^(|T \ S|) v(S)
    let mut mob = [0.0_f64; 16];
    for t in 0..16_usize {
        let mut acc = 0.0_f64;
        for s in 0..16_usize {
            if (s & t) == s {
                let diff = (t ^ s).count_ones();
                let sign = if diff % 2 == 0 { 1.0 } else { -1.0 };
                acc += sign * vals[s];
            }
        }
        mob[t] = acc;
    }

    // Verify inverse identity sum_{T subseteq S} m(T) == v(S)
    let mut max_inv_res = 0.0_f64;
    for s in 0..16_usize {
        let mut rec = 0.0_f64;
        for t in 0..16_usize {
            if (t & s) == t {
                rec += mob[t];
            }
        }
        max_inv_res = max_inv_res.max((rec - vals[s]).abs());
    }
    ensure!(max_inv_res < 1e-7, "Mobius inverse residual too large on {endpoint}: {max_inv_res}");

    // Shapley via exact Harsanyi relation: phi_i = sum_{T ni i} m(T) / |T|
    let mut phi = [0.0_f64; 4];
    for i in 0..4_usize {
        let mut acc = 0.0_f64;
        for t in 1..16_usize {
            if (t & (1 << i)) != 0 {
                acc += mob[t] / f64::from(t.count_ones());
            }
        }
        phi[i] = acc;
    }

    let total_gain = vals[15] - vals[0];
    let eff_res = (phi.iter().sum::<f64>() - total_gain).abs();
    ensure!(eff_res < 1e-7, "Shapley efficiency residual too large on {endpoint}: {eff_res}");

    let mut terms = Vec::with_capacity(16);
    for (t, &div) in mob.iter().enumerate() {
        let mut parts = Vec::new();
        for (i, &nm) in factors.iter().enumerate() {
            if (t & (1 << i)) != 0 {
                parts.push(nm);
            }
        }
        let lbl = if parts.is_empty() { "EMPTY".to_string() } else { parts.join("+") };
        terms.push(MobiusTerm {
            mask: t,
            subset_label: lbl,
            order: t.count_ones(),
            dividend: (div * 1_000_000.0).round() / 1_000_000.0,
        });
    }

    Ok(MobiusShapleyReport {
        endpoint: endpoint.to_string(),
        baseline_v0: (vals[0] * 1_000_000.0).round() / 1_000_000.0,
        full_v15: (vals[15] * 1_000_000.0).round() / 1_000_000.0,
        total_gain: (total_gain * 1_000_000.0).round() / 1_000_000.0,
        shapley: [
            (factors[0].to_string(), (phi[0] * 1_000_000.0).round() / 1_000_000.0),
            (factors[1].to_string(), (phi[1] * 1_000_000.0).round() / 1_000_000.0),
            (factors[2].to_string(), (phi[2] * 1_000_000.0).round() / 1_000_000.0),
            (factors[3].to_string(), (phi[3] * 1_000_000.0).round() / 1_000_000.0),
        ],
        mobius_terms: terms,
        max_inverse_residual: max_inv_res,
        shapley_efficiency_residual: eff_res,
    })
}
