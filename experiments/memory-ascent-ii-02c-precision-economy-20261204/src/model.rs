use std::path::PathBuf;

use phoenix_memory_embeddings::EmbeddingRowV1;
use serde::Serialize;

pub const DIMENSION: usize = 768;
pub const QUERY_COUNT: usize = 32;
pub const OUTPUT_K: usize = 10;
pub const CANDIDATE_DEPTHS: [usize; 4] = [10, 32, 64, 128];
pub const GEOMETRIES: [&str; 4] = ["isotropic", "clustered", "anisotropic", "near_tied"];
pub const PARENT_A_MANIFEST_SHA256: &str =
    "1844488578205bdccbac2281fe5f67c7d44c441cd76278dfdaf1b007feef8aa3";
pub const PARENT_B_MANIFEST_SHA256: &str =
    "6933035bb546a8fd6ee79630bf73fb6b558f480d2aeccc9af51e04e01358d84f";
pub const PARENT_B_EXECUTABLE_SHA256: &str =
    "0caab9fbec6e9ccbb15d9ea3c13169a4ee1169cc1e12553a19d63b32e9d56c97";

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct CandidatePoint {
    pub row: usize,
    pub subject_id: u64,
    pub score_bits: u32,
}

#[derive(Clone, Debug)]
pub struct CandidateTrace {
    pub bits: u8,
    pub points: Vec<CandidatePoint>,
    pub prefix_equivalent: [bool; CANDIDATE_DEPTHS.len()],
    pub search_us: [f64; CANDIDATE_DEPTHS.len()],
    pub rerank_us: [f64; CANDIDATE_DEPTHS.len()],
}

#[derive(Clone, Debug)]
pub struct QueryTrace {
    pub query: Vec<f32>,
    pub exact_f32_top10: Vec<usize>,
    pub exact_f64_top10: Vec<usize>,
    pub exact_f64_top10_scores: Vec<f64>,
    pub f64_tie_at_top10: bool,
    pub widths: [CandidateTrace; 2],
    pub exact_scan_us: f64,
}

#[derive(Clone, Debug)]
pub struct GeometryData {
    pub name: String,
    pub seed: u64,
    pub exact_path: PathBuf,
    pub exact_sha256: String,
    pub exact_payload_sha256: String,
    pub exact_bytes: u64,
    pub vectors_offset: u64,
    pub vector_bytes: u64,
    pub rows: Vec<EmbeddingRowV1>,
    pub quantized_paths: [PathBuf; 2],
    pub quantized_sha256: [String; 2],
    pub quantized_bytes: [u64; 2],
    pub queries: Vec<QueryTrace>,
}

