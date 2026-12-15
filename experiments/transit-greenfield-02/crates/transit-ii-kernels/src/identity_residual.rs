//! Stream A/B/C operators: centered identity-residual transport, bi-subspace transport,
//! shared- & union-subspace path compilers, relational exit weighting, and factored single-vector fusion.

use transit_kernels::spectral::DenseMap;

#[derive(Debug, Clone)]
pub struct CenteredResidualTransport {
    pub dim: usize,
    pub rank: usize,
    pub basis_v: Vec<f64>,   // rank x dim orthonormal rows
    pub k_mat: Vec<f64>,     // rank x rank (||K||_op <= 1 for contractive mode)
    pub mu_in: Vec<f64>,     // dim
    pub shift_b: Vec<f64>,   // dim (mu_out - mu_in)
}

impl CenteredResidualTransport {
    /// Verifies V^T V == I_rank within tolerance (orthonormal rows).
    pub fn max_basis_ortho_error(&self) -> f64 {
        let mut err = 0.0_f64;
        for i in 0..self.rank {
            for j in 0..=i {
                let ri = &self.basis_v[i * self.dim..(i + 1) * self.dim];
                let rj = &self.basis_v[j * self.dim..(j + 1) * self.dim];
                let dot: f64 = ri.iter().zip(rj.iter()).map(|(&a, &b)| a * b).sum();
                let tgt = if i == j { 1.0 } else { 0.0 };
                err = err.max((dot - tgt).abs());
            }
        }
        err
    }

    /// Estimate spectral norm ||K||_op via 40 power iterations on K^T K.
    pub fn k_operator_norm(&self) -> f64 {
        let r = self.rank;
        if r == 0 {
            return 0.0;
        }
        let mut v = vec![0.0_f64; r];
        v[0] = 1.0;
        let mut kv = vec![0.0_f64; r];
        let mut next = vec![0.0_f64; r];
        for _ in 0..40 {
            for (i, kvi) in kv.iter_mut().enumerate().take(r) {
                let row = &self.k_mat[i * r..(i + 1) * r];
                *kvi = row.iter().zip(v.iter()).map(|(&kij, &vj)| kij * vj).sum();
            }
            for (j, nj) in next.iter_mut().enumerate().take(r) {
                let mut s = 0.0;
                for (i, &kvi) in kv.iter().enumerate().take(r) {
                    s += self.k_mat[i * r + j] * kvi;
                }
                *nj = s;
            }
            let nrm = next.iter().map(|x| x * x).sum::<f64>().sqrt();
            if nrm <= 1e-18 {
                return 0.0;
            }
            for (dst, &src) in v.iter_mut().zip(next.iter()) {
                *dst = src / nrm;
            }
        }
        let mut s_sq = 0.0;
        for i in 0..r {
            let row = &self.k_mat[i * r..(i + 1) * r];
            let s: f64 = row.iter().zip(v.iter()).map(|(&kij, &vj)| kij * vj).sum();
            s_sq += s * s;
        }
        s_sq.sqrt()
    }

    pub fn apply(&self, x: &[f64]) -> Vec<f64> {
        let d = self.dim;
        let r = self.rank;
        assert_eq!(x.len(), d);
        let mut c = vec![0.0_f64; r];
        for (i, ci) in c.iter_mut().enumerate() {
            let vi = &self.basis_v[i * d..(i + 1) * d];
            *ci = vi.iter().zip(x.iter().zip(self.mu_in.iter())).map(|(&v, (&xi, &mi))| v * (xi - mi)).sum();
        }
        let mut delta_c = vec![0.0_f64; r];
        for (i, dci) in delta_c.iter_mut().enumerate() {
            let row = &self.k_mat[i * r..(i + 1) * r];
            let kc: f64 = row.iter().zip(c.iter()).map(|(&kij, &cj)| kij * cj).sum();
            *dci = kc - c[i];
        }
        let mut out: Vec<f64> = x.iter().zip(self.shift_b.iter()).map(|(&xi, &bi)| xi + bi).collect();
        for (i, &di) in delta_c.iter().enumerate() {
            let vi = &self.basis_v[i * d..(i + 1) * d];
            for (o, &vij) in out.iter_mut().zip(vi.iter()) {
                *o += di * vij;
            }
        }
        out
    }

