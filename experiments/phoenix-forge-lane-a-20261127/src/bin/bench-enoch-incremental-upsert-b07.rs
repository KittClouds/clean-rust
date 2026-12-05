//! Enoch-only B07 test of QPS builder remove/insert against a clean rebuild.
//!
//! The synthetic edit replaces one chapter body in memory. No source, parsed
//! document, token cache, or index is retained after process exit.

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
const B08_RECEIPT_SHA256: &str = "7d0b5aa33290cb84db7753ed176af6172dbd64685eea65e6984f4d33126ee645";
const REPLACEMENT_BODY: &str = "\nSynthetic chapter replacement for an isolated Phoenix Forge incremental QPS test. This body deliberately removes the original final-chapter vocabulary while introducing new words: quasar, brassleaf, testmarker.\n";
const QUERY_LIMIT: usize = 6;

type Result<T> = anyhow::Result<T>;

fn invalid(message: impl Into<String>) -> anyhow::Error {
    anyhow::anyhow!(message.into())
}

fn main() -> Result<()> {
    let args: Vec<PathBuf> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    ensure!(
        args.len() == 4,
        "usage: bench-enoch-incremental-upsert-b07 SOURCE B08_RECEIPT OUTPUT_JSON RECEIPT_REVISION"
    );
    run(&args)
}

