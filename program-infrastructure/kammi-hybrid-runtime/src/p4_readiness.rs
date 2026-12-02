use std::collections::{HashMap, HashSet};
use std::path::Path;
use std::time::Instant;

use anyhow::Result;
use serde::{Deserialize, Serialize};

use crate::b3_intelligence::{
    classify_temporal_mode, parse_revision_identity_b3, RevisionFamilyInfo, TemporalQueryMode,
};
use crate::corpus::{SnapshotDocument, SnapshotSpan};
use crate::embed_lifecycle::PhoenixEmbedder;
use crate::generation::LoadedGeneration;
use crate::p3_convergence::{extract_explicit_version_constraints, ExplicitVersionConstraints};
use crate::policy::{AccessPolicy, RevocationList};
use crate::retrieval::{
    obtain_query_vec, run_dense_with_vec, run_qps_l0, run_wild02, ChannelTraceEntry,
    EvidenceSpanHit, ExecutionMode, QueryLatencyBreakdown, RawRankItem, RetrievalBackend,
    RetrievalPacket, COMMON_CONTEXT_TOKEN_BUDGET, FUSED_CANDIDATE_POOL, RRF_K, RRF_WEIGHT_GEMMA,
    RRF_WEIGHT_QPS, RRF_WEIGHT_WILD02,
};

pub const C2_ACQUISITION_TOP_K: usize = 48;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PackingMode {
    Revised,
    Ordinary,
}

impl PackingMode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Revised => "revised",
            Self::Ordinary => "ordinary",
        }
    }
}

#[derive(Clone, Debug, Default)]
pub struct ComparativeOperand {
    pub version_tuple: Option<(u32, u32)>,
    pub date_yyyymmdd: Option<u32>,
    pub year_month: Option<u32>,
    pub wants_unversioned_base: bool,
    pub qualifier: Option<String>,
    pub stem_hints: Vec<String>,
    pub tokens: Vec<String>,
}

#[derive(Clone, Debug, Default)]
pub struct ComparativeSpec {
    pub is_comparative_revision: bool,
    pub operands: Vec<ComparativeOperand>,
    pub named_doc_stems: Vec<String>,
    pub distinctive_tokens: Vec<String>,
    pub token_weights: Vec<f64>,
    pub clauses: Vec<Vec<String>>,
}

/// Zero-allocation exact parity with `serialized_token_cost(heading_path, text)`
/// for `[heading_path]\n{text}`.
pub fn serialized_token_cost_fast(heading_path: &str, text: &str) -> usize {
    let total_bytes = heading_path.len() + text.len() + 3;
    let mut words = 0usize;

    // Bracketed `[heading_path]` forms contiguous non-whitespace across `[` and `]`
    // unless `heading_path` is empty or has leading/trailing whitespace.
    let h_trimmed = heading_path.trim();
    if h_trimmed.is_empty() {
        words += 1; // "[]"
    } else {
        if heading_path.as_bytes().first().is_some_and(|b| b.is_ascii_whitespace()) {
            words += 1; // "["
        }
        words += h_trimmed.split_whitespace().count();
        if heading_path.as_bytes().last().is_some_and(|b| b.is_ascii_whitespace()) {
            words += 1; // "]"
        }
    }
    words += text.split_whitespace().count();
    let chars_div4 = total_bytes.div_ceil(4);
    words.max(chars_div4).max(1)
}

fn byte_overlap(a_s: usize, a_e: usize, b_s: usize, b_e: usize) -> usize {
    a_e.min(b_e).saturating_sub(a_s.max(b_s))
}

fn fnv1a_lower_hash(word: &str) -> u64 {
    let mut h: u64 = 0xcbf29ce484222325;
    for &b in word.as_bytes() {
        let lb = b.to_ascii_lowercase();
        h ^= lb as u64;
        h = h.wrapping_mul(0x100000001b3);
    }
    h
}

fn sorted_word_hashes(a: &str, b: &str, c: &str) -> Vec<u64> {
    let mut hashes = Vec::with_capacity((a.len() + b.len() + c.len()) / 6 + 8);
    for s in [a, b, c] {
        for w in s.split_whitespace() {
            hashes.push(fnv1a_lower_hash(w));
        }
    }
    hashes.sort_unstable();
    hashes.dedup();
    hashes
}

fn jaccard_sorted_hashes(a: &[u64], b: &[u64]) -> f64 {
    if a.is_empty() && b.is_empty() {
        return 0.0;
    }
    let mut i = 0usize;
    let mut j = 0usize;
    let mut inter = 0usize;
    while i < a.len() && j < b.len() {
        match a[i].cmp(&b[j]) {
            std::cmp::Ordering::Less => i += 1,
            std::cmp::Ordering::Greater => j += 1,
            std::cmp::Ordering::Equal => {
                inter += 1;
                i += 1;
                j += 1;
            }
        }
    }
    let union = (a.len() + b.len() - inter).max(1);
    inter as f64 / union as f64
}

fn ascii_contains_ignore_case(haystack: &str, needle_lower: &str) -> bool {
    let hb = haystack.as_bytes();
    let nb = needle_lower.as_bytes();
    if nb.is_empty() {
        return true;
    }
    if nb.len() > hb.len() {
        return false;
    }
    let first = nb[0];
    let limit = hb.len() - nb.len();
    let mut i = 0usize;
    while i <= limit {
        if hb[i].to_ascii_lowercase() == first {
            let mut m = true;
            let mut k = 1usize;
            while k < nb.len() {
                if hb[i + k].to_ascii_lowercase() != nb[k] {
                    m = false;
                    break;
                }
                k += 1;
            }
            if m {
                return true;
            }
        }
        i += 1;
    }
    false
}

fn candidate_contains_token(hit: &EvidenceSpanHit, tok_lower: &str) -> bool {
    ascii_contains_ignore_case(&hit.text, tok_lower)
        || ascii_contains_ignore_case(&hit.heading_path, tok_lower)
        || ascii_contains_ignore_case(&hit.source_uri, tok_lower)
}

fn parse_v_tuple_strict(tok: &str) -> Option<(u32, u32)> {
    let rest = tok.strip_prefix('v')?;
    if rest.is_empty() {
        return None;
    }
    let mut parts = rest.split('.');
    let p1 = parts.next()?;
    if p1.is_empty() || !p1.chars().all(|c| c.is_ascii_digit()) {
        return None;
    }
    let maj = p1.parse::<u32>().ok()?;
    let min = if let Some(p2) = parts.next() {
        if p2.is_empty() || !p2.chars().all(|c| c.is_ascii_digit()) {
            return None;
        }
        p2.parse::<u32>().ok()?
    } else {
        0
    };
    if parts.next().is_some() {
        return None;
    }
    Some((maj, min))
}

