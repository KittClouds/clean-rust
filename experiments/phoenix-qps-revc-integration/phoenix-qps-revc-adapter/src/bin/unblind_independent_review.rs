//! Deterministically unblinds the frozen 47-card independent blinded semantic judgments
//! (`gate_b_47_cards_frozen_blinded_judgments.json`, pre-unblinding SHA-256 verified)
//! against the frozen sealed unblinding key (`gate_b_blinded_rank_diff_packet.json`,
//! SHA-256 `6533d8e5...`) and blinded rank-diff sheet (`gate_b_47_cards_blinded_review_sheet.json`).
//!
//! Computes separate `@10`, `@20`, and `@100` independent semantic relevance outcomes,
//! DCG deltas, net relevant/high-rel hit deltas, negation/qualification & identifier/version
//! pass counts, rank-diff prevalence over all 200 queries, and side-by-side audit comparison
//! against the earlier automated proxy diagnostic (`gate_ab_shadow_eval.json`).

use std::collections::{BTreeMap, HashMap};
use std::fs::{self, File};
use std::path::PathBuf;

use anyhow::Result;
use phoenix_qps_revc_adapter::sha256_hex;
use serde::{Deserialize, Serialize};

const FROZEN_PACKET_SHA256: &str =
    "6533d8e590e6ac2abd7333868bf64adb716a2f9cf55ba2085470151e618276aa";
const FROZEN_JUDGMENTS_SHA256: &str =
    "876d530a8b42d87ff00f2703daf6c921838408c989e3ca8c8fbaea6ca168578b";

#[allow(dead_code)]
#[derive(Debug, Deserialize)]
struct KeyEntry {
    card_id: String,
    query_id: String,
    arm_a_is_revc: bool,
    arm_a_label: String,
    arm_b_label: String,
}

#[allow(dead_code)]
#[derive(Debug, Deserialize)]
struct FrozenPacket {
    total_queries_screened: usize,
    blinded_cards_count: usize,
    sealed_unblinding_key: Vec<KeyEntry>,
}

#[allow(dead_code)]
#[derive(Debug, Deserialize)]
struct SheetChunk {
    chunk_id: u64,
    source_uri: String,
    rank_in_arm_a: Option<usize>,
    rank_in_arm_b: Option<usize>,
}

#[allow(dead_code)]
#[derive(Debug, Deserialize)]
struct SheetCard {
    card_id: String,
    query_id: String,
    query_category: String,
    query_text: String,
    earliest_diff_stratum: String,
    top10_differs: bool,
    top20_differs: bool,
    top100_differs: bool,
    differing_chunks: Vec<SheetChunk>,
}

#[derive(Debug, Deserialize)]
struct ReviewSheet {
    cards_count: usize,
    cards: Vec<SheetCard>,
}

#[allow(dead_code)]
#[derive(Debug, Deserialize)]
struct JudgedChunk {
    chunk_id: u64,
    grade: u8,
    negation_qualification_status: String,
    identifier_version_status: String,
    is_self_referential_query_list: bool,
    rationale: String,
}

#[derive(Debug, Deserialize)]
struct CardJudgment {
    card_id: String,
    query_id: String,
    query_category: String,
    query_text: String,
    relevant_differing_chunks: Vec<JudgedChunk>,
    blinded_preference_at_10: String,
    blinded_preference_at_20: String,
    blinded_preference_at_100: String,
    negation_qualification_assessment: String,
    identifier_version_assessment: String,
    card_assessment_note: String,
}

#[derive(Debug, Deserialize)]
struct FrozenJudgmentsFile {
    frozen_before_unblinding: bool,
    cards_count: usize,
    judgments: Vec<CardJudgment>,
}

#[allow(dead_code)]
#[derive(Debug, Deserialize)]
struct ProxyEvalRow {
    card_id: String,
    unblinded_outcome: String,
    unblinded_delta_dcg: f64,
    unblinded_delta_relevant_hits: isize,
}

#[derive(Debug, Deserialize)]
struct ProxyEvalReport {
    gate_b_blinded_evaluations: Vec<ProxyEvalRow>,
}

#[derive(Clone, Debug, Serialize)]
struct CutoffOutcome {
    cutoff_k: usize,
    diff_cards_in_cutoff: usize,
    prevalence_pct_of_200_queries: f64,
    reviewer_pref_revc_better: usize,
    reviewer_pref_tie: usize,
    reviewer_pref_l0_better: usize,
    dcg_revc_wins: usize,
    dcg_ties: usize,
    dcg_l0_wins: usize,
    net_relevant_hits_delta: isize,
    net_highly_relevant_hits_delta: isize,
    mean_delta_dcg_over_diff_cards: f64,
    by_category: BTreeMap<String, CategoryCutoffOutcome>,
}

