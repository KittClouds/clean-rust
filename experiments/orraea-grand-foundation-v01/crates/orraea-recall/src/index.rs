use std::time::{SystemTime, UNIX_EPOCH};

use orraea_foundation::{
    AccessTier, ContextualEntryInput, Database, DatabaseMemoryExt, DatabaseRepresentationExt,
    EligibleContextQuery, Family, FamilyData, Lifecycle, NumericalVectorInput, RecordEnvelope,
    RecordKey, RecordMutation, RecordRef, RepresentationGeneration, RepresentationKind,
    RepresentationStatus, RequestActor, ResolutionKind, StoredRecord, TypedChangeSet,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::backend::BackendRegistry;
use crate::contract::RecallError;
use crate::plug::{PlugConnection, encode_f32_le, quantize_tq4};

pub fn vector_cache_key(
    space_id_hex: &str,
    configuration_sha256: &str,
    dimension: u32,
    text: &str,
) -> String {
    let mut h = Sha256::new();
    h.update(space_id_hex.as_bytes());
    h.update(b"\0");
    h.update(configuration_sha256.as_bytes());
    h.update(b"\0");
    h.update(dimension.to_le_bytes());
    h.update(b"\0");
    h.update(text.as_bytes());
    hex(&h.finalize())
}

#[derive(Clone, Debug)]
pub struct IndexBuildStats {
    pub lexical_generation_id: String,
    pub numerical_generation_id: Option<String>,
    pub source_count: usize,
    pub contextual_entries: usize,
    pub numerical_entries: usize,
    pub lexical_bytes: u64,
    pub numerical_bytes: u64,
}

pub fn build_domain_representations(
    db: &mut Database,
    actor: &RequestActor,
    generation_suffix: &str,
    plug: Option<&mut PlugConnection>,
    store_exact_f32_slab: bool,
) -> Result<IndexBuildStats, RecallError> {
    build_domain_representations_with_cache(
        db,
        actor,
        generation_suffix,
        plug,
        store_exact_f32_slab,
        None,
    )
}

/// Rebuilds multi-resolution derived contextual index AND (optionally) 4-bit + exact numerical
/// vector index via The Plug, optionally reusing cached session/document vectors keyed by
/// input SHA-256 across isolated domains within the same campaign.
pub fn build_domain_representations_with_cache(
    db: &mut Database,
    actor: &RequestActor,
    generation_suffix: &str,
    mut plug: Option<&mut PlugConnection>,
    store_exact_f32_slab: bool,
    mut vector_cache: Option<&mut hashbrown::HashMap<String, Vec<f32>>>,
) -> Result<IndexBuildStats, RecallError> {
    let domain_id = actor.domain_id.clone();
    let summaries = db.list_records(actor, &domain_id, None, None, 10_000)?;
    let now_ms = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0);

    let mut ctx_entries = Vec::new();
    let mut num_candidates: Vec<(String, orraea_foundation::RecordKey, String, ResolutionKind, u64, u64, String)> = Vec::new();

    for sum in &summaries {
        let revs = db
            .history(actor, &sum.key)
            .unwrap_or_else(|_| vec![sum.revision_id.clone()]);
        for rev_id in revs {
            let is_current = rev_id == sum.revision_id;
            let rref = RecordRef {
                key: sum.key.clone(),
                revision_id: rev_id,
            };
            let Ok(rec) = db.read_record(actor, &rref) else {
                continue;
            };
        let rels = db
            .list_all_memory_relations_from(actor, &rref)
            .unwrap_or_default()
            .into_iter()
            .map(|(_, kind, to, _)| format!("{kind}:{}", to.key.local_id))
            .collect::<Vec<_>>();
        let tmin = rec
            .temporal_coordinates
            .iter()
            .filter_map(|t| t.lower_bound)
            .min();
        let tmax = rec
            .temporal_coordinates
            .iter()
            .filter_map(|t| t.upper_bound)
            .max();
        let (project_id, campaign_id, session_id, speaker_id, epistemic_layer, holder_id, disclosure_ordinal, entities) =
            extract_context_fields(&rec);

        let text = String::from_utf8_lossy(&rec.payload).into_owned();

        // Primary record-level contextual entry
        let root_ctx = make_contextual_prefix(
            &rec,
            project_id.as_deref(),
            campaign_id.as_deref(),
            session_id.as_deref(),
            speaker_id.as_deref(),
            &entities,
            &rels,
        );
        let root_id = format!("ctx:{generation_suffix}:{}::{}::root", rec.key.local_id, rec.revision_id);
        let root_res = default_resolution_for_family(rec.envelope.family_data.family());
        ctx_entries.push(ContextualEntryInput {
            entry_id: root_id.clone(),
            key: rec.key.clone(),
            revision_id: rec.revision_id.clone(),
            resolution: root_res,
            byte_start: 0,
            byte_end: rec.payload.len() as u64,
            title: rec.envelope.title.clone(),
            project_id: project_id.clone(),
            campaign_id: campaign_id.clone(),
            chapter_or_section: None,
            session_id: session_id.clone(),
            speaker_id: speaker_id.clone(),
            branch_id: rec.envelope.branch_id.clone(),
            epistemic_layer: epistemic_layer.clone(),
            holder_id: holder_id.clone(),
            disclosure_ordinal,
            family: rec.envelope.family_data.family(),
            lifecycle: rec.envelope.lifecycle,
            access_tier: rec.envelope.access_tier,
            owner_principal_id: rec.envelope.owner_principal_id.clone(),
            temporal_min: tmin,
            temporal_max: tmax,
            entities: entities.clone(),
            relationships: rels.clone(),
            contextual_keys_text: root_ctx.clone(),
            body_text: text.clone(),
            content_sha256: rec.payload_digest.clone(),
        });

        if is_current
            && !text.trim().is_empty()
            && !matches!(
                rec.envelope.family_data.family(),
                Family::Governance | Family::Custodial
            )
        {
            let embed_input = format!("{root_ctx}\n{text}");
            num_candidates.push((
                format!("vec:{generation_suffix}:{}::{}::root", rec.key.local_id, rec.revision_id),
                rec.key.clone(),
                rec.revision_id.clone(),
                root_res,
                0,
                rec.payload.len() as u64,
                embed_input,
            ));
        }

        // Paragraph / message resolution slicing for multi-paragraph documents/sessions
        let mut cursor = 0usize;
        for (p_idx, para) in text.split("\n\n").enumerate() {
            let trimmed = para.trim();
            if trimmed.len() >= 24 && text.len() > para.len() + 2 {
                let start = text[cursor..].find(para).map(|o| cursor + o).unwrap_or(cursor);
                let end = start + para.len();
                let para_digest = hex(&Sha256::digest(para.as_bytes()));
                ctx_entries.push(ContextualEntryInput {
                    entry_id: format!("ctx:{generation_suffix}:{}::{}::p{p_idx}", rec.key.local_id, rec.revision_id),
                    key: rec.key.clone(),
                    revision_id: rec.revision_id.clone(),
                    resolution: ResolutionKind::ParagraphMessage,
                    byte_start: start as u64,
                    byte_end: end as u64,
                    title: rec.envelope.title.clone(),
                    project_id: project_id.clone(),
                    campaign_id: campaign_id.clone(),
                    chapter_or_section: Some(format!("p{p_idx}")),
                    session_id: session_id.clone(),
                    speaker_id: speaker_id.clone(),
                    branch_id: rec.envelope.branch_id.clone(),
                    epistemic_layer: epistemic_layer.clone(),
                    holder_id: holder_id.clone(),
                    disclosure_ordinal,
                    family: rec.envelope.family_data.family(),
                    lifecycle: rec.envelope.lifecycle,
                    access_tier: rec.envelope.access_tier,
                    owner_principal_id: rec.envelope.owner_principal_id.clone(),
                    temporal_min: tmin,
                    temporal_max: tmax,
                    entities: entities.clone(),
                    relationships: rels.clone(),
                    contextual_keys_text: root_ctx.clone(),
                    body_text: trimmed.to_owned(),
                    content_sha256: para_digest,
                });
            }
            cursor = cursor.saturating_add(para.len() + 2).min(text.len());
        }
        }
    }

    let lex_gen_id = format!("lex:{domain_id}:{generation_suffix}");
    let lex_bytes = ctx_entries
        .iter()
        .map(|e| (e.contextual_keys_text.len() + e.body_text.len()) as u64)
        .sum::<u64>();
    let lex_gen = RepresentationGeneration {
        generation_id: lex_gen_id.clone(),
        domain_id: domain_id.clone(),
        producer_id: "orraea-recall/contextual-bm25f-v1".into(),
        kind: RepresentationKind::LexicalContext,
        configuration_digest: hex(&Sha256::digest(b"contextual-bm25f-v1")),
        model_identity_json: "{}".into(),
        status: RepresentationStatus::Active,
        source_count: summaries.len(),
        entry_count: ctx_entries.len(),
        byte_size: lex_bytes,
        failure_reason: None,
        created_commit_id: format!("c-idx-{lex_gen_id}"),
        last_verified_unix_ms: now_ms,
    };
    db.publish_contextual_generation(actor, &lex_gen, &ctx_entries, true)?;

    let mut num_gen_id = None;
    let mut num_count = 0usize;
    let mut num_bytes = 0u64;
    if let Some(ref mut p) = plug
        && !num_candidates.is_empty()
    {
        if BackendRegistry::default_registry().is_rejected_producer(&p.passport.producer_id) {
            return Err(RecallError::Plug(format!(
                "refused rejected numerical producer '{}'",
                p.passport.producer_id
            )));
        }
        let mut vectors: Vec<Option<Vec<f32>>> = vec![None; num_candidates.len()];
        let mut misses: Vec<(usize, String, &str)> = Vec::new();
        for (idx, meta) in num_candidates.iter().enumerate() {
            let input_hash = vector_cache_key(
                &p.space_id_hex,
                &p.passport.configuration_sha256,
                p.passport.dimension,
                &meta.6,
            );
            if let Some(cached) = vector_cache.as_deref().and_then(|c| c.get(&input_hash)) {
                vectors[idx] = Some(cached.clone());
            } else {
                misses.push((idx, input_hash, meta.6.as_str()));
            }
        }
        if !misses.is_empty() {
            let miss_texts: Vec<&str> = misses.iter().map(|m| m.2).collect();
            let embedded = p.embed_documents(&miss_texts)?;
            for ((idx, input_hash, _), vec) in misses.into_iter().zip(embedded) {
                if let Some(cache) = vector_cache.as_deref_mut() {
                    cache.insert(input_hash, vec.clone());
                }
                vectors[idx] = Some(vec);
            }
        }
        let mut num_entries = Vec::with_capacity(num_candidates.len());
        let gid = format!("num:{domain_id}:{generation_suffix}");
        for (meta, opt_vec) in num_candidates.into_iter().zip(vectors) {
            let vec = opt_vec.ok_or_else(|| RecallError::Plug("missing embedded vector".into()))?;
            let (codes, scale) = quantize_tq4(&vec);
            let exact = store_exact_f32_slab.then(|| encode_f32_le(&vec));
            num_bytes += codes.len() as u64 + exact.as_ref().map_or(0, |b| b.len() as u64);
            num_entries.push(NumericalVectorInput {
                entry_id: meta.0,
                key: meta.1,
                revision_id: meta.2,
                resolution: meta.3,
                byte_start: meta.4,
                byte_end: meta.5,
                space_id: p.space_id_hex.clone(),
                model_id: p.passport.producer_id.clone(),
                role: "document".into(),
                dimension: p.passport.dimension,
                bits_per_coord: 4,
                normalized: matches!(p.passport.normalization.as_str(), "l2" | "unit_l2"),
                metric: p.passport.metric.clone(),
                tq4_codes: codes,
                tq4_scale: scale,
                exact_f32: exact,
            });
        }
        num_count = num_entries.len();
        let num_gen = RepresentationGeneration {
            generation_id: gid.clone(),
            domain_id: domain_id.clone(),
            producer_id: format!("orraea-recall/plug-tq4-v1|{}", p.passport.producer_id),
            kind: RepresentationKind::NumericalTq4,
            configuration_digest: p.passport.configuration_sha256.clone(),
            model_identity_json: p.passport_json.clone(),
            status: RepresentationStatus::Active,
            source_count: summaries.len(),
            entry_count: num_count,
            byte_size: num_bytes,
            failure_reason: None,
            created_commit_id: format!("c-idx-{gid}"),
            last_verified_unix_ms: now_ms,
        };
        db.publish_numerical_generation(actor, &num_gen, &num_entries, true)?;
        num_gen_id = Some(gid);
    }

    Ok(IndexBuildStats {
        lexical_generation_id: lex_gen_id,
        numerical_generation_id: num_gen_id,
        source_count: summaries.len(),
        contextual_entries: ctx_entries.len(),
        numerical_entries: num_count,
        lexical_bytes: lex_bytes,
        numerical_bytes: num_bytes,
    })
}

