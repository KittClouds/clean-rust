use std::cmp::Ordering;

pub const CELLS: usize = 18;
pub const TAIL_MASS: f64 = 0.20;
pub const ETA: f64 = 0.30;
const CERT_GRID_DENOM: usize = 256;

#[derive(Clone, Copy, Debug)]
pub struct Pair {
    pub g: f64,
    pub p: f64,
    pub cell: u8,
}

#[derive(Clone, Copy, Debug, Default)]
struct Moments {
    a: f64,
    b: f64,
    aa: f64,
    ab: f64,
    bb: f64,
}

#[derive(Clone, Copy, Debug, Default)]
struct Poly {
    m0: f64,
    m1: f64,
    v0: f64,
    v1: f64,
    v2: f64,
}

#[derive(Clone, Copy, Debug)]
struct Event {
    x: f64,
    a: f64,
    cell: usize,
}

#[derive(Clone, Copy, Debug)]
struct Segment {
    mean_min: f64,
    variance_upper: f64,
    support_width: f64,
    support_width_sq: f64,
    guard: f64,
}

#[derive(Clone, Copy, Debug)]
struct RadiusSpec {
    log6_sqrt: f64,
    alpha_width_sq: f64,
    beta_width_sqrt: f64,
    gamma_width_sq: f64,
}

impl RadiusSpec {
    fn new(alpha: f64, c1: f64, c2: f64, cmax: f64) -> Self {
        Self {
            log6_sqrt: (6.0 / alpha).ln().sqrt(),
            alpha_width_sq: (4.0 / 17.0) * c1,
            beta_width_sqrt: ((3.0 / alpha).ln() * cmax).sqrt(),
            gamma_width_sq: (6.0 * CELLS as f64 / alpha).ln() * c2
                + (3.0 / alpha).ln() * cmax,
        }
    }

    #[inline]
    fn radius(self, width: f64, width_sq: f64, variance: f64) -> f64 {
        let beta_sqrt = self.beta_width_sqrt * width;
        let gamma = 2.0 * variance + self.gamma_width_sq * width_sq;
        self.log6_sqrt * (self.alpha_width_sq * width_sq
            + (beta_sqrt + gamma.max(0.0).sqrt()).powi(2)).sqrt()
    }
}

#[derive(Clone, Copy, Debug)]
pub enum FixedArm {
    G,
    P,
}

/// Reusable exact-piecewise-affine empirical curve for one direction of the
/// Rockafellar-Uryasev contrast. The 1/256 cut points only tighten interval
/// enclosures; they are not treated as a finite test grid.
pub struct H2Curve {
    segments: Vec<Segment>,
    c1: f64,
    c2: f64,
    cmax: f64,
}

#[inline]
pub fn psi(x: f64, t: f64) -> f64 {
    t - (t - x).max(0.0) / TAIL_MASS
}

impl H2Curve {
    pub fn new(rows: &[Pair], ns: [usize; CELLS], eta: f64, fixed_arm: FixedArm) -> Self {
        let mut events = Vec::with_capacity(rows.len());
        let mut cuts = Vec::with_capacity(rows.len() + CERT_GRID_DENOM + 1);
        for row in rows {
            let (fixed, varying) = match fixed_arm {
                FixedArm::G => (row.g, row.p),
                FixedArm::P => (row.p, row.g),
            };
            events.push(Event {
                x: varying,
                a: psi(fixed, eta),
                cell: row.cell as usize,
            });
            cuts.push(varying);
        }
        events.sort_unstable_by(|l, r| l.x.partial_cmp(&r.x).unwrap_or(Ordering::Equal));
        cuts.extend((0..=CERT_GRID_DENOM).map(|i| i as f64 / CERT_GRID_DENOM as f64));
        cuts.sort_unstable_by(|l, r| l.partial_cmp(r).unwrap_or(Ordering::Equal));
        cuts.dedup_by(|l, r| *l == *r);

        let mut c1 = 0.0;
        let mut c2 = 0.0;
        let mut cmax: f64 = 0.0;
        let w2 = 1.0 / (CELLS * CELLS) as f64;
        for &n in &ns {
            assert!(n > 1, "SEBB requires at least two observations per cell");
            c1 += w2 / n as f64;
            c2 += w2 / (n * n) as f64;
            cmax = cmax.max(w2 / (n * n) as f64);
        }
        let mut segments = Vec::with_capacity(cuts.len());
        let mut cells = [Moments::default(); CELLS];
        for e in &events {
            let m = &mut cells[e.cell];
            m.a += e.a;
            m.b -= 1.0;
            m.aa += e.a * e.a;
            m.ab -= e.a;
            m.bb += 1.0;
        }
        let mut aggregate = Poly::default();
        for i in 0..CELLS { add_poly(&mut aggregate, cell_poly(cells[i], ns[i]), i, ns[i], 1.0); }
        let mut event_ix = 0usize;
        for win in cuts.windows(2) {
            let a = win[0];
            let b = win[1];
            if b <= a { continue; }
            while event_ix < events.len() && events[event_ix].x <= a {
                let e = events[event_ix];
                let before = cell_poly(cells[e.cell], ns[e.cell]);
                let m = &mut cells[e.cell];
                m.a -= 5.0 * e.x;
                m.b += 5.0;
                m.aa += 25.0 * e.x * e.x - 10.0 * e.a * e.x;
                m.ab += 5.0 * e.a - 20.0 * e.x;
                m.bb += 15.0;
                let after = cell_poly(*m, ns[e.cell]);
                add_poly_delta(&mut aggregate, before, after, e.cell, ns[e.cell]);
                event_ix += 1;
            }
            let mean_a = aggregate.m0 + aggregate.m1 * a;
            let mean_b = aggregate.m0 + aggregate.m1 * b;
            let variance_upper = next_up(eval_var(aggregate, a).max(eval_var(aggregate, b)).max(0.0));
            let support_width = next_up(5.0 * (eta + b));
            let guard = 64.0 * f64::EPSILON * (1.0 + mean_a.abs().max(mean_b.abs()));
            segments.push(Segment { mean_min: mean_a.min(mean_b), variance_upper, support_width,
                                    support_width_sq: support_width * support_width, guard });
        }
        Self { segments, c1, c2, cmax }
    }