#[derive(Clone, Debug, Default, Serialize)]
struct CategoryCutoffOutcome {
    diff_cards: usize,
    reviewer_pref_revc_better: usize,
    reviewer_pref_tie: usize,
    reviewer_pref_l0_better: usize,
    dcg_revc_wins: usize,
    dcg_ties: usize,
    dcg_l0_wins: usize,
    net_relevant_hits_delta: isize,
    net_highly_relevant_hits_delta: isize,
    mean_delta_dcg: f64,
}

#[derive(Clone, Debug, Serialize)]
struct UnblindedCardRecord {
    card_id: String,
    query_id: String,
    query_category: String,
    query_text: String,
    earliest_diff_stratum: String,
    top10_differs: bool,
    top20_differs: bool,
    top100_differs: bool,
    arm_a_was_revc: bool,
    relevant_differing_chunks_count: usize,
    pref_at_10_unblinded: &'static str,
    pref_at_20_unblinded: &'static str,
    pref_at_100_unblinded: &'static str,
    delta_dcg_at_10: f64,
    delta_dcg_at_20: f64,
    delta_dcg_at_100: f64,
    delta_rel_hits_at_10: isize,
    delta_rel_hits_at_20: isize,
    delta_rel_hits_at_100: isize,
    delta_high_rel_hits_at_100: isize,
    negation_qualification_assessment: String,
    identifier_version_assessment: String,
    card_assessment_note: String,
    prior_proxy_diagnostic_outcome: String,
    prior_proxy_diagnostic_delta_dcg: f64,
}

#[derive(Debug, Serialize)]
struct IndependentReviewReport {
    schema: &'static str,
    frozen_packet_sha256: &'static str,
    frozen_judgments_sha256: &'static str,
    frozen_before_unblinding: bool,
    total_queries_screened: usize,
    rank_diff_prevalence: serde_json::Value,
    independent_outcomes_at_10: CutoffOutcome,
    independent_outcomes_at_20: CutoffOutcome,
    independent_outcomes_at_100: CutoffOutcome,
    negation_qualification_fidelity: serde_json::Value,
    identifier_version_fidelity: serde_json::Value,
    proxy_vs_independent_audit: serde_json::Value,
    unblinded_cards: Vec<UnblindedCardRecord>,
}

fn unblind_pref(pref: &str, arm_a_is_revc: bool) -> &'static str {
    match (pref, arm_a_is_revc) {
        ("Arm_A", true) | ("Arm_B", false) => "RevC_Better",
        ("Arm_B", true) | ("Arm_A", false) => "IncumbentL0_Better",
        _ => "Tie",
    }
}

fn dcg_gain(grade: u8) -> f64 {
    ((1u32 << grade) - 1) as f64
}

fn compute_diff_deltas_at_k(
    sheet_card: &SheetCard,
    grade_map: &HashMap<u64, u8>,
    arm_a_is_revc: bool,
    k: usize,
) -> (f64, isize, isize) {
    let mut revc_dcg = 0.0;
    let mut l0_dcg = 0.0;
    let mut revc_rel = 0isize;
    let mut l0_rel = 0isize;
    let mut revc_high = 0isize;
    let mut l0_high = 0isize;

    for ch in &sheet_card.differing_chunks {
        let g = grade_map.get(&ch.chunk_id).copied().unwrap_or(0);
        if g == 0 {
            continue;
        }
        let gain = dcg_gain(g);
        let (revc_rank, l0_rank) = if arm_a_is_revc {
            (ch.rank_in_arm_a, ch.rank_in_arm_b)
        } else {
            (ch.rank_in_arm_b, ch.rank_in_arm_a)
        };
        if let Some(r) = revc_rank.filter(|&r| r <= k) {
            revc_dcg += gain / ((r as f64 + 1.0).log2());
            revc_rel += 1;
            if g >= 2 {
                revc_high += 1;
            }
        }
        if let Some(r) = l0_rank.filter(|&r| r <= k) {
            l0_dcg += gain / ((r as f64 + 1.0).log2());
            l0_rel += 1;
            if g >= 2 {
                l0_high += 1;
            }
        }
    }
    (revc_dcg - l0_dcg, revc_rel - l0_rel, revc_high - l0_high)
}

