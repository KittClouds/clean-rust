use abyss_gf05_lab::runner::run_campaign;
use std::path::PathBuf;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = std::env::args_os().skip(1);
    let root = args
        .next()
        .map(PathBuf::from)
        .unwrap_or(std::env::current_dir()?);
    let output = args
        .next()
        .map(PathBuf::from)
        .unwrap_or_else(|| root.join("results/gf05-native-fresh-v01-a005"));
    run_campaign(&root, &output)?;
    println!("GF-05 native run complete: {}", output.display());
    Ok(())
}
