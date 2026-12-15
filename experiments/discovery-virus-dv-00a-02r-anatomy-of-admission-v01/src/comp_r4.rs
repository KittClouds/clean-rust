//! R4 — Computational Reconciliation & Controlled Vocabulary Cost Isolation.
//!
//! 1. Verifies exact full-path recognition boundary (`A3_LOGISTIC_COMBINED_R05`) including
//!    full `A0` (`r05_lexicon`) + `A1` slot candidates + `reconcile_spans` + `C0..C4` scoring +
//!    provisional output materialization (`3x5x30`, continuous `GetSystemTimes` host CPU).
//! 2. Benchmarks minimal contextual variants (`C2_TOKEN_PAIRS_ONLY`, `C2_COMPLETE`, `C1_PLUS_C2`)
//!    against `FULL_ALL` (`C0..C4`) under matched protocol vs `50 ms` design target.
//! 3. Measures **one identical document** (`shortrun.md` AND `panel_diverse_1x`) under three
//!    vocabulary regimes (`familiar_vocab`, `acquisition_only_vocab`, `empty_vocab`) to isolate
//!    true first-contact lexical/interning cost.

use std::collections::BTreeSet;
use std::process::Command;
use std::time::Instant;

use crate::alex::{Lexicon, ScanStats};
use crate::alloc;
use crate::candidates::{
    build_native_proposer, match_slot_patterns, CandidateSpan, NativeProposer,
};
use crate::corpus_synth::{build_scale_panel, generate_population, ScalePanelKind, SeedBudget};
use crate::discriminators::{
    argmax, build_training_examples, score_margin, train_all_models, TrainedSuite,
};
use crate::features::{build_idf_table, DocContext, LaneMask};
use crate::json::{self, Json};
use crate::matcher_a1::reconcile_spans;
use crate::mem;
use crate::normalize;
use crate::registry::Registry;
use crate::sha256;
use crate::token::{tokenize_canonical_with_policy, SentencePolicy, Vocab};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum R4Arm {
    A1Combined,
    A3C2Pairs,
    A3C2Full,
    A3C1C2,
    A3Full,
    A3CombinedR05,
}

impl R4Arm {
    pub const ALL: [Self; 6] = [
        Self::A1Combined,
        Self::A3C2Pairs,
        Self::A3C2Full,
        Self::A3C1C2,
        Self::A3Full,
        Self::A3CombinedR05,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::A1Combined => "A1_COMBINED_R05",
            Self::A3C2Pairs => "A3_LOGISTIC_C2_PAIRS",
            Self::A3C2Full => "A3_LOGISTIC_C2",
            Self::A3C1C2 => "A3_LOGISTIC_C1_C2",
            Self::A3Full => "A3_LOGISTIC_FULL",
            Self::A3CombinedR05 => "A3_LOGISTIC_COMBINED_R05",
        }
    }

    pub fn parse(s: &str) -> Option<Self> {
        match s {
            "A1_COMBINED_R05" => Some(Self::A1Combined),
            "A3_LOGISTIC_C2_PAIRS" => Some(Self::A3C2Pairs),
            "A3_LOGISTIC_C2" => Some(Self::A3C2Full),
            "A3_LOGISTIC_C1_C2" => Some(Self::A3C1C2),
            "A3_LOGISTIC_FULL" => Some(Self::A3Full),
            "A3_LOGISTIC_COMBINED_R05" => Some(Self::A3CombinedR05),
            _ => None,
        }
    }

    pub fn mask(self) -> LaneMask {
        match self {
            Self::A3C2Pairs => LaneMask::C2_TOKEN_PAIRS,
            Self::A3C2Full => LaneMask::C2,
            Self::A3C1C2 => LaneMask::C1.union(LaneMask::C2),
            Self::A1Combined | Self::A3Full | Self::A3CombinedR05 => LaneMask::ALL,
        }
    }
}

