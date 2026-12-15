//! Enoch-only B06 cache identity diagnostic.
//!
//! This deliberately benchmarks only a transient, metadata-only generation
//! manifest. It proves deterministic cache-key reuse/invalidation and lookup
//! cost; it does not claim parsed-payload reuse or persistent refresh support.

use anyhow::{ensure, Context, Result};
use serde::Serialize;
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{
    collections::HashMap,
    fs::{self, File, OpenOptions},
    io::{BufReader, Read, Write},
    path::{Path, PathBuf},
    time::Instant,
};

const SOURCE_BYTES: u64 = 329_220;
const SOURCE_SHA256: &str = "1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df";
const B08_RECEIPT_SHA256: &str = "63acac4499ccad29ff32d7b91255a70512b9c328680f8c59547fd537889c3dda";
const B05_RECEIPT_SHA256: &str = "7fb3341b7688b1c24938c99d6ce464d378450cea7740dda98e3951c549414111";
const LOOKUP_ROUNDS: usize = 200_000;

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
struct StageKeys {
    structure: String,
    qps: String,
    ner: String,
    graph: String,
    generation: String,
}

#[derive(Serialize)]
struct StageEntry {
    stage: &'static str,
    cache_key_blake3: String,
    output_fingerprint_blake3: String,
}

fn main() -> Result<()> {
    let args: Vec<PathBuf> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    ensure!(
        args.len() == 5,
        "usage: bench-enoch-refresh-identity-b06 SOURCE B08_RECEIPT B05_RECEIPT GRAPH_CRATE_ROOT OUTPUT_JSON"
    );
    if let Err(error) = run(&args) {
        let _ = write_failure_receipt(&args[4], &format!("{error:#}"));
        return Err(error);
    }
    Ok(())
}

