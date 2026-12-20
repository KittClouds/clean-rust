//! Isolated GEN-03 Execution Runtime supporting BaselineMaterialized, DeadExtractionElim,
//! and DirectDenseScratch packing over resident `DenseScratch` without mutating any math or GEN-02 sources.

use std::cmp::Ordering;

use hashbrown::HashMap;
use serde::Serialize;

use crate::engine::{
    extract_compound_canonical_aliases, morph_canonical_stem, OrderScope, TemporalMode,
    VariantConfig,
};
use crate::pack_eval::{
    pack_cost_normalized_density, pack_greedy, tokenize_qps_exact, ArmPackOutcome, AtlasPacket,
    PassageRecord, SemanticFoil, SpanWitness,
};

const MAX_GROUPS: usize = 32;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
pub enum ExecMode {
    BaselineMaterialized,
    DeadExtractionElim,
    DirectDenseScratch,
}

impl ExecMode {
    pub fn as_str(&self) -> &'static str {
        match self {
            ExecMode::BaselineMaterialized => "baseline_materialized",
            ExecMode::DeadExtractionElim => "dead_extraction_elim",
            ExecMode::DirectDenseScratch => "direct_dense_scratch",
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct DirectPackSummary {
    pub used_bytes: usize,
    pub used_tokens: usize,
    pub complete: bool,
    pub n_foils_packed: usize,
    pub n_stale_packed: usize,
    pub stale_evidence_excluded: bool,
}

#[derive(Clone, Copy)]
struct DensePosting {
    doc: u32,
    impact: f32,
}

#[derive(Clone, Copy)]
struct DensePos {
    field: u16,
    pos: u32,
    seg: u16,
}

#[derive(Clone, Copy, Eq, PartialEq)]
enum HelperKind {
    AuxCopula,
    ByPrep,
}

#[derive(Clone, Copy)]
struct DenseHelper {
    field: u16,
    pos: u32,
    seg: u16,
    kind: HelperKind,
}

struct DenseTemporal {
    valid_from: Option<i64>,
    valid_to: Option<i64>,
    rev_group_id: Option<u32>,
}

#[derive(Clone, Debug, Serialize)]
pub struct DenseFootprint {
    pub base_index_bytes: usize,
    pub alias_index_bytes: usize,
    pub morph_index_bytes: usize,
    pub helper_index_bytes: usize,
    pub temporal_meta_bytes: usize,
    pub total_index_bytes: usize,
}

#[derive(Clone, Copy)]
enum WinnerKind {
    None,
    Lit(u32),
    Alias(u32),
    Morph(u32),
}

pub struct DenseScratch {
    doc_stamp: Vec<u32>,
    epoch: u32,
    touched: Vec<u32>,
    lexical: Vec<f32>,
    cov_weight: Vec<f32>,
    winners_score: Vec<f32>,
    winners_qual: Vec<f32>,
    winners_kind: Vec<WinnerKind>,
    pool_cands: Vec<(f32, u32, f32)>,
    pool_scored: Vec<(f64, u32)>,
    by_field: [Vec<(u32, u16, u64)>; 2],
    fpg: Vec<(u32, u16, u64)>,
    menu_cur_g: Vec<f32>,
    menu_pool_max_g: Vec<f32>,
    menu_remaining: Vec<(f64, u32)>,
    rev_max: Vec<i64>,
    // GEN-03 resident direct-packing buffers (preallocated, zero warm growth)
    pub out_internal_docs: Vec<u32>,
    doc_final_scores: Vec<f64>,
    pack_menu_max_g: Vec<f32>,
    pack_cur_g: Vec<f32>,
    pack_rem_docs: Vec<u32>,
    pack_sel_docs: Vec<u32>,
    pack_att_docs: Vec<u32>,
}

impl DenseScratch {
    pub fn with_capacity(n_docs: usize, n_rev_groups: usize) -> Self {
        Self {
            doc_stamp: vec![0; n_docs],
            epoch: 0,
            touched: Vec::with_capacity(n_docs.min(512)),
            lexical: vec![0.0; n_docs],
            cov_weight: vec![0.0; n_docs],
            winners_score: vec![0.0; n_docs * MAX_GROUPS],
            winners_qual: vec![0.0; n_docs * MAX_GROUPS],
            winners_kind: vec![WinnerKind::None; n_docs * MAX_GROUPS],
            pool_cands: Vec::with_capacity(256),
            pool_scored: Vec::with_capacity(256),
            by_field: [Vec::with_capacity(128), Vec::with_capacity(128)],
            fpg: Vec::with_capacity(128),
            menu_cur_g: vec![0.0; MAX_GROUPS],
            menu_pool_max_g: vec![0.0; MAX_GROUPS],
            menu_remaining: Vec::with_capacity(256),
            rev_max: vec![i64::MIN; n_rev_groups.max(1)],
            out_internal_docs: Vec::with_capacity(64),
            doc_final_scores: vec![0.0; n_docs],
            pack_menu_max_g: vec![0.0; MAX_GROUPS],
            pack_cur_g: vec![0.0; MAX_GROUPS],
            pack_rem_docs: Vec::with_capacity(64),
            pack_sel_docs: Vec::with_capacity(64),
            pack_att_docs: Vec::with_capacity(64),
        }
    }

    pub fn alloc_snapshot(&self) -> (usize, usize, usize, usize, usize, usize) {
        (
            self.touched.capacity(),
            self.pool_cands.capacity(),
            self.pool_scored.capacity(),
            self.by_field[0].capacity() + self.by_field[1].capacity(),
            self.menu_remaining.capacity(),
            self.out_internal_docs.capacity()
                + self.pack_rem_docs.capacity()
                + self.pack_sel_docs.capacity(),
        )
    }
}

pub struct DenseIndex {
    pub cfg: VariantConfig,
    external_ids: Vec<u64>,
    doc_text_bytes: Vec<usize>,
    doc_tok_counts: Vec<usize>,
    doc_att_bytes: Vec<usize>,
    doc_is_stale: Vec<bool>,

    lit_dict: HashMap<String, u32>,
    lit_df: Vec<u32>,
    lit_postings: Vec<Vec<DensePosting>>,
    lit_doc_pos_terms: Vec<Vec<(u32, u32, u32)>>,
    lit_pos_pool: Vec<DensePos>,

    alias_dict: HashMap<String, u32>,
    alias_postings: Vec<Vec<DensePosting>>,
    alias_doc_pos_terms: Vec<Vec<(u32, u32, u32)>>,
    alias_pos_pool: Vec<DensePos>,

    morph_dict: HashMap<String, u32>,
    morph_postings: Vec<Vec<DensePosting>>,
    morph_doc_pos_terms: Vec<Vec<(u32, u32, u32)>>,
    morph_pos_pool: Vec<DensePos>,

    helper_docs: Vec<Vec<DenseHelper>>,
    temporal_docs: Vec<DenseTemporal>,
    n_rev_groups: usize,
    text_stale_marker: Vec<bool>,
    pub footprint: DenseFootprint,
}

fn find_pos_slice<'a>(spans: &[(u32, u32, u32)], pool: &'a [DensePos], tid: u32) -> &'a [DensePos] {
    if let Ok(idx) = spans.binary_search_by_key(&tid, |x| x.0) {
        let (_, st, ln) = spans[idx];
        &pool[st as usize..(st + ln) as usize]
    } else {
        &[]
    }
}

