//! Stage G (`AR-GC0..GC5`): Full-path Computational Economics & Workload Stress Bench.
//!
//! Measures end-to-end from raw UTF-8 text in memory through reconciled `A0` (`r05_lexicon`)
//! plus candidate proposals, `C0..C4` scoring, and provisional outputs (`3 fresh processes x 5
//! warmups x 30 repetitions = 90 obs/case`, interleaved randomized arm order per fresh process,
//! continuous `GetSystemTimes` host CPU & `WorkingSetSize` + `CountingAllocator` telemetry).
//!
//! Also isolates `Shortrun` stage breakdowns (sensing vs discrimination vs A0+tokenize), prefix
//! array reuse speedup (`AR-H09`), and 3-regime same-document vocabulary isolation (`familiar`,
//! `acquisition_only`, `empty`).

use std::collections::BTreeSet;
use std::process::Command;
use std::time::Instant;

use crate::alex::{Lexicon, ScanStats};
use crate::alloc;
use crate::boundary_field::{theoretical_interval_upper_bound, BfVariant, MAX_SPAN_LEN};
use crate::candidates::{match_slot_patterns, CandidateOrigin, CandidateSpan};
use crate::corpus_synth::{build_scale_panel, generate_population, ScalePanelKind, SeedBudget};
use crate::discriminators::{argmax, train_all_models};
use crate::features::{DocContext, LaneMask, LinearScorer};
use crate::frontier_and_eval::{build_union_training_examples, RidgeSystem};
use crate::json::{self, Json};
use crate::matcher_a1::reconcile_spans;
use crate::mem;
use crate::normalize;
use crate::pattern::Candidate;
use crate::pop_ar::build_ar_fresh_population;
use crate::proposers_ext::{
    repair_candidates_bounded, union_proposals, ORIG_P0_LEX, ORIG_P0_SLOT, ORIG_P2_BF,
    ORIG_P4_ASSOC, ORIG_P4_SHAPE, ORIG_P5_REPAIR,
};
use crate::registry::Registry;
use crate::sha256;
use crate::token::{tokenize_canonical_with_policy, SentencePolicy, Vocab};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StageGArm {
    P0A1CombinedR05,
    P0A3CombinedR05,
    P1Exhaustive16Only,
    P2Bf4GatedFull,
    P11Bf5CheapFull,
    P6UnionB01Full,
    P6UnionB02Full,
    P6UnionB03Full,
}

impl StageGArm {
    pub const ALL: [Self; 8] = [
        Self::P0A1CombinedR05,
        Self::P0A3CombinedR05,
        Self::P1Exhaustive16Only,
        Self::P2Bf4GatedFull,
        Self::P11Bf5CheapFull,
        Self::P6UnionB01Full,
        Self::P6UnionB02Full,
        Self::P6UnionB03Full,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::P0A1CombinedR05 => "P0_A1_COMBINED_R05",
            Self::P0A3CombinedR05 => "P0_A3_LOGISTIC_COMBINED_R05",
            Self::P1Exhaustive16Only => "P1.0_EXHAUSTIVE_1_6_ONLY",
            Self::P2Bf4GatedFull => "P2_BF4_GATED_COMBINED",
            Self::P11Bf5CheapFull => "P1.1_BF5_CHEAP_COMBINED",
            Self::P6UnionB01Full => "P6_UNION_B01_COMBINED",
            Self::P6UnionB02Full => "P6_UNION_B02_COMBINED",
            Self::P6UnionB03Full => "P6_UNION_B03_COMBINED",
        }
    }
}

pub const WORKLOAD_IDS: [&str; 11] = [
    "W0_mechanical_offsets",
    "W1_shortrun",
    "W2_diverse_1x",
    "W3_diverse_2x",
    "W4_diverse_4x",
    "W5_trigger_flood",
    "W6_repeated_bucket",
    "W7_long_sent_delimiter",
    "W8_high_oov_first_contact",
    "W9_entity_free_background",
    "W10_nested_overlap_stress",
];

fn repeat_to_bytes(seed_chunk: &str, target: usize) -> String {
    let mut out = String::with_capacity(target + 256);
    while out.len() < target {
        if out.len() + seed_chunk.len() <= target {
            out.push_str(seed_chunk);
        } else {
            let rem = target - out.len();
            let mut cut = rem.min(seed_chunk.len());
            while !seed_chunk.is_char_boundary(cut) {
                cut -= 1;
            }
            out.push_str(&seed_chunk[..cut]);
            break;
        }
    }
    out
}

