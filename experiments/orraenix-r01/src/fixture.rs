use super::*;
use std::path::Path;

pub const SCIENTIST: &str = "fixture-scientist";
pub const EDITOR: &str = "fixture-owner";
pub const SOURCE: &str = "The alignment run retained exact UTF-8 evidence: Café 🦊.\n";
fn actor(domain: &str, p: &str) -> RequestActor {
    RequestActor {
        principal_id: p.into(),
        domain_id: domain.into(),
    }
}
pub fn reference(d: &str, k: &str, r: &str) -> RecordRef {
    RecordRef {
        key: RecordKey::new(d, k),
        revision_id: r.into(),
    }
}
fn row(
    a: &RequestActor,
    id: &str,
    rev: &str,
    title: &str,
    data: FamilyData,
    text: &str,
) -> RecordMutation {
    RecordMutation {
        key: RecordKey::new(&a.domain_id, id),
        revision_id: rev.into(),
        expected_current_revision_id: None,
        format_id: "text/utf-8".into(),
        schema_id: "orraenix/synthetic/v1".into(),
        payload: text.as_bytes().to_vec(),
        envelope: RecordEnvelope {
            schema_version: 1,
            lifecycle: Lifecycle::Working,
            access_tier: AccessTier::DomainShared,
            owner_principal_id: a.principal_id.clone(),
            branch_id: None,
            title: title.into(),
            family_data: data,
            authority_evidence: None,
            authority_rationale: None,
        },
        source_bindings: vec![],
        temporal_coordinates: vec![],
    }
}
fn change(id: &str, records: Vec<RecordMutation>) -> TypedChangeSet {
    TypedChangeSet {
        commit_id: format!("fixture-{id}"),
        idempotency_key: format!("fixture-{id}"),
        records,
        relations: vec![],
        cross_domain_grants: vec![],
        external_references: vec![],
        legacy_mappings: vec![],
    }
}
fn scientific(kind: ScientificKind, key: &str, campaign: &str) -> FamilyData {
    FamilyData::Scientific {
        kind,
        canonical_key: Some(key.into()),
        program_id: Some("alignment".into()),
        campaign_id: Some(campaign.into()),
        experiment_id: None,
        attempt_id: None,
        status: "working".into(),
        source_manifest_digest: None,
        configuration_digest: None,
        result_digest: None,
        negative_reason: None,
    }
}
fn source(kind: SourceKind) -> FamilyData {
    FamilyData::Source {
        kind,
        media_type: "text/plain".into(),
        external_key: None,
        source_uri: None,
        source_digest: None,
        parent: None,
    }
}
fn note() -> FamilyData {
    FamilyData::Collaborative {
        kind: CollaborativeKind::NotebookEntry,
        author_id: EDITOR.into(),
        target: None,
        review_state: None,
        checkpoint: None,
        obligation_state: None,
        due_coordinate: None,
    }
}
fn epi(kind: EpistemicKind, proposition: &str) -> FamilyData {
    FamilyData::Epistemic {
        kind,
        proposition: proposition.into(),
        polarity: "positive".into(),
        layer: "working".into(),
        holder: None,
        confidence_millionths: None,
        disclosure_ordinal: None,
    }
}

pub fn create(root: &Path) -> Outcome<()> {
    create_with_numerical_pipe(root, None)
}

