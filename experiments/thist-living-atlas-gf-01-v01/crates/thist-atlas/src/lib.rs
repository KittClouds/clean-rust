//! THIST GF-01 reference instrument.
//!
//! Score contract: s(q, x) = sum_j q_j * x_j accumulated in f64 over the stored f32 values.
//! Ranking contract: score descending, then ambient ordinal ascending.
//!
//! Residual Atlas (orthogonal family): every row x of chart i is stored as
//!   x = mu_i + U_i z + r          (U_i: stored f32 basis rows, any precision; r computed in f64)
//! and for p = U_i^T q the identity  q^T r = ((I - U_i U_i^T) q)^T r + p^T (U_i^T r)  holds for ANY
//! U_i. With eta_i >= ||U_i^T U_i - I||_2 (computed offline, rounded up):
//!   ||(I - U U^T) q||^2 = ||q||^2 - 2||p||^2 + p^T (U^T U) p <= ||q||^2 - (1 - eta)||p||^2,
//! so |s - s_hat| <= sqrt(max(0, ||q||^2 - (1 - eta)||p||^2)) * ||r|| + ||p|| * ||U^T r|| (+ ||p|| * ||z - z_q||
//! for quantized coordinates) + SLACK. No exact orthogonality is assumed.

use std::cmp::Ordering;

/// Absolute slack covering f64 accumulation error of the bound arithmetic (values are O(1), d <= 768).
pub const SLACK: f64 = 1e-9;

pub fn read_f32(path: &std::path::Path) -> Vec<f32> {
    let b = std::fs::read(path).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
    assert!(b.len() % 4 == 0, "{}: not f32", path.display());
    b.chunks_exact(4).map(|c| f32::from_le_bytes(c.try_into().unwrap())).collect()
}

pub fn read_f64(path: &std::path::Path) -> Vec<f64> {
    let b = std::fs::read(path).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
    assert!(b.len() % 8 == 0, "{}: not f64", path.display());
    b.chunks_exact(8).map(|c| f64::from_le_bytes(c.try_into().unwrap())).collect()
}

#[inline]
pub fn dot64(a: &[f32], b: &[f32]) -> f64 {
    let mut s = [0f64; 4];
    let n = a.len() / 4 * 4;
    let mut j = 0;
    while j < n {
        s[0] += a[j] as f64 * b[j] as f64;
        s[1] += a[j + 1] as f64 * b[j + 1] as f64;
        s[2] += a[j + 2] as f64 * b[j + 2] as f64;
        s[3] += a[j + 3] as f64 * b[j + 3] as f64;
        j += 4;
    }
    let mut t = (s[0] + s[1]) + (s[2] + s[3]);
    while j < a.len() {
        t += a[j] as f64 * b[j] as f64;
        j += 1;
    }
    t
}

