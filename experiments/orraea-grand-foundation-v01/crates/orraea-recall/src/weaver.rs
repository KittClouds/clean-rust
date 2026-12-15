use std::collections::{BTreeMap, HashMap, HashSet};

use orraea_foundation::{
    Database, DatabaseContinuityExt, DatabaseMemoryExt, DatabaseMindExt,
    DatabaseRepresentationExt, Family, FamilyData, Lifecycle, MaintenanceState, RecordRef,
    RequestActor, StoredCapsule,
};

use crate::confluence::ConfluenceResult;
use crate::contract::{
    AccessPolicy, AcquiredRelationship, ContextBlock, ContinuationToken, OrganExecutionStatus,
    OrganTraceEntry, OutputProfile, PreparedQuery, RECALL_PACKET_CONTRACT, RecallCandidate,
    RecallCompleteness, RecallError, RecallPacket, RecallRequest, SourceHandle, StageLossMetrics,
};

#[allow(clippy::too_many_arguments)]
pub fn weave_context(
    db: &Database,
    actor: &RequestActor,
    req: &RecallRequest,
    prepared: Option<PreparedQuery>,
    confluence: ConfluenceResult,
    relationships: Vec<AcquiredRelationship>,
    trace: Vec<OrganTraceEntry>,
    mut capsule_loaded: Option<StoredCapsule>,
    discovered: usize,
    exposed: usize,
    mut warnings: Vec<String>,
) -> Result<RecallPacket, RecallError> {
    let offset = req
        .continuation
        .as_ref()
        .map_or(0, |c| c.cursor_offset);
    let ordered = &confluence.ranked[offset.min(confluence.ranked.len())..];

    // Group overlapping/nearby intervals STRICTLY within the same (domain, local_id, revision_id)
    // and revalidate permissions & currentness right before materializing!
    #[derive(Eq, Hash, PartialEq, Clone, Ord, PartialOrd)]
    struct ResRevKey {
        domain_id: String,
        local_id: String,
        revision_id: String,
    }

    let mut per_source_intervals: BTreeMap<ResRevKey, Vec<(usize, &RecallCandidate)>> =
        BTreeMap::new();
    let mut source_order: Vec<(ResRevKey, usize)> = Vec::new();
    let mut family_counts: HashMap<Family, usize> = HashMap::new();

    for (idx, cand) in ordered.iter().enumerate() {
        let rrk = ResRevKey {
            domain_id: cand.key.domain_id.clone(),
            local_id: cand.key.local_id.clone(),
            revision_id: cand.revision_id.clone(),
        };
        let is_new = !per_source_intervals.contains_key(&rrk);
        if is_new
            && let Some(pf) = req.output_budget.per_family_limit
            && *family_counts.get(&cand.family).unwrap_or(&0) >= pf
        {
            continue;
        }
        let list = per_source_intervals.entry(rrk.clone()).or_insert_with(|| {
            source_order.push((rrk, idx));
            *family_counts.entry(cand.family).or_insert(0) += 1;
            Vec::new()
        });
        if list.len() < req.output_budget.per_source_limit.max(1) {
            list.push((idx, cand));
        }
    }

    let query_terms: Vec<String> = prepared
        .as_ref()
        .map(|p| p.expanded_terms.clone())
        .unwrap_or_default();
    let target_items = req
        .output_budget
        .max_items
        .clamp(1, source_order.len().max(1));
    let tok_byte_cap = req
        .output_budget
        .max_estimated_tokens
        .map_or(usize::MAX, |t| t.saturating_mul(4));
    let eff_budget_bytes = req.output_budget.max_bytes.min(tok_byte_cap).max(512);
    let soft_per_block_bytes = eff_budget_bytes
        .saturating_sub(target_items.saturating_mul(220))
        .checked_div(target_items)
        .unwrap_or(1024)
        .clamp(480, 4096);

    // Lazily revalidate ACL + currentness and materialize ContextBlocks in rank order,
    // stopping payload/span materialization once max_items or byte/token budget is exhausted.
    let mut kept_blocks = Vec::new();
    let mut source_handles = Vec::new();
    let mut structured_records = Vec::new();
    let mut covered_by_current_view: HashSet<(String, String, String)> = HashSet::new();
    let mut constructed = 0usize;
    let mut used_bytes = 0usize;
    let mut dropped_for_budget = 0usize;
    let mut last_kept_ordered_pos: Option<usize> = None;
    let mut budget_exhausted = false;
    let token_budget = req.output_budget.max_estimated_tokens;
    let mut used_tokens = 0usize;
    let max_bytes = req.output_budget.max_bytes.max(512);
    let max_items = req.output_budget.max_items.max(1);

    for (rrk, ordered_pos) in &source_order {
        let group = &per_source_intervals[rrk];
        let rep = group[0].1;
        let rec_ref = RecordRef {
            key: rep.key.clone(),
            revision_id: rep.revision_id.clone(),
        };

        if budget_exhausted || kept_blocks.len() >= max_items {
            budget_exhausted = true;
            let Ok((is_cur, family)) = db.check_record_read_eligibility(actor, &rec_ref) else {
                continue;
            };
            if req.access_policy == AccessPolicy::CurrentOnly && !is_cur {
                continue;
            }
            let member_key = (
                rec_ref.key.domain_id.clone(),
                rec_ref.key.local_id.clone(),
                rec_ref.revision_id.clone(),
            );
            if req.profile != OutputProfile::Inspection && covered_by_current_view.contains(&member_key) {
                warnings.push(format!(
                    "omitted redundant source '{}' already covered by current KnowledgeView",
                    rec_ref.key.local_id
                ));
                continue;
            }
            if family == Family::Organizational {
                let maint_opt = db
                    .read_maintained_artifact(actor, &rec_ref.key.domain_id, &rec_ref.key.physical_id())
                    .ok()
                    .flatten();
                if let Some(m) = maint_opt {
                    let is_current_view =
                        m.maintenance_state == MaintenanceState::Current && m.revision_id == rec_ref.revision_id;
                    if !is_current_view && req.access_policy == AccessPolicy::CurrentOnly {
                        warnings.push(format!(
                            "excluded non-current KnowledgeView '{}' from current_only recall",
                            rec_ref.key.local_id
                        ));
                        continue;
                    }
                }
            }
            constructed += 1;
            dropped_for_budget += 1;
            continue;
        }

        let Ok(stored) = db.read_record(actor, &rec_ref) else {
            continue;
        };
        let is_cur = db
            .get_resource(&stored.key.physical_id())?
            .is_some_and(|r| r.current_revision_id == stored.revision_id);
        if req.access_policy == AccessPolicy::CurrentOnly && !is_cur {
            continue;
        }
        let member_key = (
            stored.key.domain_id.clone(),
            stored.key.local_id.clone(),
            stored.revision_id.clone(),
        );
        if req.profile != OutputProfile::Inspection && covered_by_current_view.contains(&member_key) {
            warnings.push(format!(
                "omitted redundant source '{}' already covered by current KnowledgeView",
                stored.key.local_id
            ));
            continue;
        }
        let mut view_state_flag: Option<String> = None;
        if stored.schema_id == "orraea/knowledge-view/v1" {
            let maint_opt = db
                .read_maintained_artifact(actor, &stored.key.domain_id, &stored.key.physical_id())
                .ok()
                .flatten();
            let is_current_view = maint_opt
                .as_ref()
                .is_some_and(|m| m.maintenance_state == MaintenanceState::Current && m.revision_id == stored.revision_id);
            if !is_current_view {
                if req.access_policy == AccessPolicy::CurrentOnly {
                    warnings.push(format!(
                        "excluded non-current KnowledgeView '{}' from current_only recall",
                        stored.key.local_id
                    ));
                    continue;
                }
                let st_label = maint_opt.map_or("revalidation_required", |m| m.maintenance_state.as_str());
                view_state_flag = Some(format!("maintained_view:{st_label}"));
            } else {
                view_state_flag = Some("maintained_view:current".into());
                if let FamilyData::Organizational { members, .. } = &stored.envelope.family_data {
                    for m in members {
                        covered_by_current_view.insert((
                            m.key.domain_id.clone(),
                            m.key.local_id.clone(),
                            m.revision_id.clone(),
                        ));
                    }
                }
            }
        }

        // Prefer focused sub-document spans over full-revision spans so root hits (e.g. NumericalPlug)
        // never swallow paragraph-level evidence into an entire multi-kilobyte document blob.
        let payload_len = stored.payload.len() as u64;
        let all_valid_spans: Vec<(u64, u64)> = group
            .iter()
            .filter_map(|(_, c)| c.span)
            .filter(|(s, e)| *e > *s && *e <= payload_len)
            .collect();
        let focused_spans: Vec<(u64, u64)> = all_valid_spans
            .iter()
            .copied()
            .filter(|(s, e)| *s > 0 || *e < payload_len)
            .collect();

        let merged_spans = if !focused_spans.is_empty() {
            let mut m = merge_overlapping_or_adjacent(&focused_spans, 64);
            let total_focused: u64 = m.iter().map(|(a, b)| b - a).sum();
            if stored.format_id == "text/utf-8"
                && let Ok(text) = std::str::from_utf8(&stored.payload)
                && let Some((h0, h1)) = header_line_span(text)
                && m[0].0 > h1
                && (total_focused as usize) + (h1 - h0) as usize <= soft_per_block_bytes
            {
                m.insert(0, (h0, h1));
            }
            clamp_spans_to_budget(&stored.payload, m, soft_per_block_bytes)
        } else if stored.format_id == "text/utf-8"
            && stored.payload.len() > soft_per_block_bytes
            && let Ok(text) = std::str::from_utf8(&stored.payload)
        {
            select_query_aligned_spans(text, &query_terms, soft_per_block_bytes)
        } else if all_valid_spans.is_empty() && !stored.payload.is_empty() {
            vec![(0, floor_char_boundary_bytes(&stored.payload, stored.payload.len().min(soft_per_block_bytes)) as u64)]
        } else {
            merge_overlapping_or_adjacent(&all_valid_spans, 64)
        };

        let mut excerpts = Vec::new();
        for &(s0, s1) in &merged_spans {
            let clamped_end = (s1 as usize).min(stored.payload.len());
            let start = (s0 as usize).min(clamped_end);
            if clamped_end <= start {
                continue;
            }
            let slice = &stored.payload[start..clamped_end];
            if stored.format_id == "text/utf-8" {
                match std::str::from_utf8(slice) {
                    Ok(text) => excerpts.push(text.to_owned()),
                    Err(_) => excerpts.push(String::from_utf8_lossy(slice).into_owned()),
                }
            } else {
                excerpts.push(String::from_utf8_lossy(slice).into_owned());
            }
        }
        let source_excerpt = excerpts.join("\n...\n");

        // Extract epistemic/negation/correction preservation flags from payload & lifecycle.
        let mut flags = Vec::new();
        if matches!(
            stored.envelope.lifecycle,
            Lifecycle::Withdrawn | Lifecycle::Superseded | Lifecycle::Rejected
        ) {
            flags.push(format!("lifecycle:{}", stored.envelope.lifecycle.as_str()));
        }
        if !is_cur {
            flags.push("historical_revision_not_current".into());
        }
        if let Some(vf) = view_state_flag {
            flags.push(vf);
        }
        let ex_low = source_excerpt.to_lowercase();
        for cue in ["not ", "never ", "no longer", "retracted", "superseded", "if ", "unless "] {
            if ex_low.contains(cue) {
                flags.push(format!("qualifier:{}", cue.trim()));
            }
        }

        let temporal_label = stored
            .temporal_coordinates
            .iter()
            .filter_map(|t| t.value_label.clone().or_else(|| t.unknown_reason.as_ref().map(|r| format!("unknown:{r}"))))
            .next();

        let provenance_organs: Vec<_> = group
            .iter()
            .flat_map(|(_, c)| c.contributing_organs.iter().map(|o| o.organ))
            .fold(Vec::new(), |mut acc, o| {
                if !acc.contains(&o) {
                    acc.push(o);
                }
                acc
            });
        let top_score = group
            .iter()
            .map(|(_, c)| c.fused_rrf_score)
            .fold(0.0f64, f64::max);

        let handle = SourceHandle {
            handle_id: format!("h:{}:{}", stored.key.local_id, stored.revision_id),
            reference: rec_ref.clone(),
            byte_ranges: merged_spans.clone(),
            total_bytes: Some(stored.payload.len()),
        };

        let derived_context_keys = group
            .iter()
            .flat_map(|(_, c)| c.relationships.clone())
            .collect::<Vec<_>>();

        let mut block = ContextBlock {
            key: stored.key.clone(),
            revision_id: stored.revision_id.clone(),
            title: stored.envelope.title.clone(),
            family: stored.envelope.family_data.family(),
            lifecycle: stored.envelope.lifecycle,
            is_current: is_cur,
            resolution: rep.resolution,
            intervals: merged_spans,
            speaker_or_author: rep.speaker_or_author.clone(),
            temporal_label,
            negation_or_correction_flags: flags,
            derived_context_keys,
            source_excerpt,
            provenance_organs,
            fused_score: top_score,
        };
        constructed += 1;

        // Rank-preserving budget packing: compact a high-rank boundary block when remaining budget
        // allows, and stop cleanly rather than leaping over high-priority evidence to pack tiny filler.
        let mut approx_b = serde_json::to_vec(&block).map_or(block.source_excerpt.len() + 128, |v| v.len());
        let mut approx_tok = estimate_tokens(&block.source_excerpt) + 16;
        let byte_exceeded = used_bytes + approx_b > max_bytes;
        let tok_exceeded = token_budget.is_some_and(|tb| used_tokens + approx_tok > tb);

        if (byte_exceeded || tok_exceeded) && !kept_blocks.is_empty() {
            let rem_b = max_bytes.saturating_sub(used_bytes);
            let meta_overhead = approx_b.saturating_sub(block.source_excerpt.len()).max(220);
            let rem_tok_b = token_budget.map_or(usize::MAX, |tb| {
                tb.saturating_sub(used_tokens).saturating_sub(16).saturating_mul(3)
            });
            let allowed_excerpt_b = rem_b.saturating_sub(meta_overhead).min(rem_tok_b);
            if allowed_excerpt_b >= 320 {
                let cut = floor_char_boundary_str(&block.source_excerpt, allowed_excerpt_b);
                if cut > 0 {
                    block.source_excerpt.truncate(cut);
                    block.source_excerpt.push_str(" ...");
                    approx_b = serde_json::to_vec(&block).map_or(block.source_excerpt.len() + 128, |v| v.len());
                    approx_tok = estimate_tokens(&block.source_excerpt) + 16;
                }
            }
            if used_bytes + approx_b > max_bytes || token_budget.is_some_and(|tb| used_tokens + approx_tok > tb) {
                dropped_for_budget += 1;
                budget_exhausted = true;
                continue;
            }
        }
        used_bytes += approx_b;
        used_tokens += approx_tok;
        last_kept_ordered_pos = Some(*ordered_pos);
        kept_blocks.push(block);
        source_handles.push(handle);

        if matches!(
            req.profile,
            OutputProfile::StructuredEnvironment | OutputProfile::Inspection | OutputProfile::LibraryEvidence
        ) {
            structured_records.push(stored);
        }
    }

    // Re-load capsule for LifeboatResume profile if caller requested it and ensure core is preserved.
    if let OutputProfile::LifeboatResume { capsule } = &req.profile
        && capsule_loaded.is_none()
    {
        capsule_loaded = Some(db.capsule_read(actor, capsule)?);
    }

    let final_delivered = kept_blocks.len();

    let mut completeness = if dropped_for_budget > 0 {
        warnings.push(format!(
            "{dropped_for_budget} authorized context block(s) deferred due to output budget limits"
        ));
        RecallCompleteness::PartialBudgetExhausted
    } else if trace
        .iter()
        .any(|t| matches!(t.status, OrganExecutionStatus::DegradedStale | OrganExecutionStatus::FallbackRaw))
    {
        RecallCompleteness::PartialStaleFallback
    } else if trace
        .iter()
        .any(|t| t.status == OrganExecutionStatus::Unavailable)
    {
        RecallCompleteness::PartialOrganUnavailable
    } else if final_delivered == 0 && capsule_loaded.is_none() {
        RecallCompleteness::EmptyAuthorizedPopulation
    } else {
        RecallCompleteness::Complete
    };

    if matches!(completeness, RecallCompleteness::PartialOrganUnavailable)
        && final_delivered == 0
        && capsule_loaded.is_none()
    {
        completeness = RecallCompleteness::EmptyAuthorizedPopulation;
    }

    let next_cursor = offset + last_kept_ordered_pos.map_or(final_delivered.max(1), |p| p + 1);
    let continuation = if dropped_for_budget > 0 && next_cursor < confluence.ranked.len() {
        Some(ContinuationToken {
            cursor_offset: next_cursor,
            domain_id: req.domain_id.clone(),
            request_digest: format!("cursor:{next_cursor}"),
            lexical_generation_id: None,
            numerical_generation_id: None,
        })
    } else {
        None
    };

    let packet_bytes = kept_blocks
        .iter()
        .map(|b| serde_json::to_vec(b).map_or(b.source_excerpt.len(), |v| v.len()))
        .sum::<usize>();
    let est_tokens = kept_blocks
        .iter()
        .map(|b| estimate_tokens(&b.source_excerpt) + 16)
        .sum::<usize>();

    let ranked_after_fusion_dedup = confluence.ranked.len();
    Ok(RecallPacket {
        contract: RECALL_PACKET_CONTRACT.into(),
        profile: req.profile.clone(),
        prepared_query: prepared,
        ranked_candidates: confluence.ranked,
        context_blocks: kept_blocks,
        source_handles,
        structured_records,
        capsule_resume: capsule_loaded,
        relationships,
        obligations: confluence.obligations,
        stage_metrics: StageLossMetrics {
            discovered,
            exposed_after_eligibility: exposed,
            ranked_after_fusion_dedup,
            context_constructed: constructed,
            context_fit_before_budget: constructed,
            final_delivered,
        },
        acquisition_trace: trace,
        warnings,
        rendered_bytes: packet_bytes,
        estimated_tokens: est_tokens,
        tokenizer_kind: "heuristic_whitespace_and_chars_estimate_not_model_exact".into(),
        completeness,
        continuation,
    })
}

