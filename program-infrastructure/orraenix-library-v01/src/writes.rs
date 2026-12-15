use super::*;
use sha2::{Digest, Sha256};

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ProposalEvidence {
    reference: RecordRef,
    binding_id: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ConnectionProposal {
    local_id: String,
    title: String,
    operation_id: String,
    relation_kind: String,
    rationale: String,
    from: RecordRef,
    to: RecordRef,
    evidence: Vec<ProposalEvidence>,
    shared: bool,
}

impl Workspace {
    pub(super) fn write(
        &mut self,
        name: &str,
        actor: &RequestActor,
        args: &Value,
    ) -> Outcome<Value> {
        if !self.config.writable.contains(&actor.domain_id) {
            return Err(DatabaseError::PermissionDenied(
                "workspace has no write scope here".into(),
            )
            .into());
        }
        self.db.can_actor_write(actor, &actor.domain_id)?;
        macro_rules! capsule {
            ($ty:ty,$op:ident) => {{
                let r: $ty = arg(args, "request")?;
                if r.key.domain_id != actor.domain_id {
                    return Err("capsule domain mismatch".into());
                }
                out(self.db.$op(actor, &r)?)
            }};
        }
        match name {
            "research_publish" => self.publish_research(actor, args),
            "document_publish" if args.get("library_registration").is_some()
                || (args["title"]=="Library registration" && args["local_id"].as_str().is_some_and(|id|id.starts_with("library-request-"))) => {
                if args.get("library_registration").is_some_and(|flag|flag!=true) {return Err("explicit library submission required".into())}
                let mut submission=args.clone();
                submission["library_registration"]=json!(true);
                self.submit(actor,&submission)
            }
            "connection_propose" => self.connection_propose(actor, args),
            "lifeboat_create" => capsule!(CapsuleCreateRequest, capsule_create),
            "lifeboat_update" => capsule!(CapsuleUpdateRequest, capsule_update),
            "lifeboat_checkpoint" => capsule!(CapsuleCheckpointRequest, capsule_checkpoint),
            "lifeboat_prune" => capsule!(CapsulePruneRequest, capsule_prune),
            "lifeboat_archive" => capsule!(CapsuleArchiveRequest, capsule_archive),
            "lifeboat_fork" => {
                let r: CapsuleForkRequest = arg(args, "request")?;
                self.check_domain(&r.source.key.domain_id)?;
                if r.target_key.domain_id != actor.domain_id {
                    return Err("capsule fork target domain mismatch".into());
                }
                out(self.db.capsule_fork(actor, &r)?)
            }
            "lifeboat_merge" => {
                let r: CapsuleMergeRequest = arg(args, "request")?;
                self.check_domain(&r.source_capsule.key.domain_id)?;
                if r.target_key.domain_id != actor.domain_id {
                    return Err("capsule merge target domain mismatch".into());
                }
                out(self.db.capsule_merge(actor, &r)?)
            }
            "capability_invoke" if self.config.allow_functional_execution => {
                let r: CapabilityInvocationInput = arg(args, "request")?;
                for item in r
                    .input_refs
                    .iter()
                    .chain(std::iter::once(&r.capability_ref))
                {
                    self.check_domain(&item.key.domain_id)?;
                }
                out(capability_invoke(&mut self.db, actor, &r)?)
            }
            "capability_invoke" => Err(DatabaseError::PermissionDenied(
                "functional execution is not enabled".into(),
            )
            .into()),
            "view_refresh" => {
                let id = arg::<String>(args, "local_id")?;
                let expected = arg::<String>(args, "expected_revision")?;
                let key = op_key(actor, &arg::<String>(args, "operation_id")?)?;
                out(view_refresh(
                    &mut self.db,
                    actor,
                    &id,
                    Some(&expected),
                    &key,
                )?)
            }
            "maintenance_tick" if self.config.allow_functional_execution => out(maintenance_tick(
                &mut self.db,
                actor,
                &MaintenanceTickOptions {
                    max_jobs: 4,
                    expected_watermark_unix_ms: None,
                    simulate_crash_before_commit_job_id: None,
                },
            )?),
            "document_patch" => self.patch_document(actor, args),
            "document_publish" | "working_observation" | "annotation_publish" | "agent_message" => {
                self.publish_text(name, actor, args)
            }
            _ => Err("operation unavailable".into()),
        }
    }

    fn connection_propose(&mut self, actor: &RequestActor, args: &Value) -> Outcome<Value> {
        if actor.domain_id != "notebook" {
            return Err("connection proposals are written to the Notebook domain".into());
        }
        let proposal: ConnectionProposal = arg(args, "request")?;
        if proposal.local_id.is_empty()
            || proposal.local_id.len() > 128
            || proposal.title.trim().is_empty()
            || proposal.title.len() > 256
            || proposal.relation_kind.trim().is_empty()
            || proposal.relation_kind.len() > 64
            || proposal.rationale.len() > 4_096
            || proposal.evidence.is_empty()
            || proposal.evidence.len() > 16
        {
            return Err(
                "proposal identity, text, relationship, or evidence count is outside bounds".into(),
            );
        }
        for reference in [&proposal.from, &proposal.to] {
            self.check_domain(&reference.key.domain_id)?;
            self.db.inspect_record(actor, reference)?;
        }

        let mut source_bindings = Vec::with_capacity(proposal.evidence.len());
        let mut evidence_refs = Vec::with_capacity(proposal.evidence.len());
        let mut binding_mappings = Vec::with_capacity(proposal.evidence.len());
        let mut evidence_bytes = 0usize;
        let evidence_count = proposal.evidence.len();
        let operation = op_key(actor, &proposal.operation_id)?;
        for (index, item) in proposal.evidence.iter().enumerate() {
            self.check_domain(&item.reference.key.domain_id)?;
            let record = self.db.read_record(actor, &item.reference)?;
            let binding = record
                .source_bindings
                .iter()
                .find(|binding| binding.binding_id == item.binding_id)
                .ok_or("proposal evidence binding unavailable")?;
            self.check_domain(&binding.source.key.domain_id)?;
            let data = self
                .db
                .read_source_span(actor, &item.reference, &item.binding_id)?;
            evidence_bytes = evidence_bytes.saturating_add(data.len());
            if evidence_bytes > 16_384 {
                return Err("proposal evidence exceeds the 16384-byte verification budget".into());
            }
            evidence_refs.push(json!({"reference":item.reference,"binding_id":item.binding_id}));
            // Source-binding IDs are globally unique in the native store. A proposal
            // must carry its own binding identity while preserving the exact source
            // revision and byte coordinates of the cited observation.
            let mut proposal_binding = binding.clone();
            proposal_binding.binding_id = format!("proposal-{operation}-{index}");
            binding_mappings.push(json!({
                "proposal_binding_id":proposal_binding.binding_id,
                "originating_reference":item.reference,
                "originating_binding_id":item.binding_id,
                "source":proposal_binding.source,
                "byte_start":proposal_binding.byte_start,
                "byte_end":proposal_binding.byte_end,
                "coordinate_kind":proposal_binding.coordinate_kind,
                "evidence_role":proposal_binding.evidence_role
            }));
            source_bindings.push(proposal_binding);
        }

        let key = RecordKey::new(&actor.domain_id, &proposal.local_id);
        let revision_id = format!("r-{operation}");
        let reference = RecordRef {
            key: key.clone(),
            revision_id: revision_id.clone(),
        };
        let payload = serde_json::to_vec(&json!({
            "schema":"orraenix.connection-proposal/v1",
            "status":"proposed",
            "canonical_promotion":false,
            "relation":{
                "kind":proposal.relation_kind,
                "from":proposal.from,
                "to":proposal.to,
                "rationale":proposal.rationale
            },
            "evidence":evidence_refs
        }))?;
        if payload.len() > 65_536 {
            return Err("serialized proposal exceeds the Notebook payload budget".into());
        }
        let receipt = self.db.publish(
            actor,
            &TypedChangeSet {
                commit_id: format!("c-{operation}"),
                idempotency_key: operation,
                records: vec![RecordMutation {
                    key,
                    revision_id,
                    expected_current_revision_id: None,
                    format_id: "application/json".into(),
                    schema_id: "orraenix/connection-proposal/v1".into(),
                    payload,
                    envelope: RecordEnvelope {
                        schema_version: 1,
                        lifecycle: Lifecycle::Working,
                        access_tier: if proposal.shared {
                            AccessTier::DomainShared
                        } else {
                            AccessTier::Private
                        },
                        owner_principal_id: actor.principal_id.clone(),
                        branch_id: None,
                        title: proposal.title,
                        family_data: FamilyData::Collaborative {
                            kind: CollaborativeKind::NotebookEntry,
                            author_id: actor.principal_id.clone(),
                            target: None,
                            review_state: None,
                            checkpoint: None,
                            obligation_state: None,
                            due_coordinate: None,
                        },
                        authority_evidence: None,
                        authority_rationale: None,
                    },
                    source_bindings,
                    temporal_coordinates: vec![],
                }],
                relations: vec![],
                cross_domain_grants: vec![],
                external_references: vec![],
                legacy_mappings: vec![],
            },
        )?;
        Ok(json!({
            "schema":"orraenix.connection-proposal-receipt/v1",
            "status":"proposed",
            "canonical_promotion":false,
            "reference":reference,
            "evidence_count":evidence_count,
            "evidence_bytes_verified":evidence_bytes,
            "source_binding_mappings":binding_mappings,
            "receipt":{"commit_id":receipt.commit_id,"replayed":receipt.replayed,
                "revisions_created":receipt.revisions_created}
        }))
    }

    fn publish_research(&mut self, actor: &RequestActor, args: &Value) -> Outcome<Value> {
        let mut change: TypedChangeSet = arg(args, "request")?;
        if change.records.is_empty()
            || change.records.len() > 16
            || change.relations.len() > 32
            || !change.cross_domain_grants.is_empty()
            || !change.external_references.is_empty()
            || !change.legacy_mappings.is_empty()
        {
            return Err(
                "research publication accepts bounded proposed records and explicit relations"
                    .into(),
            );
        }
        let op = op_key(actor, &change.idempotency_key)?;
        change.commit_id = format!("c-{op}");
        change.idempotency_key = op;
        let mut batch = std::collections::HashSet::new();
        for r in &change.records {
            if r.key.domain_id != actor.domain_id
                || r.envelope.owner_principal_id != actor.principal_id
                || r.envelope.lifecycle != Lifecycle::Proposed
                || r.envelope.authority_evidence.is_some()
                || r.envelope.access_tier == AccessTier::Sealed
                || r.payload.len() > 65_536
                || !matches!(
                    r.envelope.family_data.family(),
                    Family::Scientific
                        | Family::Source
                        | Family::Operational
                        | Family::Observation
                        | Family::Epistemic
                        | Family::Collaborative
                        | Family::Organizational
                        | Family::Evidential
                )
            {
                return Err(DatabaseError::PermissionDenied(
                    "research envelope outside admitted proposed publication scope".into(),
                )
                .into());
            }
            if let Some(expected) = &r.expected_current_revision_id {
                let p = RecordRef {
                    key: r.key.clone(),
                    revision_id: expected.clone(),
                };
                let old = self.db.inspect_record(actor, &p)?;
                if old.owner_principal_id != actor.principal_id
                    || old.lifecycle != Lifecycle::Proposed
                    || old.family != r.envelope.family_data.family()
                {
                    return Err(DatabaseError::PermissionDenied(
                        "predecessor is not an owned proposal of the same family".into(),
                    )
                    .into());
                }
            }
            batch.insert(RecordRef {
                key: r.key.clone(),
                revision_id: r.revision_id.clone(),
            });
        }
        for r in &change.records {
            for binding in &r.source_bindings {
                self.check_domain(&binding.source.key.domain_id)?;
                if !batch.contains(&binding.source) {
                    self.db.inspect_record(actor, &binding.source)?;
                }
            }
        }
        for relation in &change.relations {
            if relation.from.key.domain_id != actor.domain_id {
                return Err("relation origin must be in the publishing domain".into());
            }
            for endpoint in [&relation.from, &relation.to] {
                self.check_domain(&endpoint.key.domain_id)?;
                if !batch.contains(endpoint) {
                    self.db.inspect_record(actor, endpoint)?;
                }
            }
        }
        let receipt = self.db.publish(actor, &change)?;
        Ok(
            json!({"commit_id":receipt.commit_id,"replayed":receipt.replayed,
            "revisions_created":receipt.revisions_created,"committed_unix_ms":receipt.committed_unix_ms,
            "records":change.records.iter().map(|r| RecordRef{key:r.key.clone(),revision_id:r.revision_id.clone()})
                .collect::<Vec<_>>()}),
        )
    }

    fn patch_document(&mut self, actor: &RequestActor, args: &Value) -> Outcome<Value> {
        let local_id = arg::<String>(args, "local_id")?;
        let expected = arg::<String>(args, "expected_revision")?;
        let reference = RecordRef {
            key: RecordKey::new(&actor.domain_id, local_id),
            revision_id: expected,
        };
        let info = self.db.inspect_record(actor, &reference)?;
        if info.payload_length > 65_536 {
            return Err("document is outside the editor mutation budget".into());
        }
        let record = self.db.read_record(actor, &reference)?;
        if !matches!(
            record.envelope.family_data,
            FamilyData::Collaborative {
                kind: CollaborativeKind::NotebookEntry,
                ..
            }
        ) {
            return Err("working notebook document required".into());
        }
        let old = std::str::from_utf8(&record.payload)?;
        let start = opt::<usize>(args, "start")?.unwrap_or(old.len());
        let end = opt::<usize>(args, "end")?.unwrap_or(start);
        if start > end || end > old.len() {
            return Err(DatabaseError::RangeOutOfBounds.into());
        }
        let left = old.get(..start).ok_or(DatabaseError::InvalidUtf8Boundary)?;
        let right = old.get(end..).ok_or(DatabaseError::InvalidUtf8Boundary)?;
        let insertion = arg::<String>(args, "text")?;
        let mut revision = String::with_capacity(left.len() + insertion.len() + right.len());
        revision.push_str(left);
        revision.push_str(&insertion);
        revision.push_str(right);
        let next = json!({"domain":actor.domain_id,"local_id":reference.key.local_id,
            "expected_revision":reference.revision_id,"operation_id":arg::<String>(args,"operation_id")?,
            "title":record.envelope.title,"text":revision,
            "shared":record.envelope.access_tier==AccessTier::DomainShared});
        self.publish_text("document_publish", actor, &next)
    }

    pub(super) fn publish_text(&mut self, name: &str, actor: &RequestActor, args: &Value) -> Outcome<Value> {
        let title = arg::<String>(args, "title")?;
        let local_id = arg::<String>(args, "local_id")?;
        if local_id.starts_with("library-request-") && args.get("library_registration")!=Some(&Value::Bool(true)) {
            return Err("reserved submission namespace".into())
        }
        let operation = op_key(actor, &arg::<String>(args, "operation_id")?)?;
        let expected = opt::<String>(args, "expected_revision")?;
        let target: Option<RecordRef> = opt(args, "target")?;
        if let Some(target) = &target {
            self.check_domain(&target.key.domain_id)?;
            self.db.inspect_record(actor, target)?;
        }
        let key = RecordKey::new(&actor.domain_id, &local_id);
        let mut bytes = arg::<String>(args, "text")?.into_bytes();
        if bytes.len() > 65_536 {
            return Err("text exceeds 65536 bytes".into());
        }
        if matches!(
            name,
            "annotation_publish" | "working_observation" | "agent_message"
        ) && expected.is_some()
        {
            return Err("independent contribution requires a new identity".into());
        }
        if let Some(expected) = &expected {
            let pinned = RecordRef {
                key: key.clone(),
                revision_id: expected.clone(),
            };
            let current = self.db.read_record(actor, &pinned)?;
            if current.envelope.owner_principal_id != actor.principal_id
                || !matches!(
                    current.envelope.family_data,
                    FamilyData::Collaborative {
                        kind: CollaborativeKind::NotebookEntry,
                        ..
                    }
                )
                || current.envelope.authority_evidence.is_some()
                || !matches!(
                    current.envelope.lifecycle,
                    Lifecycle::Working | Lifecycle::Proposed
                )
            {
                return Err(
                    "this operation revises only an owned working notebook document".into(),
                );
            }
        }
        let visibility = if opt(args, "shared")?.unwrap_or(false) {
            AccessTier::DomainShared
        } else {
            AccessTier::Private
        };
        let family = match name {
            "working_observation" => FamilyData::Observation {
                kind: ObservationKind::Witness,
                subject: target.clone(),
                witness: None,
                value: None,
                unit: None,
                measurement_method: None,
            },
            "agent_message" => FamilyData::Source {
                kind: SourceKind::Message,
                media_type: "text/plain".into(),
                external_key: None,
                source_uri: None,
                source_digest: None,
                parent: target.clone(),
            },
            _ => FamilyData::Collaborative {
                kind: if name == "annotation_publish" {
                    CollaborativeKind::Annotation
                } else {
                    CollaborativeKind::NotebookEntry
                },
                author_id: actor.principal_id.clone(),
                target: target.clone(),
                review_state: None,
                checkpoint: None,
                obligation_state: None,
                due_coordinate: None,
            },
        };
        // Full successor text is the idempotent mutation contract. A stale editor sends its expected head.
        let revision_id = format!("r-{operation}");
        let from = RecordRef {
            key: key.clone(),
            revision_id: revision_id.clone(),
        };
        let relations = if let Some(to) = target {
            vec![MemoryRelationInput {
                relation_id: format!("link-{operation}"),
                relation_kind: if name == "annotation_publish" {
                    "annotates"
                } else {
                    "relates_to"
                }
                .into(),
                from: from.clone(),
                to,
                rationale: "explicit user-selected target".into(),
            }]
        } else {
            vec![]
        };
        let mut source_bindings = Vec::new();
        if let Some(binding) = opt::<SourceBinding>(args, "source_binding")? {
            self.check_domain(&binding.source.key.domain_id)?;
            self.db.inspect_record(actor, &binding.source)?;
            source_bindings.push(binding);
        }
        let receipt = self.db.publish(
            actor,
            &TypedChangeSet {
                commit_id: format!("c-{operation}"),
                idempotency_key: operation,
                records: vec![RecordMutation {
                    key,
                    revision_id,
                    expected_current_revision_id: expected,
                    format_id: "text/utf-8".into(),
                    schema_id: "orraenix/workspace-text/v1".into(),
                    payload: std::mem::take(&mut bytes),
                    envelope: RecordEnvelope {
                        schema_version: 1,
                        lifecycle: Lifecycle::Working,
                        access_tier: visibility,
                        owner_principal_id: actor.principal_id.clone(),
                        branch_id: None,
                        title,
                        family_data: family,
                        authority_evidence: None,
                        authority_rationale: None,
                    },
                    source_bindings,
                    temporal_coordinates: vec![],
                }],
                relations,
                cross_domain_grants: vec![],
                external_references: vec![],
                legacy_mappings: vec![],
            },
        )?;
        Ok(
            json!({"reference":from,"receipt":{"commit_id":receipt.commit_id,
            "committed_unix_ms":receipt.committed_unix_ms,"replayed":receipt.replayed,
            "revisions_created":receipt.revisions_created}}),
        )
    }
}
fn op_key(actor: &RequestActor, op: &str) -> Outcome<String> {
    if op.is_empty() || op.len() > 128 {
        return Err("operation_id must have 1 to 128 bytes".into());
    }
    let bytes = serde_json::to_vec(&(&actor.principal_id, &actor.domain_id, op))?;
    Ok(format!("orraenix-{:x}", Sha256::digest(bytes)))
}
