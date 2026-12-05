use serde::Serialize;
use std::env;
use std::fs;
use std::path::Path;
use std::time::Instant;

const ALPHA_TAIL: f64 = 0.20;
const H2_ALPHA: f64 = 0.025;
const H2_TWO_SIDED_TAIL: f64 = 0.0125;
const ETA_G: f64 = 0.30;
const ETA_P: f64 = 0.30;
const GRID_STEPS: usize = 40;
const STRATA: usize = 6;
const WORLDS_PER_STRATUM: usize = 20;
const N_WORLDS: usize = STRATA * WORLDS_PER_STRATUM;

#[derive(Clone, Copy)]
struct Component {
    lo: f64,
    hi: f64,
    mass: f64,
}

#[derive(Clone)]
struct Dist {
    components: Vec<Component>,
}

impl Dist {
    fn uniform(lo: f64, hi: f64) -> Self {
        Self {
            components: vec![Component { lo, hi, mass: 1.0 }],
        }
    }

    fn atoms(parts: &[(f64, f64)]) -> Self {
        Self {
            components: parts
                .iter()
                .map(|&(x, mass)| Component { lo: x, hi: x, mass })
                .collect(),
        }
    }

    fn mixture(parts: &[(f64, f64, f64)]) -> Self {
        Self {
            components: parts
                .iter()
                .map(|&(lo, hi, mass)| Component { lo, hi, mass })
                .collect(),
        }
    }

    fn quantile(&self, u: f64) -> f64 {
        let u = u.clamp(0.0, 1.0 - f64::EPSILON);
        let mut cumulative = 0.0;
        for component in &self.components {
            let next = cumulative + component.mass;
            if u < next || (next >= 1.0 && u <= next) {
                if component.hi <= component.lo {
                    return component.lo;
                }
                let local = ((u - cumulative) / component.mass).clamp(0.0, 1.0);
                return component.lo + (component.hi - component.lo) * local;
            }
            cumulative = next;
        }
        self.components.last().map_or(0.0, |c| c.hi)
    }

    fn cdf_shifted(&self, x: f64, shift: f64) -> f64 {
        self.components
            .iter()
            .map(|c| {
                let lo = c.lo + shift;
                let hi = c.hi + shift;
                if hi <= lo {
                    if x >= lo {
                        c.mass
                    } else {
                        0.0
                    }
                } else {
                    c.mass * ((x - lo) / (hi - lo)).clamp(0.0, 1.0)
                }
            })
            .sum()
    }

    fn support(&self) -> (f64, f64) {
        let lo = self
            .components
            .iter()
            .map(|c| c.lo)
            .fold(f64::INFINITY, f64::min);
        let hi = self
            .components
            .iter()
            .map(|c| c.hi)
            .fold(f64::NEG_INFINITY, f64::max);
        (lo, hi)
    }
}

#[derive(Clone, Copy)]
enum Pairing {
    Positive,
    Negative,
    Independent,
}

impl Pairing {
    fn label(self) -> &'static str {
        match self {
            Self::Positive => "positive",
            Self::Negative => "negative",
            Self::Independent => "independent",
        }
    }
}

#[derive(Clone)]
struct Scenario {
    id: String,
    family: String,
    pairing: Pairing,
    gen: Dist,
    pooled: Dist,
    offsets: [f64; STRATA],
    gen_shift: f64,
    is_null: bool,
    seed: u64,
}

#[derive(Clone, Copy)]
struct Rng(u64);

impl Rng {
    fn next(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x
    }

    fn unit(&mut self) -> f64 {
        (((self.next() >> 11) as f64) + 0.5) / ((1_u64 << 53) as f64)
    }
}

struct Samples {
    gen: [Vec<f64>; STRATA],
    pooled: [Vec<f64>; STRATA],
}

impl Samples {
    fn new() -> Self {
        Self {
            gen: std::array::from_fn(|_| Vec::with_capacity(WORLDS_PER_STRATUM)),
            pooled: std::array::from_fn(|_| Vec::with_capacity(WORLDS_PER_STRATUM)),
        }
    }

