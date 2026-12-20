//! Per-query golden outputs for historical behaviour preservation.
//!
//! `record` writes digests of every query's scored pool (ids + f64 score bits), menu, packed IDs
//! and delivery accounting for frozen GEN and GEN-ACQ v01 / v01.1 / v02 on NEON S01, GEN-04 Dev
//! V02, GEN-00 G-E v02 and GEN-00 unobservable v02. `verify` recomputes and reports every
//! mismatch. Append-only: `record` refuses to overwrite.

use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::BufReader;
use std::path::PathBuf;

use anyhow::{bail, ensure, Context, Result};
use gen_engine::{
    AcqV01Config, AtlasPacket, CandidatePoolPolicy, DeliveryBudget, FrozenProfile, GenEngine,
    PassageRecord, QueryPlan, SemanticFoil, SpanWitness, TelemetryOff,
};
use serde::Deserialize;
use sha2::{Digest, Sha256};

const GOLDEN_REL: &str =
    r"experiments\genesis-gen-04\gen-engine\results\GEN_ACQ_GOLDEN_OUTPUTS_PRE_V3_V01.json";

#[derive(Deserialize)]
struct Bundle {
    worlds: Vec<World>,
}
#[derive(Deserialize)]
struct World {
    packet: AtlasPacket,
}
#[derive(Deserialize)]
struct CorpusFile {
    docs: Vec<CorpusDoc>,
}
#[derive(Deserialize)]
struct CorpusDoc {
    title: String,
    text: String,
}
#[derive(Deserialize)]
struct QueryFile {
    queries: Vec<QueryRow>,
}
#[derive(Deserialize)]
struct QueryRow {
    query_id: String,
    query_text: String,
}

fn arms() -> Vec<(&'static str, Option<AcqV01Config>)> {
    vec![
        ("GEN", None),
        ("GEN-ACQ-v01", Some(AcqV01Config::gen_acq_v01())),
        ("GEN-ACQ-v01.1", Some(AcqV01Config::gen_acq_v01_1_posthoc())),
        ("GEN-ACQ-v02", Some(AcqV01Config::gen_acq_v02())),
        ("GEN-ACQ-v02+META", Some(AcqV01Config::gen_acq_v02_meta())),
    ]
}

fn build(arm: &Option<AcqV01Config>, passages: &[PassageRecord], multi: bool) -> GenEngine {
    match arm {
        None => GenEngine::build(passages, multi, FrozenProfile::Gen),
        Some(c) => GenEngine::build_acq(passages, multi, *c).expect("valid arm"),
    }
}

fn digest(
    engine: &GenEngine,
    plan: QueryPlan<'_>,
    witnesses: &[Vec<SpanWitness>],
    foils: &[SemanticFoil],
) -> String {
    let mut ws = engine.workspace();
    let mut off = TelemetryOff;
    let mut h = Sha256::new();
    match engine.acquire_score(plan, &mut ws, &mut off) {
        Err(e) => h.update(format!("ERR:{e}").as_bytes()),
        Ok(scored) => {
            let mut pool = Vec::new();
            scored.candidate_snapshot_into(&mut pool);
            for (id, s) in &pool {
                h.update(id.to_le_bytes());
                h.update(s.to_bits().to_le_bytes());
            }
            h.update(b"|menu|");
            let selected = scored.select_menu(&mut off);
            for id in selected.ids() {
                h.update(id.to_le_bytes());
            }
            h.update(b"|pack|");
            let out = selected.pack(witnesses, foils, &mut off);
            for id in out.packed_ids() {
                h.update(id.to_le_bytes());
            }
            let s = out.summary;
            h.update(
                format!(
                    "|{}|{}|{}|{}|{}|{}",
                    s.complete,
                    s.used_bytes,
                    s.used_tokens,
                    s.n_foils_packed,
                    s.n_stale_packed,
                    s.stale_evidence_excluded
                )
                .as_bytes(),
            );
        }
    }
    format!("{:x}", h.finalize())
}

type Golden = BTreeMap<String, BTreeMap<String, BTreeMap<String, String>>>;

