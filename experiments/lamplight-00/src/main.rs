mod agent;
mod mcp;
mod model;
mod receipt;
mod runtime;

use std::path::PathBuf;

use anyhow::Result;
use clap::{Parser, ValueEnum};

#[derive(Clone, Copy, Debug, ValueEnum)]
enum Strategy {
    /// Let LFM3 choose and sequence only the connected read-only Library tools.
    Agent,
    /// Search once with the unchanged question, then ask LFM3 to synthesize.
    Direct,
    /// Try the unchanged query, then distinctive uppercase identifiers; inspect first hit.
    Deterministic,
}

#[derive(Debug, Parser)]
#[command(
    name = "lamplight",
    about = "Local, read-only Library exploration agent"
)]
struct Args {
    /// Research question. The question and retrieved text are never written to disk.
    question: String,

    #[arg(long, value_enum, default_value = "agent")]
    strategy: Strategy,

    #[arg(
        long,
        default_value = "D:\\phoenix-models\\lamplight-00\\runtime\\llama-server.exe"
    )]
    llama_server: PathBuf,

    #[arg(
        long,
        default_value = "D:\\phoenix-models\\lamplight-00\\models\\LFM3-1.7B-Q4_K_M.gguf"
    )]
    model: PathBuf,

    #[arg(
        long,
        default_value = "C:\\code land\\clean-rust\\program-infrastructure\\kammi-v3-reader-gateway\\clients\\chatgpt\\kammi-library-reader\\server\\reader.mjs"
    )]
    reader_script: PathBuf,

    #[arg(long, default_value = "node")]
    node: String,

    #[arg(long, default_value_t = 4217)]
    port: u16,

    /// Keep CPU inference bounded; GPU layers are always set to zero in LAMP-00.
    #[arg(long, default_value_t = 6)]
    threads: usize,

    #[arg(long, default_value_t = 8)]
    max_steps: usize,

    #[arg(long, default_value = "experiments/lamplight-00/runs")]
    receipt_dir: PathBuf,
}

#[tokio::main]
async fn main() -> Result<()> {
    let args = Args::parse();
    agent::run(agent::RunConfig {
        question: args.question,
        strategy: match args.strategy {
            Strategy::Agent => agent::Strategy::Agent,
            Strategy::Direct => agent::Strategy::Direct,
            Strategy::Deterministic => agent::Strategy::Deterministic,
        },
        llama_server: args.llama_server,
        model: args.model,
        reader_script: args.reader_script,
        node: args.node,
        port: args.port,
        threads: args.threads,
        max_steps: args.max_steps,
        receipt_dir: args.receipt_dir,
    })
    .await
}