    fn flattened(&self) -> (Vec<f64>, Vec<f64>) {
        let mut gen = Vec::with_capacity(N_WORLDS);
        let mut pooled = Vec::with_capacity(N_WORLDS);
        for s in 0..STRATA {
            gen.extend_from_slice(&self.gen[s]);
            pooled.extend_from_slice(&self.pooled[s]);
        }
        (gen, pooled)
    }
}

fn generate_samples(scenario: &Scenario, rng: &mut Rng) -> Samples {
    let mut samples = Samples::new();
    for s in 0..STRATA {
        let shift = scenario.offsets[s];
        for _ in 0..WORLDS_PER_STRATUM {
            let u = rng.unit();
            let v = rng.unit();
            let up = match scenario.pairing {
                Pairing::Positive => u,
                Pairing::Negative => 1.0 - u,
                Pairing::Independent => v,
            };
            let g = scenario.gen.quantile(u) + shift + scenario.gen_shift;
            let p = scenario.pooled.quantile(up) + shift;
            debug_assert!((0.0..=1.0).contains(&g));
            debug_assert!((0.0..=1.0).contains(&p));
            samples.gen[s].push(g);
            samples.pooled[s].push(p);
        }
    }
    samples
}

fn psi(x: f64, threshold: f64) -> f64 {
    threshold - (threshold - x).max(0.0) / ALPHA_TAIL
}

fn cvar(values: &[f64]) -> f64 {
    let mut sorted = values.to_vec();
    sorted.sort_by(f64::total_cmp);
    let tail = ALPHA_TAIL * sorted.len() as f64;
    let whole = tail.floor() as usize;
    let frac = tail - whole as f64;
    let mut sum: f64 = sorted[..whole].iter().sum();
    if frac > 0.0 {
        sum += frac * sorted[whole];
    }
    sum / tail
}

fn population_cvar(dist: &Dist, offsets: &[f64; STRATA], shift: f64) -> f64 {
    let (lo, hi) = dist.support();
    let lower = (lo + offsets[0] + shift).min(0.0).max(-1.0);
    let upper = (hi + offsets[STRATA - 1] + shift).max(1.0).min(2.0);
    let mut sum = 0.0;
    let slices = 20_000usize;
    for i in 0..slices {
        let u = ALPHA_TAIL * (i as f64 + 0.5) / slices as f64;
        let mut left = lower;
        let mut right = upper;
        for _ in 0..52 {
            let mid = (left + right) * 0.5;
            let f: f64 = offsets
                .iter()
                .map(|off| dist.cdf_shifted(mid, off + shift) / STRATA as f64)
                .sum();
            if f >= u {
                right = mid;
            } else {
                left = mid;
            }
        }
        sum += right;
    }
    sum / slices as f64
}

fn empirical_cdf_band(
    samples: &[Vec<f64>; STRATA],
    support: &[f64],
    eps: f64,
    upper: bool,
) -> Vec<f64> {
    let mut band = Vec::with_capacity(support.len());
    for &x in support {
        if x >= 1.0 {
            band.push(1.0);
            continue;
        }
        let mut mixture = 0.0;
        for stratum in samples {
            let count = stratum.partition_point(|v| *v <= x) as f64;
            let fhat = count / WORLDS_PER_STRATUM as f64;
            let f = if upper {
                (fhat + eps).min(1.0)
            } else {
                (fhat - eps).max(0.0)
            };
            mixture += f / STRATA as f64;
        }
        band.push(mixture);
    }
    band
}

fn quantile_integral(support: &[f64], cdf: &[f64]) -> f64 {
    let mut previous = 0.0;
    let mut integral = 0.0;
    for (&x, &p) in support.iter().zip(cdf) {
        let upto = p.min(ALPHA_TAIL);
        if upto > previous {
            integral += x * (upto - previous);
        }
        previous = previous.max(p);
        if previous >= ALPHA_TAIL {
            break;
        }
    }
    integral / ALPHA_TAIL
}

fn cvar_bounds(samples: &[Vec<f64>; STRATA], support: &[f64], eps: f64) -> (f64, f64) {
    // F_upper yields the lower quantile envelope; F_lower yields the upper.
    let f_upper = empirical_cdf_band(samples, support, eps, true);
    let f_lower = empirical_cdf_band(samples, support, eps, false);
    (
        quantile_integral(support, &f_upper),
        quantile_integral(support, &f_lower),
    )
}

