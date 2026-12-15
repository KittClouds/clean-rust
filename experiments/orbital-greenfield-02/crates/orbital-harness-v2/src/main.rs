mod bench_kernels;
mod corpus_io;
mod embed_corpus;
mod tq_census;

use std::path::PathBuf;

use anyhow::{bail, Result};

fn default_hybrid_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../phoenix-hybrid-01")
}

fn parse_arg(args: &[String], flag: &str) -> Option<String> {
    args.windows(2).find(|w| w[0] == flag).map(|w| w[1].clone())
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 2 {
        bail!("usage: orbital-harness-v2 <export-phxe1|tq-census|embed-corpus|bench-kernels>");
    }
    match args[1].as_str() {
        "export-phxe1" => {
            let out_dir = PathBuf::from(parse_arg(&args, "--out-dir").unwrap_or_else(|| "data".into()));
            corpus_io::export_all_phxe1_and_graph(&default_hybrid_dir(), &out_dir)?;
            println!("Exported H0 & H0-SCALE vectors + typed edges -> {}", out_dir.display());
        }
        "tq-census" => {
            let out_file = PathBuf::from(
                parse_arg(&args, "--out")
                    .unwrap_or_else(|| "artifacts/stream_a_tq_aperture_benchmarks.json".into()),
            );
            let res = tq_census::run_tq_census(&default_hybrid_dir())?;
            if let Some(p) = out_file.parent() {
                std::fs::create_dir_all(p)?;
            }
            std::fs::write(&out_file, serde_json::to_vec_pretty(&res)?)?;
            println!("TQ4 residual census & Stream A economics -> {}", out_file.display());
        }
        "embed-corpus" => {
            let corpus = PathBuf::from(parse_arg(&args, "--corpus").expect("--corpus required"));
            let prefix = PathBuf::from(parse_arg(&args, "--out-prefix").expect("--out-prefix required"));
            let receipt_path = PathBuf::from(parse_arg(&args, "--receipt").expect("--receipt required"));
            let rec = embed_corpus::run_embed_corpus(&corpus, &prefix)?;
            if let Some(p) = receipt_path.parent() {
                std::fs::create_dir_all(p)?;
            }
            std::fs::write(&receipt_path, serde_json::to_vec_pretty(&rec)?)?;
            println!("Embedded corpus -> {}", receipt_path.display());
        }
        "bench-kernels" => {
            let out_file = PathBuf::from(
                parse_arg(&args, "--out")
                    .unwrap_or_else(|| "artifacts/rust_v2_kernel_benchmarks.json".into()),
            );
            let res = bench_kernels::run_v2_kernel_benchmarks(&default_hybrid_dir())?;
            if let Some(p) = out_file.parent() {
                std::fs::create_dir_all(p)?;
            }
            std::fs::write(&out_file, serde_json::to_vec_pretty(&res)?)?;
            println!("V2 native kernel benchmarks -> {}", out_file.display());
        }
        other => bail!("unknown subcommand: {other}"),
    }
    Ok(())
}
