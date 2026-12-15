use orraea_foundation::{
    AccessTier, CapsuleArchiveRequest, CapsuleCheckpointRequest, CapsuleCreateRequest,
    CapsuleDocument, CapsuleForkRequest, CapsuleListRequest, CapsuleMergeRequest,
    CapsulePruneRequest, CapsuleResumeRequest, CapsuleRetentionPolicy, CapsuleSession,
    CapsuleStatus, CapsuleUpdateRequest, CollaborativeKind, CondenseRule,
    ContinuityEpistemicStatus, ContinuityItem, ContinuityItemCategory, CrossDomainGrantChange,
    CrossDomainPermission, Database, DatabaseContinuityExt, DatabaseError, DatabaseMemoryExt,
    DomainDefinition, DomainKind, ExecutionState, FamilyData, IsolationMode, Lifecycle,
    MemberRole, MembershipChange, MergeConflictResolution, MergeResolutionChoice, NarrativeKind,
    PersonaProfile, PrincipalKind, RecordEnvelope, RecordKey, RecordMutation, RecordRef,
    RequestActor, ResolvedRefStatus, RetentionClass, RetireItemRule, SessionBindingState,
    SourceKind, TypedChangeSet,
};
use rusqlite::Connection;
use tempfile::TempDir;

fn open_db() -> (TempDir, Database) {
    let dir = TempDir::new().unwrap();
    let db = Database::open(dir.path().join("orraea.sqlite")).unwrap();
    (dir, db)
}

fn actor(domain: &str, principal: &str) -> RequestActor {
    RequestActor {
        principal_id: principal.into(),
        domain_id: domain.into(),
    }
}

fn setup_domain(
    db: &mut Database,
    domain: &str,
    kind: DomainKind,
    isolation: IsolationMode,
    owner: &str,
) {
    db.create_domain(&DomainDefinition {
        domain_id: domain.into(),
        kind,
        display_name: domain.into(),
        isolation,
        policy_version: 1,
        owner_principal_id: owner.into(),
        owner_kind: PrincipalKind::Human,
        idempotency_key: format!("create-{domain}"),
        commit_id: format!("commit-{domain}"),
    })
    .unwrap();
}

#[allow(clippy::too_many_arguments)]
fn add_member(
    db: &mut Database,
    owner: &RequestActor,
    domain: &str,
    principal: &str,
    kind: PrincipalKind,
    role: MemberRole,
    scopes: Vec<&str>,
    tag: &str,
) {
    db.change_membership(
        owner,
        &MembershipChange {
            event_id: format!("mem-{tag}"),
            domain_id: domain.into(),
            principal_id: principal.into(),
            principal_kind: kind,
            role,
            scopes: scopes.into_iter().map(str::to_owned).collect(),
            active: true,
            idempotency_key: format!("idem-mem-{tag}"),
            commit_id: format!("commit-mem-{tag}"),
        },
    )
    .unwrap();
}

fn base_capsule_doc(project_id: &str, capsule_id: &str, curator: &str) -> CapsuleDocument {
    CapsuleDocument {
        schema_version: 1,
        capsule_id: capsule_id.into(),
        project_id: project_id.into(),
        curator_principal_id: curator.into(),
        collaborator_principals: vec![],
        status: CapsuleStatus::Active,
        archive_rationale: None,
        persona_profile: PersonaProfile {
            communication_style: "direct, rigorous, concise".into(),
            intellectual_dispositions: vec![
                "distinguish facts from hypotheses".into(),
                "verify claims on disk".into(),
            ],
            agent_role: "Research Collaborator".into(),
            responsibilities: vec!["curation".into(), "continuity preservation".into()],
            working_identity: "Working Persona Alpha".into(),
        },
        project_orientation: format!("Project {project_id} engineering orientation"),
        execution_state: ExecutionState {
            current_focus: "Phase 1 foundation".into(),
            active_branch: Some("main".into()),
            open_questions: vec!["Should transient buffers compact at 16 KiB?".into()],
            next_actions: vec!["Run regression suite".into()],
            latest_checkpoint_id: None,
        },
        attached_sessions: vec![],
        forked_from: None,
        merged_from: vec![],
        retention_policy: CapsuleRetentionPolicy::default(),
        items: vec![
            ContinuityItem {
                item_id: "core-identity".into(),
                category: ContinuityItemCategory::AccumulatedKnowledge,
                epistemic_status: ContinuityEpistemicStatus::ObservedFact,
                retention_class: RetentionClass::Core,
                summary: "Strict separation between evidence and custody authority".into(),
                detail: Some("Never elevate working continuity into governing truth.".into()),
                rationale: None,
                protected: true,
                retired: false,
                retirement_rationale: None,
                inherited_from: None,
                references: vec![],
                external_reference_ids: vec![],
                supersedes_item_id: None,
            },
            ContinuityItem {
                item_id: "ob-verify-migration".into(),
                category: ContinuityItemCategory::Obligation,
                epistemic_status: ContinuityEpistemicStatus::ObservedFact,
                retention_class: RetentionClass::Active,
                summary: "Verify v1->v3 and v2->v3 schema migrations".into(),
                detail: None,
                rationale: Some("Required before handoff".into()),
                protected: true,
                retired: false,
                retirement_rationale: None,
                inherited_from: None,
                references: vec![],
                external_reference_ids: vec![],
                supersedes_item_id: None,
            },
        ],
        checkpoints: vec![],
    }
}

