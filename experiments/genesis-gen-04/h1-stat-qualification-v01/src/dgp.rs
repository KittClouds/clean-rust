use crate::sebb_reference::CELLS;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Pairing { Comonotone, Independent, Countermonotone }

impl Pairing {
    pub const ALL: [Self; 3] = [Self::Comonotone, Self::Independent, Self::Countermonotone];
    pub fn name(self) -> &'static str {
        match self { Self::Comonotone => "comonotone", Self::Independent => "independent", Self::Countermonotone => "countermonotone" }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Family {
    Smooth,
    TiedSkew,
    RareEvent,
    Heterogeneous,
    NearDegenerate,
    ZeroVariance,
}

impl Family {
    pub const ALL: [Self; 6] = [Self::Smooth, Self::TiedSkew, Self::RareEvent, Self::Heterogeneous, Self::NearDegenerate, Self::ZeroVariance];
    pub fn name(self) -> &'static str {
        match self {
            Self::Smooth => "smooth_continuous",
            Self::TiedSkew => "skewed_tied_unequal_margins",
            Self::RareEvent => "rare_event_bernoulli",
            Self::Heterogeneous => "heterogeneous_cell_effects",
            Self::NearDegenerate => "near_degenerate_continuous",
            Self::ZeroVariance => "zero_variance_deterministic",
        }
    }
    pub fn power_eligible(self) -> bool { self != Self::ZeroVariance }
}

#[derive(Clone, Copy, Debug)]
pub struct SplitMix64 { state: u64 }

impl SplitMix64 {
    pub fn new(seed: u64) -> Self { Self { state: seed } }
    fn next_u64(&mut self) -> u64 {
        self.state = self.state.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.state;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }
    pub fn unit(&mut self) -> f64 {
        ((self.next_u64() >> 11) as f64 + 0.5) / ((1u64 << 53) as f64)
    }
}

/// Exact allocations: six G strata receive equal totals, then each G stratum
/// is divided as evenly as possible across the three novelty tiers.
pub fn balanced_cell_counts(total: usize) -> [usize; CELLS] {
    assert!(total % 6 == 0);
    let per_g = total / 6;
    let base = per_g / 3;
    let rem = per_g % 3;
    let mut ns = [base; CELLS];
    for g in 0..6 {
        for r in 0..rem { ns[g * 3 + (g + r) % 3] += 1; }
    }
    ns
}

pub fn seed(family: Family, delta: f64, pairing: Pairing, worlds: usize, rep: usize) -> u64 {
    let ids = [family as u64, delta.to_bits(), pairing as u64, worlds as u64, rep as u64];
    let mut x = 0x91E1_0DA5_C79E_7B1Du64;
    for v in ids {
        x ^= v.wrapping_add(0x9E37_79B9_7F4A_7C15).rotate_left(17);
        x = x.wrapping_mul(0xBF58_476D_1CE4_E5B9);
        x ^= x >> 29;
    }
    x
}

/// Generate paired cluster-level outcomes (pooled, ordinary) and exact paired
/// differences in fixed N-by-G cells. Each latent U is shared, independent, or
/// reflected to impose the declared rank coupling. All outcomes lie in [0,1].
pub fn generate(family: Family, delta: f64, pairing: Pairing, ns: [usize; CELLS], rng: &mut SplitMix64,
                diffs: &mut Vec<f64>, cell_ids: &mut Vec<u8>) {
    let n: usize = ns.iter().sum();
    diffs.clear(); cell_ids.clear();
    if diffs.capacity() < n { diffs.reserve(n); }
    if cell_ids.capacity() < n { cell_ids.reserve(n); }
    for (cell, &count) in ns.iter().enumerate() {
        for _ in 0..count {
            let u_p = rng.unit();
            let u_o = match pairing { Pairing::Comonotone => u_p, Pairing::Independent => rng.unit(), Pairing::Countermonotone => 1.0 - u_p };
            let ordinary = outcome(family, false, cell, delta, u_o);
            let pooled = outcome(family, true, cell, delta, u_p);
            diffs.push(pooled - ordinary);
            cell_ids.push(cell as u8);
        }
    }
}

fn outcome(f: Family, pooled: bool, cell: usize, delta: f64, u: f64) -> f64 {
    let tier = cell % 3;
    match f {
        Family::Smooth => {
            let base = 0.20 + 0.60 * u;
            base + if pooled { delta } else { 0.0 }
        }
        Family::TiedSkew => {
            // Equal means (0.20) under the null, unequal skew and variance;
            // atoms create a tied discrete distribution.
            if pooled {
                (if u < 0.80 { 0.10 } else { 0.60 }) + delta
            } else if u < 0.50 { 0.05 } else { 0.35 }
        }
        Family::RareEvent => {
            let p = 0.12 + if pooled { delta } else { 0.0 };
            f64::from(u < p)
        }
        Family::Heterogeneous => {
            // Cell means differ, while equally many positive and negative
            // interaction offsets average to zero under the declared 1/18 mix.
            let base = 0.18 + 0.06 * tier as f64;
            let interaction = if cell % 2 == 0 { 0.045 } else { -0.045 };
            let p = base + if pooled { delta + interaction } else { 0.0 };
            f64::from(u < p)
        }
        Family::NearDegenerate => {
            let base = 0.499 + 0.002 * u;
            base + if pooled { delta } else { 0.0 }
        }
        Family::ZeroVariance => 0.45 + if pooled { delta } else { 0.0 },
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn allocations_retain_equal_g_margins_and_balanced_n_tiers() {
        for total in [120, 300, 600, 1200] {
            let ns = balanced_cell_counts(total);
            assert_eq!(ns.iter().sum::<usize>(), total);
            for g in 0..6 { assert_eq!(ns[g*3..g*3+3].iter().sum::<usize>(), total/6); }
            for t in 0..3 { assert_eq!((0..6).map(|g| ns[g*3+t]).sum::<usize>(), total/3); }
        }
    }
    #[test]
    fn all_synthetic_arm_outcomes_are_bounded() {
        for family in Family::ALL {
            for delta in [-0.10, -0.04, -0.025, 0.0, 0.025, 0.04, 0.05, 0.06, 0.10, 0.1765] {
                let ns = balanced_cell_counts(120); let mut rng = SplitMix64::new(17);
                let mut d = Vec::new(); let mut c = Vec::new();
                generate(family, delta, Pairing::Independent, ns, &mut rng, &mut d, &mut c);
                assert!(d.iter().all(|x| (-1.0..=1.0).contains(x)), "{} {}", family.name(), delta);
            }
        }
    }
    #[test]
    fn deterministic_seed_and_pairing_are_reproducible() {
        let ns = balanced_cell_counts(120); let mut a = SplitMix64::new(5); let mut b = SplitMix64::new(5);
        let mut da = Vec::new(); let mut ca = Vec::new(); let mut db = Vec::new(); let mut cb = Vec::new();
        generate(Family::TiedSkew, 0.06, Pairing::Countermonotone, ns, &mut a, &mut da, &mut ca);
        generate(Family::TiedSkew, 0.06, Pairing::Countermonotone, ns, &mut b, &mut db, &mut cb);
        assert_eq!(da, db); assert_eq!(ca, cb);
    }
}