impl DenseIndex {
    pub fn build(passages: &[PassageRecord], multi_field: bool, cfg: VariantConfig) -> Self {
        let mut docs: Vec<&PassageRecord> = passages.iter().collect();
        docs.sort_unstable_by_key(|p| p.id);
        let n = docs.len();

        let mut external_ids = Vec::with_capacity(n);
        let mut doc_text_bytes = Vec::with_capacity(n);
        let mut doc_tok_counts = Vec::with_capacity(n);
        let mut doc_att_bytes = Vec::with_capacity(n);
        let mut doc_is_stale = Vec::with_capacity(n);
        let mut field_lens = Vec::with_capacity(n);
        let mut tot0 = 0_u64;
        let mut tot1 = 0_u64;

        let use_alias = cfg.m04_compound_alias_quality.is_some();
        let use_morph = cfg.m04_morph_quality.is_some();
        let use_helpers = cfg.m05_passive_max_window.is_some();

        let mut lit_dict: HashMap<String, u32> = HashMap::new();
        let mut lit_df: Vec<u32> = Vec::new();
        let mut lit_pos_pool: Vec<DensePos> = Vec::new();
        let mut lit_doc_pos_terms: Vec<Vec<(u32, u32, u32)>> = vec![Vec::new(); n];
        let mut doc_lit_tfs: Vec<(HashMap<u32, u32>, HashMap<u32, u32>)> = Vec::with_capacity(n);

        let mut alias_dict: HashMap<String, u32> = HashMap::new();
        let mut alias_df: Vec<u32> = Vec::new();
        let mut alias_pos_pool: Vec<DensePos> = Vec::new();
        let mut alias_doc_pos_terms: Vec<Vec<(u32, u32, u32)>> = if use_alias {
            vec![Vec::new(); n]
        } else {
            Vec::new()
        };
        let mut doc_alias_tfs: Vec<(HashMap<u32, u32>, HashMap<u32, u32>)> = Vec::new();

        let mut morph_dict: HashMap<String, u32> = HashMap::new();
        let mut morph_df: Vec<u32> = Vec::new();
        let mut morph_pos_pool: Vec<DensePos> = Vec::new();
        let mut morph_doc_pos_terms: Vec<Vec<(u32, u32, u32)>> = if use_morph {
            vec![Vec::new(); n]
        } else {
            Vec::new()
        };
        let mut doc_morph_tfs: Vec<(HashMap<u32, u32>, HashMap<u32, u32>)> = Vec::new();

        let mut helper_docs: Vec<Vec<DenseHelper>> = Vec::with_capacity(n);
        let mut rev_map: HashMap<String, u32> = HashMap::new();
        let mut temporal_docs: Vec<DenseTemporal> = Vec::with_capacity(n);
        let mut text_stale_marker: Vec<bool> = Vec::with_capacity(n);

        let intern = |dict: &mut HashMap<String, u32>, df: &mut Vec<u32>, term: &str| -> u32 {
            if let Some(&id) = dict.get(term) {
                id
            } else {
                let id = df.len() as u32;
                dict.insert(term.to_string(), id);
                df.push(0);
                id
            }
        };

        for (di, p) in docs.iter().enumerate() {
            external_ids.push(p.id);
            doc_text_bytes.push(p.text.len());
            doc_att_bytes.push(p.attachment_bytes);
            doc_is_stale.push(p.is_stale_revision);

            let ftexts: [&str; 2] = if multi_field {
                [&p.title, &p.text]
            } else {
                ["", &p.text]
            };
            let mut tf0 = HashMap::new();
            let mut tf1 = HashMap::new();
            let mut lpos: HashMap<u32, Vec<DensePos>> = HashMap::new();

            let mut atf0 = HashMap::new();
            let mut atf1 = HashMap::new();
            let mut apos: HashMap<u32, Vec<DensePos>> = HashMap::new();

            let mut mtf0 = HashMap::new();
            let mut mtf1 = HashMap::new();
            let mut mpos: HashMap<u32, Vec<DensePos>> = HashMap::new();

            let mut h_occs = Vec::new();
            let mut lens = [0_u32; 2];

            for (fi, &ft) in ftexts.iter().enumerate() {
                if fi == 0 && !multi_field {
                    continue;
                }
                let toks = tokenize_qps_exact(ft);
                lens[fi] = toks.len() as u32;
                if fi == 0 {
                    tot0 += toks.len() as u64;
                } else {
                    tot1 += toks.len() as u64;
                }
                for o in toks {
                    let tid = intern(&mut lit_dict, &mut lit_df, &o.token);
                    let tmap = if fi == 0 { &mut tf0 } else { &mut tf1 };
                    *tmap.entry(tid).or_insert(0) += 1;
                    lpos.entry(tid).or_default().push(DensePos {
                        field: fi as u16,
                        pos: o.position,
                        seg: o.segment as u16,
                    });
                    if use_helpers {
                        let hk = match o.token.as_str() {
                            "is" | "was" | "are" | "were" | "be" | "been" => {
                                Some(HelperKind::AuxCopula)
                            }
                            "by" => Some(HelperKind::ByPrep),
                            _ => None,
                        };
                        if let Some(kind) = hk {
                            h_occs.push(DenseHelper {
                                field: fi as u16,
                                pos: o.position,
                                seg: o.segment as u16,
                                kind,
                            });
                        }
                    }
                    if use_morph {
                        if let Some(st) = morph_canonical_stem(&o.token) {
                            let mid = intern(&mut morph_dict, &mut morph_df, &st);
                            let mmap = if fi == 0 { &mut mtf0 } else { &mut mtf1 };
                            *mmap.entry(mid).or_insert(0) += 1;
                            mpos.entry(mid).or_default().push(DensePos {
                                field: fi as u16,
                                pos: o.position,
                                seg: o.segment as u16,
                            });
                        }
                    }
                }
                if use_alias {
                    for (sig, _parts, approx_pos) in extract_compound_canonical_aliases(ft) {
                        let aid = intern(&mut alias_dict, &mut alias_df, &sig);
                        let amap = if fi == 0 { &mut atf0 } else { &mut atf1 };
                        *amap.entry(aid).or_insert(0) += 1;
                        apos.entry(aid).or_default().push(DensePos {
                            field: fi as u16,
                            pos: approx_pos as u32,
                            seg: 0,
                        });
                    }
                }
            }

            // Preserve exact passage_tokens_count semantics even if !multi_field
            let title_tok_len = if multi_field {
                lens[0] as usize
            } else {
                tokenize_qps_exact(&p.title).len()
            };
            doc_tok_counts.push(title_tok_len + lens[1] as usize);

            for &tid in lpos.keys() {
                lit_df[tid as usize] += 1;
            }
            let mut lentries: Vec<(u32, Vec<DensePos>)> = lpos.into_iter().collect();
            lentries.sort_unstable_by_key(|x| x.0);
            for (tid, vecp) in lentries {
                let st = lit_pos_pool.len() as u32;
                let ln = vecp.len() as u32;
                lit_pos_pool.extend(vecp);
                lit_doc_pos_terms[di].push((tid, st, ln));
            }

            if use_alias {
                for &aid in apos.keys() {
                    alias_df[aid as usize] += 1;
                }
                let mut aentries: Vec<(u32, Vec<DensePos>)> = apos.into_iter().collect();
                aentries.sort_unstable_by_key(|x| x.0);
                for (aid, vecp) in aentries {
                    let st = alias_pos_pool.len() as u32;
                    let ln = vecp.len() as u32;
                    alias_pos_pool.extend(vecp);
                    alias_doc_pos_terms[di].push((aid, st, ln));
                }
                doc_alias_tfs.push((atf0, atf1));
            }
            if use_morph {
                for &mid in mpos.keys() {
                    morph_df[mid as usize] += 1;
                }
                let mut mentries: Vec<(u32, Vec<DensePos>)> = mpos.into_iter().collect();
                mentries.sort_unstable_by_key(|x| x.0);
                for (mid, vecp) in mentries {
                    let st = morph_pos_pool.len() as u32;
                    let ln = vecp.len() as u32;
                    morph_pos_pool.extend(vecp);
                    morph_doc_pos_terms[di].push((mid, st, ln));
                }
                doc_morph_tfs.push((mtf0, mtf1));
            }

            field_lens.push(lens);
            doc_lit_tfs.push((tf0, tf1));
            helper_docs.push(h_occs);

            let low_title = p.title.to_lowercase();
            let seg0_prefix: String = p
                .text
                .split(['.', '\n'])
                .next()
                .unwrap_or("")
                .to_lowercase();
            let is_txt_stale = ["superseded", "deprecated", "obsolete", "retired"]
                .iter()
                .any(|cue| low_title.starts_with(cue) || seg0_prefix.contains(&format!("{cue} ")));
            text_stale_marker.push(is_txt_stale);

            let rg_id = p.revision_group.as_ref().map(|rg| {
                let next_id = rev_map.len() as u32;
                *rev_map.entry(rg.clone()).or_insert(next_id)
            });
            temporal_docs.push(DenseTemporal {
                valid_from: p.validity_from_ms,
                valid_to: p.validity_to_ms,
                rev_group_id: rg_id,
            });
        }

        let denom = n.max(1) as f32;
        let avg0 = (tot0 as f32 / denom).max(1.0);
        let avg1 = (tot1 as f32 / denom).max(1.0);
        let mean_doc_tokens = (doc_tok_counts.iter().sum::<usize>() as f32 / denom).max(1.0);

        let build_postings = |n_terms: usize,
                              doc_tfs: &[(HashMap<u32, u32>, HashMap<u32, u32>)],
                              dfs: &[u32]|
         -> Vec<Vec<DensePosting>> {
            let mut out = vec![Vec::new(); n_terms];
            for (di, (t0, t1)) in doc_tfs.iter().enumerate() {
                let n0 = (1.0 - cfg.length_b + cfg.length_b * (field_lens[di][0] as f32) / avg0)
                    .max(0.01);
                let n1 = (1.0 - cfg.length_b + cfg.length_b * (field_lens[di][1] as f32) / avg1)
                    .max(0.01);
                let damp = if cfg.doc_total_len_damp_alpha > 0.0 {
                    (mean_doc_tokens / (doc_tok_counts[di].max(1) as f32))
                        .min(1.0)
                        .powf(cfg.doc_total_len_damp_alpha)
                } else {
                    1.0
                };
                let mut combined: HashMap<u32, f32> = HashMap::new();
                if multi_field {
                    for (&t, &c) in t0 {
                        *combined.entry(t).or_insert(0.0) += cfg.title_weight * (c as f32) / n0;
                    }
                }
                for (&t, &c) in t1 {
                    *combined.entry(t).or_insert(0.0) += cfg.body_weight * (c as f32) / n1;
                }
                for (tid, wtf) in combined {
                    let df = dfs[tid as usize] as f32;
                    let nf = n as f32;
                    let idf = (1.0 + (nf - df + 0.5) / (df + 0.5)).ln();
                    let imp = idf * (cfg.k1 + 1.0) * wtf / (cfg.k1 + wtf) * damp;
                    out[tid as usize].push(DensePosting {
                        doc: di as u32,
                        impact: imp,
                    });
                }
            }
            out
        };

        let lit_postings = build_postings(lit_df.len(), &doc_lit_tfs, &lit_df);
        let alias_postings = if use_alias {
            build_postings(alias_df.len(), &doc_alias_tfs, &alias_df)
        } else {
            Vec::new()
        };
        let morph_postings = if use_morph {
            build_postings(morph_df.len(), &doc_morph_tfs, &morph_df)
        } else {
            Vec::new()
        };

        let lit_terms_b: usize = lit_dict.keys().map(|k| k.len() + 24).sum();
        let lit_rows: usize = lit_postings.iter().map(Vec::len).sum();
        let base_index_bytes = lit_terms_b
            + n * 32
            + lit_rows * std::mem::size_of::<DensePosting>()
            + lit_pos_pool.len() * std::mem::size_of::<DensePos>()
            + lit_doc_pos_terms
                .iter()
                .map(|v| v.len() * 12)
                .sum::<usize>();

        let alias_index_bytes = if use_alias {
            let terms_b: usize = alias_dict.keys().map(|k| k.len() + 24).sum();
            let rows: usize = alias_postings.iter().map(Vec::len).sum();
            terms_b
                + rows * std::mem::size_of::<DensePosting>()
                + alias_pos_pool.len() * std::mem::size_of::<DensePos>()
                + alias_doc_pos_terms
                    .iter()
                    .map(|v| v.len() * 12)
                    .sum::<usize>()
        } else {
            0
        };
        let morph_index_bytes = if use_morph {
            let terms_b: usize = morph_dict.keys().map(|k| k.len() + 24).sum();
            let rows: usize = morph_postings.iter().map(Vec::len).sum();
            terms_b
                + rows * std::mem::size_of::<DensePosting>()
                + morph_pos_pool.len() * std::mem::size_of::<DensePos>()
                + morph_doc_pos_terms
                    .iter()
                    .map(|v| v.len() * 12)
                    .sum::<usize>()
        } else {
            0
        };
        let helper_index_bytes = if use_helpers {
            helper_docs
                .iter()
                .map(|v| v.len() * std::mem::size_of::<DenseHelper>() + 24)
                .sum()
        } else {
            0
        };
        let temporal_meta_bytes = if cfg.m06_meta_mode != TemporalMode::Disabled {
            n * std::mem::size_of::<DenseTemporal>()
                + rev_map.keys().map(|k| k.len() + 16).sum::<usize>()
        } else {
            0
        };
        let total_index_bytes = base_index_bytes
            + alias_index_bytes
            + morph_index_bytes
            + helper_index_bytes
            + temporal_meta_bytes;

        Self {
            cfg,
            external_ids,
            doc_text_bytes,
            doc_tok_counts,
            doc_att_bytes,
            doc_is_stale,
            lit_dict,
            lit_df,
            lit_postings,
            lit_doc_pos_terms,
            lit_pos_pool,
            alias_dict,
            alias_postings,
            alias_doc_pos_terms,
            alias_pos_pool,
            morph_dict,
            morph_postings,
            morph_doc_pos_terms,
            morph_pos_pool,
            helper_docs,
            temporal_docs,
            n_rev_groups: rev_map.len(),
            text_stale_marker,
            footprint: DenseFootprint {
                base_index_bytes,
                alias_index_bytes,
                morph_index_bytes,
                helper_index_bytes,
                temporal_meta_bytes,
                total_index_bytes,
            },
        }
    }

