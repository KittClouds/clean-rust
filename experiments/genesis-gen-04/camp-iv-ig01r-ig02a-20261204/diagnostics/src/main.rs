use std::{
    env, fs,
    io::Read,
    path::{Path, PathBuf},
    time::Instant,
};

use anyhow::{bail, Context, Result};
use gen_engine::{
    CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, TelemetryOff,
    V3Config,
};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

mod observation;
use observation::ObservationSink;
#[cfg(test)]
mod source_controls;

const CANDIDATE_LIMIT: usize = 150;
const SCALE_DOCS: usize = 100_000;
const SCALE_SEED: u64 = 102;
const SCALE_LEN: usize = 64;
const SCALE_VOCAB: usize = 50_000;
const ROOT: &str = r"C:\code land\clean-rust";
const LP_SECTIONS: &str =
    r"experiments\genesis-gen-04\gen-engine\fob-v4\bench-dev\LONGPROSE_DEV_V01_SECTIONS.json";
const LP_QUERIES: &str =
    r"experiments\genesis-gen-04\gen-engine\fob-v4\bench-dev\LONGPROSE_DEV_V01_SMOKE_QUERIES.json";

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

fn term(id: usize) -> String {
    let mut n = id;
    let mut s = String::from("t");
    let digits = b"0123456789abcdefghijklmnopqrstuvwxyz";
    let mut buf = Vec::new();
    loop {
        buf.push(digits[n % 36]);
        n /= 36;
        if n == 0 {
            break;
        }
    }
    buf.reverse();
    s.push_str(std::str::from_utf8(&buf).expect("base36 ASCII"));
    s
}

fn sample_id(rng: &mut Rng) -> usize {
    ((SCALE_VOCAB as f64).powf(rng.unit()).floor() as usize).min(SCALE_VOCAB - 1)
}

fn scale_corpus() -> Vec<String> {
    let mut rng = Rng(SCALE_SEED);
    let mut out = Vec::with_capacity(SCALE_DOCS);
    for d in 0..SCALE_DOCS {
        let mut toks: Vec<String> = (0..SCALE_LEN).map(|_| term(sample_id(&mut rng))).collect();
        if rng.unit() < 0.1 {
            let t = term(sample_id(&mut rng));
            for _ in 0..4 {
                let p = (rng.next() as usize) % SCALE_LEN;
                toks[p] = t.clone();
            }
        }
        if rng.unit() < 0.05 {
            let p = (rng.next() as usize) % SCALE_LEN;
            toks[p] = format!("c{}-{}", d % 997, (rng.next() % 90) + 10);
        }
        out.push(toks.join(" "));
    }
    out
}

fn scale_queries(corpus: &[String]) -> Vec<String> {
    let mut rng = Rng(SCALE_SEED ^ 0xABCD_EF01);
    (0..200)
        .map(|_| {
            let d = (rng.next() as usize) % corpus.len();
            let words: Vec<&str> = corpus[d].split(' ').collect();
            (0..8)
                .map(|_| words[(rng.next() as usize) % words.len()].to_string())
                .collect::<Vec<_>>()
                .join(" ")
        })
        .collect()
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

fn sha256_bytes(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

fn hash_file(path: &Path) -> Result<(u64, String)> {
    let mut f = fs::File::open(path).with_context(|| format!("open {}", path.display()))?;
    let size = f.metadata()?.len();
    let mut h = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = f.read(&mut buf)?;
        if n == 0 {
            break;
        }
        h.update(&buf[..n]);
    }
    Ok((size, format!("{:x}", h.finalize())))
}

fn hash_records<'a>(records: impl IntoIterator<Item = &'a str>) -> String {
    let mut h = Sha256::new();
    for s in records {
        h.update((s.len() as u64).to_le_bytes());
        h.update(s.as_bytes());
    }
    format!("{:x}", h.finalize())
}