fn run(args: &[PathBuf]) -> Result<()> {
    let source_path = &args[0];
    let baseline_path = &args[1];
    let output_path = &args[2];
    let receipt_revision = args[3].to_string_lossy().to_string();
    ensure!(
        !output_path.exists(),
        "refusing to overwrite an existing receipt"
    );

    let source_bytes = fs::read(source_path).context("read Complete Enoch source once")?;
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
        "frozen B08 receipt SHA-256 changed"
    );
    let baseline: Value = serde_json::from_slice(&baseline_bytes)?;
    ensure!(baseline["status"] == "PASS", "B08 baseline is not PASS");
    let parser_path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src/enoch_structure.rs");
    let parser_sha256 = sha256(&fs::read(&parser_path).context("read parser identity")?);
    ensure!(
        baseline["build"]["parser_source_sha256"] == parser_sha256,
        "parser differs from the frozen B08 baseline"
    );

    let original = enoch_structure::parse_reference(&source)?;
    ensure!(
        original == enoch_structure::parse_memchr(&source)?,
        "baseline parser parity failed"
    );
    enoch_structure::validate_structure(&source, &original)?;
    let target_index = original.chapters.len() / 2;
    let target = original
        .chapters
        .get(target_index)
        .context("Complete Enoch has no middle chapter")?;
    let target_book = target.book;
    let target_number = target.number;
    let external_id = chapter_external_id(target_book, target_number);
    let mut edited_source = String::with_capacity(source.len() + REPLACEMENT_BODY.len());
    edited_source.push_str(&source[..target.body_start]);
    edited_source.push_str(REPLACEMENT_BODY);
    edited_source.push_str(&source[target.end..]);

    let edited = enoch_structure::parse_reference(&edited_source)?;
    ensure!(
        edited == enoch_structure::parse_memchr(&edited_source)?,
        "edited parser parity failed"
    );
    enoch_structure::validate_structure(&edited_source, &edited)?;
    ensure!(
        original.books.len() == edited.books.len()
            && original.chapters.len() == edited.chapters.len(),
        "single-body replacement changed structural inventory"
    );

    let fields = [FieldConfig::new("chapter", 1.0, 0.75, 0.0)];
    let config = QpsConfig::default();
    let baseline_index = build_qps(&source, &original, &fields, config)?;
    let baseline_fingerprint = qps_fingerprint(&baseline_index, &make_queries(&source, &original))?;
    let expected_baseline = baseline["protocol"]["warmup"]["qps_fingerprint_blake3"]
        .as_str()
        .context("B08 QPS fingerprint missing")?;
    ensure!(
        baseline_fingerprint == expected_baseline,
        "baseline QPS differs from B08"
    );

    // Seed the in-memory mutable builder as the retained tokenized snapshot.
    let seed_started = Instant::now();
    let mut incremental_builder = build_builder(&source, &original, &fields, config)?;
    let builder_seed_micros = elapsed_micros(seed_started);

    let edited_index_started = Instant::now();
    let edited_index = build_qps(&edited_source, &edited, &fields, config)?;
    let full_edit_rebuild_micros = elapsed_micros(edited_index_started);
    let edited_queries = make_queries(&edited_source, &edited);
    let full_edit_fingerprint = qps_fingerprint(&edited_index, &edited_queries)?;

    let incremental_started = Instant::now();
    let removed = incremental_builder.remove(external_id);
    let edited_target = edited
        .chapters
        .iter()
        .find(|chapter| chapter.book == target_book && chapter.number == target_number)
        .context("replaced chapter missing from edited structure")?;
    let body = &edited_source[edited_target.body_start..edited_target.end];
    let field_texts = [body];
    let inserted = incremental_builder.insert(DocumentInput {
        external_id,
        fields: &field_texts,
    })?;
    let incremental_index = incremental_builder.build()?;
    let incremental_update_finalize_micros = elapsed_micros(incremental_started);
    let incremental_fingerprint = qps_fingerprint(&incremental_index, &edited_queries)?;
    let search_only_full = search_fingerprint(&edited_index, &edited_queries)?;
    let search_only_incremental = search_fingerprint(&incremental_index, &edited_queries)?;
    let logical_search_full = logical_search_fingerprint(&edited_index, &edited_queries)?;
    let logical_search_incremental =
        logical_search_fingerprint(&incremental_index, &edited_queries)?;
    let full_stats = edited_index.stats();
    let incremental_stats = incremental_index.stats();
    let exact_query_parity = search_only_full == search_only_incremental;
    let logical_hit_parity = logical_search_full == logical_search_incremental;
    let stats_parity = full_stats == incremental_stats;
    let exact_representation_parity = full_edit_fingerprint == incremental_fingerprint;
    let expected_document_id = u32::try_from(target_index)?;

    let delete_seed_started = Instant::now();
    let mut deletion_builder = build_builder(&source, &original, &fields, config)?;
    let delete_builder_seed_micros = elapsed_micros(delete_seed_started);
    let delete_started = Instant::now();
    let delete_succeeded = deletion_builder.remove(external_id);
    let deleted_index = deletion_builder.build()?;
    let remove_and_finalize_delete_micros = elapsed_micros(delete_started);
    let clean_delete_started = Instant::now();
    let clean_deleted_index =
        build_builder_excluding(&source, &original, &fields, config, external_id)?.build()?;
    let clean_delete_rebuild_micros = elapsed_micros(clean_delete_started);
    let delete_queries = make_queries_excluding(&source, &original, external_id);
    let delete_fingerprint = qps_fingerprint(&deleted_index, &delete_queries)?;
    let clean_delete_fingerprint = qps_fingerprint(&clean_deleted_index, &delete_queries)?;
    let delete_representation_parity = delete_fingerprint == clean_delete_fingerprint;
    let deleted_chapter_query = source[target.body_start..target.end]
        .split_whitespace()
        .take(QUERY_LIMIT)
        .collect::<Vec<_>>()
        .join(" ");
    let deleted_external_id_absent =
        !query_contains_external_id(&deleted_index, &deleted_chapter_query, external_id)?;

    let status = if removed
        && inserted.get() == expected_document_id
        && exact_query_parity
        && exact_representation_parity
        && delete_succeeded
        && delete_representation_parity
        && deleted_external_id_absent
    {
        "PASS"
    } else if removed && logical_hit_parity && stats_parity && !exact_query_parity {
        "FAIL_DOCUMENT_ID_ORDER"
    } else if removed && exact_query_parity {
        "FAIL_REPRESENTATION_PARITY"
    } else {
        "FAIL_UPDATE_OR_SEARCH_PARITY"
    };

    let receipt = serde_json::json!({
        "schema": "phoenix_forge_enoch_incremental_upsert_b07_v01",
        "receipt_revision": receipt_revision,
        "benchmark_id": "PHOENIX_FORGE_ENOCH_B07_QPS_REMOVE_INSERT_PARITY",
        "status": status,
        "claim_scope": "one in-memory middle-chapter replacement and deletion through the real QPS builder, each compared with a clean full rebuild",
        "source": {
            "basename": source_path.file_name().and_then(|name| name.to_str()),
            "bytes": source.len(),
            "sha256": source_sha256,
            "read_count": 1,
            "source_text_persisted": false,
            "parsed_document_data_persisted": false
        },
        "identities": {
            "parser_sha256": parser_sha256,
            "b08_receipt_sha256": B08_RECEIPT_SHA256,
            "edited_revision_sha256": sha256(edited_source.as_bytes()),
            "synthetic_replacement_body_sha256": sha256(REPLACEMENT_BODY.as_bytes()),
            "updated_external_id": external_id,
            "updated_book_number": target_book,
            "updated_chapter_number": target_number
        },
        "correctness": {
            "baseline_parser_parity": true,
            "edited_parser_parity": true,
            "structure_valid": true,
            "baseline_qps_matches_b08": true,
            "builder_remove_succeeded": removed,
            "builder_insert_external_document_id": inserted.get(),
            "expected_document_id_from_clean_rebuild": expected_document_id,
            "exact_hit_document_id_parity": exact_query_parity,
            "external_id_and_score_parity": logical_hit_parity,
            "index_stats_parity": stats_parity,
            "exact_index_representation_parity": exact_representation_parity,
            "clean_rebuild_fingerprint_blake3": full_edit_fingerprint,
            "incremental_fingerprint_blake3": incremental_fingerprint,
            "clean_rebuild_search_only_fingerprint_blake3": search_only_full,
            "incremental_search_only_fingerprint_blake3": search_only_incremental,
            "clean_rebuild_logical_search_fingerprint_blake3": logical_search_full,
            "incremental_logical_search_fingerprint_blake3": logical_search_incremental,
            "single_chapter_delete_succeeded": delete_succeeded,
            "delete_matches_clean_rebuild": delete_representation_parity,
            "delete_rebuild_fingerprint_blake3": clean_delete_fingerprint,
            "deleted_external_id_absent_from_targeted_search": deleted_external_id_absent
        },
        "index_stats": {
            "clean_rebuild": {
                "documents": full_stats.documents,
                "terms": full_stats.terms,
                "posting_rows": full_stats.posting_rows,
                "positions": full_stats.positions,
                "estimated_bytes": full_stats.estimated_bytes
            },
            "incremental_builder": {
                "documents": incremental_stats.documents,
                "terms": incremental_stats.terms,
                "posting_rows": incremental_stats.posting_rows,
                "positions": incremental_stats.positions,
                "estimated_bytes": incremental_stats.estimated_bytes
            }
        },
        "measurements": {
            "builder_seed_full_tokenization_micros": builder_seed_micros,
            "clean_edited_full_rebuild_micros": full_edit_rebuild_micros,
            "incremental_remove_insert_and_finalize_micros": incremental_update_finalize_micros,
            "delete_builder_seed_micros": delete_builder_seed_micros,
            "remove_and_finalize_delete_micros": remove_and_finalize_delete_micros,
            "clean_delete_rebuild_micros": clean_delete_rebuild_micros,
            "incremental_speedup_claimed": false
        },
        "retention": {
            "edited_source_persisted": false,
            "parsed_document_data_persisted": false,
            "builder_token_data_persisted": false,
            "qps_indexes_persisted": false,
            "receipt_contains_source_text": false
        },
        "limitations": [
            "One source and one chapter replacement only; no rename, deletion, permission change, or multi-file generation was tested.",
            "The retained mutable builder and clean index coexist only in this short process; durable incremental state is not qualified.",
            "The full index postings are finalized again after the update; this is not a delta-published QPS index."
        ]
    });
    write_receipt(output_path, &receipt)?;
    println!(
        "{}: replace_parity={} delete_parity={} deleted_search_absent={} full_terms={} incremental_terms={}",
        status,
        exact_representation_parity,
        delete_representation_parity,
        deleted_external_id_absent,
        full_stats.terms,
        incremental_stats.terms
    );
    ensure!(
        status == "PASS",
        "incremental QPS parity failed; diagnostic receipt preserved"
    );
    Ok(())
}