    pub fn n_rev_groups(&self) -> usize {
        self.n_rev_groups
    }

    fn parse_query_intent(&self, query: &str) -> (Option<i64>, bool, bool) {
        let low = query.to_lowercase();
        let mut explicit_as_of = None;
        for w in low.split(|c: char| !c.is_alphanumeric() && c != '_') {
            if let Some(num) = w.strip_prefix("as_of_") {
                if let Ok(ts) = num.parse::<i64>() {
                    explicit_as_of = Some(ts);
                }
            }
        }
        let m061_sd = [
            "compare",
            "diff",
            "between",
            "historical_diff",
            "comparative_versions",
        ]
        .iter()
        .any(|k| low.contains(k));
        let m062_sd = m061_sd
            || explicit_as_of.is_some()
            || [
                "revision_",
                "version_",
                "as_of",
                "superseded",
                "deprecated",
                "obsolete",
                "legacy",
                "history",
            ]
            .iter()
            .any(|k| low.contains(k));
        (explicit_as_of, m061_sd, m062_sd)
    }

    /// Runs Dense retrieval/menu selection, populating `out_ids` (external IDs) and
    /// `scratch.out_internal_docs` (internal doc indices) plus `scratch.doc_final_scores[d]`.
    pub fn search_into(
        &self,
        query_text: &str,
        top_k: usize,
        scratch: &mut DenseScratch,
        out_ids: &mut Vec<u64>,
    ) -> Result<usize, &'static str> {
        out_ids.clear();
        scratch.out_internal_docs.clear();
        let raw_toks = tokenize_qps_exact(query_text);
        if raw_toks.is_empty() {
            return Err("EmptyQuery");
        }
        let group_count = raw_toks.len();
        if group_count > MAX_GROUPS {
            return Err("QueryTooLarge");
        }
        let n_docs = self.external_ids.len() as f32;

