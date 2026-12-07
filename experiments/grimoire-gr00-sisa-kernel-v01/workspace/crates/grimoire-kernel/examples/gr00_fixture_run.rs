//! Runs a GR-00 fixture file and prints one line per output record.
//! Usage: `cargo run --offline -q --example gr00_fixture_run -- <fixture-file>`

use grimoire_kernel::fixture::run_text;

fn main() {
    let Some(path) = std::env::args().nth(1) else {
        eprintln!("usage: gr00_fixture_run <fixture-file>");
        std::process::exit(2);
    };
    let text = match std::fs::read_to_string(&path) {
        Ok(text) => text,
        Err(e) => {
            eprintln!("read error: {e}");
            std::process::exit(2);
        }
    };
    match run_text(&text) {
        Ok(lines) => {
            for line in lines {
                println!("{line}");
            }
        }
        Err(e) => {
            eprintln!("FORMAT_ERROR line {}: {}", e.line, e.reason);
            std::process::exit(2);
        }
    }
}
