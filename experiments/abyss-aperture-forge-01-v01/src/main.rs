use std::{
    cmp::Ordering,
    fs,
    path::{Path, PathBuf},
    time::Instant,
};

use hashbrown::HashSet;
use memchr::memchr_iter;
use memmap2::{Mmap, MmapOptions};
use phoenix_turboquant::{LloydMaxCodebook, SearchKernel, VerifiedQuantizedIndex};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

const MAX_ROWS: usize = 100_000;
const MAX_DIM: usize = 16_384;
const MAX_VECTOR_BYTES: usize = 256 << 20;
const MAX_QUERY_BYTES: usize = 16 << 20;
const TOP_K: usize = 10;
const FLOAT_U: f64 = f64::EPSILON / 2.0;

#[derive(Deserialize)]
struct SourceManifest {
    files: std::collections::HashMap<String, FileEntry>,
}
#[derive(Deserialize)]
struct FileEntry {
    bytes: usize,
    sha256: String,
}
#[derive(Deserialize)]
struct QueryMeta {
    query: String,
    query_index: usize,
}
#[derive(Deserialize)]
struct VectorRowMeta {
    local_id: String,
    domain_id: String,
    row_index: usize,
}
#[derive(Serialize)]
struct RowBound {
    row: usize,
    subject_id: u64,
    canonical_id: String,
    residual_l2_upper: f64,
    residual_transform_error: f64,
}
#[derive(Serialize)]
struct QueryRow {
    row: usize,
    center_score: f64,
    approximation_score: f64,
    radius: f64,
    lower: f64,
    upper: f64,
}
#[derive(Serialize)]
struct QueryResult {
    query: String,
    query_index: usize,
    top_k: usize,
    disposition: String,
    rows_refined: usize,
    refined_row_indices: Vec<usize>,
    exact_logical_bytes: usize,
    exact_page_footprint_bytes: usize,
    aperture_elapsed_ns: u128,
    query_prepare_ns: u128,
    tq4_diagnostic_elapsed_ns: u128,
    refinement_elapsed_ns: u128,
    direct_baseline_p50_ns: u128,
    direct_baseline_samples_ns: Vec<u128>,
    center_approximation_max_abs_delta: f64,
    certified_order: Vec<String>,
    row_bounds: Vec<QueryRow>,
}
#[derive(Serialize)]
struct RunResult {
    schema: &'static str,
    campaign: &'static str,
    source_generation_id: String,
    space_id: String,
    rows: usize,
    dimension: usize,
    bits: u8,
    top_k: usize,
    exact_bytes: usize,
    tq4_bytes: usize,
    residual_ledger_bytes: usize,
    source_bundle_hashes_rechecked: Vec<String>,
    codebook_hash: String,
    rotation_hash: String,
    codes_hash: String,
    scales_hash: String,
    q_transform_bound_contract: String,
    arithmetic_contract: String,
    measurement_order: String,
    input_open_and_validation_ns: u128,
    residual_construction_ns: u128,
    tqs_approximate_max_abs_delta_over_all_query_rows: f64,
    certified_queries: usize,
    unresolved_queries: usize,
    queries: Vec<QueryResult>,
}

