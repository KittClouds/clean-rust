use std::path::PathBuf;

use anyhow::{bail, Result};
use turboquant_r01_eq1_harness::alloc::run_allocation_census;

fn main() -> Result<()> {
    let mut args = std::env::args().skip(1);
    let manifest = args.next().map(PathBuf::from).ok_or_else(|| anyhow::anyhow!("missing fixture manifest"))?;
    let output = args.next().map(PathBuf::from).ok_or_else(|| anyhow::anyhow!("missing allocation output"))?;
    let extended = args.next().as_deref() == Some("--extended");
    if args.next().is_some() {
        bail!("unexpected extra arguments");
    }
    let count = run_allocation_census(&manifest, &output, extended)?;
    eprintln!("allocation records written: {count}");
    Ok(())
}
