//! `forge-producer` — Phoenix producer-protocol–compatible Forge backend.
//! SHADOW/DIAGNOSTIC USE ONLY; separately versioned; never the production
//! producer. Protocol (identical to phoenix-analysis-bridge `serve`):
//!   stdout  PHOENIX_CONTROL\tREADY\t<pid>\t<ner_load>\t<nli_load>\t<total>\t0\t0
//!   stdin   ANALYZE\t<request>\t<output>\t<structural>\t<coordinator> | SHUTDOWN
//!   stdout  PHOENIX_CONTROL\tDONE | PHOENIX_CONTROL\tERROR\t<detail> | BYE
//! Diagnostics go to stderr as metadata only (counts, ids, timings).

use anyhow::{bail, Context, Result};
use forge_core::producer::{AnalysisOutput, ProducerSession};
use phoenix_analysis_contract::{
    open_message, write_analysis_artifact_new, write_producer_coordinator_new,
    write_structural_artifact_new, PhoenixAnalysisRequestV1,
};
use std::io::{self, BufRead, Write};
use std::path::{Path, PathBuf};

fn main() -> Result<()> {
    let mut args = std::env::args_os().skip(1);
    let command = args.next().and_then(|v| v.into_string().ok()).context("missing command")?;
    match command.as_str() {
        "serve" => {
            let ner = PathBuf::from(args.next().context("missing NER model root")?);
            let nli = PathBuf::from(args.next().context("missing NLI model root")?);
            if args.next().is_some() {
                bail!("unexpected extra argument");
            }
            serve(&ner, &nli)
        }
        "version" => {
            println!("{}", forge_core::producer::PRODUCER_ID);
            Ok(())
        }
        other => bail!("unknown command {other:?}; expected serve or version"),
    }
}

fn control(line: &str) -> Result<()> {
    let mut out = io::stdout().lock();
    out.write_all(b"PHOENIX_CONTROL\t")?;
    out.write_all(line.as_bytes())?;
    out.write_all(b"\n")?;
    out.flush()?;
    Ok(())
}

fn serve(ner: &Path, nli: &Path) -> Result<()> {
    let mut session = ProducerSession::load(ner, nli).context("warm resident Forge session")?;
    control(&format!("READY\t{}\t{}\t0\t{}\t0\t0", std::process::id(), session.load_micros, session.load_micros))?;
    let stdin = io::stdin();
    let mut line = String::new();
    loop {
        line.clear();
        if stdin.lock().read_line(&mut line)? == 0 {
            break;
        }
        let fields: Vec<&str> = line.trim_end_matches(['\r', '\n']).split('\t').collect();
        match fields.as_slice() {
            ["SHUTDOWN"] => {
                control("BYE")?;
                break;
            }
            ["ANALYZE", request, output, structural, coordinator] => {
                let result = (|| -> Result<()> {
                    let (_map, _hash, request) = open_message::<PhoenixAnalysisRequestV1>(Path::new(request))
                        .context("open verified analysis request")?;
                    request.validate().map_err(anyhow::Error::msg)?;
                    let (out, diagnostics) = session.analyze(&request)?;
                    publish(&out, Path::new(output), Path::new(structural), Path::new(coordinator))?;
                    let identity = diagnostics.identity.as_ref();
                    eprintln!(
                        "FORGE_PRODUCER_RUN known={} regions={} computed={} windows_executed={} windows_avoided={} mentions={} entities={} chunks={} mention_ids_carried={} mention_ids_born={} ambiguous_regions={} ner_micros={} substrate_micros={} total_micros={}",
                        diagnostics.document_known_to_session, diagnostics.regions, diagnostics.ner.unique_computed,
                        diagnostics.ner.windows_executed, diagnostics.ner.windows_avoided,
                        out.analysis.ner.mentions.len(), out.analysis.ner.entities.len(), out.structural.chunks.len(),
                        identity.map_or(0, |r| r.mention_ids_carried), identity.map_or(out.analysis.ner.mentions.len(), |r| r.mention_ids_born),
                        identity.map_or(0, |r| r.ambiguous_regions), diagnostics.ner.elapsed_micros, diagnostics.substrate_micros,
                        diagnostics.total_micros
                    );
                    Ok(())
                })();
                match result {
                    Ok(()) => control("DONE")?,
                    Err(error) => control(&format!("ERROR\t{}", format!("{error:#}").replace(['\r', '\n', '\t'], " ")))?,
                }
            }
            _ => control("ERROR\tmalformed control command")?,
        }
    }
    Ok(())
}

fn publish(out: &AnalysisOutput, output: &Path, structural: &Path, coordinator: &Path) -> Result<()> {
    write_analysis_artifact_new(output, &out.analysis).context("seal analysis artifact")?;
    write_structural_artifact_new(structural, &out.structural).context("seal structural substrate")?;
    write_producer_coordinator_new(coordinator, &out.coordinator).context("seal producer coordinator")?;
    Ok(())
}
