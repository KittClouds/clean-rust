use std::{collections::{BTreeMap, BTreeSet, HashSet}, path::Path, time::Instant};

use memory_ascent_bc1::{ChangeSet, ResourceMutation, RevisionInput, RevisionRef};
use memory_ascent_vector::{
    AcquisitionMode, AcquisitionRequest, GenerationInput, NativeVectorOrgan, NumericalSpace,
    OccurrenceInput, Profile, ReadPolicy, Retention, build_generation, publish_generation,
};
use orraea_foundation::{Database, DatabaseRepresentationExt, EligibleContextQuery, RequestActor};
use orraea_recall::{PlugConnection, chrysalis::{ExactLexicon, MAX_KEY_BYTES, MAX_KEYS}, planner::tokenize_lower};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

use super::{ArmCasePrediction, WorkloadCase, normalize_session_id};

pub(super) fn run(
    db: &Database,
    actor: &RequestActor,
    case: &WorkloadCase,
    suffix: &str,
    plug: &mut PlugConnection,
    scratch: &Path,
) -> Result<(ArmCasePrediction, Value), Box<dyn std::error::Error>> {
    let started = Instant::now();
    let space: NumericalSpace = serde_json::from_str(&plug.passport_json)?;
    let space_id = space.id()?;
    if space_id.to_hex() != plug.space_id_hex {
        return Err("First Breath and Plug numerical space identities differ".into());
    }
    let mut rows = db.query_eligible_numerical_entries(
        actor,
        &EligibleContextQuery {
            domain_id: &actor.domain_id,
            generation_id: Some(&format!("num:{}:{suffix}", actor.domain_id)),
            families: &[],
            branch_id: None,
            include_world_truth: false,
            holder_id: None,
            max_disclosure_ordinal: None,
            allow_non_current: false,
            temporal_min: None,
            temporal_max: None,
            limit: 4097,
        },
        Some(&plug.space_id_hex),
    )?;
    if rows.is_empty() || rows.len() != case.sessions.len() || rows.len() > 4096 {
        return Err(format!("session and numerical population mismatch: {} vs {}", case.sessions.len(), rows.len()).into());
    }
    rows.sort_unstable_by(|a,b| a.entry_id.cmp(&b.entry_id));
    let mut vectors = Vec::with_capacity(rows.len() * space.dimension as usize);
    let mut occurrences = Vec::with_capacity(rows.len());
    let mut resources = Vec::with_capacity(rows.len());
    let mut session_ids = Vec::with_capacity(rows.len());
    let mut source_digests = Vec::with_capacity(rows.len());
    for (index, row) in rows.into_iter().enumerate() {
        let exact = row.exact_f32.ok_or("Plug exact backing missing")?;
        if exact.len() != space.dimension as usize * 4
            || row.dimension != space.dimension
            || row.model_id != space.producer_id
            || row.metric != plug.passport.metric
        {
            return Err("Plug row does not match the pinned numerical space".into());
        }
        vectors.extend(exact.chunks_exact(4).map(|b| f32::from_le_bytes(b.try_into().unwrap())));
        let resource = row.key.physical_id();
        let revision = db.get_revision(&orraea_foundation::RevisionRef::new(
            resource.clone(), row.revision_id.clone(),
        ))?;
        if row.byte_start != 0 || row.byte_end != revision.payload_length
            || Sha256::digest(&revision.payload).as_slice() != revision.payload_digest
        {
            return Err("Plug row does not bind to the complete verified session".into());
        }
        let source = RevisionRef::new(resource.clone(), row.revision_id.clone());
        occurrences.push(OccurrenceInput {
            occurrence_id: format!("session-{index}"),
            kind: "session".into(),
            source,
            start: row.byte_start,
            end: row.byte_end,
        });
        resources.push(ResourceMutation {
            resource_id: resource,
            expected_current: None,
            revision: RevisionInput {
                revision_id: row.revision_id,
                format_id: revision.format_id,
                schema_id: revision.schema_id,
                payload: revision.payload,
            },
        });
        session_ids.push(normalize_session_id(&row.key.local_id));
        source_digests.push(revision.payload_digest);
    }
    let count = occurrences.len();
    let shadow = chrysalis_shadow(&resources, &case.question)
        .unwrap_or_else(|error| json!({"status":"unavailable","reason":error}));
    let mut organ = NativeVectorOrgan::open(scratch.join("first-breath.sqlite"))?;
    organ.database_mut().apply_change(&ChangeSet {
        commit_id: "lme-source-import".into(),
        idempotency_key: "lme-source-import-v1".into(),
        resources,
        relations: Vec::new(),
    })?;
    let import_us = started.elapsed().as_micros();
    let t = Instant::now();
    let input = GenerationInput {
        label: suffix.into(), space, bits: 4, retention: Retention::ExactBacked,
        occurrences, vectors,
    };
    let built = build_generation(organ.database(), &input, &scratch.join("first-breath-build"))?;
    let build_us = t.elapsed().as_micros();
    let t = Instant::now();
    let publication = publish_generation(organ.database_mut(), &built)?;
    let publish_us = t.elapsed().as_micros();
    let generation = publication.generation;
    let t = Instant::now();
    let activation = organ.activate(&generation, Profile::Refined, ReadPolicy::RequireCurrent)?;
    let activate_us = t.elapsed().as_micros();
    let t = Instant::now();
    let query = plug.embed_query(&case.question)?;
    let embed_us = t.elapsed().as_micros();
    let denied = HashSet::new();
    let t = Instant::now();
    let response = organ.acquire(&AcquisitionRequest {
        space: space_id,
        query,
        top_k: count.min(10),
        mode: AcquisitionMode::ShortlistExactRefined { depth: count.min(32) },
        policy: ReadPolicy::RequireCurrent,
        denied_sources: denied.clone(),
    })?;
    let acquire_us = t.elapsed().as_micros() as u64;
    let t = Instant::now();
    let mut ids = Vec::with_capacity(response.hits.len());
    let mut lengths = Vec::with_capacity(response.hits.len());
    for hit in &response.hits {
        let index = hit.occurrence_id.strip_prefix("session-").ok_or("unexpected occurrence")?.parse::<usize>()?;
        let expected = input.occurrences.get(index).ok_or("occurrence outside source map")?;
        let resolved = organ.resolve(&generation, hit.ordinal, ReadPolicy::RequireCurrent, &denied)?;
        if resolved.source != expected.source || hit.source != expected.source
            || (hit.start, hit.end) != (expected.start, expected.end)
            || Sha256::digest(resolved.evidence.as_bytes()).as_slice() != source_digests[index]
        {
            return Err("First Breath source interval verification failed".into());
        }
        ids.push(session_ids[index].clone());
        lengths.push(resolved.evidence.len());
    }
    let resolve_us = t.elapsed().as_micros();
    let t = Instant::now();
    let release = organ.release();
    let release_us = t.elapsed().as_micros();
    if release.database_changed || organ.active_generation().is_some() {
        return Err("First Breath did not return to dormancy without a write".into());
    }
    let delivered = ids.len();
    let prediction = ArmCasePrediction {
        question_id: case.question_id.clone(), question_type: case.question_type.clone(),
        ranked_session_ids: ids.clone(), delivered_session_ids: ids, latency_us: acquire_us,
        discovered: count, exposed: delivered, ranked_count: delivered, constructed: delivered,
        delivered, rendered_bytes: lengths.iter().sum(), estimated_tokens: 0,
        budget_exhausted: false, plug_used: true, max_items_budget: 10,
        block_bytes: lengths, block_intervals_count: vec![1; delivered],
    };
    Ok((prediction, json!({
        "question_id": case.question_id, "status": "complete", "activation": activation,
        "acquisition": response, "release": release, "verified_resolutions": delivered,
        "document_encoder_calls": 0, "query_encoder_calls": 1,
        "chrysalis_shadow": shadow,
        "microseconds": {"import":import_us,"build":build_us,"publish":publish_us,
            "activate":activate_us,"embed_query":embed_us,"acquire":acquire_us,
            "resolve":resolve_us,"release":release_us,"total":started.elapsed().as_micros()}
    })))
}