fn build_builder(
    source: &str,
    structure: &enoch_structure::Structure,
    fields: &[FieldConfig],
    config: QpsConfig,
) -> Result<QpsBuilder> {
    let mut builder = QpsBuilder::new(fields.to_vec().into_boxed_slice(), config)?;
    for chapter in &structure.chapters {
        let field_texts = [&source[chapter.body_start..chapter.end]];
        builder.insert(DocumentInput {
            external_id: chapter_external_id(chapter.book, chapter.number),
            fields: &field_texts,
        })?;
    }
    Ok(builder)
}

fn build_qps(
    source: &str,
    structure: &enoch_structure::Structure,
    fields: &[FieldConfig],
    config: QpsConfig,
) -> Result<QpsIndex> {
    Ok(build_builder(source, structure, fields, config)?.build()?)
}

fn build_builder_excluding(
    source: &str,
    structure: &enoch_structure::Structure,
    fields: &[FieldConfig],
    config: QpsConfig,
    excluded_external_id: u64,
) -> Result<QpsBuilder> {
    let mut builder = QpsBuilder::new(fields.to_vec().into_boxed_slice(), config)?;
    for chapter in &structure.chapters {
        let external_id = chapter_external_id(chapter.book, chapter.number);
        if external_id == excluded_external_id {
            continue;
        }
        let field_texts = [&source[chapter.body_start..chapter.end]];
        builder.insert(DocumentInput {
            external_id,
            fields: &field_texts,
        })?;
    }
    Ok(builder)
}