        let aliases = if self.cfg.m04_compound_alias_quality.is_some() {
            extract_compound_canonical_aliases(query_text)
        } else {
            Vec::new()
        };

        let mut g_rarities = [0.0_f32; MAX_GROUPS];
        let mut g_items: [([WinnerKind; 3], [f32; 3], usize); MAX_GROUPS] =
            [([WinnerKind::None; 3], [0.0; 3], 0); MAX_GROUPS];

        for (gi, tok) in raw_toks.iter().enumerate() {
            let mut cnt = 0_usize;
            let df = if let Some(&tid) = self.lit_dict.get(&tok.token) {
                g_items[gi].0[cnt] = WinnerKind::Lit(tid);
                g_items[gi].1[cnt] = 1.0;
                cnt += 1;
                self.lit_df[tid as usize] as f32
            } else {
                0.0_f32
            };
            g_rarities[gi] = (1.0 + (n_docs - df + 0.5) / (df + 0.5)).ln();
            if let Some(aq) = self.cfg.m04_compound_alias_quality {
                if let Some((sig, _, _)) = aliases.iter().find(|x| x.2 == gi) {
                    if let Some(&aid) = self.alias_dict.get(sig) {
                        g_items[gi].0[cnt] = WinnerKind::Alias(aid);
                        g_items[gi].1[cnt] = aq;
                        cnt += 1;
                    }
                }
            }
            if let Some(mq) = self.cfg.m04_morph_quality {
                if let Some(st) = morph_canonical_stem(&tok.token) {
                    if let Some(&mid) = self.morph_dict.get(&st) {
                        g_items[gi].0[cnt] = WinnerKind::Morph(mid);
                        g_items[gi].1[cnt] = mq;
                        cnt += 1;
                    }
                }
            }
            g_items[gi].2 = cnt;
        }

        scratch.epoch = scratch.epoch.wrapping_add(1);
        if scratch.epoch == 0 {
            scratch.doc_stamp.fill(0);
            scratch.epoch = 1;
        }
        let ep = scratch.epoch;
        scratch.touched.clear();
        let total_rarity: f32 = g_rarities[..group_count].iter().sum::<f32>().max(1e-6);

        for gi in 0..group_count {
            let r_norm = if self.cfg.idf_blend > 0.0 {
                (1.0 - self.cfg.idf_blend) / (group_count as f32)
                    + self.cfg.idf_blend * (g_rarities[gi] / total_rarity)
            } else {
                1.0 / (group_count as f32)
            };
            let (kinds, quals, cnt) = g_items[gi];
            for k in 0..cnt {
                let q = quals[k];
                let plist: &[DensePosting] = match kinds[k] {
                    WinnerKind::Lit(id) => &self.lit_postings[id as usize],
                    WinnerKind::Alias(id) => &self.alias_postings[id as usize],
                    WinnerKind::Morph(id) => &self.morph_postings[id as usize],
                    WinnerKind::None => &[],
                };
                for p in plist {
                    let di = p.doc as usize;
                    if scratch.doc_stamp[di] != ep {
                        scratch.doc_stamp[di] = ep;
                        scratch.touched.push(p.doc);
                        scratch.lexical[di] = 0.0;
                        scratch.cov_weight[di] = 0.0;
                        scratch.doc_final_scores[di] = 0.0;
                        let base = di * MAX_GROUPS;
                        scratch.winners_score[base..base + group_count].fill(0.0);
                        scratch.winners_qual[base..base + group_count].fill(0.0);
                        scratch.winners_kind[base..base + group_count].fill(WinnerKind::None);
                    }
                    let cand_sc = p.impact * q;
                    let slot = di * MAX_GROUPS + gi;
                    let prev_sc = scratch.winners_score[slot];
                    if cand_sc > prev_sc {
                        let prev_q = scratch.winners_qual[slot];
                        scratch.lexical[di] += cand_sc - prev_sc;
                        scratch.cov_weight[di] += (q - prev_q) * r_norm;
                        scratch.winners_score[slot] = cand_sc;
                        scratch.winners_qual[slot] = q;
                        scratch.winners_kind[slot] = kinds[k];
                    }
                }
            }
        }

        scratch.pool_cands.clear();
        for &doc in &scratch.touched {
            let di = doc as usize;
            let cov = scratch.cov_weight[di].min(1.0);
            if cov >= self.cfg.coverage_floor {
                let cf = if (self.cfg.coverage_exponent - 2.0).abs() < 1e-6 {
                    cov * cov
                } else {
                    cov.powf(self.cfg.coverage_exponent)
                };
                scratch
                    .pool_cands
                    .push((scratch.lexical[di] * cf, doc, cov));
            }
        }

