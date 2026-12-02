//! Enoch-only B06 probe for transient reuse of the real immutable QPS index.
//!
//! The source is read once. Parsed data and indexes stay in memory and are
//! dropped at process exit. The receipt contains only identities and metrics.

use anyhow::{ensure, Context};
use blake3::Hasher;
use hashbrown::HashMap;
use phoenix_lexical_qps_ascii::{
    DocumentInput, FieldConfig, QpsBuilder, QpsConfig, QpsIndex, SearchHit, SearchScratch,
};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{
    fs::{self, OpenOptions},
    io::Write,
    path::{Path, PathBuf},
    sync::Arc,
    time::Instant,
};

#[path = "../enoch_structure.rs"]
mod enoch_structure;

const SOURCE_BYTES: usize = 329_220;
const SOURCE_SHA256: &str = "1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df";
const B08_RECEIPT_SHA256: &str = "7d0b5aa33290cb84db7753ed176af6172dbd64685eea65e6984f4d33126ee645";
const EDIT_MARKER: &str = "\n[PHOENIX FORGE SYNTHETIC EDIT B06 QPS CACHE]";
const CACHE_LOOKUPS: usize = 200_000;
const QUERY_LIMIT: usize = 6;

type Result<T> = anyhow::Result<T>;

fn invalid(message: impl Into<String>) -> anyhow::Error {
    anyhow::anyhow!(message.into())
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
struct CacheKey {
    source_identity: [u8; 32],
    source_revision: [u8; 32],
    parser: [u8; 32],
    qps_config: [u8; 32],
}

fn main() -> Result<()> {
    let args: Vec<PathBuf> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    ensure!(
        args.len() == 3,
        "usage: bench-enoch-qps-cache-b06 SOURCE B08_RECEIPT OUTPUT_JSON"
    );
    run(&args)
}

fn run(args: &[PathBuf]) -> Result<()> {
    let source_path = &args[0];
    let baseline_path = &args[1];
    let output_path = &args[2];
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
    ensure!(
        baseline["source"]["sha256"] == source_sha256,
        "B08 source differs"
    );

    let parser_path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src/enoch_structure.rs");
    let parser_sha256 = sha256(&fs::read(&parser_path).context("read parser identity")?);
    ensure!(
        baseline["build"]["parser_source_sha256"] == parser_sha256,
        "parser source differs from the frozen B08 run"
    );
    let parser = enoch_structure::parse_reference(&source)?;
    ensure!(
        parser == enoch_structure::parse_memchr(&source)?,
        "parser parity failed"
    );
    enoch_structure::validate_structure(&source, &parser)?;
    ensure!(
        parser.books.len() == 5 && parser.chapters.len() == 25,
        "Enoch structure changed"
    );

    let fields = [FieldConfig::new("chapter", 1.0, 0.75, 0.0)];
    let config = QpsConfig::default();
    let source_identity = source_identity(source_path)?;
    let source_revision = sha256_array(source.as_bytes());
    let parser_identity = decode_hex_32(&parser_sha256)?;
    let qps_config_identity = config_identity(&fields, config);
    let key = CacheKey {
        source_identity,
        source_revision,
        parser: parser_identity,
        qps_config: qps_config_identity,
    };
    let queries = make_queries(&source, &parser);

    let mut cache = HashMap::<CacheKey, Arc<QpsIndex>>::with_capacity(2);
    let cold_started = Instant::now();
    let cold_index = Arc::new(build_qps(&source, &parser, &fields, config)?);
    let cold_build_micros = elapsed_micros(cold_started);
    cache.insert(key, Arc::clone(&cold_index));

    let baseline_qps = qps_fingerprint(&cold_index, &queries)?;
    let expected_qps = baseline["protocol"]["warmup"]["qps_fingerprint_blake3"]
        .as_str()
        .context("B08 QPS fingerprint missing")?;
    ensure!(
        baseline_qps == expected_qps,
        "QPS output differs from frozen B08"
    );

    let first_hit = cache
        .get(&key)
        .cloned()
        .context("initial cache hit missing")?;
    ensure!(
        Arc::ptr_eq(&cold_index, &first_hit),
        "cache copied instead of sharing QPS index"
    );
    let lookup_started = Instant::now();
    for _ in 0..CACHE_LOOKUPS {
        let hit = cache
            .get(&key)
            .cloned()
            .context("same-source cache hit missing")?;
        ensure!(
            Arc::ptr_eq(&cold_index, &hit),
            "cache lookup returned another index"
        );
        std::hint::black_box(hit);
    }
    let cache_lookup_micros = elapsed_micros(lookup_started);

    // Same bytes under a different source identity must not alias the cache.
    let mut renamed_key = key;
    renamed_key.source_identity = blake3::hash(b"synthetic://renamed-enoch-source").into();
    ensure!(
        !cache.contains_key(&renamed_key),
        "rename incorrectly hit source cache"
    );

    // Parser and QPS configuration changes are independent invalidation axes.
    let mut parser_changed_key = key;
    parser_changed_key.parser[0] ^= 1;
    ensure!(
        !cache.contains_key(&parser_changed_key),
        "parser change incorrectly hit cache"
    );
    let changed_config = QpsConfig {
        proximity_weight: config.proximity_weight + 0.01,
        ..config
    };
    let mut config_changed_key = key;
    config_changed_key.qps_config = config_identity(&fields, changed_config);
    ensure!(
        !cache.contains_key(&config_changed_key),
        "QPS config change incorrectly hit cache"
    );

    let mut edited_source = String::with_capacity(source.len() + EDIT_MARKER.len());
    edited_source.push_str(&source);
    edited_source.push_str(EDIT_MARKER);
    let edited_structure = enoch_structure::parse_reference(&edited_source)?;
    ensure!(
        edited_structure == enoch_structure::parse_memchr(&edited_source)?,
        "edited-source parser parity failed"
    );
    enoch_structure::validate_structure(&edited_source, &edited_structure)?;
    let mut edited_key = key;
    edited_key.source_revision = sha256_array(edited_source.as_bytes());
    ensure!(
        !cache.contains_key(&edited_key),
        "edited source incorrectly hit old QPS index"
    );

    let edit_started = Instant::now();
    let edited_index = Arc::new(build_qps(
        &edited_source,
        &edited_structure,
        &fields,
        config,
    )?);
    let edited_build_micros = elapsed_micros(edit_started);
    cache.insert(edited_key, Arc::clone(&edited_index));
    let edited_queries = make_queries(&edited_source, &edited_structure);
    let edited_fingerprint = qps_fingerprint(&edited_index, &edited_queries)?;
    ensure!(
        edited_fingerprint != baseline_qps,
        "synthetic edit did not change QPS output"
    );
    ensure!(
        cache.len() == 2,
        "unexpected generation count in transient cache"
    );

    let receipt = serde_json::json!({
        "schema": "phoenix_forge_enoch_qps_cache_b06_v01",
        "benchmark_id": "PHOENIX_FORGE_ENOCH_B06_REAL_QPS_INDEX_CACHE",
        "status": "PASS",
        "claim_scope": "one Enoch source, one-process in-memory reuse of the actual immutable QPS index, deterministic query parity, and invalidation-key separation",
        "source": {
            "basename": source_path.file_name().and_then(|name| name.to_str()),
            "bytes": source.len(),
            "sha256": source_sha256,
            "read_count": 1,
            "source_text_persisted": false,
            "parsed_document_data_persisted": false
        },
        "identities": {
            "source_identity_blake3": hex(&source_identity),
            "source_revision_sha256": hex(&source_revision),
            "parser_sha256": parser_sha256,
            "qps_config_blake3": hex(&qps_config_identity)
        },
        "cache": {
            "storage": "process-local hashbrown map of Arc<QpsIndex>",
            "cold_index_builds": 2,
            "same_revision_lookup_count": CACHE_LOOKUPS + 1,
            "same_revision_pointer_identity_hits": CACHE_LOOKUPS + 1,
            "source_rename_invalidates": true,
            "parser_change_invalidates": true,
            "qps_config_change_invalidates": true,
            "source_edit_invalidates": true,
            "resident_generations_before_exit": cache.len(),
            "cache_persisted": false
        },
        "correctness": {
            "reference_and_memchr_parser_parity": true,
            "structure_validation": true,
            "baseline_qps_matches_b08": true,
            "baseline_qps_fingerprint_blake3": baseline_qps,
            "synthetic_edit_changes_qps_fingerprint": true,
            "edited_qps_fingerprint_blake3": edited_fingerprint,
            "cached_index_shared_by_arc_pointer": true
        },
        "measurements": {
            "cold_qps_build_micros": cold_build_micros,
            "same_revision_cache_lookups": CACHE_LOOKUPS,
            "same_revision_cache_lookup_total_micros": cache_lookup_micros,
            "same_revision_cache_lookup_ns_each": cache_lookup_micros as f64 * 1000.0 / CACHE_LOOKUPS as f64,
            "edited_revision_full_qps_rebuild_micros": edited_build_micros,
            "incremental_postings_update_claimed": false
        },
        "retention": {
            "source_text_persisted": false,
            "synthetic_edited_text_persisted": false,
            "parsed_document_data_persisted": false,
            "qps_indexes_persisted": false,
            "receipt_contains_source_text": false
        },
        "limitations": [
            "This is a one-file, one-process transient cache probe, not a durable refresh system.",
            "An edited source rebuilds the full QPS index; incremental posting updates are not implemented by this probe.",
            "Rename, deletion, authorization changes, multi-file generations, NER, graph, dense index, and atomic publication integration remain unqualified."
        ]
    });
    write_receipt(output_path, &receipt)?;
    println!(
        "PASS: qps_cache_hits={} cold_build_us={} edited_rebuild_us={} persisted=false",
        CACHE_LOOKUPS + 1,
        cold_build_micros,
        edited_build_micros
    );
    Ok(())
}

fn build_qps(
    source: &str,
    structure: &enoch_structure::Structure,
    fields: &[FieldConfig],
    config: QpsConfig,
) -> Result<QpsIndex> {
    let mut builder = QpsBuilder::new(fields.to_vec().into_boxed_slice(), config)?;
    for chapter in &structure.chapters {
        let field_texts = [&source[chapter.body_start..chapter.end]];
        builder.insert(DocumentInput {
            external_id: (u64::from(chapter.book) << 32) | u64::from(chapter.number),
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
                .take(QUERY_LIMIT)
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

fn config_identity(fields: &[FieldConfig], config: QpsConfig) -> [u8; 32] {
    let mut hasher = Hasher::new_derive_key("phoenix-forge/enoch-qps-cache-config-v1");
    for field in fields {
        hasher.update(&(field.name.len() as u64).to_le_bytes());
        hasher.update(field.name.as_bytes());
        hasher.update(&field.weight.to_bits().to_le_bytes());
        hasher.update(&field.length_normalization.to_bits().to_le_bytes());
        hasher.update(&field.exact_match_bonus.to_bits().to_le_bytes());
    }
    for value in [
        config.k1,
        config.coverage_floor,
        config.coverage_exponent,
        config.proximity_weight,
        config.order_weight,
        config.phrase_weight,
        config.segment_weight,
        config.proximity_decay_tokens,
        config.dense_simd_threshold,
    ] {
        hasher.update(&value.to_bits().to_le_bytes());
    }
    for value in [
        config.minimum_candidate_pool,
        config.candidate_pool_multiplier,
        config.maximum_candidate_pool,
        config.maximum_query_groups,
        config.maximum_expansions_per_group,
    ] {
        hasher.update(&(value as u64).to_le_bytes());
    }
    hasher.update(&config.learned_ranker.identity());
    hasher.update(&config.v3_exact_identifier_fields.to_le_bytes());
    *hasher.finalize().as_bytes()
}

fn source_identity(path: &Path) -> Result<[u8; 32]> {
    let canonical = path
        .canonicalize()
        .context("canonicalize source identity")?;
    let bytes = canonical.as_os_str().to_string_lossy();
    let mut hasher = Hasher::new_derive_key("phoenix-forge/enoch-qps-source-identity-v1");
    hasher.update(bytes.as_bytes());
    Ok(*hasher.finalize().as_bytes())
}

fn decode_hex_32(value: &str) -> Result<[u8; 32]> {
    ensure!(value.len() == 64, "expected 32-byte hexadecimal identity");
    let mut output = [0; 32];
    for (index, slot) in output.iter_mut().enumerate() {
        *slot = u8::from_str_radix(&value[index * 2..index * 2 + 2], 16)?;
    }
    Ok(output)
}

fn sha256(bytes: &[u8]) -> String {
    hex(&Sha256::digest(bytes))
}

fn sha256_array(bytes: &[u8]) -> [u8; 32] {
    Sha256::digest(bytes).into()
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|byte| format!("{byte:02x}")).collect()
}

fn elapsed_micros(start: Instant) -> u128 {
    start.elapsed().as_micros()
}

fn write_receipt(path: &Path, value: &Value) -> Result<()> {
    let parent = path.parent().context("receipt has no parent directory")?;
    fs::create_dir_all(parent).context("create receipt directory")?;
    ensure!(!path.exists(), "refusing to overwrite an existing receipt");
    let temp = path.with_extension("json.partial");
    let bytes = serde_json::to_vec_pretty(value)?;
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&temp)
        .context("create temporary receipt without overwriting")?;
    file.write_all(&bytes).context("write receipt")?;
    file.sync_all().context("sync receipt")?;
    drop(file);
    fs::rename(&temp, path).context("publish receipt without replacing an existing file")?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn qps_identity_changes_for_configuration_and_source_revision() {
        let fields = [FieldConfig::new("chapter", 1.0, 0.75, 0.0)];
        let config = QpsConfig::default();
        let base = CacheKey {
            source_identity: [1; 32],
            source_revision: [2; 32],
            parser: [3; 32],
            qps_config: config_identity(&fields, config),
        };
        let mut edited = base;
        edited.source_revision[0] ^= 1;
        assert_ne!(base, edited);

        let changed = QpsConfig {
            proximity_weight: config.proximity_weight + 0.01,
            ..config
        };
        let mut reconfigured = base;
        reconfigured.qps_config = config_identity(&fields, changed);
        assert_ne!(base, reconfigured);

        let mut renamed = base;
        renamed.source_identity[0] ^= 1;
        assert_ne!(base, renamed);
    }

    #[test]
    fn same_identity_reuses_the_exact_immutable_index() {
        let key = CacheKey {
            source_identity: [1; 32],
            source_revision: [2; 32],
            parser: [3; 32],
            qps_config: [4; 32],
        };
        let fields = [FieldConfig::new("chapter", 1.0, 0.75, 0.0)];
        let index = Arc::new(
            QpsBuilder::new(fields.to_vec().into_boxed_slice(), QpsConfig::default())
                .unwrap()
                .build()
                .unwrap(),
        );
        let mut cache = HashMap::new();
        cache.insert(key, Arc::clone(&index));
        let lookup = cache.get(&key).cloned().unwrap();
        assert!(Arc::ptr_eq(&index, &lookup));
    }
}
