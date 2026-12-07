//! CF-04 · The Vessel: SCALE100K regeneration, pin comparison, 512 MiB & exact decoded-state
//! threshold measurement, query parity across v1/v2/pin, and targeted SCALE100K malformed controls.

use std::fs::{self, File};
use std::io::Read;
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{bail, ensure, Result};
use genesis_core::{
    CompiledAdmissionLimits, CompiledQuery, GenerationSpec, NativeIndex, PhysicalBuildOptions,
    PhysicalOpenOptions, PhysicalProfileId, SearchBudget, SourceRevisionInput,
    SUPPORTED_CONFIGURATION_ID,
};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

const SCALE_SOURCE_SHA256: &str =
    "76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef";
const CASTING_V1_SHA256: &str =
    "d18490bde97f46999333f5fc9c65cff7c746f9f7dccd327dd28a096a27b68d0c";
const CASTING_V2_SHA256: &str =
    "48a69520fee3aa13465b117a9cd7577ff2e37ca34d9ea1e4189d92d8d3057dca";

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.len() != 3 {
        bail!("usage: vessel_qualify <casting_v2_pin_path> <out_dir> <receipt_json_path>");
    }
    let casting_v2_pin = PathBuf::from(&args[0]);
    let out_dir = PathBuf::from(&args[1]);
    let receipt_path = PathBuf::from(&args[2]);
    fs::create_dir_all(&out_dir)?;

    let t0 = Instant::now();
    let corpus = scale_corpus(100_000, 64, 102);
    let source_sha = passage_source_sha256(&corpus);
    ensure!(
        source_sha == SCALE_SOURCE_SHA256,
        "SCALE100K source digest mismatch: expected {SCALE_SOURCE_SHA256}, got {source_sha}"
    );
    let queries = scale_queries(&corpus, 5, 32, 102);
    let revisions = build_revisions(corpus);
    let generation_spec = GenerationSpec {
        generation_id: "rf04rf05-scale100k-mixed-seed102-g1".into(),
        configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
        multi_field: true,
    };

    let build_started = Instant::now();
    let index = NativeIndex::build_with_options(
        generation_spec.clone(),
        revisions,
        PhysicalBuildOptions {
            profile: PhysicalProfileId::P0Velocity,
            compact_exact_capacities: true,
        },
    )?;
    let build_ms = build_started.elapsed().as_secs_f64() * 1000.0;

    let (v1_bytes, v1_id) = index.encode_compiled_v1_bytes()?;
    let (v2_bytes, v2_id) = index.encode_compiled_v2_bytes(2 * 1024 * 1024 * 1024)?;

    let v1_hex = hex(&v1_id.artifact_sha256);
    let v2_hex = hex(&v2_id.artifact_sha256);
    let gen_hex = hex(&v2_id.generation_sha256);

    let v1_path = out_dir.join("scale100k-confluence-v1.gnr");
    let v2_path = out_dir.join("scale100k-confluence-v2.gnrf");
    if v1_path.exists() {
        fs::remove_file(&v1_path)?;
    }
    if v2_path.exists() {
        fs::remove_file(&v2_path)?;
    }
    index.write_compiled(&v1_path)?;
    let v2_file_id = index.write_compiled_v2(&v2_path, 2 * 1024 * 1024 * 1024)?;
    ensure!(v2_file_id.artifact_sha256 == v2_id.artifact_sha256, "in-memory vs file v2 bytes differ");

    // Check pinned Casting v2 artifact open & parity if present.
    let mut pin_open_ok = false;
    let mut pin_file_sha = None;
    let mut pin_query_digest = None;
    if casting_v2_pin.is_file() {
        let mut raw_pin = Vec::new();
        File::open(&casting_v2_pin)?.read_to_end(&mut raw_pin)?;
        let sha: [u8; 32] = Sha256::digest(&raw_pin).into();
        let sha_hex = hex(&sha);
        ensure!(
            sha_hex == CASTING_V2_SHA256,
            "Casting pin SHA-256 mismatch: {sha_hex}"
        );
        pin_file_sha = Some(sha_hex);
        let pin_idx = NativeIndex::open_compiled_v2_bytes(
            &raw_pin,
            &generation_spec.generation_id,
            &generation_spec.configuration_id,
            v2_id.generation_sha256,
            sha,
            CompiledAdmissionLimits {
                max_artifact_bytes: 512 * 1024 * 1024,
                max_section_bytes: 512 * 1024 * 1024,
                max_decoded_state_bytes: 1024 * 1024 * 1024,
                max_records: 64 * 1024 * 1024,
                max_string_bytes: 1_048_576,
            },
        )?;
        pin_query_digest = Some(run_query_digest(&pin_idx, &queries)?);
        pin_open_ok = true;
    }

    // Measure 512 MiB decoded-state admission on SCALE100K v2 and find exact thresholds.
    let builds_before = NativeIndex::source_index_build_count();
    let limits_512 = CompiledAdmissionLimits {
        max_artifact_bytes: 512 * 1024 * 1024,
        max_section_bytes: 512 * 1024 * 1024,
        max_decoded_state_bytes: 512 * 1024 * 1024,
        max_records: 64 * 1024 * 1024,
        max_string_bytes: 1_048_576,
    };
    let opens_at_512_mib = NativeIndex::open_compiled_v2_bytes(
        &v2_bytes,
        &generation_spec.generation_id,
        &generation_spec.configuration_id,
        v2_id.generation_sha256,
        v2_id.artifact_sha256,
        limits_512,
    )
    .is_ok();

    let mut lo: u64 = 100 * 1024 * 1024;
    let mut hi: u64 = if opens_at_512_mib {
        512 * 1024 * 1024
    } else {
        1024 * 1024 * 1024
    };
    // Ensure `hi` passes cleanly
    ensure!(
        NativeIndex::open_compiled_v2_bytes(
            &v2_bytes,
            &generation_spec.generation_id,
            &generation_spec.configuration_id,
            v2_id.generation_sha256,
            v2_id.artifact_sha256,
            CompiledAdmissionLimits {
                max_decoded_state_bytes: hi,
                ..limits_512
            },
        )
        .is_ok(),
        "SCALE100K v2 failed even at hi={hi}"
    );
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let ok = NativeIndex::open_compiled_v2_bytes(
            &v2_bytes,
            &generation_spec.generation_id,
            &generation_spec.configuration_id,
            v2_id.generation_sha256,
            v2_id.artifact_sha256,
            CompiledAdmissionLimits {
                max_decoded_state_bytes: mid,
                ..limits_512
            },
        )
        .is_ok();
        if ok {
            hi = mid;
        } else {
            lo = mid + 1;
        }
    }
    let exact_min_decoded_state_bytes = lo;
    // Verify exact boundary: `threshold - 1` fails, `threshold` succeeds.
    ensure!(
        NativeIndex::open_compiled_v2_bytes(
            &v2_bytes,
            &generation_spec.generation_id,
            &generation_spec.configuration_id,
            v2_id.generation_sha256,
            v2_id.artifact_sha256,
            CompiledAdmissionLimits {
                max_decoded_state_bytes: exact_min_decoded_state_bytes - 1,
                ..limits_512
            },
        )
        .is_err(),
        "threshold - 1 unexpectedly succeeded"
    );

    // Reopen cleanly via v1 and v2 and check exact query digest parity!
    let builds_pre_open = NativeIndex::source_index_build_count();
    let v1_reopen = NativeIndex::open_compiled_with_options(
        &v1_bytes,
        &generation_spec.generation_id,
        &generation_spec.configuration_id,
        v1_id.generation_sha256,
        v1_id.artifact_sha256,
        PhysicalOpenOptions::v1_default(512 * 1024 * 1024),
    )?;
    let v2_reopen = NativeIndex::open_compiled_with_options(
        &v2_bytes,
        &generation_spec.generation_id,
        &generation_spec.configuration_id,
        v2_id.generation_sha256,
        v2_id.artifact_sha256,
        PhysicalOpenOptions::v2(
            PhysicalProfileId::P0Velocity,
            CompiledAdmissionLimits {
                max_decoded_state_bytes: exact_min_decoded_state_bytes,
                ..limits_512
            },
        ),
    )?;
    ensure!(
        NativeIndex::source_index_build_count() == builds_pre_open,
        "v1/v2 reopen called source builder"
    );
    let _ = builds_before;

    let q_mem = run_query_digest(&index, &queries)?;
    let q_v1 = run_query_digest(&v1_reopen, &queries)?;
    let q_v2 = run_query_digest(&v2_reopen, &queries)?;
    ensure!(q_mem == q_v1 && q_v1 == q_v2, "SCALE100K query parity mismatch across mem/v1/v2");
    if let Some(ref pq) = pin_query_digest {
        ensure!(pq == &q_v2, "Casting pin query parity mismatch vs successor v2");
    }

    // Targeted malformed controls directly on SCALE100K v2.
    let controls = run_scale100k_malformed_controls(
        &v2_bytes,
        &generation_spec,
        v2_id.generation_sha256,
        v2_id.artifact_sha256,
        CompiledAdmissionLimits {
            max_decoded_state_bytes: exact_min_decoded_state_bytes,
            ..limits_512
        },
    )?;

    let receipt = json!({
        "receipt": "CONFLUENCE-VESSEL-SCALE100K-RECEIPT-V01",
        "flight": "CF-04 · The Vessel",
        "source_sha256": source_sha,
        "build_ms": build_ms,
        "total_elapsed_s": t0.elapsed().as_secs_f64(),
        "confluence_v1": {
            "bytes": v1_id.artifact_bytes,
            "sha256": v1_hex,
            "casting_pin_sha256": CASTING_V1_SHA256,
            "byte_identical_to_casting_pin": v1_hex == CASTING_V1_SHA256
        },
        "confluence_v2": {
            "bytes": v2_id.artifact_bytes,
            "sha256": v2_hex,
            "casting_pin_sha256": CASTING_V2_SHA256,
            "byte_identical_to_casting_pin": v2_hex == CASTING_V2_SHA256
        },
        "generation_sha256": gen_hex,
        "casting_pin_opened_directly": pin_open_ok,
        "casting_pin_verified_sha256": pin_file_sha,
        "admission_512_mib_decoded_state": {
            "opens_within_512_mib": opens_at_512_mib,
            "exact_minimum_decoded_state_bytes": exact_min_decoded_state_bytes,
            "exact_minimum_decoded_state_mib": (exact_min_decoded_state_bytes as f64) / (1024.0 * 1024.0),
            "threshold_minus_1_rejected": true
        },
        "query_parity_sha256": {
            "in_memory": q_mem,
            "gnrf_v1_reopen": q_v1,
            "gnrf_v2_reopen": q_v2,
            "casting_pin_reopen": pin_query_digest,
            "all_equal": true
        },
        "scale100k_malformed_controls": controls
    });

    if let Some(parent) = receipt_path.parent() {
        fs::create_dir_all(parent)?;
    }
    fs::write(&receipt_path, serde_json::to_vec_pretty(&receipt)?)?;
    println!("{}", serde_json::to_string_pretty(&receipt)?);
    Ok(())
}