        let limit = if self.cfg.exhaustive_pool {
            self.external_ids.len()
        } else if group_count == 1 {
            top_k.saturating_mul(4).max(top_k).min(256).max(top_k)
        } else {
            top_k.saturating_mul(16).max(64).min(256).max(top_k)
        };
        scratch
            .pool_cands
            .sort_unstable_by(|a, b| b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
        scratch.pool_cands.truncate(limit);

        let (explicit_as_of, m061_sd, m062_sd) = self.parse_query_intent(query_text);
        let t_ref = explicit_as_of.unwrap_or(10_000_000);
        if self.cfg.m06_meta_mode != TemporalMode::Disabled {
            scratch.rev_max.fill(i64::MIN);
            for &(_, doc, _) in &scratch.pool_cands {
                let tm = &self.temporal_docs[doc as usize];
                let ok_iv = tm.valid_from.is_none_or(|vf| vf <= t_ref)
                    && tm.valid_to.is_none_or(|vt| t_ref < vt);
                if ok_iv {
                    if let (Some(rg), Some(vf)) = (tm.rev_group_id, tm.valid_from) {
                        if vf > scratch.rev_max[rg as usize] {
                            scratch.rev_max[rg as usize] = vf;
                        }
                    }
                }
            }
        }

        scratch.pool_scored.clear();

        for ci in 0..scratch.pool_cands.len() {
            let (cs, doc, _) = scratch.pool_cands[ci];
            let di = doc as usize;
            let base = di * MAX_GROUPS;
            let mut matched_total = 0_usize;
            for g in 0..group_count {
                if !matches!(scratch.winners_kind[base + g], WinnerKind::None) {
                    matched_total += 1;
                }
            }
            matched_total = matched_total.max(1);

            scratch.by_field[0].clear();
            scratch.by_field[1].clear();
            for g in 0..group_count {
                let occs: &[DensePos] = match scratch.winners_kind[base + g] {
                    WinnerKind::Lit(tid) => {
                        find_pos_slice(&self.lit_doc_pos_terms[di], &self.lit_pos_pool, tid)
                    }
                    WinnerKind::Alias(aid) => {
                        find_pos_slice(&self.alias_doc_pos_terms[di], &self.alias_pos_pool, aid)
                    }
                    WinnerKind::Morph(mid) => {
                        find_pos_slice(&self.morph_doc_pos_terms[di], &self.morph_pos_pool, mid)
                    }
                    WinnerKind::None => &[],
                };
                let gmask = 1_u64 << g;
                for &po in occs {
                    scratch.by_field[po.field as usize].push((po.pos, po.seg, gmask));
                }
            }

            let mut best_coh = 0.0_f32;
            for fi in 0..2 {
                let raw = &mut scratch.by_field[fi];
                if raw.is_empty() {
                    continue;
                }
                raw.sort_unstable_by_key(|x| x.0);
                scratch.fpg.clear();
                for &(p, s, m) in raw.iter() {
                    if let Some(last) = scratch.fpg.last_mut() {
                        if last.0 == p {
                            last.2 |= m;
                            continue;
                        }
                    }
                    scratch.fpg.push((p, s, m));
                }
                let mut fmask = 0_u64;
                for &x in &scratch.fpg {
                    fmask |= x.2;
                }
                let f_groups = fmask.count_ones() as usize;
                let f_cov = f_groups as f32 / matched_total as f32;

                let prox = if self.cfg.proximity_weight != 0.0 {
                    let bs = if f_groups <= 1 {
                        1_u32
                    } else {
                        let mut cnt = [0_u16; MAX_GROUPS];
                        let mut pres = 0_usize;
                        let mut left = 0_usize;
                        let mut best_s = u32::MAX;
                        for right in 0..scratch.fpg.len() {
                            for g in 0..group_count {
                                if scratch.fpg[right].2 & (1_u64 << g) != 0 {
                                    if cnt[g] == 0 {
                                        pres += 1;
                                    }
                                    cnt[g] += 1;
                                }
                            }
                            while pres == f_groups {
                                best_s = best_s.min(
                                    scratch.fpg[right].0.saturating_sub(scratch.fpg[left].0) + 1,
                                );
                                for g in 0..group_count {
                                    if scratch.fpg[left].2 & (1_u64 << g) != 0 {
                                        cnt[g] -= 1;
                                        if cnt[g] == 0 {
                                            pres -= 1;
                                        }
                                    }
                                }
                                left += 1;
                            }
                        }
                        if best_s == u32::MAX {
                            1
                        } else {
                            best_s
                        }
                    };
                    let excess = bs.saturating_sub(f_groups as u32) as f32;
                    1.0 / (1.0 + excess / self.cfg.proximity_decay)
                } else {
                    0.0
                };

                let mut ord = if self.cfg.order_weight != 0.0 {
                    match self.cfg.order_scope {
                        OrderScope::GlobalField => ordered_frac_slice(
                            &scratch.fpg,
                            &scratch.winners_kind[base..base + group_count],
                        ),
                        OrderScope::WithinFrozenSegment => {
                            let mut b = 0.0_f32;
                            let mut cur = 0;
                            while cur < scratch.fpg.len() {
                                let s = scratch.fpg[cur].1;
                                let st = cur;
                                while cur < scratch.fpg.len() && scratch.fpg[cur].1 == s {
                                    cur += 1;
                                }
                                b = b.max(ordered_frac_slice(
                                    &scratch.fpg[st..cur],
                                    &scratch.winners_kind[base..base + group_count],
                                ));
                            }
                            b
                        }
                        OrderScope::MaxSegmentAndWindow6 => {
                            let mut b = 0.0_f32;
                            let mut cur = 0;
                            while cur < scratch.fpg.len() {
                                let s = scratch.fpg[cur].1;
                                let st = cur;
                                while cur < scratch.fpg.len() && scratch.fpg[cur].1 == s {
                                    cur += 1;
                                }
                                b = b.max(ordered_frac_slice(
                                    &scratch.fpg[st..cur],
                                    &scratch.winners_kind[base..base + group_count],
                                ));
                            }
                            for i in 0..scratch.fpg.len() {
                                let p0 = scratch.fpg[i].0;
                                let end =
                                    scratch.fpg[i..].iter().take_while(|x| x.0 - p0 < 6).count()
                                        + i;
                                b = b.max(ordered_frac_slice(
                                    &scratch.fpg[i..end],
                                    &scratch.winners_kind[base..base + group_count],
                                ));
                            }
                            b
                        }
                    }
                } else {
                    0.0
                };

                if let Some(max_win) = self.cfg.m05_passive_max_window {
                    let hdoc = &self.helper_docs[di];
                    if let Some(po) = check_passive(
                        &scratch.fpg,
                        hdoc,
                        fi as u16,
                        group_count,
                        max_win,
                        self.cfg.m05_voice_order_bonus,
                    ) {
                        ord = po;
                    }
                }

                let phr = if self.cfg.phrase_weight != 0.0
                    && exact_phrase_slice(&scratch.fpg, group_count)
                {
                    1.0
                } else {
                    0.0
                };
                let seg_c = if self.cfg.segment_weight != 0.0 {
                    let mut sc = 0.0_f32;
                    let mut cur = 0;
                    while cur < scratch.fpg.len() {
                        let s = scratch.fpg[cur].1;
                        let mut m = 0_u64;
                        while cur < scratch.fpg.len() && scratch.fpg[cur].1 == s {
                            m |= scratch.fpg[cur].2;
                            cur += 1;
                        }
                        sc = sc.max(m.count_ones() as f32 / matched_total as f32);
                    }
                    sc
                } else {
                    0.0
                };

                let coh = f_cov
                    * (self.cfg.proximity_weight * prox
                        + self.cfg.order_weight * ord
                        + self.cfg.phrase_weight * phr
                        + self.cfg.segment_weight * seg_c);
                if coh > best_coh {
                    best_coh = coh;
                }
            }

            let mut final_sc = (cs * (1.0 + best_coh)) as f64;
            if self.cfg.m06_meta_mode != TemporalMode::Disabled && !m061_sd {
                let tm = &self.temporal_docs[di];
                let ok_iv = tm.valid_from.is_none_or(|vf| vf <= t_ref)
                    && tm.valid_to.is_none_or(|vt| t_ref < vt);
                let is_sup = tm
                    .rev_group_id
                    .zip(tm.valid_from)
                    .is_some_and(|(rg, vf)| vf < scratch.rev_max[rg as usize]);
                if !ok_iv || is_sup {
                    match self.cfg.m06_meta_mode {
                        TemporalMode::HardFilter => continue,
                        TemporalMode::SoftFloor0p05 => final_sc *= 0.05,
                        TemporalMode::Disabled => {}
                    }
                }
            } else if let Some(sf) = self.cfg.m06_text_stale_factor {
                if !m062_sd && self.text_stale_marker[di] {
                    final_sc *= f64::from(sf);
                }
            }
            scratch.doc_final_scores[di] = final_sc;
            scratch.pool_scored.push((final_sc, doc));
        }

        scratch
            .pool_scored
            .sort_unstable_by(|a, b| b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1)));

        if let Some(lambda) = self.cfg.m01_menu_lambda {
            let eps = 1e-9_f64;
            let max_v2 = scratch
                .pool_scored
                .iter()
                .map(|x| x.0)
                .fold(0.0_f64, f64::max);
            scratch.menu_pool_max_g[..group_count].fill(0.0);
            for &(_, d) in &scratch.pool_scored {
                let base = d as usize * MAX_GROUPS;
                for g in 0..group_count {
                    let v = scratch.winners_score[base + g];
                    if v > scratch.menu_pool_max_g[g] {
                        scratch.menu_pool_max_g[g] = v;
                    }
                }
            }
            let m_pool: f64 = scratch.menu_pool_max_g[..group_count]
                .iter()
                .map(|&x| f64::from(x))
                .sum();
            scratch.menu_cur_g[..group_count].fill(0.0);
            scratch.menu_remaining.clear();
            scratch
                .menu_remaining
                .extend_from_slice(&scratch.pool_scored);

            while out_ids.len() < top_k && !scratch.menu_remaining.is_empty() {
                let mut best_i = 0;
                let mut best_obj = f64::NEG_INFINITY;
                let mut best_v2 = f64::NEG_INFINITY;
                let mut best_doc = u32::MAX;
                for (i, &(sc, doc)) in scratch.menu_remaining.iter().enumerate() {
                    let base = doc as usize * MAX_GROUPS;
                    let v2_norm = if max_v2 <= eps {
                        0.0
                    } else {
                        sc / (max_v2 + eps)
                    };
                    let marg = if m_pool <= eps {
                        0.0
                    } else {
                        let mut sum = 0.0_f64;
                        for g in 0..group_count {
                            sum += f64::from(
                                (scratch.winners_score[base + g] - scratch.menu_cur_g[g]).max(0.0),
                            );
                        }
                        sum / m_pool
                    };
                    let obj = (1.0 - lambda) * v2_norm + lambda * marg;
                    let cmp = obj
                        .total_cmp(&best_obj)
                        .then_with(|| sc.total_cmp(&best_v2))
                        .then_with(|| best_doc.cmp(&doc));
                    if cmp == Ordering::Greater {
                        best_i = i;
                        best_obj = obj;
                        best_v2 = sc;
                        best_doc = doc;
                    }
                }
                let (_, chosen) = scratch.menu_remaining.swap_remove(best_i);
                let base = chosen as usize * MAX_GROUPS;
                for g in 0..group_count {
                    let v = scratch.winners_score[base + g];
                    if v > scratch.menu_cur_g[g] {
                        scratch.menu_cur_g[g] = v;
                    }
                }
                out_ids.push(self.external_ids[chosen as usize]);
                scratch.out_internal_docs.push(chosen);
            }
        } else {
            for &(_, d) in scratch.pool_scored.iter().take(top_k) {
                out_ids.push(self.external_ids[d as usize]);
                scratch.out_internal_docs.push(d);
            }
        }

        Ok(group_count)
    }

    pub fn extract_pool_evidence(
        &self,
        scratch: &DenseScratch,
        group_count: usize,
        scores_by_id: &mut HashMap<u64, f64>,
        group_strengths: &mut HashMap<u64, Vec<f32>>,
        pool_ids: &mut Vec<u64>,
    ) {
        scores_by_id.clear();
        group_strengths.clear();
        pool_ids.clear();
        let gcount = group_count.min(MAX_GROUPS);
        pool_ids.reserve(scratch.pool_scored.len());
        for &(sc, doc) in &scratch.pool_scored {
            let ext = self.external_ids[doc as usize];
            pool_ids.push(ext);
            scores_by_id.insert(ext, sc);
            let base = doc as usize * MAX_GROUPS;
            group_strengths.insert(ext, scratch.winners_score[base..base + gcount].to_vec());
        }
    }

    /// `DeadExtractionElim`: extracts ONLY `scratch.out_internal_docs` (`<= 24` items), not full pool.
    pub fn extract_menu_evidence(
        &self,
        scratch: &DenseScratch,
        group_count: usize,
        scores_by_id: &mut HashMap<u64, f64>,
        group_strengths: &mut HashMap<u64, Vec<f32>>,
    ) {
        scores_by_id.clear();
        group_strengths.clear();
        let gcount = group_count.min(MAX_GROUPS);
        for &doc in &scratch.out_internal_docs {
            let di = doc as usize;
            let ext = self.external_ids[di];
            scores_by_id.insert(ext, scratch.doc_final_scores[di]);
            let base = di * MAX_GROUPS;
            group_strengths.insert(ext, scratch.winners_score[base..base + gcount].to_vec());
        }
    }

    /// Zero-allocation Direct Packing over resident `DenseScratch` arrays (`EXP-3A` target intervention).
    /// Bit-for-bit equivalent to `pack_cost_normalized_density` / `pack_greedy`.
    #[allow(clippy::too_many_arguments)]
    pub fn pack_direct_into(
        &self,
        scratch: &mut DenseScratch,
        group_count: usize,
        alts: &[Vec<SpanWitness>],
        foils: &[SemanticFoil],
        item_budget: usize,
        byte_budget: usize,
        token_budget: Option<usize>,
        out_packed: &mut Vec<u64>,
    ) -> DirectPackSummary {
        out_packed.clear();
        scratch.pack_sel_docs.clear();
        scratch.pack_att_docs.clear();
        let mut rem_bytes = byte_budget;
        let mut rem_tokens = token_budget.unwrap_or(usize::MAX);
        let mut used_tokens = 0_usize;

        if let (Some(alpha), Some(beta)) = (self.cfg.m01_pack_alpha, self.cfg.m01_pack_beta) {
            let eps = 1e-9_f64;
            let mut max_score = 0.0_f64;
            for &doc in &scratch.out_internal_docs {
                let sc = scratch.doc_final_scores[doc as usize];
                if sc > max_score {
                    max_score = sc;
                }
            }
            let n_groups = if scratch.out_internal_docs.is_empty() {
                0
            } else {
                group_count.min(MAX_GROUPS)
            };
            scratch.pack_menu_max_g[..n_groups].fill(0.0);
            for &doc in &scratch.out_internal_docs {
                let base = doc as usize * MAX_GROUPS;
                for g in 0..n_groups {
                    let v = scratch.winners_score[base + g];
                    if v > scratch.pack_menu_max_g[g] {
                        scratch.pack_menu_max_g[g] = v;
                    }
                }
            }
            let m_menu: f64 = scratch.pack_menu_max_g[..n_groups]
                .iter()
                .map(|&x| f64::from(x))
                .sum();
            scratch.pack_cur_g[..n_groups].fill(0.0);
            scratch.pack_rem_docs.clear();
            scratch
                .pack_rem_docs
                .extend_from_slice(&scratch.out_internal_docs);

            let tok_denom = token_budget.unwrap_or(1500).max(1) as f64;
            let byte_denom = byte_budget.max(1) as f64;

            while scratch.pack_sel_docs.len() < item_budget && !scratch.pack_rem_docs.is_empty() {
                let mut best_pos = None;
                let mut best_obj = f64::NEG_INFINITY;
                let mut best_v2 = f64::NEG_INFINITY;
                let mut best_ext = u64::MAX;

                for (idx, &doc) in scratch.pack_rem_docs.iter().enumerate() {
                    let di = doc as usize;
                    let tb = self.doc_text_bytes[di];
                    let pt = self.doc_tok_counts[di];
                    if tb > rem_bytes || pt > rem_tokens {
                        continue;
                    }
                    let marg = if m_menu <= eps {
                        0.0
                    } else {
                        let base = di * MAX_GROUPS;
                        let mut gain = 0.0_f64;
                        for g in 0..n_groups {
                            gain += f64::from(
                                (scratch.winners_score[base + g] - scratch.pack_cur_g[g]).max(0.0),
                            );
                        }
                        gain / m_menu
                    };
                    let sc = scratch.doc_final_scores[di];
                    let rel_norm = if max_score <= eps {
                        0.0
                    } else {
                        sc / (max_score + eps)
                    };
                    let cost_norm =
                        ((pt as f64 / tok_denom) + beta * (tb as f64 / byte_denom)).max(1e-4);
                    let obj = (marg + alpha * rel_norm) / cost_norm;
                    let ext_id = self.external_ids[di];
                    let cmp = obj
                        .total_cmp(&best_obj)
                        .then_with(|| sc.total_cmp(&best_v2))
                        .then_with(|| best_ext.cmp(&ext_id));
                    if best_pos.is_none() || cmp == Ordering::Greater {
                        best_pos = Some(idx);
                        best_obj = obj;
                        best_v2 = sc;
                        best_ext = ext_id;
                    }
                }
                let Some(pos) = best_pos else {
                    break;
                };
                let chosen = scratch.pack_rem_docs.remove(pos);
                let ci = chosen as usize;
                rem_bytes -= self.doc_text_bytes[ci];
                if token_budget.is_some() {
                    rem_tokens -= self.doc_tok_counts[ci];
                }
                used_tokens += self.doc_tok_counts[ci];
                scratch.pack_sel_docs.push(chosen);
                let base = ci * MAX_GROUPS;
                for g in 0..n_groups {
                    let v = scratch.winners_score[base + g];
                    if v > scratch.pack_cur_g[g] {
                        scratch.pack_cur_g[g] = v;
                    }
                }
            }
        } else {
            for &doc in &scratch.out_internal_docs {
                let di = doc as usize;
                let tb = self.doc_text_bytes[di];
                let pt = self.doc_tok_counts[di];
                if tb <= rem_bytes && pt <= rem_tokens {
                    rem_bytes -= tb;
                    if token_budget.is_some() {
                        rem_tokens -= pt;
                    }
                    used_tokens += pt;
                    scratch.pack_sel_docs.push(doc);
                    if scratch.pack_sel_docs.len() == item_budget {
                        break;
                    }
                }
            }
        }

        for i in 0..scratch.pack_sel_docs.len() {
            let doc = scratch.pack_sel_docs[i];
            let di = doc as usize;
            out_packed.push(self.external_ids[di]);
            let cost = self.doc_att_bytes[di];
            if cost > 0 && cost <= rem_bytes {
                rem_bytes -= cost;
                scratch.pack_att_docs.push(doc);
            }
        }

        let complete = alts.iter().any(|alt| {
            !alt.is_empty()
                && alt.iter().all(|w| {
                    out_packed.contains(&w.passage_id)
                        && (!w.requires_attachment
                            || scratch
                                .pack_att_docs
                                .iter()
                                .any(|&d| self.external_ids[d as usize] == w.passage_id))
                })
        });
        let n_foils_packed = out_packed
            .iter()
            .filter(|&&id| foils.iter().any(|f| f.passage_id == id))
            .count();
        let n_stale_packed = scratch
            .pack_sel_docs
            .iter()
            .filter(|&&d| {
                let ext = self.external_ids[d as usize];
                self.doc_is_stale[d as usize]
                    || foils
                        .iter()
                        .any(|f| f.passage_id == ext && f.stale_revision)
            })
            .count();

        DirectPackSummary {
            used_bytes: byte_budget - rem_bytes,
            used_tokens,
            complete,
            n_foils_packed,
            n_stale_packed,
            stale_evidence_excluded: n_stale_packed == 0,
        }
    }

    pub fn pool_scored_ids_into(&self, scratch: &DenseScratch, out_pool: &mut Vec<u64>) {
        out_pool.clear();
        for &(_, d) in &scratch.pool_scored {
            out_pool.push(self.external_ids[d as usize]);
        }
    }

    pub fn pool_scored_slice<'a>(&self, scratch: &'a DenseScratch) -> &'a [(f64, u32)] {
        &scratch.pool_scored
    }

    pub fn ext_id(&self, internal_doc: u32) -> u64 {
        self.external_ids[internal_doc as usize]
    }

    pub fn doc_meta_tuple(&self, internal_doc: u32) -> (usize, usize, usize, bool) {
        let di = internal_doc as usize;
        (
            self.doc_text_bytes[di],
            self.doc_tok_counts[di],
            self.doc_att_bytes[di],
            self.doc_is_stale[di],
        )
    }

    pub fn doc_winners_scores<'a>(
        &self,
        scratch: &'a DenseScratch,
        internal_doc: u32,
        group_count: usize,
    ) -> &'a [f32] {
        let base = internal_doc as usize * MAX_GROUPS;
        &scratch.winners_score[base..base + group_count.min(MAX_GROUPS)]
    }
}