fn make_queries(source: &str, structure: &enoch_structure::Structure) -> Vec<String> {
    structure
        .chapters
        .iter()
        .map(|chapter| {
            source[chapter.body_start..chapter.end]
                .split_whitespace()
                .take(QUERY_LIMIT)
                .collect::<Vec<_>>()
                .join(" ")
        })
        .collect()
}

fn make_queries_excluding(
    source: &str,
    structure: &enoch_structure::Structure,
    excluded_external_id: u64,
) -> Vec<String> {
    structure
        .chapters
        .iter()
        .filter(|chapter| chapter_external_id(chapter.book, chapter.number) != excluded_external_id)
        .map(|chapter| {
            source[chapter.body_start..chapter.end]
                .split_whitespace()
                .take(QUERY_LIMIT)
                .collect::<Vec<_>>()
                .join(" ")
        })
        .collect()
}

fn query_contains_external_id(index: &QpsIndex, query: &str, external_id: u64) -> Result<bool> {
    let mut scratch = SearchScratch::with_document_capacity(index.stats().documents, 32);
    let mut hits = Vec::<SearchHit>::with_capacity(5);
    index.search_into(query, 5, &mut scratch, &mut hits)?;
    Ok(hits.iter().any(|hit| hit.external_id == external_id))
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
    update_search_fingerprint(index, queries, &mut hasher, true)?;
    Ok(hex(hasher.finalize().as_bytes()))
}

fn search_fingerprint(index: &QpsIndex, queries: &[String]) -> Result<String> {
    let mut hasher = Hasher::new_derive_key("phoenix-forge/enoch-b07-search-only-v1");
    update_search_fingerprint(index, queries, &mut hasher, true)?;
    Ok(hex(hasher.finalize().as_bytes()))
}

fn logical_search_fingerprint(index: &QpsIndex, queries: &[String]) -> Result<String> {
    let mut hasher = Hasher::new_derive_key("phoenix-forge/enoch-b07-logical-search-v1");
    update_search_fingerprint(index, queries, &mut hasher, false)?;
    Ok(hex(hasher.finalize().as_bytes()))
}

fn update_search_fingerprint(
    index: &QpsIndex,
    queries: &[String],
    hasher: &mut Hasher,
    include_internal_document_id: bool,
) -> Result<()> {
    let stats = index.stats();
    let mut scratch = SearchScratch::with_document_capacity(stats.documents, 32);
    let mut hits = Vec::<SearchHit>::with_capacity(5);
    for query in queries {
        hits.clear();
        index.search_into(query, 5, &mut scratch, &mut hits)?;
        hasher.update(&(hits.len() as u64).to_le_bytes());
        for hit in &hits {
            if include_internal_document_id {
                hasher.update(&hit.document.get().to_le_bytes());
            }
            hasher.update(&hit.external_id.to_le_bytes());
            hasher.update(&hit.score.to_bits().to_le_bytes());
            hasher.update(&hit.v2_score.to_bits().to_le_bytes());
            hasher.update(&hit.lexical_score.to_bits().to_le_bytes());
        }
    }
    Ok(())
}

fn chapter_external_id(book: u32, chapter: u32) -> u64 {
    (u64::from(book) << 32) | u64::from(chapter)
}

fn sha256(bytes: &[u8]) -> String {
    hex(&Sha256::digest(bytes))
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|byte| format!("{byte:02x}")).collect()
}

fn elapsed_micros(start: Instant) -> u64 {
    start.elapsed().as_micros().min(u64::MAX as u128) as u64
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