fn default_resolution_for_family(f: Family) -> ResolutionKind {
    match f {
        Family::Source => ResolutionKind::Session,
        Family::Observation => ResolutionKind::SentenceObservation,
        Family::Identity => ResolutionKind::Occurrence,
        Family::Evidential => ResolutionKind::Relationship,
        _ => ResolutionKind::Record,
    }
}

#[allow(clippy::type_complexity)]
fn extract_context_fields(
    rec: &StoredRecord,
) -> (
    Option<String>,
    Option<String>,
    Option<String>,
    Option<String>,
    Option<String>,
    Option<String>,
    Option<u64>,
    Vec<String>,
) {
    match &rec.envelope.family_data {
        FamilyData::Scientific {
            program_id,
            campaign_id,
            ..
        } => (
            program_id.clone(),
            campaign_id.clone(),
            None,
            None,
            None,
            None,
            None,
            vec![],
        ),
        FamilyData::Collaborative { author_id, .. } => (
            None,
            None,
            None,
            Some(author_id.clone()),
            None,
            None,
            None,
            vec![],
        ),
        FamilyData::Narrative {
            epistemic_layer,
            holder_id,
            disclosure_chapter,
            world_id,
            ..
        } => (
            Some(world_id.clone()),
            None,
            None,
            holder_id.clone(),
            Some(epistemic_layer.clone()),
            holder_id.clone(),
            *disclosure_chapter,
            holder_id.iter().cloned().collect(),
        ),
        FamilyData::Epistemic {
            layer,
            holder,
            disclosure_ordinal,
            ..
        } => (
            None,
            None,
            None,
            holder.clone(),
            Some(layer.clone()),
            holder.clone(),
            *disclosure_ordinal,
            vec![],
        ),
        FamilyData::Identity {
            canonical_label,
            aliases,
            ..
        } => {
            let mut e = vec![canonical_label.clone()];
            e.extend(aliases.iter().cloned());
            (None, None, None, None, None, None, None, e)
        }
        FamilyData::Continuity {
            project_id,
            curator_principal_id,
            session_id,
            ..
        } => (
            Some(project_id.clone()),
            None,
            session_id.clone(),
            Some(curator_principal_id.clone()),
            None,
            None,
            None,
            vec![],
        ),
        _ => (None, None, None, None, None, None, None, vec![]),
    }
}

