//! R06 adapter for the independently frozen Arm D executable.

use anyhow::{ensure, Context, Result};
use compact_str::CompactString;
use memmap2::Mmap;
use phoenix_analysis_contract::AnalysisModelIdentity;
use phoenix_dynamic_ner::{DiscoveredSpan, EntityLabel};
use phoenix_types::TextRange;
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

const ARM: &str = "freeze01_small_hybrid_armD";
const SCHEMA: &str = "phoenix-story-boundary-shadow-v1";
const RUNNER_SHA: &str = "a16e6bfed5d9bda2518d6f7bb62438e9e791429118d76c8648a7c89876b32cfb";

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Config {
    runner: PathBuf,
    model: PathBuf,
    ort: PathBuf,
    dll_dirs: Vec<PathBuf>,
}

pub struct Backend {
    config: Config,
    schema: PathBuf,
    registry: PathBuf,
    path: std::ffi::OsString,
    // Keep verified runtime files stable for the lifetime of the bridge.
    _pins: Vec<File>,
}

#[derive(Deserialize)]
struct RunReceipt {
    arm: String,
    document_sha256: String,
    windows_total: usize,
    windows_neural: usize,
    registry_surfaces: usize,
    deterministic_rescued_window_hits: usize,
    retained_mentions: usize,
    invalid_ranges: usize,
}

#[derive(Deserialize)]
struct Row {
    document_sha256: String,
    schema_id: String,
    start: u32,
    end: u32,
    label: String,
    text: String,
    score: f32,
}

impl Backend {
    pub fn load(root: &Path) -> Result<(Self, AnalysisModelIdentity)> {
        let descriptor = fs::read(root.join("armd.json"))?;
        let config: Config = serde_json::from_slice(&descriptor)?;
        let schema = root.join("story-v1.json");
        let registry = std::env::var_os("PHOENIX_R06_RESCUE_REGISTRY")
            .map(PathBuf::from)
            .context("R06 requires the active workspace registry path")?;
        let expected = fs::read(root.join("assets.json"))?;
        let files: Vec<(PathBuf, String)> = serde_json::from_slice(&expected)?;
        ensure!(
            files.iter().any(|(p, s)| p == &config.runner && s == RUNNER_SHA)
                && files.iter().any(|(p, _)| p == &config.ort)
                && files.iter().any(|(p, _)| p == &schema),
            "R06 asset manifest omits the frozen runner, runtime, or schema"
        );
        let mut pins = Vec::with_capacity(files.len());
        for (file_path, digest) in &files {
            let file = pin(file_path)?;
            // The file is held against writes/deletes on Windows until the bridge exits.
            let bytes = unsafe { Mmap::map(&file) }?;
            ensure!(sha256(&bytes) == *digest, "R06 asset hash mismatch: {}", file_path.display());
            pins.push(file);
        }
        let paths = std::env::var_os("PATH").unwrap_or_default();
        let path = std::env::join_paths(config.dll_dirs.iter().cloned().chain(std::env::split_paths(&paths)))?;
        let identity = crate::identity::identity(
            "phoenix-dynamic-ner+FREEZE-01-SMALL-HYBRID-ARMD",
            crate::identity::config_hash(&expected),
            crate::identity::config_hash(&descriptor),
            "frozen-fast-boundary/v01;cuda;fp16-enc-fp32-head;b8;rescue;full;384/64",
        );
        Ok((Self { config, schema, registry, path, _pins: pins }, identity))
    }