pub fn build_workload_text(wl: &str, shortrun_path: &str) -> Result<String, String> {
    let pop = generate_population(101);
    match wl {
        "W0_mechanical_offsets" => Ok("Alor bend, \u{201C}Jos\u{00E9} Morales-Vega,\u{201D} warned Hester Albrin.\nInspectors dispatched `torv-409` toward North Annex.\n\nRoutine Dockyard Sheet only.\n".to_string()),
        "W1_shortrun" => std::fs::read_to_string(shortrun_path).map_err(|e| format!("read shortrun: {e}")),
        "W2_diverse_1x" => Ok(build_scale_panel(&pop, ScalePanelKind::Diverse1x)),
        "W3_diverse_2x" => Ok(build_scale_panel(&pop, ScalePanelKind::Diverse2x)),
        "W4_diverse_4x" => {
            let base = build_scale_panel(&pop, ScalePanelKind::Diverse1x);
            Ok(repeat_to_bytes(&base, 159_398 * 4))
        }
        "W5_trigger_flood" => Ok(build_scale_panel(&pop, ScalePanelKind::TriggerFlood1x)),
        "W6_repeated_bucket" => Ok(build_scale_panel(&pop, ScalePanelKind::RepeatedBucket1x)),
        "W7_long_sent_delimiter" => Ok(repeat_to_bytes(
            "Both delegates (writing from [Krelm Tarn], \u{201C}Vorn Basin,\u{201D} `pylon-9r`, and North Dredge Annex, while reviewing Annual Timber Allocation, Standard Freight Form, and copper basin clearances) coordinated emergency cargo schedules across five harbor basins, two inland canals, and four inspection piers before closing night logs.\n",
            159_398,
        )),
        "W8_high_oov_first_contact" => {
            let (ar, _) = build_ar_fresh_population(2026);
            let mut joined = String::with_capacity(165_000);
            for d in ar.iter().cycle() {
                if joined.len() >= 159_398 {
                    break;
                }
                joined.push_str(&d.text);
                joined.push('\n');
            }
            Ok(repeat_to_bytes(&joined, 159_398))
        }
        "W9_entity_free_background" => Ok(repeat_to_bytes(
            "Auditors filed General Ledger Column inside plain cabinet shelves without signatures or proper stamps yesterday.\n",
            159_398,
        )),
        "W10_nested_overlap_stress" => Ok(repeat_to_bytes(
            "Stewards inspected North Bramcalt Annex and Falkgron Drak separately near Upper Bram Gorge of Caltmurn.\n",
            159_398,
        )),
        _ => Err(format!("unknown workload: {wl}")),
    }
}