fn summarize_cutoff(
    records: &[&UnblindedCardRecord],
    cutoff_k: usize,
    total_queries: usize,
) -> CutoffOutcome {
    let mut pref_revc = 0usize;
    let mut pref_tie = 0usize;
    let mut pref_l0 = 0usize;
    let mut dcg_revc = 0usize;
    let mut dcg_tie = 0usize;
    let mut dcg_l0 = 0usize;
    let mut net_rel = 0isize;
    let mut net_high = 0isize;
    let mut sum_dcg = 0.0;
    let mut by_cat: BTreeMap<String, CategoryCutoffOutcome> = BTreeMap::new();

    for r in records {
        let (pref, ddcg, drel, dhigh) = match cutoff_k {
            10 => (
                r.pref_at_10_unblinded,
                r.delta_dcg_at_10,
                r.delta_rel_hits_at_10,
                0,
            ),
            20 => (
                r.pref_at_20_unblinded,
                r.delta_dcg_at_20,
                r.delta_rel_hits_at_20,
                0,
            ),
            _ => (
                r.pref_at_100_unblinded,
                r.delta_dcg_at_100,
                r.delta_rel_hits_at_100,
                r.delta_high_rel_hits_at_100,
            ),
        };
        let cat = by_cat.entry(r.query_category.clone()).or_default();
        cat.diff_cards += 1;
        match pref {
            "RevC_Better" => {
                pref_revc += 1;
                cat.reviewer_pref_revc_better += 1;
            }
            "IncumbentL0_Better" => {
                pref_l0 += 1;
                cat.reviewer_pref_l0_better += 1;
            }
            _ => {
                pref_tie += 1;
                cat.reviewer_pref_tie += 1;
            }
        }
        if ddcg > 1e-9 {
            dcg_revc += 1;
            cat.dcg_revc_wins += 1;
        } else if ddcg < -1e-9 {
            dcg_l0 += 1;
            cat.dcg_l0_wins += 1;
        } else {
            dcg_tie += 1;
            cat.dcg_ties += 1;
        }
        net_rel += drel;
        net_high += dhigh;
        sum_dcg += ddcg;
        cat.net_relevant_hits_delta += drel;
        cat.net_highly_relevant_hits_delta += dhigh;
        cat.mean_delta_dcg += ddcg;
    }

    for cat in by_cat.values_mut() {
        if cat.diff_cards > 0 {
            cat.mean_delta_dcg /= cat.diff_cards as f64;
        }
    }

    CutoffOutcome {
        cutoff_k,
        diff_cards_in_cutoff: records.len(),
        prevalence_pct_of_200_queries: (records.len() as f64) * 100.0 / (total_queries as f64),
        reviewer_pref_revc_better: pref_revc,
        reviewer_pref_tie: pref_tie,
        reviewer_pref_l0_better: pref_l0,
        dcg_revc_wins: dcg_revc,
        dcg_ties: dcg_tie,
        dcg_l0_wins: dcg_l0,
        net_relevant_hits_delta: net_rel,
        net_highly_relevant_hits_delta: net_high,
        mean_delta_dcg_over_diff_cards: if records.is_empty() {
            0.0
        } else {
            sum_dcg / (records.len() as f64)
        },
        by_category: by_cat,
    }
}