fn chrysalis_shadow(resources: &[ResourceMutation], query: &str) -> Result<Value, String> {
    let started = Instant::now();
    let mut postings = BTreeMap::<String, Vec<usize>>::new();
    let mut oversized_keys = 0usize;
    for (index, source) in resources.iter().enumerate() {
        let body = std::str::from_utf8(&source.revision.payload).map_err(|e| e.to_string())?;
        for key in tokenize_lower(body) {
            if key.len() > MAX_KEY_BYTES {
                oversized_keys += 1;
                continue;
            }
            let ids = postings.entry(key).or_default();
            if ids.last() != Some(&index) {
                ids.push(index);
            }
        }
        if postings.len() > MAX_KEYS {
            return Err("case exceeds Chrysalis logical key admission".into());
        }
    }
    let keys = postings.len();
    let posting_ids = postings.values().map(Vec::len).sum::<usize>();
    let index = ExactLexicon::build(postings.into_iter().collect())?;
    let build_us = started.elapsed().as_micros();
    let t = Instant::now();
    let mut candidates = BTreeSet::new();
    let mut checked_keys = 0usize;
    for key in tokenize_lower(query).into_iter().collect::<BTreeSet<_>>() {
        if key.len() > MAX_KEY_BYTES {
            oversized_keys += 1;
            continue;
        }
        checked_keys += 1;
        if let Some(ids) = index.get(&key)? {
            candidates.extend(ids.iter().copied());
        }
    }
    Ok(json!({"status":if oversized_keys == 0 {"complete"} else {"incomplete"},
        "scope":"session body exact token lookup", "logical_keys":keys,
        "posting_ids":posting_ids,"queried_keys":checked_keys,"candidates":candidates.len(),
        "oversized_keys":oversized_keys,"build_us":build_us,"query_us":t.elapsed().as_micros()}))
}