fn execute_full_arm(
    arm: StageGArm,
    text: &str,
    r05_lexicon: &Lexicon,
    sys: &RidgeSystem,
    t11_scorer: &LinearScorer,
) -> (String, usize, usize, usize) {
    let (canon, offsets) = normalize::canonicalize(text);
    let mut a0_stats = ScanStats::default();
    let lex_hits = r05_lexicon.scan_canonical(text, &canon, &offsets, &mut a0_stats);

    let mut vocab = sys.proposer.vocab.fork();
    let (tokens, sentences) = tokenize_canonical_with_policy(
        text,
        &canon,
        &offsets,
        &mut vocab,
        SentencePolicy::V02Ascii,
    );
    let p0_slots = match_slot_patterns(&sys.proposer.pset, &sys.proposer.slot_item_index, &tokens);

    if arm == StageGArm::P0A1CombinedR05 {
        let dummy: Vec<Candidate> = p0_slots
            .iter()
            .map(|c| Candidate {
                start_byte: c.start_byte,
                end_byte: c.end_byte,
                sentence_id: c.sentence_id,
                pattern_id: c.pattern_id,
            })
            .collect();
        let rec = reconcile_spans(&lex_hits, &dummy);
        let mut buf = Vec::with_capacity(rec.len() * 12);
        for r in &rec {
            buf.extend_from_slice(&r.start_byte.to_le_bytes());
            buf.extend_from_slice(&r.end_byte.to_le_bytes());
            buf.extend_from_slice(&r.lexical_hits.to_le_bytes());
        }
        return (
            sha256::hex(&sha256::digest(&buf)),
            rec.len(),
            p0_slots.len(),
            lex_hits.len(),
        );
    }

    if arm == StageGArm::P1Exhaustive16Only {
        let mut cnt = 0usize;
        let mut chk = 0u64;
        for i in 0..tokens.len() {
            let sid = tokens[i].sentence_id;
            for len in 1..=MAX_SPAN_LEN {
                let j = i + len - 1;
                if j >= tokens.len() || tokens[j].sentence_id != sid {
                    break;
                }
                cnt += 1;
                chk = chk.wrapping_add(tokens[i].start_byte as u64 ^ (tokens[j].end_byte as u64));
            }
        }
        return (format!("{chk:016x}"), cnt, cnt, lex_hits.len());
    }

    let mut cands: Vec<CandidateSpan> = p0_slots;
    for h in &lex_hits {
        let ts = tokens.partition_point(|t| t.start_byte < h.start);
        if ts < tokens.len() && tokens[ts].start_byte >= h.start && tokens[ts].end_byte <= h.end {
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
                origin: CandidateOrigin::TrainLexicon,
                pattern_id: u32::MAX,
            });
        }
    }

    match arm {
        StageGArm::P0A3CombinedR05 => {
            cands.sort_unstable_by_key(|c| (c.start_byte, c.end_byte, c.origin));
            cands.dedup_by_key(|c| (c.start_byte, c.end_byte));
        }
        StageGArm::P2Bf4GatedFull => {
            let cache = sys.bf.prepare_doc(
                text,
                &tokens,
                &sys.acq_stats,
                &vocab,
                sys.proposer.vocab.base_len(),
            );
            let cutoff = sys.bf4_thresholds[1].1;
            let (bf, _, _) =
                sys.bf
                    .propose_scored(BfVariant::Bf4GatedJoin, &tokens, &cache, cutoff, None);
            cands.extend(bf.into_iter().map(|(c, _)| c));
            cands.sort_unstable_by_key(|c| (c.start_byte, c.end_byte, c.origin));
            cands.dedup_by_key(|c| (c.start_byte, c.end_byte));
        }
        StageGArm::P11Bf5CheapFull => {
            let cache = sys.bf.prepare_doc(
                text,
                &tokens,
                &sys.acq_stats,
                &vocab,
                sys.proposer.vocab.base_len(),
            );
            let cutoff = sys.bf5_thresholds[1].1;
            let (bf, _, _) =
                sys.bf
                    .propose_scored(BfVariant::Bf5ExhaustiveCheap, &tokens, &cache, cutoff, None);
            cands.extend(bf.into_iter().map(|(c, _)| c));
            cands.sort_unstable_by_key(|c| (c.start_byte, c.end_byte, c.origin));
            cands.dedup_by_key(|c| (c.start_byte, c.end_byte));
        }
        StageGArm::P6UnionB01Full | StageGArm::P6UnionB02Full | StageGArm::P6UnionB03Full => {
            let p0_slot: Vec<(CandidateSpan, f32)> = cands
                .iter()
                .filter(|c| c.origin == CandidateOrigin::NativeSlot)
                .map(|c| (c.clone(), 100.0))
                .collect();
            let p0_lex: Vec<(CandidateSpan, f32)> = cands
                .iter()
                .filter(|c| c.origin == CandidateOrigin::TrainLexicon)
                .map(|c| (c.clone(), 100.0))
                .collect();
            let cache = sys.bf.prepare_doc(
                text,
                &tokens,
                &sys.acq_stats,
                &vocab,
                sys.proposer.vocab.base_len(),
            );
            let cutoff = match arm {
                StageGArm::P6UnionB01Full => sys.p6_thresholds[0].1,
                StageGArm::P6UnionB02Full => sys.p6_thresholds[1].1,
                _ => sys.p6_thresholds[2].1,
            };
            // Threshold BF5 directly at `cutoff` so union stays strictly budgeted inside full pipeline!
            let (bf5, _, _) =
                sys.bf
                    .propose_scored(BfVariant::Bf5ExhaustiveCheap, &tokens, &cache, cutoff, None);
            let mut seeds = Vec::with_capacity(cands.len().min(64));
            for c in &cands {
                if c.origin == CandidateOrigin::NativeSlot && seeds.len() < 64 {
                    seeds.push(c.clone());
                }
            }
            let (rep, _) =
                repair_candidates_bounded(&seeds, &tokens, &sys.bf, &cache, cutoff.max(-1.0));
            let g1 = sys.geom.propose_geometry(
                crate::proposers_ext::GeometryMode::G1Shape,
                &sys.proposer,
                &sys.acq_stats,
                &sys.bf,
                text,
                &tokens,
                &cache,
                SentencePolicy::V02Ascii,
            );
            let g2 = sys.geom.propose_geometry(
                crate::proposers_ext::GeometryMode::G2Association,
                &sys.proposer,
                &sys.acq_stats,
                &sys.bf,
                text,
                &tokens,
                &cache,
                SentencePolicy::V02Ascii,
            );
            let unified = union_proposals(&[
                (ORIG_P0_SLOT, p0_slot),
                (ORIG_P0_LEX, p0_lex),
                (ORIG_P2_BF, bf5),
                (ORIG_P4_SHAPE, g1),
                (ORIG_P4_ASSOC, g2),
                (ORIG_P5_REPAIR, rep),
            ]);
            let (kept, _) = sys.apply_p0_preserving_cutoff(unified, cutoff);
            cands = kept.into_iter().map(|c| c.span).collect();
        }
        _ => {}
    }

    let ctx = DocContext::build(
        text,
        &tokens,
        &sentences,
        sys.proposer.vocab.base_len(),
        &sys.idf,
        &sys.proposer.vocab,
    );

    let scorer = match arm {
        StageGArm::P0A3CombinedR05 => &sys.frozen_suite.logistic,
        _ => t11_scorer,
    };

    let dummy: Vec<Candidate> = cands
        .iter()
        .map(|c| Candidate {
            start_byte: c.start_byte,
            end_byte: c.end_byte,
            sentence_id: c.sentence_id,
            pattern_id: c.pattern_id,
        })
        .collect();
    let rec = reconcile_spans(&lex_hits, &dummy);
    let mut buf = Vec::with_capacity(rec.len() * 12 + cands.len() * 9);
    for r in &rec {
        buf.extend_from_slice(&r.start_byte.to_le_bytes());
        buf.extend_from_slice(&r.end_byte.to_le_bytes());
        buf.extend_from_slice(&r.lexical_hits.to_le_bytes());
    }
    for cand in &cands {
        let logits = scorer.score_streamed(&ctx, cand, LaneMask::ALL);
        let cls = argmax(&logits) as u8;
        buf.extend_from_slice(&cand.start_byte.to_le_bytes());
        buf.extend_from_slice(&cand.end_byte.to_le_bytes());
        buf.push(cls);
    }

    (
        sha256::hex(&sha256::digest(&buf)),
        rec.len(),
        cands.len(),
        lex_hits.len(),
    )
}