    /// Expansion into exact dense operator M = I + V (K - I) V^T and bias a = b - V (K - I) V^T mu_in.
    pub fn to_dense_affine(&self) -> (DenseMap, Vec<f64>) {
        let d = self.dim;
        let r = self.rank;
        let mut m = DenseMap::identity(d);
        let mut km_i = self.k_mat.clone();
        for i in 0..r {
            km_i[i * r + i] -= 1.0;
        }
        let mut v_diff = vec![0.0_f64; r * d];
        for a in 0..r {
            for b in 0..r {
                let w = km_i[a * r + b];
                if w == 0.0 {
                    continue;
                }
                let row_b = &self.basis_v[b * d..(b + 1) * d];
                let dst = &mut v_diff[a * d..(a + 1) * d];
                for j in 0..d {
                    dst[j] += w * row_b[j];
                }
            }
        }
        for a in 0..r {
            let va = &self.basis_v[a * d..(a + 1) * d];
            let vd = &v_diff[a * d..(a + 1) * d];
            for (i, &vai) in va.iter().enumerate().take(d) {
                let row = &mut m.data[i * d..(i + 1) * d];
                for j in 0..d {
                    row[j] += vai * vd[j];
                }
            }
        }
        let mut a_bias = self.shift_b.clone();
        for (i, abi) in a_bias.iter_mut().enumerate().take(d) {
            let mrow = &m.data[i * d..(i + 1) * d];
            let m_mu: f64 = mrow.iter().enumerate().map(|(j, &mij)| (mij - if i == j { 1.0 } else { 0.0 }) * self.mu_in[j]).sum();
            *abi -= m_mu;
        }
        (m, a_bias)
    }
}

/// Separate Bi-subspace transport: x + b + U (K - I) V^T (x - mu_in) without assumed contraction.
#[derive(Debug, Clone)]
pub struct BiSubspaceTransport {
    pub dim: usize,
    pub rank: usize,
    pub basis_v_in: Vec<f64>,   // rank x dim
    pub basis_u_out: Vec<f64>,  // rank x dim
    pub k_mat: Vec<f64>,        // rank x rank
    pub mu_in: Vec<f64>,
    pub shift_b: Vec<f64>,
}

impl BiSubspaceTransport {
    pub fn apply(&self, x: &[f64]) -> Vec<f64> {
        let d = self.dim;
        let r = self.rank;
        assert_eq!(x.len(), d);
        let mut c = vec![0.0_f64; r];
        for (i, ci) in c.iter_mut().enumerate() {
            let vi = &self.basis_v_in[i * d..(i + 1) * d];
            *ci = vi.iter().zip(x.iter().zip(self.mu_in.iter())).map(|(&v, (&xi, &mi))| v * (xi - mi)).sum();
        }
        let mut delta_c = vec![0.0_f64; r];
        for (i, dci) in delta_c.iter_mut().enumerate() {
            let row = &self.k_mat[i * r..(i + 1) * r];
            let kc: f64 = row.iter().zip(c.iter()).map(|(&kij, &cj)| kij * cj).sum();
            *dci = kc - c[i];
        }
        let mut out: Vec<f64> = x.iter().zip(self.shift_b.iter()).map(|(&xi, &bi)| xi + bi).collect();
        for (i, &di) in delta_c.iter().enumerate() {
            let ui = &self.basis_u_out[i * d..(i + 1) * d];
            for (o, &uij) in out.iter_mut().zip(ui.iter()) {
                *o += di * uij;
            }
        }
        out
    }

    pub fn to_dense_affine(&self) -> (DenseMap, Vec<f64>) {
        let d = self.dim;
        let r = self.rank;
        let mut m = DenseMap::identity(d);
        let mut km_i = self.k_mat.clone();
        for i in 0..r {
            km_i[i * r + i] -= 1.0;
        }
        let mut v_diff = vec![0.0_f64; r * d];
        for a in 0..r {
            for b in 0..r {
                let w = km_i[a * r + b];
                if w == 0.0 {
                    continue;
                }
                let row_b = &self.basis_v_in[b * d..(b + 1) * d];
                let dst = &mut v_diff[a * d..(a + 1) * d];
                for j in 0..d {
                    dst[j] += w * row_b[j];
                }
            }
        }
        for a in 0..r {
            let ua = &self.basis_u_out[a * d..(a + 1) * d];
            let vd = &v_diff[a * d..(a + 1) * d];
            for (i, &uai) in ua.iter().enumerate().take(d) {
                let row = &mut m.data[i * d..(i + 1) * d];
                for j in 0..d {
                    row[j] += uai * vd[j];
                }
            }
        }
        let mut a_bias = self.shift_b.clone();
        for (i, abi) in a_bias.iter_mut().enumerate().take(d) {
            let mrow = &m.data[i * d..(i + 1) * d];
            let m_mu: f64 = mrow.iter().enumerate().map(|(j, &mij)| (mij - if i == j { 1.0 } else { 0.0 }) * self.mu_in[j]).sum();
            *abi -= m_mu;
        }
        (m, a_bias)
    }
}