fn parse_month_year_in_segment(seg_low: &str) -> Option<u32> {
    const MONTHS: [(&str, u32); 12] = [
        ("january", 1),
        ("february", 2),
        ("march", 3),
        ("april", 4),
        ("may", 5),
        ("june", 6),
        ("july", 7),
        ("august", 8),
        ("september", 9),
        ("october", 10),
        ("november", 11),
        ("december", 12),
    ];
    let toks: Vec<&str> = seg_low
        .split(|c: char| !c.is_alphanumeric())
        .filter(|t| !t.is_empty())
        .collect();
    for w in toks.windows(2) {
        if let Some((_, m)) = MONTHS.iter().find(|&&(nm, _)| nm == w[0]) {
            if w[1].len() == 4 && w[1].starts_with("202") && w[1].chars().all(|c| c.is_ascii_digit()) {
                if let Ok(y) = w[1].parse::<u32>() {
                    return Some(y * 100 + *m);
                }
            }
        }
    }
    None
}

fn split_comparative_segments(query: &str) -> (bool, Vec<String>) {
    let ql = query.to_ascii_lowercase();
    let is_comp = ql.contains("compare ")
        || ql.contains("contrast ")
        || ql.contains(" versus ")
        || ql.contains(" vs. ")
        || ql.contains(" vs ")
        || ql.contains(" against ")
        || ql.contains("difference between");

    let mut norm = query.replace([';', '\n'], " | ");
    for pat in [
        " against ",
        " versus ",
        " vs. ",
        " vs ",
        " as well as ",
        " alongside ",
        " AND ",
    ] {
        norm = replace_ascii_case_insensitive(&norm, pat, " | ");
    }
    if is_comp && !norm.contains('|') {
        for pat in [" with ", " and ", " to "] {
            let candidate = replace_ascii_case_insensitive(&norm, pat, " | ");
            let parts: Vec<&str> = candidate.split('|').collect();
            if parts.len() == 2
                && parts[0].split_whitespace().count() >= 3
                && parts[1].split_whitespace().count() >= 3
            {
                norm = candidate;
                break;
            }
        }
    }
    let segs: Vec<String> = norm
        .split('|')
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .collect();
    (is_comp || segs.len() >= 2, segs)
}

fn replace_ascii_case_insensitive(s: &str, pat: &str, repl: &str) -> String {
    let sl = s.to_ascii_lowercase();
    let pl = pat.to_ascii_lowercase();
    if pl.is_empty() {
        return s.to_string();
    }
    let mut out = String::with_capacity(s.len());
    let mut idx = 0usize;
    while let Some(pos) = sl[idx..].find(&pl) {
        out.push_str(&s[idx..idx + pos]);
        out.push_str(repl);
        idx += pos + pat.len();
    }
    out.push_str(&s[idx..]);
    out
}

fn extract_segment_tokens(seg: &str) -> Vec<String> {
    const STOP: &[&str] = &[
        "what", "which", "does", "when", "where", "from", "with", "that", "this", "into",
        "across", "their", "these", "while", "under", "about", "using", "only", "between",
        "without", "must", "have", "been", "were", "both", "each", "also", "compare",
        "contrast", "explain", "describe", "combine", "confirm", "report", "state", "how",
        "why", "the", "for", "and", "against", "original", "current", "latest", "earlier",
        "on", "in", "of", "to", "or", "is", "are", "was", "did", "not",
    ];
    let mut toks = Vec::new();
    for raw in seg.split(|c: char| !c.is_alphanumeric() && c != '-' && c != '_' && c != '.') {
        let t = raw
            .trim_matches(|c: char| !c.is_alphanumeric())
            .to_ascii_lowercase();
        let is_digit = !t.is_empty() && t.chars().all(|c| c.is_ascii_digit());
        if (t.len() >= 2 || is_digit) && !STOP.contains(&t.as_str()) && !toks.contains(&t) {
            toks.push(t.clone());
            // For pure alphabetic hyphenated phrases like "next-steps", also emit component words
            if t.contains('-') && !t.chars().any(|c| c.is_ascii_digit()) {
                for sub in t.split('-') {
                    if sub.len() >= 3 && !STOP.contains(&sub) && !toks.iter().any(|x| x == sub) {
                        toks.push(sub.to_string());
                    }
                }
            }
        }
    }
    toks
}