fn run(args: &[PathBuf]) -> Result<()> {
    let source_path = &args[0];
    let b08_path = &args[1];
    let b05_path = &args[2];
    let graph_root = &args[3];
    let output_path = &args[4];

    let source_started = Instant::now();
    let (source_bytes, source_sha256) = hash_source_once(source_path)?;
    let source_read_hash_micros = elapsed_micros(source_started);
    ensure!(
        source_bytes == SOURCE_BYTES,
        "Complete Enoch byte count changed"
    );
    ensure!(
        source_sha256 == SOURCE_SHA256,
        "Complete Enoch SHA-256 changed"
    );

    let b08_bytes = fs::read(b08_path).context("read frozen B08 receipt")?;
    ensure!(
        sha256(&b08_bytes) == B08_RECEIPT_SHA256,
        "frozen B08 receipt changed"
    );
    let b08: Value = serde_json::from_slice(&b08_bytes)?;
    ensure!(b08["status"] == "PASS", "B08 receipt is not PASS");
    ensure!(
        b08["source"]["sha256"] == source_sha256,
        "B08 source identity differs from the selected Enoch file"
    );

    let b05_bytes = fs::read(b05_path).context("read B05 convergence receipt")?;
    ensure!(
        sha256(&b05_bytes) == B05_RECEIPT_SHA256,
        "frozen B05 receipt changed"
    );
    let b05: Value = serde_json::from_slice(&b05_bytes)?;
    ensure!(b05["status"] == "PASS", "B05 receipt is not PASS");
    ensure!(
        b05["source"]["sha256"] == source_sha256,
        "B05 source identity differs from the selected Enoch file"
    );
    ensure!(
        b05["protocol"]["all_runs_exact_graph_parity"] == true
            && b05["protocol"]["exact_b08_ner_parity"] == true
            && b05["protocol"]["exact_b08_qps_parity"] == true,
        "B05 convergence receipt failed frozen parity checks"
    );

    let parser_hash = value_string(&b08, &["build", "parser_source_sha256"])?;
    let chunker_hash = value_string(&b08, &["build", "phoenix_chunker_source_sha256"])?;
    let qps_hash = value_string(&b08, &["build", "experiment_ascii_qps_source_sha256"])?;
    let qps_config = value_string(&b08, &["pipeline", "qps_tokenizer"])?;
    let model_revision = value_string(&b08, &["model", "revision"])?;
    let model_asset_hash = value_string(&b08, &["model", "asset_manifest_sha256"])?;
    let gliner_revision = value_string(&b08, &["model", "gliner25_rs_revision"])?;
    let ort_hash = value_string(&b08, &["model", "onnxruntime", "sha256"])?;
    let ner_config = format!(
        "labels={};threshold={};window_words={};overlap_words={};device={};precision={};threads={}",
        serde_json::to_string(&b08["pipeline"]["ner_labels"])?,
        b08["pipeline"]["ner_threshold"],
        b08["pipeline"]["ner_chunk_words"],
        b08["pipeline"]["ner_overlap_words"],
        b08["model"]["device"],
        b08["model"]["precision"],
        b08["model"]["threads"],
    );
    let structural_config = format!(
        "chunk_bytes={};overlap_bytes={}",
        b08["pipeline"]["structural_chunk_bytes"], b08["pipeline"]["structural_overlap_bytes"]
    );
    let graph_source_hash = hash_graph_source_tree(graph_root)?;
    let graph_config =
        "scope=note;mention_policy=unlinked-evidence;chunk_link=fully-contained-only";
    let source_revision_key = stage_key("source_revision", &["enoch:complete", &source_sha256]);
    let keys = build_keys(
        &source_revision_key,
        parser_hash,
        chunker_hash,
        &structural_config,
        qps_hash,
        qps_config,
        model_revision,
        model_asset_hash,
        gliner_revision,
        ort_hash,
        &ner_config,
        &graph_source_hash,
        graph_config,
    );

    let structure_fingerprint = value_string(
        &b08,
        &["protocol", "warmup", "structural_fingerprint_blake3"],
    )?
    .to_owned();
    let qps_fingerprint =
        value_string(&b08, &["protocol", "warmup", "qps_fingerprint_blake3"])?.to_owned();
    let ner_fingerprint =
        value_string(&b08, &["protocol", "warmup", "ner_fingerprint_blake3"])?.to_owned();
    let graph_fingerprint = value_string(
        &b05,
        &["protocol", "graph_warmup", "graph_fingerprint_blake3"],
    )?
    .to_owned();
    let generation_fingerprint = generation_output_fingerprint(&[
        &structure_fingerprint,
        &qps_fingerprint,
        &ner_fingerprint,
        &graph_fingerprint,
    ]);
    let entries = [
        StageEntry {
            stage: "structure",
            cache_key_blake3: keys.structure.clone(),
            output_fingerprint_blake3: structure_fingerprint.clone(),
        },
        StageEntry {
            stage: "qps",
            cache_key_blake3: keys.qps.clone(),
            output_fingerprint_blake3: qps_fingerprint.clone(),
        },
        StageEntry {
            stage: "ner",
            cache_key_blake3: keys.ner.clone(),
            output_fingerprint_blake3: ner_fingerprint.clone(),
        },
        StageEntry {
            stage: "graph",
            cache_key_blake3: keys.graph.clone(),
            output_fingerprint_blake3: graph_fingerprint.clone(),
        },
        StageEntry {
            stage: "generation",
            cache_key_blake3: keys.generation.clone(),
            output_fingerprint_blake3: generation_fingerprint.clone(),
        },
    ];

    // This map intentionally contains only fingerprints, never payloads.
    let metadata_cache: HashMap<&str, &str> = entries
        .iter()
        .map(|entry| {
            (
                entry.cache_key_blake3.as_str(),
                entry.output_fingerprint_blake3.as_str(),
            )
        })
        .collect();
    let stage_keys = [
        keys.structure.as_str(),
        keys.qps.as_str(),
        keys.ner.as_str(),
        keys.graph.as_str(),
        keys.generation.as_str(),
    ];
    let unchanged_started = Instant::now();
    let mut exact_metadata_hits = 0_u64;
    for _ in 0..LOOKUP_ROUNDS {
        for key in stage_keys {
            let fingerprint = metadata_cache
                .get(key)
                .context("unchanged stage key missed metadata cache")?;
            std::hint::black_box(fingerprint);
            exact_metadata_hits += 1;
        }
    }
    let unchanged_lookup_micros = elapsed_micros(unchanged_started);
    ensure!(
        exact_metadata_hits == (LOOKUP_ROUNDS * stage_keys.len()) as u64,
        "not every unchanged stage lookup hit"
    );

    let changed_chunk_keys = build_keys(
        &source_revision_key,
        parser_hash,
        chunker_hash,
        "chunk_bytes=501;overlap_bytes=100",
        qps_hash,
        qps_config,
        model_revision,
        model_asset_hash,
        gliner_revision,
        ort_hash,
        &ner_config,
        &graph_source_hash,
        graph_config,
    );
    ensure!(
        changed_chunk_keys.structure != keys.structure
            && changed_chunk_keys.graph != keys.graph
            && changed_chunk_keys.generation != keys.generation
            && changed_chunk_keys.qps == keys.qps
            && changed_chunk_keys.ner == keys.ner,
        "chunking configuration invalidation closure is incorrect"
    );
    let changed_ner_keys = build_keys(
        &source_revision_key,
        parser_hash,
        chunker_hash,
        &structural_config,
        qps_hash,
        qps_config,
        model_revision,
        model_asset_hash,
        gliner_revision,
        ort_hash,
        "threshold=synthetic-change",
        &graph_source_hash,
        graph_config,
    );
    ensure!(
        changed_ner_keys.ner != keys.ner
            && changed_ner_keys.graph != keys.graph
            && changed_ner_keys.generation != keys.generation
            && changed_ner_keys.structure == keys.structure
            && changed_ner_keys.qps == keys.qps,
        "NER configuration invalidation closure is incorrect"
    );

    let receipt = serde_json::json!({
        "schema": "phoenix_forge_enoch_refresh_identity_b06_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_B06_REFRESH_IDENTITY_DIAGNOSTIC",
        "status": "PASS",
        "claim_scope": "metadata-only cache-key, invalidation, and lookup diagnostic; not a payload-reuse or persistent-refresh qualification",
        "source": {
            "logical_source_id": "enoch:complete",
            "basename": source_path.file_name().and_then(|name| name.to_str()),
            "bytes": source_bytes,
            "sha256": source_sha256,
            "revision_identity_sha256": source_sha256,
            "read_count": 1,
            "parsed_or_retained": false
        },
        "baselines": {
            "b08_receipt_sha256": B08_RECEIPT_SHA256,
            "b05_receipt_sha256": B05_RECEIPT_SHA256,
            "b08_generation_fingerprint_blake3": value_string(&b08, &["protocol", "warmup", "generation_fingerprint_blake3"])?,
            "forge_generation_fingerprint_blake3": generation_fingerprint
        },
        "dependency_identity": {
            "parser_sha256": parser_hash,
            "chunker_sha256": chunker_hash,
            "qps_sha256": qps_hash,
            "graph_source_tree_blake3": graph_source_hash,
            "model_revision": model_revision,
            "model_asset_manifest_sha256": model_asset_hash,
            "gliner_revision": gliner_revision,
            "onnxruntime_sha256": ort_hash,
            "structural_config": structural_config,
            "qps_config": qps_config,
            "ner_config": ner_config,
            "graph_config": graph_config
        },
        "stage_manifest": entries,
        "invalidation_checks": {
            "chunker_change_invalidates": ["structure", "graph", "generation"],
            "chunker_change_preserves": ["qps", "ner"],
            "ner_change_invalidates": ["ner", "graph", "generation"],
            "ner_change_preserves": ["structure", "qps"],
            "passed": true
        },
        "protocol": {
            "source_read_and_hash_micros": source_read_hash_micros,
            "unchanged_manifest_lookup_rounds": LOOKUP_ROUNDS,
            "stages_per_round": stage_keys.len(),
            "exact_metadata_hits": exact_metadata_hits,
            "unchanged_lookup_total_micros": unchanged_lookup_micros,
            "unchanged_lookup_micros_per_round": unchanged_lookup_micros as f64 / LOOKUP_ROUNDS as f64,
            "payload_reuse_proven": false,
            "persistent_cache_used": false,
            "authorization_gate_modeled": false
        },
        "retention": {
            "source_text_persisted": false,
            "parsed_document_data_persisted": false,
            "stage_payloads_persisted": false,
            "cache_payloads_persisted": false,
            "receipt_contains_only_metadata_fingerprints_and_timings": true
        },
        "limitations": [
            "The measured cache contains fingerprints only; parsed or compiled payload reuse is not exercised.",
            "Caller authorization must be rechecked before any real cache payload is reused; this diagnostic does not model permissions.",
            "B08 provides the pre-graph generation fingerprint; this receipt computes a separate composite fingerprint including B05 graph output."
        ]
    });
    write_receipt(output_path, &receipt)?;
    println!(
        "PASS: metadata_hits={} lookup_ms={:.3} chunk_invalidation=structure+graph+generation ner_invalidation=ner+graph+generation payload_reuse=not_claimed",
        exact_metadata_hits,
        unchanged_lookup_micros as f64 / 1000.0
    );
    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn build_keys(
    source: &str,
    parser: &str,
    chunker: &str,
    structural_config: &str,
    qps: &str,
    qps_config: &str,
    model: &str,
    model_assets: &str,
    gliner: &str,
    ort: &str,
    ner_config: &str,
    graph_source: &str,
    graph_config: &str,
) -> StageKeys {
    let structure = stage_key("structure", &[source, parser, chunker, structural_config]);
    let qps = stage_key("qps", &[source, qps, qps_config]);
    let ner = stage_key(
        "ner",
        &[source, model, model_assets, gliner, ort, ner_config],
    );
    let graph = stage_key("graph", &[&structure, &ner, graph_source, graph_config]);
    let generation = stage_key("generation", &[&structure, &qps, &ner, &graph]);
    StageKeys {
        structure,
        qps,
        ner,
        graph,
        generation,
    }
}

fn stage_key(stage: &str, inputs: &[&str]) -> String {
    let mut hasher = blake3::Hasher::new();
    hasher.update(b"phoenix-forge-cache-key-v1\0");
    hasher.update(&(stage.len() as u64).to_le_bytes());
    hasher.update(stage.as_bytes());
    for input in inputs {
        hasher.update(&(input.len() as u64).to_le_bytes());
        hasher.update(input.as_bytes());
    }
    hex(hasher.finalize().as_bytes())
}

fn generation_output_fingerprint(stage_outputs: &[&str]) -> String {
    stage_key("generation_output", stage_outputs)
}

fn hash_source_once(path: &Path) -> Result<(u64, String)> {
    let file = File::open(path).context("open Complete Enoch source")?;
    let mut reader = BufReader::with_capacity(64 * 1024, file);
    let mut hasher = Sha256::new();
    let mut buffer = [0_u8; 64 * 1024];
    let mut bytes = 0_u64;
    loop {
        let count = reader.read(&mut buffer)?;
        if count == 0 {
            break;
        }
        hasher.update(&buffer[..count]);
        bytes += count as u64;
    }
    Ok((bytes, hex(&hasher.finalize())))
}

fn hash_graph_source_tree(root: &Path) -> Result<String> {
    ensure!(
        root.is_dir(),
        "Phoenix graph compiler source directory missing"
    );
    let mut files = Vec::new();
    collect_graph_sources(root, root, &mut files)?;
    files.sort();
    ensure!(
        !files.is_empty(),
        "Phoenix graph compiler source tree is empty"
    );
    let mut hasher = blake3::Hasher::new();
    hasher.update(b"phoenix-graph-rebuild-source-tree-v1\0");
    for relative in files {
        let path = root.join(&relative);
        let content = fs::read(&path)?;
        hasher.update(&(relative.to_string_lossy().len() as u64).to_le_bytes());
        hasher.update(relative.to_string_lossy().as_bytes());
        hasher.update(&(content.len() as u64).to_le_bytes());
        hasher.update(&content);
    }
    Ok(hex(hasher.finalize().as_bytes()))
}

fn collect_graph_sources(root: &Path, directory: &Path, output: &mut Vec<PathBuf>) -> Result<()> {
    for entry in fs::read_dir(directory)? {
        let path = entry?.path();
        if path.is_dir() {
            collect_graph_sources(root, &path, output)?;
        } else if matches!(
            path.file_name().and_then(|name| name.to_str()),
            Some("Cargo.toml")
        ) || path.extension().and_then(|extension| extension.to_str()) == Some("rs")
        {
            output.push(path.strip_prefix(root)?.to_owned());
        }
    }
    Ok(())
}

fn value_string<'a>(value: &'a Value, path: &[&str]) -> Result<&'a str> {
    let mut current = value;
    for key in path {
        current = &current[*key];
    }
    current
        .as_str()
        .with_context(|| format!("receipt field {} is not a string", path.join(".")))
}