/// Exact compact path compiler when hops share orthonormal basis V:
/// M_pi = I + V (K_pi - I) V^T, with affine bias t_i = M_i t_{i-1} + a_i.
#[derive(Debug, Clone)]
pub struct SharedSubspacePath {
    pub dim: usize,
    pub rank: usize,
    pub basis_v: Vec<f64>,
    pub k_path: Vec<f64>,  // rank x rank
    pub t_path: Vec<f64>,  // dim
}

impl SharedSubspacePath {
    pub fn compile(hops: &[CenteredResidualTransport]) -> Self {
        assert!(!hops.is_empty());
        let d = hops[0].dim;
        let r = hops[0].rank;
        let basis_v = hops[0].basis_v.clone();
        let mut k_path = vec![0.0_f64; r * r];
        for i in 0..r {
            k_path[i * r + i] = 1.0;
        }
        let mut t_path = vec![0.0_f64; d];

        for hop in hops {
            assert_eq!(hop.dim, d);
            assert_eq!(hop.rank, r);
            // K_path_next = hop.k_mat * K_path
            let mut next_k = vec![0.0_f64; r * r];
            for i in 0..r {
                for j in 0..r {
                    let mut s = 0.0;
                    for m in 0..r {
                        s += hop.k_mat[i * r + m] * k_path[m * r + j];
                    }
                    next_k[i * r + j] = s;
                }
            }
            k_path = next_k;

            // Exact recurrence: f_i(y) = (y + b_i) + V (K_i - I) V^T (y - mu_i)
            // Let y = M_prev x + t_prev -> f_i(y) = M_i M_prev x + [t_prev + b_i + V (K_i - I) V^T (t_prev - mu_i)]!
            let mut c_diff = vec![0.0_f64; r];
            for (a, cd) in c_diff.iter_mut().enumerate() {
                let va = &basis_v[a * d..(a + 1) * d];
                *cd = va.iter().zip(t_path.iter().zip(hop.mu_in.iter())).map(|(&v, (&ti, &mi))| v * (ti - mi)).sum();
            }
            let mut delta_c = vec![0.0_f64; r];
            for (a, dc) in delta_c.iter_mut().enumerate() {
                let row = &hop.k_mat[a * r..(a + 1) * r];
                let kc: f64 = row.iter().zip(c_diff.iter()).map(|(&kab, &cb)| kab * cb).sum();
                *dc = kc - c_diff[a];
            }
            for (tj, &bj) in t_path.iter_mut().zip(hop.shift_b.iter()) {
                *tj += bj;
            }
            for (a, &da) in delta_c.iter().enumerate() {
                let va = &basis_v[a * d..(a + 1) * d];
                for (tj, &vaj) in t_path.iter_mut().zip(va.iter()) {
                    *tj += da * vaj;
                }
            }
        }
        Self { dim: d, rank: r, basis_v, k_path, t_path }
    }

    pub fn apply(&self, x: &[f64]) -> Vec<f64> {
        let d = self.dim;
        let r = self.rank;
        let mut c = vec![0.0_f64; r];
        for (a, ca) in c.iter_mut().enumerate() {
            let va = &self.basis_v[a * d..(a + 1) * d];
            *ca = va.iter().zip(x.iter()).map(|(&v, &xi)| v * xi).sum();
        }
        let mut delta = vec![0.0_f64; r];
        for (a, da) in delta.iter_mut().enumerate() {
            let row = &self.k_path[a * r..(a + 1) * r];
            let kc: f64 = row.iter().zip(c.iter()).map(|(&kab, &cb)| kab * cb).sum();
            *da = kc - c[a];
        }
        let mut out: Vec<f64> = x.iter().zip(self.t_path.iter()).map(|(&xi, &ti)| xi + ti).collect();
        for (a, &da) in delta.iter().enumerate() {
            let va = &self.basis_v[a * d..(a + 1) * d];
            for (o, &vaj) in out.iter_mut().zip(va.iter()) {
                *o += da * vaj;
            }
        }
        out
    }
}