fn merge_overlapping_or_adjacent(spans: &[(u64, u64)], max_gap: u64) -> Vec<(u64, u64)> {
    let mut sorted = spans.to_vec();
    sorted.sort_unstable();
    let mut out: Vec<(u64, u64)> = Vec::new();
    for (s, e) in sorted {
        if let Some(last) = out.last_mut()
            && s <= last.1.saturating_add(max_gap)
        {
            last.1 = last.1.max(e);
            continue;
        }
        out.push((s, e));
    }
    out
}

pub fn estimate_tokens(text: &str) -> usize {
    let words = text.split_whitespace().count();
    let chars_div4 = text.len().div_ceil(4);
    words.max(chars_div4)
}

fn floor_char_boundary_str(s: &str, max_len: usize) -> usize {
    let mut end = max_len.min(s.len());
    while end > 0 && !s.is_char_boundary(end) {
        end -= 1;
    }
    end
}

fn floor_char_boundary_bytes(bytes: &[u8], max_len: usize) -> usize {
    let bound = max_len.min(bytes.len());
    match std::str::from_utf8(&bytes[..bound]) {
        Ok(_) => bound,
        Err(e) => e.valid_up_to().max(1.min(bound)),
    }
}

fn header_line_span(text: &str) -> Option<(u64, u64)> {
    let nl = text.find('\n').unwrap_or_else(|| text.len().min(180));
    let cut = floor_char_boundary_str(text, nl.min(180));
    (cut > 0).then_some((0, cut as u64))
}

