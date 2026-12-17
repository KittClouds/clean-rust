use abyss_physical_eye::{
    acquisition::{DependencyDag, coalesce},
    integrated::{exact_dot_i32, lane_dot_i32},
    placement::{Request, Workload},
};
use criterion::{Criterion, criterion_group, criterion_main};
use std::hint::black_box;
fn bench_closure(c: &mut Criterion) {
    let g = DependencyDag::new(
        (0..4096)
            .map(|i| {
                if i == 4095 {
                    vec![]
                } else {
                    vec![(i + 1) as u32]
                }
            })
            .collect(),
    )
    .unwrap();
    c.bench_function("closure_chain_4096", |b| {
        b.iter(|| black_box(g.closure(black_box(&[0])).unwrap()))
    });
}
fn bench_gap(c: &mut Criterion) {
    let blocks: Vec<u64> = (0..1024).map(|i| i * 3).collect();
    let allowed = vec![true; 3072];
    c.bench_function("gap_coalesce_1024", |b| {
        b.iter(|| black_box(coalesce(black_box(&blocks), 4096, 8192, &allowed).unwrap()))
    });
}
fn bench_dot(c: &mut Criterion) {
    let a: Vec<i32> = (0..4096).map(|i| i % 31 - 15).collect();
    let b: Vec<i32> = (0..4096).map(|i| i % 29 - 14).collect();
    c.bench_function("dot_scalar_4096", |x| {
        x.iter(|| black_box(exact_dot_i32(&a, &b).unwrap()))
    });
    c.bench_function("dot_lanes_4096", |x| {
        x.iter(|| black_box(lane_dot_i32(&a, &b).unwrap()))
    });
}
fn bench_touch(c: &mut Criterion) {
    let w = Workload {
        requests: (0..4096)
            .map(|i| Request {
                items: vec![
                    (i % 128) as u32,
                    ((i + 1) % 128) as u32,
                    ((i + 17) % 128) as u32,
                ],
                weight: 1,
            })
            .collect(),
    };
    let p = abyss_physical_eye::placement::Placement::from_order((0..128).collect(), 16).unwrap();
    c.bench_function("workload_touch_4096", |b| {
        b.iter(|| black_box(p.weighted_touches(black_box(&w))))
    });
}
criterion_group!(benches, bench_closure, bench_gap, bench_dot, bench_touch);
criterion_main!(benches);
