mod bench;
mod corpus_io;
mod observatory_embed;
mod rescue;

use std::path::PathBuf;

use anyhow::{bail, Result};
use corpus_io::load_phxe1_dataset;
use serde::Serialize;

#[derive(Serialize)]
struct ExportMeta<'a> {
    dataset: &'a str,
    model_id: &'a str,
    dim: usize,
    span_count: usize,
    query_count: usize,
    spans_bin: String,
    queries_bin: String,
}

fn opt_val(args: &[String], flag: &str) -> Option<String> {
    args.iter().position(|a| a == flag).and_then(|i| args.get(i + 1)).cloned()
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    let sub = args.get(1).map(String::as_str).unwrap_or("help");
    let hybrid_dir = PathBuf::from(
        opt_val(&args, "--hybrid-dir")
            .unwrap_or_else(|| r"C:\code land\clean-rust\experiments\phoenix-hybrid-01".into()),
    );

    match sub {
        "rescue-replay" => {
            let out = PathBuf::from(
                opt_val(&args, "--out")
                    .unwrap_or_else(|| "artifacts/historical_hopf_rescue.json".into()),
            );
            if let Some(p) = out.parent() {
                std::fs::create_dir_all(p)?;
            }
            let rep = rescue::run_historical_rescue(&hybrid_dir)?;
            std::fs::write(&out, serde_json::to_string_pretty(&rep)?)?;
            println!(
                "Rescue replay complete: {} cone rows, {} ablation rows -> {}",
                rep.cone_reconciliation.len(),
                rep.ablation_results.len(),
                out.display()
            );
        }
        "export-phxe1" => {
            let out_dir = PathBuf::from(opt_val(&args, "--out-dir").unwrap_or_else(|| "data".into()));
            std::fs::create_dir_all(&out_dir)?;
            let mut exports = Vec::new();
            for ds_name in ["h0", "h0_scale"] {
                for model_id in ["gemma300_q4", "jina_v5_nano_q4f16"] {
                    let ds = load_phxe1_dataset(&hybrid_dir, ds_name, model_id)?;
                    let sp_bin = out_dir.join(format!("{ds_name}_{model_id}.spans.f32.bin"));
                    let q_bin = out_dir.join(format!("{ds_name}_{model_id}.queries.f32.bin"));
                    std::fs::write(&sp_bin, bytemuck::cast_slice(&ds.span_vecs_flat))?;
                    let mut q_flat = Vec::with_capacity(ds.queries.len() * ds.dim);
                    for q in &ds.queries {
                        q_flat.extend_from_slice(&ds.query_vecs[&q.id]);
                    }
                    std::fs::write(&q_bin, bytemuck::cast_slice(&q_flat))?;
                    let meta_path = out_dir.join(format!("{ds_name}_{model_id}.meta.json"));
                    let adj_vec: Vec<(usize, Vec<usize>)> = ds.adj.iter().map(|(&k, v)| (k, v.clone())).collect();
                    std::fs::write(
                        &meta_path,
                        serde_json::to_string(&serde_json::json!({
                            "dataset": ds_name,
                            "model_id": model_id,
                            "dim": ds.dim,
                            "spans": ds.spans,
                            "queries": ds.queries,
                            "adj": adj_vec,
                        }))?,
                    )?;
                    exports.push(ExportMeta {
                        dataset: ds_name,
                        model_id,
                        dim: ds.dim,
                        span_count: ds.spans.len(),
                        query_count: ds.queries.len(),
                        spans_bin: sp_bin.display().to_string(),
                        queries_bin: q_bin.display().to_string(),
                    });
                }
            }
            println!(
                "Exported {} phxe1 datasets into {}",
                exports.len(),
                out_dir.display()
            );
        }
        "embed-observatory" => {
            let corpus = PathBuf::from(
                opt_val(&args, "--corpus").unwrap_or_else(|| "data/observatory_corpus.json".into()),
            );
            let out_dir = PathBuf::from(opt_val(&args, "--out-dir").unwrap_or_else(|| "data".into()));
            let out_receipt = PathBuf::from(
                opt_val(&args, "--receipt")
                    .unwrap_or_else(|| "artifacts/observatory_embed_receipt.json".into()),
            );
            if let Some(p) = out_receipt.parent() {
                std::fs::create_dir_all(p)?;
            }
            let rec = observatory_embed::run_embed_observatory(&corpus, &out_dir)?;
            std::fs::write(&out_receipt, serde_json::to_string_pretty(&rec)?)?;
            println!(
                "Embedded {} items + {} queries -> {}",
                rec.item_count,
                rec.query_count,
                out_receipt.display()
            );
        }
        "bench-kernels" => {
            let out = PathBuf::from(
                opt_val(&args, "--out")
                    .unwrap_or_else(|| "artifacts/rust_kernel_benchmarks.json".into()),
            );
            if let Some(p) = out.parent() {
                std::fs::create_dir_all(p)?;
            }
            let rep = bench::run_kernel_benchmarks(&hybrid_dir)?;
            std::fs::write(&out, serde_json::to_string_pretty(&rep)?)?;
            println!("Rust kernel benchmarks written -> {}", out.display());
        }
        _ => bail!("usage: orbital-harness <rescue-replay|export-phxe1|embed-observatory|bench-kernels>"),
    }
    Ok(())
}
