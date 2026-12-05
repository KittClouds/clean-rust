use std::path::PathBuf;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = std::env::args().skip(1);
    let repo_root = PathBuf::from(args.next().ok_or("usage: ii-02c <repo-root> <run-id>")?);
    let run_id = args.next().ok_or("usage: ii-02c <repo-root> <run-id>")?;
    let receipt = ii02c::execute(&repo_root, &run_id)?;
    println!("status={}", receipt.status);
    println!("precision_cases={}", receipt.precision.cases.len());
    println!(
        "integrity_controls_passed={}/{}",
        receipt.integrity.controls_passed, receipt.integrity.controls_total
    );
    let parity = receipt
        .retention
        .cases
        .iter()
        .map(|case| case.searches_exactly_match_file_backed_trace)
        .sum::<usize>();
    let denominator = receipt
        .retention
        .cases
        .iter()
        .map(|case| case.searches_denominator)
        .sum::<usize>();
    println!("retention_status={}", receipt.retention.status);
    println!("retention_search_parity={parity}/{denominator}");
    Ok(())
}