/// Runs ONE complete E2E query under the specified `ExecMode` cleanly using reused buffers.
#[allow(clippy::too_many_arguments)]
pub fn run_mode_e2e_one(
    mode: ExecMode,
    didx: &DenseIndex,
    scratch: &mut DenseScratch,
    query_text: &str,
    alts: &[Vec<SpanWitness>],
    foils: &[SemanticFoil],
    corpus: &HashMap<u64, &PassageRecord>,
    tok_counts: &HashMap<u64, usize>,
    pkt: &AtlasPacket,
    out_ids: &mut Vec<u64>,
    scores_by_id: &mut HashMap<u64, f64>,
    group_strengths: &mut HashMap<u64, Vec<f32>>,
    pool_ids: &mut Vec<u64>,
    out_packed: &mut Vec<u64>,
) -> Option<DirectPackSummary> {
    let gcount = didx
        .search_into(query_text, pkt.primary_depth, scratch, out_ids)
        .ok()?;
    let uses_m01_pack = didx.cfg.m01_pack_alpha.is_some() && didx.cfg.m01_pack_beta.is_some();
    match mode {
        ExecMode::BaselineMaterialized => {
            didx.extract_pool_evidence(scratch, gcount, scores_by_id, group_strengths, pool_ids);
            let p: ArmPackOutcome =
                if let (Some(a), Some(b)) = (didx.cfg.m01_pack_alpha, didx.cfg.m01_pack_beta) {
                    pack_cost_normalized_density(
                        out_ids,
                        scores_by_id,
                        group_strengths,
                        alts,
                        foils,
                        corpus,
                        tok_counts,
                        pkt.item_budget,
                        pkt.byte_budget,
                        pkt.token_budget,
                        a,
                        b,
                    )
                } else {
                    pack_greedy(
                        out_ids,
                        alts,
                        foils,
                        corpus,
                        tok_counts,
                        pkt.item_budget,
                        pkt.byte_budget,
                        pkt.token_budget,
                    )
                };
            out_packed.clear();
            out_packed.extend_from_slice(&p.packed_text);
            Some(DirectPackSummary {
                used_bytes: p.used_bytes,
                used_tokens: p.used_tokens,
                complete: p.complete,
                n_foils_packed: p.n_foils_packed,
                n_stale_packed: p.n_stale_packed,
                stale_evidence_excluded: p.stale_evidence_excluded,
            })
        }
        ExecMode::DeadExtractionElim => {
            let p: ArmPackOutcome = if uses_m01_pack {
                didx.extract_menu_evidence(scratch, gcount, scores_by_id, group_strengths);
                let a = didx.cfg.m01_pack_alpha.unwrap();
                let b = didx.cfg.m01_pack_beta.unwrap();
                pack_cost_normalized_density(
                    out_ids,
                    scores_by_id,
                    group_strengths,
                    alts,
                    foils,
                    corpus,
                    tok_counts,
                    pkt.item_budget,
                    pkt.byte_budget,
                    pkt.token_budget,
                    a,
                    b,
                )
            } else {
                pack_greedy(
                    out_ids,
                    alts,
                    foils,
                    corpus,
                    tok_counts,
                    pkt.item_budget,
                    pkt.byte_budget,
                    pkt.token_budget,
                )
            };
            out_packed.clear();
            out_packed.extend_from_slice(&p.packed_text);
            Some(DirectPackSummary {
                used_bytes: p.used_bytes,
                used_tokens: p.used_tokens,
                complete: p.complete,
                n_foils_packed: p.n_foils_packed,
                n_stale_packed: p.n_stale_packed,
                stale_evidence_excluded: p.stale_evidence_excluded,
            })
        }
        ExecMode::DirectDenseScratch => Some(didx.pack_direct_into(
            scratch,
            gcount,
            alts,
            foils,
            pkt.item_budget,
            pkt.byte_budget,
            pkt.token_budget,
            out_packed,
        )),
    }
}

