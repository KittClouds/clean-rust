//! Runs one v02 fixture file and prints its output lines (LF line endings).
//! Usage: k0_fixture_run <fixture-file>. Format errors print to stderr and exit with status 2.

use std::io::Write;
use std::process::ExitCode;

fn main() -> ExitCode {
    let Some(path) = std::env::args().nth(1) else {
        eprintln!("usage: k0_fixture_run <fixture-file>");
        return ExitCode::from(2);
    };
    let text = match std::fs::read_to_string(&path) {
        Ok(t) => t,
        Err(e) => {
            eprintln!("READ_ERROR {e}");
            return ExitCode::from(2);
        }
    };
    match grimoire_k0::fixture::run_text(&text) {
        Ok(lines) => {
            let stdout = std::io::stdout();
            let mut out = stdout.lock();
            for l in lines {
                if writeln!(out, "{l}").is_err() {
                    return ExitCode::from(2);
                }
            }
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("FORMAT_ERROR line {}: {}", e.line, e.reason);
            ExitCode::from(2)
        }
    }
}