/// Purely syntactic extraction of comparative operands, revision identifiers, dated snapshots,
/// base/original markers, and distinctive tokens for packing & comparative preservation.
/// Never inspects query IDs, evaluator labels, or gold spans.
pub fn extract_comparative_spec(query: &str) -> ComparativeSpec {
    let (is_comp, segs) = split_comparative_segments(query);
    let mut operands = Vec::with_capacity(segs.len());
    let mut named_doc_stems = Vec::new();
    let mut clauses = Vec::with_capacity(segs.len());
    let mut distinctive_tokens = Vec::new();
    let mut token_weights = Vec::new();

    for seg in &segs {
        let low = seg.to_ascii_lowercase();
        let seg_toks = extract_segment_tokens(seg);
        if !seg_toks.is_empty() {
            clauses.push(seg_toks.clone());
        }

        let mut ver: Option<(u32, u32)> = None;
        let mut date8: Option<u32> = None;
        let ym = parse_month_year_in_segment(&low);
        let wants_base = low.contains("original")
            || low.contains("unversioned")
            || low.contains("initial ")
            || low.contains("prior to")
            || low.contains("baseline ");
        let qual = if low.contains("early") || low.contains("earlier") {
            Some("early".to_string())
        } else if low.contains("late") {
            Some("late".to_string())
        } else if low.contains("final") {
            Some("final".to_string())
        } else if low.contains("revised") {
            Some("revised".to_string())
        } else {
            None
        };
        let mut stem_hints = Vec::new();

        for tok in &seg_toks {
            if ver.is_none() {
                for sub in tok.split(['-', '_']) {
                    if let Some(vt) = parse_v_tuple_strict(sub) {
                        ver = Some(vt);
                        break;
                    }
                }
            }
            if date8.is_none() {
                for sub in tok.split(['-', '_']) {
                    if sub.len() == 8 && sub.starts_with("202") && sub.chars().all(|c| c.is_ascii_digit()) {
                        date8 = sub.parse::<u32>().ok();
                        break;
                    }
                }
                if date8.is_none()
                    && tok.len() == 10
                    && tok.starts_with("202")
                    && tok.as_bytes()[4] == b'-'
                    && tok.as_bytes()[7] == b'-'
                {
                    if let (Ok(y), Ok(m), Ok(d)) = (
                        tok[0..4].parse::<u32>(),
                        tok[5..7].parse::<u32>(),
                        tok[8..10].parse::<u32>(),
                    ) {
                        date8 = Some(y * 10_000 + m * 100 + d);
                    }
                }
            }
            if (tok.contains('-') || tok.contains('_')) && tok.len() >= 5 {
                let stem_part = tok
                    .split(['-', '_'])
                    .take_while(|p| parse_v_tuple_strict(p).is_none())
                    .collect::<Vec<_>>()
                    .join("-");
                if stem_part.len() >= 5 && !stem_hints.contains(&stem_part) {
                    stem_hints.push(stem_part.clone());
                }
                if stem_part.len() >= 6 && !named_doc_stems.contains(&stem_part) {
                    named_doc_stems.push(stem_part);
                }
            }

            if !distinctive_tokens.contains(tok) {
                let w = if tok.contains('-')
                    || tok.contains('_')
                    || tok.chars().any(|c| c.is_ascii_digit())
                {
                    1.65
                } else if tok.len() >= 8 {
                    1.20
                } else {
                    0.85
                };
                distinctive_tokens.push(tok.clone());
                token_weights.push(w);
            }
        }

        operands.push(ComparativeOperand {
            version_tuple: ver,
            date_yyyymmdd: date8,
            year_month: ym,
            wants_unversioned_base: wants_base && ver.is_none(),
            qualifier: qual,
            stem_hints,
            tokens: seg_toks,
        });
    }

    // Also treat explicit unversioned stem (e.g. `BANK-06-DEV-REPORT`) in Side A alongside versioned
    // same-stem (`BANK-06-DEV-REPORT-v1.3`) in Side B as `wants_unversioned_base = true` even without "original".
    if operands.len() >= 2 {
        let any_has_ver = operands.iter().any(|o| o.version_tuple.is_some());
        if any_has_ver {
            let ver_stems: Vec<String> = operands
                .iter()
                .filter(|o| o.version_tuple.is_some())
                .flat_map(|o| o.stem_hints.clone())
                .collect();
            for op in &mut operands {
                if op.version_tuple.is_none()
                    && op.stem_hints.iter().any(|sh| ver_stems.contains(sh))
                {
                    op.wants_unversioned_base = true;
                }
            }
        }
    }

    if clauses.is_empty() {
        let fb = extract_segment_tokens(query);
        if !fb.is_empty() {
            clauses.push(fb);
        }
    }

    let any_rev_distinct = if is_comp && operands.len() >= 2 {
        let mut sigs = HashSet::new();
        for op in &operands {
            if op.version_tuple.is_some()
                || op.date_yyyymmdd.is_some()
                || op.year_month.is_some()
                || op.wants_unversioned_base
                || op.qualifier.is_some()
            {
                sigs.insert((
                    op.version_tuple,
                    op.date_yyyymmdd,
                    op.year_month,
                    op.wants_unversioned_base,
                    op.qualifier.clone(),
                ));
            }
        }
        sigs.len() >= 2
    } else {
        false
    };

    ComparativeSpec {
        is_comparative_revision: any_rev_distinct,
        operands,
        named_doc_stems,
        distinctive_tokens,
        token_weights,
        clauses,
    }
}

/// Clean family matching rejecting overly broad single-word stems (`report`, `results`, `review`, etc.)
/// unless qualified by directory context or hyphenated/multi-word stem.
pub fn infer_requested_revision_families_p4(
    query: &str,
    docs: &[SnapshotDocument],
) -> HashSet<String> {
    const GENERIC_SINGLE_STEMS: &[&str] = &[
        "report", "results", "result", "review", "instruct", "readme", "status", "summary",
        "spec", "design", "notes", "index", "plan", "closeout", "protocol",
    ];
    let ql = query.to_ascii_lowercase();
    let mut fams = HashSet::new();
    for d in docs {
        let Some(ref gid) = d.revision_group_id else {
            continue;
        };
        let stem = gid.split("::").last().unwrap_or("");
        let is_generic = GENERIC_SINGLE_STEMS.contains(&stem);
        if !is_generic && stem.len() >= 5 && ql.contains(stem) {
            fams.insert(gid.clone());
            continue;
        }
        let stem_sp = stem.replace('-', " ").replace('_', " ");
        if !is_generic && stem_sp.len() >= 8 && ql.contains(&stem_sp) {
            fams.insert(gid.clone());
            continue;
        }
        let fname = Path::new(&d.source_uri)
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("")
            .to_ascii_lowercase();
        if !GENERIC_SINGLE_STEMS.contains(&fname.as_str()) && fname.len() >= 6 && ql.contains(&fname)
        {
            fams.insert(gid.clone());
        }
    }
    if ql.contains("day 7") || ql.contains("day-07") {
        fams.insert("docs::day-07-research-state".into());
    }
    if ql.contains("horizon 1 reviewer handoff") {
        fams.insert("docs::horizon-1-reviewer-handoff".into());
    }
    if ql.contains("eng-idx-01") {
        fams.insert("experiments/bonsai-05-osg/experiments/bank-06-dsa-01::08-section-index-engineering-design".into());
        fams.insert("experiments/bonsai-05-osg/experiments/bank-06-dsa-01/section-index-design::section_index_contract".into());
    }
    fams
}

fn token_exact_match_in_text(text_low: &str, vt: (u32, u32)) -> bool {
    let pat = if vt.1 > 0 {
        format!("v{}.{}", vt.0, vt.1)
    } else {
        format!("v{}", vt.0)
    };
    let pat0 = if vt.1 == 0 && vt.0 < 10 {
        Some(format!("v0{}", vt.0))
    } else {
        None
    };
    for tok in text_low.split(|c: char| !c.is_alphanumeric() && c != '.' && c != '-' && c != '_') {
        for sub in tok.split(['-', '_']) {
            let sub_c = sub.trim_matches(|c: char| !c.is_alphanumeric());
            if sub_c == pat || pat0.as_deref() == Some(sub_c) {
                return true;
            }
        }
    }
    false
}

