//! FIC-02 · Persistent identity and revision reconciliation.
//!
//! Identity layers (kept separate):
//! - `DocumentId`: persistent, assigned outside Forge (never a content hash).
//! - `RevisionId`: H(document, parent revision, source bytes) — history-bound.
//! - Region id: persistent; born once, carried across revisions only when a
//!   correspondence is established, otherwise a new id is born and the
//!   ambiguity is *reported*.
//! - Region content fingerprint: SHA-256 of region bytes (`revision` module);
//!   it selects computations, it never names a region.
//! - Mention id: persistent; born inside a region, carried when the same
//!   label and surface sit at the corresponding position of a
//!   corresponding region.
//! - Candidate entity key: H(document, label, normalised surface). It groups
//!   unresolved candidates; it is *not* a resolved entity identity.
//!   Resolved-entity identity belongs to a later resolution stage.
//! - Absolute coordinates: recomputed per revision; never part of an id.
//!
//! A history-free rebuild cannot reproduce ids that depend on history; it is
//! compared for semantic parity, while continuity is tested separately.

use crate::cache::RegionPayload;
use crate::revision::Revision;
use serde::Serialize;
use std::{
    collections::{BTreeMap, HashMap, HashSet},
    sync::Arc,
};

pub type Id = [u8; 16];

fn derive(context: &str, parts: &[&[u8]]) -> Id {
    let mut hasher = blake3::Hasher::new_derive_key(context);
    for part in parts {
        hasher.update(&(part.len() as u64).to_le_bytes());
        hasher.update(part);
    }
    let mut id = [0u8; 16];
    id.copy_from_slice(&hasher.finalize().as_bytes()[..16]);
    id
}

pub fn id_hex(id: &Id) -> String {
    crate::util::hex(id)
}

pub fn candidate_entity_key(document: &Id, label: &str, surface: &str) -> Id {
    let normalised = surface.split_whitespace().collect::<Vec<_>>().join(" ").to_lowercase();
    derive(
        "phoenix-forge/fic/candidate-entity-key/v1",
        &[document, label.as_bytes(), normalised.as_bytes()],
    )
}

#[derive(Clone, Debug)]
struct Line {
    start: u32,
    hash: u64,
    blank: bool,
}

fn lines_of(text: &str) -> Vec<Line> {
    let mut out = Vec::new();
    let mut offset = 0u32;
    for raw in text.split_inclusive('\n') {
        let trimmed = raw.trim();
        let hash = u64::from_le_bytes(blake3::hash(raw.as_bytes()).as_bytes()[..8].try_into().unwrap());
        out.push(Line { start: offset, hash, blank: trimmed.is_empty() });
        offset += raw.len() as u32;
    }
    out
}

#[derive(Clone, Debug)]
pub struct RegionRecord {
    pub id: Id,
    pub content_sha256: [u8; 32],
    lines: Vec<Line>,
}

#[derive(Clone, Debug)]
pub struct MentionRecord {
    pub id: Id,
    pub region_id: Id,
    pub local_start: u32,
    pub local_end: u32,
    pub label_index: u8,
    pub surface_hash: u64,
}

#[derive(Clone, Debug)]
pub struct IdentityState {
    pub document: Id,
    pub revision_index: u64,
    pub revision_id: Id,
    pub regions: Vec<RegionRecord>,
    /// Per region (same order as `regions`).
    pub mentions: Vec<Vec<MentionRecord>>,
}

#[derive(Clone, Debug, Serialize, PartialEq, Eq)]
#[serde(tag = "link")]
pub enum RegionLink {
    /// Identical content, unique or disambiguated by neighbours.
    Exact { moved: bool, by_neighbours: bool },
    Edited { similarity_permille: u32 },
    SplitInherit { children: usize },
    SplitChild,
    MergeInherit { absorbed: usize },
    DuplicateNew,
    New,
    /// Correspondence could not be established uniquely; a new id is born.
    AmbiguousNew { candidates: usize },
}

