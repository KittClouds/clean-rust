use std::path::PathBuf;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root = std::env::args_os()
        .nth(1)
        .map(PathBuf::from)
        .unwrap_or(std::env::current_dir()?);
    let report = abyss_wild_body::workload::run(&root)?;
    let out = std::env::var_os("ABYSS_WB_REPORT")
        .map(PathBuf::from)
        .unwrap_or_else(|| root.join("results/WB-PE-01-TO-05-NATIVE-RECEIPT-V04.json"));
    std::fs::write(&out, serde_json::to_vec_pretty(&report)?)?;
    println!("{}", out.display());
    Ok(())
}
