use std::fs::OpenOptions;
use std::io::{BufWriter, Write};
use std::path::Path;

use anyhow::{bail, Result};
use serde::Serialize;

use crate::verify::{fixture_input, load_fixture_manifest};
use crate::{assert_equivalent, encode, fixtures, make_pool, warm_pool, Encoded, Treatment};

#[derive(Serialize)]
struct PhaseRecord {
    schema: &'static str,
    geometry: &'static str,
    rows: usize,
    dimension: usize,
    bits: u8,
    workers: usize,
    repetition: usize,
    fixture_blake3: String,
    phase_times: PhaseTimeRecord,
    output_state_blake3: String,
}

#[derive(Serialize)]
struct PhaseTimeRecord {
    validation_ns: u128,
    rotation_codebook_ns: u128,
    row_encode_and_row_major_pack_ns: u128,
    final_allocation_and_serial_transpose_ns: u128,
    total_ns: u128,
}

pub fn run_phase_profile(manifest_path: &Path, output: &Path) -> Result<usize> {
    let manifest = load_fixture_manifest(manifest_path)?;
    if let Some(parent) = output.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let file = OpenOptions::new().write(true).create_new(true).open(output)?;
    let mut writer = BufWriter::new(file);
    let mut count = 0usize;
    let geometry = fixtures::Geometry::Isotropic;
    for rows in [4_096, 16_384] {
        let vectors = fixture_input(&manifest, geometry, rows)?;
        let fixture_hash = fixtures::hash_vectors(&vectors);
        for bits in [2, 4] {
            let pool = make_pool(8)?;
            warm_pool(&pool);
            let baseline = pool.install(|| {
                encode(Treatment::Baseline, &vectors, rows, 768, bits)
            })?;
            let (profiled, _) = pool.install(|| {
                phoenix_turboquant::eq1_profile::encode_vectors_profiled(
                    &vectors, rows, 768, bits,
                )
            })?;
            let profiled = Encoded::Baseline(profiled);
            if let Err(error) = assert_equivalent(&baseline, &profiled) {
                bail!("phase twin differs from frozen encoder for rows={rows} bits={bits}: {error}");
            }
            drop(profiled);
            drop(baseline);

            for repetition in 0..5 {
                let (encoded, times) = pool.install(|| {
                    phoenix_turboquant::eq1_profile::encode_vectors_profiled(
                        &vectors, rows, 768, bits,
                    )
                })?;
                let wrapped = Encoded::Baseline(encoded);
                let fp = crate::fingerprint(Treatment::Baseline, &wrapped);
                let record = PhaseRecord {
                    schema: "tq-eq1-phase-profile/v1",
                    geometry: geometry.id(),
                    rows,
                    dimension: 768,
                    bits,
                    workers: 8,
                    repetition,
                    fixture_blake3: fixture_hash.clone(),
                    phase_times: PhaseTimeRecord {
                        validation_ns: times.validation_ns,
                        rotation_codebook_ns: times.rotation_codebook_ns,
                        row_encode_and_row_major_pack_ns: times.row_encode_and_row_major_pack_ns,
                        final_allocation_and_serial_transpose_ns: times.final_allocation_and_serial_transpose_ns,
                        total_ns: times.total_ns,
                    },
                    output_state_blake3: fp.state_blake3,
                };
                serde_json::to_writer(&mut writer, &record)?;
                writer.write_all(b"\n")?;
                writer.flush()?;
                count += 1;
                drop(wrapped);
            }
            eprintln!("phase profile complete: rows={rows} bits={bits}");
        }
    }
    writer.flush()?;
    Ok(count)
}
