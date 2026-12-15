//! Runs the standalone consumer and writes its behaviour record as JSON.
//!
//! Usage: first-breath-consumer --work <scratch-dir> --out <receipt.json>
//! Exit status is 0 only when every behaviour passes.

use std::path::PathBuf;
use std::process::ExitCode;

fn usage() -> ExitCode {
    eprintln!("usage: first-breath-consumer --work <scratch-dir> --out <receipt.json>");
    ExitCode::from(2)
}

fn main() -> ExitCode {
    let mut work: Option<PathBuf> = None;
    let mut out: Option<PathBuf> = None;
    let mut args = std::env::args().skip(1);
    while let Some(argument) = args.next() {
        match (argument.as_str(), args.next()) {
            ("--work", Some(value)) => work = Some(PathBuf::from(value)),
            ("--out", Some(value)) => out = Some(PathBuf::from(value)),
            _ => return usage(),
        }
    }
    let (Some(work), Some(out)) = (work, out) else {
        return usage();
    };
    match memory_ascent_first_breath::standalone::run(&work) {
        Ok(report) => {
            let text = match serde_json::to_string_pretty(&report) {
                Ok(text) => text,
                Err(error) => {
                    eprintln!("receipt could not be serialized: {error}");
                    return ExitCode::from(1);
                }
            };
            if let Err(error) = std::fs::write(&out, text) {
                eprintln!("receipt could not be written: {error}");
                return ExitCode::from(1);
            }
            let all_passed = report["all_passed"].as_bool().unwrap_or(false);
            println!("wrote {} all_passed={all_passed}", out.display());
            if all_passed {
                ExitCode::SUCCESS
            } else {
                ExitCode::from(1)
            }
        }
        Err(error) => {
            eprintln!("consumer failed: {error}");
            ExitCode::from(1)
        }
    }
}