fn h2a_interval(samples: &Samples) -> (f64, f64, f64) {
    // Bonferroni over two arms x six strata, with H2 family alpha 0.025.
    let alpha_band = H2_ALPHA / (2.0 * STRATA as f64);
    let eps = ((2.0 / alpha_band).ln() / (2.0 * WORLDS_PER_STRATUM as f64)).sqrt();
    let (g, p) = samples.flattened();
    let mut support = Vec::with_capacity(N_WORLDS * 2 + 2);
    support.push(0.0);
    support.extend(g);
    support.extend(p);
    support.push(1.0);
    support.sort_by(f64::total_cmp);
    support.dedup_by(|a, b| *a == *b);
    let (g_lo, g_hi) = cvar_bounds(&samples.gen, &support, eps);
    let (p_lo, p_hi) = cvar_bounds(&samples.pooled, &support, eps);
    (g_lo - p_hi, g_hi - p_lo, eps)
}

fn iut_lcb(samples: &Samples, fixed_threshold: f64, fixed_is_gen: bool, delta: f64) -> f64 {
    let grid_n = GRID_STEPS + 1;
    let log_factor = ((grid_n as f64) / delta).ln();
    let mut min_lcb = f64::INFINITY;
    for j in 0..=GRID_STEPS {
        let tau = j as f64 / GRID_STEPS as f64;
        let range = 5.0 * (fixed_threshold + tau);
        // Sum of squared stratified weights/ranges: R^2 * 6*(1/6)^2/20 = R^2/120.
        let radius = (0.5 * log_factor * range * range / N_WORLDS as f64).sqrt();
        let mut mean = 0.0;
        for s in 0..STRATA {
            let mut stratum_sum = 0.0;
            for i in 0..WORLDS_PER_STRATUM {
                let (x, y) = if fixed_is_gen {
                    (
                        psi(samples.gen[s][i], fixed_threshold),
                        psi(samples.pooled[s][i], tau),
                    )
                } else {
                    (
                        psi(samples.pooled[s][i], fixed_threshold),
                        psi(samples.gen[s][i], tau),
                    )
                };
                stratum_sum += x - y;
            }
            mean += stratum_sum / (WORLDS_PER_STRATUM as f64 * STRATA as f64);
        }
        min_lcb = min_lcb.min(mean - radius);
    }
    // Nearest grid point is at most 1/(2M) away; threshold Lipschitz constant is 4.
    min_lcb - 2.0 / GRID_STEPS as f64
}

fn h2b_interval(samples: &Samples) -> (f64, f64, f64) {
    let lower = iut_lcb(samples, ETA_G, true, H2_TWO_SIDED_TAIL);
    let reverse_lower = iut_lcb(samples, ETA_P, false, H2_TWO_SIDED_TAIL);
    (lower, -reverse_lower, (-reverse_lower - lower).max(0.0))
}

fn wilson(k: usize, n: usize) -> [f64; 3] {
    let z = 1.959_963_984_540_054;
    let nf = n as f64;
    let phat = k as f64 / nf;
    let z2 = z * z;
    let denom = 1.0 + z2 / nf;
    let center = (phat + z2 / (2.0 * nf)) / denom;
    let half = z / denom * (phat * (1.0 - phat) / nf + z2 / (4.0 * nf * nf)).sqrt();
    [phat, (center - half).max(0.0), (center + half).min(1.0)]
}

#[derive(Serialize)]
struct Metric {
    count: usize,
    rate: f64,
    wilson_95: [f64; 2],
}

fn metric(count: usize, n: usize) -> Metric {
    let w = wilson(count, n);
    Metric {
        count,
        rate: w[0],
        wilson_95: [w[1], w[2]],
    }
}

#[derive(Serialize)]
struct FixtureResult {
    fixture_id: String,
    family: String,
    pairing: String,
    is_null: bool,
    true_delta: f64,
    replications: usize,
    h2a_false_superiority_or_power: Metric,
    h2b_false_superiority_or_power: Metric,
    h2a_interval_coverage: Metric,
    h2b_interval_coverage: Metric,
    h2a_mid_lower_bound: Metric,
    h2b_mid_lower_bound: Metric,
    h2b_equivalence: Metric,
    mean_empirical_delta: f64,
    empirical_delta_bias: f64,
    h2a_mean_interval_width: f64,
    h2b_mean_interval_width: f64,
}

