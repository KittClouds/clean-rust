use std::path::{Path, PathBuf};

use phoenix_memory_embeddings::VerifiedEmbeddingPagesV1;

use crate::model::{DIMENSION, GEOMETRIES, GeometryData, PARENT_A_MANIFEST_SHA256, sha256_file};

const A_ROOT: &str = "experiments/memory-ascent-ii-02a-vector-anatomy-20261204";
const A_RECEIPT: &str = "runs/ii-02a-dev-v03/measured/results/II-02A-NUMERICAL-FIDELITY.json";

pub fn load_large_geometries(
    repo_root: &Path,
) -> Result<Vec<GeometryData>, Box<dyn std::error::Error>> {
    let receipt_path = repo_root.join(A_ROOT).join(A_RECEIPT);
    let receipt: serde_json::Value = serde_json::from_slice(&std::fs::read(&receipt_path)?)?;
    let manifest_path = repo_root.join(A_ROOT).join("II-02A-EVIDENCE-MANIFEST.json");
    if sha256_file(&manifest_path)? != PARENT_A_MANIFEST_SHA256 {
        return Err("II-02A fixture manifest changed after parent verification".into());
    }
    let measured = receipt_path
        .parent()
        .ok_or("II-02A receipt parent missing")?
        .parent()
        .ok_or("II-02A measured directory missing")?;
    let cases = receipt["cases"]
        .as_array()
        .ok_or("II-02A case list missing")?;
    let mut output = Vec::with_capacity(GEOMETRIES.len());
    for geometry in GEOMETRIES {
        let selected: Vec<_> = cases
            .iter()
            .filter(|case| {
                case["rows"].as_u64() == Some(4096)
                    && case["dimension"].as_u64() == Some(DIMENSION as u64)
                    && case["geometry"].as_str() == Some(geometry)
            })
            .collect();
        if selected.len() != 2 {
            return Err(format!("expected two precision artifacts for {geometry}").into());
        }
        let q2_case = selected
            .iter()
            .find(|case| case["bits"].as_u64() == Some(2))
            .ok_or("Q2 source case missing")?;
        let q4_case = selected
            .iter()
            .find(|case| case["bits"].as_u64() == Some(4))
            .ok_or("Q4 source case missing")?;
        let exact_path = measured.join(path_field(q2_case, "source_page_path")?);
        if exact_path != measured.join(path_field(q4_case, "source_page_path")?) {
            return Err(format!("source page differs between widths for {geometry}").into());
        }
        let exact_sha256 = string_field(q2_case, "source_page_sha256")?.to_owned();
        if sha256_file(&exact_path)? != exact_sha256 {
            return Err(format!("source page digest mismatch for {geometry}").into());
        }
        let page = VerifiedEmbeddingPagesV1::open(&exact_path)?;
        let header = *page.header();
        if header.row_count != 4096 || header.dimension as usize != DIMENSION {
            return Err(format!("unexpected geometry in {geometry} source page").into());
        }
        let rows = page.rows()?.to_vec();
        let seed = q2_case["seed"].as_u64().ok_or("II-02A seed missing")?;
        if q4_case["seed"].as_u64() != Some(seed) {
            return Err(format!("seed mismatch between bit widths for {geometry}").into());
        }
        let quantized_paths: [PathBuf; 2] = [
            measured.join(path_field(q2_case, "quantized_path")?),
            measured.join(path_field(q4_case, "quantized_path")?),
        ];
        let quantized_sha256 = [
            string_field(q2_case, "quantized_sha256")?.to_owned(),
            string_field(q4_case, "quantized_sha256")?.to_owned(),
        ];
        for index in 0..2 {
            if sha256_file(&quantized_paths[index])? != quantized_sha256[index] {
                return Err(format!("quantized fixture digest mismatch for {geometry}").into());
            }
        }
        let quantized_bytes = [
            std::fs::metadata(&quantized_paths[0])?.len(),
            std::fs::metadata(&quantized_paths[1])?.len(),
        ];
        let exact_bytes = std::fs::metadata(&exact_path)?.len();
        let vector_bytes = header.vectors_len;
        output.push(GeometryData {
            name: geometry.to_owned(),
            seed,
            exact_path,
            exact_sha256: exact_sha256.clone(),
            exact_payload_sha256: exact_sha256,
            exact_bytes,
            vectors_offset: header.vectors_offset,
            vector_bytes,
            rows,
            quantized_paths,
            quantized_sha256,
            quantized_bytes,
            queries: Vec::new(),
        });
    }
    Ok(output)
}