#[derive(Clone, Debug, Serialize)]
pub struct TimingSummary {
    pub samples: usize,
    pub p50_us: f64,
    pub p95_us: f64,
    pub mean_us: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct DepthSummary {
    pub candidate_depth: usize,
    pub query_count: usize,
    pub acquisition_exact_top10_positions: usize,
    pub acquisition_exact_top10_positions_denominator: usize,
    pub complete_acquisition_queries: usize,
    pub raw_top10_correct_positions: usize,
    pub raw_top10_positions_denominator: usize,
    pub raw_top10_exact_queries: usize,
    pub refined_top10_correct_positions: usize,
    pub refined_top10_positions_denominator: usize,
    pub refined_top10_exact_queries: usize,
    pub refinement_changed_query_count: usize,
    pub refinement_improved_query_count: usize,
    pub refinement_worsened_query_count: usize,
    pub top1_raw_agreements: usize,
    pub top1_refined_agreements: usize,
    pub quantized_score_mae: f64,
    pub quantized_score_abs_error_p95: f64,
    pub direct_search_prefix_equivalent_queries: usize,
    pub search: TimingSummary,
    pub exact_refinement: TimingSummary,
}

#[derive(Clone, Debug, Serialize)]
pub struct PrecisionCaseSummary {
    pub geometry: String,
    pub bits: u8,
    pub rows: usize,
    pub dimension: usize,
    pub queries: usize,
    pub exact_payload_bytes: u64,
    pub quantized_payload_bytes: u64,
    pub exact_f32_vs_independent_f64_top10_positions: usize,
    pub exact_f32_vs_independent_f64_denominator: usize,
    pub f64_queries_with_top10_tie: usize,
    pub exact_scan: TimingSummary,
    pub depths: Vec<DepthSummary>,
}

#[derive(Clone, Debug, Serialize)]
pub struct PrecisionReceipt {
    pub schema: String,
    pub status: String,
    pub source_experiment: String,
    pub source_manifest_sha256: String,
    pub source_numerical_receipt_sha256: String,
    pub source_assets_verified: usize,
    pub independent_reference: String,
    pub tie_policy: String,
    pub f64_ambiguity_epsilon: f64,
    pub exact_kernel_contract: String,
    pub cases: Vec<PrecisionCaseSummary>,
    pub limitations: Vec<String>,
}

#[derive(Clone, Debug, Serialize)]
pub struct CandidateTraceExport {
    pub schema: String,
    pub rows_by_query: Vec<CandidateTraceCaseExport>,
}

#[derive(Clone, Debug, Serialize)]
pub struct CandidateTraceCaseExport {
    pub geometry: String,
    pub bits: u8,
    pub exact_payload_sha256: String,
    pub row_count: usize,
    pub dimension: usize,
    pub queries: Vec<QueryCandidateExport>,
}

#[derive(Clone, Debug, Serialize)]
pub struct QueryCandidateExport {
    pub query_index: usize,
    pub exact_f32_top10_rows: Vec<usize>,
    pub exact_f64_top10_rows: Vec<usize>,
    pub top128_rows: Vec<usize>,
    pub top128_scores_f32_bits: Vec<u32>,
}

#[derive(Clone, Debug, Serialize)]
pub struct ParentPins {
    pub ii02b_manifest_expected: String,
    pub ii02b_manifest_observed: String,
    pub ii02a_manifest_expected: String,
    pub ii02a_manifest_observed: String,
    pub ii02a_source_files_verified: usize,
    pub ii02a_large_fixture_artifacts_verified: usize,
    pub ii02a_numerical_receipt_sha256: String,
    pub ii02b_v05_executable_sha256: String,
    pub bc103_manifest_sha256: String,
    pub bc101_manifest_sha256: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct RunReceipt {
    pub schema: String,
    pub identity: String,
    pub status: String,
    pub workspace: String,
    pub parents: ParentPins,
    pub precision: PrecisionReceipt,
    pub integrity: crate::integrity::IntegrityReceipt,
    pub retention: crate::retention::RetentionReceipt,
    pub elapsed_us: u64,
}

pub fn timing_summary(values: &[f64]) -> TimingSummary {
    if values.is_empty() {
        return TimingSummary {
            samples: 0,
            p50_us: 0.0,
            p95_us: 0.0,
            mean_us: 0.0,
        };
    }
    let mut sorted = values.to_vec();
    sorted.sort_by(f64::total_cmp);
    let p50 = if sorted.len().is_multiple_of(2) {
        (sorted[sorted.len() / 2 - 1] + sorted[sorted.len() / 2]) * 0.5
    } else {
        sorted[sorted.len() / 2]
    };
    let p95_index = ((sorted.len() as f64 * 0.95).ceil() as usize)
        .saturating_sub(1)
        .min(sorted.len() - 1);
    TimingSummary {
        samples: sorted.len(),
        p50_us: p50,
        p95_us: sorted[p95_index],
        mean_us: sorted.iter().sum::<f64>() / sorted.len() as f64,
    }
}

pub fn rows_equal(left: &[CandidatePoint], right: &[phoenix_turboquant::SearchHit]) -> bool {
    left.len() == right.len()
        && left.iter().zip(right).all(|(a, b)| {
            a.row == b.row && a.subject_id == b.subject_id && a.score_bits == b.score.to_bits()
        })
}

pub fn recall_count(reference: &[usize], observed: &[usize]) -> usize {
    reference
        .iter()
        .filter(|row| observed.contains(row))
        .count()
}

pub fn sha256_file(path: &std::path::Path) -> Result<String, Box<dyn std::error::Error>> {
    use sha2::{Digest, Sha256};
    use std::io::Read;
    let mut file = std::fs::File::open(path)?;
    let mut hash = Sha256::new();
    let mut buffer = [0_u8; 64 * 1024];
    loop {
        let count = file.read(&mut buffer)?;
        if count == 0 {
            break;
        }
        hash.update(&buffer[..count]);
    }
    Ok(format!("{:x}", hash.finalize()))
}

pub fn write_json_new<T: serde::Serialize>(
    path: &std::path::Path,
    value: &T,
) -> Result<(), Box<dyn std::error::Error>> {
    use std::io::Write;
    let mut file = std::fs::OpenOptions::new()
        .create_new(true)
        .write(true)
        .open(path)?;
    file.write_all(&serde_json::to_vec_pretty(value)?)?;
    file.write_all(b"\n")?;
    file.sync_all()?;
    Ok(())
}