fn make_contextual_prefix(
    rec: &StoredRecord,
    project: Option<&str>,
    campaign: Option<&str>,
    session: Option<&str>,
    speaker: Option<&str>,
    entities: &[String],
    rels: &[String],
) -> String {
    let mut parts = vec![
        rec.envelope.title.clone(),
        rec.key.local_id.clone(),
        rec.envelope.family_data.family().as_str().to_owned(),
    ];
    if let Some(p) = project {
        parts.push(p.to_owned());
    }
    if let Some(c) = campaign {
        parts.push(c.to_owned());
    }
    if let Some(s) = session {
        parts.push(s.to_owned());
    }
    if let Some(sp) = speaker {
        parts.push(sp.to_owned());
    }
    if let Some(b) = &rec.envelope.branch_id {
        parts.push(b.clone());
    }
    parts.extend_from_slice(entities);
    parts.extend_from_slice(rels);
    parts.join(" | ")
}

fn hex(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        use std::fmt::Write;
        let _ = write!(out, "{b:02x}");
    }
    out
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChapterChunk {
    pub ordinal: usize,
    pub chapter_or_section: Option<String>,
    pub byte_start: u64,
    pub byte_end: u64,
    pub content_sha256: String,
    pub text: String,
}

/// Deterministically segments Markdown/prose chapters into UTF-8 byte-exact sub-document regions.
pub fn chunk_chapter_regions(
    text: &str,
    max_chunk_chars: usize,
    overlap_chars: usize,
) -> Vec<ChapterChunk> {
    if text.trim().is_empty() {
        return Vec::new();
    }
    let target = max_chunk_chars.max(200);
    let overlap = overlap_chars.min(target / 3);

    // Build paragraph / heading segments with exact UTF-8 byte bounds.
    let mut segments: Vec<(usize, usize, Option<String>)> = Vec::new();
    let mut active_heading: Option<String> = None;
    let mut seg_start = 0usize;
    let bytes = text.as_bytes();
    let mut i = 0usize;
    while i < bytes.len() {
        if bytes[i] == b'\n' && i + 1 < bytes.len() && bytes[i + 1] == b'\n' {
            let slice = &text[seg_start..i];
            if !slice.trim().is_empty() {
                let heading = extract_heading(slice).or_else(|| active_heading.clone());
                if let Some(h) = extract_heading(slice) {
                    active_heading = Some(h);
                }
                segments.push((seg_start, i, heading));
            }
            while i < bytes.len() && bytes[i] == b'\n' {
                i += 1;
            }
            seg_start = i;
            continue;
        }
        i += 1;
    }
    if seg_start < text.len() && !text[seg_start..].trim().is_empty() {
        let slice = &text[seg_start..];
        let heading = extract_heading(slice).or_else(|| active_heading.clone());
        segments.push((seg_start, text.len(), heading));
    }

    let mut chunks = Vec::new();
    let mut ord = 0usize;
    let mut idx = 0usize;
    while idx < segments.len() {
        let chunk_start = segments[idx].0;
        let mut chunk_end = segments[idx].1;
        let chunk_heading = segments[idx].2.clone();
        let mut next_idx = idx + 1;

        while next_idx < segments.len() {
            let candidate_end = segments[next_idx].1;
            let next_starts_heading = extract_heading(&text[segments[next_idx].0..segments[next_idx].1]).is_some();
            if candidate_end - chunk_start > target || next_starts_heading {
                break;
            }
            chunk_end = candidate_end;
            next_idx += 1;
        }

        if chunk_end - chunk_start <= target {
            let sub = &text[chunk_start..chunk_end];
            if !sub.trim().is_empty() {
                chunks.push(ChapterChunk {
                    ordinal: ord,
                    chapter_or_section: chunk_heading,
                    byte_start: chunk_start as u64,
                    byte_end: chunk_end as u64,
                    content_sha256: hex(&Sha256::digest(sub.as_bytes())),
                    text: sub.to_owned(),
                });
                ord += 1;
            }
        } else {
            // Split oversized single block along valid UTF-8 char boundaries with bounded overlap.
            let mut sub_start = chunk_start;
            while sub_start < chunk_end {
                let mut sub_end = (sub_start + target).min(chunk_end);
                while sub_end > sub_start && !text.is_char_boundary(sub_end) {
                    sub_end -= 1;
                }
                if sub_end < chunk_end {
                    let window = &text[sub_start..sub_end];
                    if let Some(ws) = window.rfind(char::is_whitespace)
                        && ws > target / 2
                    {
                        sub_end = sub_start + ws;
                    }
                }
                if sub_end <= sub_start {
                    sub_end = chunk_end;
                }
                let piece = &text[sub_start..sub_end];
                if !piece.trim().is_empty() {
                    chunks.push(ChapterChunk {
                        ordinal: ord,
                        chapter_or_section: chunk_heading.clone(),
                        byte_start: sub_start as u64,
                        byte_end: sub_end as u64,
                        content_sha256: hex(&Sha256::digest(piece.as_bytes())),
                        text: piece.to_owned(),
                    });
                    ord += 1;
                }
                if sub_end >= chunk_end {
                    break;
                }
                let mut next_start = sub_end.saturating_sub(overlap);
                while next_start < sub_end && !text.is_char_boundary(next_start) {
                    next_start += 1;
                }
                if next_start <= sub_start {
                    next_start = sub_end;
                }
                sub_start = next_start;
            }
        }
        idx = next_idx;
    }
    chunks
}

