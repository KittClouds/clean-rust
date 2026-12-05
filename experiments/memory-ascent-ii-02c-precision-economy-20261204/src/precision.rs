use std::path::Path;
use std::time::Instant;

use crate::fixture::{load_large_geometries, make_queries};
use crate::model::{
    CANDIDATE_DEPTHS, CandidatePoint, CandidateTrace, CandidateTraceCaseExport,
    CandidateTraceExport, DepthSummary, GeometryData, OUTPUT_K, PrecisionCaseSummary,
    PrecisionReceipt, QUERY_COUNT, QueryCandidateExport, QueryTrace, recall_count, timing_summary,
};
use phoenix_memory_embeddings::VerifiedEmbeddingPagesV1;
use phoenix_turboquant::{
    ArtifactAuthority, ExactSearchScratch, SearchHit, SearchKernel, SearchScratch,
    VerifiedQuantizedIndex, exact_rerank_candidates_into, exact_search_into,
};

const REPEATS: usize = 5;
const F64_AMBIGUITY_EPSILON: f64 = 1.0e-6;

pub struct PrecisionOutput {
    pub geometries: Vec<GeometryData>,
    pub receipt: PrecisionReceipt,
    pub trace_export: CandidateTraceExport,
}

#[derive(Default)]
struct DepthAccumulator {
    acquisition_positions: usize,
    complete_acquisition_queries: usize,
    raw_positions: usize,
    raw_exact_queries: usize,
    refined_positions: usize,
    refined_exact_queries: usize,
    changed: usize,
    improved: usize,
    worsened: usize,
    raw_top1: usize,
    refined_top1: usize,
    prefix_equivalent: usize,
    score_errors: Vec<f64>,
    search_times: Vec<f64>,
    rerank_times: Vec<f64>,
}

struct BaseQueryData {
    query: Vec<f32>,
    exact_f32_top10: Vec<usize>,
    exact_f64_top10: Vec<usize>,
    exact_f64_top10_scores: Vec<f64>,
    f64_tie_at_top10: bool,
    f64_scores_by_row: Vec<f64>,
    exact_scan_us: f64,
}

pub fn run_precision(
    repo_root: &Path,
    run_dir: &Path,
) -> Result<PrecisionOutput, Box<dyn std::error::Error>> {
    let mut geometries = load_large_geometries(repo_root)?;
    let mut summaries = Vec::with_capacity(geometries.len() * 2);
    let mut trace_cases = Vec::with_capacity(geometries.len() * 2);
    for geometry in &mut geometries {
        measure_geometry(geometry, &mut summaries)?;
        for width_index in 0..2 {
            let bits = if width_index == 0 { 2 } else { 4 };
            let query_export = geometry
                .queries
                .iter()
                .enumerate()
                .map(|(query_index, query)| {
                    let candidates = &query.widths[width_index];
                    QueryCandidateExport {
                        query_index,
                        exact_f32_top10_rows: query.exact_f32_top10.clone(),
                        exact_f64_top10_rows: query.exact_f64_top10.clone(),
                        top128_rows: candidates.points.iter().map(|point| point.row).collect(),
                        top128_scores_f32_bits: candidates
                            .points
                            .iter()
                            .map(|point| point.score_bits)
                            .collect(),
                    }
                })
                .collect();
            trace_cases.push(CandidateTraceCaseExport {
                geometry: geometry.name.clone(),
                bits,
                exact_payload_sha256: geometry.exact_payload_sha256.clone(),
                row_count: geometry.rows.len(),
                dimension: 768,
                queries: query_export,
            });
        }
    }
    std::fs::create_dir_all(run_dir)?;
    Ok(PrecisionOutput {
        geometries,
        receipt: PrecisionReceipt {
            schema: "memory-ascent-ii-02c-numerical-receipt/v1".into(),
            status: "MEASURED_DEVELOPMENT".into(),
            source_experiment: "II-02A-DEV-V03; exact pinned 4096x768 artifacts".into(),
            source_manifest_sha256:
                crate::model::PARENT_A_MANIFEST_SHA256.to_owned(),
            source_numerical_receipt_sha256: crate::support::verify_parents(repo_root)?
                .ii02a_numerical_receipt_sha256,
            source_assets_verified: 12,
            independent_reference: "f64 row-wise dot product with descending score and row-index tie break; f32 exact kernel is the executable reranking contract".into(),
            tie_policy: "Stable row-index tie break; all queries retained; f64 top-10 boundary gaps <= 1e-6 are counted as numerically ambiguous, not removed".into(),
            f64_ambiguity_epsilon: F64_AMBIGUITY_EPSILON,
            exact_kernel_contract: "Existing TurboQuant f32 exact scan/rerank kernel, SIMD Auto dispatch; quantized candidate IDs and ordering preserved".into(),
            cases: summaries,
            limitations: vec![
                "Synthetic vector geometry only; no semantic retrieval claim.".into(),
                "Results are development replays over II-02A opened fixtures, not independent qualification.".into(),
                "Exact reranking is evaluated only within the approximate candidate population; omitted exact neighbors remain unrecoverable.".into(),
            ],
        },
        trace_export: CandidateTraceExport {
            schema: "memory-ascent-ii-02c-candidate-traces/v1".into(),
            rows_by_query: trace_cases,
        },
    })
}

