use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum CodebookKind {
    UniformSymmetric,
    GaussianLloydMax,
    EmpiricalLloydMax,
}

impl CodebookKind {
    pub fn label(self) -> &'static str {
        match self {
            Self::UniformSymmetric => "uniform",
            Self::GaussianLloydMax => "gaussian_lloyd_max",
            Self::EmpiricalLloydMax => "empirical_lloyd_max",
        }
    }
}

/// Scalar codebook normalized for unit-RMS coordinates (`E[T^2] = 1`).
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ScalarCodebook {
    pub bits: u8,
    pub kind: CodebookKind,
    pub levels: usize,
    pub centroids: Vec<f32>,
    pub centroids_f64: Vec<f64>,
    pub boundaries: Vec<f32>,
    pub theoretical_mse: f64,
}

impl ScalarCodebook {
    pub fn uniform(bits: u8) -> Self {
        assert!((2..=8).contains(&bits));
        let levels = 1usize << bits;
        // Centered symmetric grid [-1, +1] scaled so uniform/optimal steps span [-max_abs, +max_abs]
        // Normalized to [-1, +1] endpoints (or step=2/(levels-1)), group scale carries true range.
        let centroids_f64: Vec<f64> = (0..levels)
            .map(|i| -1.0 + 2.0 * (i as f64) / ((levels - 1) as f64))
            .collect();
        Self::from_centroids_f64(bits, CodebookKind::UniformSymmetric, centroids_f64, f64::NAN)
    }

    pub fn gaussian_lloyd_max(bits: u8) -> Self {
        assert!(matches!(bits, 2 | 3 | 4 | 8));
        if bits == 8 {
            // For 8-bit uniform/fine scalar grid over standard normal +-3.5 sigma
            let levels = 256usize;
            let centroids_f64: Vec<f64> = (0..levels)
                .map(|i| -3.5 + 7.0 * (i as f64) / 255.0)
                .collect();
            return Self::from_centroids_f64(bits, CodebookKind::UniformSymmetric, centroids_f64, 0.0002);
        }
        let levels = 1usize << bits;
        let mut centroids: Vec<f64> = (0..levels)
            .map(|i| -3.2 + 6.4 * (i as f64) / ((levels - 1) as f64))
            .collect();
        for _ in 0..512 {
            let bounds: Vec<f64> = centroids.windows(2).map(|w| 0.5 * (w[0] + w[1])).collect();
            let mut next = vec![0.0; levels];
            for idx in 0..levels {
                let lo = if idx == 0 { f64::NEG_INFINITY } else { bounds[idx - 1] };
                let hi = if idx + 1 == levels { f64::INFINITY } else { bounds[idx] };
                next[idx] = truncated_normal_mean(lo, hi);
            }
            // Enforce strict antisymmetry due to symmetry of N(0,1)
            for idx in 0..levels / 2 {
                let sym = 0.5 * (next[levels - 1 - idx] - next[idx]);
                next[idx] = -sym;
                next[levels - 1 - idx] = sym;
            }
            let diff = centroids
                .iter()
                .zip(&next)
                .map(|(a, b)| (a - b).abs())
                .fold(0.0f64, f64::max);
            centroids = next;
            if diff < 1e-14 {
                break;
            }
        }
        let mse = gaussian_expected_mse(&centroids);
        Self::from_centroids_f64(bits, CodebookKind::GaussianLloydMax, centroids, mse)
    }