fn extract_heading(s: &str) -> Option<String> {
    let first = s.lines().next()?.trim();
    if first.starts_with('#') {
        Some(first.trim_start_matches('#').trim().to_owned())
    } else {
        None
    }
}

#[derive(Clone, Debug)]
pub struct ChapterDocInput {
    pub local_id: String,
    pub title: String,
    pub chapter_label: Option<String>,
    pub body: String,
    pub access_tier: AccessTier,
    pub owner_principal_id: String,
    pub family_data: FamilyData,
    pub branch_id: Option<String>,
}

#[derive(Clone, Debug)]
pub struct ChapterManuscriptSpec {
    pub generation_suffix: String,
    pub commit_id: String,
    pub managed_prefix: Option<String>,
    pub docs: Vec<ChapterDocInput>,
    pub target_chunk_chars: usize,
    pub overlap_chars: usize,
    pub retire_missing: bool,
    pub store_exact_f32_slab: bool,
    pub simulate_plug_failure_before_commit: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChapterIngestReceipt {
    pub lexical_generation_id: String,
    pub numerical_generation_id: Option<String>,
    pub published_docs: usize,
    pub unchanged_docs: usize,
    pub retired_docs: usize,
    pub total_chunks: usize,
    pub reused_chunks: usize,
    pub embedded_chunks: usize,
    pub rolled_back: bool,
    pub producer_id: Option<String>,
    pub space_id_hex: Option<String>,
    pub configuration_sha256: Option<String>,
    pub lexical_bytes: u64,
    pub numerical_bytes: u64,
}

/// Atomically ingests/updates/retires chapter documents and rebuilds sub-document `ChapterRegion`
/// lexical & CRYSTALLIS/Plug numerical indexes, reusing persisted TQ4/exact vectors for unchanged chunks
/// across process restarts and rolling back cleanly (preserving prior active generation) on failure.
pub fn ingest_chapter_manuscript(
    db: &mut Database,
    actor: &RequestActor,
    spec: &ChapterManuscriptSpec,
    mut plug: Option<&mut PlugConnection>,
    mut vector_cache: Option<&mut hashbrown::HashMap<String, Vec<f32>>>,
) -> Result<ChapterIngestReceipt, RecallError> {
    if let Some(ref p) = plug
        && BackendRegistry::default_registry().is_rejected_producer(&p.passport.producer_id)
    {
        return Err(RecallError::Plug(format!(
            "refused rejected numerical producer '{}'",
            p.passport.producer_id
        )));
    }

    let domain_id = actor.domain_id.clone();
    let now_ms = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0);

    // 1. Collect persisted active numerical chunks before mutation so unchanged chunks never re-embed even after restart.
    struct ReusedVec {
        tq4_codes: Vec<u8>,
        tq4_scale: f32,
        exact_f32: Option<Vec<u8>>,
    }
    let mut db_reuse: hashbrown::HashMap<(String, String, u32), ReusedVec> = hashbrown::HashMap::new();
    if let Some(ref p) = plug {
        let active_num = db
            .list_representation_generations(actor, &domain_id, Some(RepresentationKind::NumericalTq4))?
            .into_iter()
            .find(|g| g.status == RepresentationStatus::Active);
        let active_lex = db
            .list_representation_generations(actor, &domain_id, Some(RepresentationKind::LexicalContext))?
            .into_iter()
            .find(|g| g.status == RepresentationStatus::Active);
        if let (Some(ng), Some(lg)) = (active_num, active_lex) {
            let eq_num = EligibleContextQuery {
                domain_id: &domain_id,
                generation_id: Some(&ng.generation_id),
                families: &[],
                branch_id: None,
                include_world_truth: true,
                holder_id: None,
                max_disclosure_ordinal: None,
                allow_non_current: false,
                temporal_min: None,
                temporal_max: None,
                limit: 50_000,
            };
            let eq_lex = EligibleContextQuery {
                generation_id: Some(&lg.generation_id),
                ..eq_num
            };
            let prev_ctx = db.query_eligible_contextual_entries(actor, &eq_lex).unwrap_or_default();
            let prev_num = db
                .query_eligible_numerical_entries(actor, &eq_num, Some(&p.space_id_hex))
                .unwrap_or_default();
            let mut span_sha: hashbrown::HashMap<(String, String, u64, u64), String> = hashbrown::HashMap::new();
            for c in prev_ctx {
                span_sha.insert(
                    (c.key.local_id, c.revision_id, c.byte_start, c.byte_end),
                    c.content_sha256,
                );
            }
            for n in prev_num {
                if let Some(csha) = span_sha.get(&(n.key.local_id.clone(), n.revision_id.clone(), n.byte_start, n.byte_end)) {
                    db_reuse.insert(
                        (n.key.local_id, csha.clone(), n.dimension),
                        ReusedVec {
                            tq4_codes: n.tq4_codes,
                            tq4_scale: n.tq4_scale,
                            exact_f32: n.exact_f32,
                        },
                    );
                }
            }
        }
    }