impl RegionLink {
    fn kind(&self) -> &'static str {
        match self {
            RegionLink::Exact { .. } => "exact",
            RegionLink::Edited { .. } => "edited",
            RegionLink::SplitInherit { .. } => "split_inherit",
            RegionLink::SplitChild => "split_child",
            RegionLink::MergeInherit { .. } => "merge_inherit",
            RegionLink::DuplicateNew => "duplicate_new",
            RegionLink::New => "new",
            RegionLink::AmbiguousNew { .. } => "ambiguous_new",
        }
    }

    fn carries_id(&self) -> bool {
        matches!(
            self,
            RegionLink::Exact { .. }
                | RegionLink::Edited { .. }
                | RegionLink::SplitInherit { .. }
                | RegionLink::MergeInherit { .. }
        )
    }
}

#[derive(Clone, Debug, Default, Serialize)]
pub struct ReconcileReport {
    pub regions_before: usize,
    pub regions_after: usize,
    pub links: BTreeMap<String, usize>,
    pub region_ids_carried: usize,
    pub region_ids_born: usize,
    pub region_ids_retired: usize,
    pub region_ids_absorbed_by_merge: usize,
    pub ambiguous_regions: usize,
    pub ambiguity_candidates: usize,
    pub ties_broken_by_position: usize,
    pub mentions_before: usize,
    pub mentions_after: usize,
    pub mention_ids_carried: usize,
    pub mention_ids_born: usize,
    pub mention_ids_retired: usize,
    pub mentions_in_exact_regions: usize,
    pub mentions_carried_in_exact_regions: usize,
    pub duplicate_ids: usize,
    /// Per new region: (ordinal, link).
    #[serde(skip)]
    pub per_region: Vec<RegionLink>,
}

fn revision_id(document: &Id, parent: Option<&Id>, source_sha: &[u8; 32]) -> Id {
    derive(
        "phoenix-forge/fic/revision/v1",
        &[document, parent.map_or(&[][..], |p| &p[..]), source_sha],
    )
}

fn region_birth(document: &Id, revision_index: u64, ordinal: usize) -> Id {
    derive(
        "phoenix-forge/fic/region-birth/v1",
        &[document, &revision_index.to_le_bytes(), &(ordinal as u64).to_le_bytes()],
    )
}

fn mention_birth(document: &Id, region: &Id, revision_index: u64, s: u32, e: u32, label: u8) -> Id {
    derive(
        "phoenix-forge/fic/mention-birth/v1",
        &[document, region, &revision_index.to_le_bytes(), &s.to_le_bytes(), &e.to_le_bytes(), &[label]],
    )
}

fn surface_hash(text: &str) -> u64 {
    u64::from_le_bytes(blake3::hash(text.as_bytes()).as_bytes()[..8].try_into().unwrap())
}

fn region_records(rev: &Revision) -> Vec<(usize, [u8; 32], Vec<Line>)> {
    rev.regions
        .iter()
        .map(|r| (r.ordinal, r.content_sha256, lines_of(&rev.source[r.start..r.end])))
        .collect()
}

/// First revision of a document: every id is born.
pub fn genesis(document: Id, rev: &Revision, payloads: &[Arc<RegionPayload>]) -> IdentityState {
    let revision_id = revision_id(&document, None, &rev.source_sha256);
    let mut regions = Vec::new();
    let mut mentions = Vec::new();
    for ((ordinal, sha, lines), (region, payload)) in region_records(rev).into_iter().zip(rev.regions.iter().zip(payloads)) {
        let id = region_birth(&document, 0, ordinal);
        mentions.push(birth_mentions(&document, &id, 0, rev, region, payload));
        regions.push(RegionRecord { id, content_sha256: sha, lines });
    }
    IdentityState { document, revision_index: 0, revision_id, regions, mentions }
}

fn birth_mentions(
    document: &Id,
    region_id: &Id,
    revision_index: u64,
    rev: &Revision,
    region: &crate::revision::RegionInstance,
    payload: &RegionPayload,
) -> Vec<MentionRecord> {
    payload
        .mentions
        .iter()
        .map(|m| MentionRecord {
            id: mention_birth(document, region_id, revision_index, m.char_start, m.char_end, m.label_index),
            region_id: *region_id,
            local_start: m.char_start,
            local_end: m.char_end,
            label_index: m.label_index,
            surface_hash: surface_hash(&rev.source[region.start + m.char_start as usize..region.start + m.char_end as usize]),
        })
        .collect()
}

