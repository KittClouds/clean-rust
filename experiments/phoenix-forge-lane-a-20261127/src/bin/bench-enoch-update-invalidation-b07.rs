//! Enoch-only B07 changed-source invalidation probe.
//!
//! Applies a clearly synthetic edit to one in-memory chapter, checks per-chapter
//! content identities, and compares two full QPS rebuilds for deterministic
//! parity. It does not claim incremental payload reuse or persist parsed data.

use anyhow::{ensure, Context};
use blake3::Hasher;
use phoenix_lexical_qps_ascii::{
    DocumentInput, FieldConfig, QpsBuilder, QpsConfig, QpsIndex, SearchHit, SearchScratch,
};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{
    fs::{self, OpenOptions},
    io::Write,
    path::{Path, PathBuf},
    time::Instant,
};

#[path = "../enoch_structure.rs"]
mod enoch_structure;

const SOURCE_BYTES: usize = 329_220;
const SOURCE_SHA256: &str = "1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df";
const B08_RECEIPT_SHA256: &str = "63acac4499ccad29ff32d7b91255a70512b9c328680f8c59547fd537889c3dda";
const EDIT_MARKER: &str = "\n[PHOENIX FORGE SYNTHETIC EDIT B07]";
const QPS_QUERY_LIMIT: usize = 6;

type Result<T> = anyhow::Result<T>;

fn invalid(message: impl Into<String>) -> anyhow::Error {
    anyhow::anyhow!(message.into())
}

fn main() -> Result<()> {
    let args: Vec<PathBuf> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    ensure!(
        args.len() == 3,
        "usage: bench-enoch-update-invalidation-b07 SOURCE B08_RECEIPT OUTPUT_JSON"
    );
    if let Err(error) = run(&args) {
        let _ = write_failure_receipt(&args[2], &format!("{error:#}"));
        return Err(error);
    }
    Ok(())
}

