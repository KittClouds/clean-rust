//! Generates the strictly arm-blinded review evidence sheet
//! (`results/gate_b_47_cards_blinded_review_sheet.json`) from the frozen 47-card packet
//! (`results/gate_b_blinded_rank_diff_packet.json`, SHA-256 `6533d8e5...`).
//!
//! Strips all unblinding keys, `origin_route`, and `candidate_id` metadata.
//! For each of the 47 rank-diff cards, emits every unique candidate chunk whose rank in
//! `Arm A` differs from its rank in `Arm B` across top-100 (`rank_in_arm_a != rank_in_arm_b`),
//! sorted deterministically by `chunk_id` so chunk ordering itself reveals no arm identity,
//! together with the verified expanded source excerpt.

use std::collections::{BTreeMap, HashSet};
use std::fs::{self, File};
use std::path::{Path, PathBuf};

use anyhow::Result;
use phoenix_qps_revc_adapter::{
    expand_candidate_context, sha256_hex, AdapterSearchScratch, CandidateOriginRoute,
    ChunkingConfig, ContextExpansionConfig, InMemorySourceStore, PhoenixQpsRevCAdapter,
    PhoenixRetrievalConfig, RetrievalMode, RetrievedCandidate, SourceDocument,
};
use serde::{Deserialize, Serialize};

#[derive(Debug, Deserialize)]
struct DeserializedBlindedCard {
    card_id: String,
    query_id: String,
    query_category: String,
    query_text: String,
    diff_stratum: String,
}

#[derive(Debug, Deserialize)]
struct DeserializedKeyEntry {
    card_id: String,
    arm_a_is_revc: bool,
}