fn clamp_spans_to_budget(payload: &[u8], spans: Vec<(u64, u64)>, budget: usize) -> Vec<(u64, u64)> {
    let mut out = Vec::new();
    let mut rem = budget;
    for (s, e) in spans {
        if rem == 0 {
            break;
        }
        let len = (e - s) as usize;
        if len <= rem {
            out.push((s, e));
            rem -= len;
        } else if rem >= 120 {
            let slice_end = (s as usize + rem).min(payload.len());
            let valid_len = floor_char_boundary_bytes(&payload[s as usize..slice_end], rem);
            if valid_len > 0 {
                out.push((s, s + valid_len as u64));
            }
            break;
        }
    }
    if out.is_empty() && !payload.is_empty() {
        let valid_len = floor_char_boundary_bytes(payload, budget.min(payload.len()));
        out.push((0, valid_len as u64));
    }
    out
}

fn select_query_aligned_spans(text: &str, query_terms: &[String], budget: usize) -> Vec<(u64, u64)> {
    if text.len() <= budget {
        return vec![(0, text.len() as u64)];
    }
    // Collect non-empty paragraph/turn intervals `(start, end)`.
    let mut paras: Vec<(u64, u64, usize)> = Vec::new();
    let mut cursor = 0usize;
    for part in text.split("\n\n") {
        let start = text[cursor..].find(part).map_or(cursor, |o| cursor + o);
        let end = start + part.len();
        cursor = (end + 2).min(text.len());
        if part.trim().is_empty() {
            continue;
        }
        let low = part.to_lowercase();
        let hits = query_terms
            .iter()
            .filter(|qt| !qt.is_empty() && low.contains(qt.as_str()))
            .count();
        paras.push((start as u64, end as u64, hits));
    }
    if paras.len() <= 1 {
        let lead = floor_char_boundary_str(text, (budget * 6) / 10);
        let tail_target = budget.saturating_sub(lead);
        let mut out = vec![(0, lead as u64)];
        if tail_target >= 160 && text.len() > lead + 160 {
            let mut ts = text.len() - tail_target;
            while ts < text.len() && !text.is_char_boundary(ts) {
                ts += 1;
            }
            if ts > lead && ts < text.len() {
                out.push((ts as u64, text.len() as u64));
            }
        }
        return out;
    }

    let mut chosen_idxs = Vec::new();
    let mut used = 0usize;

    // Always anchor with header / first paragraph slice (`<= 220` B).
    let (h0, h1, _) = paras[0];
    let h_len = ((h1 - h0) as usize).min(220);
    let h_slice_end = h0 + floor_char_boundary_str(&text[h0 as usize..h1 as usize], h_len) as u64;
    used += (h_slice_end - h0) as usize;
    chosen_idxs.push((0usize, h0, h_slice_end));

    // Order remaining paragraphs by query-term match density descending, keeping index order ties.
    let mut scored: Vec<(usize, usize, u64, u64)> = paras
        .iter()
        .enumerate()
        .skip(1)
        .filter(|&(_, &(_, _, hits))| hits > 0)
        .map(|(idx, &(s, e, hits))| (hits, idx, s, e))
        .collect();
    scored.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.cmp(&b.1)));

    if !scored.is_empty() {
        for (_hits, idx, s, e) in scored {
            let rem = budget.saturating_sub(used);
            if rem < 120 {
                break;
            }
            let raw_len = (e - s) as usize;
            let e_clamped = if raw_len <= rem {
                e
            } else {
                s + floor_char_boundary_str(&text[s as usize..e as usize], rem) as u64
            };
            if e_clamped > s {
                used += (e_clamped - s) as usize;
                chosen_idxs.push((idx, s, e_clamped));
            }
        }
    } else {
        // Pure semantic/zero-lexical-hit document: keep lead turns + final turn cleanly inside budget.
        let half = (budget.saturating_sub(used)) / 2;
        if paras.len() >= 2 && half >= 120 {
            let (s1, e1, _) = paras[1];
            let l1 = ((e1 - s1) as usize).min(half);
            let c1 = s1 + floor_char_boundary_str(&text[s1 as usize..e1 as usize], l1) as u64;
            if c1 > s1 {
                used += (c1 - s1) as usize;
                chosen_idxs.push((1, s1, c1));
            }
        }
        let last_i = paras.len() - 1;
        if last_i >= 2 {
            let rem = budget.saturating_sub(used);
            if rem >= 120 {
                let (sl, el, _) = paras[last_i];
                let ll = ((el - sl) as usize).min(rem);
                let cl = sl + floor_char_boundary_str(&text[sl as usize..el as usize], ll) as u64;
                if cl > sl {
                    chosen_idxs.push((last_i, sl, cl));
                }
            }
        }
    }

    chosen_idxs.sort_by_key(|x| x.0);
    let spans: Vec<(u64, u64)> = chosen_idxs.into_iter().map(|(_, s, e)| (s, e)).collect();
    merge_overlapping_or_adjacent(&spans, 32)
}
