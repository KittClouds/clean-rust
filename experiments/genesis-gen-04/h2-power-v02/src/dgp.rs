use crate::math::{Pair, CELLS};

#[derive(Clone, Copy, Debug)]
pub struct Component {
    pub low: f64,
    pub high: f64,
    pub weight: f64,
}

#[derive(Clone, Debug)]
pub struct Distribution {
    pub components: Vec<Component>,
}

impl Distribution {
    pub fn new(components: &[(f64, f64, f64)]) -> Self {
        let components: Vec<Component> = components.iter().map(|&(low, high, weight)| {
            Component { low, high, weight }
        }).collect();
        let total: f64 = components.iter().map(|c| c.weight).sum();
        assert!((total - 1.0).abs() < 1e-12);
        assert!(components.iter().all(|c| c.low <= c.high && c.weight > 0.0));
        Self { components }
    }

    pub fn shifted(&self, delta: f64) -> Self {
        Self { components: self.components.iter().map(|c| Component {
            low: c.low + delta, high: c.high + delta, weight: c.weight,
        }).collect() }
    }

    pub fn sample(&self, u: f64) -> f64 {
        let u = u.clamp(0.0, f64::from_bits(1.0f64.to_bits() - 1));
        let mut cumulative = 0.0;
        for c in &self.components {
            cumulative += c.weight;
            if u < cumulative {
                let before = cumulative - c.weight;
                let within = ((u - before) / c.weight).clamp(0.0, 1.0);
                return c.low + (c.high - c.low) * within;
            }
        }
        self.components.last().unwrap().high
    }

    pub fn mean(&self) -> f64 {
        self.components.iter().map(|c| c.weight * (c.low + c.high) * 0.5).sum()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Pairing { Positive, Independent, Negative }

impl Pairing {
    pub fn name(self) -> &'static str {
        match self { Self::Positive => "positive", Self::Independent => "independent", Self::Negative => "negative" }
    }
}

#[derive(Clone, Debug)]
pub struct H2Spec {
    pub family: &'static str,
    pub p: Distribution,
    pub g: Distribution,
    pub delta_label: f64,
    pub offset_cells: bool,
}

impl H2Spec {
    pub fn true_delta(&self) -> f64 {
        mixture_cvar(&self.g, self.offset_cells) - mixture_cvar(&self.p, self.offset_cells)
    }

    pub fn generate(&self, ns: [usize; CELLS], pairing: Pairing, rng: &mut SplitMix64, out: &mut Vec<Pair>) {
        out.clear();
        let total = ns.iter().sum::<usize>();
        if out.capacity() < total { out.reserve(total); }
        for (cell, &n) in ns.iter().enumerate() {
            let offset = if self.offset_cells { cell_offset(cell) } else { 0.0 };
            for _ in 0..n {
                let u = rng.unit();
                let up = match pairing { Pairing::Positive => u, Pairing::Independent => rng.unit(), Pairing::Negative => 1.0 - u };
                out.push(Pair {
                    g: self.g.sample(u) + offset,
                    p: self.p.sample(up) + offset,
                    cell: cell as u8,
                });
            }
        }
    }
}

#[derive(Clone, Debug)]
pub struct H1Spec {
    pub family: &'static str,
    pub pooled: Distribution,
    pub ord: Distribution,
    pub delta_label: f64,
    pub offset_cells: bool,
}

impl H1Spec {
    pub fn true_delta(&self) -> f64 { self.pooled.mean() - self.ord.mean() }

