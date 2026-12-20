pub mod e0_original_exact;
pub mod e1_original_eye;
pub mod e2_optimized_exact;
pub mod e3_optimized_eye;

use std::{
    cmp::Ordering,
    fs,
    path::{Path, PathBuf},
};

use hashbrown::HashSet;
use memchr::memchr_iter;
use memmap2::{Mmap, MmapOptions};
use phoenix_turboquant::{LloydMaxCodebook, VerifiedQuantizedIndex};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

pub const MAX_ROWS: usize = 100_000;
pub const MAX_DIM: usize = 16_384;
pub const MAX_VECTOR_BYTES: usize = 256 << 20;
pub const MAX_QUERY_BYTES: usize = 16 << 20;
pub const TOP_K: usize = 10;
pub const FLOAT_U: f64 = f64::EPSILON / 2.0;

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
pub struct QueryMeta {
    pub query: String,
    pub query_index: usize,
}
#[derive(Deserialize)]
struct VectorRowMeta {
    local_id: String,
    domain_id: String,
    row_index: usize,
}

#[derive(Clone, Debug, Serialize)]
pub struct QueryOutcome {
    pub query: String,
    pub query_index: usize,
    pub disposition: String,
    pub rows_refined: usize,
    pub refined_row_indices: Vec<usize>,
    pub exact_logical_bytes: usize,
    pub exact_page_footprint_bytes: usize,
    pub certified_order: Vec<String>,
    pub elapsed_ns: u128,
}

#[derive(Clone)]
pub struct RotationParams {
    pub permutation: [Vec<usize>; 2],
    pub signs: [Vec<f64>; 2],
    pub block: usize,
    pub dimension: usize,
    pub hash: [u8; 32],
}

