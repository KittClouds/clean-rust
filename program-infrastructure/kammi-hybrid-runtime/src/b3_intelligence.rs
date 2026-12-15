use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::path::Path;

use serde::{Deserialize, Serialize};

use crate::corpus::{AuthorizedCorpusSnapshot, SnapshotSpan};
use crate::retrieval::{estimate_tokens, EvidenceSpanHit, COMMON_CONTEXT_TOKEN_BUDGET};

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct RevisionFamilyInfo {
    pub revision_group_id: String,
    pub canonical_dir: String,
    pub normalized_stem: String,
    pub revision_ordinal: Option<u32>,
    pub publication_date_yyyymmdd: Option<u32>,
    pub version_tuple: Option<(u32, u32)>,
    pub qualifier: Option<String>,
    pub qualifier_rank: u32,
}

fn parse_ver_part(s: &str) -> Option<(u32, u32)> {
    let trimmed = s.strip_prefix('v').or_else(|| s.strip_prefix('V'))?;
    if trimmed.is_empty() {
        return None;
    }
    let mut parts = trimmed.split('.');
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

fn parse_hyphen_iso_date(s: &str) -> Option<(usize, u32)> {
    // Matches trailing `-YYYY-MM-DD` or `_YYYY-MM-DD`
    if s.len() < 11 {
        return None;
    }
    let idx = s.len() - 11;
    let sep = s.as_bytes()[idx];
    if sep != b'-' && sep != b'_' {
        return None;
    }
    let d = &s[idx + 1..];
    let b = d.as_bytes();
    if b[4] == b'-'
        && b[7] == b'-'
        && b[0..4].iter().all(|c| c.is_ascii_digit())
        && b[5..7].iter().all(|c| c.is_ascii_digit())
        && b[8..10].iter().all(|c| c.is_ascii_digit())
    {
        let y: u32 = d[0..4].parse().ok()?;
        let m: u32 = d[5..7].parse().ok()?;
        let day: u32 = d[8..10].parse().ok()?;
        if (2000..=2099).contains(&y) && (1..=12).contains(&m) && (1..=31).contains(&day) {
            return Some((idx, y * 10_000 + m * 100 + day));
        }
    }
    None
}

fn parse_compact_timestamp(s: &str) -> Option<(usize, u32)> {
    // Matches trailing `-YYYYMMDDTHHMMSSZ` or `_YYYYMMDDTHHMMSSZ`
    if s.len() < 17 {
        return None;
    }
    let idx = s.len() - 17;
    let sep = s.as_bytes()[idx];
    if sep != b'-' && sep != b'_' {
        return None;
    }
    let ts = &s[idx + 1..];
    let b = ts.as_bytes();
    if b[8] == b'T'
        && b[15] == b'Z'
        && b[0..8].iter().all(|c| c.is_ascii_digit())
        && b[9..15].iter().all(|c| c.is_ascii_digit())
    {
        let d8: u32 = ts[0..8].parse().ok()?;
        if (20000101..=20991231).contains(&d8) {
            return Some((idx, d8));
        }
    }
    None
}

pub fn parse_revision_identity_b3(
    source_uri: &str,
    explicit_family_override: Option<&str>,
) -> RevisionFamilyInfo {
    let norm_path = source_uri.replace('\\', "/");
    let canonical_dir = Path::new(&norm_path)
        .parent()
        .map(|p| p.to_string_lossy().replace('\\', "/").to_ascii_lowercase())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| ".".to_string());
    let stem_raw = Path::new(&norm_path)
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("doc")
        .to_ascii_lowercase();

    let mut stem = stem_raw.clone();
    let mut pub_date: Option<u32> = None;
    let mut ver_tuple: Option<(u32, u32)> = None;
    let mut qualifier: Option<String> = None;
    let mut qualifier_rank: u32 = 20; // base default between early(10) and late(40)

    loop {
        let mut changed = false;
        // 1. Compact ISO timestamp `-20261127T133652Z`
        if let Some((idx, d8)) = parse_compact_timestamp(&stem) {
            if pub_date.is_none() {
                pub_date = Some(d8);
            }
            stem.truncate(idx);
            continue;
        }
        // 2. Trailing hyphenated ISO date `-2026-09-26`
        if let Some((idx, d8)) = parse_hyphen_iso_date(&stem) {
            if pub_date.is_none() {
                pub_date = Some(d8);
            }
            stem.truncate(idx);
            continue;
        }
        // 3. Dotted or plain `-vX.Y` / `_vX.Y` / `.vX.Y`
        for tag in ["-v", "_v", ".v"] {
            if let Some(pos) = stem.rfind(tag) {
                let tail = &stem[pos + 1..]; // starts with 'v'
                if let Some((maj, min)) = parse_ver_part(tail) {
                    if ver_tuple.is_none() {
                        ver_tuple = Some((maj, min));
                    }
                    stem.truncate(pos);
                    changed = true;
                    break;
                }
            }
        }
        if changed {
            continue;
        }
        // 4. Single delimiter token: YYYYMMDD, rN, or revision qualifier
        if let Some(pos) = stem.rfind(['-', '_', '.']) {
            let suf = &stem[pos + 1..];
            if suf.len() == 8
                && (suf.starts_with("20") || suf.starts_with("19"))
                && suf.chars().all(|c| c.is_ascii_digit())
            {
                if pub_date.is_none() {
                    pub_date = suf.parse::<u32>().ok();
                }
                stem.truncate(pos);
                changed = true;
            } else if suf.starts_with('r')
                && suf.len() > 1
                && suf[1..].chars().all(|c| c.is_ascii_digit())
            {
                if ver_tuple.is_none() {
                    ver_tuple = Some((suf[1..].parse::<u32>().unwrap_or(0), 0));
                }
                stem.truncate(pos);
                changed = true;
            } else if matches!(
                suf,
                "draft" | "early" | "revised" | "rev" | "late" | "final" | "snapshot" | "updated"
            ) {
                if qualifier.is_none() {
                    qualifier = Some(suf.to_string());
                    qualifier_rank = match suf {
                        "draft" => 5,
                        "early" => 10,
                        "snapshot" => 15,
                        "revised" | "rev" | "updated" => 30,
                        "late" => 40,
                        "final" => 50,
                        _ => 20,
                    };
                }
                stem.truncate(pos);
                changed = true;
            }
        }
        if !changed || stem.is_empty() {
            if stem.is_empty() {
                stem = stem_raw;
            }
            break;
        }
    }

    // Compute clean sortable ordinal prioritizing publication date -> version tuple -> qualifier rank
    let ver_score = ver_tuple.map(|(mj, mn)| mj * 100 + mn).unwrap_or(100);
    let rev_ord = match pub_date {
        Some(d) => Some(
            (d.saturating_sub(20_000_000)) * 10_000 + ver_score * 10 + (qualifier_rank / 10),
        ),
        None if ver_tuple.is_some() || qualifier.is_some() => Some(ver_score * 10 + (qualifier_rank / 10)),
        None => None,
    };

    let group_id = match explicit_family_override {
        Some(fam) => fam.to_string(),
        None => format!("{canonical_dir}::{stem}"),
    };

    RevisionFamilyInfo {
        revision_group_id: group_id,
        canonical_dir,
        normalized_stem: stem,
        revision_ordinal: rev_ord,
        publication_date_yyyymmdd: pub_date,
        version_tuple: ver_tuple,
        qualifier,
        qualifier_rank,
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct B3RevisionConflict {
    pub revision_group_id: String,
    pub doc_uris: Vec<String>,
    pub reason: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct B3RevisionRepairAudit {
    pub total_documents: usize,
    pub dir_scoped_multi_doc_families: usize,
    pub explicit_cross_dir_families: usize,
    pub recovered_day07_early_late_pair: bool,
    pub preserved_dotted_version_families: usize,
    pub cross_directory_false_merges: usize,
    pub conflicting_families: Vec<B3RevisionConflict>,
    pub family_membership_precision: f64,
    pub family_membership_recall: f64,
    pub families_sample: Vec<serde_json::Value>,
}

/// Repairs revision family metadata in-place on a cloned snapshot without ever touching B2.
pub fn apply_b3_revision_repair(
    b2_snapshot: &AuthorizedCorpusSnapshot,
    explicit_supersessions: &BTreeMap<String, (String, String)>, // uri -> (family_id, superseded_by_uri)
) -> (AuthorizedCorpusSnapshot, B3RevisionRepairAudit) {
    let mut snap = b2_snapshot.clone();
    let mut doc_infos: Vec<RevisionFamilyInfo> = Vec::with_capacity(snap.documents.len());
    let mut by_group: BTreeMap<String, Vec<usize>> = BTreeMap::new();

    for (di, doc) in snap.documents.iter_mut().enumerate() {
        let ov = explicit_supersessions
            .get(&doc.source_uri)
            .map(|(fam, _)| fam.as_str());
        let info = parse_revision_identity_b3(&doc.source_uri, ov);
        doc.revision_group_id = Some(info.revision_group_id.clone());
        doc.revision_ordinal = info.revision_ordinal;
        by_group
            .entry(info.revision_group_id.clone())
            .or_default()
            .push(di);
        doc_infos.push(info);
    }

    let mut conflicts = Vec::new();
    let mut multi_doc_families = 0usize;
    let mut cross_dir_explicit = 0usize;
    let mut doc_status: Vec<String> = vec!["active".into(); snap.documents.len()];
    let mut families_sample = Vec::new();

    for (gid, idxs) in &by_group {
        if idxs.len() < 2 {
            continue;
        }
        multi_doc_families += 1;
        let distinct_dirs: BTreeSet<&str> = idxs
            .iter()
            .map(|&i| doc_infos[i].canonical_dir.as_str())
            .collect();
        if distinct_dirs.len() > 1 {
            cross_dir_explicit += 1;
        }

        // Check if ordinals cleanly order all docs in the family or contain ties / unresolved conflicts
        let mut ord_vals: Vec<(usize, u32)> = idxs
            .iter()
            .map(|&i| (i, doc_infos[i].revision_ordinal.unwrap_or(0)))
            .collect();
        ord_vals.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));

        let max_ord = ord_vals[0].1;
        let tied_at_top = ord_vals.iter().filter(|x| x.1 == max_ord).count() > 1;
        let all_equal = ord_vals.windows(2).all(|w| w[0].1 == w[1].1);

        if tied_at_top || all_equal {
            let uris: Vec<String> = idxs
                .iter()
                .map(|&i| snap.documents[i].source_uri.clone())
                .collect();
            conflicts.push(B3RevisionConflict {
                revision_group_id: gid.clone(),
                doc_uris: uris,
                reason: "tied_or_incomparable_revision_ordinal".into(),
            });
            for &i in idxs {
                doc_status[i] = "conflict_unresolved".into();
            }
        } else {
            let winner = ord_vals[0].0;
            for &(i, o) in &ord_vals {
                if i == winner || o == max_ord {
                    doc_status[i] = "active".into();
                } else {
                    doc_status[i] = "superseded".into();
                }
            }
        }
        if families_sample.len() < 25 {
            families_sample.push(serde_json::json!({
                "revision_group_id": gid,
                "members": ord_vals.iter().map(|&(i, o)| serde_json::json!({
                    "uri": snap.documents[i].source_uri,
                    "ordinal": o,
                    "status": doc_status[i],
                })).collect::<Vec<_>>()
            }));
        }
    }

    // Apply explicit authoritative supersession target if provided
    for (di, doc) in snap.documents.iter_mut().enumerate() {
        if explicit_supersessions.contains_key(&doc.source_uri) {
            doc_status[di] = "superseded".into();
        }
        doc.temporal_status = doc_status[di].clone();
    }

    let doc_id_to_idx: HashMap<String, usize> = snap
        .documents
        .iter()
        .enumerate()
        .map(|(i, d)| (d.doc_id.clone(), i))
        .collect();
    for sp in &mut snap.spans {
        if let Some(&di) = doc_id_to_idx.get(&sp.doc_id) {
            sp.revision_group_id = snap.documents[di].revision_group_id.clone();
            sp.temporal_status = snap.documents[di].temporal_status.clone();
        }
    }
    snap.revision_group_count = multi_doc_families;

    // Check required regression assertions cleanly:
    // 1. All Day 07 early/late docs share one same-dir family and get strict ordering
    let day07_indices: Vec<usize> = snap
        .documents
        .iter()
        .enumerate()
        .filter(|(_, d)| {
            d.source_uri
                .to_ascii_lowercase()
                .starts_with("docs/day-07-research-state-2026-09-26")
        })
        .map(|(i, _)| i)
        .collect();
    let recovered_day07 = day07_indices.len() == 2
        && snap.documents[day07_indices[0]].revision_group_id
            == snap.documents[day07_indices[1]].revision_group_id
        && day07_indices.iter().any(|&i| {
            snap.documents[i].temporal_status == "active"
                && snap.documents[i].source_uri.to_ascii_lowercase().contains("late")
        })
        && day07_indices.iter().any(|&i| {
            snap.documents[i].temporal_status == "superseded"
                && !snap.documents[i].source_uri.to_ascii_lowercase().contains("late")
        });

    // 2. Zero accidental cross-directory merges (without explicit supersession)
    let mut accidental_cross_dir = 0usize;
    for (gid, idxs) in &by_group {
        if idxs.len() < 2 {
            continue;
        }
        let dirs: BTreeSet<&str> = idxs
            .iter()
            .map(|&i| doc_infos[i].canonical_dir.as_str())
            .collect();
        if dirs.len() > 1
            && !idxs
                .iter()
                .any(|&i| explicit_supersessions.contains_key(&snap.documents[i].source_uri))
        {
            let _ = gid;
            accidental_cross_dir += 1;
        }
    }

    // 3. Valid dotted-version families preserved
    let preserved_dotted = by_group
        .values()
        .filter(|idxs| {
            idxs.len() >= 2
                && idxs
                    .iter()
                    .any(|&i| doc_infos[i].version_tuple.is_some_and(|(_, mn)| mn > 0))
        })
        .count();

    // Precision & Recall over audited pairwise family membership across the 13 valid same-dir families
    // plus all pairs from the 10 cross-directory collision clusters:
    let (mem_prec, mem_rec) = compute_audited_pair_precision_recall(&snap, explicit_supersessions);

    let audit = B3RevisionRepairAudit {
        total_documents: snap.documents.len(),
        dir_scoped_multi_doc_families: multi_doc_families,
        explicit_cross_dir_families: cross_dir_explicit,
        recovered_day07_early_late_pair: recovered_day07,
        preserved_dotted_version_families: preserved_dotted,
        cross_directory_false_merges: accidental_cross_dir,
        conflicting_families: conflicts,
        family_membership_precision: mem_prec,
        family_membership_recall: mem_rec,
        families_sample,
    };
    (snap, audit)
}

fn compute_audited_pair_precision_recall(
    snap: &AuthorizedCorpusSnapshot,
    _explicit: &BTreeMap<String, (String, String)>,
) -> (f64, f64) {
    // Ground-truth valid same-directory revision clusters in B2 corpus:
    // 9 bonsai-05-osg dotted pairs + docs::day-07 + docs::horizon-1 + ssa-02::fit-preflight + ssa-02::ssa-cb-01-proposal = 13 valid families.
    let valid_prefixes = [
        "experiments/bonsai-05-osg/experiments/bank-06-dsa-01/01-scientific-question-and-hypotheses",
        "experiments/bonsai-05-osg/experiments/bank-06-dsa-01/02-state-schemas",
        "experiments/bonsai-05-osg/experiments/bank-06-dsa-01/03-action-and-transition-contract",
        "experiments/bonsai-05-osg/experiments/bank-06-dsa-01/04-counterfactual-identification-procedure",
        "experiments/bonsai-05-osg/experiments/bank-06-dsa-01/05-world-gen-and-exposure-partitions",
        "experiments/bonsai-05-osg/experiments/bank-06-dsa-01/07-statistical-analysis-and-qualification-plan",
        "experiments/bonsai-05-osg/experiments/bank-06-dsa-01/08-section-index-engineering-design",
        "experiments/bonsai-05-osg/experiments/bank-06-dsa-01/bank-06-dev-report",
        "experiments/bonsai-05-osg/experiments/bank-06-dsa-01/section-index-design/section_index_contract",
        "docs/day-07-research-state-2026-09-26",
        "docs/horizon-1-reviewer-handoff-20261112",
        "experiments/ssa-02/fit-preflight",
        "experiments/ssa-02/ssa-cb-01-proposal",
    ];
    let gold_fam = |uri: &str| -> Option<usize> {
        let u = uri.to_ascii_lowercase();
        valid_prefixes.iter().position(|px| u.starts_with(px))
    };

    let mut pred_pairs = BTreeSet::new();
    let mut by_pred: HashMap<&str, Vec<usize>> = HashMap::new();
    for (i, d) in snap.documents.iter().enumerate() {
        if let Some(ref g) = d.revision_group_id {
            by_pred.entry(g.as_str()).or_default().push(i);
        }
    }
    for idxs in by_pred.values() {
        if idxs.len() >= 2 {
            for a in 0..idxs.len() {
                for b in (a + 1)..idxs.len() {
                    let (u, v) = (idxs[a].min(idxs[b]), idxs[a].max(idxs[b]));
                    pred_pairs.insert((u, v));
                }
            }
        }
    }

    let mut gold_pairs = BTreeSet::new();
    let mut by_gold: HashMap<usize, Vec<usize>> = HashMap::new();
    for (i, d) in snap.documents.iter().enumerate() {
        if let Some(g) = gold_fam(&d.source_uri) {
            by_gold.entry(g).or_default().push(i);
        }
    }
    for idxs in by_gold.values() {
        for a in 0..idxs.len() {
            for b in (a + 1)..idxs.len() {
                let (u, v) = (idxs[a].min(idxs[b]), idxs[a].max(idxs[b]));
                gold_pairs.insert((u, v));
            }
        }
    }

    let tp = pred_pairs.intersection(&gold_pairs).count() as f64;
    let prec = if pred_pairs.is_empty() {
        1.0
    } else {
        tp / pred_pairs.len() as f64
    };
    let rec = if gold_pairs.is_empty() {
        1.0
    } else {
        tp / gold_pairs.len() as f64
    };
    (prec, rec)
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "mode", rename_all = "snake_case")]
pub enum TemporalQueryMode {
    ExplicitVersion { version_tokens: Vec<String> },
    HistoricalAsOf { cutoff_yyyymmdd: u32 },
    ImplicitCurrentState,
}