pub fn run_stage_g_child(
    proc_seed: u64,
    wl: &str,
    warmups: usize,
    reps: usize,
    reg_path: &str,
    shortrun_path: &str,
) -> Result<(), String> {
    let reg_text = std::fs::read_to_string(reg_path).map_err(|e| format!("read reg: {e}"))?;
    let reg_sha = sha256::hex(&sha256::digest(reg_text.as_bytes()));
    let registry = Registry::parse(&reg_text, &reg_sha)?;
    let r05_lexicon = Lexicon::build(&registry.entities).map_err(|e| format!("{e}"))?;

    let pop = generate_population(101);
    let sys = RidgeSystem::build(&pop, SeedBudget::S32);
    let p6_b02 = sys.p6_thresholds[1].1;
    let (ex_t11, _) = build_union_training_examples(&pop, &sys, SeedBudget::S32, p6_b02);
    let t11_scorer = train_all_models(&ex_t11, LaneMask::ALL, 101).logistic;

    let text = build_workload_text(wl, shortrun_path)?;

    // Deterministic per-process treatment shuffle (`splitmix64`).
    let mut arms = StageGArm::ALL.to_vec();
    let mut rng = proc_seed
        .wrapping_mul(6364136223846793005)
        .wrapping_add(1442695040888963407);
    for i in (1..arms.len()).rev() {
        rng = rng.wrapping_mul(6364136223846793005).wrapping_add(1);
        let j = (rng >> 33) as usize % (i + 1);
        arms.swap(i, j);
    }

    let c0 = mem::cpu_times();
    let mut per_arm_rows = Vec::new();
    for arm in arms {
        for _ in 0..warmups {
            let _ = execute_full_arm(arm, &text, &r05_lexicon, &sys, &t11_scorer);
        }
        let mut ns = Vec::with_capacity(reps);
        let mut allocs = Vec::with_capacity(reps);
        let mut alloc_bytes = Vec::with_capacity(reps);
        let mut hashes = BTreeSet::new();
        let mut out_cnt = 0usize;
        let mut cands_cnt = 0usize;
        let mut lex_cnt = 0usize;

        for _ in 0..reps {
            let t0 = Instant::now();
            let (h, o, c, l) = execute_full_arm(arm, &text, &r05_lexicon, &sys, &t11_scorer);
            let el = t0.elapsed().as_nanos() as u64;
            ns.push(el);
            hashes.insert(h);
            out_cnt = o;
            cands_cnt = c;
            lex_cnt = l;
        }
        // Separate single allocation pass with counting enabled so timing stays undistorted.
        alloc::reset();
        alloc::ENABLED.store(true, std::sync::atomic::Ordering::SeqCst);
        let _ = execute_full_arm(arm, &text, &r05_lexicon, &sys, &t11_scorer);
        alloc::ENABLED.store(false, std::sync::atomic::Ordering::SeqCst);
        let delta = alloc::snapshot();
        allocs.push(delta.allocations);
        alloc_bytes.push(delta.allocated_bytes);
        per_arm_rows.push(
            Json::obj()
                .put("arm", arm.as_str())
                .put("outputs", out_cnt)
                .put("candidates", cands_cnt)
                .put("lexical_hits", lex_cnt)
                .put(
                    "hashes",
                    Json::Arr(hashes.into_iter().map(Json::Str).collect()),
                )
                .put("ns", Json::Arr(ns.into_iter().map(Json::UInt).collect()))
                .put(
                    "allocations",
                    Json::Arr(allocs.into_iter().map(Json::UInt).collect()),
                )
                .put(
                    "allocated_bytes",
                    Json::Arr(alloc_bytes.into_iter().map(Json::UInt).collect()),
                ),
        );
    }
    let c1 = mem::cpu_times();
    let cpu_busy_pct = match (c0, c1) {
        (Some(a), Some(b)) => {
            let didle = b.idle.saturating_sub(a.idle) as f64;
            let dtot = (b.kernel.saturating_sub(a.kernel) + b.user.saturating_sub(a.user)) as f64;
            if dtot > 0.0 {
                ((dtot - didle) / dtot * 100.0).clamp(0.0, 100.0)
            } else {
                0.0
            }
        }
        _ => 0.0,
    };
    let peak_ws = mem::snapshot().map_or(0, |m| m.peak_working_set_bytes);

    let out = Json::obj()
        .put("workload", wl)
        .put("bytes", text.len())
        .put("cpu_busy_pct", cpu_busy_pct)
        .put("peak_ws_bytes", peak_ws)
        .put("arms", Json::Arr(per_arm_rows));
    println!("{}", out.compact());
    Ok(())
}

