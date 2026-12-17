use alpine_ettin_ae01::capsule::{
    hex_decode_32, hex_encode, verify_and_extract_sections,
};
use alpine_ettin_ae01::exact_s0::{ExactS0Machine, S0Config, CAPSULE_SCHEMA_ID};
use alpine_ettin_ae01::generator::generate_all_populations;
use alpine_ettin_ae01::world::Episode;
use serde::Serialize;
use std::collections::{BTreeMap, HashSet};
use std::env;
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::process;
use std::time::Instant;

const DEFAULT_WORKSPACE: &str =
    r"C:\code land\clean-rust\experiments\alpine-ettin-ae-01-summit-and-descent-v01";
const DEFAULT_BANK: &str = r"D:\Kinetic-Kammi\Research-Banks\AE-01";

#[derive(Debug, Serialize)]
struct EvalS0Report {
    schema: String,
    split_path: String,
    total_episodes: usize,
    exact_world_set_match_count: usize,
    exact_world_set_match_rate: f64,
    map1_match_count: usize,
    map1_match_rate: f64,
    relational_total: usize,
    relational_correct: usize,
    relational_accuracy: f64,
    identifiable_total: usize,
    identifiable_exact_match: usize,
    identifiable_accuracy: f64,
    underidentified_total: usize,
    underidentified_abstained: usize,
    abstain_recall_on_non_identifiable: f64,
    false_abstention_on_identifiable: usize,
    total_ms: f64,
    mean_latency_us: f64,
    p50_latency_us: f64,
    p95_latency_us: f64,
    p99_latency_us: f64,
    mean_candidates_examined: f64,
    max_candidates_examined: usize,
    mean_distinct_denotations: f64,
    unresolved_budget_hits: usize,
    by_level: BTreeMap<String, LevelMetrics>,
}

#[derive(Debug, Default, Serialize)]
struct LevelMetrics {
    total: usize,
    exact_set_match: usize,
    map1_match: usize,
    exact_rate: f64,
    map1_rate: f64,
    mean_latency_us: f64,
    #[serde(skip)]
    sum_us: f64,
}