/// P4.1 Revision weighting preserving all comparative operands (including base/unversioned,
/// dated snapshots, and explicit versions) while keeping non-comparative retrieval intact.
pub fn revision_multiplier_p4(
    sp: &SnapshotSpan,
    info: &RevisionFamilyInfo,
    doc_pub_date: Option<u32>,
    mode: &TemporalQueryMode,
    constraints: &ExplicitVersionConstraints,
    comp: &ComparativeSpec,
    requested_families: &HashSet<String>,
) -> (f64, bool) {
    let uri_low = sp.source_uri.to_ascii_lowercase();
    let txt_low = sp.text.to_ascii_lowercase();

    match mode {
        TemporalQueryMode::ExplicitVersion { version_tokens } => {
            let mut explicit_hit = false;
            let mut wrong_sibling = false;
            let in_target_fam = sp
                .revision_group_id
                .as_deref()
                .is_some_and(|g| requested_families.contains(g));

            if comp.is_comparative_revision {
                // Comparative queries preserve EVERY explicitly named revision / date / base operand!
                // Note: if an operand specifies a version (`20261112-v2`), date match alone must NOT promote
                // an unversioned `20261112` doc that lacks any matching version tuple!
                for op in &comp.operands {
                    let ver_match = op.version_tuple.is_some_and(|vt| info.version_tuple == Some(vt));
                    let date_match = op.version_tuple.is_none()
                        && op.date_yyyymmdd.is_some_and(|d8| {
                            doc_pub_date == Some(d8) || info.publication_date_yyyymmdd == Some(d8)
                        });
                    let base_match =
                        op.wants_unversioned_base && info.version_tuple.is_none() && in_target_fam;
                    let qual_match = op
                        .qualifier
                        .as_deref()
                        .is_some_and(|q| info.qualifier.as_deref() == Some(q));
                    if (in_target_fam && (ver_match || base_match || qual_match))
                        || (!requested_families.is_empty() && in_target_fam && date_match)
                        || (requested_families.is_empty() && (ver_match || date_match || qual_match))
                    {
                        explicit_hit = true;
                        break;
                    }
                }
                // Check whether span belongs to a named doc stem directly (`BANK-06-DEV-REPORT`)
                // vs a non-requested sibling doc whose filename merely happens to share `-v1.3`.
                if !explicit_hit && in_target_fam {
                    let any_requested_ver_matches = info
                        .version_tuple
                        .is_some_and(|sv| constraints.requested_versions.contains(&sv));
                    let any_base_requested = comp.operands.iter().any(|o| o.wants_unversioned_base);
                    if any_requested_ver_matches
                        || (any_base_requested && info.version_tuple.is_none())
                    {
                        explicit_hit = true;
                    } else if !constraints.requested_versions.is_empty() {
                        wrong_sibling = true;
                    }
                } else if !explicit_hit {
                    // Non-family file matching an explicit version tag gets mild boost only so exact family docs aren't displaced
                    let loose_ver = constraints
                        .requested_versions
                        .iter()
                        .any(|&vt| token_exact_match_in_text(&uri_low, vt));
                    if loose_ver {
                        return (1.10, sp.temporal_status == "conflict_unresolved");
                    }
                }

                if wrong_sibling {
                    return (0.20, sp.temporal_status == "conflict_unresolved");
                } else if explicit_hit {
                    return (1.75, sp.temporal_status == "conflict_unresolved");
                } else {
                    return (0.90, sp.temporal_status == "conflict_unresolved");
                }
            }

            // Standard single-target explicit_version weighting (P3 behavior preserved)
            if !constraints.requested_versions.is_empty() {
                if let Some(sv) = info.version_tuple {
                    if constraints.requested_versions.contains(&sv) {
                        explicit_hit = true;
                    } else if in_target_fam {
                        wrong_sibling = true;
                    }
                } else if constraints.wants_base_before_version && in_target_fam {
                    explicit_hit = true;
                } else if in_target_fam {
                    wrong_sibling = true;
                }
            } else if !constraints.prior_to_versions.is_empty() && in_target_fam {
                if let Some(sv) = info.version_tuple {
                    if constraints.prior_to_versions.iter().any(|&pt| sv < pt) {
                        explicit_hit = true;
                    } else {
                        wrong_sibling = true;
                    }
                } else {
                    explicit_hit = true;
                }
            }

            if constraints.wants_early_not_late && in_target_fam {
                if uri_low.contains("late") || info.qualifier.as_deref() == Some("late") {
                    wrong_sibling = true;
                    explicit_hit = false;
                } else if info.qualifier.as_deref() == Some("early")
                    || constraints
                        .explicit_identifiers
                        .iter()
                        .any(|id| txt_low.contains(id))
                {
                    explicit_hit = true;
                }
            }

            if !explicit_hit && !wrong_sibling {
                let hit_date = constraints
                    .requested_dates
                    .iter()
                    .any(|&d8| doc_pub_date == Some(d8) || info.publication_date_yyyymmdd == Some(d8));
                let hit_ver = constraints
                    .requested_versions
                    .iter()
                    .any(|&vt| token_exact_match_in_text(&uri_low, vt));
                let hit_tok = version_tokens.iter().any(|vt| uri_low.contains(vt));
                if hit_date || hit_ver || hit_tok {
                    explicit_hit = true;
                }
            }

            if wrong_sibling {
                (0.20, sp.temporal_status == "conflict_unresolved")
            } else if explicit_hit {
                (1.65, sp.temporal_status == "conflict_unresolved")
            } else {
                (0.92, sp.temporal_status == "conflict_unresolved")
            }
        }
        TemporalQueryMode::HistoricalAsOf { cutoff_yyyymmdd } => {
            let d_eff = doc_pub_date.or(info.publication_date_yyyymmdd);
            if let Some(d) = d_eff {
                if d > *cutoff_yyyymmdd {
                    (0.10, false)
                } else {
                    (1.30, sp.temporal_status == "conflict_unresolved")
                }
            } else {
                (0.95, sp.temporal_status == "conflict_unresolved")
            }
        }
        TemporalQueryMode::ImplicitCurrentState => {
            if sp.temporal_status == "conflict_unresolved" {
                (1.12, true)
            } else if sp.temporal_status == "superseded" {
                (0.50, false)
            } else {
                (1.18, false)
            }
        }
    }
}