fn measure_geometry(
    geometry: &mut GeometryData,
    summaries: &mut Vec<PrecisionCaseSummary>,
) -> Result<(), Box<dyn std::error::Error>> {
    let page = VerifiedEmbeddingPagesV1::open(&geometry.exact_path)?;
    if page.header().row_count as usize != geometry.rows.len()
        || page.header().dimension as usize != 768
    {
        return Err(format!("exact page shape changed for {}", geometry.name).into());
    }
    let vectors = page.vectors()?;
    let ids: Vec<u64> = geometry.rows.iter().map(|row| row.subject_id).collect();
    let queries = make_queries(
        &geometry.name,
        geometry.rows.len(),
        768,
        geometry.seed ^ 0xA5A5_5A5A,
        vectors,
    );
    let mut exact = Vec::with_capacity(OUTPUT_K);
    let mut exact_scratch = ExactSearchScratch::new(OUTPUT_K);
    let mut base_query_data = Vec::with_capacity(queries.len());

    for query in &queries {
        let mut times = Vec::with_capacity(REPEATS);
        let mut expected_rows = None;
        for _ in 0..REPEATS {
            let started = Instant::now();
            exact_search_into(
                vectors,
                &ids,
                768,
                query,
                OUTPUT_K,
                &mut exact_scratch,
                &mut exact,
            )?;
            times.push(micros(started));
            let rows = exact.iter().map(|hit| hit.row).collect::<Vec<_>>();
            if expected_rows
                .as_ref()
                .is_some_and(|expected| expected != &rows)
            {
                return Err("exact SIMD scan changed ordering across repeats".into());
            }
            expected_rows = Some(rows);
        }
        let exact_f32_top10 = expected_rows.ok_or("exact scan produced no rows")?;
        let (exact_f64_top10, exact_f64_scores, f64_tie_at_top10, scores_by_row) =
            exact_reference_f64(vectors, query, OUTPUT_K, F64_AMBIGUITY_EPSILON);
        base_query_data.push(BaseQueryData {
            query: query.clone(),
            exact_f32_top10,
            exact_f64_top10,
            exact_f64_top10_scores: exact_f64_scores,
            f64_tie_at_top10,
            f64_scores_by_row: scores_by_row,
            exact_scan_us: median(&times),
        });
    }

    geometry.queries.clear();
    for (width_index, bits) in [(0_usize, 2_u8), (1_usize, 4_u8)] {
        let index = VerifiedQuantizedIndex::open_expected(
            &geometry.quantized_paths[width_index],
            Some(ArtifactAuthority::from_embedding_header(page.header())),
        )?;
        if index.bits() != bits || index.len() != geometry.rows.len() || index.dimension() != 768 {
            return Err(format!(
                "quantized index contract mismatch for {} {bits}-bit",
                geometry.name
            )
            .into());
        }
        let mut accumulators: Vec<DepthAccumulator> = (0..CANDIDATE_DEPTHS.len())
            .map(|_| DepthAccumulator::default())
            .collect();
        let mut width_traces = Vec::with_capacity(queries.len());
        for (query_index, base) in base_query_data.iter().enumerate() {
            let mut maximum_scratch = SearchScratch::new(768, *CANDIDATE_DEPTHS.last().unwrap());
            let mut top128_hits = Vec::with_capacity(*CANDIDATE_DEPTHS.last().unwrap());
            index.search_into(
                &base.query,
                *CANDIDATE_DEPTHS.last().unwrap(),
                SearchKernel::Auto,
                &mut maximum_scratch,
                &mut top128_hits,
            )?;
            let top128 = to_points(&top128_hits);
            let mut direct_checks = [false; CANDIDATE_DEPTHS.len()];
            let mut per_depth_search = [0.0; CANDIDATE_DEPTHS.len()];
            let mut per_depth_rerank = [0.0; CANDIDATE_DEPTHS.len()];
            for (depth_index, depth) in CANDIDATE_DEPTHS.iter().copied().enumerate() {
                let mut search_times = Vec::with_capacity(REPEATS);
                let mut direct = Vec::with_capacity(depth);
                for _ in 0..REPEATS {
                    let started = Instant::now();
                    index.search_into(
                        &base.query,
                        depth,
                        SearchKernel::Auto,
                        &mut maximum_scratch,
                        &mut direct,
                    )?;
                    search_times.push(micros(started));
                }
                let prefix = &top128[..depth];
                direct_checks[depth_index] = prefix_matches(prefix, &direct);
                if !direct_checks[depth_index] {
                    return Err(format!(
                        "shorter search is not a prefix: {} {bits}-bit q{query_index} L={depth}",
                        geometry.name
                    )
                    .into());
                }
                per_depth_search[depth_index] = median(&search_times);
                let approximate_rows: Vec<usize> = prefix.iter().map(|point| point.row).collect();
                let acquired = recall_count(&base.exact_f32_top10, &approximate_rows);
                let raw_rows = &approximate_rows[..OUTPUT_K.min(approximate_rows.len())];
                let mut local_to_global = Vec::with_capacity(prefix.len());
                let mut local_ids = Vec::with_capacity(prefix.len());
                let mut candidate_slab = Vec::with_capacity(prefix.len() * 768);
                let mut exact_candidates = Vec::with_capacity(prefix.len());
                let mut by_global_row: Vec<usize> = (0..prefix.len()).collect();
                by_global_row.sort_unstable_by_key(|local| prefix[*local].row);
                for (local, source_index) in by_global_row.iter().copied().enumerate() {
                    let point = prefix[source_index];
                    let start = point.row * 768;
                    candidate_slab.extend_from_slice(&vectors[start..start + 768]);
                    local_to_global.push(point.row);
                    local_ids.push(point.subject_id);
                    exact_candidates.push(SearchHit {
                        row: local,
                        subject_id: point.subject_id,
                        score: f32::from_bits(point.score_bits),
                    });
                }
                let mut reranked = Vec::with_capacity(OUTPUT_K);
                let mut rerank_scratch = ExactSearchScratch::new(OUTPUT_K);
                let mut rerank_times = Vec::with_capacity(REPEATS);
                let mut expected_rerank_rows = None;
                for _ in 0..REPEATS {
                    let started = Instant::now();
                    exact_rerank_candidates_into(
                        &candidate_slab,
                        &local_ids,
                        768,
                        &base.query,
                        &exact_candidates,
                        OUTPUT_K,
                        &mut rerank_scratch,
                        &mut reranked,
                    )?;
                    rerank_times.push(micros(started));
                    let global_rows: Vec<usize> = reranked
                        .iter()
                        .map(|hit| local_to_global[hit.row])
                        .collect();
                    if expected_rerank_rows
                        .as_ref()
                        .is_some_and(|expected| expected != &global_rows)
                    {
                        return Err("exact candidate rerank changed ordering across repeats".into());
                    }
                    expected_rerank_rows = Some(global_rows);
                }
                let refined_rows = expected_rerank_rows.ok_or("reranker produced no result")?;
                let raw_positions = recall_count(&base.exact_f32_top10, raw_rows);
                let refined_positions = recall_count(&base.exact_f32_top10, &refined_rows);
                let accumulator = &mut accumulators[depth_index];
                accumulator.acquisition_positions += acquired;
                accumulator.complete_acquisition_queries += usize::from(acquired == OUTPUT_K);
                accumulator.raw_positions += raw_positions;
                accumulator.raw_exact_queries +=
                    usize::from(same_members(raw_rows, &base.exact_f32_top10));
                accumulator.refined_positions += refined_positions;
                accumulator.refined_exact_queries +=
                    usize::from(same_members(&refined_rows, &base.exact_f32_top10));
                accumulator.changed += usize::from(!same_members(raw_rows, &refined_rows));
                accumulator.improved += usize::from(refined_positions > raw_positions);
                accumulator.worsened += usize::from(refined_positions < raw_positions);
                accumulator.raw_top1 +=
                    usize::from(raw_rows.first() == base.exact_f32_top10.first());
                accumulator.refined_top1 +=
                    usize::from(refined_rows.first() == base.exact_f32_top10.first());
                accumulator.prefix_equivalent += usize::from(direct_checks[depth_index]);
                accumulator.search_times.push(per_depth_search[depth_index]);
                per_depth_rerank[depth_index] = median(&rerank_times);
                accumulator.rerank_times.push(per_depth_rerank[depth_index]);
                accumulator.score_errors.extend(prefix.iter().map(|point| {
                    (f64::from(f32::from_bits(point.score_bits))
                        - base.f64_scores_by_row[point.row])
                        .abs()
                }));
            }
            let candidate_trace = CandidateTrace {
                bits,
                points: top128,
                prefix_equivalent: direct_checks,
                search_us: per_depth_search,
                rerank_us: per_depth_rerank,
            };
            width_traces.push(candidate_trace);
            let _ = per_depth_rerank;
        }
        geometry.queries = append_width_trace(
            std::mem::take(&mut geometry.queries),
            width_traces,
            width_index,
            &base_query_data,
        )?;
        let exact_vs_f64 = base_query_data
            .iter()
            .map(|base| recall_count(&base.exact_f64_top10, &base.exact_f32_top10))
            .sum::<usize>();
        let f64_ties = base_query_data
            .iter()
            .filter(|base| base.f64_tie_at_top10)
            .count();
        let depth_summaries = CANDIDATE_DEPTHS
            .iter()
            .copied()
            .enumerate()
            .map(|(index, depth)| depth_summary(depth, &accumulators[index]))
            .collect();
        summaries.push(PrecisionCaseSummary {
            geometry: geometry.name.clone(),
            bits,
            rows: geometry.rows.len(),
            dimension: 768,
            queries: base_query_data.len(),
            exact_payload_bytes: geometry.exact_bytes,
            quantized_payload_bytes: geometry.quantized_bytes[width_index],
            exact_f32_vs_independent_f64_top10_positions: exact_vs_f64,
            exact_f32_vs_independent_f64_denominator: base_query_data.len() * OUTPUT_K,
            f64_queries_with_top10_tie: f64_ties,
            exact_scan: timing_summary(
                &base_query_data
                    .iter()
                    .map(|base| base.exact_scan_us)
                    .collect::<Vec<_>>(),
            ),
            depths: depth_summaries,
        });
        if geometry.queries.len() != QUERY_COUNT {
            return Err("query trace composition failed".into());
        }
    }
    Ok(())
}