fn ordered_frac_slice(fpg: &[(u32, u16, u64)], kinds: &[WinnerKind]) -> f32 {
    let mut seq = [0_usize; MAX_GROUPS];
    let mut n = 0_usize;
    for (g, &k) in kinds.iter().enumerate() {
        if !matches!(k, WinnerKind::None) {
            seq[n] = g;
            n += 1;
        }
    }
    if n <= 1 {
        return 1.0;
    }
    let mut ord = 0_usize;
    let mut cursor = 0_usize;
    for wi in 0..n {
        let mask = 1_u64 << seq[wi];
        if let Some(off) = fpg[cursor..].iter().position(|it| it.2 & mask != 0) {
            cursor += off + 1;
            ord += 1;
        }
    }
    ord as f32 / n as f32
}

fn exact_phrase_slice(fpg: &[(u32, u16, u64)], total_groups: usize) -> bool {
    let mut prev_pos: Option<u32> = None;
    let mut matched = 0_usize;
    for &(pos, _, mask) in fpg {
        if matched > 0 && prev_pos.is_none_or(|p| p + 1 != pos) {
            matched = 0;
        }
        if mask & (1_u64 << matched) != 0 {
            matched += 1;
            if matched == total_groups {
                return true;
            }
        } else if mask & 1_u64 != 0 {
            matched = 1;
        } else {
            matched = 0;
        }
        prev_pos = Some(pos);
    }
    false
}