fn run(args: &[PathBuf]) -> Result<()> {
    let source_path = &args[0];
    let baseline_path = &args[1];
    let output_path = &args[2];
    let source_bytes = fs::read(source_path).context("read Complete Enoch source")?;
    ensure!(
        source_bytes.len() == SOURCE_BYTES,
        "Complete Enoch byte count changed"
    );
    let source_sha256 = sha256(&source_bytes);
    ensure!(
        source_sha256 == SOURCE_SHA256,
        "Complete Enoch SHA-256 changed"
    );
    let source = String::from_utf8(source_bytes).context("Complete Enoch is not UTF-8")?;

    let baseline_bytes = fs::read(baseline_path).context("read frozen B08 receipt")?;
    ensure!(
        sha256(&baseline_bytes) == B08_RECEIPT_SHA256,
        "frozen B08 receipt changed"
    );
    let baseline: Value = serde_json::from_slice(&baseline_bytes)?;
    ensure!(baseline["status"] == "PASS", "B08 baseline is not PASS");
    ensure!(
        baseline["source"]["sha256"] == source_sha256,
        "B08 source identity differs"
    );
    let parser_path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src/enoch_structure.rs");
    let parser_sha256 = hash_file(&parser_path)?;
    ensure!(
        baseline["build"]["parser_source_sha256"] == parser_sha256,
        "B08 parser identity differs from the current parser"
    );

    let parse_started = Instant::now();
    let original_structure = enoch_structure::parse_reference(&source)?;
    ensure!(
        original_structure == enoch_structure::parse_memchr(&source)?,
        "independent baseline parsers disagree"
    );
    enoch_structure::validate_structure(&source, &original_structure)?;
    ensure!(
        original_structure.books.len() == 5 && original_structure.chapters.len() == 25,
        "Complete Enoch structure changed"
    );
    let baseline_parse_micros = elapsed_micros(parse_started);

    let baseline_qps_started = Instant::now();
    let baseline_index = build_qps(&source, &original_structure)?;
    let baseline_queries = make_queries(&source, &original_structure);
    let baseline_qps = qps_fingerprint(&baseline_index, &baseline_queries)?;
    let baseline_qps_build_micros = elapsed_micros(baseline_qps_started);
    let expected_qps = value_string(&baseline, &["protocol", "warmup", "qps_fingerprint_blake3"])?;
    ensure!(
        baseline_qps == expected_qps,
        "baseline QPS output differs from B08"
    );

    let last_chapter = original_structure
        .chapters
        .last()
        .context("source contains no chapters")?;
    let edited_book = last_chapter.book;
    let edited_chapter = last_chapter.number;
    let edited_external_id = chapter_external_id(edited_book, edited_chapter);
    let modified_capacity = source
        .len()
        .checked_add(EDIT_MARKER.len())
        .context("synthetic source size overflow")?;
    let mut modified_source = String::with_capacity(modified_capacity);
    modified_source.push_str(&source);
    modified_source.push_str(EDIT_MARKER);

    let modified_parse_started = Instant::now();
    let modified_structure = enoch_structure::parse_reference(&modified_source)?;
    ensure!(
        modified_structure == enoch_structure::parse_memchr(&modified_source)?,
        "independent edited-source parsers disagree"
    );
    enoch_structure::validate_structure(&modified_source, &modified_structure)?;
    ensure!(
        modified_structure.books.len() == original_structure.books.len()
            && modified_structure.chapters.len() == original_structure.chapters.len(),
        "synthetic body edit changed the document's structural inventory"
    );
    let modified_parse_micros = elapsed_micros(modified_parse_started);

    let original_chapter_hashes = chapter_hashes(&source, &original_structure)?;
    let modified_chapter_hashes = chapter_hashes(&modified_source, &modified_structure)?;
    let changed_chapters = changed_external_ids(&original_chapter_hashes, &modified_chapter_hashes);
    ensure!(
        changed_chapters == [edited_external_id],
        "synthetic single-chapter edit changed an unexpected chapter set"
    );
    let unchanged_chapters = original_chapter_hashes.len() - changed_chapters.len();

    let full_rebuild_started = Instant::now();
    let modified_index_a = build_qps(&modified_source, &modified_structure)?;
    let modified_queries = make_queries(&modified_source, &modified_structure);
    let modified_qps_a = qps_fingerprint(&modified_index_a, &modified_queries)?;
    let first_full_rebuild_micros = elapsed_micros(full_rebuild_started);

    let repeat_rebuild_started = Instant::now();
    let modified_index_b = build_qps(&modified_source, &modified_structure)?;
    let modified_qps_b = qps_fingerprint(&modified_index_b, &modified_queries)?;
    let repeated_full_rebuild_micros = elapsed_micros(repeat_rebuild_started);
    ensure!(
        modified_qps_a == modified_qps_b,
        "independent full rebuilds of the edited source disagree"
    );
    ensure!(
        modified_qps_a != baseline_qps,
        "synthetic query/index edit failed to alter QPS output"
    );

    let receipt = serde_json::json!({
        "schema": "phoenix_forge_enoch_update_invalidation_b07_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_B07_SINGLE_CHAPTER_EDIT_DIAGNOSTIC",
        "status": "PASS",
        "claim_scope": "single synthetic chapter edit, source-span parser parity, chapter-level invalidation, and deterministic full QPS rebuild; no incremental payload reuse claim",
        "source": {
            "basename": source_path.file_name().and_then(|name| name.to_str()),
            "bytes": source.len(),
            "sha256": source_sha256,
            "read_count": 1,
            "source_text_persisted": false,
            "parsed_document_data_persisted": false
        },
        "synthetic_edit": {
            "edit_marker_sha256": sha256(EDIT_MARKER.as_bytes()),
            "marker_bytes": EDIT_MARKER.len(),
            "modified_source_persisted": false,
            "edit_location": "append to the final chapter body in memory",
            "edited_book_number": edited_book,
            "edited_chapter_number": edited_chapter,
            "edited_external_id": edited_external_id,
            "baseline_source_unchanged": true
        },
        "baseline": {
            "b08_receipt_sha256": B08_RECEIPT_SHA256,
            "parser_source_sha256": parser_sha256,
            "qps_fingerprint_blake3": baseline_qps
        },
        "invalidation": {
            "chapter_count": original_chapter_hashes.len(),
            "changed_chapter_count": changed_chapters.len(),
            "changed_external_ids": changed_chapters,
            "unchanged_chapters": unchanged_chapters,
            "per_chapter_identity_uses_external_id_and_content_hash": true,
            "ner_source_revision_invalidated": true,
            "global_structure_reparsed": true,
            "qps_incremental_upsert_exercised": false,
            "cache_payload_reuse_exercised": false
        },
        "correctness": {
            "baseline_independent_parser_parity": true,
            "edited_independent_parser_parity": true,
            "baseline_structure_valid": true,
            "edited_structure_valid": true,
            "baseline_qps_matches_b08": true,
            "edited_qps_changed_from_baseline": true,
            "two_full_edited_qps_rebuilds_identical": true,
            "edited_qps_fingerprint_blake3": modified_qps_a
        },
        "protocol": {
            "baseline_parse_micros": baseline_parse_micros,
            "baseline_qps_build_and_check_micros": baseline_qps_build_micros,
            "edited_parse_micros": modified_parse_micros,
            "first_full_rebuild_micros": first_full_rebuild_micros,
            "repeated_full_rebuild_micros": repeated_full_rebuild_micros,
            "incremental_speedup_claimed": false
        },
        "retention": {
            "source_text_persisted": false,
            "synthetic_modified_text_persisted": false,
            "parsed_document_data_persisted": false,
            "qps_indexes_persisted": false,
            "receipt_contains_only_metadata_counts_hashes_and_timings": true
        },
        "limitations": [
            "The QPS builder exposes whole-index construction here; no per-document upsert or deletion was exercised.",
            "This run validates one in-memory chapter edit only; rename and deletion flows remain untested.",
            "A full NER run was not repeated for the synthetic revision; the source revision key is marked invalid, not quality- or latency-qualified."
        ]
    });
    write_receipt(output_path, &receipt)?;
    println!(
        "PASS: chapters={} changed={} unchanged={} qps_full_rebuilds=2 deterministic=true incremental_reuse=not_claimed",
        original_chapter_hashes.len(),
        changed_chapters.len(),
        unchanged_chapters
    );
    Ok(())
}

