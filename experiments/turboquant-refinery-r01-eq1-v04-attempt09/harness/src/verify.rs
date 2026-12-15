use std::collections::BTreeSet;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::Path;

use anyhow::{bail, Result};
use serde::{Deserialize, Serialize};

use crate::{assert_equivalent, encode, fingerprint, fixtures, make_pool, warm_pool, Treatment};

const DIMS: [usize; 3] = [8, 256, 768];
const ROWS: [usize; 7] = [1, 7, 8, 9, 15, 16, 17];

#[derive(Serialize)]
struct VerificationReceipt {
    schema: &'static str,
    status: &'static str,
    fixture_comparisons: usize,
    boundary_checks: Vec<BoundaryCheck>,
    worker_policies: [usize; 2],
    invalid_cases: Vec<InvalidCase>,
    fingerprints: Vec<crate::Fingerprint>,
    failures: Vec<String>,
}

#[derive(Serialize)]
struct InvalidCase {
    name: &'static str,
    baseline_error: String,
    direct_error: String,
    matched: bool,
}

#[derive(Serialize)]
struct BoundaryCheck {
    case: &'static str,
    dimension: usize,
    bits: u8,
    workers: usize,
    baseline_state_blake3: String,
    direct_state_blake3: String,
    matched: bool,
}

pub fn run_verification(output: &Path) -> Result<()> {
    let mut fingerprints = Vec::new();
    let mut failures = Vec::new();
    let mut fixture_comparisons = 0usize;
    for geometry in fixtures::Geometry::ALL {
        for dimension in DIMS {
            for rows in ROWS {
                let vectors = fixtures::make_vectors(geometry, rows, dimension);
                for bits in [2, 4] {
                    for workers in [1, 8] {
                        let pool = make_pool(workers)?;
                        warm_pool(&pool);
                        let baseline = pool.install(|| {
                            encode(Treatment::Baseline, &vectors, rows, dimension, bits)
                        })?;
                        let direct = pool.install(|| {
                            encode(Treatment::Direct, &vectors, rows, dimension, bits)
                        })?;
                        if let Err(error) = assert_equivalent(&baseline, &direct) {
                            failures.push(format!(
                                "{} rows={rows} dim={dimension} bits={bits} workers={workers}: {error}",
                                geometry.id()
                            ));
                        }
                        let base_fp = fingerprint(Treatment::Baseline, &baseline);
                        let direct_fp = fingerprint(Treatment::Direct, &direct);
                        if base_fp.state_blake3 != direct_fp.state_blake3 {
                            failures.push(format!(
                                "fingerprint mismatch: {} rows={rows} dim={dimension} bits={bits} workers={workers}",
                                geometry.id()
                            ));
                        }
                        fingerprints.push(base_fp);
                        fingerprints.push(direct_fp);
                        fixture_comparisons += 1;
                    }
                }
            }
        }
    }

    let boundary_checks = verify_numeric_boundaries(&mut fingerprints, &mut failures)?;
    let invalid_cases = verify_invalid_inputs()?;
    if invalid_cases.iter().any(|case| !case.matched) {
        failures.push("invalid-input error behavior differs".into());
    }
    let receipt = VerificationReceipt {
        schema: "tq-eq1-equivalence-receipt/v1",
        status: if failures.is_empty() { "PASS" } else { "FAIL" },
        fixture_comparisons,
        boundary_checks,
        worker_policies: [1, 8],
        invalid_cases,
        fingerprints,
        failures,
    };
    write_new_json(output, &receipt)?;
    if receipt_status(output)? != "PASS" {
        bail!(
            "equivalence verification failed; receipt preserved at {}",
            output.display()
        );
    }
    Ok(())
}