pub struct SplitMix64(pub u64);
impl SplitMix64 {
    pub fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut x = self.0;
        x = (x ^ (x >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        x = (x ^ (x >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        x ^ (x >> 31)
    }
    pub fn bounded(&mut self, upper: usize) -> usize {
        ((self.next() as u128 * upper as u128) >> 64) as usize
    }
}

impl RotationParams {
    pub fn new(dimension: usize) -> Self {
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

    pub fn apply(&self, input: &[f32]) -> Vec<f64> {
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

    pub fn round_error(&self, input: &[f32]) -> f64 {
        let norm = norm_upper(input.iter().map(|x| f64::from(*x)));
        let gamma = gamma(8);
        let layer = gamma * (self.block as f64).sqrt() * norm;
        next_up(layer * (2.0 + layer / norm.max(f64::MIN_POSITIVE)))
    }
}

#[inline]
pub fn gamma(n: usize) -> f64 {
    let x = n as f64 * FLOAT_U;
    x / (1.0 - x)
}

#[inline]
pub fn next_up(x: f64) -> f64 {
    if x.is_nan() || x == f64::INFINITY {
        return x;
    }
    if x == 0.0 {
        return f64::from_bits(1);
    }
    let b = x.to_bits();
    f64::from_bits(if x > 0.0 { b + 1 } else { b - 1 })
}

#[inline]
pub fn next_down(x: f64) -> f64 {
    if x.is_nan() || x == f64::NEG_INFINITY {
        return x;
    }
    if x == 0.0 {
        return -f64::from_bits(1);
    }
    let b = x.to_bits();
    f64::from_bits(if x > 0.0 { b - 1 } else { b + 1 })
}

pub fn norm_upper<I: Iterator<Item = f64> + Clone>(iter: I) -> f64 {
    let mut sum = 0.0;
    let mut n = 0;
    for x in iter {
        sum += x * x;
        n += 1;
    }
    if sum == 0.0 {
        return 0.0;
    }
    next_up((sum / (1.0 - gamma(2 * n + 1))).sqrt())
}

pub fn sha256(bytes: &[u8]) -> String {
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

#[inline]
pub fn code_at(codes: &[u8], row: usize, group: usize, groups: usize, lanes: usize) -> u8 {
    let block = row / lanes;
    let lane = row % lanes;
    codes[(block * groups + group) * lanes + lane]
}

pub fn row_codes(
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

pub fn l2_bounds(a: &[f64], b: &[f64]) -> f64 {
    let mut diffs = Vec::with_capacity(a.len());
    for (&x, &y) in a.iter().zip(b) {
        diffs.push(x - y);
    }
    let observed = norm_upper(diffs.iter().copied());
    let arithmetic = FLOAT_U * (norm_upper(a.iter().copied()) + norm_upper(b.iter().copied()));
    next_up(observed + arithmetic)
}

pub fn compensated_dot(a: &[f64], b: &[f64]) -> (f64, f64, f64) {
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

pub fn exact_score(query: &[f32], row: &[f32]) -> (f64, f64) {
    let q = query.iter().map(|x| f64::from(*x)).collect::<Vec<_>>();
    let x = row.iter().map(|x| f64::from(*x)).collect::<Vec<_>>();
    let (s, e, _) = compensated_dot(&q, &x);
    (s, e)
}

#[inline]
pub fn id_cmp(a: usize, b: usize, keys: &[String]) -> Ordering {
    keys[a].cmp(&keys[b])
}

pub fn rank_by(values: &[f64], keys: &[String]) -> Vec<usize> {
    let mut ids = (0..values.len()).collect::<Vec<_>>();
    ids.sort_by(|&a, &b| {
        values[b]
            .partial_cmp(&values[a])
            .unwrap_or(Ordering::Equal)
            .then_with(|| id_cmp(a, b, keys))
    });
    ids
}

pub enum PayloadBuf {
    Mmap(Mmap),
    Owned(Vec<u8>),
}

impl AsRef<[u8]> for PayloadBuf {
    #[inline]
    fn as_ref(&self) -> &[u8] {
        match self {
            PayloadBuf::Mmap(m) => &m[..],
            PayloadBuf::Owned(v) => v.as_slice(),
        }
    }
}

pub struct AdmittedData {
    pub predecessor_root: PathBuf,
    pub generation_id: String,
    pub space_id: String,
    pub rows: usize,
    pub dimension: usize,
    pub groups: usize,
    pub lanes: usize,
    pub exact_map: PayloadBuf,
    pub tq_map: PayloadBuf,
    pub query_map: PayloadBuf,
    pub exact_sha: String,
    pub tq_sha: String,
    pub query_sha: String,
    pub keys: Vec<String>,
    pub query_meta: Vec<QueryMeta>,
    pub tq: Option<VerifiedQuantizedIndex>,
    pub codebook: LloydMaxCodebook,
    pub rotation: RotationParams,
    pub codes_offset: usize,
    pub codes_len: usize,
    pub scales_offset: usize,
    pub scales_len: usize,
    pub residuals: Vec<f64>,
    pub transform_errors: Vec<f64>,
    pub input_open_ns: u128,
    pub residual_construction_ns: u128,
}

impl AdmittedData {
    pub fn load() -> Result<Self, Box<dyn std::error::Error>> {
        let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        let pred_root = root
            .parent()
            .ok_or("missing parent")?
            .join("abyss-aperture-forge-01-v01");
        let bundle = pred_root.join("data/admission-bundle-v01");
        let data = bundle.join("vectors");

        let validation_start = std::time::Instant::now();
        let manifest_bytes = fs::read(bundle.join("SHA256-MANIFEST.json"))?;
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
        let generation_id = passport["generation_id"]
            .as_str()
            .ok_or("generation id")?
            .to_owned();
        let space_id = passport["space_id"].as_str().ok_or("space id")?.to_owned();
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
        let mut start = 0;
        for end in memchr_iter(b'\n', meta_bytes.as_slice()).chain(std::iter::once(meta_bytes.len()))
        {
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
        let query_meta: Vec<QueryMeta> =
            serde_json::from_slice(&fs::read(data.join("w1_query_vectors_manifest.json"))?)?;
        if query_meta.len() != 12 || query_values.len() != query_meta.len() * dimension {
            return Err("W1 query count/shape mismatch".into());
        }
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
        let codes_len = usize::try_from(header.codes_len)?;
        let c1 = c0
            .checked_add(codes_len)
            .ok_or("code range overflow")?;
        let codes = tq_map.get(c0..c1).ok_or("TQ4 code range")?;
        let s0 = usize::try_from(header.scales_offset)?;
        let scales_len = usize::try_from(header.scales_len)?;
        let s1 = s0
            .checked_add(scales_len)
            .ok_or("scale range overflow")?;
        let scales: &[f32] =
            bytemuck::try_cast_slice(tq_map.get(s0..s1).ok_or("TQ4 scale range")?)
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

        let residual_start = std::time::Instant::now();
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
        let residual_construction_ns = residual_start.elapsed().as_nanos();

        Ok(Self {
            predecessor_root: pred_root,
            generation_id,
            space_id,
            rows,
            dimension,
            groups,
            lanes,
            exact_map: PayloadBuf::Mmap(exact_map),
            tq_map: PayloadBuf::Mmap(tq_map),
            query_map: PayloadBuf::Mmap(query_map),
            exact_sha,
            tq_sha,
            query_sha,
            keys,
            query_meta,
            tq: Some(tq),
            codebook,
            rotation,
            codes_offset: c0,
            codes_len,
            scales_offset: s0,
            scales_len,
            residuals,
            transform_errors,
            input_open_ns,
            residual_construction_ns,
        })
    }

    pub fn from_synthetic(
        vectors: &[f32],
        queries: &[f32],
        rows: usize,
        dimension: usize,
        keys: Vec<String>,
    ) -> Result<Self, Box<dyn std::error::Error>> {
        if rows > MAX_ROWS
            || dimension > MAX_DIM
            || vectors.len() != rows * dimension
            || dimension % 8 != 0
            || queries.len() % dimension != 0
            || keys.len() != rows
        {
            return Err("synthetic shape/resource admission mismatch".into());
        }
        if vectors
            .iter()
            .chain(queries)
            .any(|x| !x.is_finite() || x.abs() > 2.0)
        {
            return Err("non-finite or out-of-contract numeric input".into());
        }
        let encoded = phoenix_turboquant::encode_vectors(vectors, rows, dimension, 4)?;
        let rotation = RotationParams::new(dimension);
        let groups = dimension / 2;
        let lanes = 8;
        let mut residuals = Vec::with_capacity(rows);
        let mut transform_errors = Vec::with_capacity(rows);
        let mut z = vec![0.0; dimension];
        for row in 0..rows {
            let x = &vectors[row * dimension..(row + 1) * dimension];
            let tx = rotation.apply(x);
            row_codes(
                row,
                &encoded.codes,
                groups,
                lanes,
                dimension,
                encoded.codebook.centroids(),
                encoded.scales[row],
                &mut z,
            );
            let bound = l2_bounds(&tx, &z);
            let tr = rotation.round_error(x);
            residuals.push(next_up(bound + tr));
            transform_errors.push(tr);
        }
        let codes_len = encoded.codes.len();
        let scales_bytes: &[u8] = bytemuck::cast_slice(&encoded.scales);
        let scales_len = scales_bytes.len();
        let mut tq_blob = Vec::with_capacity(codes_len + scales_len);
        tq_blob.extend_from_slice(&encoded.codes);
        tq_blob.extend_from_slice(scales_bytes);

        let exact_bytes: Vec<u8> = bytemuck::cast_slice(vectors).to_vec();
        let query_bytes: Vec<u8> = bytemuck::cast_slice(queries).to_vec();
        let qcount = queries.len() / dimension;
        let query_meta = (0..qcount)
            .map(|qi| QueryMeta {
                query: format!("SYN-{qi:02}"),
                query_index: qi,
            })
            .collect();

        Ok(Self {
            predecessor_root: PathBuf::new(),
            generation_id: "synthetic".to_string(),
            space_id: "synthetic".to_string(),
            rows,
            dimension,
            groups,
            lanes,
            exact_map: PayloadBuf::Owned(exact_bytes),
            tq_map: PayloadBuf::Owned(tq_blob),
            query_map: PayloadBuf::Owned(query_bytes),
            exact_sha: String::new(),
            tq_sha: String::new(),
            query_sha: String::new(),
            keys,
            query_meta,
            tq: None,
            codebook: encoded.codebook,
            rotation,
            codes_offset: 0,
            codes_len,
            scales_offset: codes_len,
            scales_len,
            residuals,
            transform_errors,
            input_open_ns: 0,
            residual_construction_ns: 0,
        })
    }

    #[inline]
    pub fn exact(&self) -> &[f32] {
        bytemuck::cast_slice(self.exact_map.as_ref())
    }

    #[inline]
    pub fn query_values(&self) -> &[f32] {
        bytemuck::cast_slice(self.query_map.as_ref())
    }

    #[inline]
    pub fn codes(&self) -> &[u8] {
        &self.tq_map.as_ref()[self.codes_offset..self.codes_offset + self.codes_len]
    }

    #[inline]
    pub fn scales(&self) -> &[f32] {
        bytemuck::cast_slice(
            &self.tq_map.as_ref()[self.scales_offset..self.scales_offset + self.scales_len],
        )
    }
}
