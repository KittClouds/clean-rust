//! Runs the First Breath three-organ exercise and writes its receipt as JSON.
//!
//! Usage: first-breath-exercise --work <scratch-dir> --out <receipt.json>

use std::path::PathBuf;
use std::process::ExitCode;

fn usage() -> ExitCode {
    eprintln!("usage: first-breath-exercise --work <scratch-dir> --out <receipt.json>");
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
    match memory_ascent_first_breath::exercise::run(&work) {
        Ok(report) => {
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
            ExitCode::SUCCESS
        }
        Err(error) => {
            eprintln!("exercise failed: {error}");
            ExitCode::from(1)
        }
    }
}