#[derive(Serialize)]
struct Qualification {
    schema: &'static str,
    mode: &'static str,
    clusters: usize,
    clusters_per_stratum: usize,
    strata_weights: [f64; STRATA],
    development_fixed_thresholds: [f64; 2],
    h2_alpha: f64,
    h2_two_sided_tail_alpha: f64,
    threshold_grid_intervals: usize,
    fixed_rng_seed_policy: &'static str,
    runtime_seconds: f64,
    fixtures: Vec<FixtureResult>,
}

fn record_fixture(scenario: &Scenario, reps: usize) -> FixtureResult {
    let mut rng = Rng(scenario.seed.max(1));
    let true_g = population_cvar(&scenario.gen, &scenario.offsets, scenario.gen_shift);
    let true_p = population_cvar(&scenario.pooled, &scenario.offsets, 0.0);
    let truth = true_g - true_p;
    let mut a_reject = 0;
    let mut b_reject = 0;
    let mut a_cover = 0;
    let mut b_cover = 0;
    let mut a_mid = 0;
    let mut b_mid = 0;
    let mut b_equiv = 0;
    let mut point_sum = 0.0;
    let mut a_width = 0.0;
    let mut b_width = 0.0;
    for _ in 0..reps {
        let samples = generate_samples(scenario, &mut rng);
        let (a_lo, a_hi, _) = h2a_interval(&samples);
        let b_lo_sup = iut_lcb(&samples, ETA_G, true, H2_ALPHA);
        let (b_lo, b_hi, _) = h2b_interval(&samples);
        let (gen_values, pooled_values) = samples.flattened();
        point_sum += cvar(&gen_values) - cvar(&pooled_values);
        a_reject += usize::from(a_lo > 0.0);
        b_reject += usize::from(b_lo_sup > 0.0);
        a_cover += usize::from(a_lo <= truth + 1e-4 && a_hi >= truth - 1e-4);
        b_cover += usize::from(b_lo <= truth + 1e-4 && b_hi >= truth - 1e-4);
        a_mid += usize::from(a_lo > 0.03);
        b_mid += usize::from(b_lo > 0.03);
        b_equiv += usize::from(b_lo > -0.015 && b_hi < 0.015);
        a_width += a_hi - a_lo;
        b_width += (b_hi - b_lo).max(0.0);
    }
    FixtureResult {
        fixture_id: scenario.id.clone(),
        family: scenario.family.clone(),
        pairing: scenario.pairing.label().to_string(),
        is_null: scenario.is_null,
        true_delta: truth,
        replications: reps,
        h2a_false_superiority_or_power: metric(a_reject, reps),
        h2b_false_superiority_or_power: metric(b_reject, reps),
        h2a_interval_coverage: metric(a_cover, reps),
        h2b_interval_coverage: metric(b_cover, reps),
        h2a_mid_lower_bound: metric(a_mid, reps),
        h2b_mid_lower_bound: metric(b_mid, reps),
        h2b_equivalence: metric(b_equiv, reps),
        mean_empirical_delta: point_sum / reps as f64,
        empirical_delta_bias: point_sum / reps as f64 - truth,
        h2a_mean_interval_width: a_width / reps as f64,
        h2b_mean_interval_width: b_width / reps as f64,
    }
}

fn scenario(
    id: &str,
    family: &str,
    pairing: Pairing,
    gen: Dist,
    pooled: Dist,
    offsets: [f64; STRATA],
    shift: f64,
    is_null: bool,
    seed: u64,
) -> Scenario {
    Scenario {
        id: id.to_string(),
        family: family.to_string(),
        pairing,
        gen,
        pooled,
        offsets,
        gen_shift: shift,
        is_null,
        seed,
    }
}

