//! Synthetic adversarial correctness controls (mathematical/implementation correctness only).
use super::*;

struct Rng(u64);
impl Rng {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }
    fn gauss(&mut self) -> f64 {
        let u = ((self.next() >> 11) as f64 + 0.5) / (1u64 << 53) as f64;
        let v = ((self.next() >> 11) as f64 + 0.5) / (1u64 << 53) as f64;
        (-2.0 * u.ln()).sqrt() * (2.0 * std::f64::consts::PI * v).cos()
    }
}

fn unit(v: &mut [f64]) {
    let n = v.iter().map(|x| x * x).sum::<f64>().sqrt();
    v.iter_mut().for_each(|x| *x /= n);
}

/// Orthonormal rows via modified Gram-Schmidt in f64, stored as f32 (finite-precision defect kept).
fn basis(rng: &mut Rng, k: usize, d: usize) -> Vec<f64> {
    let mut b: Vec<Vec<f64>> = Vec::new();
    while b.len() < k {
        let mut v: Vec<f64> = (0..d).map(|_| rng.gauss()).collect();
        for u in &b {
            let c: f64 = v.iter().zip(u).map(|(a, b)| a * b).sum();
            v.iter_mut().zip(u).for_each(|(x, y)| *x -= c * y);
        }
        unit(&mut v);
        b.push(v);
    }
    b.concat()
}

/// Builds a one-or-more-chart atlas exactly as the Python exporter does (f64 math, f32 storage,
/// certificates rounded up, eta bounded by the Frobenius norm of G - I).
fn build(x: &[f32], d: usize, assign: &[usize], bases: &[Vec<f64>], ks: &[usize], quant: bool) -> Atlas {
    let m = ks.len();
    let mut charts = Vec::new();
    for c in 0..m {
        let rows: Vec<u32> = (0..assign.len()).filter(|&i| assign[i] == c).map(|i| i as u32).collect();
        let k = ks[c];
        let mut mu = vec![0f64; d];
        for &r in &rows {
            for j in 0..d {
                mu[j] += x[r as usize * d + j] as f64 / rows.len() as f64;
            }
        }
        let mu32: Vec<f32> = mu.iter().map(|&v| v as f32).collect();
        let u32b: Vec<f32> = bases[c][..k * d].iter().map(|&v| v as f32).collect();
        let u = |a: usize, j: usize| u32b[a * d + j] as f64;
        let mut eta2 = 0f64;
        for a in 0..k {
            for b in 0..k {
                let g: f64 = (0..d).map(|j| u(a, j) * u(b, j)).sum::<f64>() - if a == b { 1.0 } else { 0.0 };
                eta2 += g * g;
            }
        }
        let (mut z, mut zq, mut zs, mut rn, mut urn, mut qerr) = (vec![], vec![], vec![], vec![], vec![], vec![]);
        let (mut rho, mut zmax, mut rmax, mut amax, mut qmax) = (0f64, 0f64, 0f64, 0f64, 0f64);
        for &r in &rows {
            let y: Vec<f64> = (0..d).map(|j| x[r as usize * d + j] as f64 - mu32[j] as f64).collect();
            let zz: Vec<f32> = (0..k).map(|a| (0..d).map(|j| u(a, j) * y[j]).sum::<f64>() as f32).collect();
            let res: Vec<f64> = (0..d).map(|j| y[j] - (0..k).map(|a| u(a, j) * zz[a] as f64).sum::<f64>()).collect();
            let up = |v: f64| v * (1.0 + 1e-12) + 1e-15;
            let rr = up(res.iter().map(|v| v * v).sum::<f64>().sqrt());
            let ur = up((0..k).map(|a| (0..d).map(|j| u(a, j) * res[j]).sum::<f64>().powi(2)).sum::<f64>().sqrt());
            rho = rho.max(up(y.iter().map(|v| v * v).sum::<f64>().sqrt()));
            zmax = zmax.max(up(zz.iter().map(|&v| (v as f64).powi(2)).sum::<f64>().sqrt()));
            rmax = rmax.max(rr);
            amax = amax.max(ur);
            if quant {
                let mx = zz.iter().fold(0f32, |m, v| m.max(v.abs()));
                let s = if mx > 0.0 { mx / 127.0 } else { 1.0 };
                let q: Vec<i8> = zz.iter().map(|v| (v / s).round().clamp(-127.0, 127.0) as i8).collect();
                let e = up(zz.iter().zip(&q).map(|(a, b)| (*a as f64 - *b as f64 * s as f64).powi(2)).sum::<f64>().sqrt());
                qmax = qmax.max(e);
                zq.extend(q);
                zs.push(s);
                qerr.push(e);
            }
            z.extend(zz);
            rn.push(rr);
            urn.push(ur);
        }
        charts.push(Chart {
            rows, mu: mu32, local_rank: k, local: u32b, eta: eta2.sqrt() * (1.0 + 1e-9) + 1e-12, rho, zmax, rmax,
            amax, qmax, z, zq, zs, rn, urn, qerr,
        });
    }
    Atlas { d, shared_rank: 0, shared: vec![], charts, n: assign.len() }
}

