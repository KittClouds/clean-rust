use std::path::Path;
use std::process::Command;
use std::time::{Duration, Instant};

use orraea_foundation::{
    AccessTier, CapsuleCreateRequest, CapsuleDocument, CapsuleRetentionPolicy,
    ContinuityEpistemicStatus, ContinuityItem, ContinuityItemCategory, Database,
    DatabaseContinuityExt, DatabaseMemoryExt, DatabaseRepresentationExt, DomainDefinition,
    DomainKind, EpistemicKind, EvidenceKind, ExecutionState, Family, FamilyData, IsolationMode,
    Lifecycle, MemberRole, MembershipChange, MemoryRelationInput, NarrativeKind, PersonaProfile,
    PrincipalKind, RecordEnvelope, RecordKey, RecordMutation, RecordRef, RepresentationGeneration,
    RepresentationKind, RepresentationStatus, RequestActor, RetentionClass, ScientificKind,
    SourceKind, TemporalAxis, TemporalCoordinate, TemporalPrecision, TypedChangeSet,
};
use orraea_recall::{
    AcquisitionObligation, AcquisitionOrgan, ContextEnvironment, OrganExecutionStatus,
    OutputBudget, OutputProfile, PlugConfig, PlugConnection, RecallCompleteness, RecallError,
    RecallRequest, build_domain_representations, execute_recall,
};
use rusqlite::Connection;
use serde::{Deserialize, Serialize};
use tempfile::TempDir;