fn scenarios() -> Vec<Scenario> {
    let zero = [0.0; STRATA];
    let uniform = Dist::uniform(0.20, 0.80);
    let tied_g = Dist::atoms(&[(0.05, 0.15), (0.65, 0.85)]);
    let tied_p = Dist::atoms(&[(0.10, 0.10), (0.30, 0.10), (0.80, 0.80)]);
    let near_atoms = Dist::mixture(&[(0.19, 0.21, 0.20), (0.64, 0.66, 0.80)]);
    let constant = Dist::atoms(&[(0.50, 1.0)]);
    let near_constant = Dist::uniform(0.499, 0.501);
    let unequal_g = Dist::atoms(&[(0.20, 0.20), (0.40, 0.80)]);
    let unequal_p = Dist::atoms(&[(0.20, 0.20), (0.80, 0.80)]);
    let heterogeneous = [-0.15, -0.09, -0.03, 0.03, 0.09, 0.15];
    let pairings = [Pairing::Positive, Pairing::Negative, Pairing::Independent];
    let mut all = Vec::new();
    let mut seed = 0x9040_0001u64;
    for pairing in pairings {
        all.push(scenario(
            &format!("null_continuous_{}", pairing.label()),
            "continuous_uniform",
            pairing,
            uniform.clone(),
            uniform.clone(),
            zero,
            0.0,
            true,
            seed,
        ));
        seed += 1;
    }
    for pairing in pairings {
        all.push(scenario(
            &format!("null_tied_atoms_{}", pairing.label()),
            "discrete_tied_atoms_unequal_margins",
            pairing,
            tied_g.clone(),
            tied_p.clone(),
            zero,
            0.0,
            true,
            seed,
        ));
        seed += 1;
    }
    all.push(scenario(
        "null_near_atoms_independent",
        "near_atoms",
        Pairing::Independent,
        near_atoms.clone(),
        near_atoms,
        zero,
        0.0,
        true,
        seed,
    ));
    seed += 1;
    all.push(scenario(
        "null_constant_positive",
        "constant",
        Pairing::Positive,
        constant.clone(),
        constant,
        zero,
        0.0,
        true,
        seed,
    ));
    seed += 1;
    all.push(scenario(
        "null_near_degenerate_independent",
        "near_degenerate",
        Pairing::Independent,
        near_constant.clone(),
        near_constant,
        zero,
        0.0,
        true,
        seed,
    ));
    seed += 1;
    for pairing in pairings {
        all.push(scenario(
            &format!("null_unequal_variance_{}", pairing.label()),
            "equal_cvar_unequal_marginal_variance",
            pairing,
            unequal_g.clone(),
            unequal_p.clone(),
            zero,
            0.0,
            true,
            seed,
        ));
        seed += 1;
    }
    all.push(scenario(
        "null_stratified_heterogeneous_independent",
        "stratified_heterogeneous_location",
        Pairing::Independent,
        uniform.clone(),
        uniform.clone(),
        heterogeneous,
        0.0,
        true,
        seed,
    ));
    seed += 1;
    all.push(scenario(
        "null_strict_negative_effect",
        "strict_negative_effect",
        Pairing::Independent,
        uniform.clone(),
        uniform.clone(),
        zero,
        -0.032,
        true,
        seed,
    ));
    seed += 1;

    for base in ["continuous", "unequal_variance"] {
        let (g, p, family) = if base == "continuous" {
            (uniform.clone(), uniform.clone(), "continuous_uniform_shift")
        } else {
            (
                unequal_g.clone(),
                unequal_p.clone(),
                "unequal_variance_shift",
            )
        };
        for delta in [0.0228, 0.0320, 0.0442] {
            for pairing in pairings {
                all.push(scenario(
                    &format!("alt_{base}_d{:.4}_{}", delta, pairing.label()),
                    family,
                    pairing,
                    g.clone(),
                    p.clone(),
                    zero,
                    delta,
                    false,
                    seed,
                ));
                seed += 1;
            }
        }
    }
    all
}