pub fn create_with_numerical_pipe(root: &Path, numerical_pipe: Option<String>) -> Outcome<()> {
    std::fs::create_dir(root)?;
    let db_path = root.join("orraenix.sqlite");
    let mut db = Database::open(&db_path)?;
    let domains = [
        ("library", DomainKind::ScientificLibrary, "library"),
        ("notebook", DomainKind::ScientistNotebook, "notebook"),
        ("foxglove", DomainKind::Foxglove, "foxglove"),
        ("agent", DomainKind::AgentMemory, "agent"),
    ];
    for (id, kind, scope) in domains {
        db.create_domain(&DomainDefinition {
            domain_id: id.into(),
            kind,
            display_name: id.into(),
            isolation: IsolationMode::SharedDatabase,
            policy_version: 1,
            owner_principal_id: EDITOR.into(),
            owner_kind: PrincipalKind::Human,
            idempotency_key: format!("domain-{id}"),
            commit_id: format!("domain-{id}"),
        })?;
        db.change_membership(
            &actor(id, EDITOR),
            &MembershipChange {
                event_id: format!("member-{id}"),
                domain_id: id.into(),
                principal_id: SCIENTIST.into(),
                principal_kind: PrincipalKind::Human,
                role: MemberRole::Editor,
                scopes: vec![format!("{scope}:read"), format!("{scope}:write")],
                active: true,
                idempotency_key: format!("member-{id}"),
                commit_id: format!("member-{id}"),
            },
        )?;
    }
    let lib = actor("library", EDITOR);
    let n = actor("notebook", EDITOR);
    let scientist = actor("notebook", SCIENTIST);
    let rsrc = reference("library", "alignment-artifact", "artifact-1");
    let rrun = reference("library", "alignment-run", "run-1");
    let rproj = reference("library", "alignment-project", "project-1");
    let source = row(
        &lib,
        "alignment-artifact",
        "artifact-1",
        "Alignment artifact",
        source(SourceKind::Document),
        SOURCE,
    );
    let proj = row(
        &lib,
        "alignment-project",
        "project-1",
        "Alignment research project",
        scientific(
            ScientificKind::Campaign,
            "research:campaign:alignment",
            "alignment",
        ),
        "Active project objective: compare alignment with calibration.",
    );
    let other = row(
        &lib,
        "calibration-project",
        "calibration-1",
        "Calibration research project",
        scientific(
            ScientificKind::Campaign,
            "research:campaign:calibration",
            "calibration",
        ),
        "Calibration inspired alignment. This is an independent related campaign.",
    );
    let mut run = row(
        &lib,
        "alignment-run",
        "run-1",
        "Alignment experiment run",
        scientific(
            ScientificKind::Run,
            "research:run:alignment:01",
            "alignment",
        ),
        "Alignment experiment with exact supporting evidence.",
    );
    run.envelope.lifecycle = Lifecycle::Proposed;
    run.source_bindings.push(SourceBinding {
        binding_id: "alignment-evidence".into(),
        occurrence_id: "alignment-source".into(),
        source: rsrc.clone(),
        byte_start: 0,
        byte_end: SOURCE.len() as u64,
        coordinate_kind: SourceCoordinateKind::Utf8Bytes,
        evidence_role: "support".into(),
    });
    let neg = row(
        &lib,
        "alignment-negative",
        "negative-1",
        "Alignment negative result",
        scientific(
            ScientificKind::NegativeResult,
            "research:result:alignment:null",
            "alignment",
        ),
        "Alignment did not improve the alternate geometry.",
    );
    let mut private = row(
        &lib,
        "private-fixture",
        "private-1",
        "Private sentinel",
        source.envelope.family_data.clone(),
        "private sentinel absent from scientist search",
    );
    private.envelope.access_tier = AccessTier::Private;
    let mut c = change("library", vec![source, proj, other, run, neg, private]);
    c.legacy_mappings.push(LegacyMapping {
        source_system: "kammi-v3-fixture".into(),
        source_key: "research:run:alignment:01".into(),
        target: rrun.key.clone(),
        status: "exact".into(),
        rationale: "synthetic original canonical key".into(),
    });
    c.relations = vec![
        link("tested-by", "tested_by", rproj.clone(), rrun.clone()),
        link("artifact", "produced", rrun.clone(), rsrc.clone()),
        link(
            "inspiration",
            "inspired_by",
            rproj.clone(),
            reference("library", "calibration-project", "calibration-1"),
        ),
    ];
    db.publish(&lib, &c)?;
    let note = row(
        &n,
        "alignment-note",
        "note-1",
        "Alignment working note",
        note(),
        "Alignment project hypothesis: calibration explains the observed difference.",
    );
    let mut c = change(
        "notebook",
        vec![
            note,
            row(
                &n,
                "alignment-hypothesis",
                "hypothesis-1",
                "Alignment hypothesis",
                epi(
                    EpistemicKind::Hypothesis,
                    "The alternative mechanism predicts alignment.",
                ),
                "An alignment hypothesis to test.",
            ),
            row(
                &n,
                "alignment-critique",
                "critique-1",
                "Independent disagreement",
                epi(
                    EpistemicKind::Conflict,
                    "Calibration could explain the finding.",
                ),
                "Alignment interpretation under challenge.",
            ),
        ],
    );
    for (principal, permission, label) in [
        (EDITOR, CrossDomainPermission::WriteReference, "owner-write"),
        (EDITOR, CrossDomainPermission::ReadContent, "owner-read"),
        (
            SCIENTIST,
            CrossDomainPermission::ReadContent,
            "scientist-read",
        ),
    ] {
        c.cross_domain_grants.push(CrossDomainGrantChange {
            grant_id: label.into(),
            source_domain_id: "notebook".into(),
            target_domain_id: "library".into(),
            principal_id: principal.into(),
            permission,
            active: true,
            event_id: label.into(),
        });
    }
    c.relations.push(link(
        "note-extends",
        "extends",
        reference("notebook", "alignment-note", "note-1"),
        rproj,
    ));
    db.publish(&n, &c)?;
    let task = task_create(
        &mut db,
        &scientist,
        &TaskCreateInput {
            local_id: "alignment-obligation".into(),
            revision_id: "task-1".into(),
            title: "Resolve alignment disagreement".into(),
            objective: "Repeat the negative control".into(),
            project_id: Some("alignment".into()),
            due_coordinate: None,
            access_tier: AccessTier::DomainShared,
            dependencies: vec![],
        },
        "fixture-task",
    )?
    .0;

    db.capsule_create(
        &scientist,
        &CapsuleCreateRequest {
            key: RecordKey::new("notebook", "alignment-lifeboat"),
            revision_id: "capsule-1".into(),
            access_tier: AccessTier::DomainShared,
            title: "Alignment Lifeboat".into(),
            document: CapsuleDocument {
                schema_version: 1,
                capsule_id: "alignment-lifeboat".into(),
                project_id: "alignment".into(),
                curator_principal_id: SCIENTIST.into(),
                collaborator_principals: vec![],
                status: CapsuleStatus::Active,
                archive_rationale: None,
                persona_profile: PersonaProfile {
                    communication_style: "Evidence first".into(),
                    intellectual_dispositions: vec!["Preserve independent disagreements".into()],
                    agent_role: "scientist".into(),
                    responsibilities: vec!["Review the evidence".into()],
                    working_identity: "Alignment scientist".into(),
                },
                project_orientation: "Inspect calibration and alignment.".into(),
                execution_state: ExecutionState {
                    current_focus: "Review alignment".into(),
                    active_branch: None,
                    open_questions: vec!["Does calibration explain alignment?".into()],
                    next_actions: vec!["Inspect evidence".into()],
                    latest_checkpoint_id: None,
                },
                attached_sessions: vec![],
                forked_from: None,
                merged_from: vec![],
                retention_policy: CapsuleRetentionPolicy::default(),
                items: vec![ContinuityItem {
                    item_id: "open-control".into(),
                    category: ContinuityItemCategory::Obligation,
                    epistemic_status: ContinuityEpistemicStatus::ObservedFact,
                    retention_class: RetentionClass::Core,
                    summary: "Repeat the negative control".into(),
                    detail: None,
                    rationale: None,
                    protected: true,
                    retired: false,
                    retirement_rationale: None,
                    inherited_from: None,
                    references: vec![task],
                    external_reference_ids: vec![],
                    supersedes_item_id: None,
                }],
                checkpoints: vec![],
            },
            initial_session: None,
            commit_id: "fixture-capsule".into(),
            idempotency_key: "fixture-capsule".into(),
        },
    )?;

    let cap = capability_register(
        &mut db,
        &lib,
        &CapabilityRegistration {
            local_id: "alignment-integrity".into(),
            revision_id: "cap-1".into(),
            operation_id: "manifest_integrity_verify".into(),
            implementation_id: "orraea-mind/manifest-integrity".into(),
            version: "1".into(),
            native_op: NativeOperationKind::ManifestIntegrityVerify,
            access_tier: AccessTier::DomainShared,
            allowed_domain_scopes: vec!["library".into()],
            side_effect_class: SideEffectClass::PureReadOnly,
            reusable: true,
            input_schema_tag: "source/v1".into(),
            output_schema_tag: "receipt/v1".into(),
            known_limitations: vec!["Checks bytes and hash only".into()],
        },
        "fixture-capability",
    )?;
    let procedure = procedure_register(
        &mut db,
        &lib,
        &ProcedureSpec {
            procedure_id: "alignment-integrity-procedure".into(),
            title: "Verify alignment artifact".into(),
            version: "1".into(),
            steps: vec![ProcedureStep {
                step_id: "inspect-hash".into(),
                capability_ref: cap.clone(),
                expected_schema_tag: "source/v1".into(),
                halt_on_failure: true,
            }],
        },
        "fixture-procedure",
    )?;
    let verification = capability_invoke(
        &mut db,
        &lib,
        &CapabilityInvocationInput {
            capability_ref: cap,
            expected_schema_tag: "source/v1".into(),
            input_refs: vec![rsrc],
            output_local_id: None,
            idempotency_key: "fixture-verification".into(),
            allow_reuse: false,
        },
    )?;
    if verification.status != FunctionalExecStatus::Succeeded {
        return Err("fixture verification operation did not succeed".into());
    }
    let output = verification
        .output_ref
        .clone()
        .ok_or("fixture verification output unavailable")?;
    let mut proof = change("procedure-evidence", vec![]);
    proof
        .relations
        .push(link("procedure-execution", "tested_by", procedure, output));
    db.publish(&lib, &proof)?;
    std::fs::write(
        root.join("verification.json"),
        serde_json::to_vec_pretty(&verification)?,
    )?;

    let fox = actor("foxglove", EDITOR);
    let mut story = Vec::new();
    for (id, chapter) in [("chapter-one", 1), ("chapter-nine", 9)] {
        let mut item = row(
            &fox,
            id,
            id,
            "Manuscript disclosure",
            FamilyData::Narrative {
                kind: NarrativeKind::Scene,
                world_id: "fixture-world".into(),
                branch_id: "main".into(),
                epistemic_layer: "reader_disclosed".into(),
                holder_id: None,
                disclosure_chapter: Some(chapter),
                story_coordinate: None,
                alternate_of: None,
            },
            id,
        );
        item.envelope.branch_id = Some("main".into());
        story.push(item);
    }
    db.publish(&fox, &change("story", story))?;
    let ag = actor("agent", EDITOR);
    db.publish(
        &ag,
        &change(
            "chat",
            vec![row(
                &ag,
                "fixture-session",
                "session-1",
                "Fixture agent session",
                super::fixture::source(SourceKind::Session),
                "Source-bound fixture chat session.",
            )],
        ),
    )?;
    let mut plug = numerical_pipe
        .as_ref()
        .map(|pipe_name| {
            PlugConnection::connect(&PlugConfig {
                pipe_name: pipe_name.clone(),
                ..Default::default()
            })
        })
        .transpose()?;
    build_domain_representations(&mut db, &lib, "fixture", plug.as_mut(), false)?;
    build_domain_representations(&mut db, &n, "fixture", plug.as_mut(), false)?;
    view_create(
        &mut db,
        &scientist,
        &ViewDefinition {
            view_local_id: "alignment-orientation".into(),
            title: "Alignment orientation".into(),
            template: ViewDomainTemplate::ScientistNotebookWorkspace {
                author_filter: None,
            },
            audience_access_tier: AccessTier::DomainShared,
            families: vec![Family::Collaborative, Family::Epistemic],
            max_items: 16,
            include_supporting_evidence: true,
        },
        "fixture-orientation",
    )?;

    let db_path = db_path.canonicalize()?;
    for (filename, p) in [
        ("phoenix-host.json", EDITOR),
        ("scientist-host.json", SCIENTIST),
    ] {
        let config = json!({"database":db_path,"principal":p,"domains":["library","notebook","foxglove","agent"],"numerical_pipe":numerical_pipe,
            "writable":["notebook","agent"],"allow_functional_execution":false});
        std::fs::write(root.join(filename), serde_json::to_vec_pretty(&config)?)?;
    }
    Ok(())
}
fn link(id: &str, kind: &str, from: RecordRef, to: RecordRef) -> MemoryRelationInput {
    MemoryRelationInput {
        relation_id: id.into(),
        relation_kind: kind.into(),
        from,
        to,
        rationale: "explicit synthetic lineage".into(),
    }
}
