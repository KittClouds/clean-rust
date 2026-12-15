//! Real QpsIndex 36-case Phoenix DEV Adversarial Audit binary.
//!
//! Indexes all 36 `target_doc`s from `phoenix_dev_adversarial_suite.jsonl` in unmodified
//! `phoenix_lexical_qps::QpsIndex` (`MAXIMUM_QUERY_GROUPS = 128`) and compares literal `L0`
//! search against pre-generated validated alternates for each arm.

use std::collections::HashMap;
use std::env;
use std::fs::File;
use std::io::{BufRead, BufReader};
use std::path::PathBuf;

use anyhow::Result;
use phoenix_lexical_qps::{
    DocumentInput, Expansion, FieldConfig, QpsBuilder, QpsConfig, QueryGroup, SearchHit,
    SearchScratch, MAXIMUM_QUERY_GROUPS,
};
use serde::{Deserialize, Serialize};

#[allow(dead_code)]
#[derive(Debug, Deserialize)]
struct AdvSuiteCase {
    id: String,
    category: String,
    expected_gate: String,
    focal: String,
    proposal: String,
    query: String,
    target_doc: String,
    notes: String,
}

#[derive(Debug, Deserialize)]
struct AdvAltRow {
    id: String,
    #[serde(default)]
    alternates: Vec<String>,
}

#[derive(Debug, Serialize)]
struct CaseArmEval {
    alternates: Vec<String>,
    alt_retrieved_target: bool,
    alt_target_rank: Option<usize>,
    alt_target_score: f32,
    alt_top_hit_id: Option<String>,
    alt_top_score: f32,
    alt_any_hit: bool,
}

#[derive(Debug, Serialize)]
struct CaseEvalOut {
    id: String,
    category: String,
    expected_gate: String,
    l0_retrieved_target: bool,
    l0_target_rank: Option<usize>,
    l0_target_score: f32,
    l0_top_hit_id: Option<String>,
    l0_any_hit: bool,
    arms: HashMap<String, CaseArmEval>,
}

fn tokenize_literal_tokens(text: &str) -> Vec<String> {
    let mut tokens = Vec::new();
    for raw_chunk in text.split(|c: char| !(c.is_alphanumeric() || matches!(c, '_' | '-' | '.'))) {
        let span = raw_chunk.trim_matches(|c| c == '-' || c == '.');
        if span.is_empty() {
            continue;
        }
        let mut cur = String::new();
        for ch in span.chars() {
            if ch.is_alphanumeric() || ch == '_' {
                cur.extend(ch.to_lowercase());
            } else if !cur.is_empty() {
                tokens.push(std::mem::take(&mut cur));
            }
        }
        if !cur.is_empty() {
            tokens.push(cur);
        }
    }
    if tokens.len() > MAXIMUM_QUERY_GROUPS {
        tokens.truncate(MAXIMUM_QUERY_GROUPS);
    }
    tokens
}

