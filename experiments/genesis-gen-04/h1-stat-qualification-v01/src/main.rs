mod dgp;
mod inference;
mod runner;

#[path = "../../h2-power-v02/src/math.rs"]
#[allow(dead_code)]
mod sebb_reference;

use std::path::PathBuf;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let mode = args.get(1).map(String::as_str).unwrap_or("smoke");
    if mode != "smoke" && mode != "qualify" {
        eprintln!("usage: gen04-h1-stat-qualification-v01 [smoke|qualify] [output-directory]");
        std::process::exit(2);
    }
    let default_out = if mode == "qualify" { "results/qualification" } else { "results/smoke" };
    let out = args.get(2).map(PathBuf::from).unwrap_or_else(|| PathBuf::from(default_out));
    if let Err(error) = runner::run(mode, &out) {
        eprintln!("run failed: {error}");
        std::process::exit(1);
    }
}
