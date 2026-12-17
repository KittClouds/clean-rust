//! Rescue 02: a target-blind probe, not a serving selector.
//!
//! Replay the saved BM25F packet. An insertion or one-for-one swap can only
//! preserve every query anchor and requested anchor-role pair it covers and
//! add at least one new requested pair. Maximize added pairs, then prefer
//! the earlier BM25F insertion, then lower bytes, then stable menu order.
//! Duplicate evidence for a pair does not count twice. Ignore unavailable
//! roles rather than guessing. Charge all attachments on changed packets.
//! No learned weights, gold-dependent tuning, retrieval, or wider search.
//!
//! Development screen: complete q10 and retain q04/q07 at depth 32, lose no
//! BM25F-complete cases and add no false sufficiency offers at either depth.
//! Even a pass would warrant only a separately authorized fresh comparison.

#[path = "qps_delivery_rescue02/probe.rs"]
mod probe;
#[path = "qps_delivery_rescue02/receipt.rs"]
mod receipt;
#[path = "qps_delivery_rescue02/signal.rs"]
mod signal;

use anyhow::{bail, ensure, Context, Result};
use serde::{de::DeserializeOwned, Serialize};
use std::{
    ffi::OsStr,
    fs::File,
    io::{BufWriter, Read, Write},
    path::Path,
};

const FLIGHT: &str = "phoenix.qps.residual-map/v2";
const WORKLOAD: &str = "phoenix.qps.residual-workload/v1";
const MENUS: &str = "phoenix.qps.rescue02-menus/v1";
const PLAN: &str = "phoenix.qps.rescue02-plan/v1";
const DEPTHS: [usize; 2] = [24, 32];
const ITEMS: usize = 24;
const BYTES: usize = 32_768;

fn load<T: DeserializeOwned>(path: &OsStr) -> Result<(T, String)> {
    let file =
        File::open(path).with_context(|| format!("opening {}", Path::new(path).display()))?;
    let len = file.metadata()?.len();
    ensure!(
        (1..=512 * 1024 * 1024).contains(&len),
        "input size outside permitted range"
    );
    // Inputs are small immutable snapshots in this private tool. Owned bytes
    // avoid unsafe mmap assumptions about a file that another process can edit.
    let mut bytes = Vec::with_capacity(len as usize);
    file.take(len + 1).read_to_end(&mut bytes)?;
    ensure!(bytes.len() as u64 == len, "input length changed");
    let parsed = serde_json::from_slice(&bytes).map_err(|e| {
        anyhow::anyhow!(
            "invalid JSON at {}:{} ({:?})",
            e.line(),
            e.column(),
            e.classify()
        )
    })?;
    Ok((parsed, blake3::hash(&bytes).to_hex().to_string()))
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
        [verb, flight] if verb == "project" => {
            let (raw, hash) = load::<receipt::Flight<receipt::Blind>>(flight)?;
            emit(&receipt::project(raw, hash)?)
        }
        [verb, workload, menus] if verb == "probe" => {
            let (w, work_hash) = load::<probe::Workload>(workload)?;
            let (m, menus_hash) = load::<receipt::Menus>(menus)?;
            emit(&probe::run(&w, &m, work_hash, menus_hash)?)
        }
        [verb, workload, flight, plan] if verb == "score" => {
            let (w, work_hash) = load::<probe::Workload>(workload)?;
            let (f, flight_hash) = load::<receipt::Flight<receipt::Gold>>(flight)?;
            let (p, plan_hash) = load::<probe::Plan>(plan)?;
            emit(&receipt::score(&w, &f, &p, &work_hash, &flight_hash, plan_hash)?)
        }
        _ => bail!("usage: qps_delivery_rescue02 project <flight> | probe <workload> <menus> | score <workload> <flight> <committed-plan>"),
    }
}