#[test]
fn lifeboat_multi_capsule_project_sessions_growth_pruning_and_resume_budget() {
    let (_dir, mut db) = open_db();
    setup_domain(
        &mut db,
        "agent_mem",
        DomainKind::AgentMemory,
        IsolationMode::SharedDatabase,
        "owner",
    );
    setup_domain(
        &mut db,
        "lib",
        DomainKind::ScientificLibrary,
        IsolationMode::SharedDatabase,
        "owner",
    );
    let mem_owner = actor("agent_mem", "owner");
    let agent = actor("agent_mem", "collab-agent");
    add_member(
        &mut db,
        &mem_owner,
        "agent_mem",
        "collab-agent",
        PrincipalKind::Agent,
        MemberRole::Agent,
        vec!["agent:read", "agent:write"],
        "agent-1",
    );
    add_member(
        &mut db,
        &actor("lib", "owner"),
        "lib",
        "collab-agent",
        PrincipalKind::Agent,
        MemberRole::Reader,
        vec!["library:read"],
        "lib-reader",
    );

    // Publish Library source record referenced by the capsule.
    let lib_owner = actor("lib", "owner");
    db.publish(
        &lib_owner,
        &TypedChangeSet {
            commit_id: "c-lib".into(),
            idempotency_key: "i-lib".into(),
            records: vec![RecordMutation {
                key: RecordKey::new("lib", "bench-report"),
                revision_id: "lib-r1".into(),
                expected_current_revision_id: None,
                format_id: "text/utf-8".into(),
                schema_id: "orraea/source-v1".into(),
                payload: b"Empirical benchmark shows exact zero regression on baseline parity."
                    .to_vec(),
                envelope: RecordEnvelope {
                    schema_version: 1,
                    lifecycle: Lifecycle::Proposed,
                    access_tier: AccessTier::DomainShared,
                    owner_principal_id: "owner".into(),
                    branch_id: None,
                    title: "Bench Report".into(),
                    family_data: FamilyData::Source {
                        kind: SourceKind::Document,
                        media_type: "text/utf-8".into(),
                        external_key: None,
                        source_uri: None,
                        source_digest: None,
                        parent: None,
                    },
                    authority_evidence: None,
                    authority_rationale: None,
                },
                source_bindings: vec![],
                temporal_coordinates: vec![],
            }],
            relations: vec![],
            cross_domain_grants: vec![],
            external_references: vec![],
            legacy_mappings: vec![],
        },
    )
    .unwrap();

    // Grant cross-domain ReadContent from agent_mem -> lib for collab-agent.
    db.publish(
        &mem_owner,
        &TypedChangeSet {
            commit_id: "c-grant".into(),
            idempotency_key: "i-grant".into(),
            records: vec![],
            relations: vec![],
            cross_domain_grants: vec![CrossDomainGrantChange {
                grant_id: "g-mem-lib".into(),
                source_domain_id: "agent_mem".into(),
                target_domain_id: "lib".into(),
                principal_id: "collab-agent".into(),
                permission: CrossDomainPermission::ReadContent,
                active: true,
                event_id: "e-mem-lib".into(),
            }],
            external_references: vec![],
            legacy_mappings: vec![],
        },
    )
    .unwrap();

    // Create two independent capsules in the same project (`orraea-block-1`).
    let mut doc1 = base_capsule_doc("orraea-block-1", "cap-primary", "collab-agent");
    doc1.items.push(ContinuityItem {
        item_id: "verbose-active-trace".into(),
        category: ContinuityItemCategory::NegativeResult,
        epistemic_status: ContinuityEpistemicStatus::ObservedFact,
        retention_class: RetentionClass::Active,
        summary: "Detailed log of dead-end FP16 head overflow".into(),
        detail: Some("X".repeat(1200)),
        rationale: None,
        protected: false,
        retired: false,
        retirement_rationale: None,
        inherited_from: None,
        references: vec![],
        external_reference_ids: vec![],
        supersedes_item_id: None,
    });
    doc1.items.push(ContinuityItem {
        item_id: "transient-scratch".into(),
        category: ContinuityItemCategory::CollaborationHistory,
        epistemic_status: ContinuityEpistemicStatus::Speculation,
        retention_class: RetentionClass::Transient,
        summary: "Temporary formatting reminder for Session 1".into(),
        detail: Some("Y".repeat(600)),
        rationale: None,
        protected: false,
        retired: false,
        retirement_rationale: None,
        inherited_from: None,
        references: vec![],
        external_reference_ids: vec![],
        supersedes_item_id: None,
    });

    db.capsule_create(
        &agent,
        &CapsuleCreateRequest {
            key: RecordKey::new("agent_mem", "cap-primary"),
            revision_id: "cap-v1".into(),
            access_tier: AccessTier::DomainShared,
            title: "Primary Engineering Lifeboat".into(),
            document: doc1,
            initial_session: Some(CapsuleSession {
                session_id: "chat-sess-1".into(),
                principal_id: "collab-agent".into(),
                conversation_label: "Session 1".into(),
                state: SessionBindingState::Active,
            }),
            commit_id: "c-cap1".into(),
            idempotency_key: "i-cap1".into(),
        },
    )
    .unwrap();

    let doc2 = base_capsule_doc("orraea-block-1", "cap-specialist", "collab-agent");
    db.capsule_create(
        &agent,
        &CapsuleCreateRequest {
            key: RecordKey::new("agent_mem", "cap-specialist"),
            revision_id: "cap2-v1".into(),
            access_tier: AccessTier::DomainShared,
            title: "Specialist Companion Lifeboat".into(),
            document: doc2,
            initial_session: None,
            commit_id: "c-cap2".into(),
            idempotency_key: "i-cap2".into(),
        },
    )
    .unwrap();

    let listed = db
        .capsule_list(
            &agent,
            &CapsuleListRequest {
                domain_id: "agent_mem".into(),
                project_id: Some("orraea-block-1".into()),
                status: None,
                limit: 10,
            },
        )
        .unwrap();
    assert_eq!(listed.len(), 2);

    // Session 2 attaches autonomously and adds a hypothesis + Library ref.
    let lib_ref = RecordRef {
        key: RecordKey::new("lib", "bench-report"),
        revision_id: "lib-r1".into(),
    };
    db.capsule_update(
        &agent,
        &CapsuleUpdateRequest {
            key: RecordKey::new("agent_mem", "cap-primary"),
            expected_current_revision_id: "cap-v1".into(),
            revision_id: "cap-v2".into(),
            title: None,
            access_tier: None,
            persona_profile: None,
            project_orientation: None,
            execution_state: None,
            add_collaborators: vec![],
            remove_collaborators: vec![],
            upsert_items: vec![ContinuityItem {
                item_id: "hyp-batch-8".into(),
                category: ContinuityItemCategory::ActiveHypothesis,
                epistemic_status: ContinuityEpistemicStatus::Hypothesis,
                retention_class: RetentionClass::Active,
                summary: "Batch size 8 optimizes GPU/CPU latency crossover".into(),
                detail: None,
                rationale: Some("Compare against batch 16".into()),
                protected: false,
                retired: false,
                retirement_rationale: None,
                inherited_from: None,
                references: vec![lib_ref.clone()],
                external_reference_ids: vec![],
                supersedes_item_id: None,
            }],
            session_updates: vec![
                CapsuleSession {
                    session_id: "chat-sess-1".into(),
                    principal_id: "collab-agent".into(),
                    conversation_label: "Session 1".into(),
                    state: SessionBindingState::Detached,
                },
                CapsuleSession {
                    session_id: "chat-sess-2".into(),
                    principal_id: "collab-agent".into(),
                    conversation_label: "Session 2".into(),
                    state: SessionBindingState::Active,
                },
            ],
            commit_id: "c-cap-v2".into(),
            idempotency_key: "i-cap-v2".into(),
        },
    )
    .unwrap();

    // Accidental drop of unresolved Obligation MUST fail!
    assert!(matches!(
        db.capsule_prune(
            &agent,
            &CapsulePruneRequest {
                key: RecordKey::new("agent_mem", "cap-primary"),
                expected_current_revision_id: "cap-v2".into(),
                revision_id: "cap-bad-prune".into(),
                condense_items: vec![],
                retire_items: vec![],
                drop_transient_ids: vec!["ob-verify-migration".into()],
                commit_id: "c-bad-prune".into(),
                idempotency_key: "i-bad-prune".into(),
            }
        ),
        Err(DatabaseError::InvalidInput(_))
    ));

    // Intentional pruning: condense bulky active trace to verified Library reference, retire none, drop transient.
    db.capsule_prune(
        &agent,
        &CapsulePruneRequest {
            key: RecordKey::new("agent_mem", "cap-primary"),
            expected_current_revision_id: "cap-v2".into(),
            revision_id: "cap-v3".into(),
            condense_items: vec![CondenseRule {
                item_id: "verbose-active-trace".into(),
                condensed_summary: "FP16 overflow finding archived in verified Library ref".into(),
                preserve_references: vec![lib_ref.clone()],
                rationale: "Replace verbose scratch text with exact Library citation".into(),
            }],
            retire_items: vec![],
            drop_transient_ids: vec!["transient-scratch".into()],
            commit_id: "c-cap-v3".into(),
            idempotency_key: "i-cap-v3".into(),
        },
    )
    .unwrap();

    // Historical revision cap-v1 still preserves original unpruned transient & verbose item!
    let v1 = db
        .capsule_read(
            &agent,
            &RecordRef {
                key: RecordKey::new("agent_mem", "cap-primary"),
                revision_id: "cap-v1".into(),
            },
        )
        .unwrap();
    assert!(v1.document.items.iter().any(|i| i.item_id == "transient-scratch"));

    // Budgeted resume preserves core & unresolved obligation without silent truncation, defers optional if over tight budget.
    let full_resume = db
        .capsule_resume(
            &agent,
            &CapsuleResumeRequest {
                capsule: RecordRef {
                    key: RecordKey::new("agent_mem", "cap-primary"),
                    revision_id: "cap-v3".into(),
                },
                max_bytes: None,
                expand_item_ids: vec![],
                expand_references: true,
                reference_excerpt_bytes: 32,
            },
        )
        .unwrap();
    assert!(!full_resume.model_instance_continuity_asserted);
    assert!(!full_resume.can_grant_permissions);
    assert!(!full_resume.can_override_host_instructions);
    assert_eq!(
        full_resume.authority_disposition,
        "non_governing_working_continuity"
    );
    let hyp_view = full_resume
        .items
        .iter()
        .find(|i| i.item_id == "hyp-batch-8")
        .unwrap();
    assert_eq!(hyp_view.references[0].status, ResolvedRefStatus::CurrentAuthorized);
    assert!(hyp_view.references[0].expanded_excerpt.is_some());

    // Revoke cross-domain grant -> resume revalidates live and hides target details (zero leak!).
    db.publish(
        &mem_owner,
        &TypedChangeSet {
            commit_id: "c-revoke-grant".into(),
            idempotency_key: "i-revoke-grant".into(),
            records: vec![],
            relations: vec![],
            cross_domain_grants: vec![CrossDomainGrantChange {
                grant_id: "g-mem-lib-revoke".into(),
                source_domain_id: "agent_mem".into(),
                target_domain_id: "lib".into(),
                principal_id: "collab-agent".into(),
                permission: CrossDomainPermission::ReadContent,
                active: false,
                event_id: "e-mem-lib-revoke".into(),
            }],
            external_references: vec![],
            legacy_mappings: vec![],
        },
    )
    .unwrap();

    let post_revoke = db
        .capsule_resume(
            &agent,
            &CapsuleResumeRequest {
                capsule: RecordRef {
                    key: RecordKey::new("agent_mem", "cap-primary"),
                    revision_id: "cap-v3".into(),
                },
                max_bytes: Some(2500),
                expand_item_ids: vec![],
                expand_references: true,
                reference_excerpt_bytes: 64,
            },
        )
        .unwrap();
    // Essential core items MUST remain present; no referenced target title/content leaked after revocation!
    assert!(post_revoke.items.iter().any(|i| i.item_id == "core-identity"));
    assert!(post_revoke
        .items
        .iter()
        .any(|i| i.item_id == "ob-verify-migration"));
    for item in &post_revoke.items {
        for r in &item.references {
            assert_eq!(r.status, ResolvedRefStatus::Unavailable);
            assert!(r.title.is_none());
            assert!(r.expanded_excerpt.is_none());
        }
    }
}