fn main() -> Result<()> {
    let results_dir =
        PathBuf::from(r"c:\code land\clean-rust\experiments\phoenix-qps-revc-integration\results");
    let packet_bytes = fs::read(results_dir.join("gate_b_blinded_rank_diff_packet.json"))?;
    assert_eq!(sha256_hex(&packet_bytes), FROZEN_PACKET_SHA256);
    let packet: FrozenPacket = serde_json::from_slice(&packet_bytes)?;

    let judgment_bytes =
        fs::read(results_dir.join("gate_b_47_cards_frozen_blinded_judgments.json"))?;
    assert_eq!(sha256_hex(&judgment_bytes), FROZEN_JUDGMENTS_SHA256);
    let judgments_file: FrozenJudgmentsFile = serde_json::from_slice(&judgment_bytes)?;
    assert!(judgments_file.frozen_before_unblinding);
    assert_eq!(judgments_file.cards_count, 47);

    let sheet: ReviewSheet = serde_json::from_reader(File::open(
        results_dir.join("gate_b_47_cards_blinded_review_sheet.json"),
    )?)?;
    assert_eq!(sheet.cards_count, 47);

    let proxy: ProxyEvalReport =
        serde_json::from_reader(File::open(results_dir.join("gate_ab_shadow_eval.json"))?)?;

    let mut cards = Vec::with_capacity(47);
    let mut neg_pass = 0usize;
    let mut neg_fail = 0usize;
    let mut neg_na = 0usize;
    let mut id_pass = 0usize;
    let mut id_fail = 0usize;
    let mut id_na = 0usize;
    let mut proxy_disagreed_cards = 0usize;

    for i in 0..47 {
        let key = &packet.sealed_unblinding_key[i];
        let sh = &sheet.cards[i];
        let j = &judgments_file.judgments[i];
        let pr = &proxy.gate_b_blinded_evaluations[i];
        assert_eq!(key.card_id, sh.card_id);
        assert_eq!(key.card_id, j.card_id);
        assert_eq!(key.card_id, pr.card_id);
        assert_eq!(key.query_id, sh.query_id);
        assert_eq!(key.query_id, j.query_id);

        let mut grade_map = HashMap::new();
        for jc in &j.relevant_differing_chunks {
            grade_map.insert(jc.chunk_id, jc.grade);
        }

        let (ddcg10, drel10, _) = compute_diff_deltas_at_k(sh, &grade_map, key.arm_a_is_revc, 10);
        let (ddcg20, drel20, _) = compute_diff_deltas_at_k(sh, &grade_map, key.arm_a_is_revc, 20);
        let (ddcg100, drel100, dhigh100) =
            compute_diff_deltas_at_k(sh, &grade_map, key.arm_a_is_revc, 100);

        let p10 = unblind_pref(&j.blinded_preference_at_10, key.arm_a_is_revc);
        let p20 = unblind_pref(&j.blinded_preference_at_20, key.arm_a_is_revc);
        let p100 = unblind_pref(&j.blinded_preference_at_100, key.arm_a_is_revc);

        if j.negation_qualification_assessment.starts_with("Pass") {
            neg_pass += 1;
        } else if j.negation_qualification_assessment.starts_with("Fail") {
            neg_fail += 1;
        } else {
            neg_na += 1;
        }
        if j.identifier_version_assessment.starts_with("Pass") {
            id_pass += 1;
        } else if j.identifier_version_assessment.starts_with("Fail") {
            id_fail += 1;
        } else {
            id_na += 1;
        }

        let indep_sign_100 = if ddcg100 > 1e-9 {
            "RevC_Win"
        } else if ddcg100 < -1e-9 {
            "RevC_Loss"
        } else {
            "Tie"
        };
        if indep_sign_100 != pr.unblinded_outcome {
            proxy_disagreed_cards += 1;
        }

        cards.push(UnblindedCardRecord {
            card_id: j.card_id.clone(),
            query_id: j.query_id.clone(),
            query_category: j.query_category.clone(),
            query_text: j.query_text.clone(),
            earliest_diff_stratum: sh.earliest_diff_stratum.clone(),
            top10_differs: sh.top10_differs,
            top20_differs: sh.top20_differs,
            top100_differs: sh.top100_differs,
            arm_a_was_revc: key.arm_a_is_revc,
            relevant_differing_chunks_count: j.relevant_differing_chunks.len(),
            pref_at_10_unblinded: p10,
            pref_at_20_unblinded: p20,
            pref_at_100_unblinded: p100,
            delta_dcg_at_10: ddcg10,
            delta_dcg_at_20: ddcg20,
            delta_dcg_at_100: ddcg100,
            delta_rel_hits_at_10: drel10,
            delta_rel_hits_at_20: drel20,
            delta_rel_hits_at_100: drel100,
            delta_high_rel_hits_at_100: dhigh100,
            negation_qualification_assessment: j.negation_qualification_assessment.clone(),
            identifier_version_assessment: j.identifier_version_assessment.clone(),
            card_assessment_note: j.card_assessment_note.clone(),
            prior_proxy_diagnostic_outcome: pr.unblinded_outcome.clone(),
            prior_proxy_diagnostic_delta_dcg: pr.unblinded_delta_dcg,
        });
    }

    let c10: Vec<&UnblindedCardRecord> = cards.iter().filter(|c| c.top10_differs).collect();
    let c20: Vec<&UnblindedCardRecord> = cards.iter().filter(|c| c.top20_differs).collect();
    let c100: Vec<&UnblindedCardRecord> = cards.iter().filter(|c| c.top100_differs).collect();

    let out10 = summarize_cutoff(&c10, 10, packet.total_queries_screened);
    let out20 = summarize_cutoff(&c20, 20, packet.total_queries_screened);
    let out100 = summarize_cutoff(&c100, 100, packet.total_queries_screened);

    let report = IndependentReviewReport {
        schema: "phoenix_qps_revc_gate_b_independent_unblinded_report_v1",
        frozen_packet_sha256: FROZEN_PACKET_SHA256,
        frozen_judgments_sha256: FROZEN_JUDGMENTS_SHA256,
        frozen_before_unblinding: judgments_file.frozen_before_unblinding,
        total_queries_screened: packet.total_queries_screened,
        rank_diff_prevalence: serde_json::json!({
            "total_queries": packet.total_queries_screened,
            "top8_diff_queries": 0,
            "top8_diff_pct": 0.0,
            "top10_diff_queries": out10.diff_cards_in_cutoff,
            "top10_diff_pct": out10.prevalence_pct_of_200_queries,
            "top20_diff_queries": out20.diff_cards_in_cutoff,
            "top20_diff_pct": out20.prevalence_pct_of_200_queries,
            "top100_diff_queries": out100.diff_cards_in_cutoff,
            "top100_diff_pct": out100.prevalence_pct_of_200_queries,
        }),
        independent_outcomes_at_10: out10.clone(),
        independent_outcomes_at_20: out20.clone(),
        independent_outcomes_at_100: out100.clone(),
        negation_qualification_fidelity: serde_json::json!({
            "pass_cards": neg_pass,
            "fail_cards": neg_fail,
            "na_cards": neg_na,
        }),
        identifier_version_fidelity: serde_json::json!({
            "pass_cards": id_pass,
            "fail_cards": id_fail,
            "na_cards": id_na,
        }),
        proxy_vs_independent_audit: serde_json::json!({
            "prior_proxy_top100_summary": "27W / 13T / 7L (automated concept-group substring scorer)",
            "cards_where_independent_top100_outcome_disagreed_with_proxy": proxy_disagreed_cards,
        }),
        unblinded_cards: cards,
    };

    let out_path = results_dir.join("gate_b_independent_unblinded_report.json");
    serde_json::to_writer_pretty(File::create(&out_path)?, &report)?;

    println!(
        "@10  ({} diffs = {:.1}% of 200): Pref RevC={} Tie={} L0={} | DCG W={} T={} L={} | NetRel={:+} MeanΔDCG={:+.4}",
        out10.diff_cards_in_cutoff, out10.prevalence_pct_of_200_queries,
        out10.reviewer_pref_revc_better, out10.reviewer_pref_tie, out10.reviewer_pref_l0_better,
        out10.dcg_revc_wins, out10.dcg_ties, out10.dcg_l0_wins,
        out10.net_relevant_hits_delta, out10.mean_delta_dcg_over_diff_cards
    );
    println!(
        "@20  ({} diffs = {:.1}% of 200): Pref RevC={} Tie={} L0={} | DCG W={} T={} L={} | NetRel={:+} MeanΔDCG={:+.4}",
        out20.diff_cards_in_cutoff, out20.prevalence_pct_of_200_queries,
        out20.reviewer_pref_revc_better, out20.reviewer_pref_tie, out20.reviewer_pref_l0_better,
        out20.dcg_revc_wins, out20.dcg_ties, out20.dcg_l0_wins,
        out20.net_relevant_hits_delta, out20.mean_delta_dcg_over_diff_cards
    );
    println!(
        "@100 ({} diffs = {:.1}% of 200): Pref RevC={} Tie={} L0={} | DCG W={} T={} L={} | NetRel={:+} NetHighRel={:+} MeanΔDCG={:+.4}",
        out100.diff_cards_in_cutoff, out100.prevalence_pct_of_200_queries,
        out100.reviewer_pref_revc_better, out100.reviewer_pref_tie, out100.reviewer_pref_l0_better,
        out100.dcg_revc_wins, out100.dcg_ties, out100.dcg_l0_wins,
        out100.net_relevant_hits_delta, out100.net_highly_relevant_hits_delta, out100.mean_delta_dcg_over_diff_cards
    );
    println!(
        "Negation/Qual fidelity: Pass={} Fail={} NA={} | Identifier/Version fidelity: Pass={} Fail={} NA={} | Proxy-vs-Independent top100 outcome disagreements: {}/47",
        neg_pass, neg_fail, neg_na, id_pass, id_fail, id_na, proxy_disagreed_cards
    );
    println!(
        "Wrote independent unblinded report to {}",
        out_path.display()
    );
    Ok(())
}
