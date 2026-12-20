//! Per-query golden outputs for historical behaviour preservation.
//!
//! `record` writes digests of every query's scored pool (ids + f64 score bits), menu, packed IDs
//! and delivery accounting for frozen GEN and GEN-ACQ v01 / v01.1 / v02 on NEON S01, GEN-04 Dev
//! V02, GEN-00 G-E v02 and GEN-00 unobservable v02. `verify` recomputes and reports every
//! mismatch. Append-only: `record` refuses to overwrite.

use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::{BufReader, Read};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

use anyhow::{bail, ensure, Result};
use genesis_core::{
    AtlasPacket, CandidatePoolPolicy, CompiledAdmissionLimits, DeliveryBudget, GenEngine,
    GenerationSpec, NativeIndex, PassageRecord, QueryPlan, SemanticFoil, SourceRevisionInput,
    SpanWitness, TelemetryOff,
};
use serde::Deserialize;
use sha2::{Digest, Sha256};

const GOLDEN_REL: &str =
    r"experiments\genesis-gen-04\gen-engine\results\GEN_ACQ_GOLDEN_OUTPUTS_PRE_V3_V01.json";
static COMPILED_SEQUENCE: AtomicU64 = AtomicU64::new(0);
const MAX_COMPILED_ARTIFACT_BYTES: u64 = 256 * 1024 * 1024;

#[derive(Clone, Copy)]
enum CompiledFormat {
    V1,
    V2,
}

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

fn arms() -> [&'static str; 5] {
    [
        "GEN",
        "GEN-ACQ-v01",
        "GEN-ACQ-v01.1",
        "GEN-ACQ-v02",
        "GEN-ACQ-v02+META",
    ]
}

fn configuration_id(arm: &str) -> &'static str {
    match arm {
        "GEN" => "genesis.w1h.idx-p1.gen/v1",
        "GEN-ACQ-v01" => "genesis.w1h.idx-p1.gen-acq-v01/v1",
        "GEN-ACQ-v01.1" => "genesis.w1h.idx-p1.gen-acq-v01-1/v1",
        "GEN-ACQ-v02" => "genesis.w1h.idx-p1.gen-acq-v02/v1",
        "GEN-ACQ-v02+META" => "genesis.w1h.idx-p1.gen-acq-v02-meta/v1",
        _ => unreachable!("registered golden arm"),
    }
}