    pub fn generate(&self, ns: [usize; CELLS], pairing: Pairing, rng: &mut SplitMix64,
                    values: &mut Vec<f64>, cells: &mut Vec<u8>) {
        values.clear(); cells.clear();
        let total: usize = ns.iter().sum();
        if values.capacity() < total { values.reserve(total); }
        if cells.capacity() < total { cells.reserve(total); }
        for (cell, &n) in ns.iter().enumerate() {
            let offset = if self.offset_cells { cell_offset(cell) } else { 0.0 };
            for _ in 0..n {
                let u = rng.unit();
                let u_ord = match pairing { Pairing::Positive => u, Pairing::Independent => rng.unit(), Pairing::Negative => 1.0 - u };
                values.push((self.pooled.sample(u) + offset) - (self.ord.sample(u_ord) + offset));
                cells.push(cell as u8);
            }
        }
    }
}

pub fn h2_alternatives() -> Vec<H2Spec> {
    let smooth = Distribution::new(&[(0.20, 0.70, 1.0)]);
    let near_atom = Distribution::new(&[(0.20, 0.22, 0.20), (0.64, 0.66, 0.80)]);
    let unequal = Distribution::new(&[(0.20, 0.22, 0.20), (0.48, 0.88, 0.80)]);
    let mut out = Vec::new();
    for (family, base) in [("smooth_uniform", smooth), ("near_atom_two_band", near_atom), ("unequal_upper_variance", unequal)] {
        for delta in [0.0228, 0.0300, 0.0320, 0.0442] {
            out.push(H2Spec { family, p: base.clone(), g: base.shifted(delta), delta_label: delta, offset_cells: true });
        }
    }
    out
}

pub fn h2_nulls() -> Vec<H2Spec> {
    let smooth = Distribution::new(&[(0.20, 0.70, 1.0)]);
    let near_atom = Distribution::new(&[(0.20, 0.22, 0.20), (0.64, 0.66, 0.80)]);
    let tied_g = Distribution::new(&[(0.10, 0.10, 0.20), (0.70, 0.70, 0.80)]);
    let tied_p = Distribution::new(&[(0.08, 0.08, 0.10), (0.12, 0.12, 0.10), (0.70, 0.70, 0.80)]);
    let constant = Distribution::new(&[(0.50, 0.50, 1.0)]);
    let near_constant = Distribution::new(&[(0.499, 0.501, 1.0)]);
    let unequal_p = Distribution::new(&[(0.20, 0.22, 0.20), (0.64, 0.66, 0.80)]);
    let unequal_g = Distribution::new(&[(0.20, 0.22, 0.20), (0.48, 0.88, 0.80)]);
    vec![
        H2Spec { family: "null_smooth_equal", p: smooth.clone(), g: smooth.clone(), delta_label: 0.0, offset_cells: true },
        H2Spec { family: "null_near_atom_equal", p: near_atom.clone(), g: near_atom, delta_label: 0.0, offset_cells: true },
        H2Spec { family: "null_tied_equal_cvar_unequal_margins", p: tied_p, g: tied_g, delta_label: 0.0, offset_cells: false },
        H2Spec { family: "null_constant", p: constant.clone(), g: constant, delta_label: 0.0, offset_cells: true },
        H2Spec { family: "null_near_degenerate", p: near_constant.clone(), g: near_constant, delta_label: 0.0, offset_cells: true },
        H2Spec { family: "null_unequal_upper_variance_equal_cvar", p: unequal_p, g: unequal_g, delta_label: 0.0, offset_cells: false },
        H2Spec { family: "negative_shift", p: smooth.clone(), g: smooth.shifted(-0.032), delta_label: -0.032, offset_cells: true },
    ]
}

pub fn h1_specs() -> Vec<H1Spec> {
    let a = Distribution::new(&[(0.10, 0.10, 0.25), (0.50, 0.50, 0.50), (0.90, 0.90, 0.25)]);
    let b = Distribution::new(&[(0.40, 0.40, 0.75), (0.80, 0.80, 0.25)]);
    let constant = Distribution::new(&[(0.50, 0.50, 1.0)]);
    let near = Distribution::new(&[(0.499, 0.501, 1.0)]);
    let mut out = Vec::new();
    for delta in [0.0, 0.025, -0.025, 0.030, -0.030, 0.050, 0.060] {
        out.push(H1Spec { family: "h1_skew_nonexchangeable_margins", pooled: a.shifted(delta), ord: b.clone(), delta_label: delta, offset_cells: true });
    }
    out.push(H1Spec { family: "h1_constant_degenerate", pooled: constant.clone(), ord: constant, delta_label: 0.0, offset_cells: true });
    out.push(H1Spec { family: "h1_near_degenerate", pooled: near.clone(), ord: near, delta_label: 0.0, offset_cells: true });
    out
}

fn mixture_cvar(d: &Distribution, offset_cells: bool) -> f64 {
    let mut components = Vec::with_capacity(d.components.len() * if offset_cells { CELLS } else { 1 });
    if offset_cells {
        for cell in 0..CELLS {
            let off = cell_offset(cell);
            for c in &d.components {
                components.push(Component { low: c.low + off, high: c.high + off, weight: c.weight / CELLS as f64 });
            }
        }
    } else {
        components.extend(d.components.iter().copied());
    }
    mixture_components_cvar(&components, 0.20)
}

pub fn mixture_components_cvar(components: &[Component], alpha: f64) -> f64 {
    let mut cuts = Vec::with_capacity(components.len() * 2);
    for c in components {
        cuts.push(c.low);
        cuts.push(c.high);
    }
    cuts.sort_unstable_by(f64::total_cmp);
    cuts.dedup_by(|a, b| *a == *b);
    let mut cum = 0.0;
    let mut integral = 0.0;
    for i in 0..cuts.len() {
        let x = cuts[i];
        let atoms: f64 = components.iter().filter(|c| c.low == c.high && c.low == x).map(|c| c.weight).sum();
        if atoms > 0.0 {
            let take = (alpha - cum).max(0.0).min(atoms);
            integral += take * x;
            cum += atoms;
            if cum >= alpha { return integral / alpha; }
        }
        if i + 1 < cuts.len() {
            let y = cuts[i + 1];
            if y <= x { continue; }
            let density: f64 = components.iter().filter(|c| c.low < c.high && c.low <= x && c.high >= y)
                .map(|c| c.weight / (c.high - c.low)).sum();
            let mass = density * (y - x);
            let take = (alpha - cum).max(0.0).min(mass);
            if density > 0.0 && take > 0.0 {
                let q = x + take / density;
                integral += 0.5 * density * (q * q - x * x);
                cum += take;
                if cum >= alpha { return integral / alpha; }
            }
        }
    }
    integral / alpha
}

fn cell_offset(cell: usize) -> f64 {
    let g = (cell / 3) as f64 - 2.5;
    let n = (cell % 3) as f64 - 1.0;
    0.004 * g + 0.004 * n
}

pub fn balanced_cell_counts(total: usize) -> [usize; CELLS] {
    assert!(total % 6 == 0);
    let g_total = total / 6;
    let base = g_total / 3;
    let remainder = g_total % 3;
    let mut ns = [base; CELLS];
    for g in 0..6 {
        for r in 0..remainder {
            let n = (g + r) % 3;
            ns[g * 3 + n] += 1;
        }
    }
    ns
}

#[derive(Clone, Debug)]
pub struct SplitMix64 { state: u64 }

impl SplitMix64 {
    pub fn new(seed: u64) -> Self { Self { state: seed } }
    pub fn next_u64(&mut self) -> u64 {
        self.state = self.state.wrapping_add(0x9E3779B97F4A7C15);
        let mut z = self.state;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D049BB133111EB);
        z ^ (z >> 31)
    }
    pub fn unit(&mut self) -> f64 {
        let mantissa = self.next_u64() >> 11;
        (mantissa as f64 + 0.5) * (1.0 / ((1u64 << 53) as f64))
    }
}

