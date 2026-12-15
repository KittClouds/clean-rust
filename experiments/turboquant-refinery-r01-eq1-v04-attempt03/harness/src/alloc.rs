use std::fs::OpenOptions;
use std::io::{BufWriter, Write};
use std::path::Path;

use anyhow::Result;
use serde::Serialize;

use crate::verify::{fixture_input, load_fixture_manifest};
use crate::{alloc_census, encode, fingerprint, make_pool, warm_pool, Fingerprint, Treatment};

#[derive(Serialize)]
struct AllocationRecord {
    schema: &'static str,
    fixture_geometry: &'static str,
    rows: usize,
    dimension: usize,
    bits: u8,
    workers: usize,
    treatment: &'static str,
    repetition: usize,
    fixture_blake3: String,
    allocation: alloc_census::AllocationSample,
    output: Fingerprint,
}

pub fn run_allocation_census(manifest_path: &Path, output: &Path, include_extended: bool) -> Result<usize> {
    let manifest = load_fixture_manifest(manifest_path)?;
    if let Some(parent) = output.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let file = OpenOptions::new().write(true).create_new(true).open(output)?;
    let mut writer = BufWriter::new(file);
    let mut records = 0usize;
    let mut populations = vec![256, 4_096, 16_384];
    if include_extended {
        populations.push(65_536);
    }
    for rows in populations {
        let geometry = crate::fixtures::Geometry::Isotropic;
        let vectors = fixture_input(&manifest, geometry, rows)?;
        let fixture_hash = crate::fixtures::hash_vectors(&vectors);
        for bits in [2, 4] {
            for workers in if rows == 65_536 { vec![8] } else { vec![1, 8] } {
                let pool = make_pool(workers)?;
                warm_pool(&pool);
                for treatment in Treatment::ALL {
                    let warm = pool.install(|| encode(treatment, &vectors, rows, 768, bits))?;
                    let expected = fingerprint(treatment, &warm).state_blake3;
                    drop(warm);
                    for repetition in 0..3 {
                        let live_at_entry = alloc_census::begin();
                        let encoded = pool.install(|| encode(treatment, &vectors, rows, 768, bits));
                        let allocation = alloc_census::end(live_at_entry);
                        let encoded = encoded?;
                        let output_fingerprint = fingerprint(treatment, &encoded);
                        if output_fingerprint.state_blake3 != expected {
                            anyhow::bail!("allocation-run output mismatch: {} rows={rows} bits={bits} workers={workers}", treatment.id());
                        }
                        let record = AllocationRecord {
                            schema: "tq-eq1-allocation-census/v1",
                            fixture_geometry: geometry.id(),
                            rows,
                            dimension: 768,
                            bits,
                            workers,
                            treatment: treatment.id(),
                            repetition,
                            fixture_blake3: fixture_hash.clone(),
                            allocation,
                            output: output_fingerprint,
                        };
                        serde_json::to_writer(&mut writer, &record)?;
                        writer.write_all(b"\n")?;
                        writer.flush()?;
                        records += 1;
                        drop(encoded);
                    }
                }
                eprintln!("allocation complete: rows={rows} bits={bits} workers={workers}");
            }
        }
    }
    writer.flush()?;
    Ok(records)
}