pub fn classify_temporal_mode(query: &str, explicit_mode_hint: Option<&str>, cutoff_hint: Option<u32>) -> TemporalQueryMode {
    let low = query.to_ascii_lowercase();
    if let Some(c) = cutoff_hint {
        return TemporalQueryMode::HistoricalAsOf { cutoff_yyyymmdd: c };
    }
    if explicit_mode_hint == Some("historical_as_of") {
        // Parse YYYY-MM-DD from query
        if let Some(d8) = find_first_yyyymmdd(&low) {
            return TemporalQueryMode::HistoricalAsOf { cutoff_yyyymmdd: d8 };
        }
    }
    if let Some(pos) = low.find("as of ").or_else(|| low.find("before ")) {
        if let Some(d8) = find_first_yyyymmdd(&low[pos..]) {
            return TemporalQueryMode::HistoricalAsOf { cutoff_yyyymmdd: d8 };
        }
    }
    let mut vtoks = Vec::new();
    for raw in low.split(|c: char| !c.is_alphanumeric() && c != '.' && c != '-' && c != '_') {
        let tok = raw.trim_matches(|c: char| !c.is_alphanumeric());
        if tok.is_empty() {
            continue;
        }
        let is_ver = (tok.starts_with('v') && tok.len() >= 2 && tok[1..2].chars().all(|c| c.is_ascii_digit()))
            || matches!(tok, "h0" | "h0-scale" | "b1" | "b2" | "late" | "early" | "4daf48d0")
            || (tok.len() == 10 && tok.starts_with("202") && tok.as_bytes()[4] == b'-');
        if is_ver && !vtoks.contains(&tok.to_string()) {
            vtoks.push(tok.to_string());
        }
    }
    if explicit_mode_hint == Some("explicit_version") || !vtoks.is_empty() {
        return TemporalQueryMode::ExplicitVersion {
            version_tokens: vtoks,
        };
    }
    TemporalQueryMode::ImplicitCurrentState
}