#[test]
fn lifeboat_concurrency_fork_merge_checkpoint_and_authority_isolation() {
    let (_dir, mut db) = open_db();
    setup_domain(
        &mut db,
        "agent_mem",
        DomainKind::AgentMemory,
        IsolationMode::SharedDatabase,
        "owner",
    );
    let owner = actor("agent_mem", "owner");
    let a1 = actor("agent_mem", "agent-a");
    let a2 = actor("agent_mem", "agent-b");
    add_member(
        &mut db,
        &owner,
        "agent_mem",
        "agent-a",
        PrincipalKind::Agent,
        MemberRole::Agent,
        vec!["agent:read", "agent:write"],
        "a",
    );
    add_member(
        &mut db,
        &owner,
        "agent_mem",
        "agent-b",
        PrincipalKind::Agent,
        MemberRole::Agent,
        vec!["agent:read", "agent:write"],
        "b",
    );

    let mut doc = base_capsule_doc("proj-x", "cap-shared", "agent-a");
    doc.collaborator_principals = vec!["agent-b".into()];
    db.capsule_create(
        &a1,
        &CapsuleCreateRequest {
            key: RecordKey::new("agent_mem", "cap-shared"),
            revision_id: "r1".into(),
            access_tier: AccessTier::DomainShared,
            title: "Shared Capsule".into(),
            document: doc,
            initial_session: Some(CapsuleSession {
                session_id: "s-a".into(),
                principal_id: "agent-a".into(),
                conversation_label: "Chat A".into(),
                state: SessionBindingState::Active,
            }),
            commit_id: "c1".into(),
            idempotency_key: "k1".into(),
        },
    )
    .unwrap();

    // Agent A checkpoints session A.
    db.capsule_checkpoint(
        &a1,
        &CapsuleCheckpointRequest {
            key: RecordKey::new("agent_mem", "cap-shared"),
            expected_current_revision_id: "r1".into(),
            revision_id: "r2".into(),
            checkpoint_id: "chk-1".into(),
            label: "Before abrupt interruption".into(),
            summary: "Completed step 1".into(),
            session: Some(CapsuleSession {
                session_id: "s-a".into(),
                principal_id: "agent-a".into(),
                conversation_label: "Chat A".into(),
                state: SessionBindingState::AbruptlyTerminated,
            }),
            execution_state: None,
            unsaved_state_note: Some("Unsaved session buffer after chk-1 is not recovered".into()),
            commit_id: "c2".into(),
            idempotency_key: "k2".into(),
        },
    )
    .unwrap();

    // Concurrent Session B tries stale update referencing r1 -> rejected cleanly with StaleRevision!
    assert!(matches!(
        db.capsule_update(
            &a2,
            &CapsuleUpdateRequest {
                key: RecordKey::new("agent_mem", "cap-shared"),
                expected_current_revision_id: "r1".into(),
                revision_id: "r2-stale".into(),
                title: None,
                access_tier: None,
                persona_profile: None,
                project_orientation: None,
                execution_state: None,
                add_collaborators: vec![],
                remove_collaborators: vec![],
                upsert_items: vec![],
                session_updates: vec![],
                commit_id: "c-stale".into(),
                idempotency_key: "k-stale".into(),
            }
        ),
        Err(DatabaseError::StaleRevision { .. })
    ));

    // Fork into independent trajectory for Agent B.
    db.capsule_fork(
        &a2,
        &CapsuleForkRequest {
            source: RecordRef {
                key: RecordKey::new("agent_mem", "cap-shared"),
                revision_id: "r2".into(),
            },
            target_key: RecordKey::new("agent_mem", "cap-fork"),
            target_revision_id: "f1".into(),
            title: Some("Forked Exploration".into()),
            curator_principal_id: Some("agent-b".into()),
            rationale: "Investigate alternative branch without mutating shared mainline".into(),
            initial_session: Some(CapsuleSession {
                session_id: "s-b".into(),
                principal_id: "agent-b".into(),
                conversation_label: "Chat B".into(),
                state: SessionBindingState::Active,
            }),
            commit_id: "c-fork".into(),
            idempotency_key: "k-fork".into(),
        },
    )
    .unwrap();

    // Fork updates `core-identity` summary AND adds `fork-finding`.
    db.capsule_update(
        &a2,
        &CapsuleUpdateRequest {
            key: RecordKey::new("agent_mem", "cap-fork"),
            expected_current_revision_id: "f1".into(),
            revision_id: "f2".into(),
            title: None,
            access_tier: None,
            persona_profile: None,
            project_orientation: None,
            execution_state: None,
            add_collaborators: vec![],
            remove_collaborators: vec![],
            upsert_items: vec![
                ContinuityItem {
                    item_id: "core-identity".into(),
                    category: ContinuityItemCategory::AccumulatedKnowledge,
                    epistemic_status: ContinuityEpistemicStatus::PersonalInterpretation,
                    retention_class: RetentionClass::Core,
                    summary: "Conflicting rewrite of core-identity on fork".into(),
                    detail: None,
                    rationale: None,
                    protected: true,
                    retired: false,
                    retirement_rationale: None,
                    inherited_from: None,
                    references: vec![],
                    external_reference_ids: vec![],
                    supersedes_item_id: None,
                },
                ContinuityItem {
                    item_id: "fork-finding".into(),
                    category: ContinuityItemCategory::Decision,
                    epistemic_status: ContinuityEpistemicStatus::ObservedFact,
                    retention_class: RetentionClass::Active,
                    summary: "Fork verified isolated WAL recovery".into(),
                    detail: None,
                    rationale: Some("Tested in fork".into()),
                    protected: false,
                    retired: false,
                    retirement_rationale: None,
                    inherited_from: None,
                    references: vec![],
                    external_reference_ids: vec![],
                    supersedes_item_id: None,
                },
            ],
            session_updates: vec![],
            commit_id: "c-f2".into(),
            idempotency_key: "k-f2".into(),
        },
    )
    .unwrap();

    // Blind merge without conflict resolution MUST reject rather than silently overwrite!
    assert!(matches!(
        db.capsule_merge(
            &a1,
            &CapsuleMergeRequest {
                target_key: RecordKey::new("agent_mem", "cap-shared"),
                expected_target_revision_id: "r2".into(),
                new_target_revision_id: "r3-bad".into(),
                source_capsule: RecordRef {
                    key: RecordKey::new("agent_mem", "cap-fork"),
                    revision_id: "f2".into(),
                },
                include_item_ids: None,
                conflict_resolutions: vec![],
                rationale: "Attempt implicit overwrite".into(),
                commit_id: "c-merge-bad".into(),
                idempotency_key: "k-merge-bad".into(),
            }
        ),
        Err(DatabaseError::InvalidInput(_))
    ));

    // Merge WITH explicit conflict resolution succeeds and preserves inherited provenance!
    db.capsule_merge(
        &a1,
        &CapsuleMergeRequest {
            target_key: RecordKey::new("agent_mem", "cap-shared"),
            expected_target_revision_id: "r2".into(),
            new_target_revision_id: "r3".into(),
            source_capsule: RecordRef {
                key: RecordKey::new("agent_mem", "cap-fork"),
                revision_id: "f2".into(),
            },
            include_item_ids: None,
            conflict_resolutions: vec![MergeConflictResolution {
                item_id: "core-identity".into(),
                choice: MergeResolutionChoice::KeepTarget,
            }],
            rationale: "Keep mainline core-identity while absorbing fork-finding".into(),
            commit_id: "c-merge".into(),
            idempotency_key: "k-merge".into(),
        },
    )
    .unwrap();
    let merged = db
        .capsule_read_current(&a1, &RecordKey::new("agent_mem", "cap-shared"))
        .unwrap();
    let inherited = merged
        .document
        .items
        .iter()
        .find(|i| i.item_id == "fork-finding")
        .unwrap();
    assert_eq!(
        inherited.inherited_from,
        Some(RecordRef {
            key: RecordKey::new("agent_mem", "cap-fork"),
            revision_id: "f2".into()
        })
    );

    // Continuity records can NEVER be promoted into Governing/Verified authority!
    add_member(
        &mut db,
        &owner,
        "agent_mem",
        "custodian",
        PrincipalKind::Custodian,
        MemberRole::Custodian,
        vec!["*"],
        "cust",
    );
    let cust = actor("agent_mem", "custodian");
    assert!(matches!(
        db.publish(
            &cust,
            &TypedChangeSet {
                commit_id: "c-bad-auth".into(),
                idempotency_key: "k-bad-auth".into(),
                records: vec![RecordMutation {
                    key: RecordKey::new("agent_mem", "illegal-gov-cap"),
                    revision_id: "ig-1".into(),
                    expected_current_revision_id: None,
                    format_id: "text/utf-8".into(),
                    schema_id: "raw/v1".into(),
                    payload: b"claim".to_vec(),
                    envelope: RecordEnvelope {
                        schema_version: 1,
                        lifecycle: Lifecycle::Governing,
                        access_tier: AccessTier::DomainShared,
                        owner_principal_id: "custodian".into(),
                        branch_id: None,
                        title: "Illegal".into(),
                        family_data: FamilyData::Continuity {
                            kind: orraea_foundation::ContinuityKind::WorkingIdentity,
                            project_id: "p".into(),
                            capsule_id: "c".into(),
                            curator_principal_id: "custodian".into(),
                            session_id: None,
                            checkpoint_id: None,
                            parent_capsule: None,
                            status: "active".into(),
                            summary: "s".into(),
                        },
                        authority_evidence: Some(RecordRef {
                            key: RecordKey::new("agent_mem", "cap-shared"),
                            revision_id: "r3".into(),
                        }),
                        authority_rationale: Some("test".into()),
                    },
                    source_bindings: vec![],
                    temporal_coordinates: vec![],
                }],
                relations: vec![],
                cross_domain_grants: vec![],
                external_references: vec![],
                legacy_mappings: vec![],
            }
        ),
        Err(DatabaseError::InvalidInput(_))
    ));

    // Archive capsule, retire an obligation explicitly via fork before archive test?
    db.capsule_archive(
        &a1,
        &CapsuleArchiveRequest {
            key: RecordKey::new("agent_mem", "cap-shared"),
            expected_current_revision_id: "r3".into(),
            revision_id: "r4".into(),
            rationale: "Block I completed and closed".into(),
            commit_id: "c-arch".into(),
            idempotency_key: "k-arch".into(),
        },
    )
    .unwrap();
    // Archived capsule refuses further mutation while resume/read remain intact.
    assert!(matches!(
        db.capsule_update(
            &a1,
            &CapsuleUpdateRequest {
                key: RecordKey::new("agent_mem", "cap-shared"),
                expected_current_revision_id: "r4".into(),
                revision_id: "r5".into(),
                title: None,
                access_tier: None,
                persona_profile: None,
                project_orientation: None,
                execution_state: None,
                add_collaborators: vec![],
                remove_collaborators: vec![],
                upsert_items: vec![],
                session_updates: vec![],
                commit_id: "c-after-arch".into(),
                idempotency_key: "k-after-arch".into(),
            }
        ),
        Err(DatabaseError::InvalidInput(_))
    ));
    let archived_resume = db
        .capsule_resume(
            &a1,
            &CapsuleResumeRequest {
                capsule: RecordRef {
                    key: RecordKey::new("agent_mem", "cap-shared"),
                    revision_id: "r4".into(),
                },
                max_bytes: None,
                expand_item_ids: vec![],
                expand_references: false,
                reference_excerpt_bytes: 0,
            },
        )
        .unwrap();
    assert_eq!(archived_resume.status, CapsuleStatus::Archived);
    assert!(archived_resume
        .warnings
        .iter()
        .any(|w| w.contains("terminated abruptly")));

    // Explicit obligation retirement works with rationale!
    db.capsule_prune(
        &a2,
        &CapsulePruneRequest {
            key: RecordKey::new("agent_mem", "cap-fork"),
            expected_current_revision_id: "f2".into(),
            revision_id: "f3".into(),
            condense_items: vec![],
            retire_items: vec![RetireItemRule {
                item_id: "ob-verify-migration".into(),
                rationale: "Migration suite passed in CI; obligation retired cleanly".into(),
            }],
            drop_transient_ids: vec![],
            commit_id: "c-retire".into(),
            idempotency_key: "k-retire".into(),
        },
    )
    .unwrap();
}

