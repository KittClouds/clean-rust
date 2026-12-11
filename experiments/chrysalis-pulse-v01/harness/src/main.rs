//! Chrysalis Pulse measurement harness (`LEXICON-CHRYSALIS-PULSE-V01`).
//!
//! Subcommands:
//! - `cell --policy P0 --workload W0 --base 50000 --seed 1 --pass timing|verify
//!        [--dels 0.3] [--compact-min N --dead-num 1 --dead-den 2] [--out FILE]`
//! - `trace-manifest --out FILE`
//! - `controls --out FILE`
//!
//! Each `cell` invocation is one process so the driver can read its peak working set. Output
//! is JSON lines, appended to `--out` when given.

mod cell;
mod controls;
mod json;
mod keys;
mod rng;
mod trace;

use cell::{
    prepare, run_timing, run_verify, timing_record, verify_record, Compaction, Fault, Policy,
    CAMPAIGN,
};
use json::{arr, obj, s};
use std::fs::OpenOptions;
use std::io::Write;
use trace::{generate, Workload};

fn flag<'a>(args: &'a [String], name: &str) -> Option<&'a str> {
    args.iter()
        .position(|a| a == name)
        .and_then(|i| args.get(i + 1))
        .map(String::as_str)
}

fn required<'a>(args: &'a [String], name: &str) -> Result<&'a str, String> {
    flag(args, name).ok_or_else(|| format!("missing {name}"))
}

fn parse_num<T>(text: &str, name: &str) -> Result<T, String>
where
    T: std::str::FromStr,
    T::Err: std::fmt::Display,
{
    text.parse::<T>().map_err(|e| format!("{name}: {e}"))
}

fn cmd_cell(args: &[String]) -> Result<(), String> {
    let policy_id = required(args, "--policy")?;
    let mut policy = Policy::named(policy_id).ok_or_else(|| format!("unknown policy {policy_id}"))?;
    if let Some(dels) = flag(args, "--dels") {
        policy.dels = parse_num(dels, "--dels")?;
    }
    if let Some(min) = flag(args, "--compact-min") {
        policy.compaction = Some(Compaction {
            min_bytes: parse_num(min, "--compact-min")?,
            dead_num: parse_num(flag(args, "--dead-num").unwrap_or("1"), "--dead-num")?,
            dead_den: parse_num(flag(args, "--dead-den").unwrap_or("2"), "--dead-den")?,
        });
    }
    let workload_name = required(args, "--workload")?;
    let workload = Workload::parse(workload_name).ok_or_else(|| format!("unknown workload {workload_name}"))?;
    let base: u64 = parse_num(required(args, "--base")?, "--base")?;
    let seed: u64 = parse_num(required(args, "--seed")?, "--seed")?;
    let prep = prepare(workload, base, seed);
    let line = match required(args, "--pass")? {
        "timing" => {
            let out = run_timing(&policy, &prep)?;
            timing_record(&policy, &prep, &out)
        }
        "verify" => {
            let out = run_verify(&policy, &prep, Fault::None)?;
            if let Some(path) = flag(args, "--lifecycle-out") {
                let mut file = OpenOptions::new()
                    .create(true)
                    .append(true)
                    .open(path)
                    .map_err(|e| format!("{path}: {e}"))?;
                for entry in &out.lifecycle {
                    let row = json::obj(&[
                        ("campaign", json::s(CAMPAIGN)),
                        ("policy", policy.json()),
                        ("workload", json::s(prep.trace.workload.name())),
                        ("base", prep.trace.base.to_string()),
                        ("seed", prep.trace.seed.to_string()),
                        ("checkpoint", entry.clone()),
                    ]);
                    writeln!(file, "{row}").map_err(|e| e.to_string())?;
                }
            }
            verify_record(&policy, &prep, &out, Fault::None)
        }
        other => return Err(format!("unknown pass {other}")),
    };
    match flag(args, "--out") {
        Some(path) => {
            let mut file = OpenOptions::new()
                .create(true)
                .append(true)
                .open(path)
                .map_err(|e| format!("{path}: {e}"))?;
            writeln!(file, "{line}").map_err(|e| e.to_string())?;
        }
        None => println!("{line}"),
    }
    Ok(())
}

fn cmd_trace_manifest(args: &[String]) -> Result<(), String> {
    let path = required(args, "--out")?;
    let mut items = Vec::new();
    for workload in Workload::ALL {
        for base in [50_000u64, 200_000u64] {
            for seed in [1u64, 2, 3, 101, 102, 103] {
                let trace = generate(workload, base, seed);
                items.push(obj(&[
                    ("workload", s(workload.name())),
                    ("base", base.to_string()),
                    ("seed", seed.to_string()),
                    ("ops", trace.ops.len().to_string()),
                    ("universe", trace.universe().to_string()),
                    ("trace_sha256", s(&trace.sha256())),
                ]));
            }
        }
    }
    let doc = obj(&[
        ("campaign", s(CAMPAIGN)),
        ("generator", s("pulse-trace/v01")),
        ("traces", arr(&items)),
    ]);
    std::fs::write(path, doc).map_err(|e| format!("{path}: {e}"))
}

fn cmd_controls(args: &[String]) -> Result<(), String> {
    let path = required(args, "--out")?;
    let doc = controls::run_all()?;
    std::fs::write(path, doc).map_err(|e| format!("{path}: {e}"))
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let result = match args.first().map(String::as_str) {
        Some("cell") => cmd_cell(&args[1..]),
        Some("trace-manifest") => cmd_trace_manifest(&args[1..]),
        Some("controls") => cmd_controls(&args[1..]),
        _ => Err("usage: pulse-harness cell|trace-manifest|controls ...".to_string()),
    };
    if let Err(message) = result {
        eprintln!("{message}");
        std::process::exit(2);
    }
}