/// Longest common subsequence over line hashes → matched (old, new) line pairs.
fn lcs_pairs(old: &[u64], new: &[u64]) -> Vec<(usize, usize)> {
    let (n, m) = (old.len(), new.len());
    let mut dp = vec![0u32; (n + 1) * (m + 1)];
    let at = |i: usize, j: usize| i * (m + 1) + j;
    for i in (0..n).rev() {
        for j in (0..m).rev() {
            dp[at(i, j)] = if old[i] == new[j] {
                dp[at(i + 1, j + 1)] + 1
            } else {
                dp[at(i + 1, j)].max(dp[at(i, j + 1)])
            };
        }
    }
    let (mut i, mut j, mut out) = (0, 0, Vec::new());
    while i < n && j < m {
        if old[i] == new[j] {
            out.push((i, j));
            i += 1;
            j += 1;
        } else if dp[at(i + 1, j)] >= dp[at(i, j + 1)] {
            i += 1;
        } else {
            j += 1;
        }
    }
    out
}

fn shared_lines(a: &[Line], b: &[Line]) -> usize {
    let mut counts = HashMap::<u64, usize>::new();
    for l in a.iter().filter(|l| !l.blank) {
        *counts.entry(l.hash).or_default() += 1;
    }
    let mut shared = 0;
    for l in b.iter().filter(|l| !l.blank) {
        if let Some(c) = counts.get_mut(&l.hash) {
            if *c > 0 {
                *c -= 1;
                shared += 1;
            }
        }
    }
    shared
}

fn content_lines(lines: &[Line]) -> usize {
    lines.iter().filter(|l| !l.blank).count().max(1)
}