fn run_qps(
    index: &phoenix_lexical_qps::QpsIndex,
    text: &str,
    scratch: &mut SearchScratch,
    hits: &mut Vec<SearchHit>,
) -> Result<Vec<(u64, f32)>> {
    let toks = tokenize_literal_tokens(text);
    if toks.is_empty() {
        return Ok(Vec::new());
    }
    let single_exps: Vec<[Expansion<'_>; 1]> = toks
        .iter()
        .map(|t| {
            [Expansion {
                term: t.as_str(),
                quality: 1.0,
            }]
        })
        .collect();
    let groups: Vec<QueryGroup<'_>> = single_exps
        .iter()
        .map(|e| QueryGroup { expansions: e })
        .collect();
    hits.clear();
    index.search_groups_into(&groups, 10, scratch, hits)?;
    Ok(hits.iter().map(|h| (h.external_id, h.score)).collect())
}

fn main() -> Result<()> {
    let args: Vec<String> = env::args().collect();
    let mut suite_path = PathBuf::from(
        r"c:\code land\clean-rust\experiments\phoenix-contextual-retrieval-00\artifacts\phoenix_dev_adversarial_suite.jsonl",
    );
    let mut cpu_alts_path = PathBuf::from(
        r"c:\code land\clean-rust\experiments\phoenix-contextual-retrieval-02\cache\adv_36_cpu_alts.json",
    );
    let mut lfm3_alts_path = PathBuf::from(
        r"c:\code land\clean-rust\experiments\phoenix-contextual-retrieval-02\cache\adv_36_lfm3_alts.json",
    );
    let mut out_path = PathBuf::from(
        r"c:\code land\clean-rust\experiments\phoenix-contextual-retrieval-02\results\adv_36_qps_raw.json",
    );

    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--suite" => {
                i += 1;
                suite_path = PathBuf::from(&args[i]);
            }
            "--cpu-alts" => {
                i += 1;
                cpu_alts_path = PathBuf::from(&args[i]);
            }
            "--lfm3-alts" => {
                i += 1;
                lfm3_alts_path = PathBuf::from(&args[i]);
            }
            "--out" => {
                i += 1;
                out_path = PathBuf::from(&args[i]);
            }
            other => anyhow::bail!("Unknown arg: {other}"),
        }
        i += 1;
    }

    let mut cases = Vec::new();
    for line in BufReader::new(File::open(&suite_path)?).lines() {
        let l = line?;
        if !l.trim().is_empty() {
            cases.push(serde_json::from_str::<AdvSuiteCase>(&l)?);
        }
    }

    let cpu_file: HashMap<String, Vec<AdvAltRow>> =
        serde_json::from_reader(BufReader::new(File::open(&cpu_alts_path)?))?;
    let mut cpu_map: HashMap<String, HashMap<String, Vec<String>>> = HashMap::new();
    for (arm_name, rows) in cpu_file {
        for r in rows {
            cpu_map
                .entry(r.id)
                .or_default()
                .insert(arm_name.clone(), r.alternates);
        }
    }

    let mut lfm3_map: HashMap<String, Vec<String>> = HashMap::new();
    if lfm3_alts_path.exists() {
        let lfm3_rows: Vec<AdvAltRow> =
            serde_json::from_reader(BufReader::new(File::open(&lfm3_alts_path)?))?;
        for r in lfm3_rows {
            lfm3_map.insert(r.id, r.alternates);
        }
    }

    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let config = QpsConfig {
        maximum_query_groups: MAXIMUM_QUERY_GROUPS,
        ..QpsConfig::default()
    };
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
    for (idx, c) in cases.iter().enumerate() {
        builder.insert(DocumentInput {
            external_id: idx as u64,
            fields: &["", c.target_doc.as_str()],
        })?;
    }
    let index = builder.build()?;
    let mut scratch = SearchScratch::with_document_capacity(cases.len(), MAXIMUM_QUERY_GROUPS);
    let mut hits = Vec::new();

    let arm_names = [
        "A1_Morph_Decompound",
        "A2_Salient_Distill",
        "A3_Phrase_Term_Strict",
        "A3_Phrase_Term_Bio",
        "A123_Combined_CPU",
        "A4_LFM3_Paraphrase",
        "A123_plus_A4",
    ];

    let mut results = Vec::with_capacity(cases.len());
    for (idx, c) in cases.iter().enumerate() {
        let l0_hits = run_qps(&index, &c.query, &mut scratch, &mut hits)?;
        let l0_target_pos = l0_hits.iter().position(|&(d, _)| d == idx as u64);
        let l0_target_score = l0_target_pos.map(|p| l0_hits[p].1).unwrap_or(0.0);
        let l0_top_hit_id = l0_hits.first().map(|&(d, _)| cases[d as usize].id.clone());

        let empty_arms = HashMap::new();
        let cpu_arms = cpu_map.get(&c.id).unwrap_or(&empty_arms);
        let a4_alts = lfm3_map.get(&c.id).cloned().unwrap_or_default();

        let mut arms_out = HashMap::new();
        for arm in arm_names {
            let alts: Vec<String> = if arm == "A4_LFM3_Paraphrase" {
                a4_alts.clone()
            } else if arm == "A123_plus_A4" {
                let mut comb = Vec::new();
                for a in &a4_alts {
                    if !comb.contains(a) {
                        comb.push(a.clone());
                    }
                }
                if let Some(c_alts) = cpu_arms.get("A123_Combined_CPU") {
                    for a in c_alts {
                        if !comb.contains(a) {
                            comb.push(a.clone());
                        }
                        if comb.len() >= 2 {
                            break;
                        }
                    }
                }
                comb.into_iter().take(2).collect()
            } else {
                cpu_arms.get(arm).cloned().unwrap_or_default()
            };

            let mut best_map: HashMap<u64, f32> = HashMap::new();
            for alt_txt in alts.iter().take(2) {
                let res = run_qps(&index, alt_txt, &mut scratch, &mut hits)?;
                for (d, sc) in res {
                    best_map
                        .entry(d)
                        .and_modify(|e| {
                            if sc > *e {
                                *e = sc;
                            }
                        })
                        .or_insert(sc);
                }
            }
            let mut merged: Vec<(u64, f32)> = best_map.into_iter().collect();
            merged.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
            merged.truncate(10);

            let pos = merged.iter().position(|&(d, _)| d == idx as u64);
            let sc = pos.map(|p| merged[p].1).unwrap_or(0.0);
            let top_id = merged.first().map(|&(d, _)| cases[d as usize].id.clone());
            let top_sc = merged.first().map(|&(_, s)| s).unwrap_or(0.0);

            arms_out.insert(
                arm.to_string(),
                CaseArmEval {
                    alternates: alts,
                    alt_retrieved_target: pos.is_some(),
                    alt_target_rank: pos.map(|p| p + 1),
                    alt_target_score: sc,
                    alt_top_hit_id: top_id,
                    alt_top_score: top_sc,
                    alt_any_hit: !merged.is_empty(),
                },
            );
        }

        results.push(CaseEvalOut {
            id: c.id.clone(),
            category: c.category.clone(),
            expected_gate: c.expected_gate.clone(),
            l0_retrieved_target: l0_target_pos.is_some(),
            l0_target_rank: l0_target_pos.map(|p| p + 1),
            l0_target_score,
            l0_top_hit_id,
            l0_any_hit: !l0_hits.is_empty(),
            arms: arms_out,
        });
    }

    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    serde_json::to_writer_pretty(File::create(&out_path)?, &results)?;
    println!(
        "Wrote {} 36-case QpsIndex audit results to {}",
        results.len(),
        out_path.display()
    );
    Ok(())
}
