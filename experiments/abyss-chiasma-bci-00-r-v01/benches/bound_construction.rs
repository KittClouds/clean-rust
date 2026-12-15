use chiasma_bci00r::{
    certify_transition, score_delta_upper, MutationReceipt, RowEdit, SourceSnapshot,
};
use std::hint::black_box;
use std::time::Instant;

fn main() {
    let dimensions = 64usize;
    let old: Vec<u32> = (0..dimensions)
        .map(|i| (i as f32 * 0.25).to_bits())
        .collect();
    let new: Vec<u32> = old
        .iter()
        .enumerate()
        .map(|(i, bits)| {
            (f32::from_bits(*bits) + if i % 3 == 0 { 0.000_01 } else { 0.0 }).to_bits()
        })
        .collect();
    let query: Vec<u32> = (0..dimensions)
        .map(|i| (1.0f32 / (i as f32 + 1.0)).to_bits())
        .collect();
    let source = [0x42; 32];
    let before = SourceSnapshot::new(source, 100, 1, dimensions as u32, &old).unwrap();
    let after = SourceSnapshot::new(source, 101, 1, dimensions as u32, &new).unwrap();
    let receipt = MutationReceipt {
        source_id: source,
        from_generation: 100,
        to_generation: 101,
        edits: vec![RowEdit {
            row_id: 0,
            old_bits: old.clone(),
            new_bits: new.clone(),
        }],
    };

    let warmup = 10_000usize;
    let samples = 9usize;
    let iterations = 50_000usize;
    let mut elapsed = Vec::with_capacity(samples);
    for _ in 0..warmup {
        let certificate = certify_transition(before, after, &receipt).unwrap();
        black_box(score_delta_upper(&certificate, 0, &query).unwrap());
    }
    for _ in 0..samples {
        let start = Instant::now();
        let mut checksum = 0u64;
        for _ in 0..iterations {
            let certificate = certify_transition(before, after, &receipt).unwrap();
            checksum ^= score_delta_upper(&certificate, 0, &query)
                .unwrap()
                .to_bits();
            black_box(&checksum);
        }
        elapsed.push(start.elapsed().as_nanos() as u64 / iterations as u64);
    }
    elapsed.sort_unstable();
    println!(
        "{{\"instrument\":\"in-memory transition+score-bound\",\"dimensions\":{dimensions},\"warmup\":{warmup},\"samples\":{samples},\"iterations_per_sample\":{iterations},\"ns_per_op_median\":{},\"ns_per_op_min\":{},\"ns_per_op_max\":{},\"host_specific\":true,\"includes_fixture_construction\":false}}",
        elapsed[samples / 2], elapsed[0], elapsed[samples - 1]
    );
}