#[test]
fn schema_migrations_v1_v2_to_v3_and_foxglove_notebook_extensions() {
    let dir = TempDir::new().unwrap();

    // 1. Live v1 -> v3 migration with existing BC1 schema + immutability triggers.
    let v1_path = dir.path().join("v1.sqlite");
    {
        let conn = Connection::open(&v1_path).unwrap();
        conn.execute_batch(
            "CREATE TABLE commit_log (commit_id TEXT PRIMARY KEY NOT NULL, idempotency_key TEXT NOT NULL UNIQUE, request_digest BLOB NOT NULL CHECK(length(request_digest) = 32), committed_unix_ms INTEGER NOT NULL CHECK(committed_unix_ms >= 0));
             CREATE TABLE payload (payload_id INTEGER PRIMARY KEY, digest_algorithm TEXT NOT NULL CHECK(digest_algorithm = 'sha256'), digest BLOB NOT NULL CHECK(length(digest) = 32), byte_length INTEGER NOT NULL CHECK(byte_length >= 0), bytes BLOB NOT NULL, UNIQUE(digest_algorithm, digest), CHECK(byte_length = length(bytes)));
             CREATE TABLE resource (resource_id TEXT PRIMARY KEY NOT NULL, current_revision_id TEXT NOT NULL);
             CREATE TABLE revision (revision_id TEXT PRIMARY KEY NOT NULL, resource_id TEXT NOT NULL, payload_id INTEGER NOT NULL, format_id TEXT NOT NULL, schema_id TEXT NOT NULL, created_commit_id TEXT NOT NULL, created_unix_ms INTEGER NOT NULL CHECK(created_unix_ms >= 0), UNIQUE(resource_id, revision_id));
             CREATE TABLE relation (relation_id TEXT PRIMARY KEY NOT NULL, relation_kind TEXT NOT NULL CHECK(relation_kind IN ('supersedes','depends_on','supports','contradicts')), from_resource_id TEXT NOT NULL, from_revision_id TEXT NOT NULL, to_resource_id TEXT NOT NULL, to_revision_id TEXT NOT NULL, created_commit_id TEXT NOT NULL, UNIQUE(relation_kind, from_resource_id, from_revision_id, to_resource_id, to_revision_id));
             CREATE INDEX revision_by_resource ON revision(resource_id, created_unix_ms, revision_id);
             CREATE INDEX relation_from ON relation(from_resource_id, from_revision_id, relation_kind, relation_id);
             CREATE INDEX relation_to ON relation(to_resource_id, to_revision_id, relation_kind, relation_id);
             CREATE TRIGGER payload_immutable_update BEFORE UPDATE ON payload BEGIN SELECT RAISE(ABORT, 'payload is immutable'); END;
             CREATE TRIGGER payload_immutable_delete BEFORE DELETE ON payload BEGIN SELECT RAISE(ABORT, 'payload is immutable'); END;
             CREATE TRIGGER revision_immutable_update BEFORE UPDATE ON revision BEGIN SELECT RAISE(ABORT, 'revision is immutable'); END;
             CREATE TRIGGER revision_immutable_delete BEFORE DELETE ON revision BEGIN SELECT RAISE(ABORT, 'revision is immutable'); END;
             CREATE TRIGGER relation_immutable_update BEFORE UPDATE ON relation BEGIN SELECT RAISE(ABORT, 'relation is immutable'); END;
             CREATE TRIGGER relation_immutable_delete BEFORE DELETE ON relation BEGIN SELECT RAISE(ABORT, 'relation is immutable'); END;
             CREATE TRIGGER commit_immutable_update BEFORE UPDATE ON commit_log BEGIN SELECT RAISE(ABORT, 'commit is immutable'); END;
             CREATE TRIGGER commit_immutable_delete BEFORE DELETE ON commit_log BEGIN SELECT RAISE(ABORT, 'commit is immutable'); END;
             PRAGMA user_version = 1;",
        )
        .unwrap();
    }
    let db_v1 = Database::open(&v1_path).unwrap();
    assert!(db_v1.integrity_check().unwrap().is_ok());
    assert_eq!(db_v1.integrity_check().unwrap().schema_version, 5);

    // 1b. Live v2 -> v3 migration preserving an existing v2 domain and record, then adding a capsule.
    let v2_path = dir.path().join("v2.sqlite");
    {
        let mut db_tmp = Database::open(&v2_path).unwrap();
        setup_domain(
            &mut db_tmp,
            "v2dom",
            DomainKind::AgentMemory,
            IsolationMode::SharedDatabase,
            "owner",
        );
    }
    {
        // Downgrade v5 DB back to exact v2 shape (16 tables) to simulate a real v2 -> v5 upgrade.
        let conn = Connection::open(&v2_path).unwrap();
        conn.execute_batch(
            "PRAGMA foreign_keys=OFF;
             DROP TABLE functional_execution_receipt;
             DROP TABLE maintenance_job;
             DROP TABLE maintained_artifact_state;
             DROP TABLE dependency_edge;
             DROP TABLE numerical_vector_entry;
             DROP TABLE contextual_entry;
             DROP TABLE representation_generation;
             DROP TABLE capsule_session_binding;
             DROP TABLE capsule_index;
             CREATE TABLE typed_record_v2 (
                 resource_id TEXT NOT NULL,
                 revision_id TEXT NOT NULL,
                 domain_id TEXT NOT NULL REFERENCES domain(domain_id),
                 local_id TEXT NOT NULL,
                 family TEXT NOT NULL CHECK(family IN ('governance','source','identity','observation','epistemic','evidential','temporal','experiential','functional','organizational','computational','operational','scientific','collaborative','narrative','spatial','custodial')),
                 schema_version INTEGER NOT NULL CHECK(schema_version > 0),
                 record_kind TEXT NOT NULL,
                 lifecycle TEXT NOT NULL CHECK(lifecycle IN ('working','proposed','verified','governing','withdrawn','superseded','rejected')),
                 access_tier TEXT NOT NULL CHECK(access_tier IN ('private','domain_shared','sealed')),
                 owner_principal_id TEXT NOT NULL REFERENCES principal(principal_id),
                 branch_id TEXT,
                 title TEXT NOT NULL,
                 family_data_json TEXT NOT NULL,
                 created_commit_id TEXT NOT NULL REFERENCES commit_log(commit_id),
                 PRIMARY KEY(resource_id, revision_id),
                 UNIQUE(domain_id, local_id, revision_id),
                 FOREIGN KEY(resource_id, revision_id) REFERENCES revision(resource_id, revision_id)
             );
             INSERT INTO typed_record_v2 SELECT * FROM typed_record;
             DROP TABLE typed_record;
             ALTER TABLE typed_record_v2 RENAME TO typed_record;
             CREATE INDEX typed_record_scope ON typed_record(domain_id, family, lifecycle, access_tier, branch_id, local_id, revision_id);
             CREATE INDEX typed_record_owner ON typed_record(domain_id, owner_principal_id, access_tier, local_id, revision_id);
             CREATE TRIGGER typed_record_immutable_update BEFORE UPDATE ON typed_record BEGIN SELECT RAISE(ABORT, 'typed record revision is immutable'); END;
             CREATE TRIGGER typed_record_immutable_delete BEFORE DELETE ON typed_record BEGIN SELECT RAISE(ABORT, 'typed record revision is immutable'); END;
             PRAGMA user_version = 2;",
        )
        .unwrap();
    }
    let mut db_v2 = Database::open(&v2_path).unwrap();
    assert!(db_v2.integrity_check().unwrap().is_ok());
    assert_eq!(db_v2.integrity_check().unwrap().schema_version, 5);
    db_v2
        .capsule_create(
            &actor("v2dom", "owner"),
            &CapsuleCreateRequest {
                key: RecordKey::new("v2dom", "post-upgrade-cap"),
                revision_id: "pu-1".into(),
                access_tier: AccessTier::DomainShared,
                title: "Post Upgrade Lifeboat".into(),
                document: base_capsule_doc("proj-v2", "post-upgrade-cap", "owner"),
                initial_session: None,
                commit_id: "c-pu1".into(),
                idempotency_key: "k-pu1".into(),
            },
        )
        .unwrap();
    drop(db_v2);

    // 1c. Live v3 -> v4 migration preserving v3 capsule and adding representation lifecycle tables.
    let v3_path = dir.path().join("v3.sqlite");
    {
        let mut db_tmp = Database::open(&v3_path).unwrap();
        setup_domain(
            &mut db_tmp,
            "v3dom",
            DomainKind::AgentMemory,
            IsolationMode::SharedDatabase,
            "owner",
        );
        db_tmp
            .capsule_create(
                &actor("v3dom", "owner"),
                &CapsuleCreateRequest {
                    key: RecordKey::new("v3dom", "v3-cap"),
                    revision_id: "c-1".into(),
                    access_tier: AccessTier::DomainShared,
                    title: "V3 Capsule".into(),
                    document: base_capsule_doc("proj-v3", "v3-cap", "owner"),
                    initial_session: None,
                    commit_id: "c-v3".into(),
                    idempotency_key: "k-v3".into(),
                },
            )
            .unwrap();
    }
    {
        let conn = Connection::open(&v3_path).unwrap();
        conn.execute_batch(
            "DROP TABLE functional_execution_receipt;
             DROP TABLE maintenance_job;
             DROP TABLE maintained_artifact_state;
             DROP TABLE dependency_edge;
             DROP TABLE numerical_vector_entry;
             DROP TABLE contextual_entry;
             DROP TABLE representation_generation;
             PRAGMA user_version = 3;",
        )
        .unwrap();
    }
    let db_v3 = Database::open(&v3_path).unwrap();
    assert!(db_v3.integrity_check().unwrap().is_ok());
    assert_eq!(db_v3.integrity_check().unwrap().schema_version, 5);
    assert!(db_v3
        .capsule_read_current(&actor("v3dom", "owner"), &RecordKey::new("v3dom", "v3-cap"))
        .is_ok());

    // 1d. Live v4 -> v5 migration preserving v4 representations and adding Living Mind tables.
    {
        let conn = Connection::open(&v3_path).unwrap();
        conn.execute_batch(
            "DROP TABLE functional_execution_receipt;
             DROP TABLE maintenance_job;
             DROP TABLE maintained_artifact_state;
             DROP TABLE dependency_edge;
             PRAGMA user_version = 4;",
        )
        .unwrap();
    }
    let db_v4 = Database::open(&v3_path).unwrap();
    assert!(db_v4.integrity_check().unwrap().is_ok());
    assert_eq!(db_v4.integrity_check().unwrap().schema_version, 5);

    // 2. Sealed access in Notebook & holder-qualified Foxglove perspective in Dedicated DB.
    let (_d2, mut nb) = open_db();
    setup_domain(
        &mut nb,
        "nb",
        DomainKind::ScientistNotebook,
        IsolationMode::SharedDatabase,
        "owner",
    );
    let nb_owner = actor("nb", "owner");
    add_member(
        &mut nb,
        &nb_owner,
        "nb",
        "custodian",
        PrincipalKind::Custodian,
        MemberRole::Custodian,
        vec!["*"],
        "nb-cust",
    );
    let nb_cust = actor("nb", "custodian");
    nb.publish(
        &nb_cust,
        &TypedChangeSet {
            commit_id: "c-nb-seal".into(),
            idempotency_key: "k-nb-seal".into(),
            records: vec![RecordMutation {
                key: RecordKey::new("nb", "sealed-note"),
                revision_id: "sn1".into(),
                expected_current_revision_id: None,
                format_id: "text/utf-8".into(),
                schema_id: "orraea/note-v1".into(),
                payload: b"Custodian-sealed notebook finding".to_vec(),
                envelope: RecordEnvelope {
                    schema_version: 1,
                    lifecycle: Lifecycle::Working,
                    access_tier: AccessTier::Sealed,
                    owner_principal_id: "owner".into(),
                    branch_id: None,
                    title: "Sealed Note".into(),
                    family_data: FamilyData::Collaborative {
                        kind: CollaborativeKind::NotebookEntry,
                        author_id: "owner".into(),
                        target: None,
                        review_state: None,
                        checkpoint: None,
                        obligation_state: None,
                        due_coordinate: None,
                    },
                    authority_evidence: None,
                    authority_rationale: None,
                },
                source_bindings: vec![],
                temporal_coordinates: vec![],
            }],
            relations: vec![],
            cross_domain_grants: vec![],
            external_references: vec![],
            legacy_mappings: vec![],
        },
    )
    .unwrap();
    assert!(matches!(
        nb.read_current(&nb_owner, &RecordKey::new("nb", "sealed-note")),
        Err(DatabaseError::PermissionDenied(_))
    ));
    assert!(nb
        .inspect_record(
            &nb_cust,
            &RecordRef {
                key: RecordKey::new("nb", "sealed-note"),
                revision_id: "sn1".into()
            }
        )
        .is_ok());

    // Foxglove dedicated DB: holder_belief + reader_disclosed isolation.
    let (_d3, mut fg) = open_db();
    setup_domain(
        &mut fg,
        "fg",
        DomainKind::Foxglove,
        IsolationMode::DedicatedDatabase,
        "author",
    );
    let author = actor("fg", "author");
    add_member(
        &mut fg,
        &author,
        "fg",
        "reader",
        PrincipalKind::Human,
        MemberRole::Reader,
        vec!["foxglove:read"],
        "fg-r",
    );
    fg.publish(
        &author,
        &TypedChangeSet {
            commit_id: "c-fg".into(),
            idempotency_key: "k-fg".into(),
            records: vec![
                RecordMutation {
                    key: RecordKey::new("fg", "aria-belief"),
                    revision_id: "ab1".into(),
                    expected_current_revision_id: None,
                    format_id: "text/utf-8".into(),
                    schema_id: "orraea/narrative-v1".into(),
                    payload: b"Aria believes the tower fell in chapter 1".to_vec(),
                    envelope: RecordEnvelope {
                        schema_version: 1,
                        lifecycle: Lifecycle::Working,
                        access_tier: AccessTier::DomainShared,
                        owner_principal_id: "author".into(),
                        branch_id: Some("main".into()),
                        title: "Aria belief".into(),
                        family_data: FamilyData::Narrative {
                            kind: NarrativeKind::CharacterPerspective,
                            world_id: "eldoria".into(),
                            branch_id: "main".into(),
                            epistemic_layer: "holder_belief".into(),
                            holder_id: Some("char:aria".into()),
                            disclosure_chapter: Some(1),
                            story_coordinate: Some("ch1".into()),
                            alternate_of: None,
                        },
                        authority_evidence: None,
                        authority_rationale: None,
                    },
                    source_bindings: vec![],
                    temporal_coordinates: vec![],
                },
                RecordMutation {
                    key: RecordKey::new("fg", "world-truth"),
                    revision_id: "wt1".into(),
                    expected_current_revision_id: None,
                    format_id: "text/utf-8".into(),
                    schema_id: "orraea/narrative-v1".into(),
                    payload: b"Tower actually stands intact".to_vec(),
                    envelope: RecordEnvelope {
                        schema_version: 1,
                        lifecycle: Lifecycle::Working,
                        access_tier: AccessTier::DomainShared,
                        owner_principal_id: "author".into(),
                        branch_id: Some("main".into()),
                        title: "World Truth".into(),
                        family_data: FamilyData::Narrative {
                            kind: NarrativeKind::Canon,
                            world_id: "eldoria".into(),
                            branch_id: "main".into(),
                            epistemic_layer: "world_truth".into(),
                            holder_id: None,
                            disclosure_chapter: None,
                            story_coordinate: None,
                            alternate_of: None,
                        },
                        authority_evidence: None,
                        authority_rationale: None,
                    },
                    source_bindings: vec![],
                    temporal_coordinates: vec![],
                },
            ],
            relations: vec![],
            cross_domain_grants: vec![],
            external_references: vec![],
            legacy_mappings: vec![],
        },
    )
    .unwrap();
    let reader = actor("fg", "reader");
    let aria_view = fg
        .foxglove_perspective(
            &reader,
            &orraea_foundation::FoxglovePerspectiveQuery {
                domain_id: "fg",
                branch_id: "main",
                holder_id: Some("char:aria"),
                include_world_truth: false,
                max_chapter: Some(2),
                limit: 10,
            },
        )
        .unwrap();
    assert_eq!(aria_view.len(), 1);
    assert_eq!(aria_view[0].key.local_id, "aria-belief");
    assert!(matches!(
        fg.foxglove_perspective(
            &reader,
            &orraea_foundation::FoxglovePerspectiveQuery {
                domain_id: "fg",
                branch_id: "main",
                holder_id: None,
                include_world_truth: true,
                max_chapter: Some(2),
                limit: 10,
            }
        ),
        Err(DatabaseError::PermissionDenied(_))
    ));
}
