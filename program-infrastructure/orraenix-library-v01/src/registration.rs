use super::*;
use sha2::{Digest, Sha256};
const SERVICE: &str = "orraenix-library-registrar-v1";

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Pin {
    local_id: String,
    revision_id: String,
}
#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Submission {
    campaign: String,
    attempt: String,
    status: String,
    sources: Vec<Pin>,
}

fn slug(s: &str) -> bool {
    (1..=64).contains(&s.len())
        && s.bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"_-.".contains(&b))
}
fn digest(b: &[u8]) -> String {
    format!("{:x}", Sha256::digest(b))
}
pub(super) fn validate(args: &Value) -> Outcome<()> {
    parse(args).map(|_| ())
}
fn parse(args: &Value) -> Outcome<Submission> {
    let op = arg::<String>(args, "operation_id")?;
    let id = arg::<String>(args, "local_id")?;
    let text = arg::<String>(args, "text")?;
    let s: Submission = serde_json::from_str(&text)?;
    if args["domain"] != "notebook"
        || args.get("library_registration").is_some_and(|x| x != true)
        || s.sources.iter().any(|p| {
            p.local_id.is_empty()
                || p.local_id.len() > 256
                || p.revision_id.is_empty()
                || p.revision_id.len() > 256
        })
        || args["shared"] != true
        || !slug(&op)
        || id != format!("library-request-{op}")
        || args["title"] != "Library registration"
        || !slug(&s.campaign)
        || !slug(&s.attempt)
        || !(1..=15).contains(&s.sources.len())
        || !matches!(
            s.status.as_str(),
            "completed" | "failed" | "partial" | "aborted" | "null" | "superseded"
        )
        || text.len() > 4096
        || args.as_object().unwrap().keys().any(|k| {
            !matches!(
                k.as_str(),
                "domain"
                    | "operation_id"
                    | "local_id"
                    | "title"
                    | "shared"
                    | "text"
                    | "library_registration"
            )
        })
    {
        return Err("invalid registration".into());
    }
    Ok(s)
}
impl Workspace {
    pub(super) fn submit(&mut self, actor: &RequestActor, args: &Value) -> Outcome<Value> {
        let op = arg::<String>(args, "operation_id")?;
        let text = arg::<String>(args, "text")?;
        let s = parse(args)?;
        let reader = self.actor("library")?;
        let service = RequestActor {
            domain_id: "library".into(),
            principal_id: SERVICE.into(),
        };
        self.db.can_actor_write(&service, "library")?;
        let mut seen = BTreeSet::new();
        let mut evidence = Vec::new();
        for pin in &s.sources {
            if !seen.insert(&pin.local_id) || pin.local_id.starts_with("library-request-") {
                return Err("duplicate or recursive reference".into());
            }
            let r = RecordRef {
                key: RecordKey::new("notebook", &pin.local_id),
                revision_id: pin.revision_id.clone(),
            };
            let m = self.db.inspect_record(actor, &r)?;
            if !m.is_current
                || m.access_tier != AccessTier::DomainShared
                || !matches!(m.lifecycle, Lifecycle::Working | Lifecycle::Proposed)
            {
                return Err("shared current sources required".into());
            }
            let source = self.db.read_record(actor, &r)?;
            if digest(&source.payload) != m.payload_digest {
                return Err("source mismatch".into());
            }
            evidence.push(
                json!({"reference":r,"bytes":m.payload_length,"sha256":m.payload_digest,
    "author":m.owner_principal_id,"commit_id":m.created_commit_id}),
            );
        }
        // Explicit Notebook request is the durable retry record. Native publish checks
        // the entire mutation on idempotent replay, including the payload and actor.
        let request = self.publish_text("document_publish", actor, args)?;
        let req: RecordRef = arg(&request, "reference")?;
        let saved = self.db.read_record(actor, &req)?;
        if saved.payload != text.as_bytes() || !self.db.inspect_record(actor, &req)?.is_current {
            return Err("request mismatch".into());
        }
        let key = digest(&serde_json::to_vec(&(
            "library-v1",
            &actor.principal_id,
            &op,
        ))?);
        let run_id = format!("research:run:{}:{}:{}", &s.campaign, &s.attempt, &key[..20]);
        let mut records = Vec::new();
        let mut links = Vec::new();
        let mut refs = Vec::new();
        let mut hashes = Vec::new();
        for (i, meta) in std::iter::once(json!({"request":req,"submitted_by":actor.principal_id,
   "status":s.status,"attempt":s.attempt,"campaign":s.campaign,"scientific_qualification":"HOLD",
   "review":"agent-reported","retention":"metadata_only","sources":evidence}))
        .chain(evidence.into_iter())
        .enumerate()
        {
            let local = if i == 0 {
                run_id.clone()
            } else {
                format!("research:artifact:{key}-{i}")
            };
            let r = RecordRef {
                key: RecordKey::new("library", &local),
                revision_id: format!("r-lib-{key}-{i}"),
            };
            let payload = serde_json::to_vec(&meta)?;
            let hash = digest(&payload);
            let family = if i == 0 {
                json!({"family":"scientific","record":{"kind":"run","status":"proposed","campaign_id":s.campaign,"attempt_id":s.attempt}})
            } else {
                json!({"family":"source","record":{"kind":"document","media_type":"application/json","source_digest":hash}})
            };
            let envelope: RecordEnvelope = serde_json::from_value(
                json!({"schema_version":1,"lifecycle":"proposed","access_tier":"domain_shared","owner_principal_id":SERVICE,
   "family_data":family,"title":format!("{} / {} / {} / {}",s.campaign,s.attempt,s.status,i)}),
            )?;
            records.push(RecordMutation {
                key: r.key.clone(),
                revision_id: r.revision_id.clone(),
                expected_current_revision_id: None,
                format_id: "text/utf-8".into(),
                schema_id: "orraenix/research-registration/v1".into(),
                payload,
                envelope,
                source_bindings: vec![],
                temporal_coordinates: vec![],
            });
            if i > 0 {
                links.push(MemoryRelationInput {
                    relation_id: format!("link-{key}-{i}"),
                    relation_kind: "relates_to".into(),
                    from: refs.first().cloned().ok_or("missing run")?,
                    to: r.clone(),
                    rationale: "Submitted evidence metadata".into(),
                })
            }
            refs.push(r);
            hashes.push(hash);
        }
        let change = TypedChangeSet {
            commit_id: format!("c-lib-{key}"),
            idempotency_key: format!("lib-{key}"),
            records,
            relations: links,
            cross_domain_grants: vec![],
            external_references: vec![],
            legacy_mappings: vec![],
        };
        let receipt = self.db.publish(&service, &change)?;
        for (r, h) in refs.iter().zip(&hashes) {
            let v = self.db.read_record(&reader, r)?;
            if digest(&v.payload) != *h
                || v.created_commit_id != receipt.commit_id
                || v.envelope.lifecycle != Lifecycle::Proposed
            {
                return Err("readback mismatch".into());
            }
        }
        Ok(
            json!({"request":request,"reference":refs[0],"records":refs,"sha256":hashes,"commit_id":receipt.commit_id,
   "replayed":receipt.replayed,"verified":true,"lifecycle":"proposed","scientific_qualification":"HOLD"}),
        )
    }
}