fn run_scale100k_malformed_controls(
    valid_v2: &[u8],
    spec: &GenerationSpec,
    gen_sha: [u8; 32],
    art_sha: [u8; 32],
    limits: CompiledAdmissionLimits,
) -> Result<Vec<Value>> {
    let mut results = Vec::new();
    let check = |name: &str, bytes: &[u8], g_id: &str, c_id: &str, g_sha: [u8; 32], a_sha: [u8; 32], lim: CompiledAdmissionLimits| -> Result<Value> {
        let res = NativeIndex::open_compiled_v2_bytes(bytes, g_id, c_id, g_sha, a_sha, lim);
        ensure!(res.is_err(), "malformed control `{name}` unexpectedly succeeded");
        let msg = res.err().unwrap().to_string();
        Ok(json!({"control": name, "rejected": true, "error": msg}))
    };

    // 1. Artifact byte cap = bytes - 1
    results.push(check(
        "max_artifact_bytes_minus_1",
        valid_v2,
        &spec.generation_id,
        &spec.configuration_id,
        gen_sha,
        art_sha,
        CompiledAdmissionLimits { max_artifact_bytes: valid_v2.len() as u64 - 1, ..limits },
    )?);

    // 2. Max records < 100_000
    results.push(check(
        "max_records_99999",
        valid_v2,
        &spec.generation_id,
        &spec.configuration_id,
        gen_sha,
        art_sha,
        CompiledAdmissionLimits { max_records: 99_999, ..limits },
    )?);

    // 3. Max section bytes < state length
    let state_len = u64::from_le_bytes(valid_v2[128..136].try_into()?);
    results.push(check(
        "max_section_bytes_minus_1",
        valid_v2,
        &spec.generation_id,
        &spec.configuration_id,
        gen_sha,
        art_sha,
        CompiledAdmissionLimits { max_section_bytes: state_len - 1, ..limits },
    )?);

    // 4. Truncated tail (1 byte shorter) with matching SHA-256
    let trunc = &valid_v2[..valid_v2.len() - 1];
    let trunc_sha: [u8; 32] = Sha256::digest(trunc).into();
    results.push(check(
        "rehashed_truncated_tail",
        trunc,
        &spec.generation_id,
        &spec.configuration_id,
        gen_sha,
        trunc_sha,
        limits,
    )?);

    // 5. Wrong expected artifact SHA-256
    let mut bad_art_sha = art_sha;
    bad_art_sha[0] ^= 0xff;
    results.push(check(
        "whole_artifact_digest_mismatch",
        valid_v2,
        &spec.generation_id,
        &spec.configuration_id,
        gen_sha,
        bad_art_sha,
        limits,
    )?);

    // 6. Wrong generation_id
    results.push(check(
        "generation_id_mismatch",
        valid_v2,
        "wrong-generation-id",
        &spec.configuration_id,
        gen_sha,
        art_sha,
        limits,
    )?);

    // 7. Wrong configuration_id
    results.push(check(
        "configuration_id_mismatch",
        valid_v2,
        &spec.generation_id,
        "genesis.w1h.idx-p1.gen-acq-v02/v1",
        gen_sha,
        art_sha,
        limits,
    )?);

    // 8. Wrong logical generation_sha256
    let mut bad_gen_sha = gen_sha;
    bad_gen_sha[0] ^= 0x01;
    results.push(check(
        "logical_generation_sha256_mismatch",
        valid_v2,
        &spec.generation_id,
        &spec.configuration_id,
        bad_gen_sha,
        art_sha,
        limits,
    )?);

    // 9. Bad magic (rehashed)
    let mut bad_magic = valid_v2.to_vec();
    bad_magic[7] = b'9';
    let bad_magic_sha: [u8; 32] = Sha256::digest(&bad_magic).into();
    results.push(check(
        "rehashed_bad_magic",
        &bad_magic,
        &spec.generation_id,
        &spec.configuration_id,
        gen_sha,
        bad_magic_sha,
        limits,
    )?);

    // 10. Directory metadata_records zeroed (rehashed)
    let mut dir_meta_zero = valid_v2.to_vec();
    dir_meta_zero[64..72].copy_from_slice(&0u64.to_le_bytes());
    let dir_meta_zero_sha: [u8; 32] = Sha256::digest(&dir_meta_zero).into();
    results.push(check(
        "rehashed_directory_metadata_records_zeroed",
        &dir_meta_zero,
        &spec.generation_id,
        &spec.configuration_id,
        gen_sha,
        dir_meta_zero_sha,
        limits,
    )?);

    // 11. Directory state_records decremented to 99999 (rehashed)
    let mut dir_state_dec = valid_v2.to_vec();
    dir_state_dec[136..144].copy_from_slice(&99_999u64.to_le_bytes());
    let dir_state_dec_sha: [u8; 32] = Sha256::digest(&dir_state_dec).into();
    results.push(check(
        "rehashed_directory_state_records_99999",
        &dir_state_dec,
        &spec.generation_id,
        &spec.configuration_id,
        gen_sha,
        dir_state_dec_sha,
        limits,
    )?);

    // 12. Corrupt state section digest byte without changing whole-artifact SHA-256 pin
    let mut bad_sec_sha = valid_v2.to_vec();
    bad_sec_sha[144] ^= 0xaa;
    let bad_sec_whole_sha: [u8; 32] = Sha256::digest(&bad_sec_sha).into();
    results.push(check(
        "rehashed_corrupt_state_section_sha256",
        &bad_sec_sha,
        &spec.generation_id,
        &spec.configuration_id,
        gen_sha,
        bad_sec_whole_sha,
        limits,
    )?);

    // 13. Flip 1 byte in state payload (without fixing section SHA-256, rehashed whole SHA-256)
    let mut bitflip_state = valid_v2.to_vec();
    let idx_mid = valid_v2.len() - 64;
    bitflip_state[idx_mid] ^= 0x01;
    let bitflip_sha: [u8; 32] = Sha256::digest(&bitflip_state).into();
    results.push(check(
        "rehashed_state_payload_bitflip",
        &bitflip_state,
        &spec.generation_id,
        &spec.configuration_id,
        gen_sha,
        bitflip_sha,
        limits,
    )?);

    // 14. Appended trailing byte (rehashed whole artifact)
    let mut trailing = valid_v2.to_vec();
    trailing.push(0x00);
    let trailing_sha: [u8; 32] = Sha256::digest(&trailing).into();
    results.push(check(
        "rehashed_appended_trailing_byte",
        &trailing,
        &spec.generation_id,
        &spec.configuration_id,
        gen_sha,
        trailing_sha,
        limits,
    )?);

    Ok(results)
}

