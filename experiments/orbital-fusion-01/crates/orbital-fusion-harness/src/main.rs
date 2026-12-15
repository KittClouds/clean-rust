mod bench_stream1;
mod bench_stream3_4;
mod bench_stream5;
mod corpus_io;

use std::path::PathBuf;

use anyhow::{bail, Result};

fn fusion_root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .and_then(|p| p.parent())
        .expect("crate root")
        .to_path_buf()
}

fn default_hybrid_dir() -> PathBuf {
    fusion_root()
        .parent()
        .expect("experiments")
        .join("phoenix-hybrid-01")
}

fn parse_arg(args: &[String], flag: &str) -> Option<String> {
    args.windows(2).find(|w| w[0] == flag).map(|w| w[1].clone())
}

fn write_json(path: &PathBuf, val: &impl serde::Serialize) -> Result<()> {
    if let Some(p) = path.parent() {
        std::fs::create_dir_all(p)?;
    }
    std::fs::write(path, serde_json::to_vec_pretty(val)?)?;
    Ok(())
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 2 {
        bail!("usage: orbital-fusion-harness <stream1-bench|stream3-4-bench|stream5-bench|run-all>");
    }
    let root = fusion_root();
    let hybrid = default_hybrid_dir();
    match args[1].as_str() {
        "stream1-bench" => {
            let out_file = PathBuf::from(
                parse_arg(&args, "--out").unwrap_or_else(|| "artifacts/stream1_warped_query_results.json".into()),
            );
            let res = bench_stream1::run_stream1_benchmarks(&root, &hybrid)?;
            write_json(&out_file, &res)?;
            println!("Stream I benchmarks -> {}", out_file.display());
        }
        "stream3-4-bench" => {
            let out_file = PathBuf::from(
                parse_arg(&args, "--out").unwrap_or_else(|| "artifacts/stream3_4_anchored_aperture_results.json".into()),
            );
            let res = bench_stream3_4::run_stream3_4_benchmarks(&root, &hybrid)?;
            write_json(&out_file, &res)?;
            println!("Stream III & IV benchmarks -> {}", out_file.display());
        }
        "stream5-bench" => {
            let out_file = PathBuf::from(
                parse_arg(&args, "--out").unwrap_or_else(|| "artifacts/stream5_cooperation_results.json".into()),
            );
            let res = bench_stream5::run_stream5_benchmarks(&root, &hybrid)?;
            write_json(&out_file, &res)?;
            println!("Stream V benchmarks -> {}", out_file.display());
        }
        "run-all" => {
            let r1 = bench_stream1::run_stream1_benchmarks(&root, &hybrid)?;
            write_json(&root.join("artifacts/stream1_warped_query_results.json"), &r1)?;
            println!("Stream I done.");
            let r34 = bench_stream3_4::run_stream3_4_benchmarks(&root, &hybrid)?;
            write_json(&root.join("artifacts/stream3_4_anchored_aperture_results.json"), &r34)?;
            println!("Stream III & IV done.");
            let r5 = bench_stream5::run_stream5_benchmarks(&root, &hybrid)?;
            write_json(&root.join("artifacts/stream5_cooperation_results.json"), &r5)?;
            println!("Stream V done.");
        }
        other => bail!("unknown subcommand: {other}"),
    }
    Ok(())
}
