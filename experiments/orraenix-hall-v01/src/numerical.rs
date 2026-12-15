use super::*;
use memory_ascent_bc1::RevisionRef as VectorRevisionRef;
use memory_ascent_vector::{
    AcquisitionMode, AcquisitionRequest, NativeVectorOrgan, NumericalSpaceId, Profile, ReadPolicy,
    ValidityState, identity::parse_hex32,
};
use orraea_recall::PlugConfig;
use serde::Deserialize;
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeSet, HashMap, HashSet},
    time::Instant,
};

const MAX_ROWS: usize = 4096;
const MAX_TOP_K: usize = 128;
const MAX_RESOLVED_BYTES: usize = 65_536;
const MAX_RETURNED_SOURCE_BYTES: usize = 16_384;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct FirstBreathConfig {
    store_path: Option<PathBuf>,
    #[serde(default)]
    hall: Vec<PinnedGeneration>,
    generations: std::collections::BTreeMap<String, PinnedGeneration>,
}

#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
struct PinnedGeneration {
    resource_id: String,
    revision_id: String,
    generation_id: String,
    space_id: String,
    profile: String,
    store_path: Option<PathBuf>,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct RequestedGeneration {
    resource_id: String,
    revision_id: String,
    generation_id: String,
}

impl Workspace {
    pub(super) fn first_breath_recall_lane(
        &mut self,
        domain: &str,
        query: &str,
        top_k: usize,
    ) -> Value {
        let Some(pinned) = self
            .config
            .first_breath
            .as_ref()
            .and_then(|config| config.generations.get(domain))
        else {
            return unavailable("No approved First Breath generation is admitted for this domain.");
        };
        let args = json!({
            "domain": domain,
            "generation": {
                "resource_id": pinned.resource_id,
                "revision_id": pinned.revision_id,
                "generation_id": pinned.generation_id,
            },
            "query": query,
            "top_k": top_k.clamp(1, MAX_TOP_K),
            "mode": "approximate",
        });
        match self.numerical_search(&args) {
            Ok(result) => result,
            Err(_) => json!({"schema":"orraenix.numerical_search/v1","status":"unavailable",
                "complete":false,"stage":"execution","reason":"First Breath request did not complete."}),
        }
    }

