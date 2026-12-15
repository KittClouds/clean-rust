use std::path::PathBuf;

use orraea_arena::living_mind_tours::run_living_mind_arena;

fn opt_val(args: &[String], flag: &str) -> Option<String> {
    args.iter()
        .position(|a| a == flag)
        .and_then(|i| args.get(i + 1))
        .cloned()
}

fn main() -> Result<(), String> {
    let args: Vec<String> = std::env::args().collect();
    let out_path = PathBuf::from(
        opt_val(&args, "--out")
            .unwrap_or_else(|| "docs/ORRAEA-III-INTEGRATED-TOURS-RECEIPT.json".into()),
    );
    eprintln!("[orraea_living_mind_arena] Running Section 42 scenarios A..K and Section 43 workloads...");
    let receipt = run_living_mind_arena(&out_path)?;
    println!(
        "Living Mind Arena: all_passed={} scenarios={}/{} workloads={}/{} external_model_calls={} total_elapsed_ms={:.2} out={}",
        receipt.all_passed,
        receipt.scenarios.iter().filter(|s| s.passed).count(),
        receipt.scenarios.len(),
        receipt.focused_workloads.iter().filter(|w| w.passed).count(),
        receipt.focused_workloads.len(),
        receipt.computational_economics.external_model_calls,
        receipt.total_elapsed_ms,
        out_path.display()
    );
    if !receipt.all_passed {
        return Err("one or more Living Mind scenarios or focused workloads failed".into());
    }
    Ok(())
}