fn percentile(sorted: &[f64], p: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let idx = ((sorted.len() as f64 - 1.0) * p).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn check_confirm_custody_block(split_path: &Path, workspace: &Path, allow_confirm: bool) -> Result<(), String> {
    let lower = split_path.to_string_lossy().to_ascii_lowercase();
    if lower.contains("confirm_custody") || lower.contains("ae_confirm") {
        if !allow_confirm {
            return Err("CUSTODY BLOCK: cannot evaluate AE-CONFIRM prior to precommitment & specimen freeze".into());
        }
        let precommit = workspace.join("manifests").join("STATISTICAL-PRECOMMITMENT.json");
        let freeze = workspace.join("manifests").join("SPECIMEN-FREEZE-MANIFEST.json");
        if !precommit.exists() || !freeze.exists() {
            return Err("CUSTODY BLOCK: STATISTICAL-PRECOMMITMENT.json and SPECIMEN-FREEZE-MANIFEST.json must both exist".into());
        }
    }
    Ok(())
}

fn run_eval_s0(split_path: &Path, out_path: &Path, workspace: &Path, allow_confirm: bool) -> Result<(), String> {
    check_confirm_custody_block(split_path, workspace, allow_confirm)?;

    let file = File::open(split_path).map_err(|e| format!("failed to open {}: {e}", split_path.display()))?;
    let reader = BufReader::new(file);

    let mut total = 0usize;
    let mut exact_match = 0usize;
    let mut map1_match = 0usize;
    let mut rel_total = 0usize;
    let mut rel_correct = 0usize;
    let mut ident_total = 0usize;
    let mut ident_match = 0usize;
    let mut non_ident_total = 0usize;
    let mut non_ident_abstained = 0usize;
    let mut false_abstains = 0usize;

    let mut latencies_us = Vec::new();
    let mut sum_cand = 0usize;
    let mut max_cand = 0usize;
    let mut sum_distinct = 0usize;
    let mut budget_hits = 0usize;
    let mut by_level: BTreeMap<String, LevelMetrics> = BTreeMap::new();

    let t_all = Instant::now();
    let mut machine = ExactS0Machine::instantiate(S0Config {
        max_composite_len: 8,
        search_cap: 100_000,
        eps_noise: 0.0,
        allow_composite_search: true,
    });

    for (line_no, line_res) in reader.lines().enumerate() {
        let line = line_res.map_err(|e| format!("read error at line {}: {e}", line_no + 1))?;
        if line.trim().is_empty() {
            continue;
        }
        let ep: Episode = serde_json::from_str(&line)
            .map_err(|e| format!("JSON error at line {}: {e}", line_no + 1))?;

        let t0 = Instant::now();
        machine.observe_with_noise(
            ep.containers_meta.clone(),
            ep.nonce_verbs.clone(),
            ep.eps_noise,
        );
        let mut delivered = HashSet::new();
        for ev in &ep.support_events {
            let _ = machine.acquire(ev).map_err(|e| e.to_string())?;
            for fb in &ep.feedback_events {
                if fb.deliver_after_seq <= ev.seq_idx && delivered.insert(fb.event_id.clone()) {
                    let _ = machine
                        .deliver_feedback(&fb.event_id, fb.final_obs.clone())
                        .map_err(|e| e.to_string())?;
                }
            }
        }
        for fb in &ep.feedback_events {
            if delivered.insert(fb.event_id.clone()) {
                let _ = machine
                    .deliver_feedback(&fb.event_id, fb.final_obs.clone())
                    .map_err(|e| e.to_string())?;
            }
        }
        let pred = machine.execute(&ep.query).map_err(|e| e.to_string())?;
        let elapsed_us = t0.elapsed().as_secs_f64() * 1e6;

        total += 1;
        latencies_us.push(elapsed_us);
        sum_cand += pred.candidates_examined;
        max_cand = max_cand.max(pred.candidates_examined);
        sum_distinct += pred.distinct_denotations;
        if pred.unresolved_budget_hit {
            budget_hits += 1;
        }

        let is_exact = pred.expected_world_states == ep.evaluator_only.expected_world_states;
        if is_exact {
            exact_match += 1;
        }

        let top1 = pred
            .world_distribution
            .iter()
            .max_by(|a, b| a.1.total_cmp(&b.1))
            .map(|(w, _)| w);
        let is_map1 = match top1 {
            Some(w) => ep.evaluator_only.expected_world_states.contains(w),
            None => ep.evaluator_only.expected_world_states.is_empty(),
        };
        if is_map1 {
            map1_match += 1;
        }

        if let Some(exp_rel) = ep.evaluator_only.expected_relational_label {
            rel_total += 1;
            if pred.relational_label == Some(exp_rel) {
                rel_correct += 1;
            }
        }

        if ep.evaluator_only.is_identifiable {
            ident_total += 1;
            if is_map1 {
                ident_match += 1;
            }
            if pred.abstained {
                false_abstains += 1;
            }
        } else {
            non_ident_total += 1;
            if pred.abstained {
                non_ident_abstained += 1;
            }
        }

        let lm = by_level.entry(ep.level.clone()).or_default();
        lm.total += 1;
        if is_exact {
            lm.exact_set_match += 1;
        }
        if is_map1 {
            lm.map1_match += 1;
        }
        lm.sum_us += elapsed_us;
    }

    let total_ms = t_all.elapsed().as_secs_f64() * 1e3;
    latencies_us.sort_by(|a, b| a.total_cmp(b));
    let mean_us = if total > 0 {
        latencies_us.iter().sum::<f64>() / (total as f64)
    } else {
        0.0
    };

    for lm in by_level.values_mut() {
        if lm.total > 0 {
            lm.exact_rate = lm.exact_set_match as f64 / lm.total as f64;
            lm.map1_rate = lm.map1_match as f64 / lm.total as f64;
            lm.mean_latency_us = lm.sum_us / lm.total as f64;
        }
    }

    let report = EvalS0Report {
        schema: "alpine_ettin.eval_s0_report/1".to_string(),
        split_path: split_path.to_string_lossy().to_string(),
        total_episodes: total,
        exact_world_set_match_count: exact_match,
        exact_world_set_match_rate: if total > 0 { exact_match as f64 / total as f64 } else { 0.0 },
        map1_match_count: map1_match,
        map1_match_rate: if total > 0 { map1_match as f64 / total as f64 } else { 0.0 },
        relational_total: rel_total,
        relational_correct: rel_correct,
        relational_accuracy: if rel_total > 0 { rel_correct as f64 / rel_total as f64 } else { 1.0 },
        identifiable_total: ident_total,
        identifiable_exact_match: ident_match,
        identifiable_accuracy: if ident_total > 0 { ident_match as f64 / ident_total as f64 } else { 1.0 },
        underidentified_total: non_ident_total,
        underidentified_abstained: non_ident_abstained,
        abstain_recall_on_non_identifiable: if non_ident_total > 0 {
            non_ident_abstained as f64 / non_ident_total as f64
        } else {
            1.0
        },
        false_abstention_on_identifiable: false_abstains,
        total_ms,
        mean_latency_us: mean_us,
        p50_latency_us: percentile(&latencies_us, 0.50),
        p95_latency_us: percentile(&latencies_us, 0.95),
        p99_latency_us: percentile(&latencies_us, 0.99),
        mean_candidates_examined: if total > 0 { sum_cand as f64 / total as f64 } else { 0.0 },
        max_candidates_examined: max_cand,
        mean_distinct_denotations: if total > 0 { sum_distinct as f64 / total as f64 } else { 0.0 },
        unresolved_budget_hits: budget_hits,
        by_level,
    };

    if let Some(parent) = out_path.parent() {
        fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let json = serde_json::to_string_pretty(&report).map_err(|e| e.to_string())?;
    fs::write(out_path, &json).map_err(|e| e.to_string())?;
    println!("{json}");
    Ok(())
}

fn flag_val<'a>(args: &'a [String], flag: &str) -> Option<&'a str> {
    args.windows(2)
        .find(|w| w[0] == flag)
        .map(|w| w[1].as_str())
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() < 2 {
        eprintln!(
            "Usage:\n  ae01_cli generate-all [--workspace <dir>] [--bank <dir>]\n  ae01_cli eval-s0 --split <jsonl> --out <json>\n  ae01_cli verify-capsule --capsule <bin> --hmac-hex <hex> --expected-sha <hex> [--parent-gen <gen>]\n  ae01_cli eval-capsule-s0 --capsule <bin> --hmac-hex <hex> --episode <json> [--parent-gen <gen>]"
        );
        process::exit(2);
    }

    let cmd = args[1].as_str();
    let res: Result<(), String> = match cmd {
        "generate-all" => {
            let ws = PathBuf::from(flag_val(&args, "--workspace").unwrap_or(DEFAULT_WORKSPACE));
            let bank = PathBuf::from(flag_val(&args, "--bank").unwrap_or(DEFAULT_BANK));
            match generate_all_populations(&ws, &bank) {
                Ok(m) => {
                    println!("{}", serde_json::to_string_pretty(&m).unwrap());
                    Ok(())
                }
                Err(e) => Err(e),
            }
        }
        "eval-s0" => {
            let split = flag_val(&args, "--split").ok_or("missing --split").map(PathBuf::from);
            let out = flag_val(&args, "--out").ok_or("missing --out").map(PathBuf::from);
            let ws = PathBuf::from(flag_val(&args, "--workspace").unwrap_or(DEFAULT_WORKSPACE));
            let allow_confirm = args.iter().any(|a| a == "--allow-confirm");
            match (split, out) {
                (Ok(s), Ok(o)) => run_eval_s0(&s, &o, &ws, allow_confirm),
                (Err(e), _) | (_, Err(e)) => Err(e.into()),
            }
        }
        "verify-capsule" => {
            (|| -> Result<(), String> {
                let cap_path = flag_val(&args, "--capsule").ok_or("missing --capsule")?;
                let hmac_hex = flag_val(&args, "--hmac-hex").ok_or("missing --hmac-hex")?;
                let exp_sha = flag_val(&args, "--expected-sha").ok_or("missing --expected-sha")?;
                let parent_gen = flag_val(&args, "--parent-gen").unwrap_or("gen0");
                let schema_id = flag_val(&args, "--schema-id").unwrap_or(CAPSULE_SCHEMA_ID);
                let key = hex_decode_32(hmac_hex)?;
                let bytes = fs::read(cap_path).map_err(|e| e.to_string())?;
                let verified =
                    verify_and_extract_sections(&bytes, &key, parent_gen, schema_id)
                        .map_err(|e| e.to_string())?;
                let actual_sha = hex_encode(&verified.payload_sha256);
                if actual_sha != exp_sha.to_ascii_lowercase() {
                    return Err(format!(
                        "SHA mismatch: expected {exp_sha}, got {actual_sha}"
                    ));
                }
                let out = serde_json::json!({
                    "verified": true,
                    "payload_sha256": actual_sha,
                    "header": verified.header,
                    "authority": verified.authority,
                });
                println!("{}", serde_json::to_string_pretty(&out).unwrap());
                Ok(())
            })()
        }
        "eval-capsule-s0" => {
            (|| -> Result<(), String> {
                let cap_path = flag_val(&args, "--capsule").ok_or("missing --capsule")?;
                let hmac_hex = flag_val(&args, "--hmac-hex").ok_or("missing --hmac-hex")?;
                let ep_path = flag_val(&args, "--episode").ok_or("missing --episode")?;
                let parent_gen = flag_val(&args, "--parent-gen").unwrap_or("gen0");
                let key = hex_decode_32(hmac_hex)?;
                let cap_bytes = fs::read(cap_path).map_err(|e| e.to_string())?;
                let ep_json = fs::read_to_string(ep_path).map_err(|e| e.to_string())?;
                let ep: Episode = serde_json::from_str(&ep_json).map_err(|e| e.to_string())?;

                let mut machine = ExactS0Machine::instantiate(S0Config::default());
                machine
                    .restore_capsule(&cap_bytes, &key, parent_gen)
                    .map_err(|e| e.to_string())?;
                for ev in &ep.support_events {
                    let _ = machine.resume_acquisition(ev).map_err(|e| e.to_string())?;
                }
                for fb in &ep.feedback_events {
                    let _ = machine.deliver_feedback(&fb.event_id, fb.final_obs.clone());
                }
                let pred = machine.execute(&ep.query).map_err(|e| e.to_string())?;
                println!("{}", serde_json::to_string_pretty(&pred).unwrap());
                Ok(())
            })()
        }
        other => Err(format!("unknown subcommand `{other}`")),
    };

    if let Err(e) = res {
        eprintln!("ERROR: {e}");
        process::exit(1);
    }
}