pub fn make_queries(
    geometry: &str,
    rows: usize,
    dimension: usize,
    seed: u64,
    vectors: &[f32],
) -> Vec<Vec<f32>> {
    let mut rng = Rng(seed);
    let mut queries = Vec::with_capacity(32);
    for index in 0..8 {
        let row_index = (index * rows / 8).min(rows - 1);
        queries.push(row(vectors, dimension, row_index).to_vec());
    }
    for index in 0..8 {
        let row_index = (index * rows / 8 + rows / 3).min(rows - 1);
        let mut values = row(vectors, dimension, row_index).to_vec();
        for value in &mut values {
            *value += rng.normal() * 0.025;
        }
        normalize(&mut values);
        queries.push(values);
    }
    for _ in 0..8 {
        let row_index = rng.index(rows);
        let mut values = row(vectors, dimension, row_index).to_vec();
        let noise = if geometry == "clustered" { 0.06 } else { 0.2 };
        for value in &mut values {
            *value += rng.normal() * noise;
        }
        if geometry == "anisotropic" {
            apply_anisotropy(&mut values);
        }
        normalize(&mut values);
        queries.push(values);
    }
    for _ in 0..7 {
        let left = rng.index(rows);
        let right = if geometry == "clustered" {
            (left + 16).min(rows - 1)
        } else {
            rng.index(rows)
        };
        let mut values: Vec<f32> = row(vectors, dimension, left)
            .iter()
            .zip(row(vectors, dimension, right))
            .map(|(left, right)| (left + right) * 0.5)
            .collect();
        normalize(&mut values);
        queries.push(values);
    }
    if geometry == "near_tied" {
        queries.push(row(vectors, dimension, 0).to_vec());
    } else {
        let left = rng.index(rows);
        let right = (left + 1) % rows;
        let mut values: Vec<f32> = row(vectors, dimension, left)
            .iter()
            .zip(row(vectors, dimension, right))
            .map(|(left, right)| (left + right) * 0.5)
            .collect();
        normalize(&mut values);
        queries.push(values);
    }
    queries
}

fn path_field<'a>(
    case: &'a serde_json::Value,
    field: &str,
) -> Result<&'a str, Box<dyn std::error::Error>> {
    case[field]
        .as_str()
        .ok_or_else(|| format!("II-02A field {field} missing").into())
}

fn string_field<'a>(
    case: &'a serde_json::Value,
    field: &str,
) -> Result<&'a str, Box<dyn std::error::Error>> {
    path_field(case, field)
}

fn row(vectors: &[f32], dimension: usize, index: usize) -> &[f32] {
    &vectors[index * dimension..(index + 1) * dimension]
}

fn normalize(values: &mut [f32]) {
    let norm = values
        .iter()
        .map(|value| f64::from(*value) * f64::from(*value))
        .sum::<f64>()
        .sqrt();
    if norm > 0.0 {
        let inverse = (1.0 / norm) as f32;
        for value in values {
            *value *= inverse;
        }
    }
}

fn apply_anisotropy(values: &mut [f32]) {
    let dimension = values.len();
    for (column, value) in values.iter_mut().enumerate() {
        *value *= 1.0 / (1.0 + 7.0 * column as f32 / dimension as f32);
    }
}

struct Rng(u64);

impl Rng {
    fn next_u64(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut value = self.0;
        value = (value ^ (value >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        value = (value ^ (value >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        value ^ (value >> 31)
    }

    fn unit(&mut self) -> f64 {
        ((self.next_u64() >> 11) as f64 + 0.5) / ((1_u64 << 53) as f64)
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn query_construction_is_deterministic_and_complete() {
        let vectors = vec![0.0_f32; 32 * DIMENSION];
        let first = make_queries("isotropic", 32, DIMENSION, 17, &vectors);
        let second = make_queries("isotropic", 32, DIMENSION, 17, &vectors);
        assert_eq!(first, second);
        assert_eq!(first.len(), 32);
        assert!(first.iter().all(|query| query.len() == DIMENSION));
    }
}