pub fn run_r4_bench_child(
    arm_str: &str,
    wl: &str,
    warmups: usize,
    reps: usize,
    reg_path: &str,
    shortrun_path: &str,
) -> Result<(), String> {
    let arm = R4Arm::parse(arm_str).ok_or_else(|| format!("unknown R4Arm: {arm_str}"))?;
    let reg_text = std::fs::read_to_string(reg_path).map_err(|e| format!("read reg: {e}"))?;
    let reg_sha = sha256::hex(&sha256::digest(reg_text.as_bytes()));
    let registry = Registry::parse(&reg_text, &reg_sha)?;
    let r05_lexicon = Lexicon::build(&registry.entities).map_err(|e| format!("{e}"))?;

    let pop = generate_population(101);
    let proposer = build_native_proposer(&pop, SeedBudget::S32, SentencePolicy::V02Ascii);
    let idf = build_idf_table(
        &proposer.df,
        proposer.vocab.base_len(),
        proposer.total_train_docs,
    );
    let mask = arm.mask();
    let examples = build_training_examples(
        &pop,
        &proposer,
        &idf,
        SeedBudget::S32,
        mask,
        SentencePolicy::V02Ascii,
    );
    let suite = train_all_models(&examples, mask, 101);
    // For R4 we swap `suite.logistic` into `suite.perceptron` slot? Wait — cleanly use `suite.logistic` directly!
    // Replace above helper cleanly by scoring with `suite.logistic`:
    let text = if wl == "shortrun" {
        std::fs::read_to_string(shortrun_path).map_err(|e| format!("shortrun: {e}"))?
    } else {
        build_scale_panel(&pop, ScalePanelKind::Diverse1x)
    };

    for _ in 0..warmups {
        let (_, o, _, _) = run_r4_arm_logistic(arm, &text, &r05_lexicon, &proposer, &idf, &suite);
        std::hint::black_box(o);
    }

    let cpu_before = mem::cpu_times();
    let mut ns = Vec::with_capacity(reps);
    let mut hashes = Vec::with_capacity(reps);
    let mut outputs = 0usize;
    let mut lex_cnt = 0usize;

    for _ in 0..reps {
        let t0 = Instant::now();
        let (h, o, _, l) = run_r4_arm_logistic(arm, &text, &r05_lexicon, &proposer, &idf, &suite);
        ns.push(t0.elapsed().as_nanos() as u64);
        hashes.push(h);
        outputs = o;
        lex_cnt = l;
    }
    let cpu_after = mem::cpu_times();
    let cpu_pct = cpu_before
        .zip(cpu_after)
        .and_then(|(b, a)| mem::cpu_busy_pct(b, a));
    let mem_snap = mem::snapshot();

    println!(
        "{}",
        Json::obj()
            .put("arm", arm.as_str())
            .put("workload", wl)
            .put("bytes", text.len())
            .put("outputs", outputs)
            .put("lexical_hits", lex_cnt)
            .put("cpu_busy_pct", cpu_pct.map_or(Json::Null, Json::Float))
            .put(
                "peak_ws_bytes",
                mem_snap.map_or(Json::Null, |m| Json::UInt(m.peak_working_set_bytes))
            )
            .put("ns", Json::Arr(ns.into_iter().map(Json::UInt).collect()))
            .put(
                "hashes",
                Json::Arr(hashes.into_iter().map(Json::Str).collect())
            )
            .compact()
    );
    Ok(())
}