/// Union-subspace incremental basis builder + exact path compilation for heterogeneous bases V_1..V_L.
#[derive(Debug, Clone)]
pub struct UnionSubspaceCompiler {
    pub dim: usize,
    pub union_rank: usize,
    pub union_basis: Vec<f64>, // union_rank x dim
    pub k_union: Vec<f64>,     // union_rank x union_rank
    pub t_path: Vec<f64>,      // dim
}

impl UnionSubspaceCompiler {
    pub fn compile(hops: &[BiSubspaceTransport], tol: f64) -> Self {
        assert!(!hops.is_empty());
        let d = hops[0].dim;
        let mut basis: Vec<f64> = Vec::new();
        let mut u_rank = 0usize;

        // Gather orthonormal basis spanning union of all V_in and U_out rows!
        let mut push_vec = |cand: &[f64]| {
            let mut w = cand.to_vec();
            for prev in 0..u_rank {
                let p = &basis[prev * d..(prev + 1) * d];
                let dot: f64 = w.iter().zip(p.iter()).map(|(&a, &b)| a * b).sum();
                for (wj, &pj) in w.iter_mut().zip(p.iter()) {
                    *wj -= dot * pj;
                }
            }
            // Second MGS pass for orthogonality stability
            for prev in 0..u_rank {
                let p = &basis[prev * d..(prev + 1) * d];
                let dot: f64 = w.iter().zip(p.iter()).map(|(&a, &b)| a * b).sum();
                for (wj, &pj) in w.iter_mut().zip(p.iter()) {
                    *wj -= dot * pj;
                }
            }
            let nrm = w.iter().map(|v| v * v).sum::<f64>().sqrt();
            if nrm > tol {
                for wj in &mut w {
                    *wj /= nrm;
                }
                basis.extend_from_slice(&w);
                u_rank += 1;
            }
        };

        for hop in hops {
            for r in 0..hop.rank {
                push_vec(&hop.basis_v_in[r * d..(r + 1) * d]);
                push_vec(&hop.basis_u_out[r * d..(r + 1) * d]);
            }
        }

        let mut k_union = vec![0.0_f64; u_rank * u_rank];
        for i in 0..u_rank {
            k_union[i * u_rank + i] = 1.0;
        }
        let mut t_path = vec![0.0_f64; d];

        for hop in hops {
            // Express M_hop inside union coordinates: I_u + (B U) (K - I) (B V)^T
            let bu = matmul_rect(&basis, u_rank, d, &hop.basis_u_out, hop.rank); // u_rank x hop.rank
            let bv = matmul_rect(&basis, u_rank, d, &hop.basis_v_in, hop.rank);  // u_rank x hop.rank
            let mut delta_k = hop.k_mat.clone();
            for i in 0..hop.rank {
                delta_k[i * hop.rank + i] -= 1.0;
            }
            // mid = delta_k * bv^T (hop.rank x u_rank)
            let mut mid = vec![0.0_f64; hop.rank * u_rank];
            for a in 0..hop.rank {
                for j in 0..u_rank {
                    let mut s = 0.0;
                    for b in 0..hop.rank {
                        s += delta_k[a * hop.rank + b] * bv[j * hop.rank + b];
                    }
                    mid[a * u_rank + j] = s;
                }
            }
            // k_hop_u = I + bu * mid
            let mut k_hop = vec![0.0_f64; u_rank * u_rank];
            for i in 0..u_rank {
                k_hop[i * u_rank + i] = 1.0;
                for j in 0..u_rank {
                    let mut s = 0.0;
                    for a in 0..hop.rank {
                        s += bu[i * hop.rank + a] * mid[a * u_rank + j];
                    }
                    k_hop[i * u_rank + j] += s;
                }
            }
            // k_union = k_hop * k_union
            let mut next_ku = vec![0.0_f64; u_rank * u_rank];
            for i in 0..u_rank {
                for j in 0..u_rank {
                    let mut s = 0.0;
                    for m in 0..u_rank {
                        s += k_hop[i * u_rank + m] * k_union[m * u_rank + j];
                    }
                    next_ku[i * u_rank + j] = s;
                }
            }
            k_union = next_ku;

            // Update affine intercept t_path = hop.apply_linear(t_path) + b - ...
            // Reuse exact hop rule: t_new = hop.apply(t_path)
            t_path = hop.apply(&t_path);
        }

        Self { dim: d, union_rank: u_rank, union_basis: basis, k_union, t_path }
    }