    /// Fits an empirical Lloyd-Max codebook on unit-RMS-normalized sample coordinates.
    pub fn fit_empirical(bits: u8, unit_rms_samples: &[f32]) -> Self {
        let mut init = Self::gaussian_lloyd_max(bits).centroids_f64;
        let levels = init.len();
        if unit_rms_samples.len() < levels * 8 {
            return Self::gaussian_lloyd_max(bits);
        }
        let mut sorted: Vec<f64> = unit_rms_samples
            .iter()
            .copied()
            .filter(|v| v.is_finite())
            .map(|v| v as f64)
            .collect();
        sorted.sort_by(|a, b| a.total_cmp(b));
        for _ in 0..80 {
            let bounds: Vec<f64> = init.windows(2).map(|w| 0.5 * (w[0] + w[1])).collect();
            let mut sums = vec![0.0f64; levels];
            let mut cnts = vec![0usize; levels];
            let mut b_idx = 0usize;
            for &x in &sorted {
                while b_idx < bounds.len() && x > bounds[b_idx] {
                    b_idx += 1;
                }
                sums[b_idx] += x;
                cnts[b_idx] += 1;
            }
            let mut next = init.clone();
            for l in 0..levels {
                if cnts[l] > 0 {
                    next[l] = sums[l] / cnts[l] as f64;
                }
            }
            // Enforce zero-mean symmetry for balanced hardware sign/LUT invariants
            for l in 0..levels / 2 {
                let sym = 0.5 * (next[levels - 1 - l] - next[l]);
                next[l] = -sym;
                next[levels - 1 - l] = sym;
            }
            let delta = init
                .iter()
                .zip(&next)
                .map(|(a, b)| (a - b).abs())
                .fold(0.0f64, f64::max);
            init = next;
            if delta < 1e-10 {
                break;
            }
        }
        let bounds: Vec<f64> = init.windows(2).map(|w| 0.5 * (w[0] + w[1])).collect();
        let mut mse = 0.0f64;
        let mut b_idx = 0usize;
        for &x in &sorted {
            while b_idx < bounds.len() && x > bounds[b_idx] {
                b_idx += 1;
            }
            let d = x - init[b_idx];
            mse += d * d;
        }
        mse /= sorted.len().max(1) as f64;
        Self::from_centroids_f64(bits, CodebookKind::EmpiricalLloydMax, init, mse)
    }

    fn from_centroids_f64(
        bits: u8,
        kind: CodebookKind,
        centroids_f64: Vec<f64>,
        theoretical_mse: f64,
    ) -> Self {
        let boundaries: Vec<f32> = centroids_f64
            .windows(2)
            .map(|w| (0.5 * (w[0] + w[1])) as f32)
            .collect();
        let centroids: Vec<f32> = centroids_f64.iter().map(|&c| c as f32).collect();
        Self {
            bits,
            kind,
            levels: centroids.len(),
            centroids,
            centroids_f64,
            boundaries,
            theoretical_mse,
        }
    }

    #[inline]
    pub fn quantize_normalized(&self, t: f32) -> u8 {
        self.boundaries.partition_point(|&b| t > b) as u8
    }

    #[inline]
    pub fn quantize_scaled(&self, z: f32, scale: f32) -> u8 {
        if scale <= 1e-30 {
            return (self.levels / 2) as u8;
        }
        let t = z / scale;
        self.boundaries.partition_point(|&b| t > b) as u8
    }
}

fn normal_pdf(x: f64) -> f64 {
    if !x.is_finite() {
        return 0.0;
    }
    const INV_SQRT_TWO_PI: f64 = 0.398_942_280_401_432_7;
    INV_SQRT_TWO_PI * (-0.5 * x * x).exp()
}

fn normal_cdf(x: f64) -> f64 {
    if x == f64::NEG_INFINITY {
        return 0.0;
    }
    if x == f64::INFINITY {
        return 1.0;
    }
    0.5 * (1.0 + erf_approx(x * std::f64::consts::FRAC_1_SQRT_2))
}

fn erf_approx(x: f64) -> f64 {
    let sign = x.signum();
    let x = x.abs();
    let t = 1.0 / (1.0 + 0.327_591_1 * x);
    let y = 1.0
        - (((((1.061_405_429 * t - 1.453_152_027) * t + 1.421_413_741) * t - 0.284_496_736) * t
            + 0.254_829_592)
            * t)
            * (-x * x).exp();
    sign * y
}

fn truncated_normal_mean(lo: f64, hi: f64) -> f64 {
    let p = normal_cdf(hi) - normal_cdf(lo);
    if p <= 1e-16 {
        return if lo.is_finite() && hi.is_finite() {
            0.5 * (lo + hi)
        } else if lo.is_finite() {
            lo
        } else if hi.is_finite() {
            hi
        } else {
            0.0
        };
    }
    (normal_pdf(lo) - normal_pdf(hi)) / p
}

fn gaussian_expected_mse(centroids: &[f64]) -> f64 {
    let bounds: Vec<f64> = centroids.windows(2).map(|w| 0.5 * (w[0] + w[1])).collect();
    // E[(T - Q(T))^2] = E[T^2] - sum_i p_i * c_i^2 = 1.0 - sum_i p_i c_i^2
    let mut exp_q2 = 0.0f64;
    for (idx, &c) in centroids.iter().enumerate() {
        let lo = if idx == 0 { f64::NEG_INFINITY } else { bounds[idx - 1] };
        let hi = if idx + 1 == centroids.len() { f64::INFINITY } else { bounds[idx] };
        let p = (normal_cdf(hi) - normal_cdf(lo)).max(0.0);
        exp_q2 += p * c * c;
    }
    (1.0 - exp_q2).max(0.0)
}