fn population(rng: &mut Rng, n: usize, d: usize, kind: &str) -> Vec<f32> {
    let low = basis(rng, 6, d);
    let mut x = Vec::with_capacity(n * d);
    for i in 0..n {
        let mut v: Vec<f64> = match kind {
            "isotropic" => (0..d).map(|_| rng.gauss()).collect(),
            "lowrank" => {
                let c: Vec<f64> = (0..6).map(|_| rng.gauss()).collect();
                (0..d).map(|j| (0..6).map(|a| c[a] * low[a * d + j]).sum::<f64>() + 0.02 * rng.gauss()).collect()
            }
            "duplicates" if i % 3 != 0 => x[(i - i % 3) * d..(i - i % 3 + 1) * d].iter().map(|&v: &f32| v as f64).collect(),
            "neartie" => {
                let base: Vec<f64> = (0..d).map(|j| ((j * 7 % 13) as f64 - 6.0) / 6.0).collect();
                base.iter().map(|v| v + 1e-7 * rng.gauss()).collect()
            }
            _ => (0..d).map(|_| rng.gauss()).collect(),
        };
        unit(&mut v);
        x.extend(v.iter().map(|&a| a as f32));
    }
    x
}

fn check(kind: &str, charts: usize, k: usize, quant: bool) {
    let (n, d) = (240, 32);
    let mut rng = Rng(0xC0FFEE ^ kind.len() as u64 ^ (charts as u64) << 8 ^ (k as u64) << 16);
    let x = population(&mut rng, n, d, kind);
    let flat = Flat { n, d, x: x.clone() };
    let assign: Vec<usize> = (0..n).map(|i| (i * 7 + i / 5) % charts).collect();
    let bases: Vec<Vec<f64>> = (0..charts).map(|_| basis(&mut rng, k, d)).collect();
    let atlas = build(&x, d, &assign, &bases, &vec![k; charts], quant);
    let mut violations = 0;
    for qi in 0..24 {
        let mut q: Vec<f64> = (0..d).map(|_| rng.gauss()).collect();
        unit(&mut q);
        let q: Vec<f32> = if qi % 4 == 0 { flat.row(qi).to_vec() } else { q.iter().map(|&v| v as f32).collect() };
        let pr = atlas.prepare(&q);
        for (c, ch) in atlas.charts.iter().enumerate() {
            for r in 0..ch.rows.len() {
                let s = dot64(&q, flat.row(ch.rows[r] as usize));
                let sh = atlas.approx_row(ch, &pr.p[c], pr.c[c], r, quant);
                let e = atlas.bound_row(ch, pr.pn[c], pr.qperp[c], r, quant);
                if (s - sh).abs() > e {
                    violations += 1;
                }
                assert!(s <= pr.h[c], "chart envelope violated");
            }
        }
        for env in [false, true] {
            for topk in [1, 10] {
                let (got, _) = atlas.certified(&q, topk, quant, &flat, env);
                assert_eq!(got, flat.exact64(&q, topk), "certified top-{topk} differs from exact ({kind})");
            }
        }
    }
    assert_eq!(violations, 0, "certificate violations in {kind}");
}

#[test]
fn certified_matches_exact_isotropic() {
    check("isotropic", 1, 8, false);
    check("isotropic", 4, 8, true);
}

#[test]
fn certified_matches_exact_lowrank() {
    check("lowrank", 1, 6, false);
    check("lowrank", 3, 6, true);
}

#[test]
fn duplicates_and_near_ties_follow_the_tie_contract() {
    check("duplicates", 2, 8, false);
    check("neartie", 2, 8, false);
    let mut rng = Rng(7);
    let x = population(&mut rng, 30, 16, "duplicates");
    let flat = Flat { n: 30, d: 16, x };
    let hits = flat.exact64(&flat.row(3).to_vec(), 3);
    assert_eq!(hits.iter().map(|h| h.row).collect::<Vec<_>>(), vec![3, 4, 5], "duplicates must tie by ordinal");
}

#[test]
fn full_rank_reconstruction_has_score_parity() {
    let (n, d) = (64, 16);
    let mut rng = Rng(11);
    let x = population(&mut rng, n, d, "isotropic");
    let flat = Flat { n, d, x: x.clone() };
    let atlas = build(&x, d, &vec![0; n], &[basis(&mut rng, d, d)], &[d], false);
    for ch in &atlas.charts {
        assert!(ch.rmax < 1e-6, "full-rank residual must vanish (rmax {})", ch.rmax);
    }
    let q = flat.row(5).to_vec();
    let pr = atlas.prepare(&q);
    for r in 0..n {
        let s = dot64(&q, flat.row(atlas.charts[0].rows[r] as usize));
        assert!((s - atlas.approx_row(&atlas.charts[0], &pr.p[0], pr.c[0], r, false)).abs() < 1e-6);
    }
}

#[test]
fn topk_is_deterministic() {
    let mut t = TopK::new(3);
    for (r, s) in [(5, 0.5), (2, 0.5), (9, 0.9), (1, 0.1), (3, 0.5)] {
        t.push(Hit { row: r, score: s });
    }
    assert_eq!(t.into_sorted().iter().map(|h| h.row).collect::<Vec<_>>(), vec![9, 2, 3]);
}

#[test]
#[should_panic(expected = "unknown schema")]
fn malformed_atlas_is_refused() {
    let dir = std::env::temp_dir().join("thist-malformed-atlas");
    std::fs::create_dir_all(&dir).unwrap();
    std::fs::write(dir.join("atlas.json"), br#"{"schema":"other","dimension":8}"#).unwrap();
    load_atlas(&dir, 8);
}

#[test]
#[should_panic(expected = "another dimension")]
fn incompatible_dimension_is_refused() {
    let dir = std::env::temp_dir().join("thist-dim-atlas");
    std::fs::create_dir_all(&dir).unwrap();
    std::fs::write(dir.join("atlas.json"), br#"{"schema":"thist-atlas/v1","dimension":16}"#).unwrap();
    load_atlas(&dir, 8);
}