    // 2. Compute BC1 document diffs atomically.
    let existing = db.list_records(actor, &domain_id, None, None, 10_000)?;
    let mut by_local: hashbrown::HashMap<String, &orraea_foundation::RecordSummary> =
        hashbrown::HashMap::new();
    for s in &existing {
        by_local.insert(s.key.local_id.clone(), s);
    }

    let mut mutations = Vec::new();
    let mut published_docs = 0usize;
    let mut unchanged_docs = 0usize;
    let mut retired_docs = 0usize;
    let mut desired_ids = std::collections::BTreeSet::new();

    for (idx, d) in spec.docs.iter().enumerate() {
        desired_ids.insert(d.local_id.clone());
        let payload = d.body.as_bytes().to_vec();
        let digest = hex(&Sha256::digest(&payload));
        if let Some(prev) = by_local.get(&d.local_id)
            && let Ok(cur_rec) = db.read_record(
                actor,
                &RecordRef {
                    key: prev.key.clone(),
                    revision_id: prev.revision_id.clone(),
                },
            )
            && cur_rec.payload_digest == digest
            && cur_rec.envelope.title == d.title
            && cur_rec.envelope.lifecycle == Lifecycle::Proposed
            && cur_rec.envelope.access_tier == d.access_tier
        {
            unchanged_docs += 1;
            continue;
        }
        published_docs += 1;
        let expected_rev = by_local.get(&d.local_id).map(|s| s.revision_id.clone());
        mutations.push(RecordMutation {
            key: RecordKey::new(&domain_id, &d.local_id),
            revision_id: format!("rev-{}-{}-{}", spec.generation_suffix, idx, &digest[..10]),
            expected_current_revision_id: expected_rev,
            format_id: "text/markdown".into(),
            schema_id: "orraea/chapter-v1".into(),
            payload,
            envelope: RecordEnvelope {
                schema_version: 1,
                lifecycle: Lifecycle::Proposed,
                access_tier: d.access_tier,
                owner_principal_id: d.owner_principal_id.clone(),
                branch_id: d.branch_id.clone(),
                title: d.title.clone(),
                family_data: d.family_data.clone(),
                authority_evidence: None,
                authority_rationale: None,
            },
            source_bindings: vec![],
            temporal_coordinates: vec![],
        });
    }

    if spec.retire_missing {
        for (idx, prev) in existing.iter().enumerate() {
            if let Some(prefix) = &spec.managed_prefix
                && !prev.key.local_id.starts_with(prefix)
            {
                continue;
            }
            if desired_ids.contains(&prev.key.local_id) {
                continue;
            }
            if let Ok(cur_rec) = db.read_record(
                actor,
                &RecordRef {
                    key: prev.key.clone(),
                    revision_id: prev.revision_id.clone(),
                },
            ) && cur_rec.envelope.lifecycle != Lifecycle::Withdrawn
            {
                retired_docs += 1;
                mutations.push(RecordMutation {
                    key: prev.key.clone(),
                    revision_id: format!("rev-{}-retire-{}", spec.generation_suffix, idx),
                    expected_current_revision_id: Some(prev.revision_id.clone()),
                    format_id: cur_rec.format_id,
                    schema_id: cur_rec.schema_id,
                    payload: cur_rec.payload,
                    envelope: RecordEnvelope {
                        lifecycle: Lifecycle::Withdrawn,
                        authority_rationale: cur_rec.envelope.authority_rationale.or_else(|| {
                            Some("Chapter withdrawn by manuscript lifecycle synchronization".into())
                        }),
                        ..cur_rec.envelope
                    },
                    source_bindings: cur_rec.source_bindings,
                    temporal_coordinates: cur_rec.temporal_coordinates,
                });
            }
        }
    }

    if !mutations.is_empty() {
        db.publish(
            actor,
            &TypedChangeSet {
                commit_id: spec.commit_id.clone(),
                idempotency_key: format!("idem-{}", spec.commit_id),
                records: mutations,
                relations: vec![],
                cross_domain_grants: vec![],
                external_references: vec![],
                legacy_mappings: vec![],
            },
        )?;
    }

    // 3. Build sub-document ChapterRegion entries for all active non-withdrawn current documents.
    let updated_summaries = db.list_records(actor, &domain_id, None, None, 10_000)?;
    let mut ctx_entries = Vec::new();
    struct CandChunk {
        entry_id: String,
        key: RecordKey,
        revision_id: String,
        byte_start: u64,
        byte_end: u64,
        chunk_sha: String,
        embed_input: String,
    }
    let mut num_cands = Vec::new();
    let chapter_label_by_id: hashbrown::HashMap<&str, Option<&str>> = spec
        .docs
        .iter()
        .map(|d| (d.local_id.as_str(), d.chapter_label.as_deref()))
        .collect();

