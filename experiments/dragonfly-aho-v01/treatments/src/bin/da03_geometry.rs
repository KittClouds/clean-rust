//! DA-03 state-geometry atlas (directive section 31).
//!
//! For each family and scale, builds the breadth-first packed automaton and records its structure
//! (state, edge and output counts, depth, out-degree, failure gap, output-chain statistics) and
//! the visitation profile of each workload that uses that family.
//! Writes `../receipts/DRAGONFLY-STATE-GEOMETRY-ATLAS-V01.json`.

use std::path::PathBuf;

use dragonfly_da03_treatments::packed::{build, Dense};
use dragonfly_da03_treatments::workload::{inventory, workload_text, Family, Workload};
use serde_json::json;

const SEED: u64 = 20261206;
const TEXT_BYTES: usize = 8 << 20;

fn main() {
    let mut atlas = Vec::new();
    for scale in [1_000usize, 25_000, 200_000] {
        for family in [
            Family::Lexical,
            Family::SharedPrefix,
            Family::Multilingual,
            Family::Repeats,
        ] {
            let inv = inventory(family, scale, SEED);
            let refs: Vec<(&[u8], u32)> = inv
                .iter()
                .enumerate()
                .map(|(i, s)| (s.as_slice(), i as u32 + 1))
                .collect();
            let p = build(&refs, Dense::None).expect("valid inventory builds");
            let g = p.geometry();
            let fp = p.footprint();

            let mut workloads = Vec::new();
            for w in Workload::ALL.iter().filter(|w| w.family() == family) {
                let text = workload_text(*w, &inv, TEXT_BYTES, SEED);
                let vp = p.visit_profile(&text);
                workloads.push(json!({
                    "workload": w.label(),
                    "text_bytes": vp.bytes,
                    "distinct_states_visited": vp.distinct_states,
                    "root_share": vp.root_share,
                    "depth_le2_share": vp.depth_le2_share,
                    "top_1pct_states_share": vp.top_1pct_share,
                    "top_10pct_states_share": vp.top_10pct_share,
                }));
            }

            atlas.push(json!({
                "family": family.label(),
                "patterns": scale,
                "states": g.states,
                "edges": g.edges,
                "outputs": g.outputs,
                "max_depth": g.max_depth,
                "root_degree": g.root_degree,
                "depth_histogram": g.depth_histogram,
                "degree_buckets": {
                    "0": g.degree_buckets[0],
                    "1": g.degree_buckets[1],
                    "2": g.degree_buckets[2],
                    "3_to_4": g.degree_buckets[3],
                    "5_to_8": g.degree_buckets[4],
                    "9_to_16": g.degree_buckets[5],
                    "17_plus": g.degree_buckets[6],
                },
                "mean_fail_gap": g.mean_fail_gap,
                "max_output_chain": g.max_output_chain,
                "mean_output_chain": g.mean_output_chain,
                "r1_retained_bytes": fp.retained_bytes,
                "workloads": workloads,
            }));
            println!(
                "{} @ {}: states={} edges={} outputs={} max_depth={} r1_retained={}",
                family.label(),
                scale,
                g.states,
                g.edges,
                g.outputs,
                g.max_depth,
                fp.retained_bytes
            );
        }
    }

    let receipt = json!({
        "schema": "dragonfly-state-geometry-atlas/v01",
        "directive": "DRAGONFLY-I-DA-01-V01",
        "phase": "DA-03",
        "inventories": "labelled synthetic (no upstream or consumer lexicon); see the DA-03 reports",
        "text_bytes": TEXT_BYTES,
        "seed": SEED,
        "atlas": atlas,
    });
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("receipts")
        .join("DRAGONFLY-STATE-GEOMETRY-ATLAS-V01.json");
    std::fs::write(&path, serde_json::to_string_pretty(&receipt).unwrap() + "\n")
        .expect("write geometry atlas");
}