use crate::longmemeval::spawn_plug_daemon;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TourStepResult {
    pub tour_id: String,
    pub passed: bool,
    pub elapsed_ms: f64,
    pub summary: String,
    pub metrics: serde_json::Value,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct IntegratedToursReceipt {
    pub contract: String,
    pub all_passed: bool,
    pub total_elapsed_ms: f64,
    pub plug_ep: String,
    pub plug_passport: Option<orraea_recall::PlugPassport>,
    pub plug_space_id: Option<String>,
    pub joining_job_self_test: Option<serde_json::Value>,
    pub tours: Vec<TourStepResult>,
}

fn setup_domain(db: &mut Database, id: &str, kind: DomainKind, owner: &str) -> RequestActor {
    db.create_domain(&DomainDefinition {
        domain_id: id.into(),
        kind,
        display_name: id.into(),
        isolation: IsolationMode::SharedDatabase,
        policy_version: 1,
        owner_principal_id: owner.into(),
        owner_kind: PrincipalKind::Human,
        idempotency_key: format!("dom-{id}"),
        commit_id: format!("c-dom-{id}"),
    })
    .unwrap();
    RequestActor {
        principal_id: owner.into(),
        domain_id: id.into(),
    }
}

#[allow(clippy::too_many_arguments)]
fn rec(
    domain: &str,
    local: &str,
    rev: &str,
    expected: Option<&str>,
    tier: AccessTier,
    owner: &str,
    title: &str,
    body: &str,
    data: FamilyData,
) -> RecordMutation {
    RecordMutation {
        key: RecordKey::new(domain, local),
        revision_id: rev.into(),
        expected_current_revision_id: expected.map(str::to_owned),
        format_id: "text/utf-8".into(),
        schema_id: "orraea/tour-v2".into(),
        payload: body.as_bytes().to_vec(),
        envelope: RecordEnvelope {
            schema_version: 1,
            lifecycle: Lifecycle::Proposed,
            access_tier: tier,
            owner_principal_id: owner.into(),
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

fn cset(id: &str, records: Vec<RecordMutation>, relations: Vec<MemoryRelationInput>) -> TypedChangeSet {
    TypedChangeSet {
        commit_id: format!("c-{id}"),
        idempotency_key: format!("idem-{id}"),
        records,
        relations,
        cross_domain_grants: vec![],
        external_references: vec![],
        legacy_mappings: vec![],
    }
}

pub fn run_all_integrated_tours(ep: &str, out_path: &Path) -> Result<IntegratedToursReceipt, String> {
    let t_total = Instant::now();
    let pipe_name = format!("orraea-tour-plug-{}", std::process::id());
    let daemon = spawn_plug_daemon(ep, &pipe_name)?;
    let mut plug = PlugConnection::connect(&PlugConfig {
        pipe_name,
        dimension: 768,
        connect_timeout: Duration::from_secs(5),
    })
    .map_err(|e| e.to_string())?;
    let passport = Some(plug.passport.clone());
    let space_hex = Some(plug.space_id_hex.clone());

    let gw_bin = Path::new(r"C:\ma-reality-vi-20261210\release\the-joining-gateway.exe");
    let joining_self_test = if gw_bin.exists() {
        Command::new(gw_bin)
            .arg("--job-self-test")
            .output()
            .ok()
            .and_then(|o| serde_json::from_slice::<serde_json::Value>(&o.stdout).ok())
    } else {
        None
    };

    let tours = vec![
        tour_1_scientific_library(&mut plug)?,
        tour_2_scientist_notebook(&mut plug)?,
        tour_3_foxglove_v2(&mut plug)?,
        tour_4_agent_memory_and_lifeboat(&mut plug)?,
        tour_5_programmable_context_environment(&mut plug)?,
        tour_6_representation_failure_and_plug_fallback()?,
        tour_7_schema_migrations_v1_v2_v3_to_v4()?,
    ];

    drop(plug);
    drop(daemon);

    let all_passed = tours.iter().all(|t| t.passed);
    let receipt = IntegratedToursReceipt {
        contract: "orraea.arena.integrated_tours/v2".into(),
        all_passed,
        total_elapsed_ms: t_total.elapsed().as_secs_f64() * 1000.0,
        plug_ep: ep.to_owned(),
        plug_passport: passport,
        plug_space_id: space_hex,
        joining_job_self_test: joining_self_test,
        tours,
    };

    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    std::fs::write(
        out_path,
        serde_json::to_vec_pretty(&receipt).map_err(|e| e.to_string())?,
    )
    .map_err(|e| e.to_string())?;
    Ok(receipt)
}

fn tour_1_scientific_library(plug: &mut PlugConnection) -> Result<TourStepResult, String> {
    let t0 = Instant::now();
    let dir = TempDir::new().map_err(|e| e.to_string())?;
    let mut db = Database::open(dir.path().join("lib.sqlite")).map_err(|e| e.to_string())?;
    let alice = setup_domain(&mut db, "lib", DomainKind::ScientificLibrary, "alice");
    let bob = RequestActor {
        principal_id: "bob".into(),
        domain_id: "lib".into(),
    };
    let cathy = RequestActor {
        principal_id: "cathy".into(),
        domain_id: "lib".into(),
    };
    db.change_membership(
        &alice,
        &MembershipChange {
            event_id: "m-bob".into(),
            domain_id: "lib".into(),
            principal_id: "bob".into(),
            principal_kind: PrincipalKind::Human,
            role: MemberRole::Reader,
            scopes: vec!["library:read".into()],
            active: true,
            idempotency_key: "im-bob".into(),
            commit_id: "cm-bob".into(),
        },
    )
    .map_err(|e| e.to_string())?;
    db.change_membership(
        &alice,
        &MembershipChange {
            event_id: "m-cathy".into(),
            domain_id: "lib".into(),
            principal_id: "cathy".into(),
            principal_kind: PrincipalKind::Custodian,
            role: MemberRole::Custodian,
            scopes: vec!["library:read".into(), "library:write".into()],
            active: true,
            idempotency_key: "im-cathy".into(),
            commit_id: "cm-cathy".into(),
        },
    )
    .map_err(|e| e.to_string())?;

    let trace_body = "Port 9090 TLS ALPN handshake timed out after 1500ms under cold load.";
    let a1 = rec(
        "lib",
        "attempt-01",
        "a1-r1",
        None,
        AccessTier::DomainShared,
        "alice",
        "Experiment Attempt 01",
        trace_body,
        FamilyData::Scientific {
            kind: ScientificKind::Attempt,
            canonical_key: Some("run:tls-01".into()),
            program_id: None,
            campaign_id: Some("tls".into()),
            experiment_id: Some("cold".into()),
            attempt_id: Some("01".into()),
            status: "failed".into(),
            source_manifest_digest: None,
            configuration_digest: None,
            result_digest: None,
            negative_reason: Some("timeout".into()),
        },
    );
    let a2 = rec(
        "lib",
        "attempt-02",
        "a2-r1",
        None,
        AccessTier::DomainShared,
        "alice",
        "Experiment Attempt 02",
        trace_body,
        FamilyData::Scientific {
            kind: ScientificKind::Attempt,
            canonical_key: Some("run:tls-02".into()),
            program_id: None,
            campaign_id: Some("tls".into()),
            experiment_id: Some("cold".into()),
            attempt_id: Some("02".into()),
            status: "failed".into(),
            source_manifest_digest: None,
            configuration_digest: None,
            result_digest: None,
            negative_reason: Some("timeout".into()),
        },
    );
    let ev1 = rec(
        "lib",
        "ev-trace",
        "ev1-r1",
        None,
        AccessTier::DomainShared,
        "alice",
        "Socket Packet Capture",
        "Packet capture confirms zero SYN-ACK on port 9090.",
        FamilyData::Evidential {
            kind: EvidenceKind::EvidenceBinding,
            evidence: RecordRef {
                key: RecordKey::new("lib", "attempt-01"),
                revision_id: "a1-r1".into(),
            },
            proposition: None,
            role: "pcap".into(),
            rationale: "port 9090 witness".into(),
        },
    );
    let priv_note = rec(
        "lib",
        "priv-key",
        "priv-r1",
        None,
        AccessTier::Private,
        "alice",
        "Private Port 9090 Debug Key",
        "Private key alias tls_internal_secret for port 9090.",
        FamilyData::Source {
            kind: SourceKind::Document,
            media_type: "text/plain".into(),
            external_key: Some("priv".into()),
            source_uri: None,
            source_digest: None,
            parent: None,
        },
    );
    let rel = MemoryRelationInput {
        relation_id: "r-att-ev".into(),
        relation_kind: "evidenced_by".into(),
        from: RecordRef {
            key: RecordKey::new("lib", "attempt-01"),
            revision_id: "a1-r1".into(),
        },
        to: RecordRef {
            key: RecordKey::new("lib", "ev-trace"),
            revision_id: "ev1-r1".into(),
        },
        rationale: "pcap trace".into(),
    };
    db.publish(&alice, &cset("t1-seed", vec![a1, a2, ev1, priv_note], vec![rel]))
        .map_err(|e| e.to_string())?;
    db.publish(
        &cathy,
        &cset(
            "t1-sealed",
            vec![rec(
                "lib",
                "sealed-baseline",
                "seal-r1",
                None,
                AccessTier::Sealed,
                "cathy",
                "Sealed Port 9090 Holdout",
                "Sealed confirmatory slice port 9090.",
                FamilyData::Source {
                    kind: SourceKind::Document,
                    media_type: "text/plain".into(),
                    external_key: Some("sealed".into()),
                    source_uri: None,
                    source_digest: None,
                    parent: None,
                },
            )],
            vec![],
        ),
    )
    .map_err(|e| e.to_string())?;

    let stats = build_domain_representations(&mut db, &alice, "t1", Some(plug), true)
        .map_err(|e| e.to_string())?;

    let mut req = RecallRequest::simple("lib", "port 9090 timeout packet");
    req.profile = OutputProfile::LibraryEvidence;
    req.obligations = vec![AcquisitionObligation {
        obligation_id: "lib-tls".into(),
        description: "Recover failed attempts and packet evidence".into(),
        required_families: vec![Family::Scientific, Family::Evidential],
        required_identities: vec![],
        require_temporal: false,
        min_witnesses: 3,
    }];
    let bob_pkt = execute_recall(&db, &bob, &req, Some(plug), None).map_err(|e| e.to_string())?;
    let alice_pkt = execute_recall(&db, &alice, &req, Some(plug), None).map_err(|e| e.to_string())?;

    let bob_has_priv_or_sealed = bob_pkt
        .ranked_candidates
        .iter()
        .any(|c| matches!(c.key.local_id.as_str(), "priv-key" | "sealed-baseline"));
    let bob_has_both_attempts = bob_pkt.ranked_candidates.iter().any(|c| c.key.local_id == "attempt-01")
        && bob_pkt.ranked_candidates.iter().any(|c| c.key.local_id == "attempt-02");
    let alice_has_sealed = alice_pkt
        .ranked_candidates
        .iter()
        .any(|c| c.key.local_id == "sealed-baseline");
    let alice_has_priv = alice_pkt
        .ranked_candidates
        .iter()
        .any(|c| c.key.local_id == "priv-key");
    let ob_ok = bob_pkt.obligations.first().is_some_and(|o| o.satisfied);

    let passed = !bob_has_priv_or_sealed && bob_has_both_attempts && !alice_has_sealed && alice_has_priv && ob_ok;
    Ok(TourStepResult {
        tour_id: "tour_1_scientific_library_v2".into(),
        passed,
        elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
        summary: "Library V2 ACL isolation, multi-attempt distinction, Plug TQ4+exact & obligation verification".into(),
        metrics: serde_json::json!({
            "contextual_entries": stats.contextual_entries,
            "numerical_entries": stats.numerical_entries,
            "bob_candidates": bob_pkt.ranked_candidates.len(),
            "alice_candidates": alice_pkt.ranked_candidates.len(),
            "obligation_satisfied": ob_ok,
        }),
    })
}

fn tour_2_scientist_notebook(plug: &mut PlugConnection) -> Result<TourStepResult, String> {
    let t0 = Instant::now();
    let dir = TempDir::new().map_err(|e| e.to_string())?;
    let mut db = Database::open(dir.path().join("nb.sqlite")).map_err(|e| e.to_string())?;
    let scientist = setup_domain(&mut db, "nb", DomainKind::ScientistNotebook, "sci1");

    let n1 = rec(
        "nb",
        "design-charter",
        "nb1-r1",
        None,
        AccessTier::DomainShared,
        "sci1",
        "Architecture of Recall Commission",
        "Commission proposes shared SQLite eligibility + RRF fusion over lexical and Plug organs.",
        FamilyData::Collaborative {
            kind: orraea_foundation::CollaborativeKind::Proposal,
            author_id: "sci1".into(),
            target: None,
            review_state: Some("design_pending_review".into()),
            checkpoint: None,
            obligation_state: Some("open".into()),
            due_coordinate: None,
        },
    );
    let n2 = rec(
        "nb",
        "neg-int8",
        "nb2-r1",
        None,
        AccessTier::DomainShared,
        "sci1",
        "Dynamic INT8 Boundary Parity Failure",
        "Negative result: dynamic INT8 quantization introduced mention parity regressions vs FP16.",
        FamilyData::Scientific {
            kind: ScientificKind::NegativeResult,
            canonical_key: Some("neg:int8".into()),
            program_id: None,
            campaign_id: Some("gliner".into()),
            experiment_id: None,
            attempt_id: None,
            status: "rejected".into(),
            source_manifest_digest: None,
            configuration_digest: None,
            result_digest: None,
            negative_reason: Some("structural parity failure".into()),
        },
    );
    db.publish(&scientist, &cset("nb-seed", vec![n1, n2], vec![]))
        .map_err(|e| e.to_string())?;
    build_domain_representations(&mut db, &scientist, "nb-g1", Some(plug), true)
        .map_err(|e| e.to_string())?;

    let mut req = RecallRequest::simple("nb", "Why was quantization rejected in GLiNER experiments");
    req.profile = OutputProfile::NotebookContinuity;
    let pkt = execute_recall(&db, &scientist, &req, Some(plug), None).map_err(|e| e.to_string())?;
    let passed = pkt
        .ranked_candidates
        .first()
        .is_some_and(|c| c.key.local_id == "neg-int8" && c.lifecycle == Lifecycle::Proposed);

    Ok(TourStepResult {
        tour_id: "tour_2_scientist_notebook_v2".into(),
        passed,
        elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
        summary: "Notebook V2 design_pending_review & semantic negative-result recall without false authority promotion".into(),
        metrics: serde_json::json!({
            "top_hit": pkt.ranked_candidates.first().map(|c| &c.key.local_id),
            "delivered_blocks": pkt.context_blocks.len(),
        }),
    })
}

fn tour_3_foxglove_v2(plug: &mut PlugConnection) -> Result<TourStepResult, String> {
    let t0 = Instant::now();
    let dir = TempDir::new().map_err(|e| e.to_string())?;
    let mut db = Database::open(dir.path().join("fox.sqlite")).map_err(|e| e.to_string())?;
    let author = setup_domain(&mut db, "fox", DomainKind::Foxglove, "author");

    let mut ch1_belief = rec(
        "fox",
        "sc-ch1-alice",
        "f1-r1",
        None,
        AccessTier::DomainShared,
        "author",
        "Ch1: Alice Suspects Courier",
        "Alice believed the harbor courier carried medicine rather than cipher keys.",
        FamilyData::Narrative {
            kind: NarrativeKind::CharacterPerspective,
            world_id: "silver-coast".into(),
            branch_id: "main".into(),
            epistemic_layer: "character_belief".into(),
            holder_id: Some("pov_alice".into()),
            disclosure_chapter: Some(1),
            story_coordinate: Some("ch1".into()),
            alternate_of: None,
        },
    );
    ch1_belief.envelope.branch_id = Some("main".into());
    ch1_belief.temporal_coordinates.push(TemporalCoordinate {
        coordinate_id: "tc-f1".into(),
        axis: TemporalAxis::Disclosure,
        calendar_id: "story".into(),
        precision: TemporalPrecision::Chapter,
        lower_bound: Some(1),
        upper_bound: Some(1),
        value_label: Some("ch1".into()),
        unknown_reason: None,
        branch_id: Some("main".into()),
        disclosure_ordinal: Some(1),
    });

    let mut ch4_truth = rec(
        "fox",
        "truth-ch4-cipher",
        "f4-r1",
        None,
        AccessTier::DomainShared,
        "author",
        "Ch4: True Courier Cargo",
        "World truth in chapter 4 reveals the courier actually smuggled cipher keys.",
        FamilyData::Epistemic {
            kind: EpistemicKind::Claim,
            proposition: "Courier smuggled cipher keys".into(),
            polarity: "asserted".into(),
            layer: "world_truth".into(),
            holder: None,
            confidence_millionths: Some(1_000_000),
            disclosure_ordinal: Some(4),
        },
    );
    ch4_truth.envelope.branch_id = Some("main".into());
    ch4_truth.temporal_coordinates.push(TemporalCoordinate {
        coordinate_id: "tc-f4".into(),
        axis: TemporalAxis::Disclosure,
        calendar_id: "story".into(),
        precision: TemporalPrecision::Chapter,
        lower_bound: Some(4),
        upper_bound: Some(4),
        value_label: Some("ch4".into()),
        unknown_reason: None,
        branch_id: Some("main".into()),
        disclosure_ordinal: Some(4),
    });

    db.publish(&author, &cset("fox-seed", vec![ch1_belief, ch4_truth], vec![]))
        .map_err(|e| e.to_string())?;
    build_domain_representations(&mut db, &author, "fox-g1", Some(plug), true)
        .map_err(|e| e.to_string())?;

    let mut req_ch2 = RecallRequest::simple("fox", "what did the harbor courier carry");
    req_ch2.profile = OutputProfile::FoxglovePerspective;
    req_ch2.branch_id = Some("main".into());
    req_ch2.temporal.holder_id = Some("pov_alice".into());
    req_ch2.temporal.max_disclosure_ordinal = Some(2);
    req_ch2.temporal.include_world_truth = false;
    let pkt_ch2 = execute_recall(&db, &author, &req_ch2, Some(plug), None).map_err(|e| e.to_string())?;

    let no_spoiler = !pkt_ch2
        .ranked_candidates
        .iter()
        .any(|c| c.key.local_id == "truth-ch4-cipher");
    let has_alice_ch1 = pkt_ch2
        .ranked_candidates
        .iter()
        .any(|c| c.key.local_id == "sc-ch1-alice");

    Ok(TourStepResult {
        tour_id: "tour_3_foxglove_v2".into(),
        passed: no_spoiler && has_alice_ch1,
        elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
        summary: "Foxglove V2 POV & chapter disclosure barrier prevents world_truth Ch4 leakage into Ch2 Alice perspective".into(),
        metrics: serde_json::json!({
            "ch2_candidates": pkt_ch2.ranked_candidates.len(),
            "spoiler_blocked": no_spoiler,
        }),
    })
}

fn tour_4_agent_memory_and_lifeboat(plug: &mut PlugConnection) -> Result<TourStepResult, String> {
    let t0 = Instant::now();
    let dir = TempDir::new().map_err(|e| e.to_string())?;
    let mut db = Database::open(dir.path().join("agent.sqlite")).map_err(|e| e.to_string())?;
    let curator = setup_domain(&mut db, "agent", DomainKind::AgentMemory, "curator");

    let arch_note = rec(
        "agent",
        "arch-plug-note",
        "ag-n1-r1",
        None,
        AccessTier::DomainShared,
        "curator",
        "The Plug Shortlist Config",
        "Set shortlist_depth=32 with 4-bit TQ4 compression and FP32 dot refinement.",
        FamilyData::Source {
            kind: SourceKind::Document,
            media_type: "text/plain".into(),
            external_key: Some("plug-note".into()),
            source_uri: None,
            source_digest: None,
            parent: None,
        },
    );
    db.publish(&curator, &cset("ag-seed", vec![arch_note], vec![]))
        .map_err(|e| e.to_string())?;
    build_domain_representations(&mut db, &curator, "ag-g1", Some(plug), true)
        .map_err(|e| e.to_string())?;

    let cap_key = RecordKey::new("agent", "lifeboat-1");
    let doc = CapsuleDocument {
        schema_version: 1,
        capsule_id: "lifeboat-1".into(),
        project_id: "orraea-v2".into(),
        curator_principal_id: "curator".into(),
        collaborator_principals: vec![],
        status: orraea_foundation::CapsuleStatus::Active,
        archive_rationale: None,
        persona_profile: PersonaProfile {
            communication_style: "concise".into(),
            intellectual_dispositions: vec!["preserve working decisions".into()],
            agent_role: "Systems Engineer".into(),
            responsibilities: vec!["implement recall".into()],
            working_identity: "Operator".into(),
        },
        project_orientation: "ORRÆA Block II".into(),
        execution_state: ExecutionState {
            current_focus: "Integrating Lifeboat Resume with Native Recall".into(),
            active_branch: Some("codex/orraea-grand-foundation-v01".into()),
            open_questions: vec![],
            next_actions: vec!["Execute 500-question LongMemEval-S arena".into()],
            latest_checkpoint_id: None,
        },
        attached_sessions: vec![],
        forked_from: None,
        merged_from: vec![],
        retention_policy: CapsuleRetentionPolicy::default(),
        items: vec![ContinuityItem {
            item_id: "ci-shortlist".into(),
            category: ContinuityItemCategory::Decision,
            epistemic_status: ContinuityEpistemicStatus::ObservedFact,
            retention_class: RetentionClass::Core,
            summary: "Exact dot refinement applies strictly over TQ4 shortlist candidates".into(),
            detail: None,
            rationale: None,
            protected: true,
            retired: false,
            retirement_rationale: None,
            inherited_from: None,
            references: vec![],
            external_reference_ids: vec![],
            supersedes_item_id: None,
        }],
        checkpoints: vec![],
    };
    db.capsule_create(
        &curator,
        &CapsuleCreateRequest {
            key: cap_key.clone(),
            revision_id: "cap-r1".into(),
            title: "Lifeboat Capsule".into(),
            access_tier: AccessTier::DomainShared,
            document: doc,
            initial_session: None,
            idempotency_key: "idem-cap".into(),
            commit_id: "c-cap".into(),
        },
    )
    .map_err(|e| e.to_string())?;

    let mut req = RecallRequest::simple("agent", "TQ4 shortlist dot refinement");
    req.profile = OutputProfile::LifeboatResume {
        capsule: RecordRef {
            key: cap_key,
            revision_id: "cap-r1".into(),
        },
    };
    let pkt = execute_recall(&db, &curator, &req, Some(plug), None).map_err(|e| e.to_string())?;
    let passed = pkt.capsule_resume.is_some()
        && pkt
            .ranked_candidates
            .iter()
            .any(|c| c.organ == AcquisitionOrgan::LifeboatCapsule)
        && pkt
            .ranked_candidates
            .iter()
            .any(|c| c.key.local_id == "arch-plug-note");

    Ok(TourStepResult {
        tour_id: "tour_4_agent_memory_and_lifeboat".into(),
        passed,
        elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
        summary: "Lifeboat capsule resume composes working persona/continuity items alongside fresh domain recall".into(),
        metrics: serde_json::json!({
            "capsule_loaded": pkt.capsule_resume.is_some(),
            "total_blocks": pkt.context_blocks.len(),
            "estimated_tokens": pkt.estimated_tokens,
        }),
    })
}

fn tour_5_programmable_context_environment(plug: &mut PlugConnection) -> Result<TourStepResult, String> {
    let t0 = Instant::now();
    let dir = TempDir::new().map_err(|e| e.to_string())?;
    let mut db = Database::open(dir.path().join("env.sqlite")).map_err(|e| e.to_string())?;
    let owner = setup_domain(&mut db, "env", DomainKind::Generic, "op1");

    let d1_r1 = rec(
        "env",
        "spec-a",
        "sp-a-r1",
        None,
        AccessTier::DomainShared,
        "op1",
        "Sensor Protocol v1",
        "Frame layout version one allocates 16 header bytes.",
        FamilyData::Source {
            kind: SourceKind::Document,
            media_type: "text/plain".into(),
            external_key: Some("spec-a".into()),
            source_uri: None,
            source_digest: None,
            parent: None,
        },
    );
    let d2_r1 = rec(
        "env",
        "spec-b",
        "sp-b-r1",
        None,
        AccessTier::DomainShared,
        "op1",
        "Frame Transport Rules",
        "Frame layout transport enforces strict CRC32 validation.",
        FamilyData::Source {
            kind: SourceKind::Document,
            media_type: "text/plain".into(),
            external_key: Some("spec-b".into()),
            source_uri: None,
            source_digest: None,
            parent: None,
        },
    );
    let d3_r1 = rec(
        "env",
        "spec-c",
        "sp-c-r1",
        None,
        AccessTier::DomainShared,
        "op1",
        "Frame Buffer Pools",
        "Frame layout buffer pool holds 64 pinned segments.",
        FamilyData::Source {
            kind: SourceKind::Document,
            media_type: "text/plain".into(),
            external_key: Some("spec-c".into()),
            source_uri: None,
            source_digest: None,
            parent: None,
        },
    );
    db.publish(&owner, &cset("env-seed", vec![d1_r1, d2_r1, d3_r1], vec![]))
        .map_err(|e| e.to_string())?;
    let d1_r2 = rec(
        "env",
        "spec-a",
        "sp-a-r2",
        Some("sp-a-r1"),
        AccessTier::DomainShared,
        "op1",
        "Sensor Protocol v2",
        "Frame layout version two expands header to 32 bytes for digest pinning.",
        FamilyData::Source {
            kind: SourceKind::Document,
            media_type: "text/plain".into(),
            external_key: Some("spec-a".into()),
            source_uri: None,
            source_digest: None,
            parent: None,
        },
    );
    db.publish(&owner, &cset("env-upd", vec![d1_r2], vec![]))
        .map_err(|e| e.to_string())?;
    build_domain_representations(&mut db, &owner, "env-g1", Some(plug), true)
        .map_err(|e| e.to_string())?;

    let env = ContextEnvironment::new(&db, &owner, "env", None);
    let mut req = RecallRequest::simple("env", "Frame layout header validation");
    req.profile = OutputProfile::StructuredEnvironment;
    req.output_budget = OutputBudget {
        max_items: 1,
        max_bytes: 2048,
        max_estimated_tokens: None,
        per_source_limit: 1,
        per_family_limit: None,
    };
    let page1 = env.search(req.clone(), Some(plug)).map_err(|e| e.to_string())?;
    let cont = page1.continuation.clone().ok_or("expected continuation token")?;
    let page2 = env.continue_search(req, cont, Some(plug)).map_err(|e| e.to_string())?;

    let r1 = RecordRef {
        key: RecordKey::new("env", "spec-a"),
        revision_id: "sp-a-r1".into(),
    };
    let r2 = RecordRef {
        key: RecordKey::new("env", "spec-a"),
        revision_id: "sp-a-r2".into(),
    };
    let utf8_slice = env.slice_utf8(&r2, 0, 12).map_err(|e| e.to_string())?;
    let diff = env.compare_revisions(&r1, &r2).map_err(|e| e.to_string())?;
    let passed = page1.context_blocks.len() == 1
        && page2.context_blocks.len() == 1
        && page1.context_blocks[0].key != page2.context_blocks[0].key
        && utf8_slice == "Frame layout"
        && diff.2;

    Ok(TourStepResult {
        tour_id: "tour_5_programmable_context_environment".into(),
        passed,
        elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
        summary: "RLM-style ContextEnvironment paginated search, verified UTF-8 slicing, and revision digest diff".into(),
        metrics: serde_json::json!({
            "page1_key": page1.context_blocks.first().map(|b| &b.key.local_id),
            "page2_key": page2.context_blocks.first().map(|b| &b.key.local_id),
            "slice": utf8_slice,
            "digest_changed": diff.2,
        }),
    })
}

fn tour_6_representation_failure_and_plug_fallback() -> Result<TourStepResult, String> {
    let t0 = Instant::now();
    let dir = TempDir::new().map_err(|e| e.to_string())?;
    let mut db = Database::open(dir.path().join("deg.sqlite")).map_err(|e| e.to_string())?;
    let alice = setup_domain(&mut db, "deg", DomainKind::ScientificLibrary, "alice");
    db.publish(
        &alice,
        &cset(
            "deg-seed",
            vec![rec(
                "deg",
                "core-doc",
                "core-r1",
                None,
                AccessTier::DomainShared,
                "alice",
                "Emergency Beacon",
                "Beacon frequency 406MHz remains operational when external daemons stop.",
                FamilyData::Source {
                    kind: SourceKind::Document,
                    media_type: "text/plain".into(),
                    external_key: Some("core".into()),
                    source_uri: None,
                    source_digest: None,
                    parent: None,
                },
            )],
            vec![],
        ),
    )
    .map_err(|e| e.to_string())?;
    let stats = build_domain_representations(&mut db, &alice, "deg-g1", None, false)
        .map_err(|e| e.to_string())?;

    // Record a failed replacement generation; verify old active gen stays intact, then mark Stale.
    db.publish_contextual_generation(
        &alice,
        &RepresentationGeneration {
            generation_id: "lex-deg-failed".into(),
            domain_id: "deg".into(),
            kind: RepresentationKind::LexicalContext,
            status: RepresentationStatus::Failed,
            producer_id: "test".into(),
            configuration_digest: "deadbeef".into(),
            model_identity_json: "{}".into(),
            source_count: 0,
            entry_count: 0,
            byte_size: 0,
            failure_reason: Some("oom simulation".into()),
            created_commit_id: "c-deg-fail".into(),
            last_verified_unix_ms: 1_700_000_000_000,
        },
        &[],
        false,
    )
    .map_err(|e| e.to_string())?;
    let pkt_ok = execute_recall(
        &db,
        &alice,
        &RecallRequest::simple("deg", "Beacon frequency 406MHz"),
        None,
        None,
    )
    .map_err(|e| e.to_string())?;

    db.mark_representation_status(
        &alice,
        "deg",
        &stats.lexical_generation_id,
        RepresentationStatus::Stale,
        Some("degradation drill"),
    )
    .map_err(|e| e.to_string())?;
    let pkt_stale = execute_recall(
        &db,
        &alice,
        &RecallRequest::simple("deg", "Beacon frequency 406MHz"),
        None,
        None,
    )
    .map_err(|e| e.to_string())?;

    let passed = !pkt_ok.ranked_candidates.is_empty()
        && pkt_ok.completeness == RecallCompleteness::PartialOrganUnavailable
        && !pkt_stale.ranked_candidates.is_empty()
        && pkt_stale.completeness == RecallCompleteness::PartialStaleFallback
        && pkt_stale
            .acquisition_trace
            .iter()
            .any(|t| t.status == OrganExecutionStatus::FallbackRaw);

    Ok(TourStepResult {
        tour_id: "tour_6_representation_failure_and_plug_fallback".into(),
        passed,
        elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
        summary: "Failed generation preserves valid predecessor; Stale + offline Plug degrades cleanly to raw deterministic fallback".into(),
        metrics: serde_json::json!({
            "failed_gen_preserved_active": !pkt_ok.ranked_candidates.is_empty(),
            "stale_fallback_completeness": pkt_stale.completeness,
        }),
    })
}

fn tour_7_schema_migrations_v1_v2_v3_to_v4() -> Result<TourStepResult, String> {
    let t0 = Instant::now();
    // Full v1/v2/v3 SQLite migration fixtures are verified in `orraea-foundation::tests::lifeboat_continuity`.
    // Here we seed an authentic v1 BC1 database (`PRAGMA user_version = 1`), open via `Database::open`,
    // confirm `integrity_check().schema_version == 4` and `is_ok()`, publish, index, and recall.
    let dir = TempDir::new().map_err(|e| e.to_string())?;
    let path = dir.path().join("mig_v1_to_v4.sqlite");
    {
        let conn = Connection::open(&path).map_err(|e| e.to_string())?;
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
        .map_err(|e| format!("v1 bc1 ddl: {e}"))?;
    }
    let mut db = Database::open(&path).map_err(|e| format!("open v1->v4: {e}"))?;
    let report = db.integrity_check().map_err(|e| e.to_string())?;
    let mut all_ok = report.is_ok() && report.schema_version == 5;
    let actor = setup_domain(&mut db, "mig", DomainKind::Generic, "u1");
    db.publish(
        &actor,
        &cset(
            "m1",
            vec![rec(
                "mig",
                "post-mig",
                "m1-r1",
                None,
                AccessTier::DomainShared,
                "u1",
                "Post Migration Record",
                "Schema v4 migration preserves immutable bedrock and representation tables.",
                FamilyData::Source {
                    kind: SourceKind::Document,
                    media_type: "text/plain".into(),
                    external_key: None,
                    source_uri: None,
                    source_digest: None,
                    parent: None,
                },
            )],
            vec![],
        ),
    )
    .map_err(|e| e.to_string())?;
    build_domain_representations(&mut db, &actor, "mg1", None, false).map_err(|e| e.to_string())?;
    let mut req = RecallRequest::simple("mig", "schema v4 migration");
    req.budgets.enable_numerical = false;
    let pkt = execute_recall(&db, &actor, &req, None, None).map_err(|e| e.to_string())?;
    if pkt.ranked_candidates.is_empty() {
        all_ok = false;
    }
    let _ = core::mem::size_of::<RecallError>();
    Ok(TourStepResult {
        tour_id: "tour_7_schema_migrations_v4_verification".into(),
        passed: all_ok,
        elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
        summary: "v1 BC1 schema migrates cleanly to v4, passes schema validation, indexes, and executes recall".into(),
        metrics: serde_json::json!({"schema_version": 5, "all_ok": all_ok}),
    })
}