fn load_longprose() -> Result<(Vec<PassageRecord>, Vec<String>, Value)> {
    let sections_path = PathBuf::from(ROOT).join(LP_SECTIONS);
    let queries_path = PathBuf::from(ROOT).join(LP_QUERIES);
    let section_bytes = fs::read(&sections_path)?;
    let query_bytes = fs::read(&queries_path)?;
    let s: Value = serde_json::from_slice(&section_bytes)?;
    let q: Value = serde_json::from_slice(&query_bytes)?;
    let passages: Vec<_> = s["sections"]
        .as_array()
        .context("sections array")?
        .iter()
        .enumerate()
        .map(|(i, d)| passage(i as u64, d["text"].as_str().unwrap_or("").to_owned()))
        .collect();
    let queries: Vec<_> = q["queries"]
        .as_array()
        .context("queries array")?
        .iter()
        .map(|x| x["text"].as_str().unwrap_or("").to_owned())
        .collect();
    let info = json!({
        "dataset": "LONGPROSE_DEV_V01", "classification": "historical_developmental_only",
        "sections_path": LP_SECTIONS, "sections_bytes": section_bytes.len(), "sections_sha256": sha256_bytes(&section_bytes),
        "query_path": LP_QUERIES, "query_bytes": query_bytes.len(), "query_file_sha256": sha256_bytes(&query_bytes),
        "passage_count": passages.len(), "query_count": queries.len(),
        "passage_text_sha256_length_prefixed_utf8": hash_records(passages.iter().map(|p| p.text.as_str())),
        "query_text_sha256_length_prefixed_utf8": hash_records(queries.iter().map(String::as_str)),
    });
    Ok((passages, queries, info))
}

fn load_scale() -> (Vec<PassageRecord>, Vec<String>, Value) {
    let corpus = scale_corpus();
    let queries = scale_queries(&corpus);
    let passages: Vec<_> = corpus
        .iter()
        .enumerate()
        .map(|(i, s)| passage(i as u64, s.clone()))
        .collect();
    let info = json!({
        "dataset": "SCALE_100000_mixed_G8", "classification": "deterministic_synthetic_developmental",
        "docs": SCALE_DOCS, "tokens_per_doc": SCALE_LEN, "query_count": queries.len(),
        "seed": SCALE_SEED, "vocabulary": SCALE_VOCAB, "regime": "mixed power-law",
        "burst_probability": 0.1, "burst_repeated_tokens": 4, "identifier_rate": 0.05,
        "query_groups": 8,
        "generator_identity": "osel_timing.rs corpus/queries verbatim; current diagnostic implementation follows those equations",
        "passage_text_sha256_length_prefixed_utf8": hash_records(corpus.iter().map(String::as_str)),
        "query_text_sha256_length_prefixed_utf8": hash_records(queries.iter().map(String::as_str)),
    });
    (passages, queries, info)
}

fn source_tree_identity(crate_root: &Path) -> Result<Value> {
    let mut files = Vec::new();
    fn walk(dir: &Path, root: &Path, out: &mut Vec<PathBuf>) -> Result<()> {
        for e in fs::read_dir(dir)? {
            let p = e?.path();
            if p.is_dir() {
                walk(&p, root, out)?;
            } else {
                out.push(p.strip_prefix(root)?.to_path_buf());
            }
        }
        Ok(())
    }
    walk(&crate_root.join("src"), crate_root, &mut files)?;
    files.push(PathBuf::from("build.rs"));
    files.sort();
    let mut tree = Sha256::new();
    let mut entries = Vec::with_capacity(files.len());
    for rel in &files {
        let p = crate_root.join(rel);
        let (len, sha) = hash_file(&p)?;
        let name = rel.to_string_lossy().replace('\\', "/");
        tree.update((name.len() as u64).to_le_bytes());
        tree.update(name.as_bytes());
        tree.update(len.to_le_bytes());
        tree.update(fs::read(&p)?);
        entries.push(json!({"path": name, "bytes": len, "sha256": sha}));
    }
    let manifest = crate_root.join("Cargo.toml");
    let lock = crate_root.join("Cargo.lock");
    let (manifest_bytes, manifest_hash) = hash_file(&manifest)?;
    let (lock_bytes, lock_hash) = hash_file(&lock)?;
    Ok(json!({
        "source_tree_sha256": format!("{:x}", tree.finalize()), "source_file_count": files.len(),
        "source_files": entries, "manifest_bytes": manifest_bytes, "manifest_sha256": manifest_hash,
        "lockfile_bytes": lock_bytes, "lockfile_sha256": lock_hash,
    }))
}

