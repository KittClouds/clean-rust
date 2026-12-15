//! Spectral channels, station notches, path compilation, affine transport, and observability gramians.

#[derive(Debug, Clone)]
pub struct SpectralChannel {
    pub dy: usize,
    pub dx: usize,
    pub rank: usize,
    pub mu_x: Vec<f64>,   // dx
    pub mu_y: Vec<f64>,   // dy
    pub u_out: Vec<f64>,  // dy x rank (row-major: row * rank + k)
    pub sigma: Vec<f64>,  // rank
    pub vt_in: Vec<f64>,  // rank x dx (row-major: k * dx + col)
}

impl SpectralChannel {
    pub fn apply_centered(&self, x: &[f64]) -> Vec<f64> {
        assert_eq!(x.len(), self.dx);
        let mut xc = vec![0.0; self.dx];
        for j in 0..self.dx {
            xc[j] = x[j] - self.mu_x[j];
        }
        let mut coeffs = vec![0.0; self.rank];
        for (k, ck) in coeffs.iter_mut().enumerate().take(self.rank) {
            let row = &self.vt_in[k * self.dx..(k + 1) * self.dx];
            let mut dot = 0.0;
            for j in 0..self.dx {
                dot += row[j] * xc[j];
            }
            *ck = dot * self.sigma[k];
        }
        let mut out = self.mu_y.clone();
        for (i, oi) in out.iter_mut().enumerate().take(self.dy) {
            let row = &self.u_out[i * self.rank..(i + 1) * self.rank];
            let mut acc = 0.0;
            for k in 0..self.rank {
                acc += row[k] * coeffs[k];
            }
            *oi += acc;
        }
        out
    }

    /// Evaluate normalized station-notch coupling ||A_2 yc|| * ||B_1 yc|| / ||yc||^2
    pub fn station_notch_coupling(hop1_out_u: &[f64], hop1_rank: usize, hop2_in_vt: &[f64], hop2_rank: usize, yc: &[f64]) -> (f64, f64, f64) {
        let d = yc.len();
        let ynorm_sq: f64 = yc.iter().map(|v| v * v).sum();
        if ynorm_sq <= 1e-24 {
            return (0.0, 0.0, 0.0);
        }
        let ynorm = ynorm_sq.sqrt();
        // B1 = hop1_out_u^T (rank x d)
        let mut b_sq = 0.0;
        for k in 0..hop1_rank {
            let mut acc = 0.0;
            for i in 0..d {
                acc += hop1_out_u[i * hop1_rank + k] * yc[i];
            }
            b_sq += acc * acc;
        }
        // A2 = hop2_in_vt (rank x d)
        let mut a_sq = 0.0;
        for k in 0..hop2_rank {
            let mut acc = 0.0;
            for j in 0..d {
                acc += hop2_in_vt[k * d + j] * yc[j];
            }
            a_sq += acc * acc;
        }
        let b_frac = b_sq.sqrt() / ynorm;
        let a_frac = a_sq.sqrt() / ynorm;
        (a_frac * b_frac, b_frac, a_frac)
    }
}

#[derive(Debug, Clone)]
pub struct DenseMap {
    pub rows: usize,
    pub cols: usize,
    pub data: Vec<f64>, // row-major rows x cols
}

impl DenseMap {
    pub fn identity(n: usize) -> Self {
        let mut data = vec![0.0; n * n];
        for i in 0..n {
            data[i * n + i] = 1.0;
        }
        Self { rows: n, cols: n, data }
    }

    pub fn zeros(rows: usize, cols: usize) -> Self {
        Self { rows, cols, data: vec![0.0; rows * cols] }
    }

    pub fn matvec(&self, x: &[f64]) -> Vec<f64> {
        assert_eq!(x.len(), self.cols);
        let mut out = vec![0.0; self.rows];
        for (i, oi) in out.iter_mut().enumerate().take(self.rows) {
            let row = &self.data[i * self.cols..(i + 1) * self.cols];
            let mut acc = 0.0;
            for j in 0..self.cols {
                acc += row[j] * x[j];
            }
            *oi = acc;
        }
        out
    }

    pub fn matmul(&self, rhs: &DenseMap) -> DenseMap {
        assert_eq!(self.cols, rhs.rows);
        let mut out = vec![0.0; self.rows * rhs.cols];
        for i in 0..self.rows {
            for k in 0..self.cols {
                let a = self.data[i * self.cols + k];
                if a == 0.0 {
                    continue;
                }
                let rrow = &rhs.data[k * rhs.cols..(k + 1) * rhs.cols];
                let orow = &mut out[i * rhs.cols..(i + 1) * rhs.cols];
                for j in 0..rhs.cols {
                    orow[j] += a * rrow[j];
                }
            }
        }
        DenseMap { rows: self.rows, cols: rhs.cols, data: out }
    }

    pub fn transpose_mul(&self, rhs: &DenseMap) -> DenseMap {
        // computes self^T * rhs
        assert_eq!(self.rows, rhs.rows);
        let mut out = vec![0.0; self.cols * rhs.cols];
        for k in 0..self.rows {
            let arow = &self.data[k * self.cols..(k + 1) * self.cols];
            let brow = &rhs.data[k * rhs.cols..(k + 1) * rhs.cols];
            for i in 0..self.cols {
                let av = arow[i];
                if av == 0.0 {
                    continue;
                }
                let orow = &mut out[i * rhs.cols..(i + 1) * rhs.cols];
                for j in 0..rhs.cols {
                    orow[j] += av * brow[j];
                }
            }
        }
        DenseMap { rows: self.cols, cols: rhs.cols, data: out }
    }
}

#[derive(Debug, Clone)]
pub struct AffineTransport {
    pub linear: DenseMap,
    pub bias: Vec<f64>,
}

impl AffineTransport {
    pub fn identity(d: usize) -> Self {
        Self { linear: DenseMap::identity(d), bias: vec![0.0; d] }
    }

    pub fn compose(&self, next: &AffineTransport) -> AffineTransport {
        // x -> M1 x + b1 -> M2 (M1 x + b1) + b2 = (M2 M1) x + (M2 b1 + b2)
        let linear = next.linear.matmul(&self.linear);
        let mut bias = next.linear.matvec(&self.bias);
        for (b, &nb) in bias.iter_mut().zip(next.bias.iter()) {
            *b += nb;
        }
        AffineTransport { linear, bias }
    }

    pub fn apply(&self, x: &[f64]) -> Vec<f64> {
        let mut out = self.linear.matvec(x);
        for (o, &b) in out.iter_mut().zip(self.bias.iter()) {
            *o += b;
        }
        out
    }
}

/// Observability Gramian G_obs = sum_i H_i^T H_i (d x d symmetric PSD).
#[derive(Debug, Clone)]
pub struct ObservabilityGramian {
    pub dim: usize,
    pub data: Vec<f64>,
}

impl ObservabilityGramian {
    pub fn from_operators(dim: usize, ops: &[&DenseMap]) -> Self {
        let mut g = vec![0.0; dim * dim];
        for h in ops {
            assert_eq!(h.cols, dim);
            let hth = h.transpose_mul(h);
            for (dst, src) in g.iter_mut().zip(hth.data.iter()) {
                *dst += *src;
            }
        }
        Self { dim, data: g }
    }
}