    pub fn infer(&self, text: &str, registry_revision: Option<u64>) -> Result<Vec<DiscoveredSpan>> {
        let scratch = tempfile::Builder::new().prefix("phoenix-r06-").tempdir()?;
        let document = scratch.path().join("document.md");
        let registry = scratch.path().join("registry.json");
        let output = scratch.path().join("mentions.jsonl");
        let receipt = scratch.path().join("receipt.json");
        let registry_bytes = if self.registry.is_file() {
            fs::read(&self.registry)?
        } else if registry_revision == Some(0) {
            b"{\"revision\":0,\"entities\":[]}".to_vec()
        } else {
            anyhow::bail!("active workspace registry is unavailable");
        };
        let registry_header: serde_json::Value = serde_json::from_slice(&registry_bytes)?;
        let actual_revision = registry_header["revision"].as_u64().context("missing registry revision")?;
        ensure!(registry_revision.is_none_or(|revision| revision == actual_revision),
            "active registry revision changed before Arm D inference");
        fs::write(&document, text)?;
        fs::write(&registry, registry_bytes)?;
        let mut command = Command::new(&self.config.runner);
        command.args([
            "fast-census", "--arm", ARM,
            "--device", "cuda", "--precision", "fp16-enc-fp32-head",
            "--io-binding", "true", "--batch-size", "8", "--mode", "rescue",
            "--chunk-words", "384", "--overlap-words", "64",
            "--threshold", "0.5", "--warmup", "0", "--runs", "1",
        ])
        .arg("--model").arg(&self.config.model)
        .arg("--schema").arg(&self.schema)
        .arg("--document").arg(&document)
        .arg("--registry").arg(&registry)
        .arg("--output-jsonl").arg(&output)
        .arg("--receipt").arg(&receipt)
        .env("ORT_DYLIB_PATH", &self.config.ort)
        .env("PATH", &self.path)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            command.creation_flags(0x08000000);
        }
        let mut child = command.spawn().context("start frozen Arm D runner")?;
        #[cfg(windows)]
        let _job = crate::gliner25::Job::attach(&child).inspect_err(|_| {
            let _ = child.kill();
            let _ = child.wait();
        })?;
        let deadline = Instant::now() + Duration::from_secs(150);
        let status = loop {
            if let Some(status) = child.try_wait()? {
                break status;
            }
            if Instant::now() >= deadline {
                let _ = child.kill();
                let _ = child.wait();
                anyhow::bail!("frozen Arm D runner timed out");
            }
            std::thread::sleep(Duration::from_millis(25));
        };
        ensure!(status.success(), "frozen Arm D runner exited with {status}");
        ensure!(fs::metadata(&receipt)?.len() <= 256 * 1024, "oversized Arm D receipt");
        let receipt: RunReceipt = serde_json::from_slice(&fs::read(receipt)?)?;
        let expected_sha = sha256(text.as_bytes());
        ensure!(
            receipt.arm == ARM && receipt.document_sha256 == expected_sha
                && receipt.windows_neural == receipt.windows_total && receipt.invalid_ranges == 0,
            "Arm D receipt failed source identity, full coverage, or range validation"
        );
        ensure!(fs::metadata(&output)?.len() <= 64 * 1024 * 1024, "oversized Arm D response");
        let mut spans = Vec::new();
        for line in BufReader::new(File::open(output)?).lines() {
            let row: Row = serde_json::from_str(&line?)?;
            ensure!(
                row.document_sha256 == expected_sha && row.schema_id == SCHEMA
                    && row.start < row.end && !row.label.is_empty()
                    && (0.0..=1.0).contains(&row.score)
                    && text.get(row.start as usize..row.end as usize) == Some(row.text.as_str()),
                "Arm D returned an invalid source-bound mention"
            );
            let label = if row.label == "group" { "Organization" } else { crate::ner::runtime_label(&row.label) };
            spans.push(DiscoveredSpan {
                window_relative_range: TextRange { start: row.start, end: row.end },
                surface: CompactString::new(row.text),
                label: EntityLabel::new(label),
                confidence: row.score,
            });
        }
        ensure!(spans.len() == receipt.retained_mentions, "Arm D receipt count mismatch");
        eprintln!(
            "PHOENIX_R06_ARMD registry_revision={actual_revision} registry_surfaces={} windows_neural={} windows_total={} rescued={} mentions={}",
            receipt.registry_surfaces, receipt.windows_neural, receipt.windows_total,
            receipt.deterministic_rescued_window_hits, spans.len(),
        );
        Ok(spans)
    }
}

fn sha256(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

fn pin(path: &Path) -> std::io::Result<File> {
    let mut options = fs::OpenOptions::new();
    options.read(true);
    #[cfg(windows)]
    {
        use std::os::windows::fs::OpenOptionsExt;
        options.share_mode(1);
    }
    options.open(path)
}