fn run(dataset: &str, attempt_id: &str, output_dir: &Path) -> Result<()> {
    let (passages, queries, input) = match dataset {
        "longprose" => load_longprose()?,
        "scale" => load_scale(),
        _ => bail!("dataset must be longprose or scale"),
    };
    if queries.len() > 200 && dataset == "scale" {
        bail!("query cap exceeded");
    }
    let crate_root = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../gen-engine-scale-w1");
    let identity = source_tree_identity(&crate_root)?;
    let build_start = Instant::now();
    let engine =
        GenEngine::build_v3(&passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
    let build_ms = build_start.elapsed().as_secs_f64() * 1000.0;
    let anatomy: Vec<_> = engine.allocation_anatomy().into_iter()
        .map(|(component, logical_bytes, capacity_bytes)| json!({"component":component,"logical_bytes":logical_bytes,"capacity_bytes":capacity_bytes})).collect();
    let mut workspace = engine.workspace();
    let workload_id = input["dataset"].as_str().context("dataset identity")?;
    let mut sink = ObservationSink::create(
        output_dir,
        attempt_id,
        workload_id,
        layout_name(),
        queries.len(),
    )?;
    let mut stage = [0u64; 4];
    let mut timing: Vec<Value> = Vec::with_capacity(queries.len());
    let mut refusals = 0usize;
    for (qi, query) in queries.iter().enumerate() {
        gen_engine::pos_store::counters::reset();
        let t0 = Instant::now();
        let mut off = TelemetryOff;
        let scored = match engine.acquire_score(
            QueryPlan {
                query,
                pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
                menu_depth: 24,
                budget: DeliveryBudget {
                    items: 24,
                    bytes: 32_768,
                    tokens: Some(1_500),
                },
            },
            &mut workspace,
            &mut off,
        ) {
            Ok(v) => v,
            Err(e) => {
                refusals += 1;
                let end_to_end_us = t0.elapsed().as_secs_f64() * 1e6;
                timing.push(json!({"query_index":qi,"refusal":e,"end_to_end_us":end_to_end_us}));
                sink.append(
                    qi,
                    json!({
                        "query_sha256":sha256_bytes(query.as_bytes()),
                        "status":"refused",
                        "refusal":e,
                        "timing_us":{"end_to_end":end_to_end_us}
                    }),
                )?;
                continue;
            }
        };
        let t1 = Instant::now();
        let mut snapshot = Vec::with_capacity(scored.candidate_count());
        scored.candidate_snapshot_into(&mut snapshot);
        let pool_count = scored.candidate_count();
        let selected = scored.select_menu(&mut off);
        let t2 = Instant::now();
        let menu = selected.ids().to_vec();
        let out = selected.pack(&[], &[], &mut off);
        let t3 = Instant::now();
        let delivered = out.packed_ids().to_vec();
        let work = gen_engine::pos_store::counters::snapshot();
        for i in 0..4 {
            stage[i] += work[i];
        }
        let timing_row = json!({"acquire_us":(t1-t0).as_secs_f64()*1e6,"snapshot_menu_us":(t2-t1).as_secs_f64()*1e6,"pack_us":(t3-t2).as_secs_f64()*1e6,"end_to_end_us":(t3-t0).as_secs_f64()*1e6});
        sink.append(qi, json!({
            "query_sha256":sha256_bytes(query.as_bytes()),"status":"complete","refusal":null,
            "candidate_count":pool_count,"candidate_snapshot_id_score_bits":snapshot.iter().map(|(id,score)|(*id,score.to_bits())).collect::<Vec<_>>(),
            "menu_ids":menu,"delivered_ids":delivered,"position_work":{"spans":work[0],"occurrences":work[1],"bytes":work[2],"directory_steps":work[3]},
            "timing_us":timing_row
        }))?;
        timing.push(timing_row);
    }
    let exe = env::current_exe()?;
    let (exe_bytes, exe_sha256) = hash_file(&exe)?;
    let layout = layout_name();
    let (out_path, output_sha256) = sink.finish()?;
    let summary_path = output_dir.join(format!(
        "{attempt_id}-{workload_id}-{}-summary.json",
        layout
    ));
    let summary_partial = summary_path.with_extension("json.partial");
    let summary_bytes = serde_json::to_vec_pretty(&json!({
        "schema":"genesis.ig01.summary/v2", "attempt_id":attempt_id,
        "workload":workload_id,"layout":layout,"expected_queries":queries.len(),
        "actual_query_invocations":queries.len(),"refusals":refusals,
        "build_ms_diagnostic_only":build_ms,
        "stage_work_totals":{"spans":stage[0],"occurrences":stage[1],"bytes":stage[2],"directory_steps":stage[3]},
        "query_timing_us_diagnostic_only":timing,
        "input":input,
        "engine":{"document_count":engine.document_count(),"posting_records":engine.total_postings(),"allocation_anatomy":anatomy},
        "identity":{"layout":layout,"executable_path":exe.to_string_lossy(),"executable_bytes":exe_bytes,"executable_sha256":exe_sha256,
            "parent_gen_engine":identity,
            "diagnostic_manifest_sha256":hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("Cargo.toml"))?.1,
            "diagnostic_lockfile_sha256":hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("Cargo.lock"))?.1,
            "target_arch":env::consts::ARCH,"target_os":env::consts::OS,"debug_assertions":cfg!(debug_assertions)},
        "observations":{"path":out_path,"sha256":output_sha256,"durable_rows":queries.len(),"power_loss_durability_claimed":false}
    }))?;
    use std::io::Write;
    let mut sf = fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&summary_partial)?;
    sf.write_all(&summary_bytes)?;
    sf.flush()?;
    sf.sync_all()?;
    drop(sf);
    fs::rename(&summary_partial, &summary_path)?;
    println!("layout={layout} dataset={} queries={} build_ms={build_ms:.3} observations={} sha256={output_sha256}",input["dataset"],queries.len(),out_path.display());
    Ok(())
}