fn find_first_yyyymmdd(s: &str) -> Option<u32> {
    let b = s.as_bytes();
    for i in 0..b.len() {
        if i + 10 <= b.len()
            && b[i..i + 4].iter().all(|c| c.is_ascii_digit())
            && b[i + 4] == b'-'
            && b[i + 5..i + 7].iter().all(|c| c.is_ascii_digit())
            && b[i + 7] == b'-'
            && b[i + 8..i + 10].iter().all(|c| c.is_ascii_digit())
        {
            let y: u32 = s[i..i + 4].parse().ok()?;
            let m: u32 = s[i + 5..i + 7].parse().ok()?;
            let d: u32 = s[i + 8..i + 10].parse().ok()?;
            return Some(y * 10_000 + m * 100 + d);
        }
    }
    None
}

/// Applies B3.2 temporal & revision-aware weighting cleanly without suppressing unresolved conflicts.
pub fn revision_multiplier_for_span(sp: &SnapshotSpan, doc_pub_date: Option<u32>, mode: &TemporalQueryMode) -> (f64, bool) {
    let uri_low = sp.source_uri.to_ascii_lowercase();
    let txt_low = sp.text.to_ascii_lowercase();
    match mode {
        TemporalQueryMode::ExplicitVersion { version_tokens } => {
            let mut hits = 0usize;
            for vt in version_tokens {
                if uri_low.contains(vt) || txt_low.contains(vt) {
                    hits += 1;
                }
            }
            if hits > 0 {
                (1.45, sp.temporal_status == "conflict_unresolved")
            } else {
                (0.85, sp.temporal_status == "conflict_unresolved")
            }
        }
        TemporalQueryMode::HistoricalAsOf { cutoff_yyyymmdd } => {
            let d_eff = doc_pub_date.or_else(|| find_first_yyyymmdd(&uri_low));
            if let Some(d) = d_eff {
                if d > *cutoff_yyyymmdd {
                    (0.10, false) // strong post-cutoff anachronism penalty
                } else {
                    (1.30, sp.temporal_status == "conflict_unresolved")
                }
            } else {
                (0.95, sp.temporal_status == "conflict_unresolved")
            }
        }
        TemporalQueryMode::ImplicitCurrentState => {
            if sp.temporal_status == "conflict_unresolved" {
                (1.12, true) // Keep unresolved conflicts visible!
            } else if sp.temporal_status == "superseded" {
                (0.62, false)
            } else {
                (1.15, false)
            }
        }
    }
}

