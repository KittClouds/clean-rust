use std::fs::{self, OpenOptions};
use std::io::{BufWriter, Write};
use std::path::Path;
use std::time::Instant;

use anyhow::{bail, Result};
use serde::Serialize;

use crate::verify::{fixture_input, load_fixture_manifest};
use crate::{make_pool, warm_pool, Treatment};

#[derive(Serialize)]
struct LifecycleRecord {
    schema: &'static str,
    treatment: &'static str,
    geometry: &'static str,
    rows: usize,
    dimension: usize,
    bits: u8,
    workers: usize,
    repetition: usize,
    fixture_blake3: String,
    artifact_blake3: String,
    artifact_bytes: u64,
    artifact_header_hash: String,
    cross_open: bool,
    encode_serialize_reopen_ns: u128,
    file_hash_and_cross_open_ns: u128,
    end_to_end_verified_lifecycle_ns: u128,
    preserved_path: Option<String>,
}

struct Written {
    elapsed_ns: u128,
    header_hash: [u8; 32],
}

pub fn run_lifecycle(manifest_path: &Path, output: &Path, artifact_dir: &Path) -> Result<usize> {
    let manifest = load_fixture_manifest(manifest_path)?;
    fs::create_dir_all(artifact_dir)?;
    if let Some(parent) = output.parent() {
        fs::create_dir_all(parent)?;
    }
    let file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(output)?;
    let mut writer = BufWriter::new(file);
    let mut records = 0usize;

    for rows in [4_096, 16_384] {
        let geometry = crate::fixtures::Geometry::Isotropic;
        let vectors = fixture_input(&manifest, geometry, rows)?;
        let fixture_hash = crate::fixtures::hash_vectors(&vectors);
        let ids = (1..=rows as u64).collect::<Vec<_>>();
        let ref_authority =
            phoenix_turboquant::ArtifactAuthority::synthetic(b"tq-r01-eq1-lifecycle-v01");
        let candidate_authority =
            phoenix_turboquant_candidate::ArtifactAuthority::synthetic(b"tq-r01-eq1-lifecycle-v01");
        for bits in [2, 4] {
            let pool = make_pool(8)?;
            warm_pool(&pool);
            let mut expected_artifact_bytes: Option<Vec<u8>> = None;
            for repetition in 0..3 {
                let order = if repetition % 2 == 0 {
                    Treatment::ALL
                } else {
                    [Treatment::Direct, Treatment::Baseline]
                };
                for treatment in order {
                    let preserve = rows == 4_096 && repetition == 0;
                    let (tempdir, path, preserved_path) = if preserve {
                        let path = artifact_dir.join(format!(
                            "{rows}-isotropic-d768-{bits}bit-{}.phxq1",
                            treatment.id().to_ascii_lowercase()
                        ));
                        (None, path.clone(), Some(path))
                    } else {
                        let temp = tempfile::tempdir()?;
                        let path = temp.path().join("candidate.phxq1");
                        (Some(temp), path, None)
                    };
                    let lifecycle_started = Instant::now();
                    let written = pool.install(|| {
                        write_one(
                            treatment,
                            &path,
                            &vectors,
                            &ids,
                            bits,
                            ref_authority,
                            candidate_authority,
                        )
                    })?;
                    let verification_started = Instant::now();
                    let bytes = fs::read(&path)?;
                    let artifact_hash = blake3::hash(&bytes).to_hex().to_string();
                    let artifact_bytes = bytes.len() as u64;
                    let cross_open = cross_open(treatment, &path)?;
                    if !cross_open {
                        bail!(
                            "cross-reader failed for {} rows={rows} bits={bits}",
                            treatment.id()
                        );
                    }

                    if let Some(expected) = expected_artifact_bytes.as_ref() {
                        if &bytes != expected {
                            bail!("serialized bytes differ for {} rows={rows} bits={bits} rep={repetition}", treatment.id());
                        }
                    } else if treatment == Treatment::Baseline {
                        expected_artifact_bytes = Some(bytes.clone());
                    } else {
                        bail!("baseline artifact must establish byte reference before direct comparison");
                    }
                    let file_hash_and_cross_open_ns = verification_started.elapsed().as_nanos();
                    let end_to_end_verified_lifecycle_ns = lifecycle_started.elapsed().as_nanos();

                    let record = LifecycleRecord {
                        schema: "tq-eq1-lifecycle/v1",
                        treatment: treatment.id(),
                        geometry: geometry.id(),
                        rows,
                        dimension: 768,
                        bits,
                        workers: 8,
                        repetition,
                        fixture_blake3: fixture_hash.clone(),
                        artifact_blake3: artifact_hash,
                        artifact_bytes,
                        artifact_header_hash: encode_hex(&written.header_hash),
                        cross_open,
                        encode_serialize_reopen_ns: written.elapsed_ns,
                        file_hash_and_cross_open_ns,
                        end_to_end_verified_lifecycle_ns,
                        preserved_path: preserved_path.as_ref().map(|p| p.display().to_string()),
                    };
                    serde_json::to_writer(&mut writer, &record)?;
                    writer.write_all(b"\n")?;
                    writer.flush()?;
                    records += 1;
                    drop(bytes);
                    drop(tempdir);
                }
            }
        }
        eprintln!("lifecycle complete: rows={rows}");
    }
    writer.flush()?;
    Ok(records)
}

fn write_one(
    treatment: Treatment,
    path: &Path,
    vectors: &[f32],
    ids: &[u64],
    bits: u8,
    ref_authority: phoenix_turboquant::ArtifactAuthority,
    candidate_authority: phoenix_turboquant_candidate::ArtifactAuthority,
) -> Result<Written> {
    let start = Instant::now();
    let header_hash = match treatment {
        Treatment::Baseline => {
            let index = phoenix_turboquant::write_quantized_artifact_new(
                path,
                ref_authority,
                &ids,
                vectors,
                768,
                bits,
            )?;
            index.header().artifact_hash
        }
        Treatment::Direct => {
            let index = phoenix_turboquant_candidate::write_quantized_artifact_direct_new(
                path,
                candidate_authority,
                &ids,
                vectors,
                768,
                bits,
            )?;
            index.header().artifact_hash
        }
    };
    Ok(Written {
        elapsed_ns: start.elapsed().as_nanos(),
        header_hash,
    })
}

fn cross_open(treatment: Treatment, path: &Path) -> Result<bool> {
    let ref_authority =
        phoenix_turboquant::ArtifactAuthority::synthetic(b"tq-r01-eq1-lifecycle-v01");
    let candidate_authority =
        phoenix_turboquant_candidate::ArtifactAuthority::synthetic(b"tq-r01-eq1-lifecycle-v01");
    match treatment {
        Treatment::Baseline => {
            let index = phoenix_turboquant_candidate::VerifiedQuantizedIndex::open_expected(
                path,
                Some(candidate_authority),
            )?;
            let header = phoenix_turboquant::VerifiedQuantizedIndex::open_expected(
                path,
                Some(ref_authority),
            )?;
            Ok(index.header().artifact_hash == header.header().artifact_hash)
        }
        Treatment::Direct => {
            let index = phoenix_turboquant::VerifiedQuantizedIndex::open_expected(
                path,
                Some(ref_authority),
            )?;
            let header = phoenix_turboquant_candidate::VerifiedQuantizedIndex::open_expected(
                path,
                Some(candidate_authority),
            )?;
            Ok(index.header().artifact_hash == header.header().artifact_hash)
        }
    }
}

fn encode_hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        output.push(HEX[(byte >> 4) as usize] as char);
        output.push(HEX[(byte & 0x0f) as usize] as char);
    }
    output
}
