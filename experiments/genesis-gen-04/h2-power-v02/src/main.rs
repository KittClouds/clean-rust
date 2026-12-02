mod dgp;
mod math;
mod run;

use std::path::PathBuf;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let mode = args.get(1).map(String::as_str).unwrap_or("dev");
    if mode != "dev" && mode != "qualify" {
        eprintln!("usage: gen04-h2-power-v02 [dev|qualify] [output-directory]");
        std::process::exit(2);
    }
    let out = args.get(2).map(PathBuf::from).unwrap_or_else(|| {
        PathBuf::from(if mode == "qualify" { "results/qualification" } else { "results/development" })
    });
    if let Err(error) = run::run(mode, &out) {
        eprintln!("run failed: {error}");
        std::process::exit(1);
    }
}