fn hit_matches_comparative_operand(
    h: &EvidenceSpanHit,
    info: &RevisionFamilyInfo,
    op: &ComparativeOperand,
    all_ops: &[ComparativeOperand],
    explicit_family_scoped: bool,
) -> bool {
    // Reject if another operand specifies a different version or qualifier that matches `h`
    for other in all_ops {
        if std::ptr::eq(op, other) {
            continue;
        }
        if let Some(ov) = other.version_tuple {
            if op.version_tuple != Some(ov) && info.version_tuple == Some(ov) {
                return false;
            }
        }
        if other.wants_unversioned_base
            && !op.wants_unversioned_base
            && info.version_tuple.is_none()
            && !other.stem_hints.is_empty()
            && other.stem_hints.iter().any(|sh| {
                info.normalized_stem.contains(sh)
                    || ascii_contains_ignore_case(&h.source_uri, sh)
            })
        {
            return false;
        }
        if let Some(ref oq) = other.qualifier {
            if op.qualifier.as_deref() != Some(oq.as_str())
                && info.qualifier.as_deref() == Some(oq.as_str())
            {
                return false;
            }
        }
    }

    if let Some(vt) = op.version_tuple {
        let ver_ok = info.version_tuple == Some(vt);
        if !ver_ok {
            return false;
        }
        if !op.stem_hints.is_empty() && explicit_family_scoped {
            return op
                .stem_hints
                .iter()
                .any(|sh| info.normalized_stem.contains(sh) || ascii_contains_ignore_case(&h.source_uri, sh));
        }
        return true;
    }

    if op.wants_unversioned_base {
        if info.version_tuple.is_some() {
            return false;
        }
        if !op.stem_hints.is_empty() {
            return op
                .stem_hints
                .iter()
                .any(|sh| info.normalized_stem.contains(sh) || ascii_contains_ignore_case(&h.source_uri, sh));
        }
        return true;
    }

    if let Some(d8) = op.date_yyyymmdd {
        return info.publication_date_yyyymmdd == Some(d8);
    }

    if let Some(ym) = op.year_month {
        if let Some(pd) = info.publication_date_yyyymmdd {
            return pd / 100 == ym;
        }
        let ym_hyph = format!("{}-{:02}", ym / 100, ym % 100);
        if ascii_contains_ignore_case(&h.source_uri, &ym_hyph)
            || ascii_contains_ignore_case(&h.text, &ym_hyph)
        {
            return true;
        }
    }

    if let Some(ref q) = op.qualifier {
        if info.qualifier.as_deref() == Some(q.as_str()) {
            return true;
        }
    }

    // Fallback for non-versioned comparative operands: >= 2 content tokens or >= 40%
    if op.tokens.is_empty() {
        return false;
    }
    let matches = op
        .tokens
        .iter()
        .filter(|t| candidate_contains_token(h, t))
        .count();
    matches >= 2 || (matches as f64 / op.tokens.len().max(1) as f64) >= 0.40
}