#[inline]
pub fn dot32(a: &[f32], b: &[f32]) -> f32 {
    let mut s = [0f32; 8];
    let n = a.len() / 8 * 8;
    for (ca, cb) in a[..n].chunks_exact(8).zip(b[..n].chunks_exact(8)) {
        for l in 0..8 {
            s[l] += ca[l] * cb[l];
        }
    }
    let mut t = ((s[0] + s[1]) + (s[2] + s[3])) + ((s[4] + s[5]) + (s[6] + s[7]));
    for j in n..a.len() {
        t += a[j] * b[j];
    }
    t
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Hit {
    pub row: u32,
    pub score: f64,
}

/// Ranking order: score descending, then row ascending (deterministic tie contract).
#[inline]
pub fn better(a: &Hit, b: &Hit) -> bool {
    match a.score.total_cmp(&b.score) {
        Ordering::Greater => true,
        Ordering::Less => false,
        Ordering::Equal => a.row < b.row,
    }
}

/// Fixed-capacity top-k keeping the k best by the ranking contract.
pub struct TopK {
    k: usize,
    items: Vec<Hit>,
}

impl TopK {
    pub fn new(k: usize) -> Self {
        Self { k, items: Vec::with_capacity(k + 1) }
    }
    pub fn clear(&mut self) {
        self.items.clear();
    }
    /// Worst retained item (only meaningful when full).
    #[inline]
    pub fn worst(&self) -> Option<&Hit> {
        if self.items.len() < self.k {
            None
        } else {
            self.items.last()
        }
    }
    #[inline]
    pub fn push(&mut self, h: Hit) {
        if let Some(w) = self.worst() {
            if !better(&h, w) {
                return;
            }
        }
        let pos = self.items.partition_point(|x| better(x, &h));
        self.items.insert(pos, h);
        if self.items.len() > self.k {
            self.items.pop();
        }
    }
    pub fn into_sorted(self) -> Vec<Hit> {
        self.items
    }
    pub fn len(&self) -> usize {
        self.items.len()
    }
}

/// Flat population: n rows of dimension d, f32, ambient ordinals 0..n.
pub struct Flat {
    pub n: usize,
    pub d: usize,
    pub x: Vec<f32>,
}

impl Flat {
    pub fn row(&self, i: usize) -> &[f32] {
        &self.x[i * self.d..(i + 1) * self.d]
    }
    /// B0-f64: exact contract scan.
    pub fn exact64(&self, q: &[f32], k: usize) -> Vec<Hit> {
        let mut t = TopK::new(k);
        for i in 0..self.n {
            t.push(Hit { row: i as u32, score: dot64(q, self.row(i)) });
        }
        t.into_sorted()
    }
    /// B0-f32: optimized f32 scan (8 lanes). Scores reported in f64 of the f32 accumulation.
    pub fn exact32(&self, q: &[f32], k: usize) -> Vec<Hit> {
        let mut t = TopK::new(k);
        for i in 0..self.n {
            t.push(Hit { row: i as u32, score: dot32(q, self.row(i)) as f64 });
        }
        t.into_sorted()
    }
}

/// One Residual Atlas (orthogonal family, optional shared trunk, optional int8 coordinates).
pub struct Atlas {
    pub d: usize,
    pub shared_rank: usize,
    pub shared: Vec<f32>, // shared_rank x d
    pub charts: Vec<Chart>,
    pub n: usize,
}

pub struct Chart {
    pub rows: Vec<u32>,  // ambient ordinals, chart-contiguous order
    pub mu: Vec<f32>,    // d
    pub local_rank: usize,
    pub local: Vec<f32>, // local_rank x d
    pub eta: f64,        // >= ||G - I||_2 of the full chart basis [shared; local]
    pub rho: f64,        // >= max ||x - mu||
    pub zmax: f64,       // >= max ||z||
    pub rmax: f64,       // >= max ||r||
    pub amax: f64,       // >= max ||U^T r||
    pub qmax: f64,       // >= max ||z - z_q|| (0 when fp32 coordinates)
    pub z: Vec<f32>,     // rows x k, fp32 coordinates (k = shared_rank + local_rank)
    pub zq: Vec<i8>,     // rows x k int8 coordinates (empty if not quantized)
    pub zs: Vec<f32>,    // per-row int8 scale
    pub rn: Vec<f64>,    // per-row >= ||r||
    pub urn: Vec<f64>,   // per-row >= ||U^T r||
    pub qerr: Vec<f64>,  // per-row >= ||z - z_q|| (empty if not quantized)
}

#[derive(Default, Clone, Debug, serde::Serialize)]
pub struct AtlasStats {
    pub charts_opened: usize,
    pub charts_skipped: usize,
    pub rows_scored: usize,
    pub rows_refined: usize,
    pub bound_mean: f64,
}

pub struct Prepared {
    pub c: Vec<f64>,     // q^T mu_i
    pub p: Vec<Vec<f64>>, // per chart full p (shared then local)
    pub pn: Vec<f64>,
    pub qperp: Vec<f64>,
    pub h: Vec<f64>,
}

impl Atlas {
    pub fn k(&self, ch: &Chart) -> usize {
        self.shared_rank + ch.local_rank
    }

    /// Query preparation: shared projection once, then per-chart center term, local projection,
    /// residual-query norm upper bound and chart envelope H_i = min(H_ball, H_split).
    pub fn prepare(&self, q: &[f32]) -> Prepared {
        let d = self.d;
        let qn2 = dot64(q, q);
        let qn = qn2.sqrt();
        let ps: Vec<f64> = (0..self.shared_rank).map(|j| dot64(q, &self.shared[j * d..(j + 1) * d])).collect();
        let m = self.charts.len();
        let (mut c, mut p, mut pn, mut qperp, mut h) =
            (Vec::with_capacity(m), Vec::with_capacity(m), Vec::with_capacity(m), Vec::with_capacity(m), Vec::with_capacity(m));
        for ch in &self.charts {
            let ci = dot64(q, &ch.mu);
            let mut pi = ps.clone();
            for j in 0..ch.local_rank {
                pi.push(dot64(q, &ch.local[j * d..(j + 1) * d]));
            }
            let pn2: f64 = pi.iter().map(|v| v * v).sum();
            let pni = pn2.sqrt();
            let qp = (qn2 - (1.0 - ch.eta) * pn2).max(0.0).sqrt();
            let ball = ci + qn * ch.rho;
            let split = ci + pni * (ch.zmax + ch.amax + ch.qmax) + qp * ch.rmax;
            h.push(ball.min(split) + SLACK);
            c.push(ci);
            p.push(pi);
            pn.push(pni);
            qperp.push(qp);
        }
        Prepared { c, p, pn, qperp, h }
    }

    #[inline]
    fn approx_row(&self, ch: &Chart, pi: &[f64], ci: f64, r: usize, quant: bool) -> f64 {
        let k = pi.len();
        if quant {
            let z = &ch.zq[r * k..(r + 1) * k];
            let mut s = 0f64;
            for j in 0..k {
                s += pi[j] * z[j] as f64;
            }
            ci + s * ch.zs[r] as f64
        } else {
            let z = &ch.z[r * k..(r + 1) * k];
            let mut s = 0f64;
            for j in 0..k {
                s += pi[j] * z[j] as f64;
            }
            ci + s
        }
    }

    #[inline]
    fn bound_row(&self, ch: &Chart, pn: f64, qp: f64, r: usize, quant: bool) -> f64 {
        let mut e = qp * ch.rn[r] + pn * ch.urn[r] + SLACK;
        if quant {
            e += pn * ch.qerr[r];
        }
        e
    }

    /// Approximate top-k by s_hat over all charts (no exact acquisition).
    pub fn approx(&self, q: &[f32], k: usize, quant: bool) -> Vec<Hit> {
        let pr = self.prepare(q);
        let mut t = TopK::new(k);
        for (i, ch) in self.charts.iter().enumerate() {
            for r in 0..ch.rows.len() {
                t.push(Hit { row: ch.rows[r], score: self.approx_row(ch, &pr.p[i], pr.c[i], r, quant) });
            }
        }
        t.into_sorted()
    }

    /// Approximate shortlist of depth D by s_hat, then exact rerank (not a certified global top-k).
    pub fn shortlist(&self, q: &[f32], k: usize, depth: usize, quant: bool, flat: &Flat) -> Vec<Hit> {
        let sl = self.approx(q, depth, quant);
        let mut t = TopK::new(k);
        for h in sl {
            t.push(Hit { row: h.row, score: dot64(q, flat.row(h.row as usize)) });
        }
        t.into_sorted()
    }

    /// Certified exact top-k. Charts are visited by descending envelope; a chart whose envelope is
    /// below tau (the k-th largest lower bound seen so far) is skipped; every row whose upper bound
    /// reaches the final tau is refined exactly. Returns the exact top-k under the ranking contract.
    pub fn certified(&self, q: &[f32], k: usize, quant: bool, flat: &Flat, use_envelopes: bool) -> (Vec<Hit>, AtlasStats) {
        let pr = self.prepare(q);
        let mut order: Vec<usize> = (0..self.charts.len()).collect();
        if use_envelopes {
            order.sort_by(|&a, &b| pr.h[b].total_cmp(&pr.h[a]).then(a.cmp(&b)));
        }
        let mut lower = TopK::new(k);
        let mut cand: Vec<(u32, f64)> = Vec::new(); // (row, upper)
        let mut st = AtlasStats::default();
        let mut bsum = 0f64;
        for &i in &order {
            let ch = &self.charts[i];
            if use_envelopes {
                if let Some(w) = lower.worst() {
                    if pr.h[i] < w.score {
                        st.charts_skipped += 1;
                        continue;
                    }
                }
            }
            st.charts_opened += 1;
            for r in 0..ch.rows.len() {
                let s = self.approx_row(ch, &pr.p[i], pr.c[i], r, quant);
                let e = self.bound_row(ch, pr.pn[i], pr.qperp[i], r, quant);
                bsum += e;
                // Lower bounds use row u32::MAX so their tie order never makes tau optimistic.
                lower.push(Hit { row: u32::MAX, score: s - e });
                cand.push((ch.rows[r], s + e));
            }
            st.rows_scored += ch.rows.len();
        }
        let tau = lower.worst().map(|w| w.score).unwrap_or(f64::NEG_INFINITY);
        let mut t = TopK::new(k);
        for (row, up) in cand {
            if up >= tau {
                st.rows_refined += 1;
                t.push(Hit { row, score: dot64(q, flat.row(row as usize)) });
            }
        }
        st.bound_mean = if st.rows_scored > 0 { bsum / st.rows_scored as f64 } else { 0.0 };
        (t.into_sorted(), st)
    }
}

/// Loads an atlas exported by the Python fitter (see scripts/t01_observatory.py `export_atlas`).
pub fn load_atlas(dir: &std::path::Path, d: usize) -> Atlas {
    let m: serde_json::Value = serde_json::from_slice(&std::fs::read(dir.join("atlas.json")).unwrap()).unwrap();
    assert_eq!(m["schema"], "thist-atlas/v1", "refusing an atlas with an unknown schema");
    assert_eq!(m["dimension"].as_u64().unwrap() as usize, d, "refusing an atlas of another dimension");
    let shared_rank = m["shared_rank"].as_u64().unwrap() as usize;
    let shared = if shared_rank > 0 { read_f32(&dir.join("shared.f32")) } else { vec![] };
    assert_eq!(shared.len(), shared_rank * d);
    let quant = m["quantized"].as_bool().unwrap();
    let mut charts = Vec::new();
    let mut n = 0;
    let mut seen = std::collections::HashSet::new();
    for (i, c) in m["charts"].as_array().unwrap().iter().enumerate() {
        let p = |s: &str| dir.join(format!("c{i:03}.{s}"));
        let rows: Vec<u32> = c["rows"].as_array().unwrap().iter().map(|v| v.as_u64().unwrap() as u32).collect();
        for r in &rows {
            assert!(seen.insert(*r), "row {r} assigned to two charts");
        }
        let local_rank = c["local_rank"].as_u64().unwrap() as usize;
        let k = shared_rank + local_rank;
        let mu = read_f32(&p("mu.f32"));
        let local = if local_rank > 0 { read_f32(&p("basis.f32")) } else { vec![] };
        let z = read_f32(&p("z.f32"));
        let rn = read_f64(&p("rn.f64"));
        let urn = read_f64(&p("urn.f64"));
        assert_eq!(mu.len(), d);
        assert_eq!(local.len(), local_rank * d);
        assert_eq!(z.len(), rows.len() * k, "coordinate payload size mismatch");
        assert_eq!(rn.len(), rows.len());
        assert_eq!(urn.len(), rows.len());
        let (zq, zs, qerr) = if quant {
            let b = std::fs::read(p("zq.i8")).unwrap();
            (b.into_iter().map(|v| v as i8).collect::<Vec<_>>(), read_f32(&p("zs.f32")), read_f64(&p("qerr.f64")))
        } else {
            (vec![], vec![], vec![])
        };
        if quant {
            assert_eq!(zq.len(), rows.len() * k);
            assert_eq!(zs.len(), rows.len());
            assert_eq!(qerr.len(), rows.len());
        }
        for v in rn.iter().chain(&urn).chain(&qerr) {
            assert!(v.is_finite() && *v >= 0.0, "refusing a non-finite or negative certificate");
        }
        let f = |s: &str| c[s].as_f64().unwrap();
        n += rows.len();
        charts.push(Chart {
            rows, mu, local_rank, local, eta: f("eta"), rho: f("rho"), zmax: f("zmax"), rmax: f("rmax"),
            amax: f("amax"), qmax: if quant { f("qmax") } else { 0.0 }, z, zq, zs, rn, urn, qerr,
        });
    }
    assert_eq!(n, m["rows"].as_u64().unwrap() as usize, "charts must cover the complete population");
    Atlas { d, shared_rank, shared, charts, n }
}

#[cfg(test)]
mod tests;