fn run_r4_arm_logistic(
    arm: R4Arm,
    text: &str,
    r05_lexicon: &Lexicon,
    proposer: &NativeProposer,
    idf: &[f32],
    suite: &TrainedSuite,
) -> (String, usize, usize, usize) {
    let (canon, offsets) = normalize::canonicalize(text);
    let mut a0_stats = ScanStats::default();
    let lex_hits = match arm {
        R4Arm::A1Combined | R4Arm::A3CombinedR05 => {
            r05_lexicon.scan_canonical(text, &canon, &offsets, &mut a0_stats)
        }
        _ => proposer
            .train_lexicon
            .scan_canonical(text, &canon, &offsets, &mut a0_stats),
    };

    let mut vocab = proposer.vocab.fork();
    let (tokens, sentences) = tokenize_canonical_with_policy(
        text,
        &canon,
        &offsets,
        &mut vocab,
        SentencePolicy::V02Ascii,
    );
    let slot_cands = match_slot_patterns(&proposer.pset, &proposer.slot_item_index, &tokens);

    if arm == R4Arm::A1Combined {
        let dummy: Vec<crate::pattern::Candidate> = slot_cands
            .iter()
            .map(|c| crate::pattern::Candidate {
                start_byte: c.start_byte,
                end_byte: c.end_byte,
                sentence_id: c.sentence_id,
                pattern_id: c.pattern_id,
            })
            .collect();
        let rec = reconcile_spans(&lex_hits, &dummy);
        let mut buf = Vec::with_capacity(rec.len() * 16);
        for r in &rec {
            buf.extend_from_slice(&r.start_byte.to_le_bytes());
            buf.extend_from_slice(&r.end_byte.to_le_bytes());
            buf.extend_from_slice(&r.lexical_hits.to_le_bytes());
            buf.extend_from_slice(&r.slot_candidates.to_le_bytes());
        }
        return (
            sha256::hex(&sha256::digest(&buf)),
            rec.len(),
            slot_cands.len(),
            lex_hits.len(),
        );
    }

    let mut cands: Vec<CandidateSpan> = slot_cands;
    for h in &lex_hits {
        if let Some(ts) = tokens
            .iter()
            .position(|t| t.start_byte >= h.start && t.end_byte <= h.end)
        {
            let mut te = ts;
            while te + 1 < tokens.len() && tokens[te + 1].end_byte <= h.end {
                te += 1;
            }
            te += 1;
            cands.push(CandidateSpan {
                start_byte: h.start,
                end_byte: h.end,
                tok_start: ts as u32,
                tok_end: te as u32,
                sentence_id: tokens[ts].sentence_id,
                origin: crate::candidates::CandidateOrigin::TrainLexicon,
                pattern_id: u32::MAX,
            });
        }
    }
    cands.sort_unstable_by_key(|c| (c.start_byte, c.end_byte, c.origin));
    cands.dedup_by_key(|c| (c.start_byte, c.end_byte));

    let ctx = DocContext::build(
        text,
        &tokens,
        &sentences,
        proposer.vocab.base_len(),
        idf,
        &proposer.vocab,
    );
    let mask = arm.mask();
    let mut buf = Vec::with_capacity(cands.len() * 16 + lex_hits.len() * 9);
    let mut out_count = cands.len();

    if arm == R4Arm::A3CombinedR05 {
        let dummy: Vec<crate::pattern::Candidate> = cands
            .iter()
            .map(|c| crate::pattern::Candidate {
                start_byte: c.start_byte,
                end_byte: c.end_byte,
                sentence_id: c.sentence_id,
                pattern_id: c.pattern_id,
            })
            .collect();
        let rec = reconcile_spans(&lex_hits, &dummy);
        out_count = rec.len();
        for r in &rec {
            buf.extend_from_slice(&r.start_byte.to_le_bytes());
            buf.extend_from_slice(&r.end_byte.to_le_bytes());
            buf.extend_from_slice(&r.lexical_hits.to_le_bytes());
        }
    }

    for cand in &cands {
        let logits = suite.logistic.score_streamed(&ctx, cand, mask);
        let _margin = score_margin(&logits);
        let cls = argmax(&logits) as u8;
        buf.extend_from_slice(&cand.start_byte.to_le_bytes());
        buf.extend_from_slice(&cand.end_byte.to_le_bytes());
        buf.push(cls);
    }

    (
        sha256::hex(&sha256::digest(&buf)),
        out_count,
        cands.len(),
        lex_hits.len(),
    )
}

