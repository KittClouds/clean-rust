//! Isolated GEN-02 Engine supporting exact V2.01 parity + Blocks A-E Causal Ablations
//! without touching canonical `phoenix-lexical-qps` or `neon_lexical_substrate`.

use std::cmp::Ordering;
use std::collections::BTreeMap;
use std::time::Instant;

use hashbrown::{HashMap, HashSet};

use crate::pack_eval::{tokenize_qps_exact, PassageRecord};

pub const MAX_QUERY_GROUPS: usize = 32;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum OrderScope {
    GlobalField,
    WithinFrozenSegment,
    MaxSegmentAndWindow6,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum TemporalMode {
    Disabled,
    SoftFloor0p05,
    HardFilter,
}

#[derive(Clone, Debug)]
pub struct VariantConfig {
    pub id: String,
    pub family: String,
    pub bracket: String,
    pub k1: f32,
    pub title_weight: f32,
    pub body_weight: f32,
    pub length_b: f32,
    pub doc_total_len_damp_alpha: f32,
    pub coverage_floor: f32,
    pub coverage_exponent: f32,
    pub idf_blend: f32,
    pub proximity_weight: f32,
    pub order_weight: f32,
    pub phrase_weight: f32,
    pub segment_weight: f32,
    pub proximity_decay: f32,
    pub exhaustive_pool: bool,
    // Block A: M01
    pub m01_menu_lambda: Option<f64>,
    pub m01_pack_alpha: Option<f64>,
    pub m01_pack_beta: Option<f64>,
    // Block C: M05
    pub order_scope: OrderScope,
    pub m05_passive_max_window: Option<u32>,
    pub m05_voice_order_bonus: f32,
    // Block D: M04
    pub m04_compound_alias_quality: Option<f32>,
    pub m04_morph_quality: Option<f32>,
    // Block E: M06
    pub m06_meta_mode: TemporalMode,
    pub m06_text_stale_factor: Option<f32>,
}

impl VariantConfig {
    pub fn incumbent() -> Self {
        Self {
            id: "A0_INCUMBENT".to_string(),
            family: "M00".to_string(),
            bracket: "NAKED_LEXICAL_POS".to_string(),
            k1: 1.2,
            title_weight: 2.0,
            body_weight: 1.0,
            length_b: 0.75,
            doc_total_len_damp_alpha: 0.0,
            coverage_floor: 0.2,
            coverage_exponent: 2.0,
            idf_blend: 0.0,
            proximity_weight: 0.35,
            order_weight: 0.15,
            phrase_weight: 0.30,
            segment_weight: 0.20,
            proximity_decay: 12.0,
            exhaustive_pool: false,
            m01_menu_lambda: None,
            m01_pack_alpha: None,
            m01_pack_beta: None,
            order_scope: OrderScope::GlobalField,
            m05_passive_max_window: None,
            m05_voice_order_bonus: 1.0,
            m04_compound_alias_quality: None,
            m04_morph_quality: None,
            m06_meta_mode: TemporalMode::Disabled,
            m06_text_stale_factor: None,
        }
    }
}

#[derive(Clone, Debug, Default)]
pub struct Gen02IndexFootprint {
    pub base_index_bytes: usize,
    pub alias_index_bytes: usize,
    pub morph_index_bytes: usize,
    pub helper_index_bytes: usize,
    pub temporal_meta_bytes: usize,
    pub total_index_bytes: usize,
}

#[derive(Clone, Copy, Debug)]
struct Posting {
    doc: u32,
    impact: f32,
}

#[derive(Clone, Copy, Debug)]
struct PosOcc {
    field: u16,
    pos: u32,
    seg: u16,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum HelperKind {
    AuxCopula, // is, was, are, were, be, been
    ByPrep,    // by
}

#[derive(Clone, Copy, Debug)]
struct HelperOcc {
    field: u16,
    pos: u32,
    seg: u16,
    kind: HelperKind,
}

#[derive(Clone, Debug)]
struct TemporalMeta {
    valid_from: Option<i64>,
    valid_to: Option<i64>,
    revision_group: Option<String>,
}

/// Captures complete compound identifiers BEFORE destructive tokenization and emits
/// boundary-preserving canonical aliases (`id:<p0>|<p1>|...`) in a separate namespace.
/// Never modifies literal tokens or merges distinct boundaries like `a_bc` vs `ab_c`.
pub fn extract_compound_canonical_aliases(text: &str) -> Vec<(String, Vec<String>, usize)> {
    // Delimit surface spans purely on whitespace / sentence punctuation (retaining '_', '-')
    let mut out = Vec::new();
    let mut pos_cursor = 0_usize;
    for raw in text.split(|c: char| {
        c.is_whitespace()
            || matches!(
                c,
                '.' | ',' | '!' | '?' | ';' | ':' | '(' | ')' | '[' | ']' | '{' | '}' | '"' | '\''
            )
    }) {
        if raw.is_empty() {
            continue;
        }
        // Only treat tokens containing alphanumerics
        if !raw.chars().any(|c| c.is_alphanumeric()) {
            continue;
        }
        // Split cleanly at '_', '-', AND camelCase boundaries (`lower->Upper` or `digit->Upper`).
        // Notice keeping letter+digit attached preserves `v2`, `z0`, `z90`, `f1`, `n0` cleanly!
        let mut parts: Vec<String> = Vec::new();
        for seg in raw.split(|c| c == '_' || c == '-') {
            if seg.is_empty() {
                continue;
            }
            let chars: Vec<char> = seg.chars().collect();
            let mut start = 0;
            for idx in 1..chars.len() {
                let prev = chars[idx - 1];
                let cur = chars[idx];
                if cur.is_uppercase() && (prev.is_lowercase() || prev.is_ascii_digit()) {
                    let piece: String = chars[start..idx]
                        .iter()
                        .flat_map(|c| c.to_lowercase())
                        .collect();
                    if !piece.is_empty() {
                        parts.push(piece);
                    }
                    start = idx;
                }
            }
            let tail: String = chars[start..]
                .iter()
                .flat_map(|c| c.to_lowercase())
                .collect();
            if !tail.is_empty() {
                parts.push(tail);
            }
        }
        if parts.len() >= 2 && parts.iter().all(|p| p.chars().all(|c| c.is_alphanumeric())) {
            let sig = format!("id:{}", parts.join("|"));
            out.push((sig, parts, pos_cursor));
        }
        // Advance rough token position aligned with tokenize_qps_exact for single-field mapping
        pos_cursor += raw
            .split(|c: char| !c.is_alphanumeric() && c != '_')
            .filter(|s| !s.is_empty())
            .count()
            .max(1);
    }
    out
}

/// Deterministic domain-agnostic inflection stemmer ONLY for words >= 5 chars, excluding closed-class
/// auxiliaries/negations so negation-scope contrasts stay clean.
pub fn morph_canonical_stem(word: &str) -> Option<String> {
    if word.len() < 5 || word.contains('_') {
        return None;
    }
    if matches!(
        word,
        "never"
            | "not"
            | "until"
            | "unless"
            | "while"
            | "during"
            | "after"
            | "before"
            | "under"
            | "between"
            | "where"
            | "which"
            | "would"
            | "could"
            | "should"
            | "must"
            | "shall"
    ) {
        return None;
    }
    let stem = if let Some(s) = word.strip_suffix("izing") {
        format!("{s}iz")
    } else if let Some(s) = word.strip_suffix("ized") {
        format!("{s}iz")
    } else if let Some(s) = word.strip_suffix("ating") {
        format!("{s}at")
    } else if let Some(s) = word.strip_suffix("ated") {
        format!("{s}at")
    } else if let Some(s) = word.strip_suffix("ing") {
        if s.len() >= 4 {
            s.to_string()
        } else {
            return None;
        }
    } else if let Some(s) = word.strip_suffix("ed") {
        if s.len() >= 4 {
            s.to_string()
        } else {
            return None;
        }
    } else if let Some(s) = word.strip_suffix("ies") {
        format!("{s}y")
    } else if let Some(s) = word.strip_suffix("es") {
        if s.len() >= 4 {
            s.to_string()
        } else {
            return None;
        }
    } else if let Some(s) = word.strip_suffix('s') {
        if s.len() >= 4 && !s.ends_with('s') {
            s.to_string()
        } else {
            return None;
        }
    } else {
        return None;
    };
    Some(format!("morph:{stem}"))
}

#[derive(Clone, Debug)]
pub struct BuiltSearchResult {
    pub menu_ids: Vec<u64>,
    pub pool_ids: Vec<u64>,
    pub scores_by_id: HashMap<u64, f64>,
    pub group_strengths: HashMap<u64, Vec<f32>>,
    pub group_count: usize,
    pub helper_lookups: usize,
    pub helper_lookup_ns: u64,
}

#[derive(Default)]
pub struct EngineScratch {
    pub touched: Vec<u32>,
    pub doc_stamp: Vec<u32>,
    pub epoch: u32,
    pub lexical: Vec<f32>,
    pub cov_weight: Vec<f32>,
    pub helper_scratch_bytes: usize,
}

impl EngineScratch {
    pub fn with_capacity(n_docs: usize, use_helper_scratch: bool) -> Self {
        let helper_buf = if use_helper_scratch { n_docs * 16 } else { 0 };
        Self {
            touched: Vec::with_capacity(n_docs.min(512)),
            doc_stamp: vec![0; n_docs],
            epoch: 0,
            lexical: vec![0.0; n_docs],
            cov_weight: vec![0.0; n_docs],
            helper_scratch_bytes: helper_buf,
        }
    }
}

pub struct Gen02Index {
    pub cfg: VariantConfig,
    external_ids: Vec<u64>,
    doc_token_counts: Vec<usize>,
    mean_doc_tokens: f32,
    field_lens: Vec<[u32; 2]>,
    // Separate namespaces! Literal terms strictly preserved untouched!
    literal_df: HashMap<String, u32>,
    literal_postings: HashMap<String, Vec<Posting>>,
    literal_positions: Vec<HashMap<String, Vec<PosOcc>>>, // per doc literal positions for exact O(match) Stage 3
    // M04.1 separate canonical whole-identifier alias namespace
    alias_postings: HashMap<String, Vec<Posting>>,
    alias_positions: Vec<HashMap<String, Vec<PosOcc>>>,
    // M04.2 separate morphology namespace
    morph_postings: HashMap<String, Vec<Posting>>,
    morph_positions: Vec<HashMap<String, Vec<PosOcc>>>,
    // M05.2 closed-class helper representation (explicitly accounted!)
    helper_docs: Vec<Vec<HelperOcc>>,
    // M06 temporal metadata & text status flags
    temporal_docs: Vec<TemporalMeta>,
    text_stale_marker: Vec<bool>,
    footprint: Gen02IndexFootprint,
}

impl Gen02Index {
    pub fn build(passages: &[PassageRecord], multi_field: bool, cfg: VariantConfig) -> Self {
        let mut docs: Vec<&PassageRecord> = passages.iter().collect();
        docs.sort_unstable_by_key(|p| p.id);
        let n = docs.len();
        let mut external_ids = Vec::with_capacity(n);
        let mut doc_token_counts = Vec::with_capacity(n);
        let mut field_lens = Vec::with_capacity(n);
        let mut tot0 = 0_u64;
        let mut tot1 = 0_u64;

        let mut doc_lit_tfs: Vec<(HashMap<String, u32>, HashMap<String, u32>)> =
            Vec::with_capacity(n);
        let mut literal_df: HashMap<String, u32> = HashMap::new();
        let mut literal_positions: Vec<HashMap<String, Vec<PosOcc>>> = vec![HashMap::new(); n];

        let use_alias = cfg.m04_compound_alias_quality.is_some();
        let mut doc_alias_tfs: Vec<(HashMap<String, u32>, HashMap<String, u32>)> =
            Vec::with_capacity(n);
        let mut alias_df: HashMap<String, u32> = HashMap::new();
        let mut alias_positions: Vec<HashMap<String, Vec<PosOcc>>> = vec![HashMap::new(); n];

        let use_morph = cfg.m04_morph_quality.is_some();
        let mut doc_morph_tfs: Vec<(HashMap<String, u32>, HashMap<String, u32>)> =
            Vec::with_capacity(n);
        let mut morph_df: HashMap<String, u32> = HashMap::new();
        let mut morph_positions: Vec<HashMap<String, Vec<PosOcc>>> = vec![HashMap::new(); n];

        let use_helpers = cfg.m05_passive_max_window.is_some();
        let mut helper_docs: Vec<Vec<HelperOcc>> = Vec::with_capacity(n);

        let mut temporal_docs: Vec<TemporalMeta> = Vec::with_capacity(n);
        let mut text_stale_marker: Vec<bool> = Vec::with_capacity(n);

        for (di, p) in docs.iter().enumerate() {
            external_ids.push(p.id);
            let ftexts: [&str; 2] = if multi_field {
                [&p.title, &p.text]
            } else {
                ["", &p.text]
            };
            let mut tf0 = HashMap::new();
            let mut tf1 = HashMap::new();
            let mut seen_lit = HashSet::new();
            let mut atf0 = HashMap::new();
            let mut atf1 = HashMap::new();
            let mut seen_alias = HashSet::new();
            let mut mtf0 = HashMap::new();
            let mut mtf1 = HashMap::new();
            let mut seen_morph = HashSet::new();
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
                let tmap = if fi == 0 { &mut tf0 } else { &mut tf1 };
                let mmap = if fi == 0 { &mut mtf0 } else { &mut mtf1 };
                for o in toks {
                    *tmap.entry(o.token.clone()).or_insert(0) += 1;
                    seen_lit.insert(o.token.clone());
                    literal_positions[di]
                        .entry(o.token.clone())
                        .or_default()
                        .push(PosOcc {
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
                            h_occs.push(HelperOcc {
                                field: fi as u16,
                                pos: o.position,
                                seg: o.segment as u16,
                                kind,
                            });
                        }
                    }
                    if use_morph {
                        if let Some(st) = morph_canonical_stem(&o.token) {
                            *mmap.entry(st.clone()).or_insert(0) += 1;
                            seen_morph.insert(st.clone());
                            morph_positions[di].entry(st).or_default().push(PosOcc {
                                field: fi as u16,
                                pos: o.position,
                                seg: o.segment as u16,
                            });
                        }
                    }
                }
                if use_alias {
                    let amap = if fi == 0 { &mut atf0 } else { &mut atf1 };
                    for (sig, _parts, approx_pos) in extract_compound_canonical_aliases(ft) {
                        *amap.entry(sig.clone()).or_insert(0) += 1;
                        seen_alias.insert(sig.clone());
                        alias_positions[di].entry(sig).or_default().push(PosOcc {
                            field: fi as u16,
                            pos: approx_pos as u32,
                            seg: 0,
                        });
                    }
                }
            }
            for w in seen_lit {
                *literal_df.entry(w).or_insert(0) += 1;
            }
            for a in seen_alias {
                *alias_df.entry(a).or_insert(0) += 1;
            }
            for m in seen_morph {
                *morph_df.entry(m).or_insert(0) += 1;
            }
            doc_token_counts.push((lens[0] + lens[1]) as usize);
            field_lens.push(lens);
            doc_lit_tfs.push((tf0, tf1));
            doc_alias_tfs.push((atf0, atf1));
            doc_morph_tfs.push((mtf0, mtf1));
            helper_docs.push(h_occs);

            // Textual structural deprecated/superseded header detector (M06.2: opening title or seg0)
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

            temporal_docs.push(TemporalMeta {
                valid_from: p.validity_from_ms,
                valid_to: p.validity_to_ms,
                revision_group: p.revision_group.clone(),
            });
        }

        let denom = n.max(1) as f32;
        let avg0 = (tot0 as f32 / denom).max(1.0);
        let avg1 = (tot1 as f32 / denom).max(1.0);
        let mean_doc_tokens = (doc_token_counts.iter().sum::<usize>() as f32 / denom).max(1.0);

        let build_postings = |doc_tfs: &[(HashMap<String, u32>, HashMap<String, u32>)],
                              dfs: &HashMap<String, u32>|
         -> HashMap<String, Vec<Posting>> {
            let mut map: HashMap<String, Vec<Posting>> = HashMap::new();
            for (di, (t0, t1)) in doc_tfs.iter().enumerate() {
                let n0 = (1.0 - cfg.length_b + cfg.length_b * (field_lens[di][0] as f32) / avg0)
                    .max(0.01);
                let n1 = (1.0 - cfg.length_b + cfg.length_b * (field_lens[di][1] as f32) / avg1)
                    .max(0.01);
                let damp = if cfg.doc_total_len_damp_alpha > 0.0 {
                    (mean_doc_tokens / (doc_token_counts[di].max(1) as f32))
                        .min(1.0)
                        .powf(cfg.doc_total_len_damp_alpha)
                } else {
                    1.0
                };
                let mut combined: BTreeMap<&str, f32> = BTreeMap::new();
                if multi_field {
                    for (t, &c) in t0 {
                        *combined.entry(t.as_str()).or_insert(0.0) +=
                            cfg.title_weight * (c as f32) / n0;
                    }
                }
                for (t, &c) in t1 {
                    *combined.entry(t.as_str()).or_insert(0.0) += cfg.body_weight * (c as f32) / n1;
                }
                for (term, wtf) in combined {
                    let df = dfs[term] as f32;
                    let nf = n as f32;
                    let idf = (1.0 + (nf - df + 0.5) / (df + 0.5)).ln();
                    let imp = idf * (cfg.k1 + 1.0) * wtf / (cfg.k1 + wtf) * damp;
                    map.entry(term.to_string()).or_default().push(Posting {
                        doc: di as u32,
                        impact: imp,
                    });
                }
            }
            map
        };

        let literal_postings = build_postings(&doc_lit_tfs, &literal_df);
        let alias_postings = if use_alias {
            build_postings(&doc_alias_tfs, &alias_df)
        } else {
            HashMap::new()
        };
        let morph_postings = if use_morph {
            build_postings(&doc_morph_tfs, &morph_df)
        } else {
            HashMap::new()
        };

        // Base QPS index bytes accounting (`terms + doc meta + postings + positions`, aligned to QpsIndex::stats)
        let lit_terms_bytes: usize = literal_df.keys().map(|k| k.len() + 24).sum();
        let lit_rows: usize = literal_postings.values().map(Vec::len).sum();
        let lit_pos_count: usize = literal_positions
            .iter()
            .flat_map(|m| m.values())
            .map(Vec::len)
            .sum();
        let base_index_bytes = lit_terms_bytes
            + n * 32
            + lit_rows * 16 // PostingRecord (8) + posting_field_impacts (8 for 2 fields)
            + lit_pos_count * 8;

        let alias_index_bytes = if use_alias {
            alias_df.keys().map(|k| k.len() + 24).sum::<usize>()
                + alias_postings.values().map(Vec::len).sum::<usize>() * 16
                + alias_positions
                    .iter()
                    .flat_map(|m| m.values())
                    .map(Vec::len)
                    .sum::<usize>()
                    * 8
        } else {
            0
        };
        let morph_index_bytes = if use_morph {
            morph_df.keys().map(|k| k.len() + 24).sum::<usize>()
                + morph_postings.values().map(Vec::len).sum::<usize>() * 16
                + morph_positions
                    .iter()
                    .flat_map(|m| m.values())
                    .map(Vec::len)
                    .sum::<usize>()
                    * 8
        } else {
            0
        };
        let helper_index_bytes = if use_helpers {
            n * std::mem::size_of::<Vec<HelperOcc>>()
                + helper_docs
                    .iter()
                    .map(|v| v.len() * std::mem::size_of::<HelperOcc>())
                    .sum::<usize>()
        } else {
            0
        };
        let temporal_meta_bytes = if cfg.m06_meta_mode != TemporalMode::Disabled {
            n * 32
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
            doc_token_counts,
            mean_doc_tokens,
            field_lens,
            literal_df,
            literal_postings,
            literal_positions,
            alias_postings,
            alias_positions,
            morph_postings,
            morph_positions,
            helper_docs,
            temporal_docs,
            text_stale_marker,
            footprint: Gen02IndexFootprint {
                base_index_bytes,
                alias_index_bytes,
                morph_index_bytes,
                helper_index_bytes,
                temporal_meta_bytes,
                total_index_bytes,
            },
        }
    }

    pub fn footprint(&self) -> &Gen02IndexFootprint {
        &self.footprint
    }

    fn candidate_limit(&self, group_count: usize, top_k: usize) -> usize {
        if self.cfg.exhaustive_pool {
            return self.external_ids.len();
        }
        let req = if group_count == 1 {
            top_k.saturating_mul(4).max(top_k)
        } else {
            top_k.saturating_mul(16).max(64)
        };
        req.min(256).max(top_k)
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
        // M06.1 only stands down on explicit comparative / multi-version diff intents (NOT `as_of_<T>`, which binds `t_ref = T`).
        let m061_standdown = [
            "compare",
            "diff",
            "between",
            "historical_diff",
            "comparative_versions",
        ]
        .iter()
        .any(|k| low.contains(k));
        // M06.2 has no timestamps, so it stands down on ALL explicit historical/version/comparative/audit queries.
        let m062_standdown = m061_standdown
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
        (explicit_as_of, m061_standdown, m062_standdown)
    }

    pub fn search(
        &self,
        query_text: &str,
        top_k: usize,
        scratch: &mut EngineScratch,
    ) -> Result<BuiltSearchResult, &'static str> {
        let raw_toks = tokenize_qps_exact(query_text);
        if raw_toks.is_empty() {
            return Err("EmptyQuery");
        }
        if raw_toks.len() > MAX_QUERY_GROUPS {
            return Err("QueryTooLarge");
        }
        let group_count = raw_toks.len();
        let n_docs = self.external_ids.len();

        // Prepare alias lookup by position if M04.1 active
        let aliases_by_pos: HashMap<usize, String> =
            if self.cfg.m04_compound_alias_quality.is_some() {
                extract_compound_canonical_aliases(query_text)
                    .into_iter()
                    .map(|(sig, _parts, pos)| (pos, sig))
                    .collect()
            } else {
                HashMap::new()
            };

        #[derive(Clone, Copy)]
        enum Ns {
            Literal,
            Alias,
            Morph,
        }
        struct ExpItem {
            ns: Ns,
            term: String,
            quality: f32,
        }

        let mut groups: Vec<Vec<ExpItem>> = Vec::with_capacity(group_count);
        let mut group_rarities: Vec<f32> = Vec::with_capacity(group_count);
        for (gi, tok) in raw_toks.iter().enumerate() {
            let mut exps = Vec::with_capacity(3);
            exps.push(ExpItem {
                ns: Ns::Literal,
                term: tok.token.clone(),
                quality: 1.0,
            });
            if let Some(aq) = self.cfg.m04_compound_alias_quality {
                if let Some(sig) = aliases_by_pos.get(&gi) {
                    exps.push(ExpItem {
                        ns: Ns::Alias,
                        term: sig.clone(),
                        quality: aq,
                    });
                }
            }
            if let Some(mq) = self.cfg.m04_morph_quality {
                if let Some(st) = morph_canonical_stem(&tok.token) {
                    exps.push(ExpItem {
                        ns: Ns::Morph,
                        term: st,
                        quality: mq,
                    });
                }
            }
            let df = self.literal_df.get(&tok.token).copied().unwrap_or(0) as f32;
            let rarity = (1.0 + (n_docs as f32 - df + 0.5) / (df + 0.5)).ln();
            group_rarities.push(rarity);
            groups.push(exps);
        }

        // Accumulate concept-group max pooling identically to QpsIndex
        scratch.epoch = scratch.epoch.wrapping_add(1);
        if scratch.epoch == 0 {
            scratch.doc_stamp.fill(0);
            scratch.epoch = 1;
        }
        scratch.touched.clear();

        // Store per-touched-doc group winners lazily inside compact vectors indexed by touched pos?
        // Using flat array `winner_per_doc_group` sized n_docs*group_count or HashMap for touched:
        let mut doc_group_scores: HashMap<u32, Vec<(f32, f32, Option<(Ns, String)>)>> =
            HashMap::new();

        for (g, exps) in groups.iter().enumerate() {
            let mut g_best: HashMap<u32, (f32, f32, Ns, usize)> = HashMap::new();
            for (ei, exp) in exps.iter().enumerate() {
                let plist = match exp.ns {
                    Ns::Literal => self.literal_postings.get(&exp.term),
                    Ns::Alias => self.alias_postings.get(&exp.term),
                    Ns::Morph => self.morph_postings.get(&exp.term),
                };
                let Some(rows) = plist else { continue };
                for &row in rows {
                    let sc = row.impact * exp.quality;
                    let ent = g_best
                        .entry(row.doc)
                        .or_insert((sc, exp.quality, exp.ns, ei));
                    if sc > ent.0 {
                        *ent = (sc, exp.quality, exp.ns, ei);
                    }
                }
            }
            for (doc, (sc, q, ns, ei)) in g_best {
                let idx = doc as usize;
                if scratch.doc_stamp[idx] != scratch.epoch {
                    scratch.doc_stamp[idx] = scratch.epoch;
                    scratch.lexical[idx] = 0.0;
                    scratch.cov_weight[idx] = 0.0;
                    scratch.touched.push(doc);
                }
                scratch.lexical[idx] += sc;
                let w_g = if self.cfg.idf_blend > 0.0 {
                    let sum_r: f32 = group_rarities.iter().sum::<f32>().max(1e-6);
                    let r_norm = group_rarities[g] * (group_count as f32) / sum_r;
                    (1.0 - self.cfg.idf_blend) + self.cfg.idf_blend * r_norm
                } else {
                    1.0
                };
                scratch.cov_weight[idx] += q * w_g;
                let vec_ref = doc_group_scores
                    .entry(doc)
                    .or_insert_with(|| vec![(0.0, 0.0, None); group_count]);
                vec_ref[g] = (sc, q, Some((ns, exps[ei].term.clone())));
            }
        }

        let total_weight = group_count as f32;
        let mut pool_cands: Vec<(f32, u32, f32)> = Vec::new();
        for &doc in &scratch.touched {
            let idx = doc as usize;
            let cov = (scratch.cov_weight[idx] / total_weight).clamp(0.0, 1.0);
            if cov >= self.cfg.coverage_floor {
                let cf = if (self.cfg.coverage_exponent - 2.0).abs() < 1e-6 {
                    cov * cov
                } else if (self.cfg.coverage_exponent - 1.0).abs() < 1e-6 {
                    cov
                } else {
                    cov.powf(self.cfg.coverage_exponent)
                };
                let cs = scratch.lexical[idx] * cf;
                pool_cands.push((cs, doc, cov));
            }
        }

        let limit = self.candidate_limit(group_count, top_k);
        pool_cands.sort_unstable_by(|a, b| b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
        pool_cands.truncate(limit);

        let (explicit_as_of, m061_standdown, m062_standdown) = self.parse_query_intent(query_text);
        let implicit_t_now = 10_000_000_i64;
        let t_ref = explicit_as_of.unwrap_or(implicit_t_now);

        // Compute best validity_from per revision_group inside pool_cands for M06.1 supersession
        let mut active_rev_max: HashMap<String, i64> = HashMap::new();
        if self.cfg.m06_meta_mode != TemporalMode::Disabled {
            for &(_, doc, _) in &pool_cands {
                let tm = &self.temporal_docs[doc as usize];
                let ok_iv = tm.valid_from.is_none_or(|vf| vf <= t_ref)
                    && tm.valid_to.is_none_or(|vt| t_ref < vt);
                if ok_iv {
                    if let (Some(rg), Some(vf)) = (&tm.revision_group, tm.valid_from) {
                        let e = active_rev_max.entry(rg.clone()).or_insert(i64::MIN);
                        if vf > *e {
                            *e = vf;
                        }
                    }
                }
            }
        }

        // Stage 3 Coherence & M05 / M06 Scoring
        let mut helper_lookups = 0_usize;
        let mut helper_lookup_ns = 0_u64;
        let mut pool_scored: Vec<(f64, u32)> = Vec::with_capacity(pool_cands.len());
        let mut scores_by_id: HashMap<u64, f64> = HashMap::with_capacity(pool_cands.len());
        let mut group_strengths: HashMap<u64, Vec<f32>> = HashMap::with_capacity(pool_cands.len());

        for &(cs, doc, _cov) in &pool_cands {
            let di = doc as usize;
            let winners = &doc_group_scores[&doc];
            let matched_total = winners.iter().filter(|w| w.2.is_some()).count().max(1);

            // Build field -> sorted Vec<(pos, seg, group_mask)>
            let mut by_field: [Vec<(u32, u16, Vec<usize>)>; 2] = [Vec::new(), Vec::new()];
            for (g, w) in winners.iter().enumerate() {
                let Some((ns, ref term)) = w.2 else { continue };
                let occs_opt = match ns {
                    Ns::Literal => self.literal_positions[di].get(term),
                    Ns::Alias => self.alias_positions[di].get(term),
                    Ns::Morph => self.morph_positions[di].get(term),
                };
                if let Some(occs) = occs_opt {
                    for &po in occs {
                        by_field[po.field as usize].push((po.pos, po.seg, vec![g]));
                    }
                }
            }

            let mut best_coh = 0.0_f32;
            for fi in 0..2 {
                let raw = &mut by_field[fi];
                if raw.is_empty() {
                    continue;
                }
                raw.sort_unstable_by_key(|x| x.0);
                // Merge identical positions
                let mut fpg: Vec<(u32, u16, u64)> = Vec::with_capacity(raw.len());
                for (p, seg, gs) in raw.iter() {
                    let mut m = 0_u64;
                    for &g in gs {
                        m |= 1_u64 << g;
                    }
                    if let Some(last) = fpg.last_mut() {
                        if last.0 == *p {
                            last.2 |= m;
                            continue;
                        }
                    }
                    fpg.push((*p, *seg, m));
                }

                let mut field_mask = 0_u64;
                for item in &fpg {
                    field_mask |= item.2;
                }
                let f_groups = field_mask.count_ones() as usize;
                let f_cov = f_groups as f32 / matched_total as f32;

                // Proximity
                let prox = if self.cfg.proximity_weight != 0.0 {
                    let best_span = if f_groups <= 1 {
                        1_u32
                    } else {
                        let mut cnt = [0_u16; MAX_QUERY_GROUPS];
                        let mut pres = 0_usize;
                        let mut left = 0_usize;
                        let mut bs = u32::MAX;
                        for right in 0..fpg.len() {
                            for g in 0..group_count {
                                if fpg[right].2 & (1_u64 << g) != 0 {
                                    if cnt[g] == 0 {
                                        pres += 1;
                                    }
                                    cnt[g] += 1;
                                }
                            }
                            while pres == f_groups {
                                bs = bs.min(fpg[right].0.saturating_sub(fpg[left].0) + 1);
                                for g in 0..group_count {
                                    if fpg[left].2 & (1_u64 << g) != 0 {
                                        cnt[g] -= 1;
                                        if cnt[g] == 0 {
                                            pres -= 1;
                                        }
                                    }
                                }
                                left += 1;
                            }
                        }
                        bs
                    };
                    let excess = best_span.saturating_sub(f_groups as u32) as f32;
                    f_cov / (1.0 + excess / self.cfg.proximity_decay.max(1.0))
                } else {
                    0.0
                };

                // Order (with optional M05.1 segment-local & M05.2 passive voice correspondence!)
                let mut raw_ord = if self.cfg.order_weight != 0.0 {
                    match self.cfg.order_scope {
                        OrderScope::GlobalField => ordered_fraction_slice(&fpg, winners),
                        OrderScope::WithinFrozenSegment => {
                            best_segment_ordered_fraction(&fpg, winners)
                        }
                        OrderScope::MaxSegmentAndWindow6 => {
                            let seg_f = best_segment_ordered_fraction(&fpg, winners);
                            let win_f = best_window_ordered_fraction(&fpg, winners, 6);
                            seg_f.max(win_f)
                        }
                    }
                } else {
                    0.0
                };

                if let Some(max_win) = self.cfg.m05_passive_max_window {
                    let t_h = Instant::now();
                    helper_lookups += 1;
                    let passive_adj = check_passive_correspondence(
                        &fpg,
                        &self.helper_docs[di],
                        fi as u16,
                        group_count,
                        max_win,
                        self.cfg.m05_voice_order_bonus,
                    );
                    helper_lookup_ns += t_h.elapsed().as_nanos() as u64;
                    if let Some(new_ord) = passive_adj {
                        raw_ord = new_ord;
                    }
                }
                let ord = raw_ord * f_cov;

                // Phrase
                let phr = if self.cfg.phrase_weight != 0.0 && matched_total == group_count {
                    if exact_phrase_slice(&fpg, group_count) {
                        1.0
                    } else {
                        0.0
                    }
                } else {
                    0.0
                };

                // Segment concentration
                let seg = if self.cfg.segment_weight != 0.0 {
                    let mut best = 0_u32;
                    let mut cur = 0;
                    while cur < fpg.len() {
                        let s = fpg[cur].1;
                        let mut sm = 0_u64;
                        while cur < fpg.len() && fpg[cur].1 == s {
                            sm |= fpg[cur].2;
                            cur += 1;
                        }
                        best = best.max(sm.count_ones());
                    }
                    best as f32 / matched_total as f32
                } else {
                    0.0
                };

                let tot = self.cfg.proximity_weight * prox
                    + self.cfg.order_weight * ord
                    + self.cfg.phrase_weight * phr
                    + self.cfg.segment_weight * seg;
                if tot > best_coh {
                    best_coh = tot;
                }
            }

            let mut final_sc = (cs * (1.0 + best_coh)) as f64;

            // M06.1 Observability-Extension Temporal Metadata Bracket
            if self.cfg.m06_meta_mode != TemporalMode::Disabled && !m061_standdown {
                let tm = &self.temporal_docs[di];
                let ok_iv = tm.valid_from.is_none_or(|vf| vf <= t_ref)
                    && tm.valid_to.is_none_or(|vt| t_ref < vt);
                let is_superseded =
                    if let (Some(rg), Some(vf)) = (&tm.revision_group, tm.valid_from) {
                        active_rev_max.get(rg).is_some_and(|&mx| vf < mx)
                    } else {
                        false
                    };
                if !ok_iv || is_superseded {
                    match self.cfg.m06_meta_mode {
                        TemporalMode::HardFilter => continue,
                        TemporalMode::SoftFloor0p05 => final_sc *= 0.05,
                        TemporalMode::Disabled => {}
                    }
                }
            } else if let Some(sf) = self.cfg.m06_text_stale_factor {
                // M06.2 stands down completely on explicit historical/version/comparative/supersession-audit queries!
                if !m062_standdown && self.text_stale_marker[di] {
                    final_sc *= f64::from(sf);
                }
            }

            let ext_id = self.external_ids[di];
            scores_by_id.insert(ext_id, final_sc);
            group_strengths.insert(ext_id, winners.iter().map(|w| w.0).collect());
            pool_scored.push((final_sc, doc));
        }

        // Baseline pool ordering
        pool_scored.sort_unstable_by(|a, b| b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
        let pool_ids: Vec<u64> = pool_scored
            .iter()
            .map(|&(_, d)| self.external_ids[d as usize])
            .collect();

        // Menu selection: frozen top_k vs M01.1 normalized marginal concept-group coverage
        let menu_ids = if let Some(lambda) = self.cfg.m01_menu_lambda {
            select_m01_1_menu(
                &pool_scored,
                &self.external_ids,
                &group_strengths,
                group_count,
                top_k,
                lambda,
            )
        } else {
            pool_ids.iter().copied().take(top_k).collect()
        };

        Ok(BuiltSearchResult {
            menu_ids,
            pool_ids,
            scores_by_id,
            group_strengths,
            group_count,
            helper_lookups,
            helper_lookup_ns,
        })
    }
}

fn select_m01_1_menu(
    pool_scored: &[(f64, u32)],
    external_ids: &[u64],
    group_strengths: &HashMap<u64, Vec<f32>>,
    group_count: usize,
    top_k: usize,
    lambda: f64,
) -> Vec<u64> {
    let eps = 1e-9_f64;
    let max_v2 = pool_scored.iter().map(|x| x.0).fold(0.0_f64, f64::max);
    let mut pool_max_g = vec![0.0_f32; group_count];
    for &(_, d) in pool_scored {
        let ext = external_ids[d as usize];
        for (g, &val) in group_strengths[&ext].iter().enumerate() {
            if val > pool_max_g[g] {
                pool_max_g[g] = val;
            }
        }
    }
    let m_pool: f64 = pool_max_g.iter().map(|&x| f64::from(x)).sum();

    let mut cur_g = vec![0.0_f32; group_count];
    let mut remaining: Vec<(f64, u32)> = pool_scored.to_vec();
    let mut selected = Vec::with_capacity(top_k.min(remaining.len()));

    while selected.len() < top_k && !remaining.is_empty() {
        let mut best_idx = 0;
        let mut best_obj = f64::NEG_INFINITY;
        let mut best_v2 = f64::NEG_INFINITY;
        let mut best_doc = u32::MAX;

        for (i, &(sc, doc)) in remaining.iter().enumerate() {
            let ext = external_ids[doc as usize];
            let v2_norm = if max_v2 <= eps {
                0.0
            } else {
                sc / (max_v2 + eps)
            };
            let marg = if m_pool <= eps {
                0.0
            } else {
                group_strengths[&ext]
                    .iter()
                    .enumerate()
                    .map(|(g, &v)| f64::from((v - cur_g[g]).max(0.0)))
                    .sum::<f64>()
                    / m_pool
            };
            let obj = (1.0 - lambda) * v2_norm + lambda * marg;
            let cmp = obj
                .total_cmp(&best_obj)
                .then_with(|| sc.total_cmp(&best_v2))
                .then_with(|| best_doc.cmp(&doc));
            if i == 0 || cmp == Ordering::Greater {
                best_idx = i;
                best_obj = obj;
                best_v2 = sc;
                best_doc = doc;
            }
        }
        let (_, chosen_doc) = remaining.remove(best_idx);
        let ext = external_ids[chosen_doc as usize];
        selected.push(ext);
        for (g, &v) in group_strengths[&ext].iter().enumerate() {
            if v > cur_g[g] {
                cur_g[g] = v;
            }
        }
    }
    selected
}

fn ordered_fraction_slice<T>(fpg: &[(u32, u16, u64)], winners: &[(f32, f32, Option<T>)]) -> f32 {
    let expected = winners.iter().filter(|w| w.2.is_some()).count();
    if expected <= 1 {
        return 1.0;
    }
    let mut cur = 0;
    let mut ord = 0;
    for (g, w) in winners.iter().enumerate() {
        if w.2.is_none() {
            continue;
        }
        if let Some(off) = fpg[cur..].iter().position(|it| it.2 & (1_u64 << g) != 0) {
            cur += off + 1;
            ord += 1;
        }
    }
    ord as f32 / expected as f32
}

fn best_segment_ordered_fraction<T>(
    fpg: &[(u32, u16, u64)],
    winners: &[(f32, f32, Option<T>)],
) -> f32 {
    let expected = winners.iter().filter(|w| w.2.is_some()).count();
    if expected <= 1 {
        return 1.0;
    }
    let mut best = 0.0_f32;
    let mut cur = 0;
    while cur < fpg.len() {
        let s = fpg[cur].1;
        let start = cur;
        while cur < fpg.len() && fpg[cur].1 == s {
            cur += 1;
        }
        best = best.max(ordered_fraction_slice(&fpg[start..cur], winners));
    }
    best
}

fn best_window_ordered_fraction<T>(
    fpg: &[(u32, u16, u64)],
    winners: &[(f32, f32, Option<T>)],
    win: u32,
) -> f32 {
    let expected = winners.iter().filter(|w| w.2.is_some()).count();
    if expected <= 1 {
        return 1.0;
    }
    let mut best = 0.0_f32;
    for i in 0..fpg.len() {
        let p0 = fpg[i].0;
        let end = fpg[i..].iter().take_while(|x| x.0 - p0 < win).count() + i;
        best = best.max(ordered_fraction_slice(&fpg[i..end], winners));
    }
    best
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

/// M05.2 Closed-class passive auxiliary correspondence:
/// Detects `<Pat> (is|was|are|were|be|been) <V> by <Ag>` inside same frozen segment and window <= max_win.
/// Resolves active query `(q_ag, q_v, q_pat)`: boosts when `by_Ag` corresponds to earlier query entity and `pre_aux_Pat`
/// corresponds to later query entity, and rejects swapped passive foils (`pre_aux_Pat` == earlier query entity)!
fn check_passive_correspondence(
    fpg: &[(u32, u16, u64)],
    helpers: &[HelperOcc],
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
        // Look for `<V>` at h_aux.pos + 1..=2, `by` at +1..=2 after `<V>` inside same segment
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
        // Find nearest pre-aux entity `pat` and post-by entity `ag` within `max_win`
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
        // Canonical passive correspondence (`Pat is V by Ag` matches active query `Ag V Pat`):
        // If `ag_g < v_g && v_g < pat_g`, this document asserts exact `(Ag -> V -> Pat)`!
        if ag_g < v_g && v_g < pat_g {
            return Some(bonus);
        }
        // Conversely, if literal `pat_g < v_g && v_g < ag_g` (`Agent is V by Patient`), literal order was misleading -> demote!
        if pat_g < v_g && v_g < ag_g {
            return Some(0.5);
        }
    }
    None
}