#[derive(Debug, Deserialize)]
struct FrozenBlindedPacket {
    blinding_seed: String,
    blinded_cards_count: usize,
    blinded_cards: Vec<DeserializedBlindedCard>,
    sealed_unblinding_key: Vec<DeserializedKeyEntry>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BlindedReviewChunkEvidence {
    pub chunk_id: u64,
    pub source_id: String,
    pub source_uri: String,
    pub title: String,
    pub byte_start: usize,
    pub byte_end: usize,
    pub was_chunked: bool,
    pub rank_in_arm_a: Option<usize>,
    pub rank_in_arm_b: Option<usize>,
    pub verified_expanded_excerpt: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BlindedReviewCardSheet {
    pub card_id: String,
    pub query_id: String,
    pub query_category: String,
    pub query_text: String,
    pub earliest_diff_stratum: String,
    pub top10_differs: bool,
    pub top20_differs: bool,
    pub top100_differs: bool,
    pub differing_chunks: Vec<BlindedReviewChunkEvidence>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BlindedReviewSheet {
    pub schema: String,
    pub frozen_source_packet_sha256: String,
    pub instructions_for_independent_reviewer: String,
    pub cards_count: usize,
    pub cards: Vec<BlindedReviewCardSheet>,
}

fn collect_genuine_phoenix_sources_sha256(
    root: &Path,
) -> Result<(Vec<SourceDocument>, InMemorySourceStore)> {
    let scan_roots = [
        "docs",
        "phoenix-native",
        "rust",
        "program-infrastructure",
        "experiments",
    ];
    let skip_dir_sub = [
        "target",
        ".cargo-target",
        "site-packages",
        ".kammi-dev",
        "node_modules",
        "__pycache__",
        "cache",
        "artifacts",
        "results",
        "validation",
        "held_out",
        "heldout",
        ".venv",
        "venv",
        "dist",
        "phoenix-qps-revc-integration",
    ];
    let mut paths = Vec::new();
    let mut stack: Vec<PathBuf> = scan_roots
        .iter()
        .map(|s| root.join(s))
        .filter(|p| p.is_dir())
        .collect();
    while let Some(dir) = stack.pop() {
        let Ok(rd) = fs::read_dir(&dir) else {
            continue;
        };
        for entry in rd.flatten() {
            let p = entry.path();
            let name_low = entry.file_name().to_string_lossy().to_lowercase();
            if p.is_dir() {
                if !skip_dir_sub.iter().any(|s| name_low.contains(s)) {
                    stack.push(p);
                }
            } else if p.is_file() {
                if name_low.contains("validation")
                    || name_low.contains("held_out")
                    || name_low.contains("heldout")
                    || name_low.contains("beir")
                {
                    continue;
                }
                let ext = p
                    .extension()
                    .and_then(|e| e.to_str())
                    .map(|s| s.to_lowercase())
                    .unwrap_or_default();
                if !(ext == "md" || ext == "txt" || ext == "rs") {
                    continue;
                }
                if let Ok(meta) = entry.metadata() {
                    if meta.len() >= 4_096 {
                        paths.push(p);
                    }
                }
            }
        }
    }
    paths.sort();

    let mut seen: HashSet<(usize, String)> = HashSet::new();
    let mut out = Vec::new();
    let mut mem_store = InMemorySourceStore::new();

    for p in paths {
        let Ok(bytes) = fs::read(&p) else {
            continue;
        };
        if bytes.len() < 4_096 {
            continue;
        }
        let Ok(text) = String::from_utf8(bytes.clone()) else {
            continue;
        };
        let digest = sha256_hex(&bytes);
        if !seen.insert((bytes.len(), digest.clone())) {
            continue;
        }
        let rel = p
            .strip_prefix(root)
            .unwrap_or(&p)
            .to_string_lossy()
            .replace('\\', "/");
        let title = p
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("record")
            .to_string();
        mem_store.insert(rel.clone(), bytes);
        out.push(SourceDocument {
            source_id: format!("phx-src-{:04}", out.len()),
            source_uri: rel,
            source_sha256: digest,
            title,
            body: text,
        });
    }
    Ok((out, mem_store))
}

fn build_relevant_window_excerpt(query: &str, full_text: &str, max_chars: usize) -> String {
    let q_terms: Vec<String> = query
        .split(|c: char| !c.is_alphanumeric() && c != '-' && c != '_' && c != '.')
        .filter(|w| w.len() >= 3)
        .map(|w| w.to_lowercase())
        .collect();
    let low = full_text.to_lowercase();

    // Find the first occurrence of the rarest/longest query token in full_text
    let mut best_pos = 0usize;
    let mut best_len = 0usize;
    for t in &q_terms {
        if t.len() > best_len {
            if let Some(pos) = low.find(t.as_str()) {
                best_pos = pos;
                best_len = t.len();
            }
        }
    }

    let head: String = full_text.chars().take(320).collect();
    if best_pos <= 240 {
        let s: String = full_text.chars().take(max_chars).collect();
        return s.replace('\r', "");
    }

    let mut start = best_pos.saturating_sub(240);
    while start > 0 && !full_text.is_char_boundary(start) {
        start -= 1;
    }
    let window: String = full_text[start..]
        .chars()
        .take(max_chars.saturating_sub(340))
        .collect();
    format!(
        "{}\n...[offset {}]...\n{}",
        head.replace('\r', ""),
        start,
        window.replace('\r', "")
    )
}

fn main() -> Result<()> {
    let repo_root = PathBuf::from(r"c:\code land\clean-rust");
    let results_dir = repo_root
        .join("experiments")
        .join("phoenix-qps-revc-integration")
        .join("results");
    let packet_path = results_dir.join("gate_b_blinded_rank_diff_packet.json");
    let out_sheet_path = results_dir.join("gate_b_47_cards_blinded_review_sheet.json");

    let packet_bytes = fs::read(&packet_path)?;
    let packet_sha = sha256_hex(&packet_bytes);
    assert_eq!(
        packet_sha, "6533d8e590e6ac2abd7333868bf64adb716a2f9cf55ba2085470151e618276aa",
        "Frozen 47-card packet SHA-256 must remain unchanged!"
    );
    let packet: FrozenBlindedPacket = serde_json::from_slice(&packet_bytes)?;
    assert_eq!(packet.blinded_cards_count, 47);
    assert_eq!(
        packet.blinding_seed,
        "neon-gate-b-blinded-rank-diff-2026-11-23"
    );

    let (docs, mem_store) = collect_genuine_phoenix_sources_sha256(&repo_root)?;
    let adapter = PhoenixQpsRevCAdapter::build(&docs, ChunkingConfig::default())?;
    let mut sc = AdapterSearchScratch::for_adapter(&adapter);

    let cfg_l0 = PhoenixRetrievalConfig {
        mode: RetrievalMode::IncumbentL0,
        output_k: 100,
        ..Default::default()
    };
    let cfg_revc = PhoenixRetrievalConfig {
        mode: RetrievalMode::OptInRevC,
        output_k: 100,
        ..Default::default()
    };

    let mut card_sheets = Vec::with_capacity(packet.blinded_cards.len());
    for (card, key) in packet
        .blinded_cards
        .iter()
        .zip(packet.sealed_unblinding_key.iter())
    {
        assert_eq!(card.card_id, key.card_id);
        let resp_l0 = adapter.search(&card.query_text, &cfg_l0, &mut sc)?;
        let resp_revc = adapter.search(&card.query_text, &cfg_revc, &mut sc)?;

        let l0_ids: Vec<u64> = resp_l0
            .candidates
            .iter()
            .map(|c| c.candidate_chunk_id)
            .collect();
        let revc_ids: Vec<u64> = resp_revc
            .candidates
            .iter()
            .map(|c| c.candidate_chunk_id)
            .collect();

        let (arm_a_ids, arm_b_ids) = if key.arm_a_is_revc {
            (&revc_ids, &l0_ids)
        } else {
            (&l0_ids, &revc_ids)
        };

        let take_k = |v: &[u64], k: usize| -> Vec<u64> { v.iter().take(k).copied().collect() };
        let top10_differs = take_k(arm_a_ids, 10) != take_k(arm_b_ids, 10);
        let top20_differs = take_k(arm_a_ids, 20) != take_k(arm_b_ids, 20);
        let top100_differs = arm_a_ids != arm_b_ids;

        let mut rank_a_map: BTreeMap<u64, usize> = BTreeMap::new();
        for (i, &cid) in arm_a_ids.iter().enumerate() {
            rank_a_map.insert(cid, i + 1);
        }
        let mut rank_b_map: BTreeMap<u64, usize> = BTreeMap::new();
        for (i, &cid) in arm_b_ids.iter().enumerate() {
            rank_b_map.insert(cid, i + 1);
        }

        let mut all_cids: BTreeMap<u64, (Option<usize>, Option<usize>)> = BTreeMap::new();
        for (&cid, &ra) in &rank_a_map {
            let rb = rank_b_map.get(&cid).copied();
            if Some(ra) != rb {
                all_cids.insert(cid, (Some(ra), rb));
            }
        }
        for (&cid, &rb) in &rank_b_map {
            let ra = rank_a_map.get(&cid).copied();
            if ra != Some(rb) {
                all_cids.insert(cid, (ra, Some(rb)));
            }
        }

        let mut differing_chunks = Vec::with_capacity(all_cids.len());
        for (cid, (ra, rb)) in all_cids {
            let idx = cid as usize;
            let prov = adapter.chunk_provenance()[idx].clone();
            let title = adapter.chunk_texts()[idx].0.clone();
            let dummy = RetrievedCandidate {
                candidate_chunk_id: cid,
                rank: 1,
                l0_rank: None,
                l0_score: None,
                origin_route: CandidateOriginRoute::L0Incumbent,
                source_provenance: prov.clone(),
            };
            let exp =
                expand_candidate_context(&dummy, &mem_store, ContextExpansionConfig::default());
            assert!(exp.is_verified_and_interpretable());
            let excerpt =
                build_relevant_window_excerpt(&card.query_text, &exp.full_expanded_text(), 900);
            differing_chunks.push(BlindedReviewChunkEvidence {
                chunk_id: cid,
                source_id: prov.source_id,
                source_uri: prov.source_uri,
                title,
                byte_start: prov.byte_start,
                byte_end: prov.byte_end,
                was_chunked: prov.was_chunked,
                rank_in_arm_a: ra,
                rank_in_arm_b: rb,
                verified_expanded_excerpt: excerpt,
            });
        }

        card_sheets.push(BlindedReviewCardSheet {
            card_id: card.card_id.clone(),
            query_id: card.query_id.clone(),
            query_category: card.query_category.clone(),
            query_text: card.query_text.clone(),
            earliest_diff_stratum: card.diff_stratum.to_string(),
            top10_differs,
            top20_differs,
            top100_differs,
            differing_chunks,
        });
    }

    let sheet = BlindedReviewSheet {
        schema: "phoenix_qps_revc_gate_b_blinded_review_sheet_v1".to_string(),
        frozen_source_packet_sha256: packet_sha,
        instructions_for_independent_reviewer: "Arm-blinded semantic relevance review of all 47 rank-diff cards. Grade each differing chunk on semantic relevance (0=Non-Relevant or self-referential query-list fixture; 1=Partially Relevant subsystem context; 2=Directly Relevant authoritative code/documentation answering the query) and record explicit assessments for negation/qualification fidelity, exact identifier/version fidelity, and pairwise arm preference at @10, @20, and @100 BEFORE unblinding.".to_string(),
        cards_count: card_sheets.len(),
        cards: card_sheets,
    };

    serde_json::to_writer_pretty(File::create(&out_sheet_path)?, &sheet)?;
    println!(
        "Wrote arm-blinded review sheet ({} cards) to {}",
        sheet.cards_count,
        out_sheet_path.display()
    );

    // Also emit a compact key-diff digest containing for each of the 47 cards:
    // - all chunks differing in top-10 or top-20 (`rank_a <= 20 || rank_b <= 20`)
    // - all chunks uniquely in Arm A top-100 or uniquely in Arm B top-100 (`rank_a.is_none() || rank_b.is_none()`)
    //   (i.e. chunks newly admitted into top-100 by one arm vs. chunks displaced from top-100 by the other arm,
    //   excluding pure +1/+2 passive rank shifts inside 21..=100).
    let mut key_cards = Vec::with_capacity(sheet.cards.len());
    let mut total_key_chunks = 0usize;
    for c in &sheet.cards {
        let key_chunks: Vec<BlindedReviewChunkEvidence> = c
            .differing_chunks
            .iter()
            .filter(|ch| {
                let in_top20 = ch.rank_in_arm_a.map(|r| r <= 20).unwrap_or(false)
                    || ch.rank_in_arm_b.map(|r| r <= 20).unwrap_or(false);
                let in_sym_diff_100 = ch.rank_in_arm_a.is_none() || ch.rank_in_arm_b.is_none();
                in_top20 || in_sym_diff_100
            })
            .cloned()
            .collect();
        total_key_chunks += key_chunks.len();
        key_cards.push(BlindedReviewCardSheet {
            card_id: c.card_id.clone(),
            query_id: c.query_id.clone(),
            query_category: c.query_category.clone(),
            query_text: c.query_text.clone(),
            earliest_diff_stratum: c.earliest_diff_stratum.clone(),
            top10_differs: c.top10_differs,
            top20_differs: c.top20_differs,
            top100_differs: c.top100_differs,
            differing_chunks: key_chunks,
        });
    }
    let key_sheet = BlindedReviewSheet {
        schema: "phoenix_qps_revc_gate_b_blinded_key_diff_digest_v1".to_string(),
        frozen_source_packet_sha256: sheet.frozen_source_packet_sha256.clone(),
        instructions_for_independent_reviewer:
            "Compact arm-blinded key-diff digest for all 47 rank-diff cards (all top-20 rank diffs + all top-100 symmetric set diffs, excluding passive rank-shift cascades in slots 21..=100)."
                .to_string(),
        cards_count: key_cards.len(),
        cards: key_cards,
    };
    let out_key_path = results_dir.join("gate_b_47_cards_key_diff_digest.json");
    serde_json::to_writer_pretty(File::create(&out_key_path)?, &key_sheet)?;
    println!(
        "Wrote compact arm-blinded key-diff digest ({} cards, {} key differing chunks) to {}",
        key_sheet.cards_count,
        total_key_chunks,
        out_key_path.display()
    );

    // Also emit a compact human-readable text file of all 47 cards and all differing chunks
    // (100% blinded, zero unblinding keys) for rapid semantic inspection.
    use std::fmt::Write as _;
    let mut txt = String::with_capacity(256 * 1024);
    for c in &sheet.cards {
        let _ = writeln!(
            &mut txt,
            "=== {} | {} | cat={} | top10={} top20={} top100={} ===\nQUERY: {}",
            c.card_id,
            c.query_id,
            c.query_category,
            c.top10_differs,
            c.top20_differs,
            c.top100_differs,
            c.query_text
        );
        for ch in &c.differing_chunks {
            let ra = ch
                .rank_in_arm_a
                .map(|r| r.to_string())
                .unwrap_or_else(|| "-".to_string());
            let rb = ch
                .rank_in_arm_b
                .map(|r| r.to_string())
                .unwrap_or_else(|| "-".to_string());
            let snip: String = ch
                .verified_expanded_excerpt
                .replace('\n', " ")
                .chars()
                .take(260)
                .collect();
            let _ = writeln!(
                &mut txt,
                "  chunk={:4} | ArmA={:>3} ArmB={:>3} | {} [{}-{}] | {}",
                ch.chunk_id, ra, rb, ch.source_uri, ch.byte_start, ch.byte_end, snip
            );
        }
        let _ = writeln!(&mut txt);
    }
    let out_txt_path = results_dir.join("gate_b_47_cards_all_diffs_compact.txt");
    fs::write(&out_txt_path, txt)?;
    println!(
        "Wrote compact blinded text summary to {}",
        out_txt_path.display()
    );
    Ok(())
}
