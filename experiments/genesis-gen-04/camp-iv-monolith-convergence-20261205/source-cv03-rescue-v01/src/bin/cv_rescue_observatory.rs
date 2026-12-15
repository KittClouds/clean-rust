use std::fs;
use std::path::PathBuf;
use std::time::{Instant, SystemTime, UNIX_EPOCH};

use anyhow::{bail, ensure, Context, Result};
use gen_engine::{GenEngine, PassageRecord, V3Config};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

const VOCAB: usize = 50_000;
const SCALE_SOURCE_SHA256: &str = "76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef";
const LP_SECTIONS_SHA256: &str = "4532a494f87fef21a7825fae0bd2ee3534796f3d798325ff350d7dde0c8356cb";

struct Rng(u64);

impl Rng {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut value = self.0;
        value = (value ^ (value >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        value = (value ^ (value >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        value ^ (value >> 31)
    }

    fn unit(&mut self) -> f64 {
        (self.next() >> 11) as f64 / (1u64 << 53) as f64
    }
}

fn term(id: usize) -> String {
    let mut value = id;
    let mut result = String::from("t");
    let digits = b"0123456789abcdefghijklmnopqrstuvwxyz";
    let mut encoded = Vec::with_capacity(4);
    loop {
        encoded.push(digits[value % 36]);
        value /= 36;
        if value == 0 {
            break;
        }
    }
    encoded.reverse();
    result.push_str(std::str::from_utf8(&encoded).expect("base36 is UTF-8"));
    result
}

fn sample_id(regime: &str, rng: &mut Rng) -> usize {
    let unit = rng.unit();
    let vocabulary = VOCAB as f64;
    match regime {
        "ubiquitous" => (100f64.powf(unit)) as usize,
        "moderate" => (100.0 * 50f64.powf(unit)) as usize,
        "rare" => 5_000 + (unit * (vocabulary - 5_000.0)) as usize,
        _ => (vocabulary.powf(unit)) as usize,
    }
    .min(VOCAB - 1)
}

fn corpus(docs: usize, len: usize, regime: &str, seed: u64) -> Vec<String> {
    let mut rng = Rng(seed);
    let mut output = Vec::with_capacity(docs);
    for document in 0..docs {
        let mut tokens: Vec<String> = (0..len)
            .map(|_| term(sample_id(regime, &mut rng)))
            .collect();
        if rng.unit() < 0.1 {
            let repeated = term(sample_id(regime, &mut rng));
            for _ in 0..4 {
                let position = (rng.next() as usize) % len;
                tokens[position] = repeated.clone();
            }
        }
        if rng.unit() < 0.05 {
            let position = (rng.next() as usize) % len;
            tokens[position] = format!("c{}-{}", document % 997, (rng.next() % 90) + 10);
        }
        output.push(tokens.join(" "));
    }
    output
}

fn passage(id: u64, text: String) -> PassageRecord {
    PassageRecord {
        id,
        title: String::new(),
        text,
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }
}

fn passage_source_sha256(passages: &[PassageRecord]) -> String {
    let mut hash = Sha256::new();
    for row in passages {
        hash.update(row.id.to_le_bytes());
        hash.update((row.title.len() as u64).to_le_bytes());
        hash.update(row.title.as_bytes());
        hash.update((row.text.len() as u64).to_le_bytes());
        hash.update(row.text.as_bytes());
    }
    format!("{:x}", hash.finalize())
}

fn longprose_inputs() -> Result<(Vec<PassageRecord>, String)> {
    let root = PathBuf::from("experiments/genesis-gen-04/gen-engine/fob-v4/bench-dev");
    let sections_path = root.join("LONGPROSE_DEV_V01_SECTIONS.json");
    let sections_bytes = fs::read(&sections_path)
        .with_context(|| format!("read {}", sections_path.display()))?;
    let sections_sha256 = format!("{:x}", Sha256::digest(&sections_bytes));
    ensure!(sections_sha256 == LP_SECTIONS_SHA256, "LONGPROSE section identity mismatch");
    let sections: Value = serde_json::from_slice(&sections_bytes)?;
    let section_rows = sections["sections"].as_array().context("sections array")?;
    ensure!(section_rows.len() == 101, "LONGPROSE section count mismatch");
    let passages = section_rows
        .iter()
        .enumerate()
        .map(|(index, row)| {
            Ok(passage(
                index as u64,
                row["text"].as_str().context("section text")?.to_owned(),
            ))
        })
        .collect::<Result<Vec<_>>>()?;
    Ok((passages, sections_sha256))
}

fn arm_name() -> &'static str {
    match (
        cfg!(feature = "ct1_ef"),
        cfg!(feature = "idx_p2_alchemist"),
    ) {
        (false, false) => "CV0",
        (false, true) => "CV1",
        (true, false) => "CV2",
        (true, true) => "CV3",
    }
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    ensure!(args.len() == 3, "usage: cv-cost-observatory <scale|longprose> <arm> <output.json>");
    let workload = args[0].as_str();
    ensure!(args[1] == arm_name(), "requested arm does not match compiled profile");
    let output_path = PathBuf::from(&args[2]);
    let started_utc_ms = SystemTime::now().duration_since(UNIX_EPOCH)?.as_millis();
    let setup_started = Instant::now();
    let (passages, population) = match workload {
        "scale" => {
            let texts = corpus(100_000, 64, "mixed", 102);
            let passages: Vec<_> = texts
                .into_iter()
                .enumerate()
                .map(|(id, text)| passage(id as u64, text))
                .collect();
            let digest = passage_source_sha256(&passages);
            ensure!(digest == SCALE_SOURCE_SHA256, "SCALE100K source identity mismatch: {digest}");
            (passages, json!({
                "name": "SCALE100K-MIXED-SEED-102",
                "source_sha256": digest,
                "documents": 100_000,
                "tokens_per_document": 64
            }))
        }
        "longprose" => {
            let (passages, digest) = longprose_inputs()?;
            (passages, json!({
                "name": "LONGPROSE-DEV-V01",
                "sections_sha256": digest,
                "documents": 101
            }))
        }
        _ => bail!("workload must be scale or longprose"),
    };
    let input_preparation_ns = setup_started.elapsed().as_nanos().min(u64::MAX as u128) as u64;

    let build_started = Instant::now();
    let mut engine = GenEngine::build_v3(&passages, true, V3Config::v3_ab())
        .map_err(anyhow::Error::msg)?;
    engine.compact_exact_capacities();
    let build_and_compact_ns = build_started.elapsed().as_nanos().min(u64::MAX as u128) as u64;
    let rescue = engine.cv_execution_rescue(6).map_err(anyhow::Error::msg)?;
    let layout = if arm_name() == "CV0" {
        Some(engine.cv_raw_split_layout(6).map_err(anyhow::Error::msg)?)
    } else {
        None
    };
    let output = json!({
        "schema": "genesis.convergence.cv03-rescue-run/v1",
        "arm": arm_name(),
        "workload": population,
        "build_identity": {
            "source_tree_sha256": env!("PHOENIX_BUILD_SOURCE_TREE_SHA256"),
            "manifest_sha256": env!("PHOENIX_BUILD_MANIFEST_SHA256"),
            "lock_sha256": env!("PHOENIX_BUILD_LOCKFILE_SHA256"),
            "source_file_count": env!("PHOENIX_BUILD_SOURCE_FILE_COUNT")
        },
        "features": {
            "ct1_ef": cfg!(feature = "ct1_ef"),
            "idx_p2_alchemist": cfg!(feature = "idx_p2_alchemist"),
            "idx_p2_quicksilver": cfg!(feature = "idx_p2_quicksilver"),
            "cv_cost_observatory": cfg!(feature = "cv_cost_observatory")
        },
        "execution": {
            "started_utc_ms": started_utc_ms.to_string(),
            "input_preparation_ns": input_preparation_ns.to_string(),
            "build_and_compact_ns": build_and_compact_ns.to_string(),
            "rescue_repetitions": 6,
            "documents": passages.len(),
            "postings": rescue["posting_count"],
            "diagnostic_only": true
        },
        "bounded_pair_reconstruction": rescue,
        "raw_split_layout_control": layout
    });
    fs::write(&output_path, serde_json::to_vec_pretty(&output)?)
        .with_context(|| format!("write {}", output_path.display()))?;
    println!("wrote {}", output_path.display());
    Ok(())
}