pub fn run_r4_suite(reg_path: &str, shortrun_path: &str) -> Result<(Json, Json), String> {
    let exe = std::env::current_exe().map_err(|e| format!("current_exe: {e}"))?;
    let mut cases = Vec::new();
    for wl in ["shortrun", "panel_diverse_1x"] {
        for arm in R4Arm::ALL {
            cases.push((arm, wl));
        }
    }

    let mut summary_rows = Vec::new();
    let mut raw_rows = Vec::new();
    let mut cpus = Vec::new();

    for &(arm, wl) in &cases {
        let mut pooled_ns = Vec::with_capacity(90);
        let mut hashes = BTreeSet::new();
        let mut case_cpus = Vec::new();
        let mut bytes = 0u64;
        let mut outputs = 0u64;
        let mut lex_hits = 0u64;
        let mut peak_ws = 0u64;

        for proc_idx in 0..3usize {
            let out = Command::new(&exe)
                .args([
                    "r4-bench-child",
                    arm.as_str(),
                    wl,
                    "5",
                    "30",
                    reg_path,
                    shortrun_path,
                ])
                .output()
                .map_err(|e| format!("spawn r4-bench-child: {e}"))?;
            if !out.status.success() {
                return Err(format!("r4-bench-child failed for {}/{wl}", arm.as_str()));
            }
            let parsed = json::parse(String::from_utf8_lossy(&out.stdout).trim())?;
            bytes = parsed.get("bytes").and_then(Json::as_u64).unwrap_or(0);
            outputs = parsed.get("outputs").and_then(Json::as_u64).unwrap_or(0);
            lex_hits = parsed
                .get("lexical_hits")
                .and_then(Json::as_u64)
                .unwrap_or(0);
            if let Some(w) = parsed.get("peak_ws_bytes").and_then(Json::as_u64) {
                peak_ws = peak_ws.max(w);
            }
            if let Some(c) = parsed.get("cpu_busy_pct").and_then(Json::as_f64) {
                case_cpus.push(c);
                cpus.push(c);
            }
            if let Some(arr) = parsed.get("ns").and_then(Json::as_arr) {
                for v in arr {
                    if let Some(u) = v.as_u64() {
                        pooled_ns.push(u);
                    }
                }
            }
            if let Some(harr) = parsed.get("hashes").and_then(Json::as_arr) {
                for v in harr {
                    if let Some(s) = v.as_str() {
                        hashes.insert(s.to_string());
                    }
                }
            }
            raw_rows.push(Json::obj().put("proc_idx", proc_idx).put("payload", parsed));
        }

        pooled_ns.sort_unstable();
        let pct = |p: f64| -> f64 {
            let idx = ((pooled_ns.len() as f64 - 1.0) * p).round() as usize;
            pooled_ns[idx.min(pooled_ns.len() - 1)] as f64 / 1_000_000.0
        };
        case_cpus.sort_by(|a, b| a.total_cmp(b));
        let cpu_med = case_cpus.get(case_cpus.len() / 2).copied().unwrap_or(0.0);
        let cpu_max = case_cpus.last().copied().unwrap_or(0.0);

        summary_rows.push(
            Json::obj()
                .put("arm", arm.as_str())
                .put("workload", wl)
                .put("bytes", bytes)
                .put("outputs", outputs)
                .put("lexical_hits_preserved", lex_hits)
                .put("distinct_output_hashes", hashes.len())
                .put("deterministic", hashes.len() == 1)
                .put("p50_ms", pct(0.50))
                .put("p95_ms", pct(0.95))
                .put("p99_ms", pct(0.99))
                .put(
                    "max_ms",
                    *pooled_ns.last().unwrap_or(&0) as f64 / 1_000_000.0,
                )
                .put("peak_ws_bytes", peak_ws)
                .put("cpu_med_pct", cpu_med)
                .put("cpu_max_pct", cpu_max),
        );
    }

    // Controlled 3-regime vocabulary cost isolation on ONE identical document (`shortrun.md` AND `panel_diverse_1x`).
    let vocab_isolation = measure_same_doc_vocab_regimes(shortrun_path)?;

    cpus.sort_by(|a, b| a.total_cmp(b));
    let cpu_min = cpus.first().copied().unwrap_or(0.0);
    let cpu_med = cpus.get(cpus.len() / 2).copied().unwrap_or(0.0);
    let cpu_mean = cpus.iter().sum::<f64>() / cpus.len().max(1) as f64;
    let cpu_max = cpus.last().copied().unwrap_or(0.0);

    let bench_json = Json::obj()
        .put("contract", "dv00a2r.computational-reconciliation-r4/v1")
        .put(
            "protocol",
            "3 fresh processes x 5 warmups x 30 measured = 90 obs/case",
        )
        .put(
            "isolation_status",
            if cpu_med > 15.0 || cpu_max > 25.0 {
                "PROVISIONAL_PARTIAL_ISOLATION"
            } else {
                "ISOLATED_QUIET_HOST"
            },
        )
        .put(
            "continuous_cpu_telemetry",
            Json::obj()
                .put("windows", cpus.len())
                .put("min_pct", cpu_min)
                .put("median_pct", cpu_med)
                .put("mean_pct", cpu_mean)
                .put("max_pct", cpu_max),
        )
        .put("cases", Json::Arr(summary_rows))
        .put("same_doc_vocab_cost_isolation", vocab_isolation);

    let raw_json = Json::obj()
        .put("contract", "dv00a2r.bench-raw/v1")
        .put("child_runs", Json::Arr(raw_rows));

    Ok((bench_json, raw_json))
}

