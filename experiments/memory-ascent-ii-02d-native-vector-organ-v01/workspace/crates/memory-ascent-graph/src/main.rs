use std::env;
use std::fs;
use std::path::PathBuf;

use memory_ascent_graph::exercise;

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() != 3 {
        eprintln!("usage: memory-ascent-graph <work-dir> <receipt.json>");
        std::process::exit(2);
    }
    let work = PathBuf::from(&args[1]);
    let receipt_path = PathBuf::from(&args[2]);
    let receipt = match exercise::run(&work) {
        Ok(receipt) => receipt,
        Err(error) => {
            eprintln!("exercise failed: {error}");
            std::process::exit(1);
        }
    };
    let text = serde_json::to_string_pretty(&receipt).expect("receipt serializes");
    fs::write(&receipt_path, format!("{text}\n")).expect("receipt written");
    println!("{text}");
}
