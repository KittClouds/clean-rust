//! DV-EK-01 Master CLI (`dvek01_run`).

use std::env;
use std::path::{Path, PathBuf};

use discovery_virus_dv_ek_01::ek_kernel::CountingAllocator;
use discovery_virus_dv_ek_01::ek_suite::{run_ek_bench_child, run_full_ek0_through_ek6};
use discovery_virus_dv_ek_01::DV_EK01_BANK_ROOT;

#[global_allocator]
static GLOBAL_ALLOC: CountingAllocator = CountingAllocator;

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() >= 5 && args[1] == "--bench-child" {
        let seed: u64 = args[2].parse().expect("seed");
        let gen_path = PathBuf::from(&args[3]);
        let shortrun = PathBuf::from(&args[4]);
        let j = run_ek_bench_child(seed, &gen_path, &shortrun).expect("ek bench child failed");
        println!("{}", j.compact());
        return;
    }

    let exe_path = env::current_exe().expect("current_exe");
    let ws_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let bank_dir = Path::new(DV_EK01_BANK_ROOT);
    let shortrun = Path::new(r"C:\code land\clean-rust\docs\shortrun.md");

    run_full_ek0_through_ek6(&exe_path, &ws_dir, bank_dir, shortrun)
        .expect("DV-EK-01 EK0..EK6 execution failed");
    println!(
        "DV-EK-01 EK0..EK6 completed cleanly -> {}",
        ws_dir.display()
    );
}