pub fn run_stage_g_suite(reg_path: &str, shortrun_path: &str) -> Result<(Json, Json), String> {
    let exe = std::env::current_exe().map_err(|e| format!("current_exe: {e}"))?;

    let mut raw_children = Vec::new();
    let mut cpu_windows = Vec::new();
    let mut summary_cases = Vec::new();

    #[derive(Default)]
    struct ArmPool {
        ns: Vec<u64>,
        allocs: Vec<u64>,
        alloc_bytes: Vec<u64>,
        hashes: BTreeSet<String>,
        outputs: u64,
        candidates: u64,
        lex_hits: u64,
        peak_ws: u64,
    }

    // Benchmark 3 fresh randomized child processes per workload (`W0..W10`!).
    for &wl in &WORKLOAD_IDS {
        let mut by_arm: std::collections::BTreeMap<String, ArmPool> =
            std::collections::BTreeMap::new();
        let mut bytes = 0u64;
        let mut peak_ws = 0u64;
        let mut wl_cpus = Vec::new();

        for proc_idx in 0..3u64 {
            let seed_s = (proc_idx + 1).to_string();
            let out = Command::new(&exe)
                .args([
                    "stage-g-child",
                    &seed_s,
                    wl,
                    "5",
                    "30",
                    reg_path,
                    shortrun_path,
                ])
                .output()
                .map_err(|e| format!("spawn stage-g-child: {e}"))?;
            if !out.status.success() {
                return Err(format!("stage-g-child failed for {wl}"));
            }
            let parsed = json::parse(String::from_utf8_lossy(&out.stdout).trim())?;
            bytes = parsed.get("bytes").and_then(Json::as_u64).unwrap_or(0);
            if let Some(ws) = parsed.get("peak_ws_bytes").and_then(Json::as_u64) {
                peak_ws = peak_ws.max(ws);
            }
            if let Some(cpu) = parsed.get("cpu_busy_pct").and_then(Json::as_f64) {
                cpu_windows.push(cpu);
                wl_cpus.push(cpu);
            }
            if let Some(arr) = parsed.get("arms").and_then(Json::as_arr) {
                for a in arr {
                    let aname = a
                        .get("arm")
                        .and_then(Json::as_str)
                        .unwrap_or("")
                        .to_string();
                    let out_c = a.get("outputs").and_then(Json::as_u64).unwrap_or(0);
                    let cand_c = a.get("candidates").and_then(Json::as_u64).unwrap_or(0);
                    let lex_c = a.get("lexical_hits").and_then(Json::as_u64).unwrap_or(0);
                    let e = by_arm.entry(aname).or_default();
                    e.outputs = out_c;
                    e.candidates = cand_c;
                    e.lex_hits = lex_c;
                    e.peak_ws = e.peak_ws.max(peak_ws);
                    if let Some(ns) = a.get("ns").and_then(Json::as_arr) {
                        for v in ns {
                            if let Some(u) = v.as_u64() {
                                e.ns.push(u);
                            }
                        }
                    }
                    if let Some(al) = a.get("allocations").and_then(Json::as_arr) {
                        for v in al {
                            if let Some(u) = v.as_u64() {
                                e.allocs.push(u);
                            }
                        }
                    }
                    if let Some(ab) = a.get("allocated_bytes").and_then(Json::as_arr) {
                        for v in ab {
                            if let Some(u) = v.as_u64() {
                                e.alloc_bytes.push(u);
                            }
                        }
                    }
                    if let Some(hs) = a.get("hashes").and_then(Json::as_arr) {
                        for v in hs {
                            if let Some(s) = v.as_str() {
                                e.hashes.insert(s.to_string());
                            }
                        }
                    }
                }
            }
            raw_children.push(Json::obj().put("proc_idx", proc_idx).put("payload", parsed));
        }

        for arm in StageGArm::ALL {
            if let Some(mut p) = by_arm.remove(arm.as_str()) {
                p.ns.sort_unstable();
                p.allocs.sort_unstable();
                p.alloc_bytes.sort_unstable();
                let pct = |xs: &[u64], pr: f64| -> f64 {
                    if xs.is_empty() {
                        return 0.0;
                    }
                    let idx = ((xs.len() as f64 - 1.0) * pr).round() as usize;
                    xs[idx.min(xs.len() - 1)] as f64 / 1_000_000.0
                };
                summary_cases.push(
                    Json::obj()
                        .put("workload", wl)
                        .put("arm", arm.as_str())
                        .put("bytes", bytes)
                        .put("outputs", p.outputs)
                        .put("candidates", p.candidates)
                        .put("lexical_hits", p.lex_hits)
                        .put("deterministic", p.hashes.len() == 1)
                        .put("p50_ms", pct(&p.ns, 0.50))
                        .put("p95_ms", pct(&p.ns, 0.95))
                        .put("p99_ms", pct(&p.ns, 0.99))
                        .put("max_ms", *p.ns.last().unwrap_or(&0) as f64 / 1_000_000.0)
                        .put(
                            "median_allocations",
                            p.allocs.get(p.allocs.len() / 2).copied().unwrap_or(0),
                        )
                        .put(
                            "median_allocated_bytes",
                            p.alloc_bytes
                                .get(p.alloc_bytes.len() / 2)
                                .copied()
                                .unwrap_or(0),
                        )
                        .put("peak_ws_bytes", p.peak_ws),
                );
            }
        }
    }

    // Separate Shortrun stage breakdown (sensing vs discrimination vs prefix-reuse check + 3-regime vocab).
    let stage_breakdown = measure_shortrun_stage_breakdown(reg_path, shortrun_path)?;
    let vocab_regimes = measure_three_vocab_regimes(shortrun_path)?;

    cpu_windows.sort_by(|a, b| a.total_cmp(b));
    let cpu_min = cpu_windows.first().copied().unwrap_or(0.0);
    let cpu_med = cpu_windows
        .get(cpu_windows.len() / 2)
        .copied()
        .unwrap_or(0.0);
    let cpu_mean = cpu_windows.iter().sum::<f64>() / cpu_windows.len().max(1) as f64;
    let cpu_max = cpu_windows.last().copied().unwrap_or(0.0);

    let frontier_json = Json::obj()
        .put("contract", "dv00a3a.stage-g-resource-frontier/v1")
        .put("protocol", "3 fresh processes x 5 warmups x 30 measured = 90 obs/case (randomized treatment order)")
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
                .put("windows", cpu_windows.len())
                .put("min_pct", cpu_min)
                .put("median_pct", cpu_med)
                .put("mean_pct", cpu_mean)
                .put("max_pct", cpu_max),
        )
        .put("cases", Json::Arr(summary_cases))
        .put("shortrun_stage_breakdown", stage_breakdown)
        .put("same_doc_vocab_regimes", vocab_regimes);

    let raw_json = Json::obj()
        .put("contract", "dv00a3a.raw-benchmarks/v1")
        .put("child_runs", Json::Arr(raw_children));

    Ok((frontier_json, raw_json))
}

