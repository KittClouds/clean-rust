use std::collections::{BTreeMap, BTreeSet};
use std::fs::File;
use std::io::{BufRead, BufReader};
use std::path::Path;
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant};

use hashbrown::HashMap;
use memmap2::Mmap;
use orraea_foundation::{
    AccessTier, Database, DatabaseMemoryExt, DomainDefinition, DomainKind, FamilyData,
    IsolationMode, Lifecycle, PrincipalKind, RecordEnvelope, RecordKey, RecordMutation,
    RequestActor, SourceKind, TemporalAxis, TemporalCoordinate, TemporalPrecision, TypedChangeSet,
};
use orraea_recall::planner::days_from_civil;
use orraea_recall::{
    AccessPolicy, AcquisitionOrgan, OutputBudget, OutputProfile, PlugConfig, PlugConnection,
    RecallBudgets, RecallPacket, RecallRequest, build_domain_representations_with_cache,
    execute_recall,
};
use serde::{Deserialize, Serialize};
use tempfile::TempDir;

mod first_breath;

pub const WORKLOAD_MAGIC: &[u8; 8] = b"PHXLMW01";
pub const GOLD_MAGIC: &[u8; 8] = b"PHXLMG01";
pub const HEADER_BYTES: usize = 48;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SourceBindingArtifact {
    pub freeze_id: String,
    pub variant: String,
    pub filename: String,
    pub bytes: u64,
    pub sha256: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WorkloadArtifact {
    pub contract: String,
    pub source: SourceBindingArtifact,
    pub cases: Vec<WorkloadCase>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WorkloadCase {
    pub question_id: String,
    pub question_type: String,
    pub question: String,
    pub question_date: String,
    pub sessions: Vec<HistorySession>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HistorySession {
    pub stable_id: String,
    pub date: String,
    pub turns: Vec<HistoryTurn>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HistoryTurn {
    pub role: String,
    pub content: String,
}

/// Gold artifact is ONLY deserialized inside `evaluate_after_all_runs`.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct GoldArtifact {
    pub contract: String,
    pub source: SourceBindingArtifact,
    pub cases: Vec<GoldCase>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct GoldCase {
    pub question_id: String,
    pub question_type: String,
    pub answer: String,
    pub answer_session_ids: Vec<String>,
}

pub fn load_workload_artifact(path: &Path) -> Result<WorkloadArtifact, String> {
    let payload = verify_and_slice_mmap(path, WORKLOAD_MAGIC)?;
    postcard::from_bytes::<WorkloadArtifact>(&payload)
        .map_err(|e| format!("decode workload {}: {e}", path.display()))
}

pub fn load_gold_artifact(path: &Path) -> Result<GoldArtifact, String> {
    let payload = verify_and_slice_mmap(path, GOLD_MAGIC)?;
    postcard::from_bytes::<GoldArtifact>(&payload)
        .map_err(|e| format!("decode gold {}: {e}", path.display()))
}

fn verify_and_slice_mmap(path: &Path, expected_magic: &[u8; 8]) -> Result<Vec<u8>, String> {
    let f = File::open(path).map_err(|e| format!("open {}: {e}", path.display()))?;
    let mmap = unsafe { Mmap::map(&f) }.map_err(|e| format!("mmap {}: {e}", path.display()))?;
    if mmap.len() < HEADER_BYTES {
        return Err(format!("artifact too short: {}", mmap.len()));
    }
    if &mmap[0..8] != expected_magic {
        return Err(format!(
            "gold/workload firewall violation or corrupt magic: expected {:?}, got {:?}",
            std::str::from_utf8(expected_magic),
            String::from_utf8_lossy(&mmap[0..8])
        ));
    }
    let payload_len = u64::from_le_bytes(mmap[8..16].try_into().unwrap()) as usize;
    if HEADER_BYTES + payload_len != mmap.len() {
        return Err(format!(
            "artifact length mismatch: header={payload_len}, actual={}",
            mmap.len() - HEADER_BYTES
        ));
    }
    let mut expected_hash = [0u8; 32];
    expected_hash.copy_from_slice(&mmap[16..48]);
    let actual_hash = blake3::hash(&mmap[HEADER_BYTES..]);
    if actual_hash.as_bytes() != &expected_hash {
        return Err("artifact BLAKE3 integrity verification failed".into());
    }
    Ok(mmap[HEADER_BYTES..].to_vec())
}

pub struct EmbedDaemonHandle {
    pub pipe_name: String,
    pub ep_used: String,
    pub pid: u32,
    pub startup_ms: f64,
    pub child: Child,
}

impl Drop for EmbedDaemonHandle {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

pub fn spawn_plug_daemon(ep: &str, pipe_name: &str) -> Result<EmbedDaemonHandle, String> {
    let exe = Path::new(r"C:\ma-reality-vi-20261210\release\phoenix-embedd.exe");
    let model = Path::new(r"D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval");
    let ort_node = Path::new(
        r"C:\code land\clean-rust\node_modules\@huggingface\transformers\node_modules\onnxruntime-node\bin\napi-v6\win32\x64\onnxruntime.dll",
    );
    let ort_nuget = Path::new(
        r"D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-nuget\extracted\runtimes\win-x64\native\onnxruntime.dll",
    );
    let ort = if ep == "cuda" && ort_node.exists() {
        ort_node
    } else {
        ort_nuget
    };
    if !exe.exists() || !model.exists() || !ort.exists() {
        return Err(format!(
            "missing Plug binary/model/ort ({}, {}, {})",
            exe.display(),
            model.display(),
            ort.display()
        ));
    }

    let ort_native_dir = r"D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-nuget\extracted\runtimes\win-x64\native";
    let cuda13_bin = r"D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-python\nvidia\cu13\bin\x64";
    let cudnn_bin = r"D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-python\nvidia\cudnn\bin";
    let cur_path = std::env::var("PATH").unwrap_or_default();
    let aug_path = format!("{ort_native_dir};{cuda13_bin};{cudnn_bin};{cur_path}");

    let t0 = Instant::now();
    let mut child = Command::new(exe)
        .env("PATH", aug_path)
        .args([
            "--model-root",
            model.to_str().unwrap(),
            "--ort-dylib",
            ort.to_str().unwrap(),
            "--dim",
            "768",
            "--ep",
            ep,
            "--pipe-name",
            pipe_name,
            "--warm",
        ])
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("spawn phoenix-embedd: {e}"))?;

    let pid = child.id();
    let mut reader = BufReader::new(child.stdout.take().ok_or("no embedd stdout")?);
    let mut line = String::new();
    reader
        .read_line(&mut line)
        .map_err(|e| format!("read READY line: {e}"))?;
    if !line.contains("READY") {
        let mut err_s = String::new();
        if let Some(mut se) = child.stderr.take() {
            let _ = std::io::Read::read_to_string(&mut se, &mut err_s);
        }
        return Err(format!("phoenix-embedd did not report READY: '{line}' (stderr: {err_s})"));
    }
    Ok(EmbedDaemonHandle {
        pipe_name: pipe_name.to_owned(),
        ep_used: ep.to_owned(),
        pid,
        startup_ms: t0.elapsed().as_secs_f64() * 1000.0,
        child,
    })
}

pub fn parse_lme_date_unix_ms(raw: &str) -> Option<i64> {
    let trimmed = raw.trim();
    if trimmed.len() < 10 {
        return None;
    }
    let y: i64 = trimmed.get(0..4)?.parse().ok()?;
    let sep1 = trimmed.as_bytes().get(4).copied()?;
    let m: i64 = trimmed.get(5..7)?.parse().ok()?;
    let sep2 = trimmed.as_bytes().get(7).copied()?;
    let d: i64 = trimmed.get(8..10)?.parse().ok()?;
    if (sep1 == b'/' || sep1 == b'-')
        && sep1 == sep2
        && (1970..=2100).contains(&y)
        && (1..=12).contains(&m)
        && (1..=31).contains(&d)
    {
        Some(days_from_civil(y, m, d) * 86_400_000)
    } else {
        None
    }
}

#[derive(Clone, Debug)]
struct ArmCasePrediction {
    question_id: String,
    question_type: String,
    ranked_session_ids: Vec<String>,
    delivered_session_ids: Vec<String>,
    latency_us: u64,
    discovered: usize,
    exposed: usize,
    ranked_count: usize,
    constructed: usize,
    delivered: usize,
    rendered_bytes: usize,
    estimated_tokens: usize,
    budget_exhausted: bool,
    plug_used: bool,
    max_items_budget: usize,
    block_bytes: Vec<usize>,
    block_intervals_count: Vec<usize>,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct DeliveryLossBreakdown {
    pub acquired_hit_at_10: usize,
    pub delivered_hit: usize,
    pub lost_after_hit_at_10: usize,
    pub lost_due_to_byte_or_token_budget: usize,
    pub lost_due_to_max_items_cap: usize,
    pub lost_due_to_other_or_redundant: usize,
    pub mean_first_dropped_rank: f64,
    pub mean_block_bytes_on_losses: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CategoryMetrics {
    pub count: usize,
    pub hit_at_1: f64,
    pub hit_at_5: f64,
    pub hit_at_10: f64,
    pub mrr: f64,
    pub all_supporting_at_10: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ArmAggregateMetrics {
    pub arm_id: String,
    pub description: String,
    pub total_questions: usize,
    pub answerable_questions: usize,
    pub abstention_questions: usize,
    pub hit_at_1: f64,
    pub hit_at_3: f64,
    pub hit_at_5: f64,
    pub hit_at_10: f64,
    pub mrr: f64,
    pub all_supporting_at_5: f64,
    pub all_supporting_at_10: f64,
    pub delivered_hit_at_budget: f64,
    pub delivered_all_supporting_at_budget: f64,
    pub mean_discovered: f64,
    pub mean_exposed: f64,
    pub mean_ranked: f64,
    pub mean_constructed: f64,
    pub mean_delivered_blocks: f64,
    pub mean_rendered_bytes: f64,
    pub mean_estimated_tokens: f64,
    pub budget_exhausted_rate: f64,
    pub plug_active_rate: f64,
    pub delivery_loss: DeliveryLossBreakdown,
    pub query_p50_us: u64,
    pub query_p95_us: u64,
    pub query_mean_us: f64,
    pub by_question_type: BTreeMap<String, CategoryMetrics>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct LongMemEvalBenchmarkReport {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub first_breath: Option<serde_json::Value>,
    pub contract: String,
    pub workload_path: String,
    pub workload_freeze_id: String,
    pub workload_source_sha256: String,
    pub total_cases_executed: usize,
    pub total_sessions_ingested: usize,
    pub unique_session_embeddings_computed: usize,
    pub plug_ep: String,
    pub plug_model_id: String,
    pub plug_space_id: String,
    pub plug_startup_ms: f64,
    pub ingestion_and_indexing_wall_ms: f64,
    pub evaluation_wall_ms: f64,
    pub gold_firewall_verified: bool,
    pub paired_d_vs_e_summary: serde_json::Value,
    pub arms: Vec<ArmAggregateMetrics>,
    pub external_reference_benchmarks: serde_json::Value,
}

pub fn run_longmemeval_benchmark(
    workload_path: &Path,
    gold_path: &Path,
    ep: &str,
    limit: Option<usize>,
    out_path: &Path,
) -> Result<LongMemEvalBenchmarkReport, String> {
    run_longmemeval(workload_path, gold_path, ep, limit, out_path, false)
}

pub fn run_longmemeval(
    workload_path: &Path,
    gold_path: &Path,
    ep: &str,
    limit: Option<usize>,
    out_path: &Path,
    with_first_breath: bool,
) -> Result<LongMemEvalBenchmarkReport, String> {
    // Enforce Gold Firewall test BEFORE loading workload:
    let firewall_check = load_workload_artifact(gold_path);
    let gold_firewall_verified = firewall_check.is_err();
    if !gold_firewall_verified {
        return Err("Gold Firewall self-test failed: gold artifact passed workload loader!".into());
    }

    let workload = load_workload_artifact(workload_path)?;
    let n_cases = limit.map_or(workload.cases.len(), |l| l.min(workload.cases.len()));
    let max_case_sessions = workload.cases[..n_cases].iter().map(|case| case.sessions.len()).max().unwrap_or(0);
    let mut first_breath_cases = Vec::new();
    let mut first_breath_predictions = Vec::new();

    let pipe_name = format!("orraea-lme-plug-{}", std::process::id());
    let daemon = spawn_plug_daemon(ep, &pipe_name)?;
    let mut plug = PlugConnection::connect(&PlugConfig {
        pipe_name: pipe_name.clone(),
        dimension: 768,
        connect_timeout: Duration::from_secs(5),
    })
    .map_err(|e| e.to_string())?;

    let plug_model_id = plug.passport.producer_id.clone();
    let plug_space_id = plug.space_id_hex.clone();
    let plug_startup_ms = daemon.startup_ms;

    // 5 experimental arms:
    // A = Contextual Lexical BM25F only
    // B = Numerical Plug TQ4 + exact shortlist only
    // C = Lexical + Numerical RRF (k=60), no planner/temporal hints
    // D = Full Native Cooperative (Planner + Temporal + Lexical + Numerical + Graph)
    // E = Full Cooperative + Context Weaver bounded delivery (5 items / 20 KiB / 4096 est. tokens)
    let mut preds_a = Vec::with_capacity(n_cases);
    let mut preds_b = Vec::with_capacity(n_cases);
    let mut preds_c = Vec::with_capacity(n_cases);
    let mut preds_d = Vec::with_capacity(n_cases);
    let mut preds_e = Vec::with_capacity(n_cases);

    let mut vec_cache: HashMap<String, Vec<f32>> = HashMap::new();
    let mut total_sessions_ingested = 0usize;
    let mut ingest_secs = 0.0f64;
    let t_eval0 = Instant::now();

    for (case_idx, case) in workload.cases[..n_cases].iter().enumerate() {
        let _dir = TempDir::new().map_err(|e| e.to_string())?;
        let mut db = Database::open(_dir.path().join("case.sqlite")).map_err(|e| e.to_string())?;
        let dom = format!("lme_{case_idx}");
        db.create_domain(&DomainDefinition {
            domain_id: dom.clone(),
            kind: DomainKind::AgentMemory,
            display_name: dom.clone(),
            isolation: IsolationMode::SharedDatabase,
            policy_version: 1,
            owner_principal_id: "user".into(),
            owner_kind: PrincipalKind::Human,
            idempotency_key: format!("dom-{case_idx}"),
            commit_id: format!("c-dom-{case_idx}"),
        })
        .map_err(|e| e.to_string())?;
        let actor = RequestActor {
            principal_id: "user".into(),
            domain_id: dom.clone(),
        };

        let t_ing = Instant::now();
        let mut recs = Vec::with_capacity(case.sessions.len());
        let mut seen_local_ids: BTreeSet<String> = BTreeSet::new();
        for (s_idx, sess) in case.sessions.iter().enumerate() {
            total_sessions_ingested += 1;
            let unique_local_id = if seen_local_ids.insert(sess.stable_id.clone()) {
                sess.stable_id.clone()
            } else {
                format!("{}__dup{}", sess.stable_id, s_idx)
            };
            let mut text = String::with_capacity(2048);
            text.push_str(&format!("[Date: {} | Session: {}]\n", sess.date, sess.stable_id));
            for turn in &sess.turns {
                text.push_str(&turn.role);
                text.push_str(": ");
                text.push_str(&turn.content);
                text.push_str("\n\n");
            }
            let ts_ms = parse_lme_date_unix_ms(&sess.date);
            let mut tcoords = Vec::new();
            if let Some(ms) = ts_ms {
                tcoords.push(TemporalCoordinate {
                    coordinate_id: format!("tc-{s_idx}"),
                    axis: TemporalAxis::EventValid,
                    calendar_id: "gregorian".into(),
                    precision: TemporalPrecision::Day,
                    lower_bound: Some(ms),
                    upper_bound: Some(ms + 86_399_999),
                    value_label: Some(sess.date.clone()),
                    unknown_reason: None,
                    branch_id: None,
                    disclosure_ordinal: Some(s_idx as u64),
                });
            }
            recs.push(RecordMutation {
                key: RecordKey::new(&dom, &unique_local_id),
                revision_id: format!("c{case_idx}-s{s_idx}-r1"),
                expected_current_revision_id: None,
                format_id: "text/utf-8".into(),
                schema_id: "longmemeval/session-v1".into(),
                payload: text.into_bytes(),
                envelope: RecordEnvelope {
                    schema_version: 1,
                    lifecycle: Lifecycle::Proposed,
                    access_tier: AccessTier::DomainShared,
                    owner_principal_id: "user".into(),
                    branch_id: None,
                    title: format!("{} ({})", sess.stable_id, sess.date),
                    family_data: FamilyData::Source {
                        kind: SourceKind::Session,
                        media_type: "text/plain".into(),
                        external_key: Some(sess.stable_id.clone()),
                        source_uri: None,
                        source_digest: None,
                        parent: None,
                    },
                    authority_evidence: None,
                    authority_rationale: None,
                },
                source_bindings: vec![],
                temporal_coordinates: tcoords,
            });
        }
        db.publish(
            &actor,
            &TypedChangeSet {
                commit_id: format!("c-seed-{case_idx}"),
                idempotency_key: format!("idem-seed-{case_idx}"),
                records: recs,
                relations: vec![],
                cross_domain_grants: vec![],
                external_references: vec![],
                legacy_mappings: vec![],
            },
        )
        .map_err(|e| e.to_string())?;

        build_domain_representations_with_cache(
            &mut db,
            &actor,
            &format!("g{case_idx}"),
            Some(&mut plug),
            true,
            Some(&mut vec_cache),
        )
        .map_err(|e| e.to_string())?;
        ingest_secs += t_ing.elapsed().as_secs_f64();

        let ref_ms = parse_lme_date_unix_ms(&case.question_date);
        let mut base_req = RecallRequest::simple(&dom, &case.question);
        base_req.access_policy = AccessPolicy::CurrentOnly;
        base_req.temporal.reference_time_unix_ms = ref_ms;

        // Arm A: Contextual Lexical Only
        let mut req_a = base_req.clone();
        req_a.budgets = RecallBudgets {
            max_candidates_per_organ: 32,
            max_total_candidates: 64,
            max_graph_hops: 0,
            shortlist_depth: 0,
            enable_lexical: true,
            enable_numerical: false,
            enable_temporal: false,
            enable_graph: false,
            enable_pharos_organ: false,
            allow_raw_fallback: false,
        };
        req_a.output_budget.max_items = 10;
        let t0 = Instant::now();
        let pkt_a = execute_recall(&db, &actor, &req_a, None, None).map_err(|e| e.to_string())?;
        preds_a.push(packet_to_pred(case, &req_a.output_budget, pkt_a, t0.elapsed().as_micros() as u64));

        // Arm B: Numerical Plug TQ4 + Exact Shortlist Only
        let mut req_b = base_req.clone();
        req_b.budgets = RecallBudgets {
            max_candidates_per_organ: 32,
            max_total_candidates: 64,
            max_graph_hops: 0,
            shortlist_depth: 32,
            enable_lexical: false,
            enable_numerical: true,
            enable_temporal: false,
            enable_graph: false,
            enable_pharos_organ: false,
            allow_raw_fallback: false,
        };
        req_b.output_budget.max_items = 10;
        let t0 = Instant::now();
        let pkt_b =
            execute_recall(&db, &actor, &req_b, Some(&mut plug), None).map_err(|e| e.to_string())?;
        preds_b.push(packet_to_pred(case, &req_b.output_budget, pkt_b, t0.elapsed().as_micros() as u64));

        // Arm C: Lexical + Numerical RRF (no temporal/graph cooperation)
        let mut req_c = base_req.clone();
        req_c.budgets = RecallBudgets {
            max_candidates_per_organ: 32,
            max_total_candidates: 64,
            max_graph_hops: 0,
            shortlist_depth: 32,
            enable_lexical: true,
            enable_numerical: true,
            enable_temporal: false,
            enable_graph: false,
            enable_pharos_organ: false,
            allow_raw_fallback: false,
        };
        req_c.output_budget.max_items = 10;
        let t0 = Instant::now();
        let pkt_c =
            execute_recall(&db, &actor, &req_c, Some(&mut plug), None).map_err(|e| e.to_string())?;
        preds_c.push(packet_to_pred(case, &req_c.output_budget, pkt_c, t0.elapsed().as_micros() as u64));

        // Arm D: Full Native Cooperative (Planner + Temporal + Lexical + Numerical + Graph RRF)
        let mut req_d = base_req.clone();
        req_d.budgets = RecallBudgets {
            max_candidates_per_organ: 40,
            max_total_candidates: 80,
            max_graph_hops: 1,
            shortlist_depth: 32,
            enable_lexical: true,
            enable_numerical: true,
            enable_temporal: true,
            enable_graph: true,
            enable_pharos_organ: false,
            allow_raw_fallback: true,
        };
        req_d.output_budget.max_items = 10;
        let t0 = Instant::now();
        let pkt_d =
            execute_recall(&db, &actor, &req_d, Some(&mut plug), None).map_err(|e| e.to_string())?;
        preds_d.push(packet_to_pred(case, &req_d.output_budget, pkt_d, t0.elapsed().as_micros() as u64));

        // Arm E: Full Cooperative + Context Weaver Delivery under strict operational budget
        let mut req_e = req_d;
        req_e.profile = OutputProfile::AgentContext;
        req_e.output_budget = OutputBudget {
            max_items: 5,
            max_bytes: 20_480,
            max_estimated_tokens: Some(4_096),
            per_source_limit: 2,
            per_family_limit: None,
        };
        let t0 = Instant::now();
        let pkt_e =
            execute_recall(&db, &actor, &req_e, Some(&mut plug), None).map_err(|e| e.to_string())?;
        preds_e.push(packet_to_pred(case, &req_e.output_budget, pkt_e, t0.elapsed().as_micros() as u64));

        if with_first_breath {
            let outcome = if (1..=4096).contains(&case.sessions.len()) {
                first_breath::run(&db, &actor, case, &format!("g{case_idx}"), &mut plug, _dir.path())
            } else {
                Err("session count outside First Breath admission bounds".into())
            };
            match outcome {
                Ok((prediction, receipt)) => {
                    first_breath_predictions.push(prediction);
                    first_breath_cases.push(receipt);
                }
                Err(error) => first_breath_cases.push(serde_json::json!({
                    "question_id": case.question_id, "status": "failed", "error": error.to_string()
                })),
            }
        }

        if (case_idx + 1) % 100 == 0 || case_idx + 1 == n_cases {
            eprintln!(
                "[LongMemEval-S] completed {}/{} cases (cached_vecs={}, elapsed={:.1}s)",
                case_idx + 1,
                n_cases,
                vec_cache.len(),
                t_eval0.elapsed().as_secs_f64()
            );
        }
    }

    let unique_vecs = vec_cache.len();
    drop(plug);
    drop(daemon);

    // ALL acquisition & packet construction finished. Now load Gold Artifact strictly for post-hoc evaluation!
    let gold = load_gold_artifact(gold_path)?;
    let gold_map: HashMap<&str, &GoldCase> = gold
        .cases
        .iter()
        .map(|g| (g.question_id.as_str(), g))
        .collect();

    let arms = vec![
        score_arm("Arm A", "Native Contextual Lexical BM25F only", &preds_a, &gold_map),
        score_arm(
            "Arm B",
            "Numerical Plug (Jina v5 nano CUDA FP16 + 4-bit TQ4 + exact shortlist)",
            &preds_b,
            &gold_map,
        ),
        score_arm("Arm C", "Contextual Lexical + Numerical Plug RRF (k=60)", &preds_c, &gold_map),
        score_arm(
            "Arm D",
            "Full Native Cooperative (Planner + Temporal + Lexical + Numerical + Graph RRF)",
            &preds_d,
            &gold_map,
        ),
        score_arm(
            "Arm E",
            "Full Native Cooperative + Context Weaver (max 5 items / 20 KiB / 4096 tok)",
            &preds_e,
            &gold_map,
        ),
    ];

    let mut d_only_delivered = 0usize;
    let mut e_only_delivered = 0usize;
    let mut both_delivered = 0usize;
    let mut both_missed = 0usize;
    let mut d_vs_e_sample_losses = Vec::new();
    for (pd, pe) in preds_d.iter().zip(preds_e.iter()) {
        let Some(g) = gold_map.get(pd.question_id.as_str()) else {
            continue;
        };
        if g.answer_session_ids.is_empty() || pd.question_id.ends_with("_abs") {
            continue;
        }
        let gset: BTreeSet<&str> = g.answer_session_ids.iter().map(String::as_str).collect();
        let d_hit = pd.delivered_session_ids.iter().any(|s| gset.contains(s.as_str()));
        let e_hit = pe.delivered_session_ids.iter().any(|s| gset.contains(s.as_str()));
        match (d_hit, e_hit) {
            (true, true) => both_delivered += 1,
            (true, false) => {
                d_only_delivered += 1;
                if d_vs_e_sample_losses.len() < 15 {
                    let gold_rank_d = pd
                        .ranked_session_ids
                        .iter()
                        .position(|s| gset.contains(s.as_str()))
                        .map(|i| i + 1);
                    let gold_rank_e = pe
                        .ranked_session_ids
                        .iter()
                        .position(|s| gset.contains(s.as_str()))
                        .map(|i| i + 1);
                    d_vs_e_sample_losses.push(serde_json::json!({
                        "question_id": pd.question_id,
                        "question_type": pd.question_type,
                        "gold_rank_in_d": gold_rank_d,
                        "gold_rank_in_e": gold_rank_e,
                        "d_delivered": pd.delivered,
                        "d_bytes": pd.rendered_bytes,
                        "d_tokens": pd.estimated_tokens,
                        "e_delivered": pe.delivered,
                        "e_bytes": pe.rendered_bytes,
                        "e_tokens": pe.estimated_tokens,
                        "e_block_bytes": pe.block_bytes,
                        "e_intervals_per_block": pe.block_intervals_count,
                    }));
                }
            }
            (false, true) => e_only_delivered += 1,
            (false, false) => both_missed += 1,
        }
    }
    let paired_d_vs_e_summary = serde_json::json!({
        "both_delivered": both_delivered,
        "d_only_delivered_lost_in_e": d_only_delivered,
        "e_only_delivered": e_only_delivered,
        "both_missed_delivery": both_missed,
        "net_delta_d_minus_e": (d_only_delivered as isize) - (e_only_delivered as isize),
        "sample_losses_in_e": d_vs_e_sample_losses,
    });

    let report = LongMemEvalBenchmarkReport {
        first_breath: with_first_breath.then(|| serde_json::json!({
            "contract": "orraea.arena.longmemeval_s.first_breath/v1",
            "max_case_sessions": max_case_sessions,
            "completed_cases": first_breath_predictions.len(),
            "metrics": (first_breath_predictions.len() == n_cases && n_cases != 0).then(||
                score_arm("Arm F", "First Breath native refined and exact session resolution",
                    &first_breath_predictions, &gold_map)
            ),
            "cases": first_breath_cases,
        })),
        contract: if with_first_breath { "orraea.arena.longmemeval_s/v3" } else { "orraea.arena.longmemeval_s/v2" }.into(),
        workload_path: workload_path.display().to_string(),
        workload_freeze_id: workload.source.freeze_id,
        workload_source_sha256: workload.source.sha256,
        total_cases_executed: n_cases,
        total_sessions_ingested,
        unique_session_embeddings_computed: unique_vecs,
        plug_ep: ep.to_owned(),
        plug_model_id,
        plug_space_id,
        plug_startup_ms,
        ingestion_and_indexing_wall_ms: ingest_secs * 1000.0,
        evaluation_wall_ms: t_eval0.elapsed().as_secs_f64() * 1000.0,
        gold_firewall_verified,
        paired_d_vs_e_summary,
        arms,
        external_reference_benchmarks: serde_json::json!({
            "note": "External third-party figures reproduced ONLY for comparative orientation; NOT executed locally because ORRÆA executes deterministic/embedding acquisition & context delivery without an external generative reader LLM.",
            "phoenix_memory_cut0_bm25_baseline_cleaned_s": {
                "hit_at_k": 0.982,
                "mrr": 0.90737,
                "source_receipt": "D:/phoenix-memory-cut0/longmemeval-small-run1.plmr"
            },
            "hindsight_published_end_to_end_qa_longmemeval_s": {
                "full_system_accuracy": 0.914,
                "metric": "LLM-judged answer accuracy (requires external GPT/LLM answer reader & ingestion extractor; non-equivalent end-to-end scope vs session-retrieval Hit@K/MRR)"
            }
        }),
    };

    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let json = serde_json::to_vec_pretty(&report).map_err(|e| e.to_string())?;
    std::fs::write(out_path, json).map_err(|e| e.to_string())?;
    Ok(report)
}

fn normalize_session_id(local_id: &str) -> String {
    local_id
        .split("__dup")
        .next()
        .unwrap_or(local_id)
        .to_owned()
}

fn packet_to_pred(
    case: &WorkloadCase,
    budget: &OutputBudget,
    pkt: RecallPacket,
    latency_us: u64,
) -> ArmCasePrediction {
    let mut seen_rank = BTreeSet::new();
    let mut ranked_session_ids = Vec::new();
    for c in &pkt.ranked_candidates {
        let sid = normalize_session_id(&c.key.local_id);
        if seen_rank.insert(sid.clone()) {
            ranked_session_ids.push(sid);
        }
    }
    let mut seen_deliv = BTreeSet::new();
    let mut delivered_session_ids = Vec::new();
    let mut block_bytes = Vec::with_capacity(pkt.context_blocks.len());
    let mut block_intervals_count = Vec::with_capacity(pkt.context_blocks.len());
    for b in &pkt.context_blocks {
        block_bytes.push(b.source_excerpt.len());
        block_intervals_count.push(b.intervals.len());
        let sid = normalize_session_id(&b.key.local_id);
        if seen_deliv.insert(sid.clone()) {
            delivered_session_ids.push(sid);
        }
    }
    let plug_used = pkt
        .acquisition_trace
        .iter()
        .any(|t| t.organ == AcquisitionOrgan::NumericalPlug && t.candidate_count > 0);

    ArmCasePrediction {
        question_id: case.question_id.clone(),
        question_type: case.question_type.clone(),
        ranked_session_ids,
        delivered_session_ids,
        latency_us,
        discovered: pkt.stage_metrics.discovered,
        exposed: pkt.stage_metrics.exposed_after_eligibility,
        ranked_count: pkt.stage_metrics.ranked_after_fusion_dedup,
        constructed: pkt.stage_metrics.context_constructed,
        delivered: pkt.stage_metrics.final_delivered,
        rendered_bytes: pkt.rendered_bytes,
        estimated_tokens: pkt.estimated_tokens,
        budget_exhausted: matches!(
            pkt.completeness,
            orraea_recall::RecallCompleteness::PartialBudgetExhausted
        ),
        plug_used,
        max_items_budget: budget.max_items,
        block_bytes,
        block_intervals_count,
    }
}

fn score_arm(
    arm_id: &str,
    description: &str,
    preds: &[ArmCasePrediction],
    gold: &HashMap<&str, &GoldCase>,
) -> ArmAggregateMetrics {
    let mut answerable = 0usize;
    let mut abstention = 0usize;
    let mut h1 = 0usize;
    let mut h3 = 0usize;
    let mut h5 = 0usize;
    let mut h10 = 0usize;
    let mut mrr_sum = 0.0f64;
    let mut all5 = 0usize;
    let mut all10 = 0usize;
    let mut deliv_hit = 0usize;
    let mut deliv_all = 0usize;

    let mut discovered_sum = 0usize;
    let mut exposed_sum = 0usize;
    let mut ranked_sum = 0usize;
    let mut constructed_sum = 0usize;
    let mut deliv_blocks_sum = 0usize;
    let mut bytes_sum = 0usize;
    let mut tokens_sum = 0usize;
    let mut budget_ex_count = 0usize;
    let mut plug_active_count = 0usize;
    let mut loss_acc = DeliveryLossBreakdown::default();
    let mut dropped_rank_sum = 0usize;
    let mut loss_block_bytes_sum = 0usize;
    let mut loss_block_count = 0usize;
    let mut lats: Vec<u64> = Vec::with_capacity(preds.len());

    #[derive(Default)]
    struct CatAcc {
        n: usize,
        h1: usize,
        h5: usize,
        h10: usize,
        mrr: f64,
        all10: usize,
    }
    let mut cats: BTreeMap<String, CatAcc> = BTreeMap::new();

    for p in preds {
        lats.push(p.latency_us);
        discovered_sum += p.discovered;
        exposed_sum += p.exposed;
        ranked_sum += p.ranked_count;
        constructed_sum += p.constructed;
        deliv_blocks_sum += p.delivered;
        bytes_sum += p.rendered_bytes;
        tokens_sum += p.estimated_tokens;
        if p.budget_exhausted {
            budget_ex_count += 1;
        }
        if p.plug_used {
            plug_active_count += 1;
        }
        let Some(g) = gold.get(p.question_id.as_str()) else {
            continue;
        };
        if g.answer_session_ids.is_empty() || p.question_id.ends_with("_abs") {
            abstention += 1;
            continue;
        }
        answerable += 1;
        let gold_set: BTreeSet<&str> = g.answer_session_ids.iter().map(String::as_str).collect();
        let top1 = p.ranked_session_ids.iter().take(1).any(|id| gold_set.contains(id.as_str()));
        let top3 = p.ranked_session_ids.iter().take(3).any(|id| gold_set.contains(id.as_str()));
        let top5 = p.ranked_session_ids.iter().take(5).any(|id| gold_set.contains(id.as_str()));
        let top10 = p.ranked_session_ids.iter().take(10).any(|id| gold_set.contains(id.as_str()));
        let rr = p
            .ranked_session_ids
            .iter()
            .position(|id| gold_set.contains(id.as_str()))
            .map_or(0.0, |pos| 1.0 / ((pos + 1) as f64));
        let top5_set: BTreeSet<&str> = p.ranked_session_ids.iter().take(5).map(String::as_str).collect();
        let top10_set: BTreeSet<&str> = p.ranked_session_ids.iter().take(10).map(String::as_str).collect();
        let supp5 = gold_set.iter().all(|gid| top5_set.contains(gid));
        let supp10 = gold_set.iter().all(|gid| top10_set.contains(gid));
        let dset: BTreeSet<&str> = p.delivered_session_ids.iter().map(String::as_str).collect();
        let d_hit = p.delivered_session_ids.iter().any(|id| gold_set.contains(id.as_str()));
        let d_all = gold_set.iter().all(|gid| dset.contains(gid));

        if top1 {
            h1 += 1;
        }
        if top3 {
            h3 += 1;
        }
        if top5 {
            h5 += 1;
        }
        if top10 {
            h10 += 1;
        }
        mrr_sum += rr;
        if supp5 {
            all5 += 1;
        }
        if supp10 {
            all10 += 1;
        }
        if d_hit {
            deliv_hit += 1;
            if top10 {
                loss_acc.acquired_hit_at_10 += 1;
                loss_acc.delivered_hit += 1;
            }
        } else if top10 {
            loss_acc.acquired_hit_at_10 += 1;
            loss_acc.lost_after_hit_at_10 += 1;
            let best_rank = p
                .ranked_session_ids
                .iter()
                .position(|id| gold_set.contains(id.as_str()))
                .map_or(11, |pos| pos + 1);
            dropped_rank_sum += best_rank;
            loss_block_bytes_sum += p.block_bytes.iter().sum::<usize>();
            loss_block_count += p.block_bytes.len();
            if p.delivered < p.max_items_budget && best_rank <= p.max_items_budget {
                loss_acc.lost_due_to_byte_or_token_budget += 1;
            } else if p.delivered >= p.max_items_budget && best_rank > p.max_items_budget {
                loss_acc.lost_due_to_max_items_cap += 1;
            } else if p.delivered < best_rank && p.budget_exhausted {
                loss_acc.lost_due_to_byte_or_token_budget += 1;
            } else {
                loss_acc.lost_due_to_other_or_redundant += 1;
            }
        }
        if d_all {
            deliv_all += 1;
        }

        let c = cats.entry(p.question_type.clone()).or_default();
        c.n += 1;
        if top1 {
            c.h1 += 1;
        }
        if top5 {
            c.h5 += 1;
        }
        if top10 {
            c.h10 += 1;
        }
        c.mrr += rr;
        if supp10 {
            c.all10 += 1;
        }
    }

    let den = answerable.max(1) as f64;
    let total_den = preds.len().max(1) as f64;
    lats.sort_unstable();
    let p50 = lats.get(lats.len() / 2).copied().unwrap_or(0);
    let p95 = lats.get((lats.len() * 95) / 100).copied().unwrap_or(0);
    let mean_us = lats.iter().sum::<u64>() as f64 / total_den;

    let by_question_type = cats
        .into_iter()
        .map(|(k, v)| {
            let d = v.n.max(1) as f64;
            (
                k,
                CategoryMetrics {
                    count: v.n,
                    hit_at_1: v.h1 as f64 / d,
                    hit_at_5: v.h5 as f64 / d,
                    hit_at_10: v.h10 as f64 / d,
                    mrr: v.mrr / d,
                    all_supporting_at_10: v.all10 as f64 / d,
                },
            )
        })
        .collect();

    loss_acc.mean_first_dropped_rank = if loss_acc.lost_after_hit_at_10 > 0 {
        dropped_rank_sum as f64 / loss_acc.lost_after_hit_at_10 as f64
    } else {
        0.0
    };
    loss_acc.mean_block_bytes_on_losses = if loss_block_count > 0 {
        loss_block_bytes_sum as f64 / loss_block_count as f64
    } else {
        0.0
    };

    ArmAggregateMetrics {
        arm_id: arm_id.into(),
        description: description.into(),
        total_questions: preds.len(),
        answerable_questions: answerable,
        abstention_questions: abstention,
        hit_at_1: h1 as f64 / den,
        hit_at_3: h3 as f64 / den,
        hit_at_5: h5 as f64 / den,
        hit_at_10: h10 as f64 / den,
        mrr: mrr_sum / den,
        all_supporting_at_5: all5 as f64 / den,
        all_supporting_at_10: all10 as f64 / den,
        delivered_hit_at_budget: deliv_hit as f64 / den,
        delivered_all_supporting_at_budget: deliv_all as f64 / den,
        mean_discovered: discovered_sum as f64 / total_den,
        mean_exposed: exposed_sum as f64 / total_den,
        mean_ranked: ranked_sum as f64 / total_den,
        mean_constructed: constructed_sum as f64 / total_den,
        mean_delivered_blocks: deliv_blocks_sum as f64 / total_den,
        mean_rendered_bytes: bytes_sum as f64 / total_den,
        mean_estimated_tokens: tokens_sum as f64 / total_den,
        budget_exhausted_rate: budget_ex_count as f64 / total_den,
        plug_active_rate: plug_active_count as f64 / total_den,
        delivery_loss: loss_acc,
        query_p50_us: p50,
        query_p95_us: p95,
        query_mean_us: mean_us,
        by_question_type,
    }
}