fn sha256(bytes: &[u8]) -> String {
    hex(&Sha256::digest(bytes))
}

fn hex(bytes: &[u8]) -> String {
    const DIGITS: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        output.push(DIGITS[(byte >> 4) as usize] as char);
        output.push(DIGITS[(byte & 0x0f) as usize] as char);
    }
    output
}

fn elapsed_micros(started: Instant) -> u64 {
    started.elapsed().as_micros().min(u64::MAX as u128) as u64
}

fn write_receipt(path: &Path, receipt: &Value) -> Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path)
        .with_context(|| format!("create receipt without replacing prior evidence: {path:?}"))?;
    serde_json::to_writer_pretty(&mut file, receipt)?;
    file.write_all(b"\n")?;
    file.sync_all()?;
    Ok(())
}

fn write_failure_receipt(path: &Path, error: &str) -> Result<()> {
    let receipt = serde_json::json!({
        "schema": "phoenix_forge_enoch_refresh_identity_b06_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_B06_REFRESH_IDENTITY_DIAGNOSTIC",
        "status": "FAIL",
        "error": error,
        "source_text_persisted": false,
        "parsed_document_data_persisted": false
    });
    write_receipt(path, &receipt)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn source_hash_is_domain_and_stage_stable() {
        assert_eq!(
            stage_key("qps", &["source", "tokenizer"]),
            stage_key("qps", &["source", "tokenizer"])
        );
        assert_ne!(
            stage_key("qps", &["source", "tokenizer"]),
            stage_key("ner", &["source", "tokenizer"])
        );
        assert_ne!(
            stage_key("qps", &["source", "tokenizer"]),
            stage_key("qps", &["source", "different"])
        );
    }

    #[test]
    fn equal_content_from_distinct_source_identities_does_not_share_stage_keys() {
        let source_a = stage_key("source_revision", &["document:a", "same-content-hash"]);
        let source_b = stage_key("source_revision", &["document:b", "same-content-hash"]);
        assert_ne!(source_a, source_b);
        let keys_a = build_keys(
            &source_a,
            "parser",
            "chunker",
            "chunk=500",
            "qps",
            "ascii",
            "model",
            "assets",
            "gliner",
            "ort",
            "ner",
            "graph",
            "scope",
        );
        let keys_b = build_keys(
            &source_b,
            "parser",
            "chunker",
            "chunk=500",
            "qps",
            "ascii",
            "model",
            "assets",
            "gliner",
            "ort",
            "ner",
            "graph",
            "scope",
        );
        assert_ne!(keys_a.structure, keys_b.structure);
        assert_ne!(keys_a.qps, keys_b.qps);
        assert_ne!(keys_a.ner, keys_b.ner);
        assert_ne!(keys_a.graph, keys_b.graph);
        assert_ne!(keys_a.generation, keys_b.generation);
    }

    #[test]
    fn generation_output_fingerprint_includes_graph_result() {
        let without_graph = generation_output_fingerprint(&["structure", "qps", "ner", "graph-a"]);
        let changed_graph = generation_output_fingerprint(&["structure", "qps", "ner", "graph-b"]);
        assert_ne!(without_graph, changed_graph);
    }

    #[test]
    fn chunker_change_invalidates_only_dependent_stages() {
        let baseline = build_keys(
            "source",
            "parser",
            "chunker",
            "chunk=500",
            "qps",
            "ascii",
            "model",
            "assets",
            "gliner",
            "ort",
            "ner",
            "graph",
            "scope",
        );
        let changed = build_keys(
            "source",
            "parser",
            "chunker",
            "chunk=501",
            "qps",
            "ascii",
            "model",
            "assets",
            "gliner",
            "ort",
            "ner",
            "graph",
            "scope",
        );
        assert_ne!(baseline.structure, changed.structure);
        assert_eq!(baseline.qps, changed.qps);
        assert_eq!(baseline.ner, changed.ner);
        assert_ne!(baseline.graph, changed.graph);
        assert_ne!(baseline.generation, changed.generation);
    }

    #[test]
    fn model_change_invalidates_ner_graph_and_generation_only() {
        let baseline = build_keys(
            "source",
            "parser",
            "chunker",
            "chunk=500",
            "qps",
            "ascii",
            "model",
            "assets",
            "gliner",
            "ort",
            "ner",
            "graph",
            "scope",
        );
        let changed = build_keys(
            "source",
            "parser",
            "chunker",
            "chunk=500",
            "qps",
            "ascii",
            "model2",
            "assets",
            "gliner",
            "ort",
            "ner",
            "graph",
            "scope",
        );
        assert_eq!(baseline.structure, changed.structure);
        assert_eq!(baseline.qps, changed.qps);
        assert_ne!(baseline.ner, changed.ner);
        assert_ne!(baseline.graph, changed.graph);
        assert_ne!(baseline.generation, changed.generation);
    }
}
