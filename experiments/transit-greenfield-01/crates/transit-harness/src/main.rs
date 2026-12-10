pub mod bench;
pub mod corpus_io;

use anyhow::{bail, Result};
use std::path::PathBuf;

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    let Some(cmd) = args.get(1).map(|s| s.as_str()) else {
        bail!("usage: transit-harness <export-phxe1|bench-t07> [args...]");
    };
    match cmd {
        "bench-t07" => {
            let mut gf2_data = PathBuf::from("../orbital-greenfield-02/data");
            let mut local_data = PathBuf::from("data");
            let mut out_json = PathBuf::from("artifacts/rust_transit_benchmarks.json");
            let mut i = 2usize;
            while i < args.len() {
                match args[i].as_str() {
                    "--gf2-data" => {
                        i += 1;
                        gf2_data = PathBuf::from(&args[i]);
                    }
                    "--local-data" => {
                        i += 1;
                        local_data = PathBuf::from(&args[i]);
                    }
                    "--out" => {
                        i += 1;
                        out_json = PathBuf::from(&args[i]);
                    }
                    other => bail!("unknown arg: {}", other),
                }
                i += 1;
            }
            bench::run_bench(&gf2_data, &local_data, &out_json)?;
        }
        "export-phxe1" => {
            let mut hybrid_dir = PathBuf::from("../phoenix-hybrid-01");
            let mut dataset = "h0_scale".to_string();
            let mut model_id = "bge_small_q".to_string();
            let mut out_dir = PathBuf::from("data");
            let mut i = 2usize;
            while i < args.len() {
                match args[i].as_str() {
                    "--hybrid-dir" => {
                        i += 1;
                        hybrid_dir = PathBuf::from(&args[i]);
                    }
                    "--dataset" => {
                        i += 1;
                        dataset = args[i].clone();
                    }
                    "--model-id" => {
                        i += 1;
                        model_id = args[i].clone();
                    }
                    "--out-dir" => {
                        i += 1;
                        out_dir = PathBuf::from(&args[i]);
                    }
                    other => bail!("unknown arg: {}", other),
                }
                i += 1;
            }
            let meta_path = corpus_io::export_phxe1_vectors(&hybrid_dir, &dataset, &model_id, &out_dir)?;
            println!("exported -> {}", meta_path.display());
        }
        other => bail!("unknown command: {}", other),
    }
    Ok(())
}
