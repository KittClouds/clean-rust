use std::error::Error;
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};
use std::time::Instant;

use phoenix_memory_embeddings::{
    write_embedding_pages_new, EmbeddingPageWriteAuthority, EmbeddingRowV1, ROW_FLAG_NORMALIZED,
};
use phoenix_turboquant::{
    exact_rerank_candidates_into, exact_search_into, write_quantized_artifact_new,
    ArtifactAuthority, ExactSearchScratch, SearchHit, SearchKernel, SearchScratch,
    VerifiedQuantizedIndex,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

const DIMENSION: usize = 768;
const QUERY_COUNT: usize = 32;
const TOP_K: usize = 64;
const REPEATS: usize = 3;
const SMALL_ROWS: usize = 256;
const LARGE_ROWS: usize = 4_096;
const TOP1_NUMERICAL_AMBIGUITY_EPSILON: f64 = 1.0e-6;

#[derive(Clone, Copy, Debug, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Geometry {
    Isotropic,
    Clustered,
    Anisotropic,
    NearTied,
}

impl Geometry {
    const ALL: [Self; 4] = [
        Self::Isotropic,
        Self::Clustered,
        Self::Anisotropic,
        Self::NearTied,
    ];

    fn name(self) -> &'static str {
        match self {
            Self::Isotropic => "isotropic",
            Self::Clustered => "clustered",
            Self::Anisotropic => "anisotropic",
            Self::NearTied => "near_tied",
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct MemorySnapshot {
    working_set_bytes: Option<u64>,
    private_usage_bytes: Option<u64>,
    peak_working_set_bytes: Option<u64>,
    peak_pagefile_usage_bytes: Option<u64>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct MemorySample {
    case_id: String,
    phase: String,
    process: MemorySnapshot,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct CaseResult {
    case_id: String,
    geometry: Geometry,
    rows: usize,
    dimension: usize,
    seed: u64,
    bits: u8,
    source_page_path: String,
    quantized_path: String,
    source_page_bytes: u64,
    quantized_bytes: u64,
    f32_vector_bytes: u64,
    compression_ratio_with_ids_and_scales: f64,
    source_page_sha256: String,
    quantized_sha256: String,
    vector_construction_ms: f64,
    exact_page_create_verify_ms: f64,
    quantized_encode_publish_verify_ms: f64,
    construction_ms: f64,
    reopen_ms: f64,
    exact_search_p50_us: f64,
    exact_search_p95_us: f64,
    quantized_search_p50_us: f64,
    quantized_search_p95_us: f64,
    exact_rerank_64_to_10_p50_us: f64,
    exact_rerank_64_to_10_p95_us: f64,
    execution_policy: String,
    resolved_kernel: String,
    exact_top1_agreement: usize,
    exact_top1_denominator_excluding_ties: usize,
    exact_top1_in_quantized_top64: usize,
    exact_top1_in_quantized_top64_denominator: usize,
    exact_top1_numerically_ambiguous_queries: usize,
    recall_at_10_in_top64_sum: f64,
    recall_at_64_sum: f64,
    exact_top1_after_rerank_64: usize,
    exact_top1_after_rerank_denominator_excluding_ties: usize,
    exact_kernel_top1_after_rerank_64: usize,
    exact_kernel_top1_after_rerank_denominator: usize,
    reranked_recall_at_10_sum: f64,
    exact_top1_tie_queries: usize,
    top64_candidate_score_mae: f64,
    top64_candidate_score_p95_abs_error: f64,
    output_deterministic: bool,
    output_digest: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct NumericalReceipt {
    schema: String,
    identity: String,
    status: String,
    implementation: String,
    test_contract: String,
    dimensions: Vec<usize>,
    query_count_per_case: usize,
    top_k: usize,
    seeds: Vec<u64>,
    geometries: Vec<Geometry>,
    cases: Vec<CaseResult>,
    memory_samples: Vec<MemorySample>,
    host: HostInfo,
    integrity_controls: IntegrityControls,
    exact_reference: String,
    limitations: Vec<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct HostInfo {
    os: String,
    architecture: String,
    logical_threads: usize,
    avx2_available: bool,
    rustc: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct IntegrityControls {
    invalid_dimension_rejected: bool,
    non_finite_input_rejected: bool,
    wrong_authority_rejected: bool,
    code_corruption_rejected: bool,
    replay_matches_within_process: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct ReplayReceipt {
    schema: String,
    status: String,
    numerical_receipt_sha256: String,
    source_pages_opened: usize,
    quantized_artifacts_opened: usize,
    output_replays_matched: usize,
    output_replays_expected: usize,
    source_open_ms_p50: f64,
    source_open_ms_p95: f64,
    quantized_open_ms_p50: f64,
    quantized_open_ms_p95: f64,
    mismatches: Vec<String>,
    memory: MemorySnapshot,
}

struct Rng(u64);

impl Rng {
    fn next_u64(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    fn unit(&mut self) -> f64 {
        ((self.next_u64() >> 11) as f64 + 0.5) / ((1u64 << 53) as f64)
    }

    fn normal(&mut self) -> f32 {
        let radius = (-2.0 * self.unit().ln()).sqrt();
        let angle = std::f64::consts::TAU * self.unit();
        (radius * angle.cos()) as f32
    }

    fn index(&mut self, limit: usize) -> usize {
        (self.next_u64() % limit as u64) as usize
    }
}

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let mode = args.next().unwrap_or_else(|| "build".to_owned());
    let root = PathBuf::from(
        args.next()
            .ok_or("usage: vector-anatomy <build|replay> <run-dir>")?,
    );
    match mode.as_str() {
        "build" => build_probe(&root),
        "replay" => replay_probe(&root),
        _ => Err(format!("unknown mode: {mode}").into()),
    }
}

fn build_probe(root: &Path) -> Result<(), Box<dyn Error>> {
    if root.exists() && root.join("II-02A-NUMERICAL-FIDELITY.json").exists() {
        return Err("refusing to overwrite an existing numerical receipt".into());
    }
    fs::create_dir_all(root.join("data"))?;
    fs::create_dir_all(root.join("results"))?;
    let mut cases = Vec::new();
    let mut memory_samples = Vec::new();
    let mut integrity_controls = run_integrity_controls(root)?;

    for geometry in Geometry::ALL {
        for rows in [SMALL_ROWS, LARGE_ROWS] {
            let case_id = format!("{}-{rows}-d{DIMENSION}", geometry.name());
            let seed = 20_261_204 + rows as u64 + geometry as u64;
            let case_dir = root.join("data").join(&case_id);
            fs::create_dir_all(&case_dir)?;
            memory_samples.push(sample(&case_id, "before_vector_construction"));

            let build_start = Instant::now();
            let vectors = make_vectors(geometry, rows, DIMENSION, seed);
            let vector_construction_ms = millis(build_start.elapsed());
            memory_samples.push(sample(&case_id, "vectors_constructed"));
            let ids: Vec<u64> = (1..=rows as u64).collect();
            let source_rows = embedding_rows(rows, DIMENSION, seed);
            let source_path = case_dir.join("source.phxe1");
            let source_authority = embedding_authority(seed, DIMENSION);
            let source_start = Instant::now();
            let pages =
                write_embedding_pages_new(&source_path, source_authority, &source_rows, &vectors)?;
            let source_write_ms = millis(source_start.elapsed());
            let source_page_bytes = fs::metadata(&source_path)?.len();
            let source_page_sha256 = sha256_file(&source_path)?;
            drop(source_rows);
            drop(vectors);
            memory_samples.push(sample(
                &case_id,
                "exact_backing_mmap_verified_and_input_released",
            ));
            let exact_vectors = pages.vectors()?;
            let queries =
                make_queries(geometry, rows, DIMENSION, seed ^ 0xA5A5_5A5A, exact_vectors);
            let mut source_digest_check = sha2::Sha256::new();
            source_digest_check.update(bytemuck_free_bytes(exact_vectors));
            let source_vectors_digest = format!("{:x}", source_digest_check.finalize());

            for bits in [2, 4] {
                let quantized_path = case_dir.join(format!("quantized-{bits}bit.phxq1"));
                let authority = ArtifactAuthority::from_embedding_header(pages.header());
                let build_start = Instant::now();
                let initial = write_quantized_artifact_new(
                    &quantized_path,
                    authority,
                    &ids,
                    exact_vectors,
                    DIMENSION,
                    bits,
                )?;
                let quantized_encode_publish_verify_ms = millis(build_start.elapsed());
                let construction_ms =
                    vector_construction_ms + source_write_ms + quantized_encode_publish_verify_ms;
                let quantized_bytes = fs::metadata(&quantized_path)?.len();
                let quantized_sha256 = sha256_file(&quantized_path)?;
                let execution_policy = format!("{:?}", initial.recommended_execution());
                drop(initial);
                let reopen_start = Instant::now();
                let index =
                    VerifiedQuantizedIndex::open_expected(&quantized_path, Some(authority))?;
                let reopen_ms = millis(reopen_start.elapsed());
                memory_samples.push(sample(
                    &case_id,
                    &format!("{bits}bit_index_reopened_and_verified"),
                ));

                let quality = measure_quality(&index, exact_vectors, &ids, &queries)?;
                let performance = measure_search(&index, exact_vectors, &ids, &queries)?;
                let mut digest = blake3::Hasher::new();
                digest.update(&bits.to_le_bytes());
                digest.update(source_vectors_digest.as_bytes());
                let mut replay_scratch = SearchScratch::new(DIMENSION, TOP_K);
                let mut replay_output = Vec::with_capacity(TOP_K);
                for query in &queries {
                    index.search_into(
                        &query.values,
                        TOP_K,
                        SearchKernel::Auto,
                        &mut replay_scratch,
                        &mut replay_output,
                    )?;
                    update_output_digest(&mut digest, &replay_output);
                }
                let output_digest = digest.finalize().to_hex().to_string();
                memory_samples.push(sample(
                    &case_id,
                    &format!("{bits}bit_search_workspace_warm"),
                ));

                let result = CaseResult {
                    case_id: case_id.clone(),
                    geometry,
                    rows,
                    dimension: DIMENSION,
                    seed,
                    bits,
                    source_page_path: relative_path(root, &source_path),
                    quantized_path: relative_path(root, &quantized_path),
                    source_page_bytes,
                    quantized_bytes,
                    f32_vector_bytes: (rows * DIMENSION * 4) as u64,
                    compression_ratio_with_ids_and_scales: (rows * DIMENSION * 4) as f64
                        / quantized_bytes as f64,
                    source_page_sha256: source_page_sha256.clone(),
                    quantized_sha256,
                    vector_construction_ms,
                    exact_page_create_verify_ms: source_write_ms,
                    quantized_encode_publish_verify_ms,
                    construction_ms,
                    reopen_ms,
                    exact_search_p50_us: performance.exact_p50_us,
                    exact_search_p95_us: performance.exact_p95_us,
                    quantized_search_p50_us: performance.quantized_p50_us,
                    quantized_search_p95_us: performance.quantized_p95_us,
                    exact_rerank_64_to_10_p50_us: performance.rerank_p50_us,
                    exact_rerank_64_to_10_p95_us: performance.rerank_p95_us,
                    execution_policy: execution_policy.clone(),
                    resolved_kernel: performance.resolved_kernel,
                    exact_top1_agreement: quality.exact_top1_agreement,
                    exact_top1_denominator_excluding_ties: quality.top1_denominator,
                    exact_top1_in_quantized_top64: quality.exact_top1_in_shortlist,
                    exact_top1_in_quantized_top64_denominator: queries.len(),
                    exact_top1_numerically_ambiguous_queries: quality.numerically_ambiguous_queries,
                    recall_at_10_in_top64_sum: quality.recall10_sum,
                    recall_at_64_sum: quality.recall64_sum,
                    exact_top1_after_rerank_64: quality.reranked_top1,
                    exact_top1_after_rerank_denominator_excluding_ties: quality
                        .reranked_top1_denominator,
                    exact_kernel_top1_after_rerank_64: quality.exact_kernel_top1_after_rerank,
                    exact_kernel_top1_after_rerank_denominator: queries.len(),
                    reranked_recall_at_10_sum: quality.reranked_recall10_sum,
                    exact_top1_tie_queries: quality.tie_queries,
                    top64_candidate_score_mae: quality.score_mae,
                    top64_candidate_score_p95_abs_error: quality.score_p95,
                    output_deterministic: performance.deterministic,
                    output_digest,
                };
                cases.push(result);
                drop(replay_output);
                drop(replay_scratch);
                drop(index);
                memory_samples.push(sample(
                    &case_id,
                    &format!("{bits}bit_index_and_workspace_released"),
                ));
            }
            drop(pages);
            memory_samples.push(sample(&case_id, "source_mapping_released"));
        }
    }

    integrity_controls.replay_matches_within_process =
        cases.iter().all(|case| case.output_deterministic);

    let receipt = NumericalReceipt {
        schema: "memory-ascent-ii-02a-numerical-fidelity/v2".into(),
        identity: "II-02A-DEV-V03".into(),
        status: "MEASURED_DEVELOPMENT_PROBE".into(),
        implementation: "local phoenix-turboquant path dependency; no model or inference runtime".into(),
        test_contract: "2 populations x 4 geometries x 2 bit widths; 32 queries per case; top-64 quantized candidates; 3 timing repeats per query".into(),
        dimensions: vec![DIMENSION],
        query_count_per_case: QUERY_COUNT,
        top_k: TOP_K,
        seeds: vec![20_261_204 + SMALL_ROWS as u64, 20_261_204 + LARGE_ROWS as u64],
        geometries: Geometry::ALL.to_vec(),
        cases,
        memory_samples,
        host: host_info(),
        integrity_controls,
        exact_reference: "independent f64 dot products over the exact mmap-backed .phxe1 values; descending score and ascending row index for exact ties".into(),
        limitations: vec![
            "Synthetic vector geometry is not semantic retrieval quality.".into(),
            "This bounded pass does not qualify production corpus traffic, embedding models, power-loss durability, or a persistent SQLite vector layout.".into(),
            "Process memory snapshots are process-level Windows counters; mapped residency is not equivalent to private heap allocation.".into(),
            "Construction time includes vector generation, exact-page write/verification, quantized encode/write/open verification; component phase timings are also preserved in case measurements only for exact page and quantized open.".into(),
        ],
    };
    let receipt_path = root.join("results").join("II-02A-NUMERICAL-FIDELITY.json");
    fs::write(&receipt_path, serde_json::to_vec_pretty(&receipt)?)?;
    println!("receipt={}", receipt_path.display());
    Ok(())
}

struct Quality {
    exact_top1_agreement: usize,
    top1_denominator: usize,
    exact_top1_in_shortlist: usize,
    recall10_sum: f64,
    recall64_sum: f64,
    reranked_top1: usize,
    reranked_top1_denominator: usize,
    exact_kernel_top1_after_rerank: usize,
    reranked_recall10_sum: f64,
    tie_queries: usize,
    numerically_ambiguous_queries: usize,
    score_mae: f64,
    score_p95: f64,
}

fn measure_quality(
    index: &VerifiedQuantizedIndex,
    vectors: &[f32],
    ids: &[u64],
    queries: &[Query],
) -> Result<Quality, Box<dyn Error>> {
    let mut scratch = SearchScratch::new(DIMENSION, TOP_K);
    let mut output = Vec::with_capacity(TOP_K);
    let mut rerank_scratch = ExactSearchScratch::new(10);
    let mut reranked = Vec::with_capacity(10);
    let mut exact_top1_agreement = 0;
    let mut top1_denominator = 0;
    let mut exact_top1_in_shortlist = 0;
    let mut recall10_sum = 0.0;
    let mut recall64_sum = 0.0;
    let mut reranked_top1 = 0;
    let mut reranked_top1_denominator = 0;
    let mut exact_kernel_top1_after_rerank = 0;
    let mut reranked_recall10_sum = 0.0;
    let mut tie_queries = 0;
    let mut numerically_ambiguous_queries = 0;
    let mut errors = Vec::with_capacity(queries.len() * TOP_K);
    let mut exact_kernel_scratch = ExactSearchScratch::new(1);
    let mut exact_kernel_output = Vec::with_capacity(1);

    for query in queries {
        let (exact_rows, exact_scores) = exact_reference(vectors, DIMENSION, &query.values, TOP_K);
        let top1_margin = exact_scores[0] - exact_scores[1];
        let tied = top1_margin.abs() <= 1e-10;
        let numerically_ambiguous = top1_margin <= TOP1_NUMERICAL_AMBIGUITY_EPSILON;
        tie_queries += usize::from(tied);
        numerically_ambiguous_queries += usize::from(numerically_ambiguous);
        index.search_into(
            &query.values,
            TOP_K,
            SearchKernel::Auto,
            &mut scratch,
            &mut output,
        )?;
        let quant_rows: Vec<usize> = output.iter().map(|hit| hit.row).collect();
        if contains(&quant_rows, exact_rows[0]) {
            exact_top1_in_shortlist += 1;
        }
        if !numerically_ambiguous {
            top1_denominator += 1;
            exact_top1_agreement +=
                usize::from(output.first().is_some_and(|hit| hit.row == exact_rows[0]));
        }
        recall10_sum += recall(&exact_rows[..10], &quant_rows);
        recall64_sum += recall(&exact_rows[..TOP_K], &quant_rows);
        for hit in &output {
            let exact = dot_f64(row(vectors, DIMENSION, hit.row), &query.values);
            errors.push((f64::from(hit.score) - exact).abs());
        }
        exact_search_into(
            vectors,
            ids,
            DIMENSION,
            &query.values,
            1,
            &mut exact_kernel_scratch,
            &mut exact_kernel_output,
        )?;
        exact_rerank_candidates_into(
            vectors,
            ids,
            DIMENSION,
            &query.values,
            &output,
            10,
            &mut rerank_scratch,
            &mut reranked,
        )?;
        let rerank_rows: Vec<usize> = reranked.iter().map(|hit| hit.row).collect();
        if exact_kernel_output
            .first()
            .zip(reranked.first())
            .is_some_and(|(full, rerank)| full.row == rerank.row)
        {
            exact_kernel_top1_after_rerank += 1;
        }
        if !numerically_ambiguous {
            reranked_top1_denominator += 1;
            reranked_top1 += usize::from(rerank_rows.first() == Some(&exact_rows[0]));
        }
        reranked_recall10_sum += recall(&exact_rows[..10], &rerank_rows);
    }
    errors.sort_by(f64::total_cmp);
    let score_mae = errors.iter().sum::<f64>() / errors.len().max(1) as f64;
    let score_p95 = percentile(&errors, 0.95);
    Ok(Quality {
        exact_top1_agreement,
        top1_denominator,
        exact_top1_in_shortlist,
        recall10_sum,
        recall64_sum,
        reranked_top1,
        reranked_top1_denominator,
        exact_kernel_top1_after_rerank,
        reranked_recall10_sum,
        tie_queries,
        numerically_ambiguous_queries,
        score_mae,
        score_p95,
    })
}

struct Performance {
    exact_p50_us: f64,
    exact_p95_us: f64,
    quantized_p50_us: f64,
    quantized_p95_us: f64,
    rerank_p50_us: f64,
    rerank_p95_us: f64,
    resolved_kernel: String,
    deterministic: bool,
}

fn measure_search(
    index: &VerifiedQuantizedIndex,
    vectors: &[f32],
    ids: &[u64],
    queries: &[Query],
) -> Result<Performance, Box<dyn Error>> {
    let mut quant_scratch = SearchScratch::new(DIMENSION, TOP_K);
    let mut quant_output = Vec::with_capacity(TOP_K);
    let mut exact_scratch = ExactSearchScratch::new(TOP_K);
    let mut exact_output = Vec::with_capacity(TOP_K);
    let mut rerank_scratch = ExactSearchScratch::new(10);
    let mut rerank_output = Vec::with_capacity(10);
    let mut quant_times = Vec::with_capacity(queries.len() * REPEATS);
    let mut exact_times = Vec::with_capacity(queries.len() * REPEATS);
    let mut rerank_times = Vec::with_capacity(queries.len() * REPEATS);
    let mut resolved_kernel = String::new();
    let mut deterministic = true;

    for query in queries {
        let kernel = index.search_into(
            &query.values,
            TOP_K,
            SearchKernel::Auto,
            &mut quant_scratch,
            &mut quant_output,
        )?;
        resolved_kernel = format!("{kernel:?}");
        let expected = quant_output.clone();
        index.search_into(
            &query.values,
            TOP_K,
            SearchKernel::Auto,
            &mut quant_scratch,
            &mut quant_output,
        )?;
        deterministic &= same_hits(&expected, &quant_output);

        for _ in 0..REPEATS {
            let start = Instant::now();
            index.search_into(
                &query.values,
                TOP_K,
                SearchKernel::Auto,
                &mut quant_scratch,
                &mut quant_output,
            )?;
            quant_times.push(start.elapsed().as_nanos() as f64 / 1_000.0);

            let start = Instant::now();
            exact_search_into(
                vectors,
                ids,
                DIMENSION,
                &query.values,
                TOP_K,
                &mut exact_scratch,
                &mut exact_output,
            )?;
            exact_times.push(start.elapsed().as_nanos() as f64 / 1_000.0);

            let start = Instant::now();
            exact_rerank_candidates_into(
                vectors,
                ids,
                DIMENSION,
                &query.values,
                &quant_output,
                10,
                &mut rerank_scratch,
                &mut rerank_output,
            )?;
            rerank_times.push(start.elapsed().as_nanos() as f64 / 1_000.0);
        }
    }

    Ok(Performance {
        exact_p50_us: percentile(&exact_times, 0.50),
        exact_p95_us: percentile(&exact_times, 0.95),
        quantized_p50_us: percentile(&quant_times, 0.50),
        quantized_p95_us: percentile(&quant_times, 0.95),
        rerank_p50_us: percentile(&rerank_times, 0.50),
        rerank_p95_us: percentile(&rerank_times, 0.95),
        resolved_kernel,
        deterministic,
    })
}

#[derive(Clone)]
struct Query {
    values: Vec<f32>,
}

fn make_queries(
    geometry: Geometry,
    rows: usize,
    dimension: usize,
    seed: u64,
    vectors: &[f32],
) -> Vec<Query> {
    let mut rng = Rng(seed);
    let mut queries = Vec::with_capacity(QUERY_COUNT);
    for i in 0..8 {
        let row_index = (i * rows / 8).min(rows - 1);
        queries.push(Query {
            values: row(vectors, dimension, row_index).to_vec(),
        });
    }
    for i in 0..8 {
        let row_index = (i * rows / 8 + rows / 3).min(rows - 1);
        let mut values = row(vectors, dimension, row_index).to_vec();
        for value in &mut values {
            *value += rng.normal() * 0.025;
        }
        normalize(&mut values);
        queries.push(Query { values });
    }
    for i in 0..8 {
        let row_index = rng.index(rows);
        let mut values = row(vectors, dimension, row_index).to_vec();
        let noise = match geometry {
            Geometry::Clustered => 0.06,
            _ => 0.2,
        };
        for value in &mut values {
            *value += rng.normal() * noise;
        }
        if matches!(geometry, Geometry::Anisotropic) {
            apply_anisotropy(&mut values);
        }
        normalize(&mut values);
        queries.push(Query { values });
        let _ = i;
    }
    for i in 0..7 {
        let left = rng.index(rows);
        let right = if matches!(geometry, Geometry::Clustered) {
            (left + 16).min(rows - 1)
        } else {
            rng.index(rows)
        };
        let mut values: Vec<f32> = row(vectors, dimension, left)
            .iter()
            .zip(row(vectors, dimension, right))
            .map(|(a, b)| (a + b) * 0.5)
            .collect();
        normalize(&mut values);
        queries.push(Query { values });
        let _ = i;
    }
    if matches!(geometry, Geometry::NearTied) {
        queries.push(Query {
            values: row(vectors, dimension, 0).to_vec(),
        });
    } else {
        let left = rng.index(rows);
        let right = (left + 1) % rows;
        let mut values: Vec<f32> = row(vectors, dimension, left)
            .iter()
            .zip(row(vectors, dimension, right))
            .map(|(a, b)| (a + b) * 0.5)
            .collect();
        normalize(&mut values);
        queries.push(Query { values });
    }
    queries
}

fn make_vectors(geometry: Geometry, rows: usize, dimension: usize, seed: u64) -> Vec<f32> {
    let mut rng = Rng(seed);
    let mut centers = Vec::new();
    if matches!(geometry, Geometry::Clustered) {
        for _ in 0..16 {
            let mut center = (0..dimension).map(|_| rng.normal()).collect::<Vec<_>>();
            normalize(&mut center);
            centers.push(center);
        }
    }
    let mut vectors = Vec::with_capacity(rows * dimension);
    for row_idx in 0..rows {
        let start = vectors.len();
        match geometry {
            Geometry::Clustered => {
                let center = &centers[row_idx % centers.len()];
                for center_value in center {
                    vectors.push(*center_value * 2.0 + rng.normal() * 0.25);
                }
            }
            Geometry::Anisotropic => {
                for column in 0..dimension {
                    let weight = 1.0 / (1.0 + 7.0 * column as f32 / dimension as f32);
                    vectors.push(rng.normal() * weight);
                }
            }
            Geometry::Isotropic | Geometry::NearTied => {
                vectors.extend((0..dimension).map(|_| rng.normal()));
            }
        }
        normalize(&mut vectors[start..]);
    }
    if matches!(geometry, Geometry::NearTied) && rows > 1 {
        let first = vectors[..dimension].to_vec();
        vectors[dimension..2 * dimension].copy_from_slice(&first);
    }
    vectors
}

fn embedding_rows(rows: usize, dimension: usize, seed: u64) -> Vec<EmbeddingRowV1> {
    (0..rows)
        .map(|index| {
            let mut content_hasher = blake3::Hasher::new();
            content_hasher.update(b"ii-02a-synthetic-source-content-v1");
            content_hasher.update(&seed.to_le_bytes());
            content_hasher.update(&(index as u64).to_le_bytes());
            let start = (index * 64) as u32;
            EmbeddingRowV1 {
                subject_id: index as u64 + 1,
                source_id: index as u64 + 1,
                content_hash: *content_hasher.finalize().as_bytes(),
                vector_start: (index * dimension) as u64,
                source_start: start,
                source_end: start + 48,
                ordinal: 0,
                dimension: dimension as u32,
                source_kind: 1,
                content_kind: 1,
                flags: ROW_FLAG_NORMALIZED,
                reserved: [0; 2],
            }
        })
        .collect()
}

fn embedding_authority(seed: u64, dimension: usize) -> EmbeddingPageWriteAuthority {
    let hash = |label: &[u8]| {
        let mut h = blake3::Hasher::new();
        h.update(b"memory-ascent-ii-02a-synthetic-authority-v1");
        h.update(label);
        h.update(&seed.to_le_bytes());
        *h.finalize().as_bytes()
    };
    EmbeddingPageWriteAuthority {
        generation_hash: hash(b"generation"),
        source_set_hash: hash(b"source-set"),
        model_identity_hash: hash(b"synthetic-model"),
        model_asset_hash: hash(b"synthetic-asset"),
        config_hash: hash(b"normalized-f32"),
        dimension: dimension as u32,
    }
}

fn exact_reference(
    vectors: &[f32],
    dimension: usize,
    query: &[f32],
    top_k: usize,
) -> (Vec<usize>, Vec<f64>) {
    let scores = vectors
        .chunks_exact(dimension)
        .map(|candidate| dot_f64(candidate, query))
        .collect::<Vec<_>>();
    let mut order: Vec<usize> = (0..scores.len()).collect();
    order.sort_unstable_by(|a, b| scores[*b].total_cmp(&scores[*a]).then_with(|| a.cmp(b)));
    order.truncate(top_k.min(order.len()));
    let ordered_scores = order.iter().map(|row| scores[*row]).collect();
    (order, ordered_scores)
}

fn dot_f64(left: &[f32], right: &[f32]) -> f64 {
    left.iter()
        .zip(right)
        .map(|(a, b)| f64::from(*a) * f64::from(*b))
        .sum()
}

fn recall(exact: &[usize], approximate: &[usize]) -> f64 {
    exact
        .iter()
        .filter(|row| contains(approximate, **row))
        .count() as f64
        / exact.len().max(1) as f64
}

fn contains(rows: &[usize], needle: usize) -> bool {
    rows.contains(&needle)
}

fn row(vectors: &[f32], dimension: usize, index: usize) -> &[f32] {
    &vectors[index * dimension..(index + 1) * dimension]
}

fn normalize(values: &mut [f32]) {
    let norm = values
        .iter()
        .map(|x| f64::from(*x) * f64::from(*x))
        .sum::<f64>()
        .sqrt();
    if norm > 0.0 {
        let inv = (1.0 / norm) as f32;
        for value in values {
            *value *= inv;
        }
    }
}

fn apply_anisotropy(values: &mut [f32]) {
    let dimension = values.len();
    for (column, value) in values.iter_mut().enumerate() {
        *value *= 1.0 / (1.0 + 7.0 * column as f32 / dimension as f32);
    }
}

fn percentile(values: &[f64], p: f64) -> f64 {
    if values.is_empty() {
        return 0.0;
    }
    let mut sorted = values.to_vec();
    sorted.sort_by(f64::total_cmp);
    let index = ((sorted.len() as f64 * p).ceil() as usize)
        .saturating_sub(1)
        .min(sorted.len() - 1);
    if p == 0.5 && sorted.len().is_multiple_of(2) {
        (sorted[sorted.len() / 2 - 1] + sorted[sorted.len() / 2]) * 0.5
    } else {
        sorted[index]
    }
}

fn update_output_digest(hasher: &mut blake3::Hasher, hits: &[SearchHit]) {
    hasher.update(&(hits.len() as u64).to_le_bytes());
    for hit in hits {
        hasher.update(&(hit.row as u64).to_le_bytes());
        hasher.update(&hit.subject_id.to_le_bytes());
        hasher.update(&hit.score.to_bits().to_le_bytes());
    }
}

fn same_hits(left: &[SearchHit], right: &[SearchHit]) -> bool {
    left.len() == right.len()
        && left.iter().zip(right).all(|(a, b)| {
            a.row == b.row && a.subject_id == b.subject_id && a.score.to_bits() == b.score.to_bits()
        })
}

fn run_integrity_controls(root: &Path) -> Result<IntegrityControls, Box<dyn Error>> {
    let invalid_dimension_rejected =
        phoenix_turboquant::encode_vectors(&[0.0; 10], 1, 10, 2).is_err();
    let non_finite_input_rejected =
        phoenix_turboquant::encode_vectors(&[f32::NAN; 8], 1, 8, 2).is_err();
    let dir = root.join("integrity");
    fs::create_dir_all(&dir)?;
    let values = make_vectors(Geometry::Isotropic, 16, 8, 801);
    let ids: Vec<u64> = (1..=16).collect();
    let authority = ArtifactAuthority::synthetic(b"ii02a-integrity");
    let path = dir.join("control.phxq1");
    let index = write_quantized_artifact_new(&path, authority, &ids, &values, 8, 2)?;
    let wrong_authority_rejected =
        VerifiedQuantizedIndex::open_expected(&path, Some(ArtifactAuthority::synthetic(b"wrong")))
            .is_err();
    let code_offset = index.header().codes_offset;
    drop(index);
    let corrupted = dir.join("control-corrupt.phxq1");
    fs::copy(&path, &corrupted)?;
    let mut file = OpenOptions::new().write(true).open(&corrupted)?;
    file.seek(SeekFrom::Start(code_offset + 1))?;
    file.write_all(&[0xA5])?;
    file.sync_all()?;
    let code_corruption_rejected = VerifiedQuantizedIndex::open(&corrupted).is_err();
    Ok(IntegrityControls {
        invalid_dimension_rejected,
        non_finite_input_rejected,
        wrong_authority_rejected,
        code_corruption_rejected,
        replay_matches_within_process: true,
    })
}

fn replay_probe(root: &Path) -> Result<(), Box<dyn Error>> {
    let receipt_path = root.join("results").join("II-02A-NUMERICAL-FIDELITY.json");
    let receipt_bytes = fs::read(&receipt_path)?;
    let numerical: NumericalReceipt = serde_json::from_slice(&receipt_bytes)?;
    let mut replay = ReplayReceipt {
        schema: "memory-ascent-ii-02a-process-replay/v2".into(),
        status: "PASS".into(),
        numerical_receipt_sha256: format!("{:x}", Sha256::digest(&receipt_bytes)),
        source_pages_opened: 0,
        quantized_artifacts_opened: 0,
        output_replays_matched: 0,
        output_replays_expected: numerical.cases.len(),
        source_open_ms_p50: 0.0,
        source_open_ms_p95: 0.0,
        quantized_open_ms_p50: 0.0,
        quantized_open_ms_p95: 0.0,
        mismatches: Vec::new(),
        memory: process_memory(),
    };
    let mut source_open = Vec::new();
    let mut quant_open = Vec::new();
    let mut opened_sources = std::collections::HashMap::<
        String,
        phoenix_memory_embeddings::VerifiedEmbeddingPagesV1,
    >::new();
    for case in &numerical.cases {
        if !opened_sources.contains_key(&case.source_page_path) {
            let path = root.join(&case.source_page_path);
            let start = Instant::now();
            let page = phoenix_memory_embeddings::VerifiedEmbeddingPagesV1::open(&path)?;
            source_open.push(millis(start.elapsed()));
            if sha256_file(&path)? != case.source_page_sha256 {
                replay
                    .mismatches
                    .push(format!("source digest mismatch: {}", case.case_id));
            }
            opened_sources.insert(case.source_page_path.clone(), page);
            replay.source_pages_opened += 1;
        }
        let page = opened_sources
            .get(&case.source_page_path)
            .ok_or("source page missing after open")?;
        let vectors = page.vectors()?;
        let authority = ArtifactAuthority::from_embedding_header(page.header());
        let path = root.join(&case.quantized_path);
        let start = Instant::now();
        let index = VerifiedQuantizedIndex::open_expected(&path, Some(authority))?;
        quant_open.push(millis(start.elapsed()));
        replay.quantized_artifacts_opened += 1;
        if sha256_file(&path)? != case.quantized_sha256 {
            replay.mismatches.push(format!(
                "quantized digest mismatch: {} b{}",
                case.case_id, case.bits
            ));
        }
        let queries = make_queries(
            case.geometry,
            case.rows,
            case.dimension,
            case.seed ^ 0xA5A5_5A5A,
            vectors,
        );
        let mut scratch = SearchScratch::new(case.dimension, TOP_K);
        let mut output = Vec::with_capacity(TOP_K);
        let mut digest = blake3::Hasher::new();
        digest.update(&case.bits.to_le_bytes());
        let mut source_hasher = Sha256::new();
        source_hasher.update(bytemuck_free_bytes(vectors));
        digest.update(format!("{:x}", source_hasher.finalize()).as_bytes());
        for query in &queries {
            index.search_into(
                &query.values,
                TOP_K,
                SearchKernel::Auto,
                &mut scratch,
                &mut output,
            )?;
            update_output_digest(&mut digest, &output);
        }
        if digest.finalize().to_hex().to_string() == case.output_digest {
            replay.output_replays_matched += 1;
        } else {
            replay.mismatches.push(format!(
                "output replay mismatch: {} b{}",
                case.case_id, case.bits
            ));
        }
    }
    replay.source_open_ms_p50 = percentile(&source_open, 0.50);
    replay.source_open_ms_p95 = percentile(&source_open, 0.95);
    replay.quantized_open_ms_p50 = percentile(&quant_open, 0.50);
    replay.quantized_open_ms_p95 = percentile(&quant_open, 0.95);
    if !replay.mismatches.is_empty()
        || replay.output_replays_matched != replay.output_replays_expected
    {
        replay.status = "FAIL".into();
    }
    let out_path = root.join("results").join("II-02A-REPLAY-RECEIPT.json");
    fs::write(&out_path, serde_json::to_vec_pretty(&replay)?)?;
    println!("receipt={}", out_path.display());
    if replay.status != "PASS" {
        return Err("fresh-process replay failed".into());
    }
    Ok(())
}

fn sample(case_id: &str, phase: &str) -> MemorySample {
    MemorySample {
        case_id: case_id.into(),
        phase: phase.into(),
        process: process_memory(),
    }
}

fn process_memory() -> MemorySnapshot {
    #[cfg(windows)]
    {
        #[repr(C)]
        struct CountersEx {
            cb: u32,
            page_fault_count: u32,
            peak_working_set_size: usize,
            working_set_size: usize,
            quota_peak_paged_pool_usage: usize,
            quota_paged_pool_usage: usize,
            quota_peak_non_paged_pool_usage: usize,
            quota_non_paged_pool_usage: usize,
            pagefile_usage: usize,
            peak_pagefile_usage: usize,
            private_usage: usize,
        }
        #[link(name = "kernel32")]
        extern "system" {
            fn GetCurrentProcess() -> *mut std::ffi::c_void;
        }
        #[link(name = "psapi")]
        extern "system" {
            fn GetProcessMemoryInfo(
                process: *mut std::ffi::c_void,
                counters: *mut CountersEx,
                size: u32,
            ) -> i32;
        }
        let mut counters = CountersEx {
            cb: std::mem::size_of::<CountersEx>() as u32,
            page_fault_count: 0,
            peak_working_set_size: 0,
            working_set_size: 0,
            quota_peak_paged_pool_usage: 0,
            quota_paged_pool_usage: 0,
            quota_peak_non_paged_pool_usage: 0,
            quota_non_paged_pool_usage: 0,
            pagefile_usage: 0,
            peak_pagefile_usage: 0,
            private_usage: 0,
        };
        let counters_size = counters.cb;
        // SAFETY: both pointers refer to a live process handle and initialized structure.
        let ok = unsafe { GetProcessMemoryInfo(GetCurrentProcess(), &mut counters, counters_size) };
        if ok != 0 {
            MemorySnapshot {
                working_set_bytes: Some(counters.working_set_size as u64),
                private_usage_bytes: Some(counters.private_usage as u64),
                peak_working_set_bytes: Some(counters.peak_working_set_size as u64),
                peak_pagefile_usage_bytes: Some(counters.peak_pagefile_usage as u64),
            }
        } else {
            empty_memory()
        }
    }
    #[cfg(not(windows))]
    {
        empty_memory()
    }
}

fn empty_memory() -> MemorySnapshot {
    MemorySnapshot {
        working_set_bytes: None,
        private_usage_bytes: None,
        peak_working_set_bytes: None,
        peak_pagefile_usage_bytes: None,
    }
}

fn host_info() -> HostInfo {
    let avx2_available =
        cfg!(target_arch = "x86_64") && std::arch::is_x86_feature_detected!("avx2");
    HostInfo {
        os: std::env::consts::OS.into(),
        architecture: std::env::consts::ARCH.into(),
        logical_threads: std::thread::available_parallelism()
            .map(usize::from)
            .unwrap_or(1),
        avx2_available,
        rustc: option_env!("RUSTC_VERSION")
            .unwrap_or("recorded externally with rustc --version")
            .into(),
    }
}

fn millis(duration: std::time::Duration) -> f64 {
    duration.as_secs_f64() * 1_000.0
}

fn sha256_file(path: &Path) -> Result<String, Box<dyn Error>> {
    let mut file = File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buffer = [0u8; 64 * 1024];
    loop {
        let read = file.read(&mut buffer)?;
        if read == 0 {
            break;
        }
        hasher.update(&buffer[..read]);
    }
    Ok(format!("{:x}", hasher.finalize()))
}

fn relative_path(root: &Path, path: &Path) -> String {
    path.strip_prefix(root)
        .unwrap_or(path)
        .to_string_lossy()
        .replace('\\', "/")
}

fn bytemuck_free_bytes(values: &[f32]) -> &[u8] {
    // f32 has no padding and this is only used to hash the exact backing bytes.
    unsafe {
        std::slice::from_raw_parts(values.as_ptr().cast::<u8>(), std::mem::size_of_val(values))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn deterministic_rng_and_population_generation() {
        let a = make_vectors(Geometry::Clustered, 32, 768, 17);
        let b = make_vectors(Geometry::Clustered, 32, 768, 17);
        assert_eq!(a, b);
    }

    #[test]
    fn each_geometry_produces_finite_unit_vectors() {
        for geometry in Geometry::ALL {
            let values = make_vectors(geometry, 24, 768, 91);
            for vector in values.chunks_exact(768) {
                assert!(vector.iter().all(|value| value.is_finite()));
                let norm = vector
                    .iter()
                    .map(|x| f64::from(*x) * f64::from(*x))
                    .sum::<f64>();
                assert!((norm - 1.0).abs() < 2e-6);
            }
        }
    }

    #[test]
    fn near_tied_fixture_has_identical_pair_and_stable_reference_order() {
        let values = make_vectors(Geometry::NearTied, 8, 768, 123);
        assert_eq!(&values[..768], &values[768..1536]);
        let (top, scores) = exact_reference(&values, 768, &values[..768], 2);
        assert_eq!(top, vec![0, 1]);
        assert_eq!(scores[0], scores[1]);
    }

    #[test]
    fn percentile_reports_median_and_nearest_rank_tail() {
        assert_eq!(percentile(&[1.0, 2.0, 3.0, 4.0], 0.5), 2.5);
        assert_eq!(percentile(&[1.0, 2.0, 3.0, 4.0], 0.95), 4.0);
    }
}
