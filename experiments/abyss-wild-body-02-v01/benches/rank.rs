use abyss_wild_body_02::{query_slice, rank_rows, Corpus, ReadMap};
use criterion::{black_box, criterion_group, criterion_main, Criterion};
use std::path::PathBuf;

fn rank_scan(c: &mut Criterion) {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let corpus = Corpus::load(&root).expect("admitted corpus");
    let map = ReadMap::open(
        &root.join("data/admission-bundle-v01/vectors/w1_query_vectors_f32.bin"),
        1 << 20,
    )
    .expect("query vectors");
    let q = query_slice(map.bytes(), corpus.dimension, 0).expect("query 0");
    let rows: Vec<usize> = (0..corpus.objects.len()).collect();
    c.bench_function("exact_f64_scan_865x768", |b| {
        b.iter(|| rank_rows(black_box(&corpus), black_box(q), black_box(&rows), 10).unwrap())
    });
}
criterion_group!(benches, rank_scan);
criterion_main!(benches);