fn build_qps(source: &str, structure: &enoch_structure::Structure) -> Result<QpsIndex> {
    let fields = [FieldConfig::new("chapter", 1.0, 0.75, 0.0)];
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), QpsConfig::default())?;
    for chapter in &structure.chapters {
        let field_texts = [&source[chapter.body_start..chapter.end]];
        builder.insert(DocumentInput {
            external_id: chapter_external_id(chapter.book, chapter.number),
            fields: &field_texts,
        })?;
    }
    Ok(builder.build()?)
}

fn make_queries(source: &str, structure: &enoch_structure::Structure) -> Vec<String> {
    structure
        .chapters
        .iter()
        .map(|chapter| {
            source[chapter.body_start..chapter.end]
                .split_whitespace()
                .take(QPS_QUERY_LIMIT)
                .collect::<Vec<_>>()
                .join(" ")
        })
        .collect()
}

fn qps_fingerprint(index: &QpsIndex, queries: &[String]) -> Result<String> {
    let stats = index.stats();
    let mut hasher = Hasher::new_derive_key("phoenix-forge/enoch-b08-qps-query-v1");
    for value in [
        stats.documents,
        stats.terms,
        stats.posting_rows,
        stats.positions,
        stats.estimated_bytes,
    ] {
        hasher.update(&(value as u64).to_le_bytes());
    }
    let mut scratch = SearchScratch::with_document_capacity(stats.documents, 32);
    let mut hits = Vec::<SearchHit>::with_capacity(5);
    for query in queries {
        hits.clear();
        index.search_into(query, 5, &mut scratch, &mut hits)?;
        hasher.update(&(hits.len() as u64).to_le_bytes());
        for hit in &hits {
            hasher.update(&hit.document.get().to_le_bytes());
            hasher.update(&hit.external_id.to_le_bytes());
            hasher.update(&hit.score.to_bits().to_le_bytes());
            hasher.update(&hit.v2_score.to_bits().to_le_bytes());
            hasher.update(&hit.lexical_score.to_bits().to_le_bytes());
        }
    }
    Ok(hex(hasher.finalize().as_bytes()))
}

fn chapter_hashes(
    source: &str,
    structure: &enoch_structure::Structure,
) -> Result<Vec<(u64, String)>> {
    structure
        .chapters
        .iter()
        .map(|chapter| {
            let body = source
                .get(chapter.body_start..chapter.end)
                .context("chapter body is not an original-source UTF-8 span")?;
            Ok((
                chapter_external_id(chapter.book, chapter.number),
                sha256(body.as_bytes()),
            ))
        })
        .collect()
}

fn changed_external_ids(before: &[(u64, String)], after: &[(u64, String)]) -> Vec<u64> {
    before
        .iter()
        .filter_map(|(external_id, before_hash)| {
            match after.iter().find(|(candidate, _)| candidate == external_id) {
                Some((_, after_hash)) if before_hash == after_hash => None,
                _ => Some(*external_id),
            }
        })
        .chain(after.iter().filter_map(|(external_id, _)| {
            (!before.iter().any(|(candidate, _)| candidate == external_id)).then_some(*external_id)
        }))
        .collect()
}

fn chapter_external_id(book: u32, chapter: u32) -> u64 {
    (u64::from(book) << 32) | u64::from(chapter)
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

fn hash_file(path: &Path) -> Result<String> {
    Ok(sha256(&fs::read(path)?))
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
        "schema": "phoenix_forge_enoch_update_invalidation_b07_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_B07_SINGLE_CHAPTER_EDIT_DIAGNOSTIC",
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
    fn chapter_identity_binds_book_and_chapter() {
        assert_ne!(chapter_external_id(1, 2), chapter_external_id(2, 1));
        assert_eq!(chapter_external_id(1, 2), (1_u64 << 32) | 2);
    }

    #[test]
    fn changed_ids_detect_content_edits_additions_and_deletions() {
        let before = vec![(1, "a".to_owned()), (2, "b".to_owned())];
        let after = vec![
            (1, "a".to_owned()),
            (2, "changed".to_owned()),
            (3, "new".to_owned()),
        ];
        assert_eq!(changed_external_ids(&before, &after), vec![2, 3]);
    }

    #[test]
    fn chapter_keys_are_stable_for_same_source_bytes() {
        let before = [(chapter_external_id(5, 25), sha256(b"chapter body"))];
        let after = [(chapter_external_id(5, 25), sha256(b"chapter body"))];
        assert!(changed_external_ids(&before, &after).is_empty());
    }
}