fn verify_numeric_boundaries(
    fingerprints: &mut Vec<crate::Fingerprint>,
    failures: &mut Vec<String>,
) -> Result<Vec<BoundaryCheck>> {
    let cases = [
        ("all_positive_zero", boundary_values(9, 768, 0.0)),
        ("signed_zero", signed_zero_values(9, 768)),
        (
            "minimum_subnormal",
            single_coordinate(9, 768, f32::from_bits(1)),
        ),
        ("norm_threshold_f32", single_coordinate(9, 768, 1.0e-12f32)),
        (
            "norm_threshold_next_f32",
            single_coordinate(9, 768, f32::from_bits(1.0e-12f32.to_bits() + 1)),
        ),
        ("maximum_finite", max_finite_values(9, 768)),
    ];
    let mut checks = Vec::with_capacity(cases.len() * 2 * 2 * 2);
    for (name, values) in cases {
        for dimension in [8, 768] {
            let input = if dimension == 768 {
                values.clone()
            } else if name == "all_positive_zero" {
                boundary_values(9, dimension, 0.0)
            } else if name == "signed_zero" {
                signed_zero_values(9, dimension)
            } else if name == "minimum_subnormal" {
                single_coordinate(9, dimension, f32::from_bits(1))
            } else if name == "norm_threshold_f32" {
                single_coordinate(9, dimension, 1.0e-12f32)
            } else if name == "norm_threshold_next_f32" {
                single_coordinate(9, dimension, f32::from_bits(1.0e-12f32.to_bits() + 1))
            } else {
                max_finite_values(9, dimension)
            };
            for bits in [2, 4] {
                for workers in [1, 8] {
                    let pool = make_pool(workers)?;
                    warm_pool(&pool);
                    let baseline =
                        pool.install(|| encode(Treatment::Baseline, &input, 9, dimension, bits))?;
                    let direct =
                        pool.install(|| encode(Treatment::Direct, &input, 9, dimension, bits))?;
                    if let Err(error) = assert_equivalent(&baseline, &direct) {
                        failures.push(format!(
                            "numeric boundary {name} dim={dimension} bits={bits} workers={workers}: {error}"
                        ));
                    }
                    let baseline_fp = fingerprint(Treatment::Baseline, &baseline);
                    let direct_fp = fingerprint(Treatment::Direct, &direct);
                    let matched = baseline_fp.state_blake3 == direct_fp.state_blake3;
                    if !matched {
                        failures.push(format!(
                            "numeric boundary state hash differs: {name} dim={dimension} bits={bits} workers={workers}"
                        ));
                    }
                    checks.push(BoundaryCheck {
                        case: name,
                        dimension,
                        bits,
                        workers,
                        baseline_state_blake3: baseline_fp.state_blake3.clone(),
                        direct_state_blake3: direct_fp.state_blake3.clone(),
                        matched,
                    });
                    fingerprints.push(baseline_fp);
                    fingerprints.push(direct_fp);
                }
            }
        }
    }
    Ok(checks)
}

fn boundary_values(rows: usize, dimension: usize, value: f32) -> Vec<f32> {
    vec![value; rows * dimension]
}

fn signed_zero_values(rows: usize, dimension: usize) -> Vec<f32> {
    (0..rows * dimension)
        .map(|index| {
            if index.is_multiple_of(2) {
                0.0
            } else {
                f32::from_bits(0x8000_0000)
            }
        })
        .collect()
}

fn single_coordinate(rows: usize, dimension: usize, value: f32) -> Vec<f32> {
    let mut values = vec![0.0; rows * dimension];
    values[0] = value;
    values
}

fn max_finite_values(rows: usize, dimension: usize) -> Vec<f32> {
    let mut values = vec![0.0; rows * dimension];
    for (index, value) in values[..dimension].iter_mut().enumerate() {
        *value = if index.is_multiple_of(2) {
            f32::MAX
        } else {
            -f32::MAX
        };
    }
    values
}