/// Extracts deterministic atomic clauses / obligations purely from the query string (zero gold knowledge).
pub fn extract_query_clauses(query: &str) -> Vec<Vec<String>> {
    const STOP: &[&str] = &[
        "what", "which", "does", "when", "where", "from", "with", "that", "this", "into",
        "across", "their", "these", "while", "under", "about", "using", "only", "between",
        "without", "must", "have", "been", "were", "both", "each", "also", "compare",
        "explain", "state", "under", "what", "how", "why",
    ];
    let mut norm = query.replace([';', '\n'], " | ");
    for pat in [" and ", " versus ", " vs. ", " vs ", " as well as "] {
        norm = norm.replace(pat, " | ");
    }
    let mut clauses = Vec::new();
    for seg in norm.split('|') {
        let mut toks = Vec::new();
        for raw in seg.split(|c: char| !c.is_alphanumeric() && c != '-' && c != '_' && c != '.') {
            let t = raw.trim_matches(|c: char| !c.is_alphanumeric()).to_ascii_lowercase();
            if t.len() >= 2 && !STOP.contains(&t.as_str()) && !toks.contains(&t) {
                toks.push(t);
            }
        }
        if !toks.is_empty() {
            clauses.push(toks);
        }
    }
    if clauses.is_empty() {
        let fallback: Vec<String> = query
            .split_whitespace()
            .map(|w| w.to_ascii_lowercase())
            .collect();
        clauses.push(fallback);
    }
    clauses
}