    for s in &updated_summaries {
        let Ok(rec) = db.read_record(
            actor,
            &RecordRef {
                key: s.key.clone(),
                revision_id: s.revision_id.clone(),
            },
        ) else {
            continue;
        };
        if rec.envelope.lifecycle == Lifecycle::Withdrawn {
            continue;
        }
        let text = String::from_utf8_lossy(&rec.payload).into_owned();
        if text.trim().is_empty() {
            continue;
        }
        let (project_id, campaign_id, session_id, speaker_id, epistemic_layer, holder_id, disclosure_ordinal, entities) =
            extract_context_fields(&rec);
        let root_ctx = make_contextual_prefix(
            &rec,
            project_id.as_deref(),
            campaign_id.as_deref(),
            session_id.as_deref(),
            speaker_id.as_deref(),
            &entities,
            &[],
        );
        let chunks = chunk_chapter_regions(&text, spec.target_chunk_chars, spec.overlap_chars);
        let doc_chapter = chapter_label_by_id
            .get(rec.key.local_id.as_str())
            .copied()
            .flatten()
            .map(str::to_owned);

        for ch in chunks {
            let chunk_label = ch.chapter_or_section.clone().or_else(|| doc_chapter.clone());
            let mut ctx_prefix = root_ctx.clone();
            if let Some(lbl) = &chunk_label {
                ctx_prefix.push_str(" | ");
                ctx_prefix.push_str(lbl);
            }
            let embed_input = format!("{ctx_prefix}\n{}", ch.text);
            let input_sha = hex(&Sha256::digest(embed_input.as_bytes()));
            ctx_entries.push(ContextualEntryInput {
                entry_id: format!(
                    "ctx:{}:{}::{}::ch{}",
                    spec.generation_suffix, rec.key.local_id, rec.revision_id, ch.ordinal
                ),
                key: rec.key.clone(),
                revision_id: rec.revision_id.clone(),
                resolution: ResolutionKind::ChapterRegion,
                byte_start: ch.byte_start,
                byte_end: ch.byte_end,
                title: rec.envelope.title.clone(),
                project_id: project_id.clone(),
                campaign_id: campaign_id.clone(),
                chapter_or_section: chunk_label,
                session_id: session_id.clone(),
                speaker_id: speaker_id.clone(),
                branch_id: rec.envelope.branch_id.clone(),
                epistemic_layer: epistemic_layer.clone(),
                holder_id: holder_id.clone(),
                disclosure_ordinal,
                family: rec.envelope.family_data.family(),
                lifecycle: rec.envelope.lifecycle,
                access_tier: rec.envelope.access_tier,
                owner_principal_id: rec.envelope.owner_principal_id.clone(),
                temporal_min: None,
                temporal_max: None,
                entities: entities.clone(),
                relationships: vec![],
                contextual_keys_text: ctx_prefix,
                body_text: ch.text.clone(),
                content_sha256: input_sha.clone(),
            });
            if !matches!(
                rec.envelope.family_data.family(),
                Family::Governance | Family::Custodial
            ) {
                num_cands.push(CandChunk {
                    entry_id: format!(
                        "vec:{}:{}::{}::ch{}",
                        spec.generation_suffix, rec.key.local_id, rec.revision_id, ch.ordinal
                    ),
                    key: rec.key.clone(),
                    revision_id: rec.revision_id.clone(),
                    byte_start: ch.byte_start,
                    byte_end: ch.byte_end,
                    chunk_sha: input_sha,
                    embed_input,
                });
            }
        }
    }

    let lex_gen_id = format!("lex:{domain_id}:{}", spec.generation_suffix);
    let lex_bytes = ctx_entries
        .iter()
        .map(|e| (e.contextual_keys_text.len() + e.body_text.len()) as u64)
        .sum::<u64>();
    let total_chunks = num_cands.len();

    let mut num_gen_id = None;
    let mut reused_chunks = 0usize;
    let mut embedded_chunks = 0usize;
    let mut numerical_bytes = 0u64;
    let mut producer_id = None;
    let mut space_id_hex = None;
    let mut configuration_sha256 = None;