fn measure_same_doc_vocab_regimes(shortrun_path: &str) -> Result<Json, String> {
    let pop = generate_population(101);
    let acq_proposer = build_native_proposer(&pop, SeedBudget::S32, SentencePolicy::V02Ascii);
    let shortrun_text =
        std::fs::read_to_string(shortrun_path).map_err(|e| format!("read shortrun: {e}"))?;
    let panel_text = build_scale_panel(&pop, ScalePanelKind::Diverse1x);

    let mut rows = Vec::new();
    for (doc_label, text) in [
        ("shortrun_md", shortrun_text.as_str()),
        ("panel_diverse_1x", panel_text.as_str()),
    ] {
        let mut fam_base = Vocab::from_tokens(Vec::new());
        let (_t, _) = crate::token::tokenize(text, &mut fam_base);
        fam_base.seal_base();

        let empty_base = Vocab::from_tokens(Vec::new());

        for (regime, base) in [
            ("familiar_vocab", &fam_base),
            ("acquisition_only_vocab", &acq_proposer.vocab),
            ("empty_vocab", &empty_base),
        ] {
            let mut times = Vec::with_capacity(15);
            let mut last_allocs = 0u64;
            let mut last_bytes = 0u64;
            let mut oov_occ = 0usize;
            let mut distinct_oov = 0usize;
            let mut total_toks = 0usize;
            for r in 0..15usize {
                alloc::reset();
                if r == 14 {
                    alloc::ENABLED.store(true, std::sync::atomic::Ordering::SeqCst);
                }
                let t0 = Instant::now();
                let mut v = base.fork();
                let (toks, _) = crate::token::tokenize(text, &mut v);
                times.push(t0.elapsed().as_nanos() as u64);
                if r == 14 {
                    alloc::ENABLED.store(false, std::sync::atomic::Ordering::SeqCst);
                    let snap = alloc::snapshot();
                    last_allocs = snap.allocations;
                    last_bytes = snap.allocated_bytes;
                    total_toks = toks.len();
                    let bl = base.base_len();
                    oov_occ = toks.iter().filter(|t| t.norm_id >= bl).count();
                    distinct_oov = (v.len() as u32).saturating_sub(bl) as usize;
                }
            }
            times.sort_unstable();
            rows.push(
                Json::obj()
                    .put("document", doc_label)
                    .put("vocab_regime", regime)
                    .put("base_vocab_len", base.base_len())
                    .put("total_tokens", total_toks)
                    .put("oov_occurrences", oov_occ)
                    .put("distinct_oov_interned", distinct_oov)
                    .put("allocations", last_allocs)
                    .put("allocated_bytes", last_bytes)
                    .put(
                        "p50_tokenize_ms",
                        times[times.len() / 2] as f64 / 1_000_000.0,
                    ),
            );
        }
    }

    Ok(Json::Arr(rows))
}