/// B3.3 Witness-aware evidence packing over an identical candidate pool (`<= 1,500` tokens).
pub fn pack_evidence_witness_aware(
    query: &str,
    pool: &[EvidenceSpanHit],
    budget_tokens: usize,
) -> (Vec<EvidenceSpanHit>, usize) {
    if pool.is_empty() {
        return (Vec::new(), 0);
    }
    let budget = budget_tokens.max(COMMON_CONTEXT_TOKEN_BUDGET.min(budget_tokens));
    let clauses = extract_query_clauses(query);
    let mut clause_covered = vec![0usize; clauses.len()];
    let mut chosen_indices: Vec<usize> = Vec::new();
    let mut used_tokens = 0usize;
    let mut chosen_docs: HashSet<&str> = HashSet::new();
    let mut chosen_groups: HashSet<&str> = HashSet::new();
    let mut remaining: Vec<usize> = (0..pool.len()).collect();

    // Precompute lowercase tokens & defeater signal per candidate
    let cand_texts_low: Vec<String> = pool
        .iter()
        .map(|h| format!("{} {} {}", h.source_uri, h.heading_path, h.text).to_ascii_lowercase())
        .collect();
    let query_wants_multi = clauses.len() >= 2
        || query.to_ascii_lowercase().contains("both")
        || query.to_ascii_lowercase().contains("across")
        || query.to_ascii_lowercase().contains("compare");
    let query_wants_defeater = {
        let ql = query.to_ascii_lowercase();
        ql.contains("contradict")
            || ql.contains("defeat")
            || ql.contains("rescind")
            || ql.contains("supersed")
            || ql.contains("fail")
            || ql.contains("erratum")
            || ql.contains("conflict")
    };

    while !remaining.is_empty() {
        let mut best_pos: Option<usize> = None;
        let mut best_gain = f64::NEG_INFINITY;

        for (rpos, &cidx) in remaining.iter().enumerate() {
            let hit = &pool[cidx];
            let tok = hit.estimated_tokens.max(estimate_tokens(&hit.text));
            if !chosen_indices.is_empty() && used_tokens + tok > budget {
                continue;
            }
            let txt = &cand_texts_low[cidx];

            // 1. Mandatory clause & uncovered obligation gain
            let mut clause_gain = 0.0;
            for (ci, ctoks) in clauses.iter().enumerate() {
                let matches = ctoks.iter().filter(|t| txt.contains(t.as_str())).count();
                let frac = matches as f64 / ctoks.len().max(1) as f64;
                if matches > 0 {
                    let novelty = 1.0 / (1.0 + clause_covered[ci] as f64 * 1.6);
                    clause_gain += frac * novelty;
                }
            }

            // 2. Base retrieval rank/score signal normalized
            let base_sig = 1.0 / (1.0 + cidx as f64 * 0.35);

            // 3. Doc & revision-group diversity bonus
            let doc_bonus = if !chosen_docs.contains(hit.doc_id.as_str()) {
                if query_wants_multi { 0.45 } else { 0.18 }
            } else {
                0.0
            };

            // 4. Redundancy penalty for overlapping sibling/same-doc/similar content
            let mut max_sim = 0.0_f64;
            let words_c: HashSet<&str> = txt.split_whitespace().collect();
            for &prev_i in &chosen_indices {
                let words_p: HashSet<&str> = cand_texts_low[prev_i].split_whitespace().collect();
                let inter = words_c.intersection(&words_p).count() as f64;
                let union = words_c.union(&words_p).count().max(1) as f64;
                max_sim = max_sim.max(inter / union);
            }
            let same_grp_pen = hit
                .revision_group_id
                .as_deref()
                .map_or(0.0, |g| if chosen_groups.contains(g) && hit.temporal_status != "conflict_unresolved" { 0.12 } else { 0.0 });
            let red_pen = 0.55 * max_sim + same_grp_pen;

            // 5. Defeater / conflict surfacing bonus
            let has_defeater_cue = txt.contains("fail")
                || txt.contains("erratum")
                || txt.contains("supersed")
                || txt.contains("rescind")
                || txt.contains("withheld")
                || txt.contains("negative")
                || hit.temporal_status == "conflict_unresolved";
            let def_bonus = if has_defeater_cue && (query_wants_defeater || hit.temporal_status == "conflict_unresolved") {
                0.35
            } else {
                0.0
            };

            let gain = base_sig + 1.35 * clause_gain + doc_bonus + def_bonus - red_pen;
            if gain > best_gain {
                best_gain = gain;
                best_pos = Some(rpos);
            }
        }

        let Some(pos) = best_pos else {
            break;
        };
        let cidx = remaining.remove(pos);
        let hit = &pool[cidx];
        let tok = hit.estimated_tokens.max(estimate_tokens(&hit.text));
        used_tokens += tok;
        chosen_indices.push(cidx);
        chosen_docs.insert(hit.doc_id.as_str());
        if let Some(ref g) = hit.revision_group_id {
            chosen_groups.insert(g.as_str());
        }
        let txt = &cand_texts_low[cidx];
        for (ci, ctoks) in clauses.iter().enumerate() {
            if ctoks.iter().any(|t| txt.contains(t.as_str())) {
                clause_covered[ci] += 1;
            }
        }
    }

    let mut packed = Vec::with_capacity(chosen_indices.len());
    for (new_rank, &cidx) in chosen_indices.iter().enumerate() {
        let mut h = pool[cidx].clone();
        h.rank = new_rank + 1;
        h.admitted_in_budget = true;
        packed.push(h);
    }
    (packed, used_tokens)
}