pub fn reconcile(
    prev: &IdentityState,
    rev: &Revision,
    payloads: &[Arc<RegionPayload>],
) -> (IdentityState, ReconcileReport) {
    let document = prev.document;
    let revision_index = prev.revision_index + 1;
    let records = region_records(rev);
    let n_new = records.len();
    let n_old = prev.regions.len();
    let mut link: Vec<Option<RegionLink>> = vec![None; n_new];
    let mut new_id: Vec<Option<Id>> = vec![None; n_new];
    // Old regions whose lines feed a new region's mention mapping.
    let mut sources: Vec<Vec<usize>> = vec![Vec::new(); n_new];
    let mut old_used = vec![false; n_old];
    let mut report = ReconcileReport {
        regions_before: n_old,
        regions_after: n_new,
        mentions_before: prev.mentions.iter().map(Vec::len).sum(),
        ..Default::default()
    };

    // ---- A. Exact content correspondence.
    let mut old_by_sha = HashMap::<[u8; 32], Vec<usize>>::new();
    for (i, r) in prev.regions.iter().enumerate() {
        old_by_sha.entry(r.content_sha256).or_default().push(i);
    }
    let mut new_by_sha = HashMap::<[u8; 32], Vec<usize>>::new();
    for (j, (_, sha, _)) in records.iter().enumerate() {
        new_by_sha.entry(*sha).or_default().push(j);
    }
    let old_sha = |i: usize| prev.regions.get(i).map(|r| r.content_sha256);
    let new_sha = |j: usize| records.get(j).map(|r| r.1);
    for (sha, news) in &new_by_sha {
        let Some(olds) = old_by_sha.get(sha) else { continue };
        if olds.len() == 1 && news.len() == 1 {
            let (i, j) = (olds[0], news[0]);
            link[j] = Some(RegionLink::Exact { moved: i != j, by_neighbours: false });
            new_id[j] = Some(prev.regions[i].id);
            sources[j] = vec![i];
            old_used[i] = true;
            continue;
        }
        // Multiplicity: pair by neighbour agreement (both sides, then one side).
        let neighbour_score = |i: usize, j: usize| {
            let prev_ok = i > 0 && j > 0 && old_sha(i - 1) == new_sha(j - 1);
            let next_ok = old_sha(i + 1).is_some() && old_sha(i + 1) == new_sha(j + 1);
            u8::from(prev_ok) + u8::from(next_ok)
        };
        let mut pairs = Vec::new();
        for &i in olds {
            for &j in news {
                let s = neighbour_score(i, j);
                if s > 0 {
                    pairs.push((s, i, j));
                }
            }
        }
        pairs.sort_by(|a, b| b.0.cmp(&a.0).then(a.1.cmp(&b.1)).then(a.2.cmp(&b.2)));
        let mut taken_old = HashSet::new();
        let mut taken_new = HashSet::new();
        for (score, i, j) in pairs {
            // Reject a pairing if another unclaimed candidate ties on both sides.
            if taken_old.contains(&i) || taken_new.contains(&j) {
                continue;
            }
            let rival = olds.iter().any(|&o| o != i && !taken_old.contains(&o) && neighbour_score(o, j) == score)
                || news.iter().any(|&n| n != j && !taken_new.contains(&n) && neighbour_score(i, n) == score);
            if rival {
                continue;
            }
            taken_old.insert(i);
            taken_new.insert(j);
            link[j] = Some(RegionLink::Exact { moved: i != j, by_neighbours: true });
            new_id[j] = Some(prev.regions[i].id);
            sources[j] = vec![i];
            old_used[i] = true;
        }
        let rest_old: Vec<usize> = olds.iter().copied().filter(|i| !taken_old.contains(i)).collect();
        let rest_new: Vec<usize> = news.iter().copied().filter(|j| !taken_new.contains(j)).collect();
        for &j in &rest_new {
            if rest_old.is_empty() {
                link[j] = Some(RegionLink::DuplicateNew);
                // Mentions map from the corresponding (claimed) original.
                sources[j] = vec![olds[0]];
            } else {
                link[j] = Some(RegionLink::AmbiguousNew { candidates: rest_old.len() });
                report.ambiguity_candidates += rest_old.len();
            }
        }
        for &i in &rest_old {
            old_used[i] = true; // retired: content vanished or correspondence withheld
        }
    }

    // ---- B. Similarity correspondence among the remainder.
    let free_old: Vec<usize> = (0..n_old).filter(|&i| !old_used[i]).collect();
    let free_new: Vec<usize> = (0..n_new).filter(|&j| link[j].is_none()).collect();
    let mut edges: Vec<(usize, usize, usize)> = Vec::new(); // (old, new, shared)
    for &i in &free_old {
        for &j in &free_new {
            let shared = shared_lines(&prev.regions[i].lines, &records[j].2);
            let from_new = shared * 2 >= content_lines(&records[j].2);
            let from_old = shared * 2 >= content_lines(&prev.regions[i].lines);
            if shared > 0 && (from_new || from_old) {
                edges.push((i, j, shared));
            }
        }
    }
    // Connected components over the bipartite edge set.
    let mut component_of_old = HashMap::<usize, usize>::new();
    let mut component_of_new = HashMap::<usize, usize>::new();
    let mut components: Vec<(Vec<usize>, Vec<usize>)> = Vec::new();
    for &(i, j, _) in &edges {
        let co = component_of_old.get(&i).copied();
        let cn = component_of_new.get(&j).copied();
        let c = match (co, cn) {
            (Some(a), Some(b)) if a != b => {
                let (keep, drop) = (a.min(b), a.max(b));
                let moved = std::mem::take(&mut components[drop]);
                for o in &moved.0 {
                    component_of_old.insert(*o, keep);
                }
                for n in &moved.1 {
                    component_of_new.insert(*n, keep);
                }
                components[keep].0.extend(moved.0);
                components[keep].1.extend(moved.1);
                keep
            }
            (Some(a), _) => a,
            (_, Some(b)) => b,
            (None, None) => {
                components.push((Vec::new(), Vec::new()));
                components.len() - 1
            }
        };
        if component_of_old.insert(i, c).is_none() {
            components[c].0.push(i);
        }
        if component_of_new.insert(j, c).is_none() {
            components[c].1.push(j);
        }
    }
    let shared_of = |i: usize, j: usize| edges.iter().find(|e| e.0 == i && e.1 == j).map_or(0, |e| e.2);
    for (olds, news) in components.iter().filter(|c| !c.0.is_empty()) {
        match (olds.len(), news.len()) {
            (1, 1) => {
                let (i, j) = (olds[0], news[0]);
                let shared = shared_of(i, j);
                let denom = content_lines(&prev.regions[i].lines).max(content_lines(&records[j].2));
                link[j] = Some(RegionLink::Edited { similarity_permille: (shared * 1000 / denom) as u32 });
                new_id[j] = Some(prev.regions[i].id);
                sources[j] = vec![i];
                old_used[i] = true;
            }
            (1, k) => {
                let i = olds[0];
                // The child carrying most of the parent's lines inherits; an
                // equal share is broken by position (the earliest child begins
                // where the parent began) and counted.
                let mut ranked: Vec<(usize, usize)> = news.iter().map(|&j| (shared_of(i, j), j)).collect();
                ranked.sort_by(|a, b| b.0.cmp(&a.0).then(a.1.cmp(&b.1)));
                if ranked.len() > 1 && ranked[0].0 == ranked[1].0 {
                    report.ties_broken_by_position += 1;
                }
                for (rank, &(_, j)) in ranked.iter().enumerate() {
                    sources[j] = vec![i];
                    if rank == 0 {
                        link[j] = Some(RegionLink::SplitInherit { children: k });
                        new_id[j] = Some(prev.regions[i].id);
                    } else {
                        link[j] = Some(RegionLink::SplitChild);
                    }
                }
                old_used[i] = true;
            }
            (k, 1) => {
                let j = news[0];
                let mut ranked: Vec<(usize, usize)> = olds.iter().map(|&i| (shared_of(i, j), i)).collect();
                ranked.sort_by(|a, b| b.0.cmp(&a.0).then(a.1.cmp(&b.1)));
                let mut parents: Vec<usize> = olds.clone();
                parents.sort_unstable();
                sources[j] = parents;
                // Most-contributing parent inherits; equal shares are broken
                // by position (the earliest parent's start is preserved).
                if ranked.len() > 1 && ranked[0].0 == ranked[1].0 {
                    report.ties_broken_by_position += 1;
                }
                link[j] = Some(RegionLink::MergeInherit { absorbed: k - 1 });
                new_id[j] = Some(prev.regions[ranked[0].1].id);
                report.region_ids_absorbed_by_merge += k - 1;
                for &i in olds {
                    old_used[i] = true;
                }
            }
            (k, _) => {
                for &j in news {
                    link[j] = Some(RegionLink::AmbiguousNew { candidates: k });
                    report.ambiguity_candidates += k;
                }
                for &i in olds {
                    old_used[i] = true;
                }
            }
        }
    }

    // ---- C. Finalise region ids.
    let mut regions = Vec::with_capacity(n_new);
    let mut carried_old_ids = HashSet::new();
    for j in 0..n_new {
        let l = link[j].clone().unwrap_or(RegionLink::New);
        let id = match (&new_id[j], l.carries_id()) {
            (Some(id), true) => {
                carried_old_ids.insert(*id);
                report.region_ids_carried += 1;
                *id
            }
            _ => {
                report.region_ids_born += 1;
                region_birth(&document, revision_index, j)
            }
        };
        if matches!(l, RegionLink::AmbiguousNew { .. }) {
            report.ambiguous_regions += 1;
        }
        *report.links.entry(l.kind().to_owned()).or_default() += 1;
        report.per_region.push(l);
        regions.push(RegionRecord { id, content_sha256: records[j].1, lines: records[j].2.clone() });
    }
    report.region_ids_retired = prev
        .regions
        .iter()
        .filter(|r| !carried_old_ids.contains(&r.id))
        .count();

    // ---- D. Mentions: carry ids through corresponding line positions.
    let mut mentions = Vec::with_capacity(n_new);
    let mut carried_mentions = HashSet::<Id>::new();
    for (j, region) in rev.regions.iter().enumerate() {
        let payload = &payloads[j];
        let link_j = &report.per_region[j];
        // Split children continue their parent's mentions; duplicates and
        // ambiguous regions start fresh mention lineages.
        let carries = link_j.carries_id() || matches!(link_j, RegionLink::SplitChild);
        // Map old (region, local start, end, label, surface) → old mention id.
        let mut mapped = HashMap::<(u32, u32, u8, u64), Id>::new();
        if carries && !sources[j].is_empty() {
            let mut old_lines = Vec::new(); // (old region index, line)
            for &i in &sources[j] {
                for line in &prev.regions[i].lines {
                    old_lines.push((i, line.clone()));
                }
            }
            let new_lines = &regions[j].lines;
            let pairs = lcs_pairs(
                &old_lines.iter().map(|(_, l)| l.hash).collect::<Vec<_>>(),
                &new_lines.iter().map(|l| l.hash).collect::<Vec<_>>(),
            );
            let line_map: HashMap<(usize, u32), u32> = pairs
                .iter()
                .map(|&(o, n)| ((old_lines[o].0, old_lines[o].1.start), new_lines[n].start))
                .collect();
            for &i in &sources[j] {
                let lines = &prev.regions[i].lines;
                for m in &prev.mentions[i] {
                    // Every line the mention touches must be preserved with
                    // one common offset delta (multi-line spans included).
                    let first = lines.partition_point(|l| l.start <= m.local_start).saturating_sub(1);
                    let last = lines
                        .partition_point(|l| l.start < m.local_end.max(m.local_start + 1))
                        .saturating_sub(1)
                        .max(first);
                    let mut delta: Option<i64> = None;
                    let mut preserved = true;
                    for line in &lines[first..=last] {
                        match line_map.get(&(i, line.start)) {
                            Some(&new_start) => {
                                let d = new_start as i64 - line.start as i64;
                                if delta.is_some_and(|x| x != d) {
                                    preserved = false;
                                    break;
                                }
                                delta = Some(d);
                            }
                            None => {
                                preserved = false;
                                break;
                            }
                        }
                    }
                    if let (true, Some(d)) = (preserved, delta) {
                        let s = (m.local_start as i64 + d) as u32;
                        let e = (m.local_end as i64 + d) as u32;
                        mapped.insert((s, e, m.label_index, m.surface_hash), m.id);
                    }
                }
            }
        }
        let mut list = Vec::with_capacity(payload.mentions.len());
        for m in payload.mentions.iter() {
            let surface = surface_hash(&rev.source[region.start + m.char_start as usize..region.start + m.char_end as usize]);
            let key = (m.char_start, m.char_end, m.label_index, surface);
            let id = match mapped.get(&key) {
                Some(old) if !carried_mentions.contains(old) => *old,
                _ => mention_birth(&document, &regions[j].id, revision_index, m.char_start, m.char_end, m.label_index),
            };
            if !carried_mentions.insert(id) {
                report.duplicate_ids += 1;
            }
            list.push(MentionRecord {
                id,
                region_id: regions[j].id,
                local_start: m.char_start,
                local_end: m.char_end,
                label_index: m.label_index,
                surface_hash: surface,
            });
        }
        mentions.push(list);
    }
    let old_mention_ids: HashSet<Id> = prev.mentions.iter().flatten().map(|m| m.id).collect();
    for (j, list) in mentions.iter().enumerate() {
        let exact = matches!(report.per_region[j], RegionLink::Exact { .. });
        for m in list {
            let carried = old_mention_ids.contains(&m.id);
            if carried {
                report.mention_ids_carried += 1;
            } else {
                report.mention_ids_born += 1;
            }
            if exact {
                report.mentions_in_exact_regions += 1;
                report.mentions_carried_in_exact_regions += usize::from(carried);
            }
        }
    }
    report.mentions_after = mentions.iter().map(Vec::len).sum();
    let new_ids: HashSet<Id> = mentions.iter().flatten().map(|m| m.id).collect();
    report.mention_ids_retired = old_mention_ids.difference(&new_ids).count();
    let region_ids: HashSet<Id> = regions.iter().map(|r| r.id).collect();
    report.duplicate_ids += regions.len() - region_ids.len();

    let state = IdentityState {
        document,
        revision_index,
        revision_id: revision_id(&document, Some(&prev.revision_id), &rev.source_sha256),
        regions,
        mentions,
    };
    (state, report)
}