fn compiled_reopen(
    root: &Path,
    arm_name: &str,
    passages: &[PassageRecord],
    multi: bool,
    retained: bool,
    retained_dir: &Path,
    scratch_dir: &Path,
    compiled_format: CompiledFormat,
) -> Result<NativeIndex> {
    let revisions: Vec<SourceRevisionInput> = passages
        .iter()
        .map(|passage| {
            Ok(SourceRevisionInput {
                namespace: "genesis-refinery-golden".to_owned(),
                resource_id: format!("{}:{}", arm_name, passage.id),
                doc_id: passage.id,
                revision_id: 1,
                title: passage.title.clone(),
                text: passage.text.clone(),
                attachment_bytes: passage.attachment_bytes,
                validity_from_ms: passage.validity_from_ms,
                validity_to_ms: passage.validity_to_ms,
                revision_group: passage.revision_group.clone(),
                is_stale_revision: passage.is_stale_revision,
            })
        })
        .collect::<Result<_>>()?;
    let sequence = COMPILED_SEQUENCE.fetch_add(1, Ordering::Relaxed);
    let spec = GenerationSpec {
        generation_id: format!("rf0102-{}-{}", arm_name, sequence),
        configuration_id: configuration_id(arm_name).to_owned(),
        multi_field: multi,
    };
    // Build through the public native source API so hashes and the query index are always derived
    // from the same exact source bytes. There is intentionally no prebuilt-engine identity bypass.
    let candidate = NativeIndex::build(spec, revisions)?;
    let extension = match compiled_format {
        CompiledFormat::V1 => "gnr",
        CompiledFormat::V2 => "gnr2",
    };
    let filename = if retained {
        format!(
            "{}.{}",
            arm_name.to_ascii_lowercase().replace('+', "-plus-"),
            extension
        )
    } else {
        format!("compiled-{sequence}.{extension}")
    };
    let path = if retained {
        retained_dir.join(filename)
    } else {
        scratch_dir.join(filename)
    };
    let v2_identity = match compiled_format {
        CompiledFormat::V1 => {
            candidate.write_compiled(&path)?;
            None
        }
        CompiledFormat::V2 => Some(candidate.write_compiled_v2(
            &path,
            MAX_COMPILED_ARTIFACT_BYTES,
        )?),
    };
    let identity = candidate.identity().clone();
    let builds_before_open = NativeIndex::source_index_build_count();
    let compiled_bytes = read_bounded_compiled(&path)?;
    let artifact_sha256: [u8; 32] = v2_identity.as_ref().map_or_else(
        || Sha256::digest(&compiled_bytes).into(),
        |value| value.artifact_sha256,
    );
    let reopened = match compiled_format {
        CompiledFormat::V1 => NativeIndex::open_compiled_bytes(
            &compiled_bytes,
            &identity.generation_id,
            &identity.configuration_id,
            identity.generation_sha256,
            artifact_sha256,
            MAX_COMPILED_ARTIFACT_BYTES,
        )?,
        CompiledFormat::V2 => {
            let v2 = v2_identity.as_ref().expect("v2 writer returns identity");
            ensure!(v2.generation_sha256 == identity.generation_sha256,
                "GNRF v2 changed the logical generation identity");
            NativeIndex::open_compiled_v2_bytes(
                &compiled_bytes,
                &identity.generation_id,
                &identity.configuration_id,
                v2.generation_sha256,
                artifact_sha256,
                CompiledAdmissionLimits {
                    max_artifact_bytes: MAX_COMPILED_ARTIFACT_BYTES,
                    max_section_bytes: MAX_COMPILED_ARTIFACT_BYTES,
                    max_decoded_state_bytes: 512 * 1024 * 1024,
                    max_records: 64 * 1024 * 1024,
                    max_string_bytes: 16 * 1024 * 1024,
                },
            )?
        }
    };
    drop(compiled_bytes);
    let builds_after_open = NativeIndex::source_index_build_count();
    ensure!(
        builds_after_open == builds_before_open,
        "compiled open invoked the source-to-index builder"
    );
    if !retained {
        fs::remove_file(&path)?;
    }
    let _ = root; // root is included in the signature to keep fixture provenance explicit.
    Ok(reopened)
}

fn digest(
    engine: &GenEngine,
    plan: QueryPlan<'_>,
    witnesses: &[Vec<SpanWitness>],
    foils: &[SemanticFoil],
    window_docs: Option<usize>,
) -> String {
    let mut ws = if let Some(window_docs) = window_docs {
        #[cfg(feature = "slipstream")]
        {
            engine
                .windowed_workspace(window_docs)
                .expect("validated positive Slipstream window")
        }
        #[cfg(not(feature = "slipstream"))]
        {
            let _ = window_docs;
            panic!("--window-docs requires the slipstream feature")
        }
    } else {
        engine.workspace()
    };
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

fn compute(
    root: &PathBuf,
    retained_dir: &Path,
    window_docs: Option<usize>,
    compiled_format: CompiledFormat,
) -> Result<Golden> {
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
    fs::create_dir_all(retained_dir)?;
    let scratch_dir = retained_dir.join(format!(
        ".scratch-{}-{}",
        std::process::id(),
        SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos()
    ));
    fs::create_dir(&scratch_dir)?;
    for name in arms() {
        let per_arm = out.entry(name.into()).or_default();
        let engine = compiled_reopen(
            root, name, &s01, true, true, retained_dir, &scratch_dir, compiled_format,
        )?;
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
            s.insert(
                q.query_id.clone(),
                digest(engine.gen_engine(), plan, &[], &[], window_docs),
            );
        }
        let packets: Vec<(&str, &AtlasPacket)> = v02
            .worlds
            .iter()
            .map(|w| ("V02", &w.packet))
            .chain([("GE", &ge), ("UNOBS", &un)])
            .collect();
        for (set, p) in packets {
            let engine = compiled_reopen(
                root,
                name,
                &p.passages,
                p.multi_field,
                false,
                retained_dir,
                &scratch_dir,
                compiled_format,
            )?;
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
                let d = digest(
                    engine.gen_engine(),
                    plan,
                    &q.witness_alternatives,
                    &q.semantic_foils,
                    window_docs,
                );
                ensure!(
                    m.insert(q.query_id.clone(), d).is_none(),
                    "duplicate query id {}",
                    q.query_id
                );
            }
        }
    }
    fs::remove_dir(&scratch_dir)?;
    Ok(out)
}

