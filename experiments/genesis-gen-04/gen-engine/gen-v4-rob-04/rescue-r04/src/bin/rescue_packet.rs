//! Builds the versioned V02 development packet for the RG01 native census.
//!
//! Passage construction: deterministic, non-overlapping windows of 256 QPS tokens (stride 256,
//! zero overlap, final remainder retained). Token boundaries come from the frozen QPS tokenizer
//! semantics (`gen_engine::pack_eval::tokenize_qps_exact`); a span-returning mirror is verified
//! token-by-token against it before any window is cut. Windows partition the source bytes exactly:
//! window k runs from the start of its first token (window 0 from byte 0) to the start of the next
//! window's first token (the last window to end of text), so punctuation and whitespace are kept
//! and reconstruction by concatenation is exact.
//!
//! Development partition only. Reads the dev roots' text by manifest path. Needs and query files
//! are mixed-partition JSON read at freeze time; only development rows are processed and written.
//! No audit text is read. The V01 paragraph packet is not modified.
//!
//! Usage: census_packet_v02 <b1_dir> <out_dir>

use std::fs;
use std::path::PathBuf;

use anyhow::{bail, ensure, Context, Result};
use gen_engine::pack_eval::tokenize_qps_exact;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

// ROB-04R: window size is a run argument (zero overlap, stride = window). 256 reproduces RG01 V02.
static WINDOW_TOKENS_V: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(256);
fn win_tokens() -> usize {
    WINDOW_TOKENS_V.load(std::sync::atomic::Ordering::SeqCst)
}
const BYTE_BUDGET: usize = 32_768;

fn sha_hex(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    format!("{:x}", h.finalize())
}

/// Span-returning mirror of `tokenize_qps_exact`: a token is a maximal run of
/// `char::is_alphanumeric() || '_'`. Returns (start_byte, end_byte, lowercased token).
fn token_spans(text: &str) -> Vec<(usize, usize, String)> {
    let mut out = Vec::new();
    let mut cur: Option<(usize, String)> = None;
    for (i, ch) in text.char_indices() {
        if ch.is_alphanumeric() || ch == '_' {
            match cur.as_mut() {
                Some((_, t)) => t.extend(ch.to_lowercase()),
                None => {
                    let mut t = String::new();
                    t.extend(ch.to_lowercase());
                    cur = Some((i, t));
                }
            }
        } else if let Some((s, t)) = cur.take() {
            out.push((s, i, t));
        }
    }
    if let Some((s, t)) = cur.take() {
        out.push((s, text.len(), t));
    }
    out
}

struct Window {
    index: usize,
    token_start: usize,
    token_end: usize,
    byte_start: usize,
    byte_end: usize,
}

