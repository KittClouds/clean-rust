use std::path::PathBuf;

use anyhow::Result;

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    match args.first().map(|s| s.as_str()) {
        None | Some("run-campaign") => {
            phoenix_wild_01::campaign::run_full_campaign(&root)?;
            println!(
                "Phoenix WILD-01 campaign complete. Artifacts written under {}",
                root.display()
            );
        }
        Some(other) => {
            anyhow::bail!("Unknown command {:?}; expected `run-campaign`", other);
        }
    }
    Ok(())
}