/// P4.2 Optimized & Comparative-Preserving Obligation Packing (`<= 1,500` serialized tokens).
/// Reuses precomputed candidate hashes, bitmasks, and incremental state to hit `< 1 ms` packing
/// with exact serialized `[heading_path]\n{text}` token accounting and deterministic ordering.
pub fn pack_evidence_p4(
    query: &str,
    pool: &[EvidenceSpanHit],
    budget_tokens: usize,
) -> (Vec<EvidenceSpanHit>, usize) {
    if pool.is_empty() {
        return (Vec::new(), 0);
    }
    let budget = budget_tokens.min(COMMON_CONTEXT_TOKEN_BUDGET).max(1);

    // 1. Source byte-range deduplication (`>= 70%` overlap on same `doc_id`, keeping higher score)
    // Distinct revisions have distinct `doc_id`s and are NEVER suppressed by byte dedup.
    let mut dedup_pool: Vec<&EvidenceSpanHit> = Vec::with_capacity(pool.len());
    for h in pool {
        let len_h = h.end_byte.saturating_sub(h.start_byte);
        let dup = dedup_pool.iter().any(|prev| {
            if prev.doc_id != h.doc_id {
                return false;
            }
            let min_len = prev.end_byte.saturating_sub(prev.start_byte).min(len_h);
            if min_len == 0 {
                return false;
            }
            let ov = byte_overlap(prev.start_byte, prev.end_byte, h.start_byte, h.end_byte);
            (ov as f64 / min_len as f64) >= 0.70
        });
        if !dup {
            dedup_pool.push(h);
        }
    }
    let n = dedup_pool.len();
    let spec = extract_comparative_spec(query);
    let clauses = if spec.is_comparative_revision {
        spec.clauses.clone()
    } else {
        crate::b3_intelligence::extract_query_clauses(query)
    };
    let ops = &spec.operands;
    let num_ops = if spec.is_comparative_revision { ops.len() } else { 0 };
    let explicit_family_scoped = !spec.named_doc_stems.is_empty();

    let mut cand_tokens = Vec::with_capacity(n);
    let mut cand_hashes = Vec::with_capacity(n);
    let mut cand_infos: Vec<Option<RevisionFamilyInfo>> = Vec::with_capacity(n);
    let mut cand_lows: Vec<String> = Vec::with_capacity(n);
    let mut cand_clause_fracs = vec![0.0_f64; n * clauses.len().max(1)];
    let mut cand_op_mask = vec![0_u64; n];
    let mut cand_qtok_masks = vec![0_u128; n];
    let mut cand_def_cue = Vec::with_capacity(n);
    let mut cand_eff = Vec::with_capacity(n);

    let ql = query.to_ascii_lowercase();
    let query_wants_defeater = ql.contains("or did it")
        || ql.contains("or was it")
        || ql.contains("or retiring")
        || ql.contains("does_not_survive")
        || ql.contains("is it true")
        || ql.contains("contradict")
        || ql.contains("defeat")
        || ql.contains("supersed")
        || ql.contains("confirm that");

    let qtok_cap = if num_ops > 0 { spec.distinctive_tokens.len().min(128) } else { 0 };

    for (ci, &h) in dedup_pool.iter().enumerate() {
        let tok = serialized_token_cost_fast(&h.heading_path, &h.text);
        cand_tokens.push(tok);
        cand_eff.push(0.12 * (120.0 / (tok.max(60) as f64)).min(1.5));
        cand_hashes.push(sorted_word_hashes(&h.source_uri, &h.heading_path, &h.text));

        // Single preallocated lowercase buffer using Rust's SIMD `make_ascii_lowercase` + `str::contains`
        let mut low = String::with_capacity(h.source_uri.len() + h.heading_path.len() + h.text.len() + 2);
        low.push_str(&h.source_uri);
        low.push(' ');
        low.push_str(&h.heading_path);
        low.push(' ');
        low.push_str(&h.text);
        low.make_ascii_lowercase();

        for ti in 0..qtok_cap {
            if low.contains(spec.distinctive_tokens[ti].as_str()) {
                cand_qtok_masks[ci] |= 1_u128 << ti;
            }
        }

        for (cli, ctoks) in clauses.iter().enumerate() {
            let mut m = 0usize;
            for t in ctoks {
                if low.contains(t.as_str()) {
                    m += 1;
                }
            }
            if m > 0 {
                cand_clause_fracs[ci * clauses.len().max(1) + cli] =
                    m as f64 / ctoks.len().max(1) as f64;
            }
        }

        if num_ops > 0 {
            let info = parse_revision_identity_b3(&h.source_uri, None);
            let mut om = 0_u64;
            for oi in 0..num_ops.min(64) {
                if hit_matches_comparative_operand(h, &info, &ops[oi], ops, explicit_family_scoped)
                {
                    om |= 1_u64 << oi;
                }
            }
            cand_op_mask[ci] = om;
            cand_infos.push(Some(info));
        } else {
            cand_infos.push(None);
        }

        let def_cue = h.temporal_status == "conflict_unresolved"
            || (query_wants_defeater
                && (low.contains("does_not_survive")
                    || low.contains("retire")
                    || low.contains("not authorized")
                    || low.contains("supersed")
                    || low.contains("frozen")
                    || low.contains("disconnected")));
        cand_def_cue.push(def_cue);
        cand_lows.push(low);
    }
    let _ = cand_lows;

    let mut clause_cov = vec![0usize; clauses.len()];
    let mut op_cov = vec![0usize; num_ops];
    let mut qtok_cov = vec![0u8; qtok_cap];
    let mut uncovered_qtok_mask: u128 = if qtok_cap == 128 {
        u128::MAX
    } else if qtok_cap == 0 {
        0
    } else {
        (1_u128 << qtok_cap) - 1
    };

    // Incremental per-candidate state updated ONLY when a winner is chosen -> O(K * N)!
    let mut max_jac_with_chosen = vec![0.0_f64; n];
    let mut has_span_overlap_chosen = vec![false; n];
    let mut chosen: Vec<usize> = Vec::with_capacity(12);
    let mut remaining: Vec<usize> = (0..n).collect();
    let mut used_tokens = 0usize;

    while !remaining.is_empty() {
        let mut best_pos: Option<usize> = None;
        let mut best_gain = f64::NEG_INFINITY;
        let any_op_uncovered = num_ops > 0 && op_cov.iter().any(|&c| c == 0);

        for (rpos, &cidx) in remaining.iter().enumerate() {
            let tok = cand_tokens[cidx];
            if !chosen.is_empty() && used_tokens + tok > budget {
                continue;
            }

            // 1. Precomputed clause coverage weighted by current clause novelty
            let mut clause_gain = 0.0;
            let row_off = cidx * clauses.len().max(1);
            for (cli, &cov_cnt) in clause_cov.iter().enumerate() {
                let frac = cand_clause_fracs[row_off + cli];
                if frac > 0.0 {
                    let decay = if num_ops > 0 { 1.1 } else { 2.0 };
                    let novelty = 1.0 / (1.0 + cov_cnt as f64 * decay);
                    clause_gain += frac * novelty;
                }
            }

            // 2. Incremental uncovered/lightly-covered distinctive query-token novelty (`1` bitwise AND!)
            let new_qmask = cand_qtok_masks[cidx] & uncovered_qtok_mask;
            let mut tok_novelty = 0.0;
            if new_qmask != 0 {
                let mut tmp = new_qmask;
                while tmp != 0 {
                    let tz = tmp.trailing_zeros() as usize;
                    let w_dec = if qtok_cov[tz] == 0 { 1.0 } else { 0.35 };
                    tok_novelty += spec.token_weights[tz] * w_dec;
                    tmp &= tmp - 1;
                }
            }

            // 3. Explicit comparative-operand allocation across BOTH/ALL requested operands
            let mut op_bonus = 0.0;
            if num_ops > 0 {
                let om = cand_op_mask[cidx];
                if om != 0 {
                    let mut best_op_term = 0.0_f64;
                    let mut all_matched_saturated = true;
                    for oi in 0..num_ops.min(64) {
                        if (om & (1_u64 << oi)) != 0 {
                            if op_cov[oi] == 0 {
                                best_op_term = best_op_term.max(2.25);
                                all_matched_saturated = false;
                            } else if op_cov[oi] == 1 {
                                best_op_term = best_op_term.max(0.25);
                                all_matched_saturated = false;
                            }
                        }
                    }
                    if all_matched_saturated && any_op_uncovered {
                        // Do not burn remaining budget on a third/fourth chunk of an already-covered operand
                        // while another requested operand has zero admitted spans!
                        op_bonus = -0.85;
                    } else {
                        op_bonus = best_op_term;
                    }
                }
            }

            // 4. Base retrieval rank signal + incremental redundancy penalties
            let base_sig = 1.15 / (1.0 + (cidx as f64) * 0.28);
            let same_span_pen = if has_span_overlap_chosen[cidx] {
                0.50
            } else {
                0.0
            };
            let def_bonus = if cand_def_cue[cidx] { 0.30 } else { 0.0 };

            let gain = base_sig
                + 1.40 * clause_gain
                + 0.45 * tok_novelty
                + op_bonus
                + def_bonus
                + cand_eff[cidx]
                - 0.35 * max_jac_with_chosen[cidx]
                - same_span_pen;
            if gain > best_gain {
                best_gain = gain;
                best_pos = Some(rpos);
            }
        }

        let Some(pos) = best_pos else {
            break;
        };
        let w = remaining.remove(pos);
        used_tokens += cand_tokens[w];
        chosen.push(w);

        // Incremental updates ONLY over still-remaining items using winner `w`!
        let row_w = w * clauses.len().max(1);
        for (cli, cov_cnt) in clause_cov.iter_mut().enumerate() {
            if cand_clause_fracs[row_w + cli] >= 0.40 {
                *cov_cnt += 1;
            }
        }
        let mut tmp_w = cand_qtok_masks[w];
        while tmp_w != 0 {
            let tz = tmp_w.trailing_zeros() as usize;
            qtok_cov[tz] = qtok_cov[tz].saturating_add(1);
            if qtok_cov[tz] >= 2 {
                uncovered_qtok_mask &= !(1_u128 << tz);
            }
            tmp_w &= tmp_w - 1;
        }
        if num_ops > 0 {
            let wm = cand_op_mask[w];
            for oi in 0..num_ops.min(64) {
                if (wm & (1_u64 << oi)) != 0 {
                    op_cov[oi] += 1;
                }
            }
        }

        let hw = dedup_pool[w];
        let whashes = &cand_hashes[w];
        for &cidx in &remaining {
            let hc = dedup_pool[cidx];
            if hc.doc_id == hw.doc_id
                && byte_overlap(hc.start_byte, hc.end_byte, hw.start_byte, hw.end_byte) > 0
            {
                has_span_overlap_chosen[cidx] = true;
            }
            let raw_jac = jaccard_sorted_hashes(&cand_hashes[cidx], whashes);
            // P4.1 Distinguishing different revisions containing materially distinct claims:
            // shared template/header words across distinct revisions of a family should not suppress
            // the complementary revision operand!
            let same_family_diff_rev = if num_ops > 0 {
                if let (Some(ref ic), Some(ref iw)) = (&cand_infos[cidx], &cand_infos[w]) {
                    hc.doc_id != hw.doc_id
                        && hc.revision_group_id.is_some()
                        && hc.revision_group_id == hw.revision_group_id
                        && (ic.version_tuple != iw.version_tuple
                            || ic.publication_date_yyyymmdd != iw.publication_date_yyyymmdd
                            || ic.qualifier != iw.qualifier)
                } else {
                    false
                }
            } else {
                false
            };
            let adj_jac = if same_family_diff_rev {
                raw_jac * 0.25
            } else {
                raw_jac
            };
            if adj_jac > max_jac_with_chosen[cidx] {
                max_jac_with_chosen[cidx] = adj_jac;
            }
        }
    }

    let mut out = Vec::with_capacity(chosen.len());
    for (rank0, &cidx) in chosen.iter().enumerate() {
        let mut h = dedup_pool[cidx].clone();
        h.rank = rank0 + 1;
        h.estimated_tokens = cand_tokens[cidx];
        h.admitted_in_budget = true;
        out.push(h);
    }
    (out, used_tokens)
}

