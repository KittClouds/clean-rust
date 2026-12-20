use std::time::Instant;

use bytemuck::{bytes_of, pod_read_unaligned};
use memory_ascent_bc1::{Database, PayloadRange, RevisionRef};
use phoenix_memory_embeddings::{EmbeddingPageHeaderV1, EmbeddingRowV1, VerifiedEmbeddingPagesV1};
use phoenix_turboquant::{
    ExactSearchScratch, SearchHit, SearchKernel, SearchScratch, VerifiedQuantizedIndex,
    exact_rerank_candidates_into,
};
use phoenix_turboquant_owned::{SearchKernel as OwnedKernel, SearchScratch as OwnedScratch};
use serde::Serialize;
use sha2::{Digest, Sha256};

use crate::fixture::{DIMENSION, Fixture, OUTPUT_K, QUERIES_PER_WIDTH, ROWS, TOP_K};
use crate::persistence::{
    GenerationState, StoredFixture, hex, inspect_generation, owned_authority,
};

#[derive(Clone, Copy, Debug, Serialize)]
pub struct TimingSummary {
    pub samples: usize,
    pub p50_us: f64,
    pub p95_us: f64,
    pub mean_us: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct WidthComparison {
    pub bits: u8,
    pub queries: usize,
    pub generation_state_at_access: GenerationState,
    pub historical_read_explicitly_allowed: bool,
    pub exact_page_bytes: u64,
    pub quantized_bytes: u64,
    pub p0_activation_us: u64,
    pub p0_search: TimingSummary,
    pub p0_dense_rerank: TimingSummary,
    pub p1_sqlite_read_and_activation_us: u64,
    pub p1_search: TimingSummary,
    pub p1_dense_rerank: TimingSummary,
    pub p2_metadata_activation_us: u64,
    pub p2_search: TimingSummary,
    pub p2_verified_exact_batch: TimingSummary,
    pub p0_p1_candidate_identity_exact: bool,
    pub p0_p1_rerank_exact: bool,
    pub p0_p2_rerank_exact: bool,
    pub candidates_per_query: usize,
    pub p1_full_exact_numeric_bytes_retained: u64,
    pub p1_full_exact_slab_dropped_before_p2: bool,
    pub p2_exact_numeric_bytes_returned: u64,
    pub p2_exact_bytes_hashed: u64,
    pub p2_sqlite_blob_batches: usize,
    pub p2_range_count: u64,
    pub p1_quantized_bytes_copied_to_aligned_activation: u64,
    pub p1_exact_bytes_decoded: u64,
    pub p2_metadata_bytes_retained: u64,
    pub f32_exact_results_match_all_queries: bool,
    pub byte_integrity_verified: bool,
    pub sqlite_exact_revision: String,
    pub sqlite_quantized_revision: String,
}

#[derive(Clone, Copy, Debug)]
struct Hit {
    row: usize,
    subject_id: u64,
    score: f32,
}

pub fn compare_width(
    db_path: &std::path::Path,
    fixture: &Fixture,
    stored: &StoredFixture,
    bits: u8,
) -> Result<WidthComparison, Box<dyn std::error::Error>> {
    let width_index = match bits {
        2 => 0,
        4 => 1,
        _ => return Err("unsupported width".into()),
    };
    let (bits_at_path, quantized_path) = &fixture.quantized_paths[width_index];
    if *bits_at_path != bits {
        return Err("quantized fixture order changed".into());
    }

    let p0_started = Instant::now();
    let exact_pages = VerifiedEmbeddingPagesV1::open(&fixture.exact_path)?;
    let p0_index = VerifiedQuantizedIndex::open_expected(
        quantized_path,
        Some(phoenix_turboquant::ArtifactAuthority::from_embedding_header(exact_pages.header())),
    )?;
    let p0_activation_us = elapsed_us(p0_started);
    ensure_page_identity(fixture, &exact_pages)?;

    let mut p0_candidates = Vec::with_capacity(QUERIES_PER_WIDTH);
    let mut p0_exact = Vec::with_capacity(QUERIES_PER_WIDTH);
    let mut p0_search_ns = Vec::with_capacity(QUERIES_PER_WIDTH);
    let mut p0_rerank_ns = Vec::with_capacity(QUERIES_PER_WIDTH);
    {
        let mut search_scratch = SearchScratch::new(DIMENSION, TOP_K);
        let mut candidates = Vec::with_capacity(TOP_K);
        let mut exact_scratch = ExactSearchScratch::new(OUTPUT_K);
        let mut reranked = Vec::with_capacity(OUTPUT_K);
        let ids: Vec<_> = exact_pages
            .rows()?
            .iter()
            .map(|row| row.subject_id)
            .collect();
        let vectors = exact_pages.vectors()?;
        for query in &fixture.queries {
            let start = Instant::now();
            p0_index.search_into(
                query,
                TOP_K,
                SearchKernel::Auto,
                &mut search_scratch,
                &mut candidates,
            )?;
            p0_search_ns.push(start.elapsed().as_nanos());
            let hits: Vec<_> = candidates
                .iter()
                .map(|hit| Hit {
                    row: hit.row,
                    subject_id: hit.subject_id,
                    score: hit.score,
                })
                .collect();
            let start = Instant::now();
            exact_rerank_candidates_into(
                vectors,
                &ids,
                DIMENSION,
                query,
                &candidates,
                OUTPUT_K,
                &mut exact_scratch,
                &mut reranked,
            )?;
            p0_rerank_ns.push(start.elapsed().as_nanos());
            p0_candidates.push(hits);
            p0_exact.push(
                reranked
                    .iter()
                    .map(|hit| Hit {
                        row: hit.row,
                        subject_id: hit.subject_id,
                        score: hit.score,
                    })
                    .collect::<Vec<_>>(),
            );
        }
    }
    drop(exact_pages);
    drop(p0_index);

    let mut db = Database::open(db_path)?;
    let generation = &stored.generations[width_index];
    let generation_inspection = inspect_generation(&db, generation, &stored.active_resource)?;
    let historical_read_explicitly_allowed = generation_inspection.state == GenerationState::Stale
        && generation_inspection.readable(true)
        && !generation_inspection.readable(false);
    if !generation_inspection.readable(true) {
        return Err(format!(
            "generation {:?} is not readable under current/historical policy",
            generation_inspection.state
        )
        .into());
    }
    if generation_inspection.state == GenerationState::Stale && !historical_read_explicitly_allowed
    {
        return Err(
            "stale generation was opened without explicit historical-read authorization".into(),
        );
    }
    let p1_started = Instant::now();
    let exact_revision = db.get_revision(&stored.exact)?;
    verify_revision_bytes(&exact_revision.payload, &exact_revision.payload_digest)?;
    let header = read_header(&exact_revision.payload)?;
    validate_exact_page_identity(fixture, &exact_revision.payload, &header)?;
    let rows = read_rows(&exact_revision.payload, &header)?;
    let exact_values = read_vector_values(&exact_revision.payload, &header)?;
    let quant_revision = db.get_revision(&stored.quantized[width_index])?;
    verify_revision_bytes(&quant_revision.payload, &quant_revision.payload_digest)?;
    let expected_authority = owned_authority(&header);
    let p1_index = phoenix_turboquant_owned::VerifiedQuantizedIndex::open_owned_bytes(
        &quant_revision.payload,
        Some(expected_authority),
    )?;
    let p1_sqlite_read_and_activation_us = elapsed_us(p1_started);
    let p1_q_copy_bytes = u64::try_from(quant_revision.payload.len())?;
    let p1_exact_bytes_decoded = u64::try_from(
        exact_values
            .len()
            .checked_mul(4)
            .ok_or("exact bytes overflow")?,
    )?;
    if exact_values.len() != fixture.vector_value_count
        || <[u8; 32]>::from(Sha256::digest(bytemuck::cast_slice(&exact_values)))
            != fixture.vector_values_sha256
    {
        return Err("SQLite exact values differ from pinned P0 fixture".into());
    }
    if rows.len() != fixture.rows.len()
        || rows.iter().zip(&fixture.rows).any(|(a, b)| {
            a.subject_id != b.subject_id
                || a.source_id != b.source_id
                || a.source_start != b.source_start
                || a.source_end != b.source_end
        })
    {
        return Err("SQLite row correspondence differs from P0 fixture".into());
    }

    let mut p1_candidates = Vec::with_capacity(QUERIES_PER_WIDTH);
    let mut p1_exact = Vec::with_capacity(QUERIES_PER_WIDTH);
    let mut p1_search_ns = Vec::with_capacity(QUERIES_PER_WIDTH);
    let mut p1_rerank_ns = Vec::with_capacity(QUERIES_PER_WIDTH);
    {
        let mut search_scratch = OwnedScratch::new(DIMENSION, TOP_K);
        let mut candidates = Vec::with_capacity(TOP_K);
        let mut exact_scratch = ExactSearchScratch::new(OUTPUT_K);
        let mut reranked = Vec::with_capacity(OUTPUT_K);
        let ids: Vec<_> = rows.iter().map(|row| row.subject_id).collect();
        for query in &fixture.queries {
            let start = Instant::now();
            p1_index.search_into(
                query,
                TOP_K,
                OwnedKernel::Auto,
                &mut search_scratch,
                &mut candidates,
            )?;
            p1_search_ns.push(start.elapsed().as_nanos());
            let canonical_candidates: Vec<_> = candidates
                .iter()
                .map(|hit| SearchHit {
                    row: hit.row,
                    subject_id: hit.subject_id,
                    score: hit.score,
                })
                .collect();
            let hits: Vec<Hit> = canonical_candidates
                .iter()
                .map(|hit| Hit {
                    row: hit.row,
                    subject_id: hit.subject_id,
                    score: hit.score,
                })
                .collect();
            p1_candidates.push(hits);
            let start = Instant::now();
            exact_rerank_candidates_into(
                &exact_values,
                &ids,
                DIMENSION,
                query,
                &canonical_candidates,
                OUTPUT_K,
                &mut exact_scratch,
                &mut reranked,
            )?;
            p1_rerank_ns.push(start.elapsed().as_nanos());
            p1_exact.push(
                reranked
                    .iter()
                    .map(|hit| Hit {
                        row: hit.row,
                        subject_id: hit.subject_id,
                        score: hit.score,
                    })
                    .collect::<Vec<_>>(),
            );
        }
    }

    let exact_payload_len = exact_revision.payload_length;
    drop(exact_values);
    drop(rows);
    drop(exact_revision);
    drop(quant_revision);
    let p1_full_exact_slab_dropped_before_p2 = true;

    let metadata_started = Instant::now();
    let metadata_length = usize::try_from(header.vectors_offset)?;
    let metadata = db
        .read_verified_blob_ranges(
            &stored.exact,
            &[PayloadRange {
                offset: 0,
                length: metadata_length,
            }],
        )?
        .into_iter()
        .next()
        .ok_or("missing verified exact metadata range")?;
    let p2_header = read_header(&metadata)?;
    let p2_rows = read_rows(&metadata, &p2_header)?;
    if p2_header.row_count as usize != ROWS || p2_rows.len() != ROWS {
        return Err("P2 metadata population mismatch".into());
    }
    let p2_metadata_activation_us = elapsed_us(metadata_started);
    let p2_metadata_bytes_retained = metadata.len() as u64;

    let mut p2_exact = Vec::with_capacity(QUERIES_PER_WIDTH);
    let mut p2_search_ns = Vec::with_capacity(QUERIES_PER_WIDTH);
    let mut p2_exact_ns = Vec::with_capacity(QUERIES_PER_WIDTH);
    let mut p2_hashed_bytes = exact_payload_len;
    let mut p2_returned_bytes = 0_u64;
    let mut p2_ranges = 1_u64;
    {
        let mut search_scratch = OwnedScratch::new(DIMENSION, TOP_K);
        let mut candidates = Vec::with_capacity(TOP_K);
        let mut exact_scratch = ExactSearchScratch::new(OUTPUT_K);
        let mut reranked = Vec::with_capacity(OUTPUT_K);
        for query in &fixture.queries {
            let start = Instant::now();
            p1_index.search_into(
                query,
                TOP_K,
                OwnedKernel::Auto,
                &mut search_scratch,
                &mut candidates,
            )?;
            p2_search_ns.push(start.elapsed().as_nanos());
            let mut ordered: Vec<_> = candidates
                .iter()
                .map(|hit| Hit {
                    row: hit.row,
                    subject_id: hit.subject_id,
                    score: hit.score,
                })
                .collect();
            ordered.sort_by_key(|hit| hit.row);
            let ranges: Vec<_> = ordered
                .iter()
                .map(|hit| {
                    let row = p2_rows
                        .get(hit.row)
                        .ok_or("candidate row outside verified metadata")?;
                    if row.subject_id != hit.subject_id {
                        return Err(
                            "quantized candidate identity differs from exact metadata".into()
                        );
                    }
                    let relative = row
                        .vector_start
                        .checked_mul(4)
                        .ok_or("vector offset overflow")?;
                    let offset = p2_header
                        .vectors_offset
                        .checked_add(relative)
                        .ok_or("vector offset overflow")?;
                    Ok(PayloadRange {
                        offset,
                        length: DIMENSION.checked_mul(4).ok_or("vector length overflow")?,
                    })
                })
                .collect::<Result<Vec<_>, Box<dyn std::error::Error>>>()?;
            let start = Instant::now();
            let exact_rows = db.read_verified_blob_ranges(&stored.exact, &ranges)?;
            p2_exact_ns.push(start.elapsed().as_nanos());
            p2_hashed_bytes = p2_hashed_bytes
                .checked_add(exact_payload_len)
                .ok_or("hash byte counter overflow")?;
            p2_ranges += ranges.len() as u64;
            let mut local_vectors = Vec::with_capacity(TOP_K * DIMENSION);
            let mut local_ids = Vec::with_capacity(TOP_K);
            let mut local_candidates = Vec::with_capacity(TOP_K);
            let mut original_rows = Vec::with_capacity(TOP_K);
            for (local, (candidate, bytes)) in ordered.iter().zip(exact_rows.iter()).enumerate() {
                if bytes.len() != DIMENSION * 4 {
                    return Err("short exact vector range".into());
                }
                for chunk in bytes.chunks_exact(4) {
                    local_vectors.push(f32::from_le_bytes(chunk.try_into()?));
                }
                local_ids.push(candidate.subject_id);
                local_candidates.push(SearchHit {
                    row: local,
                    subject_id: candidate.subject_id,
                    score: candidate.score,
                });
                original_rows.push(candidate.row);
                p2_returned_bytes += bytes.len() as u64;
            }
            exact_rerank_candidates_into(
                &local_vectors,
                &local_ids,
                DIMENSION,
                query,
                &local_candidates,
                OUTPUT_K,
                &mut exact_scratch,
                &mut reranked,
            )?;
            p2_exact.push(
                reranked
                    .iter()
                    .map(|hit| Hit {
                        row: original_rows[hit.row],
                        subject_id: hit.subject_id,
                        score: hit.score,
                    })
                    .collect::<Vec<_>>(),
            );
        }
    }

    let p0_p1_candidate_identity_exact = p0_candidates
        .iter()
        .zip(&p1_candidates)
        .all(|(a, b)| same_hits(a, b));
    let p0_p1_rerank_exact = p0_exact.iter().zip(&p1_exact).all(|(a, b)| same_hits(a, b));
    let p0_p2_rerank_exact = p0_exact.iter().zip(&p2_exact).all(|(a, b)| same_hits(a, b));
    if !p0_p1_candidate_identity_exact || !p0_p1_rerank_exact || !p0_p2_rerank_exact {
        return Err("physical access arm changed candidate or exact rerank output".into());
    }
    Ok(WidthComparison {
        bits,
        queries: fixture.queries.len(),
        generation_state_at_access: generation_inspection.state,
        historical_read_explicitly_allowed,
        exact_page_bytes: std::fs::metadata(&fixture.exact_path)?.len(),
        quantized_bytes: std::fs::metadata(quantized_path)?.len(),
        p0_activation_us,
        p0_search: summarize(&p0_search_ns),
        p0_dense_rerank: summarize(&p0_rerank_ns),
        p1_sqlite_read_and_activation_us,
        p1_search: summarize(&p1_search_ns),
        p1_dense_rerank: summarize(&p1_rerank_ns),
        p2_metadata_activation_us,
        p2_search: summarize(&p2_search_ns),
        p2_verified_exact_batch: summarize(&p2_exact_ns),
        p0_p1_candidate_identity_exact,
        p0_p1_rerank_exact,
        p0_p2_rerank_exact,
        candidates_per_query: TOP_K,
        p1_full_exact_numeric_bytes_retained: p1_exact_bytes_decoded,
        p1_full_exact_slab_dropped_before_p2,
        p2_exact_numeric_bytes_returned: p2_returned_bytes,
        p2_exact_bytes_hashed: p2_hashed_bytes,
        p2_sqlite_blob_batches: fixture.queries.len() + 1,
        p2_range_count: p2_ranges,
        p1_quantized_bytes_copied_to_aligned_activation: p1_q_copy_bytes,
        p1_exact_bytes_decoded,
        p2_metadata_bytes_retained,
        f32_exact_results_match_all_queries: p0_p1_rerank_exact && p0_p2_rerank_exact,
        byte_integrity_verified: true,
        sqlite_exact_revision: stored.exact.revision_id.clone(),
        sqlite_quantized_revision: stored.quantized[width_index].revision_id.clone(),
    })
}

fn ensure_page_identity(
    fixture: &Fixture,
    pages: &VerifiedEmbeddingPagesV1,
) -> Result<(), Box<dyn std::error::Error>> {
    let vectors = pages.vectors()?;
    if pages.header().artifact_hash != fixture.header.artifact_hash
        || pages.rows()?.len() != fixture.rows.len()
        || vectors.len() != fixture.vector_value_count
        || <[u8; 32]>::from(Sha256::digest(bytemuck::cast_slice(vectors)))
            != fixture.vector_values_sha256
    {
        return Err("P0 reopened exact page differs from generated fixture".into());
    }
    Ok(())
}

fn verify_revision_bytes(
    payload: &[u8],
    expected: &[u8; 32],
) -> Result<(), Box<dyn std::error::Error>> {
    let actual: [u8; 32] = Sha256::digest(payload).into();
    if &actual != expected {
        return Err("SQLite payload digest does not match revision".into());
    }
    Ok(())
}

fn read_header(bytes: &[u8]) -> Result<EmbeddingPageHeaderV1, Box<dyn std::error::Error>> {
    let size = std::mem::size_of::<EmbeddingPageHeaderV1>();
    let header = bytes.get(..size).ok_or("short PHXEM001 header")?;
    Ok(pod_read_unaligned(header))
}

fn read_rows(
    bytes: &[u8],
    header: &EmbeddingPageHeaderV1,
) -> Result<Vec<EmbeddingRowV1>, Box<dyn std::error::Error>> {
    let start = usize::try_from(header.rows_offset)?;
    let end = start
        .checked_add(usize::try_from(header.rows_len)?)
        .ok_or("row range overflow")?;
    let source = bytes
        .get(start..end)
        .ok_or("row bytes absent from SQLite range")?;
    let width = std::mem::size_of::<EmbeddingRowV1>();
    if source.len() % width != 0 {
        return Err("PHXEM001 rows have partial record".into());
    }
    Ok(source
        .chunks_exact(width)
        .map(pod_read_unaligned::<EmbeddingRowV1>)
        .collect())
}

fn read_vector_values(
    bytes: &[u8],
    header: &EmbeddingPageHeaderV1,
) -> Result<Vec<f32>, Box<dyn std::error::Error>> {
    let start = usize::try_from(header.vectors_offset)?;
    let end = start
        .checked_add(usize::try_from(header.vectors_len)?)
        .ok_or("vector range overflow")?;
    let source = bytes
        .get(start..end)
        .ok_or("vector bytes absent from SQLite payload")?;
    if source.len() % 4 != 0 {
        return Err("partial f32 in exact vector slab".into());
    }
    let mut values = Vec::with_capacity(source.len() / 4);
    for chunk in source.chunks_exact(4) {
        values.push(f32::from_le_bytes(chunk.try_into()?));
    }
    if values.iter().any(|value| !value.is_finite()) {
        return Err("non-finite exact vector value".into());
    }
    Ok(values)
}

fn validate_exact_page_identity(
    fixture: &Fixture,
    bytes: &[u8],
    header: &EmbeddingPageHeaderV1,
) -> Result<(), Box<dyn std::error::Error>> {
    if header.artifact_hash != fixture.header.artifact_hash
        || bytes.get(..std::mem::size_of::<EmbeddingPageHeaderV1>())
            != Some(bytes_of(&fixture.header))
        || header.row_count as usize != fixture.rows.len()
        || header.dimension as usize != DIMENSION
    {
        return Err("SQLite PHXEM001 passport differs from P0 validated page".into());
    }
    Ok(())
}

fn same_hits(a: &[Hit], b: &[Hit]) -> bool {
    a.len() == b.len()
        && a.iter().zip(b).all(|(left, right)| {
            left.row == right.row
                && left.subject_id == right.subject_id
                && left.score.to_bits() == right.score.to_bits()
        })
}

fn summarize(values: &[u128]) -> TimingSummary {
    let mut sorted = values.to_vec();
    sorted.sort_unstable();
    let percentile = |fraction: f64| -> f64 {
        let index = ((sorted.len() as f64 * fraction).ceil() as usize)
            .saturating_sub(1)
            .min(sorted.len() - 1);
        sorted[index] as f64 / 1000.0
    };
    TimingSummary {
        samples: sorted.len(),
        p50_us: percentile(0.50),
        p95_us: percentile(0.95),
        mean_us: sorted.iter().sum::<u128>() as f64 / sorted.len() as f64 / 1000.0,
    }
}

fn elapsed_us(start: Instant) -> u64 {
    start.elapsed().as_micros().min(u128::from(u64::MAX)) as u64
}

pub fn payload_sha(path: &std::path::Path) -> Result<String, Box<dyn std::error::Error>> {
    Ok(hex(&Sha256::digest(std::fs::read(path)?)))
}

pub fn compare_revision(
    db: &Database,
    reference: &RevisionRef,
) -> Result<[u8; 32], Box<dyn std::error::Error>> {
    let revision = db.get_revision(reference)?;
    let digest: [u8; 32] = Sha256::digest(&revision.payload).into();
    if digest != revision.payload_digest {
        return Err("revision digest mismatch".into());
    }
    Ok(digest)
}