fn append_width_trace(
    existing: Vec<QueryTrace>,
    traces: Vec<CandidateTrace>,
    width_index: usize,
    base: &[BaseQueryData],
) -> Result<Vec<QueryTrace>, Box<dyn std::error::Error>> {
    if existing.is_empty() {
        return Ok(base
            .iter()
            .zip(traces)
            .map(|(base, trace)| {
                let mut widths = [empty_candidate_trace(2), empty_candidate_trace(4)];
                widths[width_index] = trace;
                QueryTrace {
                    query: base.query.clone(),
                    exact_f32_top10: base.exact_f32_top10.clone(),
                    exact_f64_top10: base.exact_f64_top10.clone(),
                    exact_f64_top10_scores: base.exact_f64_top10_scores.clone(),
                    f64_tie_at_top10: base.f64_tie_at_top10,
                    widths,
                    exact_scan_us: base.exact_scan_us,
                }
            })
            .collect());
    }
    if existing.len() != traces.len() {
        return Err("candidate traces are not aligned by query".into());
    }
    let mut output = existing;
    for (query, trace) in output.iter_mut().zip(traces) {
        query.widths[width_index] = trace;
    }
    Ok(output)
}

fn empty_candidate_trace(bits: u8) -> CandidateTrace {
    CandidateTrace {
        bits,
        points: Vec::new(),
        prefix_equivalent: [false; CANDIDATE_DEPTHS.len()],
        search_us: [0.0; CANDIDATE_DEPTHS.len()],
        rerank_us: [0.0; CANDIDATE_DEPTHS.len()],
    }
}