fn main() -> Result<()> {
    let root = repo_root()?;
    let path = root.join(GOLDEN_REL);
    let args: Vec<String> = std::env::args().skip(1).collect();
    let mode = args.first().cloned().unwrap_or_default();
    let mut output_dir = None;
    let mut window_docs = None;
    let mut compiled_format = CompiledFormat::V1;
    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--window-docs" => {
                i += 1;
                let value = args.get(i).ok_or_else(|| anyhow::anyhow!("missing --window-docs value"))?;
                window_docs = Some(value.parse::<usize>()?);
                ensure!(window_docs != Some(0), "--window-docs must be positive");
            }
            "--compiled-format" => {
                i += 1;
                let value = args.get(i).ok_or_else(|| anyhow::anyhow!("missing --compiled-format value"))?;
                compiled_format = match value.as_str() {
                    "v1" => CompiledFormat::V1,
                    "v2" => CompiledFormat::V2,
                    _ => bail!("--compiled-format must be v1 or v2"),
                };
            }
            value if value.starts_with('-') => bail!("unknown option {value}"),
            value => {
                ensure!(output_dir.is_none(), "unexpected extra positional argument");
                output_dir = Some(PathBuf::from(value));
            }
        }
        i += 1;
    }
    let output_dir = output_dir.unwrap_or_else(|| {
        root.join(r"experiments\genesis-refinery-rf0102-v01\artifacts\golden-reopen")
    });
    let now = compute(&root, &output_dir, window_docs, compiled_format)?;
    match mode.as_str() {
        "record" => {
            bail!("Refinery runner is verify-only; it never writes the frozen golden reference")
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
            let window_field = window_docs.map_or_else(|| "null".to_owned(), |value| value.to_string());
            let format_field = match compiled_format { CompiledFormat::V1 => 1, CompiledFormat::V2 => 2 };
            println!("{{\"schema\":\"genesis.refinery.golden-reopen/v1\",\"compiled_format\":{format_field},\"checked\":{checked},\"mismatches\":{},\"window_docs\":{},\"retained_artifact_dir\":{:?},\"examples\":{:?}}}", mismatches.len(), window_field, output_dir, &mismatches[..mismatches.len().min(10)]);
            ensure!(mismatches.is_empty(), "golden mismatch");
        }
        _ => bail!("usage: gen-golden verify [output-dir] [--compiled-format v1|v2] [--window-docs N]"),
    }
    Ok(())
}

fn repo_root() -> Result<PathBuf> {
    for ancestor in PathBuf::from(env!("CARGO_MANIFEST_DIR")).ancestors() {
        if ancestor.join(GOLDEN_REL).is_file() {
            return Ok(ancestor.to_path_buf());
        }
    }
    anyhow::bail!("could not find the frozen GEN-ACQ golden bundle above this crate")
}

fn read_bounded_compiled(path: &Path) -> Result<Vec<u8>> {
    let mut file = File::open(path)?;
    let declared = file.metadata()?.len();
    ensure!(
        declared > 0 && declared <= MAX_COMPILED_ARTIFACT_BYTES,
        "compiled artifact exceeds the golden-runner admission bound"
    );
    let capacity = usize::try_from(declared)?;
    let mut bytes = Vec::new();
    bytes.try_reserve_exact(capacity)?;
    let mut chunk = [0_u8; 64 * 1024];
    loop {
        let count = file.read(&mut chunk)?;
        if count == 0 {
            break;
        }
        ensure!(
            bytes
                .len()
                .checked_add(count)
                .is_some_and(|len| len <= capacity),
            "compiled artifact grew beyond its admitted length"
        );
        bytes.extend_from_slice(&chunk[..count]);
    }
    ensure!(
        bytes.len() == capacity,
        "compiled artifact changed while reading"
    );
    Ok(bytes)
}
