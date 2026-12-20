//! Delivery Rescue 01, an exposed-development packing diagnostic.
//! Planning accepts only the original workload and a gold-free projection of
//! saved menus. It reruns neither retrieval nor the source mapper. Commit the
//! plan before invoking `score` against the original Flight receipt.
//!
//! Starting from runtime-rule greedy packing, try one insertion or one swap.
//! Utility is the union of case-folded query terms (1024 / in-menu document
//! frequency per term), plus 256 / original rank per item (one-based), plus
//! 32 per unique source/version. Integer division is intentional. Repetition
//! adds no token coverage. A changed packet buys all declared attachments at
//! exact byte cost; a no-op preserves the original two-pass greedy packet.
//!
//! Development screen: retain q07 and rescue q10 at depth 32; no per-case
//! complete-delivery losses or new false sufficiency offers versus cheap arms
//! at either depth. Timing excludes index search/JSON I/O and includes
//! feature construction in the rescue arm. Not a serving or deployment gate.
#[path = "qps_delivery_rescue/score.rs"]
mod score;
#[path = "qps_delivery_rescue/select.rs"]
mod select;

use anyhow::{ensure, Context, Result};
use serde::{de::DeserializeOwned, Serialize};
use std::ffi::OsStr;
use std::fs::File;
use std::io::{BufWriter, Read, Write};
use std::path::Path;

const FLIGHT: &str = "phoenix.qps.residual-map/v2";
const MENUS: &str = "phoenix.qps.rescue01-menus/v1";
const PLAN: &str = "phoenix.qps.rescue01-plan/v1";

fn load<T: DeserializeOwned>(path: &OsStr) -> Result<(T, String)> {
    let file =
        File::open(path).with_context(|| format!("opening {}", Path::new(path).display()))?;
    let len = file.metadata()?.len();
    ensure!((1..=512 * 1024 * 1024).contains(&len), "invalid input size");
    let mut bytes = Vec::with_capacity(len as usize);
    file.take(len + 1).read_to_end(&mut bytes)?;
    ensure!(bytes.len() as u64 == len, "input length changed");
    let value = serde_json::from_slice(&bytes).map_err(|err| {
        anyhow::anyhow!(
            "invalid JSON at {}:{} ({:?})",
            err.line(),
            err.column(),
            err.classify()
        )
    })?;
    Ok((value, blake3::hash(&bytes).to_hex().to_string()))
}

fn emit(value: &impl Serialize) -> Result<()> {
    let mut out = BufWriter::new(std::io::stdout().lock());
    serde_json::to_writer_pretty(&mut out, value)?;
    out.write_all(b"\n")?;
    out.flush()?;
    Ok(())
}

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args_os().skip(1).collect();
    match args.as_slice() {
        [verb, receipt] if verb == "project" => {
            let (input, hash) = load::<select::ProjectionInput>(receipt)?;
            emit(&select::project(input, hash)?)
        }
        [verb, workload, menus] if verb == "select" => {
            let (input, hash) = load::<select::Workload>(workload)?;
            let (menus, menus_hash) = load::<select::Menus>(menus)?;
            emit(&select::run(&input, &menus, &hash, menus_hash)?)
        }
        [verb, workload, plan, receipt] if verb == "score" => {
            let (workload, workload_hash) = load::<select::Workload>(workload)?;
            let (plan, plan_hash) = load::<select::Plan>(plan)?;
            let (gold, receipt_hash) = load::<score::Flight>(receipt)?;
            emit(&score::run(&workload, &plan, &gold, &workload_hash, plan_hash, &receipt_hash)?)
        }
        _ => anyhow::bail!("usage: qps_delivery_rescue project <flight-receipt> | select <workload> <projected-menus> | score <workload> <committed-plan> <flight-receipt>"),
    }
}