fn same_members(left: &[usize], right: &[usize]) -> bool {
    if left.len() != right.len() {
        return false;
    }
    let mut left = left.to_vec();
    let mut right = right.to_vec();
    left.sort_unstable();
    right.sort_unstable();
    left == right
}

fn depth_summary(depth: usize, accumulator: &DepthAccumulator) -> DepthSummary {
    DepthSummary {
        candidate_depth: depth,
        query_count: accumulator.search_times.len(),
        acquisition_exact_top10_positions: accumulator.acquisition_positions,
        acquisition_exact_top10_positions_denominator: accumulator.search_times.len() * OUTPUT_K,
        complete_acquisition_queries: accumulator.complete_acquisition_queries,
        raw_top10_correct_positions: accumulator.raw_positions,
        raw_top10_positions_denominator: accumulator.search_times.len() * OUTPUT_K,
        raw_top10_exact_queries: accumulator.raw_exact_queries,
        refined_top10_correct_positions: accumulator.refined_positions,
        refined_top10_positions_denominator: accumulator.search_times.len() * OUTPUT_K,
        refined_top10_exact_queries: accumulator.refined_exact_queries,
        refinement_changed_query_count: accumulator.changed,
        refinement_improved_query_count: accumulator.improved,
        refinement_worsened_query_count: accumulator.worsened,
        top1_raw_agreements: accumulator.raw_top1,
        top1_refined_agreements: accumulator.refined_top1,
        quantized_score_mae: if accumulator.score_errors.is_empty() {
            0.0
        } else {
            accumulator.score_errors.iter().sum::<f64>() / accumulator.score_errors.len() as f64
        },
        quantized_score_abs_error_p95: percentile(&accumulator.score_errors, 0.95),
        direct_search_prefix_equivalent_queries: accumulator.prefix_equivalent,
        search: timing_summary(&accumulator.search_times),
        exact_refinement: timing_summary(&accumulator.rerank_times),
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
    sorted[index]
}

fn to_points(hits: &[SearchHit]) -> Vec<CandidatePoint> {
    hits.iter()
        .map(|hit| CandidatePoint {
            row: hit.row,
            subject_id: hit.subject_id,
            score_bits: hit.score.to_bits(),
        })
        .collect()
}

fn prefix_matches(prefix: &[CandidatePoint], direct: &[SearchHit]) -> bool {
    prefix.len() == direct.len()
        && prefix.iter().zip(direct).all(|(left, right)| {
            left.row == right.row
                && left.subject_id == right.subject_id
                && left.score_bits == right.score.to_bits()
        })
}

fn exact_reference_f64(
    vectors: &[f32],
    query: &[f32],
    top_k: usize,
    epsilon: f64,
) -> (Vec<usize>, Vec<f64>, bool, Vec<f64>) {
    let dimension = query.len();
    let mut scores_by_row = Vec::with_capacity(vectors.len() / dimension);
    for row in vectors.chunks_exact(dimension) {
        scores_by_row.push(
            row.iter()
                .zip(query)
                .map(|(left, right)| f64::from(*left) * f64::from(*right))
                .sum::<f64>(),
        );
    }
    let mut order: Vec<usize> = (0..scores_by_row.len()).collect();
    order.sort_unstable_by(|left, right| {
        scores_by_row[*right]
            .total_cmp(&scores_by_row[*left])
            .then_with(|| left.cmp(right))
    });
    let boundary_tie = order.len() > top_k
        && (scores_by_row[order[top_k - 1]] - scores_by_row[order[top_k]]).abs() <= epsilon;
    let rows: Vec<usize> = order.iter().take(top_k).copied().collect();
    let scores: Vec<f64> = rows.iter().map(|row| scores_by_row[*row]).collect();
    (rows, scores, boundary_tie, scores_by_row)
}

fn micros(start: Instant) -> f64 {
    start.elapsed().as_secs_f64() * 1_000_000.0
}

fn median(values: &[f64]) -> f64 {
    let mut values = values.to_vec();
    values.sort_by(f64::total_cmp);
    if values.is_empty() {
        return 0.0;
    }
    if values.len().is_multiple_of(2) {
        (values[values.len() / 2 - 1] + values[values.len() / 2]) * 0.5
    } else {
        values[values.len() / 2]
    }
}