#[derive(Clone)]
struct RotationParams {
    permutation: [Vec<usize>; 2],
    signs: [Vec<f64>; 2],
    block: usize,
    dimension: usize,
    hash: [u8; 32],
}
struct SplitMix64(u64);
impl SplitMix64 {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut x = self.0;
        x = (x ^ (x >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        x = (x ^ (x >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        x ^ (x >> 31)
    }
    fn bounded(&mut self, upper: usize) -> usize {
        ((self.next() as u128 * upper as u128) >> 64) as usize
    }
}
impl RotationParams {
    fn new(dimension: usize) -> Self {
        let block = 1usize << dimension.trailing_zeros();
        let mut rng = SplitMix64(0x7A11_5EED_D15C_A11E ^ dimension as u64);
        let mut permutation: [Vec<usize>; 2] = std::array::from_fn(|_| (0..dimension).collect());
        let mut signs: [Vec<f64>; 2] = std::array::from_fn(|_| vec![0.0; dimension]);
        for round in 0..2 {
            for i in (1..dimension).rev() {
                let j = rng.bounded(i + 1);
                permutation[round].swap(i, j);
            }
            for s in &mut signs[round] {
                *s = if rng.next() & 1 == 0 { -1.0 } else { 1.0 };
            }
        }
        let mut h = blake3::Hasher::new();
        h.update(b"phoenix/permute-sign-block-hadamard/2-rounds/splitmix64-v1");
        h.update(&(dimension as u64).to_le_bytes());
        h.update(&(block as u64).to_le_bytes());
        for r in 0..2 {
            for p in &permutation[r] {
                h.update(&(*p as u32).to_le_bytes());
            }
            for s in &signs[r] {
                h.update(&(*s as f32).to_le_bytes());
            }
        }
        Self {
            permutation,
            signs,
            block,
            dimension,
            hash: *h.finalize().as_bytes(),
        }
    }
    fn apply(&self, input: &[f32]) -> Vec<f64> {
        let mut row = input.iter().map(|x| f64::from(*x)).collect::<Vec<_>>();
        for round in 0..2 {
            let mut gathered = vec![0.0; self.dimension];
            for i in 0..self.dimension {
                gathered[i] = row[self.permutation[round][i]] * self.signs[round][i];
            }
            for block in gathered.chunks_exact_mut(self.block) {
                let mut width = 1;
                while width < self.block {
                    for base in (0..self.block).step_by(width * 2) {
                        for lane in 0..width {
                            let a = block[base + lane];
                            let b = block[base + width + lane];
                            block[base + lane] = a + b;
                            block[base + width + lane] = a - b;
                        }
                    }
                    width *= 2;
                }
                let factor = 1.0 / (self.block as f64).sqrt();
                for value in block {
                    *value *= factor;
                }
            }
            row = gathered;
        }
        row
    }
    fn round_error(&self, input: &[f32]) -> f64 {
        let norm = norm_upper(input.iter().map(|x| f64::from(*x)));
        let gamma = gamma(8);
        let layer = gamma * (self.block as f64).sqrt() * norm;
        next_up(layer * (2.0 + layer / norm.max(f64::MIN_POSITIVE)))
    }
}
fn gamma(n: usize) -> f64 {
    let x = n as f64 * FLOAT_U;
    x / (1.0 - x)
}
fn next_up(x: f64) -> f64 {
    if x.is_nan() || x == f64::INFINITY {
        return x;
    }
    if x == 0.0 {
        return f64::from_bits(1);
    }
    let b = x.to_bits();
    f64::from_bits(if x > 0.0 { b + 1 } else { b - 1 })
}
fn next_down(x: f64) -> f64 {
    if x.is_nan() || x == f64::NEG_INFINITY {
        return x;
    }
    if x == 0.0 {
        return -f64::from_bits(1);
    }
    let b = x.to_bits();
    f64::from_bits(if x > 0.0 { b - 1 } else { b + 1 })
}
fn norm_upper<I: Iterator<Item = f64> + Clone>(iter: I) -> f64 {
    let vals = iter;
    let mut sum = 0.0;
    let mut n = 0;
    for x in vals {
        sum += x * x;
        n += 1;
    }
    if sum == 0.0 {
        return 0.0;
    }
    next_up((sum / (1.0 - gamma(2 * n + 1))).sqrt())
}
fn sha256(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}
fn map_file(path: &Path, ceiling: usize) -> Result<Mmap, Box<dyn std::error::Error>> {
    let f = fs::File::open(path)?;
    let len = usize::try_from(f.metadata()?.len())?;
    if len > ceiling {
        return Err(format!("resource ceiling exceeded: {} bytes", len).into());
    }
    if len == 0 {
        return Err("empty input".into());
    }
    Ok(unsafe { MmapOptions::new().map(&f)? })
}
fn canonical(root: &str, local: &str) -> String {
    format!("{root}::{local}")
}
fn code_at(codes: &[u8], row: usize, group: usize, groups: usize, lanes: usize) -> u8 {
    let block = row / lanes;
    let lane = row % lanes;
    codes[(block * groups + group) * lanes + lane]
}
fn row_codes(
    row: usize,
    codes: &[u8],
    groups: usize,
    lanes: usize,
    d: usize,
    centroids: &[f32],
    scale: f32,
    out: &mut [f64],
) {
    for group in 0..groups {
        let packed = code_at(codes, row, group, groups, lanes);
        let j = group * 2;
        out[j] = f64::from(scale) * f64::from(centroids[(packed & 15) as usize]);
        out[j + 1] = f64::from(scale) * f64::from(centroids[(packed >> 4) as usize]);
    }
    debug_assert_eq!(out.len(), d);
}
fn l2_bounds(a: &[f64], b: &[f64]) -> f64 {
    let mut diffs = Vec::with_capacity(a.len());
    for (&x, &y) in a.iter().zip(b) {
        diffs.push(x - y);
    }
    let observed = norm_upper(diffs.iter().copied());
    let arithmetic = FLOAT_U * (norm_upper(a.iter().copied()) + norm_upper(b.iter().copied()));
    next_up(observed + arithmetic)
}
fn compensated_dot(a: &[f64], b: &[f64]) -> (f64, f64, f64) {
    let mut sum = 0.0;
    let mut correction = 0.0;
    let mut abs_sum = 0.0;
    for (&x, &y) in a.iter().zip(b) {
        let product = x * y;
        abs_sum += product.abs();
        let t = sum + product;
        if sum.abs() >= product.abs() {
            correction += (sum - t) + product
        } else {
            correction += (product - t) + sum
        };
        sum = t;
    }
    let score = sum + correction;
    let error = next_up(gamma(6 * a.len() + 4) * abs_sum);
    (score, error, abs_sum)
}
fn exact_score(query: &[f32], row: &[f32]) -> (f64, f64) {
    let q = query.iter().map(|x| f64::from(*x)).collect::<Vec<_>>();
    let x = row.iter().map(|x| f64::from(*x)).collect::<Vec<_>>();
    let (s, e, _) = compensated_dot(&q, &x);
    (s, e)
}
fn direct_baseline_samples(
    query: &[f32],
    exact: &[f32],
    rows: usize,
    dimension: usize,
    keys: &[String],
) -> Vec<u128> {
    let mut samples = Vec::with_capacity(7);
    for _ in 0..7 {
        let start = Instant::now();
        let scores = (0..rows)
            .map(|row| exact_score(query, &exact[row * dimension..(row + 1) * dimension]).0)
            .collect::<Vec<_>>();
        let order = rank_by(&scores, keys);
        std::hint::black_box(&order[..TOP_K.min(rows)]);
        samples.push(start.elapsed().as_nanos());
    }
    samples.sort_unstable();
    samples
}
fn id_cmp(a: usize, b: usize, keys: &[String]) -> Ordering {
    keys[a].cmp(&keys[b])
}
fn rank_by(values: &[f64], keys: &[String]) -> Vec<usize> {
    let mut ids = (0..values.len()).collect::<Vec<_>>();
    ids.sort_by(|&a, &b| {
        values[b]
            .partial_cmp(&values[a])
            .unwrap_or(Ordering::Equal)
            .then_with(|| id_cmp(a, b, keys))
    });
    ids
}
fn float_hex(value: &[u8; 32]) -> String {
    value.iter().map(|b| format!("{b:02x}")).collect()
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let data = root.join("data/admission-bundle-v01/vectors");
    let validation_start = Instant::now();
    let manifest_bytes = fs::read(root.join("data/admission-bundle-v01/SHA256-MANIFEST.json"))?;
    let source_manifest: SourceManifest = serde_json::from_slice(&manifest_bytes)?;
    let exact_path = data.join("vectors_f32.bin");
    let tq_path = data.join("vectors_tq4.bin");
    let query_path = data.join("w1_query_vectors_f32.bin");
    let exact_map = map_file(&exact_path, MAX_VECTOR_BYTES)?;
    let tq_map = map_file(&tq_path, MAX_VECTOR_BYTES)?;
    let query_map = map_file(&query_path, MAX_QUERY_BYTES)?;
    let exact_sha = sha256(&exact_map);
    let tq_sha = sha256(&tq_map);
    let query_sha = sha256(&query_map);
    for (name, digest) in [
        ("vectors/vectors_f32.bin", &exact_sha),
        ("vectors/vectors_tq4.bin", &tq_sha),
        ("vectors/w1_query_vectors_f32.bin", &query_sha),
    ] {
        let e = source_manifest
            .files
            .get(name)
            .ok_or("source hash absent")?;
        if e.sha256 != *digest
            || e.bytes
                != match name {
                    "vectors/vectors_f32.bin" => exact_map.len(),
                    "vectors/vectors_tq4.bin" => tq_map.len(),
                    _ => query_map.len(),
                }
        {
            return Err(format!("source hash mismatch: {name}").into());
        }
    }
    let exact: &[f32] = bytemuck::try_cast_slice(&exact_map[..])
        .map_err(|e| format!("exact vector cast: {e:?}"))?;
    let query_values: &[f32] = bytemuck::try_cast_slice(&query_map[..])
        .map_err(|e| format!("query vector cast: {e:?}"))?;
    let passport: serde_json::Value =
        serde_json::from_slice(&fs::read(data.join("generation_passport.json"))?)?;
    let generation = passport["generation_id"]
        .as_str()
        .ok_or("generation id")?
        .to_owned();
    let space = passport["space_id"].as_str().ok_or("space id")?.to_owned();
    let rows = passport["rows"].as_u64().ok_or("rows")? as usize;
    let dimension = passport["dimension"].as_u64().ok_or("dimension")? as usize;
    if rows > MAX_ROWS
        || dimension > MAX_DIM
        || exact.len() != rows.checked_mul(dimension).ok_or("dimension overflow")?
        || dimension % 8 != 0
        || query_values.len() % dimension != 0
    {
        return Err("population shape/resource admission mismatch".into());
    }
    if exact
        .iter()
        .chain(query_values)
        .any(|x| !x.is_finite() || x.abs() > 2.0)
    {
        return Err("non-finite or out-of-contract numeric input".into());
    }
    let meta_bytes = fs::read(data.join("vectors_manifest.jsonl"))?;
    let _text = simdutf8::basic::from_utf8(&meta_bytes)?;
    let mut keys = vec![String::new(); rows];
    let mut seen = HashSet::with_capacity(rows);
    let mut count = 0;
    for (start, end) in memchr_iter(b'\n', meta_bytes.as_slice()).map(|end| (end, end)) {
        let _ = (start, end);
    }
    let mut start = 0;
    for end in memchr_iter(b'\n', meta_bytes.as_slice()).chain(std::iter::once(meta_bytes.len())) {
        if end > start {
            let row: VectorRowMeta = serde_json::from_slice(&meta_bytes[start..end])?;
            if row.row_index != count || row.row_index >= rows {
                return Err("vector identity order mismatch".into());
            }
            let key = canonical(&row.domain_id, &row.local_id);
            if !seen.insert(key.clone()) {
                return Err("duplicate canonical vector identity".into());
            }
            keys[row.row_index] = key;
            count += 1;
        }
        start = end + 1;
    }
    if count != rows {
        return Err("vector identity count mismatch".into());
    }
    let mut query_meta: Vec<QueryMeta> =
        serde_json::from_slice(&fs::read(data.join("w1_query_vectors_manifest.json"))?)?;
    if query_meta.len() != 12 || query_values.len() != query_meta.len() * dimension {
        return Err("W1 query count/shape mismatch".into());
    }
    let order_seed = std::env::var("AF_ORDER_SEED")
        .ok()
        .and_then(|value| value.parse::<u64>().ok())
        .unwrap_or(0xA93E_2026_1201);
    let mut order_rng = SplitMix64(order_seed);
    for i in (1..query_meta.len()).rev() {
        let j = order_rng.bounded(i + 1);
        query_meta.swap(i, j);
    }
    let baseline_first =
        std::env::var("AF_BASELINE_FIRST").is_ok_and(|value| value.eq_ignore_ascii_case("true"));
    let tq = VerifiedQuantizedIndex::open(&tq_path)?;
    let header = tq.header();
    if tq.len() != rows
        || tq.dimension() != dimension
        || tq.bits() != 4
        || header.block_vectors != 8
        || header.row_count as usize != rows
    {
        return Err("TQ4 artifact contract mismatch".into());
    }
    let ids = tq.subject_ids()?;
    if ids.len() != rows || ids.iter().enumerate().any(|(i, id)| *id as usize != i + 1) {
        return Err("TQ4 IDs do not map row+1".into());
    }
    let codebook = LloydMaxCodebook::new(4, dimension)?;
    let rotation = RotationParams::new(dimension);
    if codebook.hash() != header.codebook_hash || rotation.hash != header.rotation_hash {
        return Err("TQ4 codebook or rotation identity mismatch".into());
    }
    let c0 = usize::try_from(header.codes_offset)?;
    let c1 = c0
        .checked_add(usize::try_from(header.codes_len)?)
        .ok_or("code range overflow")?;
    let codes = tq_map.get(c0..c1).ok_or("TQ4 code range")?;
    let s0 = usize::try_from(header.scales_offset)?;
    let s1 = s0
        .checked_add(usize::try_from(header.scales_len)?)
        .ok_or("scale range overflow")?;
    let scales: &[f32] = bytemuck::try_cast_slice(tq_map.get(s0..s1).ok_or("TQ4 scale range")?)
        .map_err(|e| format!("scale cast: {e:?}"))?;
    if scales.len() != rows {
        return Err("TQ4 scales count mismatch".into());
    }
    let groups = dimension / 2;
    let lanes = 8;
    if codes.len() != (rows.next_multiple_of(lanes)) * groups {
        return Err("TQ4 code layout mismatch".into());
    }
    let input_open_ns = validation_start.elapsed().as_nanos();
    let residual_start = Instant::now();
    let mut residuals = Vec::with_capacity(rows);
    let mut transform_errors = Vec::with_capacity(rows);
    let mut z = vec![0.0; dimension];
    for row in 0..rows {
        let x = &exact[row * dimension..(row + 1) * dimension];
        let tx = rotation.apply(x);
        row_codes(
            row,
            codes,
            groups,
            lanes,
            dimension,
            codebook.centroids(),
            scales[row],
            &mut z,
        );
        let bound = l2_bounds(&tx, &z);
        let tr = rotation.round_error(x);
        let eps = next_up(bound + tr);
        residuals.push(eps);
        transform_errors.push(tr);
    }
    let residual_ns = residual_start.elapsed().as_nanos();
    let residual_path = root.join("results/AF-01-RESIDUAL-ATLAS-V01.json");
    let row_bounds = (0..rows)
        .map(|row| RowBound {
            row,
            subject_id: ids[row],
            canonical_id: keys[row].clone(),
            residual_l2_upper: residuals[row],
            residual_transform_error: transform_errors[row],
        })
        .collect::<Vec<_>>();
    fs::write(
        &residual_path,
        serde_json::to_vec_pretty(
            &serde_json::json!({"schema":"abyss.aperture_forge.residual_atlas.v1","campaign":"abyss-aperture-forge-01-v01","generation_id":generation,"space_id":space,"rows":rows,"dimension":dimension,"bits":4,"source_exact_sha256":exact_sha,"source_tq4_sha256":tq_sha,"codebook_hash":float_hex(&codebook.hash()),"codebook_centroids":codebook.centroids(),"rotation_hash":float_hex(&rotation.hash),"residual_norm_contract":"real Euclidean norm in exact orthogonal transform coordinates; binary64 transform and norm forward-error allowances included; admission limited to finite |coordinate|<=2, d=768, block=256","records":row_bounds}),
        )?,
    )?;
    let mut direct_samples_by_query = hashbrown::HashMap::with_capacity(query_meta.len());
    if baseline_first {
        for qm in &query_meta {
            let q = &query_values[qm.query_index * dimension..(qm.query_index + 1) * dimension];
            direct_samples_by_query.insert(
                qm.query_index,
                direct_baseline_samples(q, exact, rows, dimension, &keys),
            );
        }
    }
    let mut query_results = Vec::with_capacity(query_meta.len());
    let mut global_tq_delta = 0.0f64;
    let mut certified = 0;
    let mut unresolved = 0;
    for qm in query_meta {
        let q = &query_values[qm.query_index * dimension..(qm.query_index + 1) * dimension];
        let prep_start = Instant::now();
        let qrot = rotation.apply(q);
        let qnorm = norm_upper(q.iter().map(|x| f64::from(*x)));
        let qround = rotation.round_error(q);
        let query_prepare_ns = prep_start.elapsed().as_nanos();
        let mut centers = vec![0.0; rows];
        let mut radii = vec![0.0; rows];
        let mut approx = vec![0.0; rows];
        let mut row_z = vec![0.0; dimension];
        let tq_start = Instant::now();
        let native_hits = tq.search(q, rows, SearchKernel::Auto)?;
        for hit in native_hits {
            approx[hit.row] = f64::from(hit.score);
        }
        let tq4_diagnostic_elapsed_ns = tq_start.elapsed().as_nanos();
        let aperture_start = Instant::now();
        for row in 0..rows {
            row_codes(
                row,
                codes,
                groups,
                lanes,
                dimension,
                codebook.centroids(),
                scales[row],
                &mut row_z,
            );
            let (center, doterr, abs_sum) = compensated_dot(&qrot, &row_z);
            let z_norm = norm_upper(row_z.iter().copied());
            centers[row] = center;
            let center_error =
                next_up(qround * z_norm + doterr + gamma(6 * dimension + 4) * abs_sum);
            radii[row] = next_up(qnorm * residuals[row] + center_error);
            global_tq_delta = global_tq_delta.max((approx[row] - center).abs());
        }
        let mut lows = vec![0.0; rows];
        let mut highs = vec![0.0; rows];
        for row in 0..rows {
            lows[row] = next_down(centers[row] - radii[row]);
            highs[row] = next_up(centers[row] + radii[row]);
        }
        let aperture_elapsed = aperture_start.elapsed().as_nanos();
        let ref_start = Instant::now();
        let mut exact_scores = vec![None::<(f64, f64)>; rows];
        let mut pages = HashSet::new();
        let mut logical_bytes = 0usize;
        let mut disposition = "UNRESOLVED".to_string();
        let mut final_order = Vec::new();
        for _round in 0..=rows {
            let lower_order = rank_by(&lows, &keys);
            let selected = &lower_order[..TOP_K.min(rows)];
            let kth = *selected.last().ok_or("empty ranking")?;
            let mut to_refine = Vec::new();
            for row in 0..rows {
                let may_enter =
                    highs[row] > lows[kth] || (highs[row] == lows[kth] && keys[row] < keys[kth]);
                if may_enter && exact_scores[row].is_none() {
                    to_refine.push(row);
                }
            }
            if to_refine.is_empty() {
                let ordered = rank_by(&lows, &keys);
                let chosen = &ordered[..TOP_K.min(rows)];
                let floor = lows[*chosen.last().unwrap()];
                let mut outside_ok = true;
                for &row in ordered.iter().skip(chosen.len()) {
                    if highs[row] > floor
                        || (highs[row] == floor && keys[row] < keys[*chosen.last().unwrap()])
                    {
                        outside_ok = false;
                        break;
                    }
                }
                let adjacent_ok = chosen.windows(2).all(|w| {
                    lows[w[0]] > highs[w[1]]
                        || (lows[w[0]] == highs[w[1]] && keys[w[0]] < keys[w[1]])
                });
                if outside_ok && adjacent_ok {
                    disposition = if logical_bytes == exact.len() * 4 {
                        "CERTIFIED_DIRECT"
                    } else {
                        "CERTIFIED_SELECTIVE"
                    }
                    .to_string();
                    final_order = chosen.to_vec();
                    break;
                }
                disposition = "UNRESOLVED_ARITHMETIC_MARGIN".to_string();
                final_order = ordered.into_iter().take(TOP_K).collect();
                break;
            }
            for row in to_refine {
                let start = row * dimension;
                let vector = &exact[start..start + dimension];
                let (score, err) = exact_score(q, vector);
                exact_scores[row] = Some((score, err));
                lows[row] = next_down(score - err);
                highs[row] = next_up(score + err);
                logical_bytes += dimension * 4;
                let byte_start = start * 4;
                let byte_end = (start + dimension) * 4 - 1;
                for page in byte_start / 4096..=byte_end / 4096 {
                    pages.insert(page);
                }
            }
            if logical_bytes >= exact.len() * 4 {
                disposition = "DIRECT_SCAN_UNRESOLVED_OR_CERTIFIED".to_string();
            }
        }
        if disposition == "UNRESOLVED" {
            disposition = "DIRECT_SCAN_UNRESOLVED_OR_CERTIFIED".to_string();
        }
        let lower_order = rank_by(&lows, &keys);
        if final_order.is_empty() {
            final_order = lower_order.iter().take(TOP_K).copied().collect();
        }
        if disposition.starts_with("CERTIFIED") {
            certified += 1
        } else {
            unresolved += 1
        }
        let row_bounds = (0..rows)
            .map(|row| QueryRow {
                row,
                center_score: centers[row],
                approximation_score: approx[row],
                radius: radii[row],
                lower: lows[row],
                upper: highs[row],
            })
            .collect();
        let refined_row_indices = exact_scores
            .iter()
            .enumerate()
            .filter_map(|(row, score)| score.as_ref().map(|_| row))
            .collect();
        query_results.push(QueryResult {
            query: qm.query,
            query_index: qm.query_index,
            top_k: TOP_K,
            disposition,
            rows_refined: logical_bytes / (dimension * 4),
            refined_row_indices,
            exact_logical_bytes: logical_bytes,
            exact_page_footprint_bytes: pages.len() * 4096,
            aperture_elapsed_ns: aperture_elapsed,
            query_prepare_ns,
            tq4_diagnostic_elapsed_ns,
            refinement_elapsed_ns: ref_start.elapsed().as_nanos(),
            direct_baseline_p50_ns: 0,
            direct_baseline_samples_ns: Vec::new(),
            center_approximation_max_abs_delta: centers
                .iter()
                .zip(&approx)
                .map(|(a, b)| (a - b).abs())
                .fold(0.0, f64::max),
            certified_order: final_order.iter().map(|i| keys[*i].clone()).collect(),
            row_bounds,
        });
    }
    if !baseline_first {
        for query_result in &query_results {
            let q_index = query_result.query_index;
            let q = &query_values[q_index * dimension..(q_index + 1) * dimension];
            direct_samples_by_query.insert(
                q_index,
                direct_baseline_samples(q, exact, rows, dimension, &keys),
            );
        }
    }
    for query_result in &mut query_results {
        let samples = direct_samples_by_query
            .remove(&query_result.query_index)
            .ok_or("direct baseline sample missing")?;
        query_result.direct_baseline_p50_ns = samples[samples.len() / 2];
        query_result.direct_baseline_samples_ns = samples;
    }
    let out=RunResult{schema:"abyss.aperture_forge.candidate_run.v1",campaign:"abyss-aperture-forge-01-v01",source_generation_id:generation,space_id:space,rows,dimension,bits:4,top_k:TOP_K,exact_bytes:exact_map.len(),tq4_bytes:tq_map.len(),residual_ledger_bytes:rows*8,source_bundle_hashes_rechecked:vec![exact_sha,tq_sha,query_sha],codebook_hash:float_hex(&codebook.hash()),rotation_hash:float_hex(&rotation.hash),codes_hash:float_hex(&header.codes_hash),scales_hash:float_hex(&header.scales_hash),q_transform_bound_contract:"gamma_8 butterfly error bound over two exact-power-of-two 256-coordinate Hadamard rounds; center dot gamma bound; score enclosure is qnorm*residual_l2 + scorer finite-arithmetic bound".into(),arithmetic_contract:"Target is exact real inner product of stored binary32 query and source vector; canonical typed identity breaks true ties. Rust compensated f64 scores are diagnostic/fallback approximations bounded by gamma_(6d+4); Python math.fsum independently checks ranking.".into(),measurement_order:format!("fisher-yates query order seed={order_seed}; direct-first={baseline_first}; 7 warm direct samples per query; native TQ4 approximate timing recorded separately; no controlled cold I/O"),input_open_and_validation_ns:input_open_ns,residual_construction_ns:residual_ns,tqs_approximate_max_abs_delta_over_all_query_rows:global_tq_delta,certified_queries:certified,unresolved_queries:unresolved,queries:query_results};
    fs::write(
        root.join("results/AF-01-02-CANDIDATE-RUN-V01.json"),
        serde_json::to_vec_pretty(&out)?,
    )?;
    println!("rows={} d={} queries={} certified={} unresolved={} residual_ns={} input_validation_ns={} max_tq_vs_center_abs={:.9e}",rows,dimension,out.queries.len(),certified,unresolved,residual_ns,input_open_ns,global_tq_delta);
    for q in &out.queries {
        println!("{} disposition={} refined={}/{} logical_bytes={} page_bytes={} aperture_ns={} refine_ns={}",q.query,q.disposition,q.rows_refined,rows,q.exact_logical_bytes,q.exact_page_footprint_bytes,q.aperture_elapsed_ns,q.refinement_elapsed_ns);
    }
    Ok(())
}

#[cfg(test)]
mod tests;