    /// Conservative lower enclosure of inf_{t in [0,1]} (mean(t)-radius(t)).
    /// The enclosure covers every point between observed knots, not just the
    /// stored cut points: mean is affine, variance is convex quadratic, and
    /// the support width is monotone on each piece.
    pub fn lower_bound(&self, alpha: f64) -> f64 {
        assert!(alpha > 0.0 && alpha <= 1.0);
        let radius_spec = RadiusSpec::new(alpha, self.c1, self.c2, self.cmax);
        let mut best = f64::INFINITY;
        for s in &self.segments {
            let radius = next_up(radius_spec.radius(s.support_width, s.support_width_sq, s.variance_upper));
            let guard = s.guard + 64.0 * f64::EPSILON * (1.0 + s.mean_min.abs() + radius);
            best = best.min(s.mean_min - radius - guard);
        }
        best
    }

    pub fn p_value(&self, null_boundary: f64) -> f64 {
        if self.lower_bound(1.0) <= null_boundary {
            return 1.0;
        }
        let mut lo = f64::MIN_POSITIVE;
        let mut hi = 1.0;
        for _ in 0..42 {
            let mid = (lo + hi) * 0.5;
            if self.lower_bound(mid) > null_boundary {
                hi = mid;
            } else {
                lo = mid;
            }
        }
        hi
    }

}

fn cell_poly(m: Moments, n: usize) -> Poly {
    let n = n as f64;
    let ma = m.a / n;
    let mb = m.b / n;
    Poly {
        m0: ma,
        m1: mb,
        v0: (m.aa / n - ma * ma).max(0.0),
        v1: 2.0 * m.ab / n - 2.0 * ma * mb,
        v2: (m.bb / n - mb * mb).max(0.0),
    }
}

fn add_poly(dst: &mut Poly, src: Poly, cell: usize, n: usize, sign: f64) {
    let w = 1.0 / CELLS as f64;
    let variance_weight = w * w / n as f64;
    dst.m0 += sign * w * src.m0;
    dst.m1 += sign * w * src.m1;
    dst.v0 += sign * variance_weight * src.v0;
    dst.v1 += sign * variance_weight * src.v1;
    dst.v2 += sign * variance_weight * src.v2;
    let _ = cell;
}

fn add_poly_delta(dst: &mut Poly, old: Poly, new: Poly, cell: usize, n: usize) {
    add_poly(dst, old, cell, n, -1.0);
    add_poly(dst, new, cell, n, 1.0);
}

#[inline]
fn eval_var(p: Poly, t: f64) -> f64 {
    (p.v0 + t * (p.v1 + t * p.v2)).max(0.0)
}

/// Stratified empirical Bernstein radius from the with-replacement SEBB
/// specialization, with equal 1/18 cell weights and a common support width.
pub fn sebb_radius(alpha: f64, width: f64, weighted_biased_variance: f64,
                   c1: f64, c2: f64, cmax: f64) -> f64 {
    RadiusSpec::new(alpha, c1, c2, cmax).radius(width, width * width, weighted_biased_variance)
}

