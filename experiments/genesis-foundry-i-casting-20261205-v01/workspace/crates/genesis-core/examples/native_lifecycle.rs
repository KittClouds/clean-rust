//! Matched build/write/reopen/query measurement on an explicitly supplied host corpus.
//! The example emits metadata only; source text is neither printed nor copied into the snapshot.

use std::fs;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::time::Instant;

use genesis_core::{
    CompiledQuery, GenerationSpec, NativeIndex, NativeWorkspace, SearchBudget, SourceRevisionInput,
    SUPPORTED_CONFIGURATION_ID,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

#[derive(Deserialize)]
struct CorpusFile {
    docs: Vec<CorpusDoc>,
}

#[derive(Deserialize)]
struct CorpusDoc {
    title: String,
    text: String,
}

#[derive(Deserialize)]
struct QueryFile {
    queries: Vec<QueryRow>,
}

#[derive(Deserialize)]
struct QueryRow {
    query_id: String,
    query_text: String,
}

#[derive(Deserialize, Serialize)]
struct ChildResult {
    schema: String,
    fresh_process: bool,
    compiled_open_us: u128,
    builder_calls_during_open: u64,
    first_query_us: u128,
    warm_query_us: Vec<u128>,
    hit_count: usize,
    query_result_sha256: String,
    supervisor_sample_hold_ms: u64,
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    if !cfg!(feature = "refinery_diagnostics") {
        return Err("run with the refinery_diagnostics feature to verify builder calls".into());
    }
    let mut args = std::env::args().skip(1);
    match args.next().as_deref() {
        Some("child") => child(
            PathBuf::from(args.next().ok_or("missing compiled artifact")?),
            args.next().ok_or("missing generation id")?,
            args.next().ok_or("missing configuration id")?,
            parse_digest(&args.next().ok_or("missing generation digest")?)?,
            args.next().ok_or("missing query text")?,
        ),
        Some("measure") => measure(
            PathBuf::from(args.next().ok_or("missing corpus JSON")?),
            PathBuf::from(args.next().ok_or("missing query JSON")?),
            PathBuf::from(args.next().ok_or("missing output artifact path")?),
        ),
        _ => {
            Err("usage: native_lifecycle measure <corpus.json> <queries.json> <output.gnr>".into())
        }
    }
}

fn measure(
    corpus_path: PathBuf,
    query_path: PathBuf,
    artifact_path: PathBuf,
) -> Result<(), Box<dyn std::error::Error>> {
    if artifact_path.exists() {
        return Err(format!("refusing to overwrite {}", artifact_path.display()).into());
    }
    let source_start = Instant::now();
    let corpus_bytes = fs::read(&corpus_path)?;
    let corpus: CorpusFile = serde_json::from_slice(&corpus_bytes)?;
    let query_bytes = fs::read(&query_path)?;
    let queries: QueryFile = serde_json::from_slice(&query_bytes)?;
    let query = queries.queries.first().ok_or("query fixture is empty")?;
    let document_count = corpus.docs.len();
    let source_input_bytes = corpus
        .docs
        .iter()
        .map(|doc| doc.text.len() as u64)
        .sum::<u64>();
    let revisions = corpus
        .docs
        .into_iter()
        .enumerate()
        .map(|(doc_id, doc)| SourceRevisionInput {
            namespace: "genesis-refinery-s01".to_owned(),
            resource_id: format!("s01-doc-{doc_id}"),
            doc_id: doc_id as u64,
            revision_id: 1,
            title: doc.title,
            text: doc.text,
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect::<Vec<_>>();
    let source_acquisition_us = source_start.elapsed().as_micros();

    let source_builds_before = NativeIndex::source_index_build_count();
    let build_start = Instant::now();
    let index = NativeIndex::build(
        GenerationSpec {
            generation_id: "rf0102-s01-lifecycle-g1".to_owned(),
            configuration_id: SUPPORTED_CONFIGURATION_ID.to_owned(),
            multi_field: true,
        },
        revisions,
    )?;
    let source_build_us = build_start.elapsed().as_micros();
    let source_builder_calls_for_build =
        NativeIndex::source_index_build_count().saturating_sub(source_builds_before);
    if source_builder_calls_for_build == 0 {
        return Err("source build did not trigger the instrumented index builder".into());
    }

    let query_text = query.query_text.clone();
    let query_id = query.query_id.clone();
    let build_query_start = Instant::now();
    let mut build_workspace = index.workspace();
    let (build_hit_count, build_result_digest) =
        query_digest(&index, &mut build_workspace, &query_text)?;
    let build_first_query_us = build_query_start.elapsed().as_micros();

    let write_start = Instant::now();
    index.write_compiled(&artifact_path)?;
    let snapshot_write_us = write_start.elapsed().as_micros();
    let identity = index.identity().clone();
    let file_bytes = fs::metadata(&artifact_path)?.len();
    let file_sha256 = hex(&Sha256::digest(fs::read(&artifact_path)?));
    drop(index);

    let child = Command::new(std::env::current_exe()?)
        .arg("child")
        .arg(&artifact_path)
        .arg(&identity.generation_id)
        .arg(&identity.configuration_id)
        .arg(hex(&identity.generation_sha256))
        .arg(&query_text)
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .output()?;
    if !child.status.success() {
        return Err(format!(
            "fresh-process child failed: {}",
            String::from_utf8_lossy(&child.stderr)
        )
        .into());
    }
    let reopened: ChildResult = serde_json::from_slice(&child.stdout)?;
    if reopened.builder_calls_during_open != 0 {
        return Err("compiled activation invoked the source builder".into());
    }
    if reopened.query_result_sha256 != build_result_digest || reopened.hit_count != build_hit_count
    {
        return Err("source-built and reopened query outputs differ".into());
    }
    let result = serde_json::json!({
        "schema": "genesis.refinery.lifecycle-measurement/v1",
        "source_corpus": corpus_path,
        "query_fixture": query_path,
        "query_id": query_id,
        "configuration_id": identity.configuration_id,
        "generation_id": identity.generation_id,
        "generation_sha256": hex(&identity.generation_sha256),
        "documents": document_count,
        "source_input_bytes": source_input_bytes,
        "source_acquisition_us": source_acquisition_us,
        "source_build_us": source_build_us,
        "source_builder_calls_for_build": source_builder_calls_for_build,
        "source_build_and_first_query_us": source_build_us + build_first_query_us,
        "build_first_query_us": build_first_query_us,
        "snapshot_write_us": snapshot_write_us,
        "compiled_file_bytes": file_bytes,
        "compiled_file_sha256": file_sha256,
        "build_path_hit_count": build_hit_count,
        "build_path_query_result_sha256": build_result_digest,
        "fresh_process_result": reopened,
        "exact_query_digest_match": true,
        "raw_source_emitted": false,
    });
    println!("{}", serde_json::to_string(&result)?);
    Ok(())
}

fn child(
    artifact: PathBuf,
    generation_id: String,
    configuration_id: String,
    digest: [u8; 32],
    query: String,
) -> Result<(), Box<dyn std::error::Error>> {
    let before = NativeIndex::source_index_build_count();
    let open_start = Instant::now();
    let index = NativeIndex::open_compiled(&artifact, &generation_id, &configuration_id, digest)?;
    let compiled_open_us = open_start.elapsed().as_micros();
    let after = NativeIndex::source_index_build_count();
    let first_start = Instant::now();
    let mut workspace = index.workspace();
    let (hit_count, result_digest) = query_digest(&index, &mut workspace, &query)?;
    let first_query_us = first_start.elapsed().as_micros();
    let mut warm_query_us = Vec::with_capacity(9);
    for _ in 0..9 {
        let started = Instant::now();
        let (count, actual_digest) = query_digest(&index, &mut workspace, &query)?;
        warm_query_us.push(started.elapsed().as_micros());
        if count != hit_count || actual_digest != result_digest {
            return Err("warm query output changed from first query".into());
        }
    }
    let result = ChildResult {
        schema: "genesis.refinery.fresh-process/v1".to_owned(),
        fresh_process: true,
        compiled_open_us,
        builder_calls_during_open: after.saturating_sub(before),
        first_query_us,
        warm_query_us,
        hit_count,
        query_result_sha256: result_digest,
        supervisor_sample_hold_ms: 750,
    };
    // Keep the already measured reopened generation alive briefly for external process sampling.
    // This delay is reported and is excluded from the open and query phase timings above.
    std::thread::sleep(std::time::Duration::from_millis(
        result.supervisor_sample_hold_ms,
    ));
    println!("{}", serde_json::to_string(&result)?);
    Ok(())
}

fn query_digest(
    index: &NativeIndex,
    workspace: &mut NativeWorkspace,
    query_text: &str,
) -> Result<(usize, String), Box<dyn std::error::Error>> {
    let results = index.search(
        workspace,
        &CompiledQuery::from_text(query_text),
        SearchBudget {
            candidate_limit: 150,
        },
    )?;
    let mut hash = Sha256::new();
    let mut count = 0usize;
    for hit in results.hits() {
        hash.update(hit.source.doc_id.to_le_bytes());
        hash.update(hit.score_bits.to_le_bytes());
        hash.update(hit.source.content_blake3);
        count += 1;
    }
    Ok((count, hex(&hash.finalize())))
}

fn parse_digest(value: &str) -> Result<[u8; 32], Box<dyn std::error::Error>> {
    if value.len() != 64 {
        return Err("digest must contain 64 hexadecimal characters".into());
    }
    let mut digest = [0; 32];
    for (index, byte) in value.as_bytes().chunks_exact(2).enumerate() {
        digest[index] = u8::from_str_radix(std::str::from_utf8(byte)?, 16)?;
    }
    Ok(digest)
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|byte| format!("{byte:02x}")).collect()
}
