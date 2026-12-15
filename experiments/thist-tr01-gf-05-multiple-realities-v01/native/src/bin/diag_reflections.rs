//! Diagnostic for the failed first repair: does unpivoted FP64 reflection alignment depend on landmark parity?
//! Added after the evaluation lock; it changes no locked source. Usage: diag_reflections <out.json>

use serde_json::json;
use thist_gf04::rng::Rng;
use thist_gf05::lorentz::float as fl;

fn main() {
    let out = std::env::args().nth(1).expect("output path");
    let mut rng = Rng::new(0xD1A6);
    let mut rows = Vec::new();
    for k in [3usize, 4, 5, 6, 7, 8, 15, 16, 17] {
        let mut err = Vec::new();
        for _ in 0..200 {
            let x: Vec<fl::V> = (0..k).map(|_| fl::exp(fl::unit3(&mut rng).map(|c| c * (0.25 + rng.f())))).collect();
            let truth = fl::mul(&fl::boost(&fl::exp(fl::unit3(&mut rng))), &fl::rotation(&fl::rotation_from(fl::unit3(&mut rng))));
            let y: Vec<fl::V> = x
                .iter()
                .map(|p| {
                    let q = fl::apply(&truth, p);
                    let d = [fl::gauss(&mut rng), fl::gauss(&mut rng), fl::gauss(&mut rng)].map(|c| c * 1e-12);
                    fl::apply(&fl::boost(&q), &fl::exp(d))
                })
                .collect();
            let f = fl::mirrors(&x, &y);
            let d = f.iter().flatten().zip(truth.iter().flatten()).map(|(a, b)| (a - b) * (a - b)).sum::<f64>();
            let size = truth.iter().flatten().map(|v| v * v).sum::<f64>().sqrt();
            err.push(d.sqrt() / size);
        }
        err.sort_by(f64::total_cmp);
        rows.push(json!({"landmarks": k, "median_matrix_error": err[100],
                         "share_failed": err.iter().filter(|&&e| e > 1e-3).count() as f64 / 200.0}));
    }
    std::fs::write(&out, serde_json::to_string_pretty(&rows).unwrap()).unwrap();
    println!("{}", serde_json::to_string(&rows).unwrap());
}
