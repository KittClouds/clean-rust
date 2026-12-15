//! DA-03 diagnostic: automaton steps per byte for a leftmost scan (restart re-read share).
//! Not a gate. Prints one line per workload at 25,000 patterns on R2 (depth 2, cap 16384).

use dragonfly_da03_treatments::packed::{build, Dense};
use dragonfly_da03_treatments::workload::{inventory, workload_text, Workload};

const SEED: u64 = 20261206;
const TEXT_BYTES: usize = 8 << 20;

fn main() {
    let scale = 25_000usize;
    for w in Workload::ALL {
        let inv = inventory(w.family(), scale, SEED);
        let refs: Vec<(&[u8], u32)> = inv
            .iter()
            .enumerate()
            .map(|(i, s)| (s.as_slice(), i as u32 + 1))
            .collect();
        let text = workload_text(w, &inv, TEXT_BYTES, SEED);
        let p = build(
            &refs,
            Dense::Depth {
                max_depth: 2,
                cap_states: 16384,
            },
        )
        .expect("valid inventory builds");
        let (matches, steps) = p.leftmost_steps(&text);
        let reread = steps - text.len() as u64;
        println!(
            "{} matches={} text_bytes={} steps={} reread={} reread_share={:.3} steps_per_byte={:.3}",
            w.label(),
            matches,
            text.len(),
            steps,
            reread,
            reread as f64 / text.len() as f64,
            steps as f64 / text.len() as f64
        );
    }
}
