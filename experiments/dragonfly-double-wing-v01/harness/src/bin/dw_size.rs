//! DW-02 construction growth probe (verification only, no scanning). For each pattern count it builds the
//! Double Wing automaton once and prints states, blocks, occupancy and build time, or the build refusal.
//! Usage: `dw_size <csv of pattern counts>`.

use dragonfly_aho_dw as dw;
use dragonfly_da03_treatments::workload::{inventory, Family};

const SEED: u64 = 20261206;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 2 {
        eprintln!("usage: dw_size <csv of pattern counts>");
        std::process::exit(2);
    }
    for part in args[1].split(',') {
        let scale: usize = part.trim().parse().expect("pattern count");
        let inv = inventory(Family::Lexical, scale, SEED);
        let kp: Vec<dw::Pattern<'_>> = inv
            .iter()
            .enumerate()
            .map(|(i, s)| dw::Pattern {
                bytes: s,
                id: i as u32 + 1,
            })
            .collect();
        let t = std::time::Instant::now();
        let result = dw::Automaton::build(&kp, dw::Limits::ENVELOPE);
        let secs = t.elapsed().as_secs_f64();
        match result {
            Ok(a) => {
                let s = a.stats();
                let fill = s.occupied as f64 / (s.blocks as f64 * 256.0);
                println!(
                    "{scale}: states {} blocks {} occupied {} fill {:.3} build {:.3}s",
                    s.states, s.blocks, s.occupied, fill, secs
                );
            }
            Err(e) => println!("{scale}: refused {e:?} after {secs:.3}s"),
        }
    }
}
