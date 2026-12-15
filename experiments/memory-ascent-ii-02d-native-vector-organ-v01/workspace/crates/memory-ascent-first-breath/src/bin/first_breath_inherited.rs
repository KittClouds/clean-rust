//! Runs the organ over the inherited II-02B 4,096 × 768 population and writes its measurements as
//! JSON. Exits 0 only if every configuration passes its mechanical checks.
//!
//! Usage: first-breath-inherited --work <scratch-dir> --out <receipt.json>

use std::path::PathBuf;
use std::process::ExitCode;

use memory_ascent_first_breath::inherited_probe;

fn usage() -> ExitCode {
    eprintln!("usage: first-breath-inherited --work <scratch-dir> --out <receipt.json>");
    ExitCode::from(2)
}

fn main() -> ExitCode {
    let mut args = std::env::args().skip(1);
    let mut work: Option<PathBuf> = None;
    let mut out: Option<PathBuf> = None;
    while let Some(argument) = args.next() {
        match argument.as_str() {
            "--work" => work = args.next().map(PathBuf::from),
            "--out" => out = args.next().map(PathBuf::from),
            other => {
                eprintln!("unknown argument: {other}");
                return usage();
            }
        }
    }
    let (Some(work), Some(out)) = (work, out) else {
        return usage();
    };
    let report = match inherited_probe::run(&work) {
        Ok(report) => report,
        Err(error) => {
            eprintln!("inherited probe failed: {error}");
            return ExitCode::from(1);
        }
    };
    let text = match serde_json::to_string_pretty(&report) {
        Ok(text) => text,
        Err(error) => {
            eprintln!("receipt could not be encoded: {error}");
            return ExitCode::from(1);
        }
    };
    if let Err(error) = std::fs::write(&out, text) {
        eprintln!("receipt could not be written: {error}");
        return ExitCode::from(1);
    }
    println!("wrote {}", out.display());
    if report["all_passed"] == serde_json::Value::Bool(true) {
        ExitCode::SUCCESS
    } else {
        eprintln!("one or more configurations failed; see the receipt");
        ExitCode::from(1)
    }
}
