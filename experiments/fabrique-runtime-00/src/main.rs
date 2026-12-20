//! Fabrique Runtime 00 CLI (Rust twin matching Python `fabrique_runtime.py`).

use std::fs::File;
use std::io::BufWriter;
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{Context, Result, bail};
use serde::{Deserialize, Serialize};

use fabrique_runtime_00::compiler::compile_negation_and_modality;
use fabrique_runtime_00::model::{
    OutputReport, PacketDataset, RuntimeMode, WeightBundle, evaluate_episode,
};

#[derive(Serialize)]
struct CompileOut {
    raw_question: String,
    normalized_question: String,
    operator_id: String,
}

#[derive(Deserialize)]
struct CompileBatchIn {
    questions: Vec<String>,
}

fn parse_mode_arg(args: &[String]) -> Result<RuntimeMode> {
    let mut i = 0;
    while i < args.len() {
        if args[i] == "--mode" && i + 1 < args.len() {
            return args[i + 1].parse();
        }
        i += 1;
    }
    Ok(RuntimeMode::Voice)
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.is_empty() {
        bail!(
            "Usage:\n  fabrique-runtime-00 compile <question>\n  fabrique-runtime-00 compile-batch <in.json> <out.json>\n  fabrique-runtime-00 eval-packets <weights.bin> <packets.bin> <out.json> [--mode voice|hybrid_full|hybrid_checked]\n  fabrique-runtime-00 bench <weights.bin> <packets.bin> <iters> [--mode voice|hybrid_full|hybrid_checked]"
        );
    }

    match args[0].as_str() {
        "compile" => {
            let q = args.get(1).context("missing question argument")?;
            let c = compile_negation_and_modality(q);
            let out = CompileOut {
                raw_question: c.raw_question,
                normalized_question: c.normalized_question,
                operator_id: c.operator_id,
            };
            println!("{}", serde_json::to_string_pretty(&out)?);
        }
        "compile-batch" => {
            let in_p = PathBuf::from(args.get(1).context("missing in.json")?);
            let out_p = PathBuf::from(args.get(2).context("missing out.json")?);
            let inp: CompileBatchIn = serde_json::from_reader(File::open(&in_p)?)?;
            let results: Vec<CompileOut> = inp
                .questions
                .iter()
                .map(|q| {
                    let c = compile_negation_and_modality(q);
                    CompileOut {
                        raw_question: c.raw_question,
                        normalized_question: c.normalized_question,
                        operator_id: c.operator_id,
                    }
                })
                .collect();
            let w = BufWriter::new(File::create(&out_p)?);
            serde_json::to_writer(w, &results)?;
            println!("compiled {} questions", results.len());
        }
        "eval-packets" => {
            let w_p = PathBuf::from(args.get(1).context("missing weights.bin")?);
            let p_p = PathBuf::from(args.get(2).context("missing packets.bin")?);
            let o_p = PathBuf::from(args.get(3).context("missing out.json")?);
            let mode = parse_mode_arg(&args[4..])?;

            let bundle = WeightBundle::load(&w_p)?;
            let ds = PacketDataset::load(&p_p)?;
            let t0 = Instant::now();
            let mut ep_results = Vec::with_capacity(ds.episodes.len());
            let mut n_premises = 0usize;
            for ep in &ds.episodes {
                n_premises += ep.premises.len();
                ep_results.push(evaluate_episode(&bundle, ep, mode)?);
            }
            let elapsed = t0.elapsed().as_secs_f64();

            let rep = OutputReport {
                abi_version: "FABRIQUE_RUNTIME_00_RECEIPT_V1".to_string(),
                runtime_impl: "rust".to_string(),
                mode: mode.as_str().to_string(),
                n_episodes: ep_results.len(),
                n_premises,
                inference_seconds: elapsed,
                episodes: ep_results,
            };
            let w = BufWriter::new(File::create(&o_p)?);
            serde_json::to_writer_pretty(w, &rep)?;
            println!(
                "rust eval-packets OK mode={} eps={} prem={} sec={:.4} ms_per_prem={:.4}",
                mode.as_str(),
                rep.n_episodes,
                rep.n_premises,
                elapsed,
                1000.0 * elapsed / (n_premises.max(1) as f64)
            );
        }
        "bench" => {
            let w_p = PathBuf::from(args.get(1).context("missing weights.bin")?);
            let p_p = PathBuf::from(args.get(2).context("missing packets.bin")?);
            let iters: usize = args.get(3).context("missing iters")?.parse()?;
            let mode = parse_mode_arg(&args[4..])?;

            let bundle = WeightBundle::load(&w_p)?;
            let ds = PacketDataset::load(&p_p)?;
            let n_prem: usize = ds.episodes.iter().map(|e| e.premises.len()).sum();

            // Warmup pass
            for ep in &ds.episodes {
                let _ = evaluate_episode(&bundle, ep, mode)?;
            }

            let t0 = Instant::now();
            let mut acc_dec = 0usize;
            for _ in 0..iters {
                for ep in &ds.episodes {
                    let res = evaluate_episode(&bundle, ep, mode)?;
                    acc_dec += res.decision_id;
                }
            }
            let elapsed = t0.elapsed().as_secs_f64();
            let total_prem = n_prem * iters;
            let total_ep = ds.episodes.len() * iters;
            println!(
                "{{\"runtime\":\"rust\",\"mode\":\"{}\",\"iters\":{},\"episodes\":{},\"premises\":{},\"seconds\":{:.6},\"ms_per_premise\":{:.6},\"ms_per_episode\":{:.6},\"checksum\":{}}}",
                mode.as_str(),
                iters,
                total_ep,
                total_prem,
                elapsed,
                1000.0 * elapsed / (total_prem.max(1) as f64),
                1000.0 * elapsed / (total_ep.max(1) as f64),
                acc_dec
            );
        }
        other => bail!("Unknown subcommand {:?}", other),
    }
    Ok(())
}