fn run(reps: usize, smoke: bool) -> Result<(), Box<dyn std::error::Error>> {
    let start = Instant::now();
    let all = scenarios();
    if !smoke && all.len() != 32 {
        return Err(format!("unexpected fixture count: {}", all.len()).into());
    }
    let fixtures = all
        .iter()
        .map(|s| {
            if smoke {
                let mut development = s.clone();
                development.seed ^= 0x534d_4f4b_455f_3031;
                record_fixture(&development, reps)
            } else {
                record_fixture(s, reps)
            }
        })
        .collect();
    let doc = Qualification {
        schema: "gen04_h2_feasibility_qualification/v1",
        mode: if smoke {
            "SMOKE_DEVELOPMENT_ONLY"
        } else {
            "INDEPENDENT_SYNTHETIC_QUALIFICATION"
        },
        clusters: N_WORLDS,
        clusters_per_stratum: WORLDS_PER_STRATUM,
        strata_weights: [1.0 / STRATA as f64; STRATA],
        development_fixed_thresholds: [ETA_G, ETA_P],
        h2_alpha: H2_ALPHA,
        h2_two_sided_tail_alpha: H2_TWO_SIDED_TAIL,
        threshold_grid_intervals: GRID_STEPS,
        fixed_rng_seed_policy:
            "qualification uses scenario seeds frozen in source; development smoke XORs a disjoint fixed seed mask",
        runtime_seconds: start.elapsed().as_secs_f64(),
        fixtures,
    };
    let json = serde_json::to_string_pretty(&doc)?;
    let output = if smoke {
        "experiments/genesis-gen-04/h2-feasibility-v01/results/smoke_development.json"
    } else {
        "experiments/genesis-gen-04/h2-feasibility-v01/results/h2_qualification_v01.json"
    };
    if let Some(parent) = Path::new(output).parent() {
        fs::create_dir_all(parent)?;
    }
    fs::write(output, &json)?;
    println!(
        "wrote {output} ({} fixtures x {reps} reps); elapsed {:.3}s",
        all.len(),
        doc.runtime_seconds
    );
    Ok(())
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = env::args().collect();
    if args.iter().any(|a| a == "--smoke") {
        run(20, true)
    } else if args.iter().any(|a| a == "--qualify") {
        run(1_000, false)
    } else {
        Err("usage: gen04-h2-feasibility-v01 --smoke | --qualify".into())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn empirical_fractional_cvar_handles_partial_tail() {
        assert!((cvar(&[0., 1., 2., 3., 4.]) - 0.0).abs() < 1e-12);
        assert!((cvar(&[0., 1., 2., 3., 4., 5., 6., 7., 8., 9.]) - 0.5).abs() < 1e-12);
    }

    #[test]
    fn ru_reward_form_matches_lower_tail_for_atoms() {
        let d = Dist::atoms(&[(0.05, 0.15), (0.65, 0.85)]);
        let cv = population_cvar(&d, &[0.0; STRATA], 0.0);
        let mut best = f64::NEG_INFINITY;
        for i in 0..=10_000 {
            best = best
                .max(0.15 * psi(0.05, i as f64 / 10_000.0) + 0.85 * psi(0.65, i as f64 / 10_000.0));
        }
        assert!((cv - 0.20).abs() < 1e-4);
        assert!((best - cv).abs() < 1e-4);
    }

    #[test]
    fn paired_hypothesis_null_margins_are_equal() {
        let g = Dist::atoms(&[(0.05, 0.15), (0.65, 0.85)]);
        let p = Dist::atoms(&[(0.10, 0.10), (0.30, 0.10), (0.80, 0.80)]);
        let offsets = [0.0; STRATA];
        assert!(
            (population_cvar(&g, &offsets, 0.0) - population_cvar(&p, &offsets, 0.0)).abs() < 1e-4
        );
    }

    #[test]
    fn iut_continuous_grid_correction_is_nonzero_and_conservative() {
        let mut samples = Samples::new();
        for s in 0..STRATA {
            samples.gen[s].resize(WORLDS_PER_STRATUM, 0.5);
            samples.pooled[s].resize(WORLDS_PER_STRATUM, 0.5);
        }
        let l = iut_lcb(&samples, ETA_G, true, H2_ALPHA);
        assert!(l < 0.0);
        assert!((2.0 / GRID_STEPS as f64 - 0.05).abs() < 1e-12);
    }

    #[test]
    fn qualification_has_frozen_fixture_population() {
        assert_eq!(scenarios().len(), 32);
    }
}
