//! S2-3 driver: bound audit, live-payload identity and the First Breath arms on every population.
use phoenix_turboquant_owned::{SearchExecution, SearchKernel, SearchScratch};
use serde_json::json;
use std::collections::HashMap;
use std::hint::black_box;
use thist_gf07::pop::Field;
use thist_gf07::route::Warp;
use thist_gf07::search::{self, Outcome, Work};
use thist_gf07::util::{dot, timed};
use thist_gf07_fb::*;

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let seed: u64 = a[2].parse().unwrap();
    let scratch = &a[6];
    let quick = a[7] == "quick";
    let nq = if quick { 4 } else { 24 };
    let specs = vec![
        synthetic("diffuse", nq, scratch, seed ^ 11),
        synthetic("clustered", nq, scratch, seed ^ 12),
        gf02(&a[3], &a[4], 32, nq, scratch, seed ^ 13),
        gf02(&a[3], &a[4], 512, nq, scratch, seed ^ 14),
        fox(&a[5], 32, nq, scratch, seed ^ 15),
    ];
    let mut rows = vec![];
    let mut specs_out = vec![];
    let mut mismatches = 0u64;
    let mut sc = SearchScratch::new(DIM, 10);
    let mut hits = vec![];
    for s in &specs {
        // bound audit over every query and every row: per-row kernel interval and the frontier floor
        let (mut row_checks, mut row_viol, mut max_err_ratio) = (0u64, 0u64, 0.0f64);
        let mut widths = vec![];
        for q in &s.queries {
            let n = s.pop.len();
            kernel(&s.codec, &q.u, n, &mut sc, &mut hits);
            let e0 = s.codec.e0(&q.u);
            for h in hits.iter() {
                let i = h.row;
                // the objective's angle uses the clamped dot, so the audited quantity is the clamped value
                let sx = dot(&q.u, s.pop.row(i)).clamp(-1.0, 1.0);
                let e = e0 * s.codec.enc.scales[i] as f64 + EPS_R * s.codec.xh[i];
                let (lo, hi) = Codec::s_bounds(h.score as f64 - e, h.score as f64 + e, s.codec.r[i], s.codec.eta[i]);
                row_checks += 1;
                if !(lo <= sx && sx <= hi) {
                    row_viol += 1;
                    eprintln!("VIOLATION {} row {i} s={sx:.12} t~={:.9} E={e:.3e} r={:.6} eta={:.3e} lo={lo:.12} hi={hi:.12} self={}", s.name, h.score, s.codec.r[i], s.codec.eta[i], s.pop.node[i] == q.p);
                }
                widths.push(hi - lo);
                // kernel error against the exact codeword inner product, as a fraction of the bound E
                let mut rq = q.u.clone();
                let mut tmp = vec![0f32; DIM];
                if i % 97 == 0 {
                    s.codec.enc.rotation.apply(&mut rq, &mut tmp);
                    let mut dec = vec![0f64; DIM];
                    decode_row(&s.codec.enc, i, &mut dec);
                    let tt: f64 = dec.iter().zip(&rq).map(|(a, b)| a * *b as f64).sum();
                    max_err_ratio = max_err_ratio.max((h.score as f64 - tt).abs() / e);
                }
            }
        }
        // live payload identity (FOX): kernel scores from the live First Breath parts vs our encoding
        let live_check = s.live.as_ref().map(|parts| {
            let (mut same, mut total) = (0u64, 0u64);
            for q in s.queries.iter().take(4) {
                kernel(&s.codec, &q.u, s.pop.len(), &mut sc, &mut hits);
                let ours: HashMap<usize, f32> = hits.iter().map(|h| (h.row, h.score)).collect();
                for (idx, off) in parts {
                    idx.prepare_query(&q.u, &mut sc).unwrap();
                    idx.search_prepared_with_execution_into(idx.len(), SearchKernel::Auto, SearchExecution::Serial, &mut sc, &mut hits).unwrap();
                    for h in hits.iter() {
                        total += 1;
                        if ours[&(off + h.row)] == h.score {
                            same += 1;
                        }
                    }
                }
            }
            json!({"rows_compared": total, "bitwise_equal": same})
        });
        widths.sort_by(|a, b| a.total_cmp(b));
        specs_out.push(json!({"spec": s.name, "rows": s.pop.len(), "identities": s.pop.n_ident, "build_s": s.codec.build_s,
            "r_max": s.codec.r_max, "eta_max": s.codec.eta_max, "row_scale_max": s.codec.scale_max,
            "row_checks": row_checks, "row_violations": row_viol, "width_p50": widths[widths.len() / 2], "width_p99": widths[widths.len() * 99 / 100],
            "kernel_err_over_bound_max": max_err_ratio, "live_payload_check": live_check}));
        eprintln!("{} audit: {row_viol}/{row_checks} violations, median width {:.4}", s.name, widths[widths.len() / 2]);
        for &e in &[1.0, 0.25, 0.05, 0.01] {
            let f = Field { warp: Warp { w: W }, e, wells: s.wells.clone() };
            for (qi, q) in s.queries.iter().enumerate() {
                let mut w0 = Work::default();
                let truth = search::exhaustive(&s.t, &s.pop, &f, q, &mut w0);
                let mut arm_rows = vec![];
                let reps = 3;
                let mut run = |name: &str, arm: &mut dyn FnMut(&mut Work, &mut (u64, u64)) -> Outcome| {
                    let (mut best, mut out, mut work, mut st) = (f64::INFINITY, None, Work::default(), (0, 0));
                    for _ in 0..reps {
                        let mut w = Work::default();
                        let mut stt = (0u64, 0u64);
                        let (o, secs) = timed(|| black_box(arm(&mut w, &mut stt)));
                        best = best.min(secs);
                        out = Some(o);
                        work = w;
                        st = stt;
                    }
                    let o = out.unwrap();
                    let same = o.ranking == truth.ranking;
                    let ids_t: Vec<u32> = truth.ranking.iter().map(|x| x.1).collect();
                    let recall = o.ranking.iter().filter(|x| ids_t.contains(&x.1)).count() as f64 / ids_t.len().max(1) as f64;
                    arm_rows.push(json!({"arm": name, "ms": best * 1e3, "same": same, "recall": recall, "floor_ok": o.floor.is_nan() || o.floor <= truth.floor * (1.0 + 1e-12),
                        "frontier_excluded": st.0, "frontier_dots": st.1, "work": work.json()}));
                    same
                };
                let (t, pop) = (&s.t, &s.pop);
                for (name, ok) in [
                    ("relaxed", run("relaxed", &mut |w, _| search::relaxed(t, pop, &f, q, w))),
                    ("ball", run("ball", &mut |w, _| search::ball(t, pop, &f, q, w))),
                ] {
                    if !ok {
                        mismatches += 1;
                        eprintln!("MISMATCH {} {name}", s.name);
                    }
                }
                for kp in [32usize, 128, 512] {
                    let mut sc2 = SearchScratch::new(DIM, kp);
                    let mut h2 = vec![];
                    let name = format!("fb_frontier{kp}");
                    if !run(&name, &mut |w, st| fb_frontier(s, &f, q, kp, &mut sc2, &mut h2, w, st)) {
                        mismatches += 1;
                        eprintln!("MISMATCH {} {name}", s.name);
                    }
                }
                if !run("ball_inc", &mut |w, _| search::ball_inc(t, pop, &f, q, w)) {
                    mismatches += 1;
                    eprintln!("MISMATCH {} ball_inc", s.name);
                }
                for kp in [32usize, 128, 512] {
                    let mut sc2 = SearchScratch::new(DIM, kp);
                    let mut h2 = vec![];
                    let name = format!("fb_ta{kp}");
                    if !run(&name, &mut |w, _| fb_ta(s, &f, q, kp, &mut sc2, &mut h2, w)) {
                        mismatches += 1;
                        eprintln!("MISMATCH {} {name}", s.name);
                    }
                }
                let mut sc3 = SearchScratch::new(DIM, 32);
                let mut h3 = vec![];
                run("fb_approx32", &mut |w, _| fb_approx(s, &f, q, 32, &mut sc3, &mut h3, w));
                rows.push(json!({"spec": s.name, "e": e, "q": qi, "u_k": truth.ranking.last().map(|x| x.0), "arms": arm_rows}));
            }
            eprintln!("{} e={e} done", s.name);
        }
    }
    let out = json!({"seed": seed, "eps_r": EPS_R, "specs": specs_out, "mismatches": mismatches, "rows": rows});
    std::fs::write(&a[1], serde_json::to_vec_pretty(&out).unwrap()).unwrap();
    eprintln!("mismatches {mismatches}");
}