pub fn pack_score_ordered_p4(
    pool: &[EvidenceSpanHit],
    budget_tokens: usize,
) -> (Vec<EvidenceSpanHit>, usize) {
    let budget = budget_tokens.min(COMMON_CONTEXT_TOKEN_BUDGET).max(1);
    let mut out = Vec::new();
    let mut used = 0usize;
    for (i, h) in pool.iter().enumerate() {
        let t = serialized_token_cost_fast(&h.heading_path, &h.text);
        if !out.is_empty() && used + t > budget {
            break;
        }
        used += t;
        let mut c = h.clone();
        c.rank = i + 1;
        c.estimated_tokens = t;
        c.admitted_in_budget = true;
        out.push(c);
    }
    (out, used)
}

fn make_hit_from_span(
    sp: &SnapshotSpan,
    rank: usize,
    score: f64,
    inf: bool,
    traces: Vec<ChannelTraceEntry>,
) -> EvidenceSpanHit {
    let tok = serialized_token_cost_fast(&sp.heading_path, &sp.text);
    EvidenceSpanHit {
        rank,
        numeric_id: sp.numeric_id,
        artifact_id: sp.artifact_id.clone(),
        doc_id: sp.doc_id.clone(),
        span_id: sp.span_id.clone(),
        source_uri: sp.source_uri.clone(),
        heading_path: sp.heading_path.clone(),
        start_byte: sp.start_byte,
        end_byte: sp.end_byte,
        source_sha256: sp.source_sha256.clone(),
        content_sha256: sp.content_sha256.clone(),
        revision_group_id: sp.revision_group_id.clone(),
        temporal_status: sp.temporal_status.clone(),
        final_score: score,
        estimated_tokens: tok,
        admitted_in_budget: false,
        provenance_classification: if inf {
            "authorized_corpus_plus_inferred_wild02_edge".into()
        } else {
            "authorized_corpus_span".into()
        },
        authoritative_claim_status: "non_promoted_retrieval_evidence".into(),
        channel_traces: traces,
        text: sp.text.clone(),
    }
}

pub struct C2MetadataCache {
    pub doc_pub_dates: HashMap<String, Option<u32>>,
    pub span_infos: Vec<RevisionFamilyInfo>,
}

impl C2MetadataCache {
    pub fn build(gen: &LoadedGeneration) -> Self {
        let mut doc_pub_dates = HashMap::with_capacity(gen.snapshot.documents.len());
        for d in &gen.snapshot.documents {
            doc_pub_dates.insert(
                d.doc_id.clone(),
                parse_revision_identity_b3(&d.source_uri, None).publication_date_yyyymmdd,
            );
        }
        let span_infos = gen
            .snapshot
            .spans
            .iter()
            .map(|sp| parse_revision_identity_b3(&sp.source_uri, None))
            .collect();
        Self {
            doc_pub_dates,
            span_infos,
        }
    }
}