fn compute(root: &PathBuf) -> Result<Golden> {
    let corpus: CorpusFile = serde_json::from_reader(BufReader::new(File::open(
        root.join(r"experiments\neon-standalone\instrument\s01_exhaustive_corpus.json"),
    )?))?;
    let queries: QueryFile = serde_json::from_reader(BufReader::new(File::open(
        root.join(r"experiments\neon-standalone\instrument\s01_exhaustive_queries.json"),
    )?))?;
    let s01: Vec<PassageRecord> = corpus
        .docs
        .iter()
        .enumerate()
        .map(|(i, d)| PassageRecord {
            id: i as u64,
            title: d.title.clone(),
            text: d.text.clone(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect();
    let v02: Bundle = serde_json::from_reader(BufReader::new(File::open(root.join(
        r"experiments\genesis-gen-04\developmental-inputs\gen04-dev-v02-mechanism-discrimination-20261129\track1_bundle.json",
    ))?))?;
    let ge: AtlasPacket = serde_json::from_reader(BufReader::new(File::open(
        root.join(r"experiments\genesis-gen-00\data\gen00-t1-diagnostic-ge-v02.json"),
    )?))?;
    let un: AtlasPacket = serde_json::from_reader(BufReader::new(File::open(
        root.join(r"experiments\genesis-gen-00\data\gen00-t1-diag-unobservable-v02.json"),
    )?))?;
    let mut out: Golden = BTreeMap::new();
    for (name, arm) in arms() {
        let per_arm = out.entry(name.into()).or_default();
        let engine = build(&arm, &s01, true);
        let s = per_arm.entry("S01".into()).or_default();
        for q in &queries.queries {
            let plan = QueryPlan {
                query: &q.query_text,
                pool: CandidatePoolPolicy::ExactLimit(150),
                menu_depth: 24,
                budget: DeliveryBudget {
                    items: 24,
                    bytes: 32_768,
                    tokens: None,
                },
            };
            s.insert(q.query_id.clone(), digest(&engine, plan, &[], &[]));
        }
        let packets: Vec<(&str, &AtlasPacket)> = v02
            .worlds
            .iter()
            .map(|w| ("V02", &w.packet))
            .chain([("GE", &ge), ("UNOBS", &un)])
            .collect();
        for (set, p) in packets {
            let engine = build(&arm, &p.passages, p.multi_field);
            let m = per_arm.entry(set.into()).or_default();
            for q in &p.queries {
                let plan = QueryPlan {
                    query: &q.text,
                    pool: CandidatePoolPolicy::LegacyForMenuDepth(p.primary_depth),
                    menu_depth: p.primary_depth,
                    budget: DeliveryBudget {
                        items: p.item_budget,
                        bytes: p.byte_budget,
                        tokens: p.token_budget,
                    },
                };
                let d = digest(&engine, plan, &q.witness_alternatives, &q.semantic_foils);
                ensure!(
                    m.insert(q.query_id.clone(), d).is_none(),
                    "duplicate query id {}",
                    q.query_id
                );
            }
        }
    }
    Ok(out)
}

fn main() -> Result<()> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .ancestors()
        .find(|candidate| {
            candidate
                .join(r"experiments\neon-standalone\instrument\s01_exhaustive_corpus.json")
                .is_file()
        })
        .context("repository root containing the frozen golden inputs")?
        .to_path_buf();
    let path = root.join(GOLDEN_REL);
    let mode = std::env::args().nth(1).unwrap_or_default();
    let now = compute(&root)?;
    match mode.as_str() {
        "record" => {
            ensure!(!path.exists(), "append-only: golden file exists");
            fs::write(&path, serde_json::to_vec_pretty(&now)?)?;
            for (a, sets) in &now {
                let n: usize = sets.values().map(|m| m.len()).sum();
                println!("{a}: {n} query digests");
            }
        }
        "verify" => {
            let golden: Golden = serde_json::from_slice(&fs::read(&path)?)?;
            let mut checked = 0;
            let mut mismatches = Vec::new();
            for (a, sets) in &golden {
                for (set, qs) in sets {
                    for (q, d) in qs {
                        checked += 1;
                        if now.get(a).and_then(|s| s.get(set)).and_then(|m| m.get(q)) != Some(d) {
                            mismatches.push(format!("{a}/{set}/{q}"));
                        }
                    }
                }
            }
            println!(
                "{{\"checked\":{checked},\"mismatches\":{},\"examples\":{:?}}}",
                mismatches.len(),
                &mismatches[..mismatches.len().min(10)]
            );
            ensure!(mismatches.is_empty(), "golden mismatch");
        }
        _ => bail!("usage: gen-golden record|verify"),
    }
    Ok(())
}
