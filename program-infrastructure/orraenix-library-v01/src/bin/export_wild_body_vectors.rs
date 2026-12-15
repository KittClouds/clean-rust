use std::collections::HashSet;
use std::io::Write;
use std::{env, fs, path::PathBuf};

use memory_ascent_bc1::{ChangeSet, ResourceMutation, RevisionInput, RevisionRef};
use memory_ascent_vector::{
    AcquisitionMode, AcquisitionRequest, GenerationInput, NativeVectorOrgan, NumericalSpace,
    OccurrenceInput, Profile, ReadPolicy, Retention, build_generation, publish_generation,
};
use orraea_foundation::{AccessTier, Database, DatabaseMemoryExt, RecordRef, RequestActor};
use orraea_recall::{PlugConfig, PlugConnection};
use serde::Deserialize;
use serde_json::json;
use sha2::{Digest, Sha256};

#[derive(Deserialize)]
struct ExportSpec {
    database: PathBuf,
    principal: String,
    numerical_pipe: String,
    expected_space_id: String,
    records: Vec<RecordRef>,
    w1_queries: Vec<W1Query>,
}

#[derive(Deserialize)]
struct W1Query {
    task_id: String,
    query: String,
    top_k: usize,
}

fn floor_char_boundary(s: &str, max_bytes: usize) -> usize {
    let mut end = max_bytes.min(s.len());
    while end > 0 && !s.is_char_boundary(end) {
        end -= 1;
    }
    end
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let [spec_path, out_dir_os] = args.as_slice() else {
        return Err("usage: export_wild_body_vectors <spec-json> <output-dir>".into());
    };
    let spec: ExportSpec = serde_json::from_slice(&fs::read(spec_path)?)?;
    let out_dir = PathBuf::from(out_dir_os);
    fs::create_dir_all(&out_dir)?;

    let mut plug = PlugConnection::connect(&PlugConfig {
        pipe_name: spec.numerical_pipe.clone(),
        ..Default::default()
    })?;
    let space: NumericalSpace = serde_json::from_str(&plug.passport_json)?;
    if space.id()?.to_hex() != plug.space_id_hex {
        return Err("encoder and native vector space identities disagree".into());
    }
    if plug.space_id_hex != spec.expected_space_id {
        return Err(format!(
            "space_id mismatch: got {}, expected {}",
            plug.space_id_hex, spec.expected_space_id
        )
        .into());
    }

    let db = Database::open(&spec.database)?;
    let dim = space.dimension as usize;
    let count = spec.records.len();
    let mut occurrences = Vec::with_capacity(count);
    let mut resources = Vec::with_capacity(count);
    let mut texts_to_embed = Vec::with_capacity(count);
    let mut manifest_lines = Vec::with_capacity(count);

    for (idx, reference) in spec.records.iter().enumerate() {
        let actor = RequestActor {
            domain_id: reference.key.domain_id.clone(),
            principal_id: spec.principal.clone(),
        };
        let info = db.inspect_record(&actor, reference)?;
        if info.access_tier != AccessTier::DomainShared {
            return Err(format!(
                "refusing non-shared record {}::{} ({:?})",
                reference.key.domain_id, reference.key.local_id, info.access_tier
            )
            .into());
        }
        if !info.is_current {
            return Err(format!(
                "refusing non-current record {}::{}@{}",
                reference.key.domain_id, reference.key.local_id, reference.revision_id
            )
            .into());
        }
        let physical_id = reference.key.physical_id();
        let original = db.get_revision(&orraea_foundation::RevisionRef::new(
            physical_id.clone(),
            reference.revision_id.clone(),
        ))?;
        let digest = format!("{:x}", Sha256::digest(&original.payload));
        if digest != info.payload_digest {
            return Err(format!("digest mismatch on {physical_id}").into());
        }
        let text = std::str::from_utf8(&original.payload)?;
        let embed_end = floor_char_boundary(text, 4096);
        let embed_slice = &text[..embed_end];
        if embed_slice.is_empty() {
            return Err(format!("empty payload on {physical_id}").into());
        }

        occurrences.push(OccurrenceInput {
            occurrence_id: format!("occ-{idx}"),
            kind: "document".into(),
            source: RevisionRef::new(physical_id.clone(), reference.revision_id.clone()),
            start: 0,
            end: embed_end as u64,
        });
        resources.push(ResourceMutation {
            resource_id: physical_id,
            expected_current: None,
            revision: RevisionInput {
                revision_id: reference.revision_id.clone(),
                format_id: "text/utf-8".into(),
                schema_id: original.schema_id,
                payload: embed_slice.as_bytes().to_vec(),
            },
        });
        texts_to_embed.push(embed_slice.to_owned());
        manifest_lines.push(json!({
            "row_index": idx,
            "domain_id": reference.key.domain_id,
            "local_id": reference.key.local_id,
            "revision_id": reference.revision_id,
            "payload_sha256": digest,
            "payload_bytes": original.payload.len(),
            "embedded_byte_start": 0,
            "embedded_byte_end": embed_end,
            "truncated_for_embedding": embed_end < original.payload.len(),
        }));
    }

    let mut vectors: Vec<f32> = Vec::with_capacity(count * dim);
    for batch in texts_to_embed.chunks(16) {
        let refs: Vec<&str> = batch.iter().map(String::as_str).collect();
        vectors.extend(plug.embed_documents(&refs)?.into_iter().flatten());
    }
    if vectors.len() != count * dim {
        return Err(format!("expected {} floats, got {}", count * dim, vectors.len()).into());
    }

    // Write raw row-major little-endian f32 slab
    let f32_path = out_dir.join("vectors_f32.bin");
    {
        let mut f = fs::File::create(&f32_path)?;
        let mut bytes = Vec::with_capacity(vectors.len() * 4);
        for &v in &vectors {
            bytes.extend_from_slice(&v.to_le_bytes());
        }
        f.write_all(&bytes)?;
    }

    // Publish complete First Breath native store (PHXEM001 f32 + PHXTQ001 4-bit + passport)
    let store_path = out_dir.join("first-breath-wild-body.sqlite");
    if store_path.exists() {
        fs::remove_file(&store_path)?;
    }
    let scratch_dir = out_dir.join("_build_scratch");
    if scratch_dir.exists() {
        fs::remove_dir_all(&scratch_dir)?;
    }
    let mut organ = NativeVectorOrgan::open(&store_path)?;
    organ.database_mut().apply_change(&ChangeSet {
        commit_id: "wild-body-admission-source-import-v1".into(),
        idempotency_key: "wild-body-admission-source-import-v1".into(),
        resources,
        relations: Vec::new(),
    })?;
    let input = GenerationInput {
        label: "wild-body-admission-v01".into(),
        space: space.clone(),
        bits: 4,
        retention: Retention::ExactBacked,
        occurrences,
        vectors: vectors.clone(),
    };
    let built = build_generation(organ.database(), &input, &scratch_dir)?;
    let publication = publish_generation(organ.database_mut(), &built)?;
    let inspection = organ.inspect(&publication.generation)?;
    let passport = inspection.passport.ok_or("published passport unavailable")?;
    if scratch_dir.exists() {
        fs::remove_dir_all(&scratch_dir)?;
    }

    // Extract raw PHXTQ001/v1/4-bit quantized blob directly from published organ store
    let tq4_rev = organ.database().get_revision(&passport.quantized.representation)?;
    fs::write(out_dir.join("vectors_tq4.bin"), &tq4_rev.payload)?;

    let passport_bytes = serde_json::to_vec_pretty(&passport)?;
    fs::write(out_dir.join("generation_passport.json"), &passport_bytes)?;

    {
        let mut mf = fs::File::create(out_dir.join("vectors_manifest.jsonl"))?;
        for line in &manifest_lines {
            writeln!(mf, "{}", serde_json::to_string(line)?)?;
        }
    }

    // Embed all W1 queries and record Approximate (TQ4), ShortlistExactRefined (depth=64),
    // and full Exact f32 ground truth top-K observations!
    organ.activate(&publication.generation, Profile::Refined, ReadPolicy::RequireCurrent)?;
    let req_space_id = space.id()?;
    let mut q_vec_bytes = Vec::with_capacity(spec.w1_queries.len() * dim * 4);
    let mut obs_file = fs::File::create(out_dir.join("w1_numerical_observations.jsonl"))?;
    let mut q_manifest = Vec::with_capacity(spec.w1_queries.len());

    for (qi, wq) in spec.w1_queries.iter().enumerate() {
        let qv = plug.embed_query(&wq.query)?;
        for &v in &qv {
            q_vec_bytes.extend_from_slice(&v.to_le_bytes());
        }
        let top_k = wq.top_k.clamp(1, 32);
        let approx = organ.acquire(&AcquisitionRequest {
            space: req_space_id,
            query: qv.clone(),
            top_k,
            mode: AcquisitionMode::Approximate,
            policy: ReadPolicy::RequireCurrent,
            denied_sources: HashSet::new(),
        })?;
        let refined = organ.acquire(&AcquisitionRequest {
            space: req_space_id,
            query: qv.clone(),
            top_k,
            mode: AcquisitionMode::ShortlistExactRefined { depth: 64.min(count) },
            policy: ReadPolicy::RequireCurrent,
            denied_sources: HashSet::new(),
        })?;
        // Compute exhaustive exact f32 inner-product ground truth
        let mut exact_scores: Vec<(usize, f32)> = (0..count)
            .map(|row| {
                let slice = &vectors[row * dim..(row + 1) * dim];
                let dot: f32 = slice.iter().zip(qv.iter()).map(|(a, b)| a * b).sum();
                (row, dot)
            })
            .collect();
        exact_scores.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
        exact_scores.truncate(top_k);

        let exact_hits: Vec<_> = exact_scores
            .iter()
            .enumerate()
            .map(|(rk, &(row, sc))| {
                let r = &spec.records[row];
                json!({
                    "rank": rk + 1,
                    "row_index": row,
                    "domain_id": r.key.domain_id,
                    "local_id": r.key.local_id,
                    "revision_id": r.revision_id,
                    "score": sc,
                })
            })
            .collect();

        let map_hits = |hits: &[memory_ascent_vector::AcquisitionHit]| -> Vec<_> {
            hits.iter()
                .map(|h| {
                    let row = h.ordinal as usize;
                    let r = &spec.records[row];
                    json!({
                        "rank": h.rank,
                        "row_index": row,
                        "domain_id": r.key.domain_id,
                        "local_id": r.key.local_id,
                        "revision_id": r.revision_id,
                        "score": h.score,
                    })
                })
                .collect()
        };
        let approx_ids: Vec<usize> = approx.hits.iter().map(|h| h.ordinal as usize).collect();
        let refined_ids: Vec<usize> = refined.hits.iter().map(|h| h.ordinal as usize).collect();
        let exact_ids: Vec<usize> = exact_scores.iter().map(|&(r, _)| r).collect();
        let approx_matches_exact_order = approx_ids == exact_ids;
        let refined_matches_exact_order = refined_ids == exact_ids;
        let top1_changed_by_refinement = approx_ids.first() != exact_ids.first();

        writeln!(
            obs_file,
            "{}",
            serde_json::to_string(&json!({
                "task_id": wq.task_id,
                "query_index": qi,
                "query": wq.query,
                "top_k": top_k,
                "generation_id": passport.generation_id,
                "space_id": plug.space_id_hex,
                "approximate_tq4_hits": map_hits(&approx.hits),
                "refined_shortlist64_hits": map_hits(&refined.hits),
                "exact_f32_hits": exact_hits,
                "approx_matches_exact_order": approx_matches_exact_order,
                "refined_matches_exact_order": refined_matches_exact_order,
                "top1_changed_by_refinement": top1_changed_by_refinement,
            }))?
        )?;
        q_manifest.push(json!({
            "query_index": qi,
            "task_id": wq.task_id,
            "query": wq.query,
            "top_k": top_k,
        }));
    }
    let _ = organ.release();
    fs::write(out_dir.join("w1_query_vectors_f32.bin"), &q_vec_bytes)?;
    fs::write(
        out_dir.join("w1_query_vectors_manifest.json"),
        serde_json::to_vec_pretty(&q_manifest)?,
    )?;

    println!(
        "{}",
        json!({
            "status": "ok",
            "rows": count,
            "dimension": dim,
            "generation_id": passport.generation_id,
            "space_id": plug.space_id_hex,
            "w1_queries": spec.w1_queries.len(),
            "store_path": store_path,
        })
    );
    Ok(())
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    run()
}
