use std::collections::{BTreeMap, HashMap};
use std::fs;
use std::path::{Path, PathBuf};

use anyhow::{bail, Context, Result};
use rusqlite::{Connection, OpenFlags};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::policy::{check_content_secrets, AccessPolicy, EligibilityCategory, RevocationList};

pub const MAX_SPAN_BYTES: usize = 950;
pub const MIN_SPAN_BYTES: usize = 120;
pub const AST_CHUNKER_VERSION: &str = "ast_heading_stack_v1";

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SnapshotDocument {
    pub doc_id: String,
    pub artifact_id: Option<String>,
    pub source_uri: String,
    pub category: String,
    pub title: String,
    pub source_sha256: String,
    pub byte_len: usize,
    pub extraction_method: String,
    pub namespace: String,
    pub authority_status: String,
    pub exposure_status: String,
    pub kammi_graph_id: Option<u64>,
    pub evidence_sha256: Option<String>,
    pub revision_group_id: Option<String>,
    pub revision_ordinal: Option<u32>,
    pub temporal_status: String,
    pub alias_count: usize,
    pub alias_uris: Vec<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SnapshotSection {
    pub section_id: String,
    pub doc_id: String,
    pub source_uri: String,
    pub heading: String,
    pub heading_path: String,
    pub heading_level: usize,
    pub start_byte: usize,
    pub end_byte: usize,
    pub section_sha256: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SnapshotSpan {
    pub numeric_id: u64,
    pub span_id: String,
    pub doc_id: String,
    pub section_id: String,
    pub artifact_id: Option<String>,
    pub source_uri: String,
    pub doc_title: String,
    pub heading_path: String,
    pub heading_level: usize,
    pub category: String,
    pub namespace: String,
    pub authority_status: String,
    pub exposure_status: String,
    pub start_byte: usize,
    pub end_byte: usize,
    pub source_sha256: String,
    pub content_sha256: String,
    pub extraction_method: String,
    pub parent_span_id: Option<String>,
    pub parent_numeric_id: Option<u64>,
    pub prev_sibling_span_id: Option<String>,
    pub prev_sibling_numeric_id: Option<u64>,
    pub revision_group_id: Option<String>,
    pub temporal_status: String,
    pub alias_count: usize,
    pub text: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ExclusionRecord {
    pub category: String,
    pub bucket: String,
    pub artifact_id: Option<String>,
    pub source_uri: String,
    pub campaign: String,
    pub root_label: String,
    pub bytes: usize,
    pub reason: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ExclusionManifest {
    pub schema: String,
    pub policy_revision: String,
    pub total_sqlite_rows_scanned: usize,
    pub category_counts: BTreeMap<String, usize>,
    pub bucket_counts: BTreeMap<String, usize>,
    pub total_exclusions: usize,
    pub records: Vec<ExclusionRecord>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AuthorizedCorpusSnapshot {
    pub schema: String,
    pub policy_revision: String,
    pub ast_chunker_version: String,
    pub documents: Vec<SnapshotDocument>,
    pub sections: Vec<SnapshotSection>,
    pub spans: Vec<SnapshotSpan>,
    pub ast_hierarchy_violations: usize,
    pub dedup_alias_count: usize,
    pub revision_group_count: usize,
}

#[derive(Clone, Debug)]
pub struct CandidateSourceFile {
    pub artifact_id: Option<String>,
    pub source_priority: u8,
    pub source_uri: String,
    pub abs_path: PathBuf,
    pub category: String,
    pub campaign: String,
    pub title: String,
    pub raw_bytes: Vec<u8>,
    pub source_sha256: String,
    pub namespace: String,
    pub authority_status: String,
    pub exposure_status: String,
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    let dig = h.finalize();
    let mut out = String::with_capacity(64);
    for b in dig {
        use std::fmt::Write;
        let _ = write!(&mut out, "{b:02x}");
    }
    out
}

pub fn deterministic_id(prefix: &str, payload: &str) -> String {
    let hex = sha256_hex(payload.as_bytes());
    format!("{prefix}:{}", &hex[..16])
}

pub fn normalize_revision_stem(campaign: &str, rel_path: &str) -> (String, Option<u32>) {
    let stem_raw = Path::new(rel_path)
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("doc")
        .to_ascii_lowercase();
    let mut stem = stem_raw.clone();
    let mut ordinal: Option<u32> = None;

    // Strip trailing version/date/revision suffixes iteratively cleanly without regex dependency
    loop {
        let trimmed = stem.clone();
        let mut changed = false;
        if let Some(pos) = trimmed.rfind(['-', '_', '.']) {
            let suffix = &trimmed[pos + 1..];
            let is_ver = suffix.starts_with('v')
                && suffix.len() > 1
                && suffix[1..]
                    .split('.')
                    .all(|p| !p.is_empty() && p.chars().all(|c| c.is_ascii_digit()));
            let is_date8 = suffix.len() == 8
                && suffix.starts_with("20")
                && suffix.chars().all(|c| c.is_ascii_digit());
            let is_rev = suffix.starts_with('r')
                && suffix.len() > 1
                && suffix[1..].chars().all(|c| c.is_ascii_digit());
            let is_kw = suffix.starts_with("draft")
                || matches!(suffix, "final" | "late" | "snapshot");
            if is_ver || is_date8 || is_rev || is_kw {
                if ordinal.is_none() {
                    if is_ver {
                        let first = suffix[1..].split('.').next().unwrap_or("0");
                        ordinal = first.parse::<u32>().ok().map(|n| n * 100);
                    } else if is_date8 {
                        ordinal = suffix.parse::<u32>().ok();
                    }
                }
                stem = trimmed[..pos].to_string();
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
    (format!("{}::{stem}", campaign.to_ascii_lowercase()), ordinal)
}

/// Priority-2-ready revision stem normalizer that peels dotted `-v1.1` / `_v1.3` suffixes cleanly.
pub fn normalize_revision_stem_v2(campaign: &str, rel_path: &str) -> (String, Option<u32>) {
    let stem_raw = Path::new(rel_path)
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("doc")
        .to_ascii_lowercase();
    let mut stem = stem_raw.clone();
    let mut ordinal: Option<u32> = None;

    loop {
        let trimmed = stem.clone();
        let mut changed = false;
        // Handle multi-part `-vX.Y(.Z)` or `_vX.Y` before single `.rfind` breaks dotted versions
        for tag in ["-v", "_v", ".v"] {
            if let Some(pos) = trimmed.rfind(tag) {
                let ver = &trimmed[pos + tag.len()..];
                if !ver.is_empty()
                    && ver
                        .split('.')
                        .all(|p| !p.is_empty() && p.chars().all(|c| c.is_ascii_digit()))
                {
                    if ordinal.is_none() {
                        let mut parts = ver.split('.');
                        let maj = parts.next().and_then(|s| s.parse::<u32>().ok()).unwrap_or(0);
                        let min = parts.next().and_then(|s| s.parse::<u32>().ok()).unwrap_or(0);
                        ordinal = Some(maj * 100 + min);
                    }
                    stem = trimmed[..pos].to_string();
                    changed = true;
                    break;
                }
            }
        }
        if changed {
            continue;
        }
        if let Some(pos) = trimmed.rfind(['-', '_', '.']) {
            let suffix = &trimmed[pos + 1..];
            let is_date8 = suffix.len() == 8
                && suffix.starts_with("20")
                && suffix.chars().all(|c| c.is_ascii_digit());
            let is_rev = suffix.starts_with('r')
                && suffix.len() > 1
                && suffix[1..].chars().all(|c| c.is_ascii_digit());
            let is_kw = suffix.starts_with("draft")
                || matches!(suffix, "final" | "late" | "snapshot");
            if is_date8 || is_rev || is_kw {
                if ordinal.is_none() && is_date8 {
                    ordinal = suffix.parse::<u32>().ok();
                }
                stem = trimmed[..pos].to_string();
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
    (format!("{}::{stem}", campaign.to_ascii_lowercase()), ordinal)
}

#[derive(Clone, Debug)]
pub struct AstSection {
    pub sec_idx: usize,
    pub parent_sec_idx: Option<usize>,
    pub heading: String,
    pub heading_path: String,
    pub heading_level: usize,
    pub start_byte: usize,
    pub end_byte: usize,
    pub text: String,
}

fn parse_atx_heading(line: &str) -> Option<(usize, String)> {
    let trimmed = line.trim_end_matches(&['\r', '\n'][..]);
    let hashes = trimmed.bytes().take_while(|&b| b == b'#').count();
    if !(1..=4).contains(&hashes) {
        return None;
    }
    let rest = &trimmed[hashes..];
    if !rest.starts_with(' ') && !rest.starts_with('\t') {
        return None;
    }
    let title = rest.trim();
    if title.is_empty() {
        None
    } else {
        Some((hashes, title.to_string()))
    }
}

pub fn split_sections_ast(raw_bytes: &[u8], fallback_title: &str) -> Vec<AstSection> {
    let text = match std::str::from_utf8(raw_bytes) {
        Ok(t) => t,
        Err(_) => return Vec::new(),
    };
    let mut sections: Vec<AstSection> = Vec::new();
    // (heading_level, sec_idx)
    let mut stack: Vec<(usize, usize)> = Vec::new();
    let mut cur_start: usize = 0;
    let mut cur_level: usize = 1;
    let mut cur_heading = fallback_title.to_string();
    let mut cur_path = fallback_title.to_string();
    let mut cur_parent_sec_idx: Option<usize> = None;

    let emit_section = |sections: &mut Vec<AstSection>,
                        stack: &mut Vec<(usize, usize)>,
                        start: usize,
                        end: usize,
                        level: usize,
                        heading: &str,
                        path: &str,
                        parent_opt: Option<usize>| {
        if end <= start {
            return;
        }
        let seg = &text[start..end];
        if seg.trim().is_empty() {
            return;
        }
        let sec_idx = sections.len();
        let mut p_idx = parent_opt;
        if let Some(p) = p_idx {
            if sections[p].heading_level >= level {
                p_idx = stack
                    .iter()
                    .rev()
                    .find(|&&(lvl, _)| lvl < level)
                    .map(|&(_, idx)| idx);
            }
        }
        sections.push(AstSection {
            sec_idx,
            parent_sec_idx: p_idx,
            heading: heading.to_string(),
            heading_path: path.to_string(),
            heading_level: level,
            start_byte: start,
            end_byte: end,
            text: seg.to_string(),
        });
        while stack.last().is_some_and(|&(lvl, _)| lvl >= level) {
            stack.pop();
        }
        stack.push((level, sec_idx));
    };

    let mut offset = 0usize;
    for chunk in text.split_inclusive('\n') {
        if let Some((level, title)) = parse_atx_heading(chunk) {
            emit_section(
                &mut sections,
                &mut stack,
                cur_start,
                offset,
                cur_level,
                &cur_heading,
                &cur_path,
                cur_parent_sec_idx,
            );
            while stack.last().is_some_and(|&(lvl, _)| lvl >= level) {
                stack.pop();
            }
            cur_parent_sec_idx = stack.last().map(|&(_, idx)| idx);
            let mut path_parts: Vec<String> = stack
                .iter()
                .map(|&(_, idx)| sections[idx].heading.clone())
                .collect();
            path_parts.push(title.clone());
            cur_start = offset;
            cur_level = level;
            cur_heading = title;
            cur_path = path_parts.join(" > ");
        }
        offset += chunk.len();
    }
    emit_section(
        &mut sections,
        &mut stack,
        cur_start,
        offset,
        cur_level,
        &cur_heading,
        &cur_path,
        cur_parent_sec_idx,
    );
    sections
}

fn split_section_into_byte_ranges(text: &str, base_offset: usize) -> Vec<(usize, usize, String)> {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }
    if text.len() <= MAX_SPAN_BYTES {
        return vec![(base_offset, base_offset + text.len(), text.to_string())];
    }

    // Split on double-newline paragraphs first, packing up to MAX_SPAN_BYTES cleanly on UTF-8 boundaries
    let mut out = Vec::new();
    let mut cur_start = 0usize;
    let mut cur_end = 0usize;
    let mut search_pos = 0usize;

    let bytes = text.as_bytes();
    while search_pos < bytes.len() {
        // Find next paragraph boundary "\n\n" or single newline if block still too long
        let next_break = text[search_pos..]
            .find("\n\n")
            .map(|rel| search_pos + rel + 2)
            .unwrap_or(bytes.len());
        let piece_len = next_break - cur_start;
        if cur_end > cur_start && piece_len > MAX_SPAN_BYTES && (cur_end - cur_start) >= MIN_SPAN_BYTES
        {
            let slice = &text[cur_start..cur_end];
            if !slice.trim().is_empty() {
                out.push((
                    base_offset + cur_start,
                    base_offset + cur_end,
                    slice.to_string(),
                ));
            }
            cur_start = cur_end;
        }
        if next_break - cur_start > MAX_SPAN_BYTES {
            // Sub-split an oversized single paragraph on newline or whitespace safely
            let mut pos = cur_start;
            while pos < next_break {
                let mut target = (pos + MAX_SPAN_BYTES).min(next_break);
                while target < next_break && !text.is_char_boundary(target) {
                    target -= 1;
                }
                if target < next_break {
                    if let Some(nl) = text[pos..target].rfind('\n') {
                        if nl >= MIN_SPAN_BYTES / 2 {
                            target = pos + nl + 1;
                        }
                    } else if let Some(sp) = text[pos..target].rfind(' ') {
                        if sp >= MIN_SPAN_BYTES / 2 {
                            target = pos + sp + 1;
                        }
                    }
                }
                if target <= pos {
                    target = next_break;
                }
                let seg = &text[pos..target];
                if !seg.trim().is_empty() {
                    out.push((base_offset + pos, base_offset + target, seg.to_string()));
                }
                pos = target;
            }
            cur_start = next_break;
            cur_end = next_break;
        } else {
            cur_end = next_break;
        }
        search_pos = next_break;
    }
    if cur_end > cur_start {
        let seg = &text[cur_start..cur_end];
        if !seg.trim().is_empty() {
            out.push((base_offset + cur_start, base_offset + cur_end, seg.to_string()));
        }
    }
    out
}

pub fn build_snapshot_from_sqlite(
    sqlite_path: &Path,
    repo_root: &Path,
    policy: &AccessPolicy,
    revocations: &RevocationList,
) -> Result<(AuthorizedCorpusSnapshot, ExclusionManifest)> {
    let conn = Connection::open_with_flags(sqlite_path, OpenFlags::SQLITE_OPEN_READ_ONLY)
        .with_context(|| format!("open read-only sqlite {}", sqlite_path.display()))?;
    let mut stmt = conn.prepare(
        "SELECT artifact_id, root_label, rel_path, abs_path, campaign, title, ext, bytes, sha256, exposure_status
         FROM library_artifacts
         ORDER BY rel_path ASC",
    )?;
    let rows = stmt.query_map([], |r| {
        Ok((
            r.get::<_, String>(0)?,
            r.get::<_, String>(1)?,
            r.get::<_, String>(2)?,
            r.get::<_, String>(3)?,
            r.get::<_, String>(4)?,
            r.get::<_, String>(5)?,
            r.get::<_, String>(6)?,
            r.get::<_, i64>(7)? as usize,
            r.get::<_, String>(8)?,
            r.get::<_, String>(9)?,
        ))
    })?;

    let mut candidates = Vec::new();
    let mut exclusions = Vec::new();
    let mut cat_counts: BTreeMap<String, usize> = BTreeMap::new();
    let mut bucket_counts: BTreeMap<String, usize> = BTreeMap::new();
    let mut scanned = 0usize;

    for row_res in rows {
        let (aid, root_label, rel_path, abs_path, campaign, title, ext, byte_len, db_sha, exp) =
            row_res?;
        scanned += 1;
        let (cat, reason) = policy.classify_library_row(
            &root_label,
            &rel_path,
            &abs_path,
            &campaign,
            &ext,
            byte_len,
            &exp,
            repo_root,
            revocations,
            &aid,
            &db_sha,
        );
        if !cat.is_included() {
            *cat_counts.entry(cat.bucket_label().to_string()).or_insert(0) += 1;
            *bucket_counts.entry(cat.bucket_label().to_string()).or_insert(0) += 1;
            exclusions.push(ExclusionRecord {
                category: format!("{cat:?}"),
                bucket: cat.bucket_label().to_string(),
                artifact_id: Some(aid),
                source_uri: rel_path.replace('\\', "/"),
                campaign,
                root_label,
                bytes: byte_len,
                reason,
            });
            continue;
        }

        let clean_abs = abs_path.strip_prefix(r"\\?\").unwrap_or(&abs_path);
        let fp = PathBuf::from(clean_abs);
        let Ok(raw_bytes) = fs::read(&fp) else {
            *cat_counts.entry("missing_on_disk".into()).or_insert(0) += 1;
            exclusions.push(ExclusionRecord {
                category: "MissingOnDisk".into(),
                bucket: "3_semantic_content_ineligible".into(),
                artifact_id: Some(aid),
                source_uri: rel_path.replace('\\', "/"),
                campaign,
                root_label,
                bytes: byte_len,
                reason: "File absent on disk at snapshot time.".into(),
            });
            continue;
        };
        let disk_sha = sha256_hex(&raw_bytes);
        if !db_sha.is_empty() && disk_sha != db_sha {
            *cat_counts.entry("sha_drift".into()).or_insert(0) += 1;
            exclusions.push(ExclusionRecord {
                category: "ShaDrift".into(),
                bucket: "3_semantic_content_ineligible".into(),
                artifact_id: Some(aid),
                source_uri: rel_path.replace('\\', "/"),
                campaign,
                root_label,
                bytes: raw_bytes.len(),
                reason: "Disk SHA-256 differs from SQLite index SHA-256.".into(),
            });
            continue;
        }
        let Ok(text_utf8) = std::str::from_utf8(&raw_bytes) else {
            *cat_counts.entry("non_utf8".into()).or_insert(0) += 1;
            continue;
        };
        if let Some(secret_kind) = check_content_secrets(text_utf8) {
            *cat_counts
                .entry(EligibilityCategory::ExclSecurityAndAuthority.bucket_label().to_string())
                .or_insert(0) += 1;
            *bucket_counts
                .entry(EligibilityCategory::ExclSecurityAndAuthority.bucket_label().to_string())
                .or_insert(0) += 1;
            exclusions.push(ExclusionRecord {
                category: "ExclSecurityAndAuthority".into(),
                bucket: EligibilityCategory::ExclSecurityAndAuthority.bucket_label().into(),
                artifact_id: Some(aid),
                source_uri: rel_path.replace('\\', "/"),
                campaign,
                root_label,
                bytes: raw_bytes.len(),
                reason: format!("Content secret scan rejected pattern: {secret_kind}"),
            });
            continue;
        }

        let norm_rel = fp
            .canonicalize()
            .ok()
            .and_then(|c| {
                repo_root
                    .canonicalize()
                    .ok()
                    .and_then(|r| c.strip_prefix(r).ok().map(|p| p.to_string_lossy().replace('\\', "/")))
            })
            .unwrap_or_else(|| rel_path.replace('\\', "/"));
        let source_priority = if root_label == "docs" { 0 } else { 2 };
        let category_str = match cat {
            EligibilityCategory::AuthorizedNarrative => "lib_narrative_md_txt",
            EligibilityCategory::AuthorizedStructuredSummary => "lib_structured_summary",
            _ => unreachable!(),
        };
        candidates.push(CandidateSourceFile {
            artifact_id: Some(aid),
            source_priority,
            source_uri: norm_rel,
            abs_path: fp,
            category: category_str.into(),
            campaign,
            title,
            raw_bytes,
            source_sha256: disk_sha,
            namespace: if root_label == "docs" {
                "campaign:docs".into()
            } else {
                format!("campaign:{}", campaign_or_root(&rel_path))
            },
            authority_status: "verified_doc".into(),
            exposure_status: exp,
        });
    }

    build_snapshot_from_candidates(candidates, exclusions, cat_counts, bucket_counts, scanned, policy)
}

fn campaign_or_root(rel_path: &str) -> String {
    rel_path
        .replace('\\', "/")
        .split('/')
        .next()
        .unwrap_or("lab")
        .to_string()
}

pub fn build_snapshot_from_candidates(
    candidates: Vec<CandidateSourceFile>,
    mut exclusions: Vec<ExclusionRecord>,
    mut cat_counts: BTreeMap<String, usize>,
    mut bucket_counts: BTreeMap<String, usize>,
    total_sqlite_rows_scanned: usize,
    policy: &AccessPolicy,
) -> Result<(AuthorizedCorpusSnapshot, ExclusionManifest)> {
    // Stage 4: Exact SHA-256 global deduplication preserving alias_uris
    let mut by_sha: BTreeMap<String, Vec<CandidateSourceFile>> = BTreeMap::new();
    for c in candidates {
        by_sha.entry(c.source_sha256.clone()).or_default().push(c);
    }

    let mut documents = Vec::with_capacity(by_sha.len());
    let mut sections = Vec::new();
    let mut spans = Vec::new();
    let mut dedup_alias_count = 0usize;
    let mut revision_groups: BTreeMap<String, Vec<usize>> = BTreeMap::new();

    for (sha, mut group) in by_sha {
        group.sort_by(|a, b| {
            a.source_priority
                .cmp(&b.source_priority)
                .then_with(|| a.source_uri.cmp(&b.source_uri))
        });
        let primary = &group[0];
        let mut aliases: Vec<String> = Vec::new();
        for dup in group.iter().skip(1) {
            dedup_alias_count += 1;
            aliases.push(dup.source_uri.clone());
            let lbl = EligibilityCategory::ExclExactDuplicateAlias.bucket_label();
            *cat_counts.entry(lbl.to_string()).or_insert(0) += 1;
            *bucket_counts.entry(lbl.to_string()).or_insert(0) += 1;
            exclusions.push(ExclusionRecord {
                category: "ExclExactDuplicateAlias".into(),
                bucket: lbl.into(),
                artifact_id: dup.artifact_id.clone(),
                source_uri: dup.source_uri.clone(),
                campaign: dup.campaign.clone(),
                root_label: "dedup".into(),
                bytes: dup.raw_bytes.len(),
                reason: format!("Exact SHA-256 duplicate aliased to '{}'.", primary.source_uri),
            });
        }

        let (rev_group, rev_ord) = normalize_revision_stem(&primary.campaign, &primary.source_uri);
        let doc_id = deterministic_id("doc", &format!("{}|{sha}", primary.source_uri));
        let doc_idx = documents.len();
        revision_groups.entry(rev_group.clone()).or_default().push(doc_idx);

        let ast_secs = split_sections_ast(&primary.raw_bytes, &primary.title);
        let mut sec_first_span: HashMap<usize, String> = HashMap::new();
        let mut sec_first_num: HashMap<usize, u64> = HashMap::new();

        for sec in &ast_secs {
            let section_id = deterministic_id(
                "sec",
                &format!("{doc_id}|{}|{}|{}", sec.sec_idx, sec.start_byte, sec.end_byte),
            );
            sections.push(SnapshotSection {
                section_id: section_id.clone(),
                doc_id: doc_id.clone(),
                source_uri: primary.source_uri.clone(),
                heading: sec.heading.clone(),
                heading_path: sec.heading_path.clone(),
                heading_level: sec.heading_level,
                start_byte: sec.start_byte,
                end_byte: sec.end_byte,
                section_sha256: sha256_hex(sec.text.as_bytes()),
            });

            let ranges = split_section_into_byte_ranges(&sec.text, sec.start_byte);
            let mut prev_sib_id: Option<String> = None;
            let mut prev_sib_num: Option<u64> = None;

            let parent_sec_span = sec
                .parent_sec_idx
                .and_then(|pi| sec_first_span.get(&pi).cloned());
            let parent_sec_num = sec.parent_sec_idx.and_then(|pi| sec_first_num.get(&pi).copied());

            for (sb, eb, span_txt) in ranges {
                let numeric_id = (spans.len() as u64) + 1;
                let span_id = deterministic_id("span", &format!("{section_id}|{sb}|{eb}"));
                if !sec_first_span.contains_key(&sec.sec_idx) {
                    sec_first_span.insert(sec.sec_idx, span_id.clone());
                    sec_first_num.insert(sec.sec_idx, numeric_id);
                }
                let content_sha = sha256_hex(span_txt.as_bytes());
                spans.push(SnapshotSpan {
                    numeric_id,
                    span_id: span_id.clone(),
                    doc_id: doc_id.clone(),
                    section_id: section_id.clone(),
                    artifact_id: primary.artifact_id.clone(),
                    source_uri: primary.source_uri.clone(),
                    doc_title: primary.title.clone(),
                    heading_path: sec.heading_path.clone(),
                    heading_level: sec.heading_level,
                    category: primary.category.clone(),
                    namespace: primary.namespace.clone(),
                    authority_status: primary.authority_status.clone(),
                    exposure_status: primary.exposure_status.clone(),
                    start_byte: sb,
                    end_byte: eb,
                    source_sha256: sha.clone(),
                    content_sha256: content_sha,
                    extraction_method: AST_CHUNKER_VERSION.into(),
                    parent_span_id: parent_sec_span.clone(),
                    parent_numeric_id: parent_sec_num,
                    prev_sibling_span_id: prev_sib_id.clone(),
                    prev_sibling_numeric_id: prev_sib_num,
                    revision_group_id: Some(rev_group.clone()),
                    temporal_status: "active".into(),
                    alias_count: aliases.len(),
                    text: span_txt,
                });
                prev_sib_id = Some(span_id);
                prev_sib_num = Some(numeric_id);
            }
        }

        documents.push(SnapshotDocument {
            doc_id,
            artifact_id: primary.artifact_id.clone(),
            source_uri: primary.source_uri.clone(),
            category: primary.category.clone(),
            title: primary.title.clone(),
            source_sha256: sha,
            byte_len: primary.raw_bytes.len(),
            extraction_method: AST_CHUNKER_VERSION.into(),
            namespace: primary.namespace.clone(),
            authority_status: primary.authority_status.clone(),
            exposure_status: primary.exposure_status.clone(),
            kammi_graph_id: None,
            evidence_sha256: None,
            revision_group_id: Some(rev_group),
            revision_ordinal: rev_ord,
            temporal_status: "active".into(),
            alias_count: aliases.len(),
            alias_uris: aliases,
        });
    }

    // Mark superseded older ordinals inside multi-revision groups cleanly
    let mut multi_rev_groups = 0usize;
    let mut superseded_docs: HashMap<String, String> = HashMap::new();
    for doc_idxs in revision_groups.values() {
        if doc_idxs.len() >= 2 {
            multi_rev_groups += 1;
            let best_idx = *doc_idxs
                .iter()
                .max_by_key(|&&di| {
                    (
                        documents[di].revision_ordinal.unwrap_or(0),
                        documents[di].source_uri.clone(),
                    )
                })
                .unwrap();
            for &di in doc_idxs {
                if di != best_idx
                    && documents[di].revision_ordinal.is_some()
                    && documents[best_idx].revision_ordinal > documents[di].revision_ordinal
                {
                    documents[di].temporal_status = "historical_superseded_in_group".into();
                    superseded_docs.insert(
                        documents[di].doc_id.clone(),
                        documents[di].temporal_status.clone(),
                    );
                }
            }
        }
    }
    for sp in &mut spans {
        if let Some(st) = superseded_docs.get(&sp.doc_id) {
            sp.temporal_status = st.clone();
        }
    }

    // Verify zero AST hierarchy violations
    let span_lvl: HashMap<u64, usize> = spans.iter().map(|s| (s.numeric_id, s.heading_level)).collect();
    let mut violations = 0usize;
    for sp in &spans {
        if let Some(pid) = sp.parent_numeric_id {
            if let Some(&plvl) = span_lvl.get(&pid) {
                if plvl >= sp.heading_level {
                    violations += 1;
                }
            } else {
                violations += 1;
            }
        }
    }
    if violations > 0 {
        bail!("AST heading stack produced {violations} hierarchy violations");
    }

    let snapshot = AuthorizedCorpusSnapshot {
        schema: "kammi-hybrid-runtime.corpus-snapshot/v1".into(),
        policy_revision: policy.policy_revision.clone(),
        ast_chunker_version: AST_CHUNKER_VERSION.into(),
        documents,
        sections,
        spans,
        ast_hierarchy_violations: violations,
        dedup_alias_count,
        revision_group_count: multi_rev_groups,
    };
    let excl = ExclusionManifest {
        schema: "kammi-hybrid-runtime.exclusions/v1".into(),
        policy_revision: policy.policy_revision.clone(),
        total_sqlite_rows_scanned,
        category_counts: cat_counts,
        bucket_counts,
        total_exclusions: exclusions.len(),
        records: exclusions,
    };
    Ok((snapshot, excl))
}
