//! Offline, read-only workspace recall comparison. Receipts go to stdout.
#[path = "qps_residual_map/input.rs"]
mod input;
#[path = "qps_residual_map/measure.rs"]
mod measure;

use std::fs::File;
use std::io::{BufWriter, Read, Write};
use std::path::Path;

use anyhow::{ensure, Context, Result};
use serde::de::DeserializeOwned;

fn load<T: DeserializeOwned>(path: &Path) -> Result<(T, String)> {
    let file = File::open(path).with_context(|| format!("opening {}", path.display()))?;
    let len = file.metadata()?.len();
    ensure!(len > 0 && len <= 512 * 1024 * 1024, "invalid input size");
    let mut bytes = Vec::with_capacity(len as usize);
    file.take(len + 1).read_to_end(&mut bytes)?;
    ensure!(bytes.len() as u64 == len, "input length changed");
    let value = serde_json::from_slice(&bytes).map_err(|err| {
        anyhow::anyhow!(
            "invalid input at {}:{} ({:?})",
            err.line(),
            err.column(),
            err.classify()
        )
    })?;
    Ok((value, blake3::hash(&bytes).to_hex().to_string()))
}

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args_os().skip(1).collect();
    ensure!(
        args.len() == 2,
        "usage: qps_residual_map <workspace-snapshot.json> <witnesses.json>"
    );
    let (workload, workload_hash) = load::<input::Workload>(Path::new(&args[0]))?;
    let (witnesses, witness_hash) = load::<input::Witnesses>(Path::new(&args[1]))?;
    let receipt = measure::evaluate(&workload, &witnesses, workload_hash, witness_hash)?;
    let mut output = BufWriter::new(std::io::stdout().lock());
    serde_json::to_writer_pretty(&mut output, &receipt)?;
    output.write_all(b"\n")?;
    output.flush()?;
    Ok(())
}
