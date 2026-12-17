//! The GF07 bound on the native TQ4 kernel score, applied to the Living Eye's own 865-row cohort.
//! Writes the per-row interval for each W1 query; scripts/check_fb.py checks them against exact arithmetic.
use phoenix_turboquant_owned::SearchScratch;
use serde_json::json;
use std::fs;
use thist_gf07_fb::*;

const DIM_: usize = 768;

fn floats(p: &str) -> Vec<f32> {
    fs::read(p).unwrap().chunks_exact(4).map(|c| f32::from_le_bytes(c.try_into().unwrap())).collect()
}

fn unit(v: &[f32]) -> Vec<f32> {
    v.chunks(DIM_)
        .flat_map(|r| {
            let n = r.iter().map(|&x| (x as f64) * (x as f64)).sum::<f64>().sqrt();
            r.iter().map(move |&x| (x as f64 / n) as f32)
        })
        .collect()
}

fn main() {
    let out = std::env::args().nth(1).unwrap();
    let base = r"C:\orraenix-data\research-bundles\wild-body-admission-v01\vectors";
    let raw = floats(&format!(r"{base}\vectors_f32.bin"));
    let queries = unit(&floats(&format!(r"{base}\w1_query_vectors_f32.bin")));
    let n = raw.len() / DIM_;
    fs::create_dir_all(&out).unwrap();
    let art = format!(r"{out}\wild-body-865.phxq1");
    let _ = fs::remove_file(&art);
    let c = build_codec(&raw, &unit(&raw), n, &art);
    let mut sc = SearchScratch::new(DIM_, 10);
    let mut hits = Vec::new();
    let mut rows = Vec::new();
    for (qi, q) in queries.chunks(DIM_).enumerate() {
        kernel(&c, q, n, &mut sc, &mut hits);
        assert_eq!(hits.len(), n);
        let e0 = c.e0(q);
        let (mut lo, mut hi) = (vec![0u64; n], vec![0u64; n]);
        for h in &hits {
            let i = h.row;
            let e = e0 * c.enc.scales[i] as f64 + EPS_R * c.xh[i];
            let (l, u) = Codec::s_bounds(h.score as f64 - e, h.score as f64 + e, c.r[i], c.eta[i]);
            lo[i] = l.to_bits();
            hi[i] = u.to_bits();
        }
        rows.push(json!({"query": qi, "lo": lo, "hi": hi}));
    }
    fs::write(format!(r"{out}\fb.json"), serde_json::to_vec(&rows).unwrap()).unwrap();
}