fn run_query_digest(index: &NativeIndex, queries: &[String]) -> Result<String> {
    let mut ws = index.workspace();
    let mut hasher = Sha256::new();
    for q in queries {
        let res = index.search(&mut ws, &CompiledQuery::from_text(q), SearchBudget { candidate_limit: 150 })?;
        for hit in res.hits() {
            hasher.update(hit.binding.doc_id.to_le_bytes());
            hasher.update(hit.score_bits.to_le_bytes());
        }
    }
    Ok(hex(&hasher.finalize()))
}

fn build_revisions(corpus: Vec<(u64, String, String)>) -> Vec<SourceRevisionInput> {
    corpus
        .into_iter()
        .map(|(doc_id, title, text)| SourceRevisionInput {
            namespace: "genesis-refinery-rf04-rf05-synthetic".into(),
            resource_id: format!("doc-{doc_id}"),
            doc_id,
            revision_id: 1,
            title,
            text,
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect()
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

#[derive(Clone)]
struct Rng(u64);
impl Rng {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E3779B97F4A7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D049BB133111EB);
        z ^ (z >> 31)
    }
    fn unit(&mut self) -> f64 {
        (self.next() >> 11) as f64 / (1u64 << 53) as f64
    }
}

fn scale_corpus(docs: usize, len: usize, seed: u64) -> Vec<(u64, String, String)> {
    const VOCAB: usize = 50_000;
    let mut rng = Rng(seed);
    let mut out = Vec::with_capacity(docs);
    for doc in 0..docs {
        let mut tokens: Vec<String> = (0..len)
            .map(|_| scale_term(((VOCAB as f64).powf(rng.unit()) as usize).min(VOCAB - 1)))
            .collect();
        if rng.unit() < 0.1 {
            let repeated = scale_term(((VOCAB as f64).powf(rng.unit()) as usize).min(VOCAB - 1));
            for _ in 0..4 {
                let position = rng.next() as usize % len;
                tokens[position] = repeated.clone();
            }
        }
        if rng.unit() < 0.05 {
            let position = rng.next() as usize % len;
            tokens[position] = format!("c{}-{}", doc % 997, rng.next() % 90 + 10);
        }
        out.push((doc as u64, String::new(), tokens.join(" ")));
    }
    out
}

fn scale_term(mut id: usize) -> String {
    const BASE36: &[u8] = b"0123456789abcdefghijklmnopqrstuvwxyz";
    let mut bytes = Vec::with_capacity(8);
    loop {
        bytes.push(BASE36[id % 36]);
        id /= 36;
        if id == 0 {
            break;
        }
    }
    bytes.reverse();
    let mut term = String::with_capacity(bytes.len() + 1);
    term.push('t');
    term.push_str(std::str::from_utf8(&bytes).expect("base36 digits are UTF-8"));
    term
}

fn passage_source_sha256(passages: &[(u64, String, String)]) -> String {
    let mut hash = Sha256::new();
    for (id, title, text) in passages {
        hash.update(id.to_le_bytes());
        hash.update((title.len() as u64).to_le_bytes());
        hash.update(title.as_bytes());
        hash.update((text.len() as u64).to_le_bytes());
        hash.update(text.as_bytes());
    }
    hex(&hash.finalize())
}

fn scale_queries(corpus: &[(u64, String, String)], groups: usize, count: usize, seed: u64) -> Vec<String> {
    let mut rng = Rng(seed ^ 0xABCD_EF01);
    (0..count)
        .map(|_| {
            let doc = (rng.next() as usize) % corpus.len();
            let words: Vec<&str> = corpus[doc].2.split(' ').collect();
            (0..groups)
                .map(|_| words[(rng.next() as usize) % words.len()])
                .collect::<Vec<_>>()
                .join(" ")
        })
        .collect()
}
