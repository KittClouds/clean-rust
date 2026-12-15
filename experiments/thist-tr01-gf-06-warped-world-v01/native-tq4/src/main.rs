//! R05-E semantic acquisition with the actual Phoenix TQ4 codec on admitted First Breath vectors.
//! usage: thist_gf06_tq4 <vector-dir> <queries.f32> <query-index.json> <artifact-scratch-dir> <out.json>
//!
//! Deterministic angle bound. For unit q and x the codec's per-row scale makes x . x_hat = 1, so the residual
//! e = x_hat - x is orthogonal to x, and with t = q . x_hat, s = q . x:  (t - s)^2 <= |e|^2 (1 - s^2).
//! Solving for s gives  s in [t -/+ r sqrt(1 + r^2 - t^2)] / (1 + r^2).  r is one stored number per row.

use phoenix_turboquant::{
    encode_vectors, exact_search_into, write_quantized_artifact_new, ArtifactAuthority, ExactSearchScratch, SearchKernel,
    SearchScratch,
};
use serde_json::{json, Value};
use std::fs;
use std::time::Instant;

const DIM: usize = 768;

fn read_npy(path: &str) -> Vec<f32> {
    let b = fs::read(path).expect("npy");
    assert_eq!(&b[..6], b"\x93NUMPY");
    let hl = u16::from_le_bytes([b[8], b[9]]) as usize;
    let header = std::str::from_utf8(&b[10..10 + hl]).unwrap();
    assert!(header.contains("'<f4'") && header.contains("False"), "{header}");
    b[10 + hl..].chunks_exact(4).map(|c| f32::from_le_bytes(c.try_into().unwrap())).collect()
}

fn unit(v: &[f32]) -> Vec<f64> {
    let n = v.iter().map(|&x| (x as f64) * (x as f64)).sum::<f64>().sqrt();
    v.iter().map(|&x| x as f64 / n).collect()
}

fn dot(a: &[f64], b: &[f64]) -> f64 {
    a.iter().zip(b).map(|(x, y)| x * y).sum()
}

