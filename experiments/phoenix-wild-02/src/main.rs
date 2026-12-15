use std::path::PathBuf;

use anyhow::Result;

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    match args.get(1).map(|s| s.as_str()) {
        None | Some("run-campaign") => {
            phoenix_wild_02::campaign::run_wild02_campaign(&root)?;
            println!("WILD-02 campaign completed cleanly in {}", root.display());
            Ok(())
        }
        Some(other) => anyhow::bail!("Unknown subcommand: {other}. Use `run-campaign`."),
    }
}