fn measure_shortrun_stage_breakdown(reg_path: &str, shortrun_path: &str) -> Result<Json, String> {
    let reg_text = std::fs::read_to_string(reg_path).map_err(|e| format!("read reg: {e}"))?;
    let reg_sha = sha256::hex(&sha256::digest(reg_text.as_bytes()));
    let registry = Registry::parse(&reg_text, &reg_sha)?;
    let r05_lexicon = Lexicon::build(&registry.entities).map_err(|e| format!("{e}"))?;
    let pop = generate_population(101);
    let sys = RidgeSystem::build(&pop, SeedBudget::S32);
    let p6_b02 = sys.p6_thresholds[1].1;
    let (ex_t11, _) = build_union_training_examples(&pop, &sys, SeedBudget::S32, p6_b02);
    let t11_scorer = train_all_models(&ex_t11, LaneMask::ALL, 101).logistic;
    let text = std::fs::read_to_string(shortrun_path).map_err(|e| format!("read shortrun: {e}"))?;

    let t_canon0 = Instant::now();
    let (canon, offsets) = normalize::canonicalize(&text);
    let mut a0_stats = ScanStats::default();
    let lex_hits = r05_lexicon.scan_canonical(&text, &canon, &offsets, &mut a0_stats);
    let mut vocab = sys.proposer.vocab.fork();
    let (tokens, sentences) = tokenize_canonical_with_policy(
        &text,
        &canon,
        &offsets,
        &mut vocab,
        SentencePolicy::V02Ascii,
    );
    let a0_tok_ms = t_canon0.elapsed().as_secs_f64() * 1000.0;

    let t_sense0 = Instant::now();
    let cache = sys.bf.prepare_doc(
        &text,
        &tokens,
        &sys.acq_stats,
        &vocab,
        sys.proposer.vocab.base_len(),
    );
    let (bf5, eval_cnt, _) =
        sys.bf
            .propose_scored(BfVariant::Bf5ExhaustiveCheap, &tokens, &cache, p6_b02, None);
    let sensing_bf5_ms = t_sense0.elapsed().as_secs_f64() * 1000.0;

    // Naive O(L) internal rescan baseline on ALL `eval_cnt` intervals to isolate `AR-H09` prefix savings!
    let t_naive0 = Instant::now();
    let mut naive_sum = 0.0f32;
    for i in 0..tokens.len() {
        let sid = tokens[i].sentence_id;
        for len in 1..=MAX_SPAN_LEN {
            let j = i + len - 1;
            if j >= tokens.len() || tokens[j].sentence_id != sid {
                break;
            }
            let mut clauses = 0u32;
            for k in i..=j {
                if matches!(cache.obs[k].lex_role, 1 | 4) {
                    clauses += 1;
                }
            }
            naive_sum += cache.start_scores[i] + cache.end_scores[j] - (clauses as f32 * 2.4);
        }
    }
    let naive_rescan_ms = t_naive0.elapsed().as_secs_f64() * 1000.0;

    let mut cands: Vec<CandidateSpan> = bf5.into_iter().map(|(c, _)| c).collect();
    cands.extend(match_slot_patterns(
        &sys.proposer.pset,
        &sys.proposer.slot_item_index,
        &tokens,
    ));
    cands.sort_unstable_by_key(|c| (c.start_byte, c.end_byte, c.origin));
    cands.dedup_by_key(|c| (c.start_byte, c.end_byte));

    let t_disc0 = Instant::now();
    let ctx = DocContext::build(
        &text,
        &tokens,
        &sentences,
        sys.proposer.vocab.base_len(),
        &sys.idf,
        &sys.proposer.vocab,
    );
    let mut dummy = 0usize;
    for cand in &cands {
        let l = t11_scorer.score_streamed(&ctx, cand, LaneMask::ALL);
        dummy += argmax(&l);
    }
    let disc_ms = t_disc0.elapsed().as_secs_f64() * 1000.0;
    let _ = (lex_hits, naive_sum, dummy);

    Ok(Json::obj()
        .put("shortrun_tokens", tokens.len())
        .put(
            "shortrun_len6_upper_bound",
            theoretical_interval_upper_bound(tokens.len(), 6),
        )
        .put("actual_valid_intervals_scored", eval_cnt)
        .put("a0_canon_tokenize_ms", a0_tok_ms)
        .put("bf5_prefix_sensing_ms", sensing_bf5_ms)
        .put("naive_rescan_without_prefix_ms", naive_rescan_ms)
        .put("downstream_c0_c4_a3_disc_ms", disc_ms)
        .put("b02_admitted_cands_for_a3", cands.len()))
}