fn windows_for(text: &str, spans: &[(usize, usize, String)]) -> Vec<Window> {
    let n = spans.len();
    let mut out = Vec::new();
    let mut tok = 0usize;
    let wt = win_tokens();
    while tok < n {
        let end_tok = (tok + wt).min(n);
        let byte_start = if tok == 0 { 0 } else { spans[tok].0 };
        let byte_end = if end_tok == n { text.len() } else { spans[end_tok].0 };
        out.push(Window {
            index: out.len(),
            token_start: tok,
            token_end: end_tok,
            byte_start,
            byte_end,
        });
        tok += wt;
    }
    out
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    if args.len() != 3 && args.len() != 4 {
        bail!("usage: rescue_packet <b1_dir> <out_dir> [window_tokens=256]");
    }
    if args.len() == 4 {
        let wt: usize = args[3].parse().context("window_tokens")?;
        ensure!(wt >= 1, "window_tokens must be >= 1");
        WINDOW_TOKENS_V.store(wt, std::sync::atomic::Ordering::SeqCst);
    }
    let b1 = PathBuf::from(&args[1]);
    let out_dir = PathBuf::from(&args[2]);
    fs::create_dir_all(&out_dir)?;
    let mut problems: Vec<String> = Vec::new();
    let mut files_read: Vec<String> = Vec::new();

    // Source manifest: development roots only.
    let src_path = b1.join("manifests/B1_SOURCE_MANIFEST_V01.json");
    files_read.push("manifests/B1_SOURCE_MANIFEST_V01.json".into());
    let src: Value = serde_json::from_slice(&fs::read(&src_path)?)?;
    let dev_roots: Vec<&Value> = src["roots"]
        .as_array()
        .context("roots")?
        .iter()
        .filter(|r| r["partition"] == "development")
        .collect();
    if dev_roots.len() != 12 {
        problems.push(format!("development root count {} != 12", dev_roots.len()));
    }

    let mut root_packets: Vec<Value> = Vec::new();
    let mut root_stats: Vec<Value> = Vec::new();
    let mut max_token_bytes = 0usize;
    let mut oversize_windows: Vec<Value> = Vec::new();
    let mut total_windows = 0usize;
    let mut tokenizer_checked = 0usize;
    let mut reconstruction_ok = true;
    let mut coverage_ok = true;
    let mut text_by_root: std::collections::BTreeMap<String, String> = Default::default();

    for r in &dev_roots {
        let rid = r["root_id"].as_str().context("root_id")?.to_string();
        let rel = r["text_file"].as_str().context("text_file")?;
        let bytes = fs::read(b1.join(rel)).with_context(|| format!("read {rel}"))?;
        files_read.push(rel.to_string());
        let source_sha = sha_hex(&bytes);
        if source_sha != r["text_sha256"].as_str().unwrap_or("") {
            problems.push(format!("text hash mismatch {rid}: {source_sha}"));
        }
        let text = String::from_utf8(bytes).with_context(|| format!("utf8 {rid}"))?;

        // Tokenizer parity: mirror spans must equal tokenize_qps_exact token strings, in order.
        let spans = token_spans(&text);
        let reference = tokenize_qps_exact(&text);
        ensure!(
            spans.len() == reference.len(),
            "tokenizer count mismatch {rid}: {} vs {}",
            spans.len(),
            reference.len()
        );
        for (a, b) in spans.iter().zip(reference.iter()) {
            if a.2 != b.token {
                problems.push(format!("tokenizer mismatch {rid}"));
                break;
            }
            tokenizer_checked += 1;
            max_token_bytes = max_token_bytes.max(text[a.0..a.1].len());
        }

        let wins = windows_for(&text, &spans);
        total_windows += wins.len();

        // Coverage: windows are contiguous, start at 0, end at len; reconstruction by concatenation.
        let mut rebuilt = String::with_capacity(text.len());
        let mut expect_start = 0usize;
        let mut windows_json = Vec::new();
        let mut lens_tok = Vec::new();
        let mut lens_bytes = Vec::new();
        for w in &wins {
            if w.byte_start != expect_start {
                coverage_ok = false;
            }
            expect_start = w.byte_end;
            let slice = &text[w.byte_start..w.byte_end];
            rebuilt.push_str(slice);
            let tcount = w.token_end - w.token_start;
            let blen = slice.len();
            lens_tok.push(tcount);
            lens_bytes.push(blen);
            let pid = format!("{}#w{:04}", rid, w.index);
            if blen > BYTE_BUDGET {
                oversize_windows.push(json!({"passage_id": pid, "bytes": blen, "budget": BYTE_BUDGET}));
            }
            windows_json.push(json!({
                "passage_id": pid,
                "window_index": w.index,
                "token_start": w.token_start,
                "token_end_exclusive": w.token_end,
                "token_count": tcount,
                "byte_start": w.byte_start,
                "byte_end": w.byte_end,
                "byte_len": blen,
                "text_sha256": sha_hex(slice.as_bytes()),
                "text": slice,
            }));
        }
        if coverage_ok && expect_start != text.len() {
            coverage_ok = false;
        }
        if rebuilt != text {
            reconstruction_ok = false;
        }
        let tmin = *lens_tok.iter().min().unwrap_or(&0);
        let tmax = *lens_tok.iter().max().unwrap_or(&0);
        let bmin = *lens_bytes.iter().min().unwrap_or(&0);
        let bmax = *lens_bytes.iter().max().unwrap_or(&0);
        let remainder_tokens = lens_tok.last().copied().unwrap_or(0);
        root_stats.push(json!({
            "root_id": rid,
            "source_bytes": text.len(),
            "source_tokens": spans.len(),
            "windows": wins.len(),
            "full_windows": lens_tok.iter().filter(|&&t| t == win_tokens()).count(),
            "remainder_tokens": remainder_tokens,
            "tokens_min": tmin,
            "tokens_max": tmax,
            "bytes_min": bmin,
            "bytes_max": bmax,
            "bytes_mean": lens_bytes.iter().sum::<usize>() as f64 / lens_bytes.len().max(1) as f64,
        }));
        root_packets.push(json!({
            "root_id": rid,
            "territory": r["territory"],
            "url": r["url"],
            "raw_sha256": r["raw_sha256"],
            "text_file": rel,
            "source_text_sha256": source_sha,
            "source_text_bytes": text.len(),
            "windows": windows_json,
        }));
        text_by_root.insert(rid, text);
    }

    // Needs and formulations: development rows only. Evaluator material is written separately.
    let mut needs_out: Vec<Value> = Vec::new();
    let mut eval_out: Vec<Value> = Vec::new();
    for t in ["T1", "T2", "T3", "T4"] {
        let rel = format!("needs/needs_{t}_v01.json");
        let f: Value = serde_json::from_slice(&fs::read(b1.join(&rel))?)?;
        files_read.push(rel.clone());
        for n in f["needs"].as_array().context("needs")? {
            if n["partition"] != "development" {
                continue;
            }
            let rid = n["root"].as_str().unwrap_or("").to_string();
            let quotes: Vec<String> = n["evidence_quotes"]
                .as_array()
                .map(|a| a.iter().filter_map(|q| q.as_str().map(|s| s.to_string())).collect())
                .unwrap_or_default();
            let mut spans_json = Vec::new();
            let text = text_by_root.get(&rid);
            for q in &quotes {
                let entry = match text.and_then(|tx| tx.find(q.as_str()).map(|s| (tx, s))) {
                    Some((tx, s)) => {
                        let e = s + q.len();
                        let occ = tx.matches(q.as_str()).count();
                        let wins = root_packets
                            .iter()
                            .find(|rp| rp["root_id"] == rid)
                            .map(|rp| rp["windows"].as_array().cloned().unwrap_or_default())
                            .unwrap_or_default();
                        let hit: Vec<String> = wins
                            .iter()
                            .filter(|w| {
                                let bs = w["byte_start"].as_u64().unwrap_or(0) as usize;
                                let be = w["byte_end"].as_u64().unwrap_or(0) as usize;
                                bs < e && be > s
                            })
                            .map(|w| w["passage_id"].as_str().unwrap_or("").to_string())
                            .collect();
                        json!({
                            "quote_located": true,
                            "occurrences": occ,
                            "byte_start": s,
                            "byte_end": e,
                            "windows": hit,
                            "multi_window": hit.len() > 1,
                        })
                    }
                    None => {
                        problems.push(format!("evidence quote not located exactly: {} / {}", n["need_id"], q.chars().take(40).collect::<String>()));
                        json!({"quote_located": false})
                    }
                };
                spans_json.push(json!({"quote": q, "mapping": entry}));
            }
            needs_out.push(json!({
                "need_id": n["need_id"],
                "root": rid,
                "need": n["need"],
            }));
            eval_out.push(json!({
                "need_id": n["need_id"],
                "root": rid,
                "category": n["category"],
                "need": n["need"],
                "obligation": n["obligation"],
                "expected": n["expected"],
                "evidence_quotes": quotes,
                "evidence_coordinates_v02": spans_json,
            }));
        }
    }
    ensure!(needs_out.len() == 48, "development need count {} != 48", needs_out.len());

    let mut forms: Vec<Value> = Vec::new();
    let qm: Value = serde_json::from_slice(&fs::read(b1.join("manifests/B1_QUERY_MANIFEST_V01.json"))?)?;
    files_read.push("manifests/B1_QUERY_MANIFEST_V01.json".into());
    for q in qm["queries"].as_array().context("queries")? {
        if q["partition"] != "development" {
            continue;
        }
        forms.push(json!({
            "need_id": q["need_id"],
            "root": q["root"],
            "formulation": q["formulation"],
            "text": q["text"],
        }));
    }
    ensure!(forms.len() == 96, "development formulation count {} != 96", forms.len());

    let runtime = json!({
        "packet": "CENSUS_RUNTIME_DEV_V02",
        "scope": "development partition only; no expected outcomes; no audit material",
        "segmentation": {
            "rule": "fixed QPS-token windows",
            "window_tokens": win_tokens(),
            "stride_tokens": win_tokens(),
            "overlap_tokens": 0,
            "remainder": "retained as final window",
            "byte_coordinates": "UTF-8 byte offsets; windows partition the source bytes exactly",
            "tokenizer": "gen_engine::pack_eval::tokenize_qps_exact semantics (verified token-by-token)",
        },
        "roots": root_packets,
        "formulations": forms,
        "needs_text_only": needs_out,
    });
    let evaluator = json!({
        "packet": "CENSUS_EVALUATOR_DEV_V02",
        "scope": "development partition only; evaluator-only; never in runtime inputs",
        "obligations_unchanged_from": "CENSUS_EVALUATOR_DEV_V01 (identical need, category, obligation, expected, evidence_quotes)",
        "needs": eval_out,
    });

    let rt_bytes = serde_json::to_vec_pretty(&runtime)?;
    let ev_bytes = serde_json::to_vec_pretty(&evaluator)?;
    fs::write(out_dir.join("census_runtime_dev_v02.json"), &rt_bytes)?;
    fs::write(out_dir.join("census_evaluator_dev_v02.json"), &ev_bytes)?;

    let manifest = json!({
        "packet_manifest": "CENSUS_PACKET_MANIFEST_DEV_V02",
        "status": if problems.is_empty() && reconstruction_ok && coverage_ok && oversize_windows.is_empty() { "FROZEN" } else { "FROZEN_WITH_FLAGS" },
        "scope": "development partition only",
        "counts": {
            "dev_roots": root_packets.len(),
            "dev_needs": 48,
            "dev_formulations": 96,
            "windows_total": total_windows,
        },
        "checks": {
            "tokenizer_tokens_checked": tokenizer_checked,
            "tokenizer_mirror_vs_tokenize_qps_exact": problems.iter().all(|p| !p.starts_with("tokenizer")),
            "coverage_contiguous_0_to_len": coverage_ok,
            "reconstruction_concat_equals_source": reconstruction_ok,
            "max_token_bytes": max_token_bytes,
            "windows_exceeding_byte_budget": oversize_windows,
            "byte_budget": BYTE_BUDGET,
        },
        "per_root": root_stats,
        "evidence_mapping": "exact byte search of evidence_quotes in source text; multi-window spans recorded in evaluator packet",
        "inputs_read": files_read,
        "outputs": {
            "census_runtime_dev_v02.json": sha_hex(&rt_bytes),
            "census_evaluator_dev_v02.json": sha_hex(&ev_bytes),
        },
        "problems": problems,
        "runtime_contains_expected_outcomes": false,
    });
    let man_bytes = serde_json::to_vec_pretty(&manifest)?;
    fs::write(out_dir.join("packet_manifest_dev_v02.json"), &man_bytes)?;
    println!("windows {} tokens_checked {} reconstruction {} coverage {} oversize {} problems {}",
        total_windows, tokenizer_checked, reconstruction_ok, coverage_ok,
        manifest["checks"]["windows_exceeding_byte_budget"].as_array().map(|a| a.len()).unwrap_or(0),
        manifest["problems"].as_array().map(|a| a.len()).unwrap_or(0));
    Ok(())
}