    pub fn apply(&self, x: &[f64]) -> Vec<f64> {
        let d = self.dim;
        let r = self.union_rank;
        let mut c = vec![0.0_f64; r];
        for (a, ca) in c.iter_mut().enumerate() {
            let va = &self.union_basis[a * d..(a + 1) * d];
            *ca = va.iter().zip(x.iter()).map(|(&v, &xi)| v * xi).sum();
        }
        let mut delta = vec![0.0_f64; r];
        for (a, da) in delta.iter_mut().enumerate() {
            let row = &self.k_union[a * r..(a + 1) * r];
            let kc: f64 = row.iter().zip(c.iter()).map(|(&kab, &cb)| kab * cb).sum();
            *da = kc - c[a];
        }
        let mut out: Vec<f64> = x.iter().zip(self.t_path.iter()).map(|(&xi, &ti)| xi + ti).collect();
        for (a, &da) in delta.iter().enumerate() {
            let va = &self.union_basis[a * d..(a + 1) * d];
            for (o, &vaj) in out.iter_mut().zip(va.iter()) {
                *o += da * vaj;
            }
        }
        out
    }
}

fn matmul_rect(a_rows: &[f64], ar: usize, d: usize, b_rows: &[f64], br: usize) -> Vec<f64> {
    // Computes A * B^T (ar x br) where rows are length d
    let mut out = vec![0.0_f64; ar * br];
    for i in 0..ar {
        let ri = &a_rows[i * d..(i + 1) * d];
        for j in 0..br {
            let rj = &b_rows[j * d..(j + 1) * d];
            out[i * br + j] = ri.iter().zip(rj.iter()).map(|(&a, &b)| a * b).sum();
        }
    }
    out
}

/// Station exit relational two-band weighting: z = z_par + z_perp -> normalize(kappa * z_par + z_perp).
#[derive(Debug, Clone)]
pub struct RelationalExitBand {
    pub dim: usize,
    pub rank: usize,
    pub band_basis: Vec<f64>, // rank x dim orthonormal rows spanning role/shift subspace
}

impl RelationalExitBand {
    pub fn apply_exit(&self, z: &[f64], kappa: f64) -> Vec<f64> {
        let d = self.dim;
        assert_eq!(z.len(), d);
        let mut coeffs = vec![0.0_f64; self.rank];
        for (k, ck) in coeffs.iter_mut().enumerate() {
            let bk = &self.band_basis[k * d..(k + 1) * d];
            *ck = bk.iter().zip(z.iter()).map(|(&b, &zj)| b * zj).sum();
        }
        let scale = kappa - 1.0;
        let mut weighted = z.to_vec();
        for (k, &ck) in coeffs.iter().enumerate() {
            let s = scale * ck;
            let bk = &self.band_basis[k * d..(k + 1) * d];
            for (w, &bkj) in weighted.iter_mut().zip(bk.iter()) {
                *w += s * bkj;
            }
        }
        normalize_vec(&weighted)
    }
}

/// Exact single-vector fusion for M5 two-head factored comparator:
/// q_fused = normalize(normalize(x_anchor) + kappa * normalize(y_aff)).
#[derive(Debug, Clone, Copy)]
pub struct FactoredQueryCompiler;

impl FactoredQueryCompiler {
    pub fn fuse(x_anchor: &[f64], y_aff: &[f64], kappa: f64) -> Vec<f64> {
        assert_eq!(x_anchor.len(), y_aff.len());
        let xh = normalize_vec(x_anchor);
        let ah = normalize_vec(y_aff);
        let raw: Vec<f64> = xh.iter().zip(ah.iter()).map(|(&x, &a)| x + kappa * a).collect();
        let norm_sq: f64 = raw.iter().map(|v| v * v).sum();
        if norm_sq <= 1e-24 {
            return xh;
        }
        let inv = norm_sq.sqrt().recip();
        raw.into_iter().map(|v| v * inv).collect()
    }
}

pub fn normalize_vec(v: &[f64]) -> Vec<f64> {
    let n: f64 = v.iter().map(|x| x * x).sum::<f64>().sqrt();
    if n <= 1e-18 || !n.is_finite() {
        let mut out = vec![0.0; v.len()];
        if !out.is_empty() {
            out[0] = 1.0;
        }
        return out;
    }
    let inv = n.recip();
    v.iter().map(|&x| x * inv).collect()
}
