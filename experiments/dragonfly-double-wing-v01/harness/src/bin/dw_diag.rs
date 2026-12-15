//! DW-02 residual decomposition (one bounded diagnostic run).
//!
//! Separates transition cost (a transition-only walk), overlapping output delivery, and leftmost-longest
//! arbitration for the Double Wing kernel, with Daachorse 0.4.1 for reference. Usage:
//! `dw_diag <patterns> <workloads csv> <text_bytes> <reps> <out.json>`.

use std::path::PathBuf;
use std::time::Instant;

use dragonfly_aho_dw as dw;
use dragonfly_da03_treatments::workload::{inventory, workload_text, Family, Workload};
use daachorse_04::{DoubleArrayAhoCorasickBuilder as B04, MatchKind as MK04};
use serde_json::json;

const SEED: u64 = 20261206;

fn mix(start: u32, end: u32, id: u32) -> u64 {
    let mut z = (start as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15) ^ (((end as u64) << 32) | id as u64);
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

fn median(mut xs: Vec<f64>) -> f64 {
    xs.sort_by(|a, b| a.partial_cmp(b).expect("finite"));
    xs[xs.len() / 2]
}

/// One warm-up, then `reps` timed runs of `f`. Returns the median seconds and the last value.
fn timed<T, F: FnMut() -> T>(reps: usize, mut f: F) -> (f64, T) {
    let _ = std::hint::black_box(f());
    let mut times = Vec::with_capacity(reps);
    let mut last = None;
    for _ in 0..reps {
        let t = Instant::now();
        let v = f();
        times.push(t.elapsed().as_secs_f64());
        last = Some(std::hint::black_box(v));
    }
    (median(times), last.expect("at least one rep"))
}

fn workload(name: &str) -> Workload {
    match name {
        "W0" => Workload::W0,
        "W1" => Workload::W1,
        "W2" => Workload::W2,
        other => panic!("unknown workload {other}"),
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 6 {
        eprintln!("usage: dw_diag <patterns> <workloads csv> <text_bytes> <reps> <out.json>");
        std::process::exit(2);
    }
    let scale: usize = args[1].parse().expect("patterns");
    let text_bytes: usize = args[3].parse().expect("text bytes");
    let reps: usize = args[4].parse().expect("reps");
    let out_path = PathBuf::from(&args[5]);

    let inv = inventory(Family::Lexical, scale, SEED);
    let kp: Vec<dw::Pattern<'_>> = inv
        .iter()
        .enumerate()
        .map(|(i, s)| dw::Pattern {
            bytes: s,
            id: i as u32 + 1,
        })
        .collect();
    let bytes: Vec<&[u8]> = inv.iter().map(|s| s.as_slice()).collect();
    let a = dw::Automaton::build(&kp, dw::Limits::ENVELOPE).expect("dw build");
    let d04 = B04::new()
        .match_kind(MK04::LeftmostLongest)
        .build(&bytes)
        .expect("daachorse 0.4.1 build");
    let d04s = B04::new()
        .match_kind(MK04::Standard)
        .build(&bytes)
        .expect("daachorse 0.4.1 standard build");

    let mut rows = Vec::new();
    for name in args[2].split(',') {
        let text = workload_text(workload(name), &inv, text_bytes, SEED);
        let mib = text_bytes as f64 / (1u64 << 20) as f64;

        let (walk_s, walk) = timed(reps, || dw::diagnostics::walk(&a, &text));
        let (ov_s, ov) = timed(reps, || {
            let (mut c, mut h) = (0u64, 0u64);
            a.overlapping(&text, dw::Budget::UNLIMITED, |m| {
                c += 1;
                h = h.wrapping_add(mix(m.start, m.end, m.id));
                dw::Control::Continue
            })
            .expect("scan");
            (c, h)
        });
        let (lm_s, lm) = timed(reps, || {
            let mut sc = dw::Scratch::new();
            let (mut c, mut h) = (0u64, 0u64);
            a.leftmost_longest(&text, &mut sc, dw::Budget::UNLIMITED, |m| {
                c += 1;
                h = h.wrapping_add(mix(m.start, m.end, m.id));
                dw::Control::Continue
            })
            .expect("scan");
            (c, h)
        });
        let (d04s_s, d04s_v) = timed(reps, || {
            d04s.find_overlapping_iter(&text).fold((0u64, 0u64), |(c, h), m| {
                (c + 1, h.wrapping_add(mix(m.start() as u32, m.end() as u32, m.value() as u32 + 1)))
            })
        });
        let (d04_s, d04_v) = timed(reps, || {
            d04.leftmost_find_iter(&text).fold((0u64, 0u64), |(c, h), m| {
                (c + 1, h.wrapping_add(mix(m.start() as u32, m.end() as u32, m.value() as u32 + 1)))
            })
        });
        let steps_per_byte = walk.probes as f64 / text.len() as f64;
        let fail_per_byte = walk.failure_hops as f64 / text.len() as f64;
        println!(
            "{name} ({mib:.1} MiB): walk {:.4}s ({:.2} ns/B, probes/B {:.3}, fail/B {:.3}, head/B {:.3}) | \
             overlapping {:.4}s ({} occ) | leftmost {:.4}s ({} matches) | d04 standard {:.4}s | d04 leftmost {:.4}s",
            walk_s,
            walk_s * 1e9 / text.len() as f64,
            steps_per_byte,
            fail_per_byte,
            walk.head_hits as f64 / text.len() as f64,
            ov_s,
            ov.0,
            lm_s,
            lm.0,
            d04s_s,
            d04_s
        );
        assert_eq!(d04_v.0, lm.0, "leftmost count agrees with daachorse");
        assert_eq!(d04_v.1, lm.1, "leftmost digest agrees with daachorse");
        assert_eq!(d04s_v.0, ov.0, "overlapping count agrees with daachorse standard");
        rows.push(json!({
            "workload": name,
            "walk_median_seconds": walk_s,
            "walk": {
                "checksum": walk.checksum,
                "probes": walk.probes,
                "failure_hops": walk.failure_hops,
                "head_hits": walk.head_hits,
                "row_hits": walk.row_hits,
                "row_hits_per_byte": walk.row_hits as f64 / text.len() as f64,
                "probes_per_byte": steps_per_byte,
                "failure_hops_per_byte": fail_per_byte,
            },
            "overlapping_median_seconds": ov_s,
            "overlapping_occurrences": ov.0,
            "leftmost_median_seconds": lm_s,
            "leftmost_matches": lm.0,
            "daachorse_0_4_1_standard_median_seconds": d04s_s,
            "daachorse_0_4_1_leftmost_median_seconds": d04_s,
        }));
    }
    let out = json!({
        "schema": "dragonfly-double-wing-diagnostic/v02",
        "directive": std::env::var("DW_DIRECTIVE").unwrap_or_else(|_| "DRAGONFLY-I-DW-01-V01".into()),
        "patterns": scale,
        "text_bytes": text_bytes,
        "repetitions": reps,
        "rows": rows,
    });
    std::fs::write(&out_path, serde_json::to_string_pretty(&out).unwrap() + "\n").expect("write");
    println!("wrote {}", out_path.display());
}
