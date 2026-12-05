use std::fs::OpenOptions;
use std::io::{BufWriter, Write};
use std::path::Path;
use std::time::Instant;

use anyhow::{bail, Result};
use serde::Serialize;

use crate::fixtures::Geometry;
use crate::verify::{fixture_input, load_fixture_manifest, FixtureManifest};
use crate::{encode, fingerprint, make_pool, warm_pool, Fingerprint, Treatment};

#[derive(Serialize)]
struct TimingRecord {
    schema: &'static str,
    fixture_geometry: &'static str,
    fixture_rows: usize,
    dimension: usize,
    bits: u8,
    seed: u64,
    input_blake3_le_f32: String,
    workers: usize,
    treatment: &'static str,
    repetition: usize,
    elapsed_ns: u128,
    output: Fingerprint,
}

pub fn run_timing(manifest_path: &Path, output: &Path, include_extended: bool) -> Result<usize> {
    let manifest = load_fixture_manifest(manifest_path)?;
    validate_manifest_coverage(&manifest, include_extended)?;
    if let Some(parent) = output.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(output)?;
    let mut writer = BufWriter::new(file);
    let mut records = 0usize;
    let mut cases = Vec::new();
    for rows in [256, 4_096, 16_384] {
        for geometry in Geometry::ALL {
            cases.push((geometry, rows, 7usize));
        }
    }
    if include_extended {
        cases.push((Geometry::Isotropic, 65_536, 3usize));
    }

    for (geometry, rows, repetitions) in cases {
        let vectors = fixture_input(&manifest, geometry, rows)?;
        let input_hash = crate::fixtures::hash_vectors(&vectors);
        for bits in [2, 4] {
            for workers in if rows == 65_536 { vec![8] } else { vec![1, 8] } {
                let pool = make_pool(workers)?;
                warm_pool(&pool);
                let mut warm_fingerprint: Option<String> = None;
                for treatment in Treatment::ALL {
                    let encoded = pool.install(|| encode(treatment, &vectors, rows, 768, bits))?;
                    let current = fingerprint(treatment, &encoded);
                    if let Some(expected) = &warm_fingerprint {
                        if current.state_blake3.as_str() != expected.as_str() {
                            bail!(
                                "warmup mismatch in {} rows={rows} bits={bits}",
                                geometry.id()
                            );
                        }
                    } else {
                        warm_fingerprint = Some(current.state_blake3.clone());
                    }
                    drop(encoded);
                }

                for repetition in 0..repetitions {
                    let order = if repetition % 2 == 0 {
                        Treatment::ALL
                    } else {
                        [Treatment::Direct, Treatment::Baseline]
                    };
                    let mut pair_hash: Option<String> = None;
                    for treatment in order {
                        let (encoded, elapsed) = pool.install(|| {
                            let start = Instant::now();
                            let value = encode(treatment, &vectors, rows, 768, bits);
                            (value, start.elapsed())
                        });
                        let encoded = encoded?;
                        let output_fingerprint = fingerprint(treatment, &encoded);
                        if let Some(expected) = &pair_hash {
                            if output_fingerprint.state_blake3.as_str() != expected.as_str() {
                                bail!("measured byte mismatch in {} rows={rows} bits={bits} workers={workers} rep={repetition}", geometry.id());
                            }
                        } else {
                            pair_hash = Some(output_fingerprint.state_blake3.clone());
                        }
                        std::hint::black_box(&encoded);
                        let record = TimingRecord {
                            schema: "tq-eq1-clean-timing/v1",
                            fixture_geometry: geometry.id(),
                            fixture_rows: rows,
                            dimension: 768,
                            bits,
                            seed: geometry.seed(rows),
                            input_blake3_le_f32: input_hash.clone(),
                            workers,
                            treatment: treatment.id(),
                            repetition,
                            elapsed_ns: elapsed.as_nanos(),
                            output: output_fingerprint,
                        };
                        serde_json::to_writer(&mut writer, &record)?;
                        writer.write_all(b"\n")?;
                        writer.flush()?;
                        records += 1;
                        drop(encoded);
                    }
                }
                eprintln!(
                    "timing complete: {} rows={rows} bits={bits} workers={workers}",
                    geometry.id()
                );
            }
        }
    }
    writer.flush()?;
    Ok(records)
}

pub fn validate_manifest_coverage(
    manifest: &FixtureManifest,
    include_extended: bool,
) -> Result<()> {
    for rows in [256, 4_096, 16_384] {
        for geometry in Geometry::ALL {
            if !manifest
                .cases
                .iter()
                .any(|case| case.geometry == geometry.id() && case.rows == rows)
            {
                bail!("fixture manifest missing {} rows={rows}", geometry.id());
            }
        }
    }
    if include_extended
        && !manifest
            .cases
            .iter()
            .any(|case| case.geometry == "isotropic" && case.rows == 65_536)
    {
        bail!("fixture manifest missing 65,536-row extension");
    }
    Ok(())
}