pub fn fixture_seed(endpoint: u64, family_ix: u64, delta_ix: u64, pairing_ix: u64,
                    n_ix: u64, rep: u64) -> u64 {
    let mut x = 0xA890_2F31_5C77_D1E3u64;
    for v in [endpoint, family_ix, delta_ix, pairing_ix, n_ix, rep] {
        x ^= v.wrapping_add(0x9E37_79B9_7F4A_7C15).rotate_left(17);
        x = x.wrapping_mul(0xBF58_476D_1CE4_E5B9);
        x ^= x >> 29;
    }
    x
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cell_allocation_preserves_all_declared_margins() {
        for n in [120, 300, 600, 900, 1200] {
            let ns = balanced_cell_counts(n);
            assert_eq!(ns.iter().sum::<usize>(), n);
            for g in 0..6 { assert_eq!(ns[g*3..g*3+3].iter().sum::<usize>(), n/6); }
            for tier in 0..3 { assert_eq!((0..6).map(|g| ns[g*3+tier]).sum::<usize>(), n/3); }
        }
    }

    #[test]
    fn exact_cvar_handles_fractional_atom_and_overlapping_uniforms() {
        let atoms = [Component {low:0.1,high:0.1,weight:0.1}, Component {low:0.3,high:0.3,weight:0.9}];
        assert!((mixture_components_cvar(&atoms,0.2)-0.2).abs()<1e-12);
        let uniform = [Component {low:0.0,high:1.0,weight:0.5}, Component {low:0.5,high:1.5,weight:0.5}];
        assert!((mixture_components_cvar(&uniform,0.2)-0.20).abs()<1e-10);
    }

    #[test]
    fn h2_primary_gains_are_exact_under_stratified_mixture() {
        for spec in h2_alternatives() { assert!((spec.true_delta()-spec.delta_label).abs()<1e-10); }
        for spec in h2_nulls().into_iter().take(6) { assert!(spec.true_delta().abs()<1e-10, "{}: {}", spec.family,spec.true_delta()); }
    }

    #[test]
    fn random_source_is_reproducible_and_open_interval() {
        let mut a=SplitMix64::new(42); let mut b=SplitMix64::new(42);
        for _ in 0..100 { let x=a.unit(); assert!(x>0.0 && x<1.0); assert_eq!(x,b.unit()); }
    }
}
