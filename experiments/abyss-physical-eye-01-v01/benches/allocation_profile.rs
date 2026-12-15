use abyss_physical_eye::{
    acquisition::DependencyDag,
    placement::{Placement, Request, Workload},
};
#[global_allocator]
static ALLOC: dhat::Alloc = dhat::Alloc;
fn main() {
    let _profiler = dhat::Profiler::new_heap();
    let n = 4096;
    let g = DependencyDag::new(
        (0..n)
            .map(|i| {
                if i + 1 < n {
                    vec![(i + 1) as u32]
                } else {
                    vec![]
                }
            })
            .collect(),
    )
    .unwrap();
    let _ = g.closure(&[0]).unwrap();
    let w = Workload {
        requests: (0..8192)
            .map(|i| Request {
                items: vec![
                    (i % 4096) as u32,
                    ((i + 17) % 4096) as u32,
                    ((i + 91) % 4096) as u32,
                ],
                weight: 1,
            })
            .collect(),
    };
    let p = Placement::from_order((0..n as u32).collect(), 16).unwrap();
    std::hint::black_box(p.weighted_touches(&w));
}