    if let Some(ref mut p) = plug {
        producer_id = Some(p.passport.producer_id.clone());
        space_id_hex = Some(p.space_id_hex.clone());
        configuration_sha256 = Some(p.passport.configuration_sha256.clone());

        let mut resolved: Vec<Option<ReusedVec>> = Vec::with_capacity(num_cands.len());
        for _ in 0..num_cands.len() {
            resolved.push(None);
        }
        let mut misses: Vec<(usize, String, &str)> = Vec::new();
        for (idx, c) in num_cands.iter().enumerate() {
            if let Some(prev) = db_reuse.get(&(c.key.local_id.clone(), c.chunk_sha.clone(), p.passport.dimension)) {
                resolved[idx] = Some(ReusedVec {
                    tq4_codes: prev.tq4_codes.clone(),
                    tq4_scale: prev.tq4_scale,
                    exact_f32: prev.exact_f32.clone(),
                });
                reused_chunks += 1;
                continue;
            }
            let ckey = vector_cache_key(
                &p.space_id_hex,
                &p.passport.configuration_sha256,
                p.passport.dimension,
                &c.embed_input,
            );
            if let Some(cached) = vector_cache.as_deref().and_then(|m| m.get(&ckey)) {
                let (codes, scale) = quantize_tq4(cached);
                let exact = spec.store_exact_f32_slab.then(|| encode_f32_le(cached));
                resolved[idx] = Some(ReusedVec {
                    tq4_codes: codes,
                    tq4_scale: scale,
                    exact_f32: exact,
                });
                reused_chunks += 1;
            } else {
                misses.push((idx, ckey, c.embed_input.as_str()));
            }
        }

        if spec.simulate_plug_failure_before_commit {
            let fail_gid = format!("num:{domain_id}:{}-failed", spec.generation_suffix);
            let failed_gen = RepresentationGeneration {
                generation_id: fail_gid.clone(),
                domain_id: domain_id.clone(),
                producer_id: format!("orraea-recall/plug-tq4-v1|{}", p.passport.producer_id),
                kind: RepresentationKind::NumericalTq4,
                configuration_digest: p.passport.configuration_sha256.clone(),
                model_identity_json: p.passport_json.clone(),
                status: RepresentationStatus::Failed,
                source_count: updated_summaries.len(),
                entry_count: 0,
                byte_size: 0,
                failure_reason: Some("simulated pre-commit plug failure (fail-closed rollback)".into()),
                created_commit_id: format!("c-idx-{fail_gid}"),
                last_verified_unix_ms: now_ms,
            };
            db.publish_numerical_generation(actor, &failed_gen, &[], false)?;
            return Ok(ChapterIngestReceipt {
                lexical_generation_id: lex_gen_id,
                numerical_generation_id: Some(fail_gid),
                published_docs,
                unchanged_docs,
                retired_docs,
                total_chunks,
                reused_chunks,
                embedded_chunks: 0,
                rolled_back: true,
                producer_id,
                space_id_hex,
                configuration_sha256,
                lexical_bytes: lex_bytes,
                numerical_bytes: 0,
            });
        }

        if !misses.is_empty() {
            let miss_texts: Vec<&str> = misses.iter().map(|m| m.2).collect();
            embedded_chunks = miss_texts.len();
            let embedded = match p.embed_documents(&miss_texts) {
                Ok(vecs) => vecs,
                Err(err) => {
                    let fail_gid = format!("num:{domain_id}:{}-failed", spec.generation_suffix);
                    let failed_gen = RepresentationGeneration {
                        generation_id: fail_gid,
                        domain_id: domain_id.clone(),
                        producer_id: format!("orraea-recall/plug-tq4-v1|{}", p.passport.producer_id),
                        kind: RepresentationKind::NumericalTq4,
                        configuration_digest: p.passport.configuration_sha256.clone(),
                        model_identity_json: p.passport_json.clone(),
                        status: RepresentationStatus::Failed,
                        source_count: updated_summaries.len(),
                        entry_count: 0,
                        byte_size: 0,
                        failure_reason: Some(err.to_string()),
                        created_commit_id: format!("c-idx-fail-{}", spec.generation_suffix),
                        last_verified_unix_ms: now_ms,
                    };
                    let _ = db.publish_numerical_generation(actor, &failed_gen, &[], false);
                    return Err(err);
                }
            };
            for ((idx, ckey, _), vec) in misses.into_iter().zip(embedded) {
                if let Some(cache) = vector_cache.as_deref_mut() {
                    cache.insert(ckey, vec.clone());
                }
                let (codes, scale) = quantize_tq4(&vec);
                let exact = spec.store_exact_f32_slab.then(|| encode_f32_le(&vec));
                resolved[idx] = Some(ReusedVec {
                    tq4_codes: codes,
                    tq4_scale: scale,
                    exact_f32: exact,
                });
            }
        }

        let mut num_entries = Vec::with_capacity(num_cands.len());
        let gid = format!("num:{domain_id}:{}", spec.generation_suffix);
        for (c, rv) in num_cands.into_iter().zip(resolved) {
            let rv = rv.ok_or_else(|| RecallError::Plug("unresolved chapter chunk vector".into()))?;
            numerical_bytes += rv.tq4_codes.len() as u64 + rv.exact_f32.as_ref().map_or(0, |b| b.len() as u64);
            num_entries.push(NumericalVectorInput {
                entry_id: c.entry_id,
                key: c.key,
                revision_id: c.revision_id,
                resolution: ResolutionKind::ChapterRegion,
                byte_start: c.byte_start,
                byte_end: c.byte_end,
                space_id: p.space_id_hex.clone(),
                model_id: p.passport.producer_id.clone(),
                role: "document".into(),
                dimension: p.passport.dimension,
                bits_per_coord: 4,
                normalized: matches!(p.passport.normalization.as_str(), "l2" | "unit_l2"),
                metric: p.passport.metric.clone(),
                tq4_codes: rv.tq4_codes,
                tq4_scale: rv.tq4_scale,
                exact_f32: rv.exact_f32,
            });
        }

        let lex_gen = RepresentationGeneration {
            generation_id: lex_gen_id.clone(),
            domain_id: domain_id.clone(),
            producer_id: "orraea-recall/contextual-bm25f-chapter-v1".into(),
            kind: RepresentationKind::LexicalContext,
            configuration_digest: hex(&Sha256::digest(b"contextual-bm25f-chapter-v1")),
            model_identity_json: "{}".into(),
            status: RepresentationStatus::Active,
            source_count: updated_summaries.len(),
            entry_count: ctx_entries.len(),
            byte_size: lex_bytes,
            failure_reason: None,
            created_commit_id: format!("c-idx-{lex_gen_id}"),
            last_verified_unix_ms: now_ms,
        };
        db.publish_contextual_generation(actor, &lex_gen, &ctx_entries, true)?;

        let num_gen = RepresentationGeneration {
            generation_id: gid.clone(),
            domain_id: domain_id.clone(),
            producer_id: format!("orraea-recall/plug-tq4-v1|{}", p.passport.producer_id),
            kind: RepresentationKind::NumericalTq4,
            configuration_digest: p.passport.configuration_sha256.clone(),
            model_identity_json: p.passport_json.clone(),
            status: RepresentationStatus::Active,
            source_count: updated_summaries.len(),
            entry_count: num_entries.len(),
            byte_size: numerical_bytes,
            failure_reason: None,
            created_commit_id: format!("c-idx-{gid}"),
            last_verified_unix_ms: now_ms,
        };
        db.publish_numerical_generation(actor, &num_gen, &num_entries, true)?;
        num_gen_id = Some(gid);
    } else {
        let lex_gen = RepresentationGeneration {
            generation_id: lex_gen_id.clone(),
            domain_id: domain_id.clone(),
            producer_id: "orraea-recall/contextual-bm25f-chapter-v1".into(),
            kind: RepresentationKind::LexicalContext,
            configuration_digest: hex(&Sha256::digest(b"contextual-bm25f-chapter-v1")),
            model_identity_json: "{}".into(),
            status: RepresentationStatus::Active,
            source_count: updated_summaries.len(),
            entry_count: ctx_entries.len(),
            byte_size: lex_bytes,
            failure_reason: None,
            created_commit_id: format!("c-idx-{lex_gen_id}"),
            last_verified_unix_ms: now_ms,
        };
        db.publish_contextual_generation(actor, &lex_gen, &ctx_entries, true)?;
    }