fn layout_name() -> &'static str {
    if cfg!(feature = "layout-p0") {
        "IDX-P0"
    } else if cfg!(feature = "layout-p1") {
        "IDX-P1"
    } else if cfg!(feature = "layout-p2") {
        "IDX-P2"
    } else {
        "IDX-R0"
    }
}

fn main() -> Result<()> {
    let mut a = env::args().skip(1);
    let dataset = a.next().context("dataset or --identity or --sink-smoke")?;
    if dataset == "--sink-smoke" {
        let output_dir = PathBuf::from(a.next().context("output directory")?);
        let attempt_id = "ig02a-sink-smoke";
        let mut sink =
            ObservationSink::create(&output_dir, attempt_id, "synthetic", layout_name(), 3)?;
        for sequence in 0..3 {
            sink.append(sequence, json!({"query_sha256":sha256_bytes(sequence.to_string().as_bytes()),"status":"complete","result_ids":[sequence]}))?;
        }
        let (path, digest) = sink.finish()?;
        println!(
            "sink_smoke=passed records=3 path={} sha256={digest}",
            path.display()
        );
        return Ok(());
    }
    if dataset == "--identity" {
        let crate_root =
            PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../gen-engine-scale-w1");
        let exe = env::current_exe()?;
        let (bytes, sha256) = hash_file(&exe)?;
        let layout = if cfg!(feature = "layout-p0") {
            "IDX-P0"
        } else if cfg!(feature = "layout-p1") {
            "IDX-P1"
        } else if cfg!(feature = "layout-p2") {
            "IDX-P2"
        } else {
            "IDX-R0"
        };
        let doc = json!({"layout":layout,"executable_path":exe,"executable_bytes":bytes,"executable_sha256":sha256,
            "parent_gen_engine":source_tree_identity(&crate_root)?,
            "diagnostic_manifest_sha256":hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("Cargo.toml"))?.1,
            "diagnostic_lockfile_sha256":hash_file(&PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("Cargo.lock"))?.1,
            "features":{"w1":cfg!(feature="w1"),"idx_counters":true,"p0":cfg!(feature="layout-p0"),"p1":cfg!(feature="layout-p1"),"p2":cfg!(feature="layout-p2")},
            "debug_assertions":cfg!(debug_assertions),"target_arch":env::consts::ARCH,"target_os":env::consts::OS});
        println!("{}", serde_json::to_string_pretty(&doc)?);
        return Ok(());
    }
    let attempt_id = a.next().context("attempt identity")?;
    let output_dir = PathBuf::from(a.next().context("output directory")?);
    run(&dataset, &attempt_id, &output_dir)
}
