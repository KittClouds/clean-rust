use std::hint::black_box;
use std::time::Instant;

use greenfield_gf0_a::api::{CandidateId, CandidateMenu, ObserverAction, TerminalEvidence};
use greenfield_gf0_a::compose::{gf_c0_legacy, gf_c0_typed};

fn main() {
    let ids = [
        CandidateId(10),
        CandidateId(20),
        CandidateId(30),
        CandidateId(40),
    ];
    let menu = CandidateMenu::new(&ids).expect("benchmark menu is unique");
    let q = ObserverAction::Select(CandidateId(20));
    let n = ObserverAction::Select(CandidateId(20));
    let iterations = 1_000_000_u64;

    let start = Instant::now();
    for _ in 0..iterations {
        black_box(gf_c0_legacy(black_box(q), black_box(n), menu).unwrap());
    }
    let legacy_ns = start.elapsed().as_nanos();

    let start = Instant::now();
    for _ in 0..iterations {
        black_box(
            gf_c0_typed(
                black_box(q),
                black_box(n),
                black_box(TerminalEvidence::Unobserved),
                menu,
            )
            .unwrap(),
        );
    }
    let typed_ns = start.elapsed().as_nanos();

    println!(
        "{{\"iterations_per_path\":{iterations},\"legacy_total_ns\":{legacy_ns},\"typed_total_ns\":{typed_ns},\"legacy_ns_per_call\":{:.3},\"typed_ns_per_call\":{:.3}}}",
        legacy_ns as f64 / iterations as f64,
        typed_ns as f64 / iterations as f64
    );
}