    Ok(ChapterIngestReceipt {
        lexical_generation_id: lex_gen_id,
        numerical_generation_id: num_gen_id,
        published_docs,
        unchanged_docs,
        retired_docs,
        total_chunks,
        reused_chunks,
        embedded_chunks,
        rolled_back: false,
        producer_id,
        space_id_hex,
        configuration_sha256,
        lexical_bytes: lex_bytes,
        numerical_bytes,
    })
}

#[cfg(test)]
mod crystallis_chapter_tests {
    use super::*;
    use crate::backend::{BackendRegistry, CompatibilityPolicy};

    #[test]
    fn chapter_chunking_preserves_exact_utf8_byte_offsets() {
        let doc = "# Chapter 1: The Harbor\n\nMorning fog settled over the timber piers while inspectors verified every brass gauge.\n\n## Section 1.2: Custody\n\nEach crate carried an immutable digest and an explicit provenance seal.\n\n".repeat(4);
        let chunks = chunk_chapter_regions(&doc, 240, 40);
        assert!(chunks.len() >= 2);
        for c in &chunks {
            assert_eq!(&doc[c.byte_start as usize..c.byte_end as usize], c.text);
        }
    }

    #[test]
    fn vector_cache_key_separates_producers_spaces_and_dims() {
        let k1 = vector_cache_key("space_g5", "cfg_g5", 768, "hello");
        let k2 = vector_cache_key("space_g3", "cfg_g3", 768, "hello");
        let k3 = vector_cache_key("space_g5", "cfg_g5", 512, "hello");
        assert_ne!(k1, k2);
        assert_ne!(k1, k3);
    }

    #[test]
    fn compatibility_policy_is_fail_closed_by_default() {
        let reg = BackendRegistry::default_registry();
        let strict = CompatibilityPolicy::strict();
        let d = reg.evaluate_compatibility(
            &strict,
            "space_g5",
            "crystallis-c01/crystal-compact:g5_tensor_crystal",
            768,
            "space_sov",
            "phoenix-embed/jina-embeddings-v5-text-nano-retrieval",
            768,
        );
        assert!(!d.compatible);

        let bridged = CompatibilityPolicy::with_explicit_bridge("space_sov", "space_g5");
        let ok = reg.evaluate_compatibility(
            &bridged,
            "space_g5",
            "crystallis-c01/crystal-compact:g5_tensor_crystal",
            768,
            "space_sov",
            "phoenix-embed/jina-embeddings-v5-text-nano-retrieval",
            768,
        );
        assert!(ok.compatible);
        assert!(ok.bridged);

        let p6 = reg.evaluate_compatibility(
            &bridged,
            "space_p6",
            "crystallis-c01/crystal-p6:p6_pair_act_lut",
            768,
            "space_sov",
            "phoenix-embed/jina-embeddings-v5-text-nano-retrieval",
            768,
        );
        assert!(!p6.compatible);
    }

    #[test]
    fn withdrawn_chapters_are_excluded_even_when_raw_fallback_triggers() {
        let dir = tempfile::TempDir::new().unwrap();
        let mut db = Database::open(dir.path().join("withdraw.sqlite")).unwrap();
        db.create_domain(&orraea_foundation::DomainDefinition {
            domain_id: "lib".into(),
            kind: orraea_foundation::DomainKind::ScientificLibrary,
            display_name: "lib".into(),
            isolation: orraea_foundation::IsolationMode::SharedDatabase,
            policy_version: 1,
            owner_principal_id: "alice".into(),
            owner_kind: orraea_foundation::PrincipalKind::Human,
            idempotency_key: "c-lib".into(),
            commit_id: "c-lib".into(),
        })
        .unwrap();
        let alice = RequestActor {
            principal_id: "alice".into(),
            domain_id: "lib".into(),
        };
        let doc1 = ChapterDocInput {
            local_id: "ch1".into(),
            title: "Chapter 1".into(),
            chapter_label: Some("Ch 1".into()),
            body: "# Chapter 1\n\nActive anchor content ALPINE_PHOENIX.".into(),
            access_tier: AccessTier::DomainShared,
            owner_principal_id: "alice".into(),
            family_data: FamilyData::Source {
                kind: orraea_foundation::SourceKind::Document,
                media_type: "text/markdown".into(),
                external_key: Some("ch1.md".into()),
                source_uri: None,
                source_digest: None,
                parent: None,
            },
            branch_id: None,
        };
        let doc2 = ChapterDocInput {
            local_id: "ch2".into(),
            title: "Chapter 2".into(),
            chapter_label: Some("Ch 2".into()),
            body: "# Chapter 2\n\nUnique token WITHDRAWN_CH2_MARKER.".into(),
            ..doc1.clone()
        };
        let r1 = ingest_chapter_manuscript(
            &mut db,
            &alice,
            &ChapterManuscriptSpec {
                generation_suffix: "g1".into(),
                commit_id: "c1".into(),
                managed_prefix: Some("ch".into()),
                docs: vec![doc1.clone(), doc2],
                target_chunk_chars: 400,
                overlap_chars: 40,
                retire_missing: true,
                store_exact_f32_slab: false,
                simulate_plug_failure_before_commit: false,
            },
            None,
            None,
        )
        .unwrap();
        assert_eq!(r1.published_docs, 2);

        let r2 = ingest_chapter_manuscript(
            &mut db,
            &alice,
            &ChapterManuscriptSpec {
                generation_suffix: "g2".into(),
                commit_id: "c2".into(),
                managed_prefix: Some("ch".into()),
                docs: vec![doc1],
                target_chunk_chars: 400,
                overlap_chars: 40,
                retire_missing: true,
                store_exact_f32_slab: false,
                simulate_plug_failure_before_commit: false,
            },
            None,
            None,
        )
        .unwrap();
        assert_eq!(r2.retired_docs, 1);

        let req = crate::RecallRequest::simple("lib", "WITHDRAWN_CH2_MARKER");
        let pkt = crate::execute_recall(&db, &alice, &req, None, None).unwrap();
        assert!(
            !pkt.ranked_candidates.iter().any(|c| c.key.local_id == "ch2"),
            "Withdrawn chapter leaked via raw lexical fallback!"
        );
    }
}