fn median(mut v: Vec<f64>) -> f64 {
    v.sort_by(|a, b| a.total_cmp(b));
    v[v.len() / 2]
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let mut files: Vec<String> = fs::read_dir(&a[1])
        .unwrap()
        .map(|e| e.unwrap().path().display().to_string())
        .filter(|p| p.ends_with(".vectors.npy") && p.contains("foxglove-") && !p.contains("live"))
        .collect();
    files.sort();
    let vectors: Vec<f32> = files.iter().flat_map(|p| read_npy(p)).collect();
    let rows = vectors.len() / DIM;
    let index: Value = serde_json::from_slice(&fs::read(&a[3]).unwrap()).unwrap();
    let qbytes = fs::read(&a[2]).unwrap();
    let qall: Vec<f32> = qbytes.chunks_exact(4).map(|c| f32::from_le_bytes(c.try_into().unwrap())).collect();
    // development split only
    let picks: Vec<usize> = index
        .as_array()
        .unwrap()
        .iter()
        .enumerate()
        .filter(|(_, q)| q["split"] == "dev" && q["population"] == "foxglove")
        .map(|(i, _)| i)
        .take(200)
        .collect();
    let queries: Vec<&[f32]> = picks.iter().map(|&i| &qall[i * DIM..(i + 1) * DIM]).collect();

    let normalized: Vec<Vec<f64>> = (0..rows).map(|i| unit(&vectors[i * DIM..(i + 1) * DIM])).collect();
    let mut report = vec![];
    for bits in [4u8, 2] {
        let t0 = Instant::now();
        let enc = encode_vectors(&vectors, rows, DIM, bits).unwrap();
        let encode_s = t0.elapsed().as_secs_f64();
        let t0 = Instant::now();
        let per = 8 / bits as usize;
        let groups = DIM / per;
        let cent = enc.codebook.centroids();
        let mut scratch = vec![0.0f32; DIM];
        // rotated x and its reconstruction, both in the codec's rotated basis
        let mut xr = vec![0.0f64; rows * DIM];
        let mut xh = vec![0.0f64; rows * DIM];
        let mut resid = vec![0.0f64; rows];
        let mut ortho = 0.0f64;
        for i in 0..rows {
            let mut row: Vec<f32> = normalized[i].iter().map(|&x| x as f32).collect();
            enc.rotation.apply(&mut row, &mut scratch);
            for g in 0..groups {
                let byte = enc.codes[(i / 8 * groups + g) * 8 + i % 8];
                for lane in 0..per {
                    let code = (byte >> (lane * bits as usize)) & ((1u16 << bits) - 1) as u8;
                    xh[i * DIM + g * per + lane] = enc.scales[i] as f64 * cent[code as usize] as f64;
                }
            }
            for d in 0..DIM {
                xr[i * DIM + d] = row[d] as f64;
            }
            let x = &xr[i * DIM..(i + 1) * DIM];
            let h = &xh[i * DIM..(i + 1) * DIM];
            let e: Vec<f64> = h.iter().zip(x).map(|(a, b)| a - b).collect();
            resid[i] = dot(&e, &e).sqrt();
            ortho = ortho.max(dot(&e, x).abs());
        }
        let sidecar_s = t0.elapsed().as_secs_f64();
        // f32 rounding of rotation, scale and normalisation is covered by widening the residual
        let slack = 4e-6 + ortho;
        let (mut violations, mut violations_plain) = (0u64, 0u64);
        let (mut surv, mut surv_plain, mut width, mut errs, mut margins) = (vec![], vec![], vec![], vec![], vec![]);
        let mut calib: Vec<f64> = vec![];
        let mut stat_miss = 0u64;
        let mut stat_total = 0u64;
        let mut stat_surv = vec![];
        for (qi, q) in queries.iter().enumerate() {
            let mut qr: Vec<f32> = unit(q).iter().map(|&x| x as f32).collect();
            enc.rotation.apply(&mut qr, &mut scratch);
            let qr: Vec<f64> = qr.iter().map(|&x| x as f64).collect();
            let s: Vec<f64> = (0..rows).map(|i| dot(&qr, &xr[i * DIM..(i + 1) * DIM])).collect();
            let t: Vec<f64> = (0..rows).map(|i| dot(&qr, &xh[i * DIM..(i + 1) * DIM])).collect();
            let bound = |i: usize| -> (f64, f64) {
                let r = resid[i];
                let root = (1.0 + r * r - t[i] * t[i]).max(0.0).sqrt();
                (((t[i] - r * root) / (1.0 + r * r)) - slack, ((t[i] + r * root) / (1.0 + r * r)) + slack)
            };
            let plain = |i: usize| (t[i] - resid[i] - slack, t[i] + resid[i] + slack);
            let survivors = |f: &dyn Fn(usize) -> (f64, f64)| -> usize {
                let mut lows: Vec<f64> = (0..rows).map(|i| f(i).0).collect();
                lows.sort_by(|a, b| b.total_cmp(a));
                let tenth = lows[9];
                (0..rows).filter(|&i| f(i).1 >= tenth).count()
            };
            for i in 0..rows {
                let (lo, hi) = bound(i);
                violations += u64::from(s[i] < lo || s[i] > hi);
                let (lo, hi) = plain(i);
                violations_plain += u64::from(s[i] < lo || s[i] > hi);
            }
            surv.push(survivors(&bound) as f64 / rows as f64);
            surv_plain.push(survivors(&plain) as f64 / rows as f64);
            width.push((0..rows).step_by(97).map(|i| bound(i).1 - bound(i).0).sum::<f64>() / rows.div_ceil(97) as f64);
            let mut exact = s.clone();
            exact.sort_by(|a, b| b.total_cmp(a));
            margins.push(exact[9] - exact[10]);
            // empirical (not certified) band: calibrated on the first half of the queries
            if qi < queries.len() / 2 {
                for i in (qi % 11..rows).step_by(11) {
                    calib.push((t[i] - s[i]).abs());
                    errs.push((t[i] - s[i]).abs());
                }
            } else {
                calib.sort_by(|a, b| a.total_cmp(b));
                let band = calib[(calib.len() as f64 * 0.999) as usize];
                let empirical = |i: usize| (t[i] - band, t[i] + band);
                let n = survivors(&empirical);
                stat_surv.push(n as f64 / rows as f64);
                let mut lows: Vec<f64> = (0..rows).map(|i| t[i] - band).collect();
                lows.sort_by(|a, b| b.total_cmp(a));
                let mut order: Vec<usize> = (0..rows).collect();
                order.sort_by(|&a, &b| s[b].total_cmp(&s[a]));
                for &i in order.iter().take(10) {
                    stat_total += 1;
                    stat_miss += u64::from(t[i] + band < lows[9]);
                }
            }
        }
        errs.sort_by(|a, b| a.total_cmp(b));

        // the codec's own scan against its own exact scan
        let ids: Vec<u64> = (1..=rows as u64).collect();
        let path = format!("{}/gf06-{bits}bit.phxq1", a[4]);
        fs::remove_file(&path).ok();
        let idx = write_quantized_artifact_new(&path, ArtifactAuthority::synthetic(b"thist-gf06"), &ids, &vectors, DIM, bits).unwrap();
        let mut ss = SearchScratch::new(DIM, 64);
        let mut es = ExactSearchScratch::new(10);
        let (mut out, mut exact_out) = (vec![], vec![]);
        let (mut t_q, mut t_e, mut recall64) = (vec![], vec![], vec![]);
        for q in &queries {
            let qn: Vec<f32> = unit(q).iter().map(|&x| x as f32).collect();
            let t0 = Instant::now();
            idx.search_into(&qn, 64, SearchKernel::Auto, &mut ss, &mut out).unwrap();
            t_q.push(t0.elapsed().as_secs_f64() * 1e3);
            let t0 = Instant::now();
            exact_search_into(&vectors, &ids, DIM, &qn, 10, &mut es, &mut exact_out).unwrap();
            t_e.push(t0.elapsed().as_secs_f64() * 1e3);
            let got: Vec<usize> = out.iter().map(|h| h.row).collect();
            recall64.push(exact_out.iter().filter(|h| got.contains(&h.row)).count() as f64 / 10.0);
        }
        let artifact_bytes = fs::metadata(&path).unwrap().len();
        drop(idx);
        fs::remove_file(&path).ok();
        report.push(json!({
            "bits": bits, "rows": rows, "queries": queries.len(), "code_bytes_per_row": enc.bytes_per_row(), "scale_bytes_per_row": 4,
            "residual_sidecar_bytes_per_row": 4, "raw_f32_bytes_per_row": DIM * 4, "artifact_bytes": artifact_bytes,
            "encode_seconds": encode_s, "residual_sidecar_seconds": sidecar_s,
            "residual_norm": {"median": median(resid.clone()), "max": resid.iter().fold(0.0f64, |a, &b| a.max(b))},
            "max_abs_residual_dot_x": ortho, "bound_checks": rows * queries.len(),
            "orthogonal_bound_violations": violations, "plain_cauchy_bound_violations": violations_plain,
            "median_orthogonal_bound_width": median(width),
            "median_top10_survivor_fraction": {"orthogonal_bound": median(surv), "plain_bound": median(surv_plain)},
            "observed_abs_score_error": {"p50": errs[errs.len()/2], "p999": errs[(errs.len() as f64 * 0.999) as usize]},
            "median_rank10_margin": median(margins),
            "empirical_band_not_a_certificate": {"median_survivor_fraction": median(stat_surv), "true_top10_excluded": stat_miss, "of": stat_total},
            "codec_scan_top64_ms_median": median(t_q), "exact_f32_scan_top10_ms_median": median(t_e),
            "codec_top64_recall_of_exact_top10": recall64.iter().sum::<f64>() / recall64.len() as f64,
        }));
    }
    fs::write(&a[5], serde_json::to_string_pretty(&report).unwrap()).unwrap();
    println!("{}", serde_json::to_string_pretty(&report).unwrap());
}