fn measure_three_vocab_regimes(shortrun_path: &str) -> Result<Json, String> {
    let pop = generate_population(101);
    let acq =
        crate::candidates::build_native_proposer(&pop, SeedBudget::S32, SentencePolicy::V02Ascii);
    let sr = std::fs::read_to_string(shortrun_path).map_err(|e| format!("read shortrun: {e}"))?;
    let p1 = build_scale_panel(&pop, ScalePanelKind::Diverse1x);

    let mut rows = Vec::new();
    for (name, doc_text) in [("shortrun", &sr), ("panel_diverse_1x", &p1)] {
        let (canon, offsets) = normalize::canonicalize(doc_text);
        let empty = Vocab::from_tokens(Vec::new());
        let mut fam_tokens = Vec::new();
        {
            let mut tv = empty.fork();
            let (ts, _) = tokenize_canonical_with_policy(
                doc_text,
                &canon,
                &offsets,
                &mut tv,
                SentencePolicy::V02Ascii,
            );
            for t in ts {
                fam_tokens.push(normalize::normalize(
                    &doc_text[t.start_byte as usize..t.end_byte as usize],
                ));
            }
        }
        let fam_vocab = Vocab::from_tokens(fam_tokens);

        for (reg_name, base_v) in [
            ("familiar", &fam_vocab),
            ("acquisition_only", &acq.vocab),
            ("empty", &empty),
        ] {
            alloc::reset();
            alloc::ENABLED.store(true, std::sync::atomic::Ordering::SeqCst);
            let t0 = Instant::now();
            let mut lv = base_v.fork();
            let (toks, _) = tokenize_canonical_with_policy(
                doc_text,
                &canon,
                &offsets,
                &mut lv,
                SentencePolicy::V02Ascii,
            );
            let el_ms = t0.elapsed().as_secs_f64() * 1000.0;
            alloc::ENABLED.store(false, std::sync::atomic::Ordering::SeqCst);
            let da = alloc::snapshot();
            let oov_occ = toks
                .iter()
                .filter(|t| t.norm_id >= base_v.base_len())
                .count();
            rows.push(
                Json::obj()
                    .put("document", name)
                    .put("regime", reg_name)
                    .put("tokens", toks.len())
                    .put("base_vocab_len", base_v.base_len())
                    .put("oov_occurrences", oov_occ)
                    .put("allocations", da.allocations)
                    .put("allocated_bytes", da.allocated_bytes)
                    .put("ms", el_ms),
            );
        }
    }
    Ok(Json::Arr(rows))
}