fn verify_invalid_inputs() -> Result<Vec<InvalidCase>> {
    let cases: [(&str, &[f32], usize, usize, u8); 5] = [
        ("unsupported_bits", &[], 0, 8, 3),
        ("zero_dimension", &[], 0, 0, 2),
        ("invalid_dimension", &[], 0, 10, 2),
        ("wrong_length", &[0.0; 7], 1, 8, 2),
        ("non_finite", &[f32::NAN; 8], 1, 8, 2),
    ];
    let mut out = Vec::with_capacity(cases.len() + 1);
    for (name, vectors, rows, dimension, bits) in cases {
        let baseline = phoenix_turboquant::encode_vectors(vectors, rows, dimension, bits)
            .err()
            .map(|error| format!("{error:?}"))
            .unwrap_or_else(|| "OK".into());
        let direct =
            phoenix_turboquant_candidate::encode_vectors_direct(vectors, rows, dimension, bits)
                .err()
                .map(|error| format!("{error:?}"))
                .unwrap_or_else(|| "OK".into());
        out.push(InvalidCase {
            name,
            matched: baseline == direct,
            baseline_error: baseline,
            direct_error: direct,
        });
    }

    let baseline = phoenix_turboquant::encode_vectors(&[], usize::MAX, 8, 2)
        .err()
        .map(|error| format!("{error:?}"))
        .unwrap_or_else(|| "OK".into());
    let direct = phoenix_turboquant_candidate::encode_vectors_direct(&[], usize::MAX, 8, 2)
        .err()
        .map(|error| format!("{error:?}"))
        .unwrap_or_else(|| "OK".into());
    out.push(InvalidCase {
        name: "row_dimension_overflow",
        matched: baseline == direct,
        baseline_error: baseline,
        direct_error: direct,
    });
    Ok(out)
}

#[derive(Serialize, Deserialize)]
pub struct FixtureCase {
    pub geometry: String,
    pub rows: usize,
    pub dimension: usize,
    pub seed: u64,
    pub bytes: usize,
    pub input_blake3_le_f32: String,
    pub lineage: String,
}

#[derive(Serialize, Deserialize)]
pub struct FixtureManifest {
    pub schema: String,
    pub identity: String,
    pub generator_source_sha256: String,
    pub cases: Vec<FixtureCase>,
}

pub fn freeze_fixture_manifest(output: &Path) -> Result<()> {
    let mut cases = Vec::new();
    for rows in [256, 4_096, 16_384] {
        for geometry in fixtures::Geometry::ALL {
            let vectors = fixtures::make_vectors(geometry, rows, 768);
            cases.push(FixtureCase {
                geometry: geometry.id().into(),
                rows,
                dimension: 768,
                seed: geometry.seed(rows),
                bytes: vectors.len() * std::mem::size_of::<f32>(),
                input_blake3_le_f32: fixtures::hash_vectors(&vectors),
                lineage: if rows <= 4_096 {
                    "reproduces-ii-02a-v03-fixture-recipe".into()
                } else {
                    "new-population-same-ii-02a-v03-generator".into()
                },
            });
        }
    }
    let rows = 65_536;
    let geometry = fixtures::Geometry::Isotropic;
    let vectors = fixtures::make_vectors(geometry, rows, 768);
    cases.push(FixtureCase {
        geometry: geometry.id().into(),
        rows,
        dimension: 768,
        seed: geometry.seed(rows),
        bytes: vectors.len() * std::mem::size_of::<f32>(),
        input_blake3_le_f32: fixtures::hash_vectors(&vectors),
        lineage: "new-large-population-same-ii-02a-v03-generator".into(),
    });
    let receipt = FixtureManifest {
        schema: "tq-eq1-fixture-manifest/v1".into(),
        identity: "r01-eq1-fixtures-20261204-v01".into(),
        generator_source_sha256: "08e79e2e3f14102c2ddb1c4dc7f256cd0380be5014df806beb77ef48e8af95a2"
            .into(),
        cases,
    };
    write_new_json(output, &receipt)
}

