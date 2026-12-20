//! Envelope probe for the native numerical organ. Writes its measurements as JSON.
//!
//! Usage: first-breath-scale --work <scratch-dir> --out <result.json>
//!        [--rows 4096] [--dim 768] [--bits 4] [--retention exact|compressed] [--queries 40]

use std::path::PathBuf;
use std::process::ExitCode;

use memory_ascent_vector::Retention;

fn usage() -> ExitCode {
    eprintln!(
        "usage: first-breath-scale --work <scratch-dir> --out <result.json> [--rows N] [--dim D] [--bits B] [--retention exact|compressed] [--queries Q]"
    );
    ExitCode::from(2)
}

fn main() -> ExitCode {
    let mut work: Option<PathBuf> = None;
    let mut out: Option<PathBuf> = None;
    let mut rows = 4096_usize;
    let mut dim = 768_u32;
    let mut bits = 4_u8;
    let mut retention = Retention::ExactBacked;
    let mut queries = 40_usize;
    let mut args = std::env::args().skip(1);
    while let Some(argument) = args.next() {
        let value = args.next();
        match (argument.as_str(), value) {
            ("--work", Some(value)) => work = Some(PathBuf::from(value)),
            ("--out", Some(value)) => out = Some(PathBuf::from(value)),
            ("--rows", Some(value)) => match value.parse() {
                Ok(parsed) => rows = parsed,
                Err(_) => return usage(),
            },
            ("--dim", Some(value)) => match value.parse() {
                Ok(parsed) => dim = parsed,
                Err(_) => return usage(),
            },
            ("--bits", Some(value)) => match value.parse() {
                Ok(parsed) => bits = parsed,
                Err(_) => return usage(),
            },
            ("--retention", Some(value)) => {
                retention = match value.as_str() {
                    "exact" => Retention::ExactBacked,
                    "compressed" => Retention::CompressedOnly,
                    _ => return usage(),
                }
            }
            ("--queries", Some(value)) => match value.parse() {
                Ok(parsed) => queries = parsed,
                Err(_) => return usage(),
            },
            _ => return usage(),
        }
    }
    let (Some(work), Some(out)) = (work, out) else {
        return usage();
    };
    match memory_ascent_first_breath::scale::run(&work, rows, dim, bits, retention, queries) {
        Ok(report) => match serde_json::to_string_pretty(&report)
            .map_err(|error| error.to_string())
            .and_then(|text| std::fs::write(&out, text).map_err(|error| error.to_string()))
        {
            Ok(()) => {
                println!("wrote {}", out.display());
                ExitCode::SUCCESS
            }
            Err(error) => {
                eprintln!("result could not be written: {error}");
                ExitCode::from(1)
            }
        },
        Err(error) => {
            eprintln!("probe failed: {error}");
            ExitCode::from(1)
        }
    }
}