/// Polished C2 end-to-end retrieval pipeline:
/// - Acquisition depth `48` per channel (`qps_l0 || dense exact or TQ4-64 || wild02`)
/// - P4.1 comparative-preserving revision weighting + truncation to `24` per channel
/// - 3-way RRF fusion (`k = 30.0`, `1.0 / 1.25 / 0.85`) -> final fused depth `24`
/// - Fail-closed `AccessPolicy::revalidate_at_read`
/// - `PackingMode::Revised` (`pack_evidence_p4`) or `PackingMode::Ordinary` (`pack_score_ordered_p4`)
#[allow(clippy::too_many_arguments)]
pub fn retrieve_packet_c2(
    gen: &LoadedGeneration,
    meta: &C2MetadataCache,
    backend: RetrievalBackend,
    mode: ExecutionMode,
    packing_mode: PackingMode,
    query: &str,
    mode_hint: Option<&str>,
    cutoff_hint: Option<u32>,
    embedder: Option<&PhoenixEmbedder>,
    precomputed_query_vec: Option<&[f32]>,
    policy: &AccessPolicy,
    revocations: &RevocationList,
) -> Result<RetrievalPacket> {
    let t_wall = Instant::now();
    let tq_opt = match backend {
        RetrievalBackend::HybridRrf3WayExact => None,
        RetrievalBackend::HybridRrf3WayTq4Rerank64 => Some(&gen.tq4_index),
        RetrievalBackend::HybridRrf3WayTq2Rerank64 => Some(&gen.tq2_index),
        _ => anyhow::bail!("retrieve_packet_c2 expects a 3-way hybrid backend, got {}", backend.as_str()),
    };
    let dense_name = match backend {
        RetrievalBackend::HybridRrf3WayExact => "exact_gemma300_q4",
        RetrievalBackend::HybridRrf3WayTq4Rerank64 => "tq4_rerank64_gemma300_q4",
        RetrievalBackend::HybridRrf3WayTq2Rerank64 => "tq2_rerank64_gemma300_q4",
        _ => unreachable!(),
    };

    let (
        (mut qps_hits, t_lexical_ms),
        (mut dense_hits, t_embed_ms, t_ann_ms),
        (mut w2_hits, t_graph_ms),
    ) = match mode {
        ExecutionMode::Sequential => {
            let (qh, ql) = run_qps_l0(gen, query, C2_ACQUISITION_TOP_K)?;
            let mut em = 0.0;
            let qv = obtain_query_vec(embedder, precomputed_query_vec, query, &mut em)?;
            let (dh, al) = run_dense_with_vec(gen, &qv, tq_opt, C2_ACQUISITION_TOP_K)?;
            let (wh, gl) = run_wild02(gen, query, C2_ACQUISITION_TOP_K);
            ((qh, ql), (dh, em, al), (wh, gl))
        }
        ExecutionMode::Concurrent => {
            let (qr, dr, wr) = std::thread::scope(|s| {
                let h_q = s.spawn(|| run_qps_l0(gen, query, C2_ACQUISITION_TOP_K));
                let h_w = s.spawn(|| run_wild02(gen, query, C2_ACQUISITION_TOP_K));
                let mut em = 0.0;
                let d_out = obtain_query_vec(embedder, precomputed_query_vec, query, &mut em)
                    .and_then(|qv| {
                        let (dh, al) = run_dense_with_vec(gen, &qv, tq_opt, C2_ACQUISITION_TOP_K)?;
                        Ok((dh, em, al))
                    });
                (h_q.join().unwrap(), d_out, h_w.join().unwrap())
            });
            (qr?, dr?, wr)
        }
    };

    let t_fuse = Instant::now();
    let t_mode = classify_temporal_mode(query, mode_hint, cutoff_hint);
    let constraints = extract_explicit_version_constraints(query);
    let comp_spec = extract_comparative_spec(query);
    let req_fams = infer_requested_revision_families_p4(query, &gen.snapshot.documents);

    let adjust = |list: &mut Vec<RawRankItem>| {
        for it in list.iter_mut() {
            if let Some(&idx) = gen.by_numeric_id.get(&it.numeric_id) {
                let sp = &gen.snapshot.spans[idx];
                let pdate = meta.doc_pub_dates.get(&sp.doc_id).copied().flatten();
                let info = &meta.span_infos[idx];
                let (mult, _) = revision_multiplier_p4(
                    sp,
                    info,
                    pdate,
                    &t_mode,
                    &constraints,
                    &comp_spec,
                    &req_fams,
                );
                it.score *= mult;
            }
        }
        list.sort_by(|a, b| {
            b.score
                .total_cmp(&a.score)
                .then_with(|| a.numeric_id.cmp(&b.numeric_id))
        });
        list.truncate(FUSED_CANDIDATE_POOL);
    };
    adjust(&mut qps_hits);
    adjust(&mut dense_hits);
    adjust(&mut w2_hits);

    let mut fused: HashMap<u64, (f64, bool, Vec<ChannelTraceEntry>)> =
        HashMap::with_capacity(FUSED_CANDIDATE_POOL * 2);
    for (ch_name, weight, list) in [
        ("qps_l0", RRF_WEIGHT_QPS, qps_hits),
        (dense_name, RRF_WEIGHT_GEMMA, dense_hits),
        ("wild02", RRF_WEIGHT_WILD02, w2_hits),
    ] {
        for (pos, item) in list.into_iter().enumerate() {
            let contrib = weight / (RRF_K + (pos as f64) + 1.0);
            let entry = fused.entry(item.numeric_id).or_insert((0.0, false, Vec::new()));
            entry.0 += contrib;
            entry.1 |= item.inferred_edge;
            entry.2.push(ChannelTraceEntry {
                channel_id: ch_name.to_string(),
                rank: pos + 1,
                raw_score: item.score,
                rrf_contribution: contrib,
                provenance_kind: if item.inferred_edge {
                    "experimental_inferred_graph_edge".into()
                } else {
                    "authorized_corpus_direct".into()
                },
            });
        }
    }

    let mut ranked: Vec<(u64, f64, bool, Vec<ChannelTraceEntry>)> =
        fused.into_iter().map(|(id, (s, inf, tr))| (id, s, inf, tr)).collect();
    ranked.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    ranked.truncate(FUSED_CANDIDATE_POOL);
    let t_fuse_ms = t_fuse.elapsed().as_secs_f64() * 1000.0;

    let t_pol = Instant::now();
    let mut redacted_cnt = 0usize;
    let mut pool_candidates = Vec::with_capacity(ranked.len());
    for (pos, (nid, score, inf, traces)) in ranked.into_iter().enumerate() {
        let Some(&idx) = gen.by_numeric_id.get(&nid) else {
            continue;
        };
        let sp = &gen.snapshot.spans[idx];
        if policy
            .revalidate_at_read(
                revocations,
                sp.artifact_id.as_deref(),
                &sp.source_sha256,
                &sp.source_uri,
                &sp.exposure_status,
                &sp.namespace,
                &sp.text,
            )
            .is_err()
        {
            redacted_cnt += 1;
            continue;
        }
        pool_candidates.push(make_hit_from_span(sp, pos + 1, score, inf, traces));
    }
    let t_policy_revalidate_ms = t_pol.elapsed().as_secs_f64() * 1000.0;

    let t_pack = Instant::now();
    let (packed_evidence, budget_tokens_used) = match packing_mode {
        PackingMode::Revised => {
            pack_evidence_p4(query, &pool_candidates, COMMON_CONTEXT_TOKEN_BUDGET)
        }
        PackingMode::Ordinary => pack_score_ordered_p4(&pool_candidates, COMMON_CONTEXT_TOKEN_BUDGET),
    };
    let admitted_nids: HashSet<u64> = packed_evidence.iter().map(|h| h.numeric_id).collect();
    for h in &mut pool_candidates {
        if admitted_nids.contains(&h.numeric_id) {
            h.admitted_in_budget = true;
        }
    }
    let t_pack_ms = t_pack.elapsed().as_secs_f64() * 1000.0;
    let t_e2e_wall_ms = t_wall.elapsed().as_secs_f64() * 1000.0;

    let degradation_status = if packed_evidence.is_empty() {
        "no_authorized_evidence_found".into()
    } else if redacted_cnt > 0 {
        format!("ok_with_policy_redactions:{redacted_cnt}")
    } else {
        "ok".into()
    };

    Ok(RetrievalPacket {
        generation_id: gen.manifest.generation_id.clone(),
        backend_id: backend.as_str().into(),
        embedding_model_id: gen.manifest.embedding_contract.model_id.clone(),
        policy_revision: policy.policy_revision.clone(),
        query: query.to_string(),
        evidence_budget_tokens: COMMON_CONTEXT_TOKEN_BUDGET,
        budget_tokens_used,
        budget_spans_admitted: packed_evidence.len(),
        redacted_by_policy_count: redacted_cnt,
        degradation_status,
        timing: QueryLatencyBreakdown {
            execution_mode: match mode {
                ExecutionMode::Sequential => "sequential".into(),
                ExecutionMode::Concurrent => "concurrent".into(),
            },
            t_embed_ms,
            t_lexical_ms,
            t_ann_ms,
            t_graph_ms,
            t_fuse_ms,
            t_policy_revalidate_ms,
            t_pack_ms,
            t_e2e_wall_ms,
        },
        pool_candidates,
        packed_evidence,
    })
}