pub fn load_fixture_manifest(path: &Path) -> Result<FixtureManifest> {
    let manifest: FixtureManifest = serde_json::from_slice(&fs::read(path)?)?;
    validate_frozen_manifest(&manifest)?;
    Ok(manifest)
}

fn validate_frozen_manifest(manifest: &FixtureManifest) -> Result<()> {
    if manifest.schema != "tq-eq1-fixture-manifest/v1"
        || manifest.identity != "r01-eq1-fixtures-20261204-v01"
        || manifest.generator_source_sha256
            != "08e79e2e3f14102c2ddb1c4dc7f256cd0380be5014df806beb77ef48e8af95a2"
    {
        bail!("fixture manifest identity or generator binding differs");
    }
    if manifest.cases.len() != 13 {
        bail!("fixture manifest must contain exactly 13 frozen populations");
    }
    let mut identities = BTreeSet::new();
    for case in &manifest.cases {
        if !identities.insert((case.geometry.as_str(), case.rows, case.dimension)) {
            bail!(
                "duplicate fixture identity: {} rows={}",
                case.geometry,
                case.rows
            );
        }
        let geometry = fixtures::Geometry::ALL
            .into_iter()
            .find(|geometry| geometry.id() == case.geometry)
            .ok_or_else(|| anyhow::anyhow!("unknown fixture geometry: {}", case.geometry))?;
        let supported = match case.rows {
            256 | 4_096 | 16_384 => true,
            65_536 => geometry.id() == "isotropic",
            _ => false,
        };
        if !supported || case.dimension != 768 {
            bail!(
                "fixture is outside the frozen domain: {} rows={}",
                case.geometry,
                case.rows
            );
        }
        let expected_bytes = case
            .rows
            .checked_mul(case.dimension)
            .and_then(|count| count.checked_mul(std::mem::size_of::<f32>()))
            .ok_or_else(|| anyhow::anyhow!("fixture byte count overflow"))?;
        let expected_lineage = if case.rows <= 4_096 {
            "reproduces-ii-02a-v03-fixture-recipe"
        } else if case.rows == 65_536 {
            "new-large-population-same-ii-02a-v03-generator"
        } else {
            "new-population-same-ii-02a-v03-generator"
        };
        if case.seed != geometry.seed(case.rows)
            || case.bytes != expected_bytes
            || case.lineage != expected_lineage
            || case.input_blake3_le_f32.len() != 64
            || !case
                .input_blake3_le_f32
                .bytes()
                .all(|byte| byte.is_ascii_hexdigit())
        {
            bail!(
                "fixture metadata differs from frozen recipe: {} rows={}",
                case.geometry,
                case.rows
            );
        }
    }
    Ok(())
}

pub fn fixture_input(
    manifest: &FixtureManifest,
    geometry: fixtures::Geometry,
    rows: usize,
) -> Result<Vec<f32>> {
    let expected = manifest
        .cases
        .iter()
        .find(|case| case.geometry == geometry.id() && case.rows == rows && case.dimension == 768)
        .ok_or_else(|| anyhow::anyhow!("fixture not frozen: {} rows={rows}", geometry.id()))?;
    let values = fixtures::make_vectors(geometry, rows, 768);
    let actual_hash = fixtures::hash_vectors(&values);
    if actual_hash != expected.input_blake3_le_f32 {
        bail!("fixture hash changed: {} rows={rows}", geometry.id());
    }
    Ok(values)
}

pub fn write_new_json(path: &Path, value: &impl Serialize) -> Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    let file = OpenOptions::new().write(true).create_new(true).open(path)?;
    let mut writer = std::io::BufWriter::new(file);
    serde_json::to_writer_pretty(&mut writer, value)?;
    writer.write_all(b"\n")?;
    writer.flush()?;
    Ok(())
}

fn receipt_status(path: &Path) -> Result<String> {
    let value: serde_json::Value = serde_json::from_slice(&fs::read(path)?)?;
    Ok(value["status"].as_str().unwrap_or("MISSING").to_owned())
}