    pub(super) fn numerical_search(&mut self, args: &Value) -> Outcome<Value> {
        let domain: String = arg(args, "domain")?;
        let actor = self.actor(&domain)?;
        let mut vector = None;
        if domain != "foxglove"
            || self
                .config
                .first_breath
                .as_ref()
                .is_none_or(|c| c.hall.is_empty())
        {
            return self.one_store(args, None, &mut vector);
        }
        let cfg = self.config.first_breath.as_ref().unwrap();
        let pins = cfg.hall.clone();
        let set = cfg.generations.get("foxglove").ok_or("missing Hall set")?;
        let requested: RequestedGeneration = arg(args, "generation")?;
        let mut hash = Sha256::new();
        let partitions = pins.len();
        if !(1..=32).contains(&partitions) {
            return Err("invalid Hall partition count".into());
        }
        for pin in &pins {
            if pin.space_id != set.space_id
                || pin.profile != set.profile
                || pin.store_path.is_none()
            {
                return Err("incompatible Hall partition".into());
            }
            hash.update(format!(
                "{}\n{}\n{}\n",
                pin.resource_id, pin.revision_id, pin.generation_id
            ));
        }
        if format!("{:x}", hash.finalize()) != set.generation_id {
            return Err("Hall set identity mismatch".into());
        }
        if requested.generation_id != set.generation_id
            || requested.resource_id != set.resource_id
            || requested.revision_id != set.revision_id
        {
            return Ok(json!({"status":"stale","stage":"generation_binding","complete":false}));
        }
        let started = Instant::now();
        let k: usize = arg(args, "top_k")?;
        let include = opt::<bool>(args, "include_source")?.unwrap_or(false);
        let cap = opt::<usize>(args, "max_source_bytes")?.unwrap_or(4096);
        if cap > MAX_RETURNED_SOURCE_BYTES {
            return Err("max_source_bytes exceeds 16384".into());
        }
        let mut sub = args.clone();
        sub["include_source"] = json!(false);
        let mut hits = Vec::new();
        let mut parts = Vec::new();
        let mut omitted = 0u64;
        let mut verified = 0u64;
        for pin in pins {
            sub["generation"] = json!({"generation_id":pin.generation_id,"resource_id":pin.resource_id,"revision_id":pin.revision_id});
            let mut reply = self.one_store(&sub, Some(pin), &mut vector)?;
            if !matches!(reply["status"].as_str(), Some("complete" | "partial")) {
                return Ok(
                    json!({"status":"unavailable","stage":"hall_partition","complete":false,"failure":reply}),
                );
            }
            omitted += reply["omissions"].as_u64().unwrap_or(0);
            verified += reply["resolved_bytes_verified"].as_u64().unwrap_or(0);
            for mut item in reply["hits"]
                .as_array_mut()
                .ok_or("missing results")?
                .drain(..)
            {
                if item["status"] != "resolved" {
                    continue;
                }
                item["partition_generation"] = sub["generation"]["generation_id"].clone();
                item["partition_rank"] = item["rank"].clone();
                hits.push(item);
            }
            if reply["acquisition"]["score_direction"] != "higher_is_better" {
                return Err("incompatible score direction".into());
            }
            parts.push(json!({"generation":sub["generation"],"release":reply["release"],"acquisition":reply["acquisition"]}));
        }
        // Stable sort preserves book order and native rank on equal scores.
        hits.sort_by(|a, b| {
            b["score"]
                .as_f64()
                .partial_cmp(&a["score"].as_f64())
                .unwrap()
        });
        hits.truncate(k);
        let mut bytes = 0;
        for (i, h) in hits.iter_mut().enumerate() {
            let r: RecordRef = serde_json::from_value(h["source"].clone())?;
            if !self.db.inspect_record(&actor, &r)?.is_current {
                return Err("stale Hall hit".into());
            }
            h["rank"] = json!(i + 1);
            if include {
                let start = h["start_byte"].as_u64().ok_or("missing start")? as usize;
                let end = h["end_byte"].as_u64().ok_or("missing end")? as usize;
                let len = end.checked_sub(start).ok_or("invalid interval")?;
                if len > cap - bytes {
                    omitted += 1;
                    h["source_status"] = json!("budget_exhausted");
                    continue;
                }
                let row = self.db.get_revision(&orraea_foundation::RevisionRef::new(
                    r.key.physical_id(),
                    r.revision_id,
                ))?;
                let data = row.payload.get(start..end).ok_or("invalid source range")?;
                if format!("{:x}", Sha256::digest(data)) != h["evidence_sha256"] {
                    return Err("source digest mismatch".into());
                }
                h["source_text"] = json!(std::str::from_utf8(data)?);
                bytes += len;
            }
        }
        Ok(
            json!({"schema":"orraenix.numerical_search/hall-v1","generation":requested,"status":if omitted==0{"complete"}else{"partial"},"complete":omitted==0,"hits":hits,"partitions":parts,"omissions":omitted,"source_bytes_returned":bytes,"resolved_bytes_verified":verified,"work_ms":started.elapsed().as_millis(),"release":{"partitions":partitions,"database_changed":false},"limitations":["Approximate acquisition or exact refinement within each partition shortlist. No exhaustive ranking claim. Depth and 64 KiB resolution cap apply per partition."]}),
        )
    }
    fn one_store(
        &mut self,
        args: &Value,
        partition: Option<PinnedGeneration>,
        vector: &mut Option<Vec<f32>>,
    ) -> Outcome<Value> {
        let started = Instant::now();
        let domain: String = arg(args, "domain")?;
        let _actor = self.actor(&domain)?;
        let query: String = arg(args, "query")?;
        if query.trim().is_empty() || query.len() > 4096 {
            return Err("query must contain 1 to 4096 UTF-8 bytes".into());
        }
        let requested: RequestedGeneration = arg(args, "generation")?;
        let top_k: usize = arg(args, "top_k")?;
        if !(1..=MAX_TOP_K).contains(&top_k) {
            return Err("top_k must be between 1 and 128".into());
        }
        let mode: String = arg(args, "mode")?;
        let depth: Option<usize> = opt(args, "depth")?;
        let include_source = opt::<bool>(args, "include_source")?.unwrap_or(false);
        let max_source_bytes = opt::<usize>(args, "max_source_bytes")?.unwrap_or(4096);
        if max_source_bytes > MAX_RETURNED_SOURCE_BYTES {
            return Err("max_source_bytes must not exceed 16384".into());
        }
        let acquisition_mode = match mode.as_str() {
            "approximate" if depth.is_none() => AcquisitionMode::Approximate,
            "approximate" => return Err("depth applies only to shortlist_exact_refined".into()),
            "shortlist_exact_refined" => {
                let depth = depth.ok_or("depth is required for shortlist_exact_refined")?;
                if !(1..=512).contains(&depth) {
                    return Err("depth must be between 1 and 512".into());
                }
                AcquisitionMode::ShortlistExactRefined { depth }
            }
            _ => return Err("unsupported First Breath acquisition mode".into()),
        };

        let Some(config) = self.config.first_breath.as_ref() else {
            return Ok(unavailable("No approved First Breath store is configured."));
        };
        let Some(pinned) = partition.or_else(|| config.generations.get(&domain).cloned()) else {
            return Ok(unavailable(
                "No First Breath generation is admitted for this domain.",
            ));
        };
        if pinned.resource_id != requested.resource_id
            || pinned.revision_id != requested.revision_id
            || pinned.generation_id != requested.generation_id
        {
            return Ok(
                json!({"schema":"orraenix.numerical_search/v1","status":"stale",
                "complete":false,"stage":"generation_binding","permission":"not_evaluated"}),
            );
        }
        let Some(store_path) = pinned.store_path.as_ref().or(config.store_path.as_ref()) else {
            return Ok(unavailable(
                "The admitted First Breath store is unavailable.",
            ));
        };
        if !store_path.is_absolute() || !store_path.is_file() {
            return Ok(unavailable(
                "The admitted First Breath store is unavailable.",
            ));
        }
        if self
            .numerical
            .as_ref()
            .is_none_or(|(open, _)| open != store_path)
        {
            self.numerical = Some(match NativeVectorOrgan::open(store_path) {
                Ok(organ) => (store_path.clone(), organ),
                Err(_) => {
                    return Ok(unavailable(
                        "The admitted First Breath store could not be opened.",
                    ));
                }
            });
        }
        let generation =
            VectorRevisionRef::new(pinned.resource_id.clone(), pinned.revision_id.clone());
        let inspection = match self.numerical.as_ref().unwrap().1.inspect(&generation) {
            Ok(inspection) => inspection,
            Err(_) => return Ok(unavailable("First Breath generation inspection failed.")),
        };
        if inspection.state != ValidityState::Current {
            return Ok(
                json!({"schema":"orraenix.numerical_search/v1","status":state_name(inspection.state),
                "complete":false,"stage":"generation_inspection","generation":requested,
                "reason":"Pinned generation is not current and readable."}),
            );
        }
        let Some(passport) = inspection.passport else {
            return Ok(
                json!({"schema":"orraenix.numerical_search/v1","status":"invalid",
                "complete":false,"stage":"generation_inspection","reason":"Verified passport unavailable."}),
            );
        };
        if passport.generation_id != pinned.generation_id
            || passport.space_id != pinned.space_id
            || passport.rows == 0
            || passport.rows > MAX_ROWS
            || passport.entries.len() != passport.rows
        {
            return Ok(
                json!({"schema":"orraenix.numerical_search/v1","status":"invalid",
                "complete":false,"stage":"generation_binding","reason":"Generation identity or row bounds differ from the host pin."}),
            );
        }
        let requested_space = match parse_hex32(&pinned.space_id) {
            Ok(bytes) => NumericalSpaceId(bytes),
            Err(_) => {
                return Ok(
                    json!({"schema":"orraenix.numerical_search/v1","status":"invalid",
                "complete":false,"stage":"space_binding","reason":"Pinned numerical space is malformed."}),
                );
            }
        };

        // Permission is derived from the authenticated host principal, never from tool arguments.
        // Filter the complete generation before any candidate score or identity can escape.
        let mut denied = HashSet::new();
        let mut checked = HashSet::new();
        let mut authorized = HashSet::new();
        let mut source_digests = HashMap::new();
        for entry in &passport.entries {
            if !checked.insert(entry.source.clone()) {
                continue;
            }
            let Some((source_domain, local_id)) =
                host_record_identity(&entry.source.resource_id, &self.config.domains)
            else {
                denied.insert(entry.source.clone());
                continue;
            };
            if source_domain != domain {
                denied.insert(entry.source.clone());
                continue;
            }
            let source_actor = RequestActor {
                domain_id: source_domain.to_owned(),
                principal_id: self.config.principal.clone(),
            };
            let reference = RecordRef {
                key: RecordKey::new(source_domain, local_id),
                revision_id: entry.source.revision_id.clone(),
            };
            match self.db.inspect_record(&source_actor, &reference) {
                Ok(info)
                    if info.is_current && info.payload_digest == entry.source_payload_sha256 =>
                {
                    authorized.insert(entry.source.clone());
                    source_digests.insert(entry.source.clone(), info.payload_digest);
                }
                _ => {
                    denied.insert(entry.source.clone());
                }
            }
        }

        let Some(pipe_name) = self.config.numerical_pipe.clone() else {
            return Ok(unavailable("The matching query encoder is not configured."));
        };
        if self.plug.is_none() {
            match PlugConnection::connect(&PlugConfig {
                pipe_name,
                ..Default::default()
            }) {
                Ok(connection) => self.plug = Some(connection),
                Err(_) => return Ok(unavailable("The matching query encoder is unavailable.")),
            }
        }
        let plug = self.plug.as_mut().unwrap();
        if plug.space_id_hex != pinned.space_id {
            return Ok(
                json!({"schema":"orraenix.numerical_search/v1","status":"stale",
                "complete":false,"stage":"space_binding","reason":"Query encoder and generation use different numerical spaces."}),
            );
        }
        let query_vector = if let Some(v) = vector.as_ref() {
            v.clone()
        } else {
            match plug.embed_query(&query) {
                Ok(v) => {
                    *vector = Some(v.clone());
                    v
                }
                Err(_) => {
                    return Ok(unavailable(
                        "Query embedding failed; no numerical search was run.",
                    ));
                }
            }
        };

        let profile = match pinned.profile.as_str() {
            "compact" => Profile::Compact,
            "refined" => Profile::Refined,
            _ => {
                return Ok(
                    json!({"schema":"orraenix.numerical_search/v1","status":"invalid",
                "complete":false,"stage":"host_configuration","reason":"Unsupported First Breath profile."}),
                );
            }
        };
        let started_activation = match self.numerical.as_mut().unwrap().1.activate(
            &generation,
            profile,
            ReadPolicy::RequireCurrent,
        ) {
            Ok(report) => report,
            Err(_) => {
                return Ok(
                    json!({"schema":"orraenix.numerical_search/v1","status":"unavailable",
                "complete":false,"stage":"activation","reason":"Pinned generation refused activation."}),
                );
            }
        };

        let organ = &mut self.numerical.as_mut().unwrap().1;
        let db = &self.db;
        let result: Outcome<Value> = (|| {
            let acquisition = organ.acquire(&AcquisitionRequest {
                space: requested_space,
                query: query_vector,
                top_k,
                mode: acquisition_mode,
                policy: ReadPolicy::RequireCurrent,
                denied_sources: denied.clone(),
            })?;
            let mut hits = Vec::with_capacity(acquisition.hits.len());
            let mut partial = false;
            let mut resolved_bytes = 0usize;
            let mut returned_bytes = 0usize;
            let mut omissions = 0usize;
            for hit in &acquisition.hits {
                let Some(entry) = passport.entries.get(hit.ordinal as usize) else {
                    return Err("First Breath hit ordinal is outside its pinned passport".into());
                };
                if entry.ordinal != hit.ordinal
                    || entry.source != hit.source
                    || !authorized.contains(&entry.source)
                {
                    partial = true;
                    omissions += 1;
                    continue;
                }
                let span_len = usize::try_from(entry.end.saturating_sub(entry.start))?;
                if span_len > 16_384 || resolved_bytes.saturating_add(span_len) > MAX_RESOLVED_BYTES
                {
                    partial = true;
                    omissions += 1;
                    hits.push(json!({"rank":hit.rank,"status":"budget_exhausted"}));
                    continue;
                }
                let (source_domain, local_id) =
                    host_record_identity(&hit.source.resource_id, &self.config.domains)
                        .ok_or("authorized First Breath source lost its host identity")?;
                let source_actor = RequestActor {
                    domain_id: source_domain.to_owned(),
                    principal_id: self.config.principal.clone(),
                };
                let host_reference = RecordRef {
                    key: RecordKey::new(source_domain, local_id),
                    revision_id: hit.source.revision_id.clone(),
                };
                let source_info = match db.inspect_record(&source_actor, &host_reference) {
                    Ok(info)
                        if info.is_current
                            && source_digests.get(&hit.source) == Some(&info.payload_digest)
                            && info.payload_digest == entry.source_payload_sha256 =>
                    {
                        info
                    }
                    _ => {
                        partial = true;
                        omissions += 1;
                        continue;
                    }
                };
                let _ = source_info;
                let resolved = match organ.resolve(
                    &generation,
                    hit.ordinal,
                    ReadPolicy::RequireCurrent,
                    &denied,
                ) {
                    Ok(resolved) => resolved,
                    Err(_) => {
                        partial = true;
                        omissions += 1;
                        continue;
                    }
                };
                let source_revision = db.get_revision(&orraea_foundation::RevisionRef::new(
                    hit.source.resource_id.clone(),
                    hit.source.revision_id.clone(),
                ))?;
                let start = usize::try_from(entry.start)?;
                let end = usize::try_from(entry.end)?;
                let source_slice = source_revision
                    .payload
                    .get(start..end)
                    .ok_or("First Breath interval is outside the authorized host revision")?;
                if std::str::from_utf8(source_slice).is_err()
                    || source_slice != resolved.evidence.as_bytes()
                    || format!("{:x}", Sha256::digest(resolved.evidence.as_bytes()))
                        != resolved.evidence_sha256
                {
                    return Err("First Breath and host source interval integrity mismatch".into());
                }
                resolved_bytes = resolved_bytes.saturating_add(span_len);
                let mut item = json!({"rank":hit.rank,"status":"resolved",
                    "occurrence_id":hit.occurrence_id,"source":host_reference,
                    "start_byte":hit.start,"end_byte":hit.end,"score_bits":hit.score_bits,
                    "score":hit.score,"evidence_sha256":resolved.evidence_sha256});
                if include_source {
                    if returned_bytes.saturating_add(span_len) <= max_source_bytes {
                        returned_bytes += span_len;
                        item["source_text"] = json!(resolved.evidence);
                    } else {
                        item["source_status"] = json!("budget_exhausted");
                        partial = true;
                        omissions += 1;
                    }
                }
                hits.push(item);
            }
            let mut acquisition = serde_json::to_value(acquisition)?;
            // Only hits rechecked by the host above may be delivered.
            acquisition
                .as_object_mut()
                .ok_or("invalid acquisition receipt")?
                .remove("hits");
            Ok(
                json!({"hits":hits,"acquisition":acquisition,"omissions":omissions,
                "resolved_bytes_verified":resolved_bytes,"source_bytes_returned":returned_bytes,
                "permission":"derived_from_authenticated_actor_and_rechecked_before_delivery",
                "complete":!partial}),
            )
        })();
        let release = self.numerical.as_mut().unwrap().1.release();
        if release.database_changed
            || self
                .numerical
                .as_ref()
                .unwrap()
                .1
                .active_generation()
                .is_some()
        {
            return Err("First Breath release did not return the organ to dormancy".into());
        }
        let result = result?;
        let complete = result["complete"].as_bool().unwrap_or(false);
        Ok(json!({"schema":"orraenix.numerical_search/v1",
            "status":if complete {"complete"} else {"partial"},
            "generation":requested,"activation":started_activation,
            "release":release,"work_ms":started.elapsed().as_millis(),
            "hits":result["hits"],"acquisition":result["acquisition"],
            "omissions":result["omissions"],"resolved_bytes_verified":result["resolved_bytes_verified"],
            "source_bytes_returned":result["source_bytes_returned"],
            "permission":result["permission"],"complete":complete,
            "limitations":["First Breath approximate and shortlist completeness are reported by the native acquisition receipt.",
                "This actor-derived source check does not create authority or semantic entailment."]}))
    }
}

fn unavailable(message: &str) -> Value {
    json!({"schema":"orraenix.numerical_search/v1","status":"unavailable",
        "complete":false,"stage":"activation_preflight","reason":message})
}

fn state_name(state: ValidityState) -> &'static str {
    match state {
        ValidityState::Current => "complete",
        ValidityState::Stale => "stale",
        ValidityState::Unavailable => "unavailable",
        ValidityState::Invalid => "invalid",
    }
}

fn host_record_identity<'a>(
    resource_id: &'a str,
    admitted_domains: &'a BTreeSet<String>,
) -> Option<(&'a str, &'a str)> {
    admitted_domains.iter().find_map(|domain| {
        resource_id
            .strip_prefix(domain)
            .and_then(|tail| tail.strip_prefix("::"))
            .filter(|local_id| !local_id.is_empty() && local_id.len() <= 256)
            .map(|local_id| (domain.as_str(), local_id))
    })
}