fn check_passive(
    fpg: &[(u32, u16, u64)],
    helpers: &[DenseHelper],
    field: u16,
    group_count: usize,
    max_win: u32,
    bonus: f32,
) -> Option<f32> {
    if group_count < 3 {
        return None;
    }
    for h_aux in helpers
        .iter()
        .filter(|h| h.field == field && h.kind == HelperKind::AuxCopula)
    {
        let Some(v_occ) = fpg
            .iter()
            .find(|x| x.1 == h_aux.seg && x.0 > h_aux.pos && x.0 <= h_aux.pos + 2)
        else {
            continue;
        };
        let Some(h_by) = helpers.iter().find(|h| {
            h.field == field
                && h.seg == h_aux.seg
                && h.kind == HelperKind::ByPrep
                && h.pos > v_occ.0
                && h.pos <= v_occ.0 + 2
        }) else {
            continue;
        };
        let Some(pat_occ) = fpg
            .iter()
            .rev()
            .find(|x| x.1 == h_aux.seg && x.0 < h_aux.pos && h_aux.pos - x.0 <= 3)
        else {
            continue;
        };
        let Some(ag_occ) = fpg
            .iter()
            .find(|x| x.1 == h_aux.seg && x.0 > h_by.pos && x.0 - h_by.pos <= 3)
        else {
            continue;
        };
        if ag_occ.0 - pat_occ.0 > max_win {
            continue;
        }
        let pat_g = pat_occ.2.trailing_zeros() as usize;
        let v_g = v_occ.2.trailing_zeros() as usize;
        let ag_g = ag_occ.2.trailing_zeros() as usize;
        if ag_g < v_g && v_g < pat_g {
            return Some(bonus);
        }
        if pat_g < v_g && v_g < ag_g {
            return Some(0.5);
        }
    }
    None
}