pub fn stratified_lower(values: &[f64], cells: &[u8], ns: [usize; CELLS],
                        width: f64, alpha: f64) -> f64 {
    assert_eq!(values.len(), cells.len());
    let mut sums = [0.0; CELLS];
    let mut squares = [0.0; CELLS];
    for (&x, &cell) in values.iter().zip(cells) {
        let i = cell as usize;
        sums[i] += x;
        squares[i] += x * x;
    }
    let mut mean = 0.0;
    let mut variance = 0.0;
    let mut c1 = 0.0;
    let mut c2 = 0.0;
    let mut cmax: f64 = 0.0;
    let w = 1.0 / CELLS as f64;
    for i in 0..CELLS {
        let n = ns[i] as f64;
        let mu = sums[i] / n;
        let v = (squares[i] / n - mu * mu).max(0.0);
        mean += w * mu;
        variance += w * w / n * v;
        c1 += w * w / n;
        c2 += w * w / (n * n);
        cmax = cmax.max(w * w / (n * n));
    }
    let radius = sebb_radius(alpha, width, variance, c1, c2, cmax);
    mean - next_up(radius) - 64.0 * f64::EPSILON * (1.0 + mean.abs() + radius)
}

pub fn next_up(x: f64) -> f64 {
    if x.is_nan() || x == f64::INFINITY { return x; }
    if x == 0.0 { return f64::from_bits(1); }
    let bits = x.to_bits();
    f64::from_bits(if x > 0.0 { bits + 1 } else { bits - 1 })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ns() -> [usize; CELLS] { [6; CELLS] }

    #[test]
    fn psi_matches_fractional_tail_variational_form() {
        assert_eq!(psi(0.0, 0.0), 0.0);
        assert!((psi(0.2, 0.3) + 0.2).abs() < 1e-14);
        assert!((psi(0.5, 0.3) - 0.3).abs() < 1e-14);
    }

    #[test]
    fn cell_allocation_weight_coefficients_are_stable() {
        let c = H2Curve::new(&vec![Pair { g: 0.5, p: 0.5, cell: 0 }; 108], ns(), ETA, FixedArm::G);
        assert!(c.lower_bound(0.05).is_finite());
        assert!(c.lower_bound(0.01) <= c.lower_bound(0.05));
    }

    #[test]
    fn continuous_certificate_is_no_greater_than_dense_curve_minimum() {
        let mut rows = Vec::with_capacity(108);
        for i in 0..108 {
            rows.push(Pair { g: ((i * 17) % 101) as f64 / 101.0,
                             p: ((i * 37 + 3) % 103) as f64 / 103.0,
                             cell: (i % CELLS) as u8 });
        }
        let curve = H2Curve::new(&rows, ns(), ETA, FixedArm::G);
        let certified = curve.lower_bound(0.05);
        let dense = (0..=20_000).map(|i| {
            let t = i as f64 / 20_000.0;
            let values: Vec<f64> = rows.iter().map(|r| psi(r.g, ETA) - psi(r.p, t)).collect();
            let mut sums = [0.0; CELLS];
            let mut sq = [0.0; CELLS];
            for (i, x) in values.iter().enumerate() {
                let c = i % CELLS;
                sums[c] += x;
                sq[c] += x*x;
            }
            let w=1.0/CELLS as f64;
            let mut m=0.0; let mut v=0.0; let mut c1=0.0; let mut c2=0.0; let mut cm: f64=0.0;
            for c in 0..CELLS { let n=6.0; let mu=sums[c]/n; let vv=(sq[c]/n-mu*mu).max(0.0); m+=w*mu; v+=w*w/n*vv; c1+=w*w/n; c2+=w*w/(n*n); cm=cm.max(w*w/(n*n)); }
            m-sebb_radius(0.05,5.0*(ETA+t),v,c1,c2,cm)
        }).fold(f64::INFINITY, f64::min);
        assert!(certified <= dense + 1e-10, "{certified} > {dense}");
    }

    #[test]
    fn less_stringent_alpha_has_smaller_radius() {
        assert!(sebb_radius(0.01, 2.0, 0.001, 0.01, 0.001, 0.0001)
            > sebb_radius(0.05, 2.0, 0.001, 0.01, 0.001, 0.0001));
    }

    #[test]
    fn inverted_iut_p_value_is_a_valid_probability() {
        let ns=[6; CELLS];
        let rows=vec![Pair{g:0.7,p:0.2,cell:0};108];
        let curve=H2Curve::new(&rows,ns,ETA,FixedArm::G);
        let p=curve.p_value(0.0);
        assert!((0.0..=1.0).contains(&p));
        assert!(p == 1.0 || curve.lower_bound(p) >= -1e-8);
    }
}
