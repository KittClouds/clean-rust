use std::collections::{BTreeMap, BTreeSet};

use dragonfly_lev_chrysalis::{
    ApproximateDictionary, Limits, MAX_KEY_BYTES as DF_MAX_KEY_BYTES, Policy, Query as DfQuery,
    Radius, Status as DfStatus,
};
use foundry_contract::Digest;
use foundry_syntax::{LanguageId, SymbolKind};
use fst::Automaton;
use fst::automaton::Str;
use incremental_fst::IncrementalFstMap;
use serde::{Deserialize, Serialize};

/// Stays strictly within Chrysalis's 200,000-key qualification cap per shard.
pub const SHARD_MAX_KEYS: usize = 180_000;
pub const MAX_KEY_BYTES: usize = DF_MAX_KEY_BYTES;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SymbolPosting {
    pub doc_id: u32,
    pub worktree_idx: u16,
    pub language: LanguageId,
    pub kind: SymbolKind,
    pub flags: u16,
    pub start_byte: u32,
    pub end_byte: u32,
    pub signature_end: u32,
    pub content_blake3: Digest,
    pub symbol_name: String,
    pub qualified_name: String,
    pub file_path: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub enum ChrysalisMatchKind {
    ExactQualified = 1,
    ExactName = 2,
    CaseNormalized = 3,
    Prefix = 4,
    Approximate = 5,
}

#[derive(Clone, Debug)]
pub struct DirectoryHit {
    pub posting_idx: u32,
    pub matched_key: String,
    pub match_kind: ChrysalisMatchKind,
    pub edit_distance: u8,
    pub score: f64,
}

#[derive(Clone, Debug)]
pub struct ApproximateSearchMeta {
    pub complete: bool,
    pub truncated_reason: Option<String>,
}

struct Shard {
    exact_map: IncrementalFstMap,
    approx_dict: ApproximateDictionary,
}

pub struct SymbolDirectory {
    shards: Vec<Shard>,
    postings: Vec<SymbolPosting>,
    /// Exact qualified/raw keys sorted monotonically? No, stored as slice `(offset << 32) | len` into `posting_refs`.
    posting_refs: Vec<u32>,
    total_unique_keys: usize,
}

#[inline]
fn pack_slice(offset: u32, len: u32) -> u64 {
    ((offset as u64) << 32) | (len as u64)
}

#[inline]
fn unpack_slice(val: u64) -> (usize, usize) {
    ((val >> 32) as usize, (val & 0xFFFF_FFFF) as usize)
}

/// Splits camelCase/PascalCase into snake_case (`FastBoundaryEngine` -> `fast_boundary_engine`).
pub fn to_snake_case(ident: &str) -> String {
    let mut out = String::with_capacity(ident.len() + 6);
    let chars: Vec<char> = ident.chars().collect();
    for (i, &c) in chars.iter().enumerate() {
        if c.is_uppercase() {
            let prev_lower = i > 0 && (chars[i - 1].is_lowercase() || chars[i - 1].is_ascii_digit());
            let next_lower = i + 1 < chars.len() && chars[i + 1].is_lowercase();
            let prev_upper = i > 0 && chars[i - 1].is_uppercase();
            if i > 0 && (prev_lower || (prev_upper && next_lower)) && !out.ends_with('_') {
                out.push('_');
            }
            for lc in c.to_lowercase() {
                out.push(lc);
            }
        } else {
            out.push(c);
        }
    }
    out
}

/// Emits exact, normalized, snake-split, and qualified Chrysalis lookup keys bounded cleanly to 256 bytes.
pub fn generate_symbol_keys(symbol_name: &str, qualified_name: &str) -> Vec<(String, ChrysalisMatchKind)> {
    let mut out = Vec::new();
    let mut push_bounded = |k: String, mk: ChrysalisMatchKind| {
        if !k.is_empty() && k.len() <= MAX_KEY_BYTES {
            out.push((k, mk));
        }
    };
    push_bounded(qualified_name.to_owned(), ChrysalisMatchKind::ExactQualified);
    if symbol_name != qualified_name {
        push_bounded(symbol_name.to_owned(), ChrysalisMatchKind::ExactName);
    }
    let low_sym = symbol_name.to_ascii_lowercase();
    if low_sym != symbol_name {
        push_bounded(low_sym.clone(), ChrysalisMatchKind::CaseNormalized);
    }
    let low_qual = qualified_name.to_ascii_lowercase();
    if low_qual != qualified_name && low_qual != low_sym {
        push_bounded(low_qual, ChrysalisMatchKind::CaseNormalized);
    }
    let snake = to_snake_case(symbol_name);
    if snake != low_sym && snake != symbol_name {
        push_bounded(snake, ChrysalisMatchKind::CaseNormalized);
    }
    let stripped: String = low_sym.chars().filter(|c| c.is_ascii_alphanumeric()).collect();
    if stripped != low_sym && stripped.len() >= 3 {
        push_bounded(stripped, ChrysalisMatchKind::CaseNormalized);
    }
    out
}

impl SymbolDirectory {
    pub fn build(postings: Vec<SymbolPosting>) -> Result<Self, String> {
        // Group posting indices by key in BTreeMap so keys are strictly sorted & shardable.
        let mut inverted: BTreeMap<String, Vec<u32>> = BTreeMap::new();
        for (pidx, p) in postings.iter().enumerate() {
            let mut per_sym_seen = BTreeSet::new();
            for (k, _) in generate_symbol_keys(&p.symbol_name, &p.qualified_name) {
                if per_sym_seen.insert(k.clone()) {
                    inverted.entry(k).or_default().push(pidx as u32);
                }
            }
        }

        let total_unique_keys = inverted.len();
        let mut posting_refs = Vec::with_capacity(inverted.values().map(Vec::len).sum());
        let mut kv_pairs: Vec<(String, u64)> = Vec::with_capacity(total_unique_keys);
        for (k, list) in inverted {
            let off = posting_refs.len() as u32;
            let len = list.len() as u32;
            posting_refs.extend_from_slice(&list);
            kv_pairs.push((k, pack_slice(off, len)));
        }

        let mut shards = Vec::with_capacity(kv_pairs.len().div_ceil(SHARD_MAX_KEYS).max(1));
        for chunk in kv_pairs.chunks(SHARD_MAX_KEYS) {
            let exact_map = IncrementalFstMap::new(None).map_err(|e| e.to_string())?;
            for sub in chunk.chunks(16_384) {
                exact_map
                    .bulk_insert(sub.iter().map(|(k, v)| (k.as_bytes(), *v)))
                    .map_err(|e| e.to_string())?;
                exact_map
                    .finish_bulk_operations_and_rebuild_if_needed()
                    .map_err(|e| e.to_string())?;
            }
            exact_map.force_rebuild().map_err(|e| e.to_string())?;

            let approx_dict = ApproximateDictionary::new().map_err(|e| e.to_string())?;
            approx_dict
                .insert_all(chunk.iter().map(|(k, v)| (k.as_str(), *v)))
                .map_err(|e| e.to_string())?;
            approx_dict.force_rebuild().map_err(|e| e.to_string())?;

            shards.push(Shard {
                exact_map,
                approx_dict,
            });
        }
        if shards.is_empty() {
            shards.push(Shard {
                exact_map: IncrementalFstMap::new(None).map_err(|e| e.to_string())?,
                approx_dict: ApproximateDictionary::new().map_err(|e| e.to_string())?,
            });
        }

        Ok(Self {
            shards,
            postings,
            posting_refs,
            total_unique_keys,
        })
    }

    pub fn shard_count(&self) -> usize {
        self.shards.len()
    }

    pub fn total_unique_keys(&self) -> usize {
        self.total_unique_keys
    }

    pub fn postings(&self) -> &[SymbolPosting] {
        &self.postings
    }

    /// Exact and normalized lookup across all Chrysalis FST shards (O(shards * key_len)).
    pub fn lookup_exact_or_normalized(&self, query: &str, limit: usize) -> Vec<DirectoryHit> {
        let q_trim = query.trim();
        if q_trim.is_empty() || q_trim.len() > MAX_KEY_BYTES {
            return Vec::new();
        }
        let mut candidates: Vec<(String, ChrysalisMatchKind, f64)> = vec![
            (q_trim.to_owned(), ChrysalisMatchKind::ExactName, 1.0),
        ];
        let low = q_trim.to_ascii_lowercase();
        if low != q_trim {
            candidates.push((low.clone(), ChrysalisMatchKind::CaseNormalized, 0.92));
        }
        let snake = to_snake_case(q_trim);
        if snake != low && snake != q_trim {
            candidates.push((snake, ChrysalisMatchKind::CaseNormalized, 0.90));
        }
        let stripped: String = low.chars().filter(|c| c.is_ascii_alphanumeric()).collect();
        if stripped != low && stripped.len() >= 3 {
            candidates.push((stripped, ChrysalisMatchKind::CaseNormalized, 0.85));
        }

        let mut seen_postings = BTreeSet::new();
        let mut out = Vec::new();
        for (k, kind, base_score) in candidates {
            if k.len() > MAX_KEY_BYTES {
                continue;
            }
            for shard in &self.shards {
                if let Ok(Some(packed)) = shard.exact_map.get(k.as_bytes()) {
                    let (off, len) = unpack_slice(packed);
                    for &pidx in &self.posting_refs[off..off + len] {
                        if seen_postings.insert(pidx) {
                            let post = &self.postings[pidx as usize];
                            let mk = if post.qualified_name == q_trim {
                                ChrysalisMatchKind::ExactQualified
                            } else if post.symbol_name == q_trim {
                                ChrysalisMatchKind::ExactName
                            } else {
                                kind
                            };
                            let bonus = if matches!(mk, ChrysalisMatchKind::ExactQualified | ChrysalisMatchKind::ExactName) {
                                1.0
                            } else {
                                base_score
                            };
                            out.push(DirectoryHit {
                                posting_idx: pidx,
                                matched_key: k.clone(),
                                match_kind: mk,
                                edit_distance: 0,
                                score: bonus,
                            });
                            if out.len() >= limit {
                                return out;
                            }
                        }
                    }
                }
            }
        }
        out
    }

    /// Bounded FST prefix completion via `incremental-fst` automaton search.
    pub fn complete_prefix(&self, prefix: &str, limit: usize) -> Vec<DirectoryHit> {
        let p = prefix.trim();
        if p.len() < 2 || p.len() > MAX_KEY_BYTES {
            return Vec::new();
        }
        let mut out = Vec::new();
        let mut seen = BTreeSet::new();
        let aut = Str::new(p).starts_with();
        for shard in &self.shards {
            if let Ok(matches) = shard.exact_map.search(aut.clone()) {
                for (key_bytes, packed) in matches {
                    let key_str = String::from_utf8_lossy(&key_bytes).into_owned();
                    let (off, len) = unpack_slice(packed);
                    for &pidx in &self.posting_refs[off..off + len] {
                        if seen.insert(pidx) {
                            out.push(DirectoryHit {
                                posting_idx: pidx,
                                matched_key: key_str.clone(),
                                match_kind: ChrysalisMatchKind::Prefix,
                                edit_distance: 0,
                                score: 0.75 / (1.0 + (key_str.len().saturating_sub(p.len()) as f64) * 0.04),
                            });
                            if out.len() >= limit {
                                return out;
                            }
                        }
                    }
                }
            }
        }
        out
    }

    /// Bounded Dragonfly OSA/Levenshtein approximate identifier retrieval over Chrysalis shards.
    pub fn search_approximate(
        &self,
        query: &str,
        max_radius: u8,
        limit: usize,
    ) -> Result<(Vec<DirectoryHit>, ApproximateSearchMeta), String> {
        let q = query.trim();
        if q.chars().count() < 3 || q.chars().count() > 32 {
            return Ok((
                Vec::new(),
                ApproximateSearchMeta {
                    complete: true,
                    truncated_reason: None,
                },
            ));
        }
        let radius = match max_radius {
            0 => Radius::ZERO,
            1 => Radius::ONE,
            _ => Radius::TWO,
        };
        let mut complete = true;
        let mut truncated_reason = None;
        let mut seen = BTreeSet::new();
        let mut out = Vec::new();

        for q_variant in [q.to_owned(), q.to_ascii_lowercase()] {
            if q_variant.chars().count() > 32 {
                continue;
            }
            for shard in &self.shards {
                let ans = shard
                    .approx_dict
                    .search(
                        DfQuery {
                            text: &q_variant,
                            policy: Policy::Osa,
                            radius,
                        },
                        Limits::ENVELOPE,
                    )
                    .map_err(|e| format!("{e:?}"))?;
                if let DfStatus::Incomplete(reason) = ans.status {
                    complete = false;
                    truncated_reason = Some(format!("{reason:?}"));
                }
                for m in ans.matches {
                    let (off, len) = unpack_slice(m.value);
                    for &pidx in &self.posting_refs[off..off + len] {
                        if seen.insert(pidx) {
                            out.push(DirectoryHit {
                                posting_idx: pidx,
                                matched_key: m.key.clone(),
                                match_kind: ChrysalisMatchKind::Approximate,
                                edit_distance: m.distance,
                                score: 1.0 / (1.0 + (m.distance as f64)),
                            });
                        }
                    }
                }
            }
        }
        out.sort_by(|a, b| {
            a.edit_distance
                .cmp(&b.edit_distance)
                .then_with(|| b.score.total_cmp(&a.score))
        });
        out.truncate(limit.max(1));
        Ok((
            out,
            ApproximateSearchMeta {
                complete,
                truncated_reason,
            },
        ))
    }
}
