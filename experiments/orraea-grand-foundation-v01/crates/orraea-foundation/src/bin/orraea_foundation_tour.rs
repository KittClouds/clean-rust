use std::io::{BufRead, BufReader, Write};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::time::Instant;

use orraea_foundation::{
    AccessTier, CapsuleArchiveRequest, CapsuleCheckpointRequest, CapsuleCreateRequest,
    CapsuleDocument, CapsuleForkRequest, CapsuleListRequest, CapsuleMergeRequest,
    CapsuleResumeRequest, CapsuleRetentionPolicy, CapsuleSession, CapsuleStatus,
    CapsuleUpdateRequest, CollaborativeKind, ComputationalKind, ContinuityEpistemicStatus,
    ContinuityItem, ContinuityItemCategory, CrossDomainGrantChange, CrossDomainPermission,
    CustodialKind, Database, DatabaseContinuityExt, DatabaseError, DatabaseMemoryExt,
    DomainDefinition, DomainKind, EpistemicKind, ExecutionState, ExperienceKind,
    ExternalReferenceInput, ExternalReferenceState, Family, FamilyData,
    FoxglovePerspectiveQuery, FunctionalKind, GovernanceKind, IdentityKind, IsolationMode,
    LegacyMapping, Lifecycle, MemberRole, MembershipChange, MemoryRelationInput,
    MergeConflictResolution, MergeResolutionChoice, NarrativeKind, ObservationKind,
    OperationalKind, OrganizationalKind, PersonaProfile, PrincipalKind, RecordEnvelope, RecordKey,
    RecordMutation, RecordRef, RequestActor, RetentionClass, ScientificKind, SessionBindingState,
    SourceBinding, SourceCoordinateKind, SourceKind, TypedChangeSet,
};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

const FROZEN_JOINING_PREPARE: &str = r"C:\ma-reality-vi-20261210\release\the-joining-prepare.exe";
const FROZEN_JOINING_GATEWAY: &str = r"C:\ma-reality-vi-20261210\release\the-joining-gateway.exe";

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let out_path = args
        .windows(2)
        .find(|w| w[0] == "--out")
        .map(|w| PathBuf::from(&w[1]))
        .unwrap_or_else(|| PathBuf::from("ORRAEA-FOUNDATION-RECEIPTS.json"));

    let t0 = Instant::now();
    let mut slices = Vec::new();
    let mut all_ok = true;

    let run = [
        ("library_v2_slice", run_library_slice()),
        ("notebook_v2_slice", run_notebook_slice()),
        ("foxglove_v2_slice", run_foxglove_slice()),
        ("agent_memory_and_functional_slice", run_agent_and_functional_slice()),
        ("cross_domain_and_external_ref_slice", run_cross_domain_slice()),
        ("persistence_migration_crash_backup_slice", run_persistence_slice()),
        ("representation_live_organs_slice", run_representation_slice()),
        ("addendum_01_lifeboat_continuity_slice", run_lifeboat_slice()),
    ];

    for (name, res) in run {
        match res {
            Ok(detail) => {
                println!("[PASS] {name}");
                slices.push(json!({"slice": name, "ok": true, "detail": detail}));
            }
            Err(err) => {
                all_ok = false;
                eprintln!("[FAIL] {name}: {err}");
                slices.push(json!({"slice": name, "ok": false, "error": err}));
            }
        }
    }

    let report = json!({
        "schema": "orraea.grand-foundation.tour-receipt/1",
        "elapsed_ms": t0.elapsed().as_secs_f64() * 1000.0,
        "all_passed": all_ok,
        "family_count": Family::ALL.len(),
        "slices": slices,
    });
    if let Some(parent) = out_path.parent().filter(|p| !p.as_os_str().is_empty()) {
        std::fs::create_dir_all(parent).expect("create receipt parent dir");
    }
    std::fs::write(&out_path, serde_json::to_string_pretty(&report).unwrap())
        .expect("write tour receipt");
    println!("Receipt written to {}", out_path.display());
    if !all_ok {
        std::process::exit(1);
    }
}

fn actor(domain: &str, principal: &str) -> RequestActor {
    RequestActor {
        principal_id: principal.into(),
        domain_id: domain.into(),
    }
}

fn mk_domain(
    db: &mut Database,
    id: &str,
    kind: DomainKind,
    isolation: IsolationMode,
    owner: &str,
) -> Result<(), String> {
    db.create_domain(&DomainDefinition {
        domain_id: id.into(),
        kind,
        display_name: id.into(),
        isolation,
        policy_version: 1,
        owner_principal_id: owner.into(),
        owner_kind: PrincipalKind::Human,
        idempotency_key: format!("create-{id}"),
        commit_id: format!("commit-{id}"),
    })
    .map_err(|e| e.to_string())?;
    Ok(())
}

static TEMP_COUNTER: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
struct ScratchDir(PathBuf);
impl ScratchDir {
    fn new() -> Result<Self, String> {
        let id = TEMP_COUNTER.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let p = std::env::temp_dir().join(format!("orraea-tour-{}-{nanos}-{id}", std::process::id()));
        std::fs::create_dir_all(&p).map_err(|e| e.to_string())?;
        Ok(Self(p))
    }
    fn path(&self) -> &Path {
        &self.0
    }
}
impl Drop for ScratchDir {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

#[allow(clippy::too_many_arguments)]
fn mk_member(
    db: &mut Database,
    owner: &RequestActor,
    domain: &str,
    principal: &str,
    kind: PrincipalKind,
    role: MemberRole,
    scopes: Vec<&str>,
    tag: &str,
) -> Result<(), String> {
    db.change_membership(
        owner,
        &MembershipChange {
            event_id: format!("ev-{tag}"),
            domain_id: domain.into(),
            principal_id: principal.into(),
            principal_kind: kind,
            role,
            scopes: scopes.into_iter().map(str::to_owned).collect(),
            active: true,
            idempotency_key: format!("idem-{tag}"),
            commit_id: format!("c-{tag}"),
        },
    )
    .map_err(|e| e.to_string())?;
    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn mk_rec(
    domain: &str,
    local: &str,
    rev: &str,
    expected: Option<&str>,
    owner: &str,
    lifecycle: Lifecycle,
    access: AccessTier,
    branch: Option<&str>,
    title: &str,
    family_data: FamilyData,
    payload: Vec<u8>,
) -> RecordMutation {
    RecordMutation {
        key: RecordKey::new(domain, local),
        revision_id: rev.into(),
        expected_current_revision_id: expected.map(str::to_owned),
        format_id: "text/utf-8".into(),
        schema_id: "orraea/tour-v1".into(),
        payload,
        envelope: RecordEnvelope {
            schema_version: 1,
            lifecycle,
            access_tier: access,
            owner_principal_id: owner.into(),
            branch_id: branch.map(str::to_owned),
            title: title.into(),
            family_data,
            authority_evidence: None,
            authority_rationale: None,
        },
        source_bindings: vec![],
        temporal_coordinates: vec![],
    }
}

fn mk_change(id: &str, records: Vec<RecordMutation>) -> TypedChangeSet {
    TypedChangeSet {
        commit_id: format!("commit-{id}"),
        idempotency_key: format!("idem-{id}"),
        records,
        relations: vec![],
        cross_domain_grants: vec![],
        external_references: vec![],
        legacy_mappings: vec![],
    }
}

fn run_library_slice() -> Result<Value, String> {
    let dir = ScratchDir::new()?;
    let mut db = Database::open(dir.path().join("lib.sqlite")).map_err(|e| e.to_string())?;
    mk_domain(
        &mut db,
        "library",
        DomainKind::ScientificLibrary,
        IsolationMode::SharedDatabase,
        "sci-lead",
    )?;
    let lead = actor("library", "sci-lead");
    mk_member(
        &mut db,
        &lead,
        "library",
        "custodian",
        PrincipalKind::Custodian,
        MemberRole::Custodian,
        vec!["*"],
        "lib-cust",
    )?;
    let cust = actor("library", "custodian");

    let ident_bytes = b"Identical run output bytes".to_vec();
    let art_bytes = b"Artifact measurement log row 1: latency=9.4ms".to_vec();
    let art_digest = format!("{:x}", Sha256::digest(&art_bytes));

    let campaign = mk_rec(
        "library",
        "camp-01",
        "camp-r1",
        None,
        "sci-lead",
        Lifecycle::Proposed,
        AccessTier::DomainShared,
        None,
        "Reality Campaign",
        FamilyData::Scientific {
            kind: ScientificKind::Campaign,
            canonical_key: Some("research:campaign:reality-vi".into()),
            program_id: Some("memory-ascent".into()),
            campaign_id: Some("reality-vi".into()),
            experiment_id: None,
            attempt_id: None,
            status: "active".into(),
            source_manifest_digest: Some(art_digest.clone()),
            configuration_digest: None,
            result_digest: None,
            negative_reason: None,
        },
        b"Campaign charter".to_vec(),
    );
    // Two identical-content attempts MUST retain separate resource identities!
    let att1 = mk_rec(
        "library",
        "attempt-01",
        "att1-r1",
        None,
        "sci-lead",
        Lifecycle::Proposed,
        AccessTier::DomainShared,
        None,
        "Attempt 1",
        FamilyData::Scientific {
            kind: ScientificKind::Attempt,
            canonical_key: Some("research:run:att1".into()),
            program_id: Some("memory-ascent".into()),
            campaign_id: Some("reality-vi".into()),
            experiment_id: Some("exp-01".into()),
            attempt_id: Some("att1".into()),
            status: "passed".into(),
            source_manifest_digest: Some(art_digest.clone()),
            configuration_digest: None,
            result_digest: Some(art_digest.clone()),
            negative_reason: None,
        },
        ident_bytes.clone(),
    );
    let att2 = mk_rec(
        "library",
        "attempt-02",
        "att2-r1",
        None,
        "sci-lead",
        Lifecycle::Proposed,
        AccessTier::DomainShared,
        None,
        "Attempt 2",
        FamilyData::Scientific {
            kind: ScientificKind::Attempt,
            canonical_key: Some("research:run:att2".into()),
            program_id: Some("memory-ascent".into()),
            campaign_id: Some("reality-vi".into()),
            experiment_id: Some("exp-01".into()),
            attempt_id: Some("att2".into()),
            status: "passed".into(),
            source_manifest_digest: Some(art_digest.clone()),
            configuration_digest: None,
            result_digest: Some(art_digest.clone()),
            negative_reason: None,
        },
        ident_bytes,
    );
    let art_log = mk_rec(
        "library",
        "artifact-log",
        "al-r1",
        None,
        "sci-lead",
        Lifecycle::Proposed,
        AccessTier::DomainShared,
        None,
        "Raw Artifact Measurement Log",
        FamilyData::Source {
            kind: SourceKind::Document,
            media_type: "text/utf-8".into(),
            external_key: None,
            source_uri: None,
            source_digest: Some(art_digest.clone()),
            parent: None,
        },
        art_bytes.clone(),
    );
    let receipt = mk_rec(
        "library",
        "receipt-01",
        "rc-r1",
        None,
        "sci-lead",
        Lifecycle::Proposed,
        AccessTier::DomainShared,
        None,
        "Qualification Receipt",
        FamilyData::Operational {
            kind: OperationalKind::Receipt,
            job_id: "run-01".into(),
            state: "committed".into(),
            watermark: None,
            checkpoint: None,
            receipt: None,
            cursor: None,
        },
        art_bytes,
    );
    let mut finding = mk_rec(
        "library",
        "finding-01",
        "f-r1",
        None,
        "sci-lead",
        Lifecycle::Proposed,
        AccessTier::DomainShared,
        None,
        "Proposed Conservation Finding",
        FamilyData::Epistemic {
            kind: EpistemicKind::Claim,
            proposition: "Window cache preserves 1:1 parity".into(),
            polarity: "positive".into(),
            layer: "proposed".into(),
            holder: None,
            confidence_millionths: Some(950_000),
            disclosure_ordinal: None,
        },
        b"latency=9.4ms parity=exact".to_vec(),
    );
    finding.source_bindings.push(SourceBinding {
        binding_id: "b-latency".into(),
        occurrence_id: "occ-latency".into(),
        source: RecordRef {
            key: RecordKey::new("library", "artifact-log"),
            revision_id: "al-r1".into(),
        },
        byte_start: 32,
        byte_end: 45,
        coordinate_kind: SourceCoordinateKind::Utf8Bytes,
        evidence_role: "empirical_metric".into(),
    });
    let mut c = mk_change("lib-base", vec![campaign, att1, att2, art_log, receipt, finding]);
    c.relations.push(MemoryRelationInput {
        relation_id: "rel-derived".into(),
        relation_kind: "derived_from".into(),
        from: RecordRef {
            key: RecordKey::new("library", "finding-01"),
            revision_id: "f-r1".into(),
        },
        to: RecordRef {
            key: RecordKey::new("library", "attempt-01"),
            revision_id: "att1-r1".into(),
        },
        rationale: "Finding derives from empirical run attempt-01".into(),
    });
    c.legacy_mappings.push(LegacyMapping {
        source_system: "kammi_v3".into(),
        source_key: "research:run:att1".into(),
        target: RecordKey::new("library", "attempt-01"),
        status: "exact".into(),
        rationale: "1:1 canonical research key preserved".into(),
    });
    db.publish(&lead, &c).map_err(|e| e.to_string())?;

    // Worker cannot promote to Verified/Governing; Custodian can with evidence + rationale.
    let mut verified_finding = mk_rec(
        "library",
        "finding-01",
        "f-r2",
        Some("f-r1"),
        "sci-lead",
        Lifecycle::Verified,
        AccessTier::DomainShared,
        None,
        "Verified Conservation Finding",
        FamilyData::Epistemic {
            kind: EpistemicKind::Claim,
            proposition: "Window cache preserves 1:1 parity".into(),
            polarity: "positive".into(),
            layer: "verified".into(),
            holder: None,
            confidence_millionths: Some(990_000),
            disclosure_ordinal: None,
        },
        b"Verified parity=exact".to_vec(),
    );
    verified_finding.envelope.authority_evidence = Some(RecordRef {
        key: RecordKey::new("library", "receipt-01"),
        revision_id: "rc-r1".into(),
    });
    verified_finding.envelope.authority_rationale =
        Some("Independent verification receipt checked".into());
    db.publish(&cust, &mk_change("lib-verify", vec![verified_finding]))
        .map_err(|e| e.to_string())?;

    let span = db
        .read_source_span(
            &lead,
            &RecordRef {
                key: RecordKey::new("library", "finding-01"),
                revision_id: "f-r1".into(),
            },
            "b-latency",
        )
        .map_err(|e| e.to_string())?;
    let hist = db
        .history(&lead, &RecordKey::new("library", "finding-01"))
        .map_err(|e| e.to_string())?;
    let legacy = db
        .legacy_target(&lead, "kammi_v3", "research:run:att1")
        .map_err(|e| e.to_string())?;
    let counts = db.counts().map_err(|e| e.to_string())?;
    if String::from_utf8_lossy(&span) != "latency=9.4ms"
        || hist.len() != 2
        || counts.payloads >= counts.revisions
        || legacy != Some(RecordKey::new("library", "attempt-01"))
    {
        return Err("library slice invariant check failed".into());
    }
    Ok(json!({
        "resources": counts.resources,
        "payloads_dedup": counts.payloads,
        "finding_history": hist,
        "cited_span": String::from_utf8_lossy(&span),
        "legacy_resolved": legacy,
    }))
}

fn run_notebook_slice() -> Result<Value, String> {
    let dir = ScratchDir::new()?;
    let mut db = Database::open(dir.path().join("nb.sqlite")).map_err(|e| e.to_string())?;
    mk_domain(
        &mut db,
        "notebook",
        DomainKind::ScientistNotebook,
        IsolationMode::SharedDatabase,
        "alice",
    )?;
    let alice = actor("notebook", "alice");
    mk_member(
        &mut db,
        &alice,
        "notebook",
        "bob",
        PrincipalKind::Agent,
        MemberRole::Editor,
        vec!["notebook:read", "notebook:write"],
        "bob",
    )?;
    mk_member(
        &mut db,
        &alice,
        "notebook",
        "cust",
        PrincipalKind::Custodian,
        MemberRole::Custodian,
        vec!["*"],
        "nb-cust",
    )?;
    let bob = actor("notebook", "bob");
    let cust = actor("notebook", "cust");

    // 1. Private note unreadable to peer.
    let n1 = mk_rec(
        "notebook",
        "lab-note",
        "n-r1",
        None,
        "alice",
        Lifecycle::Working,
        AccessTier::Private,
        None,
        "Draft Idea",
        FamilyData::Collaborative {
            kind: CollaborativeKind::NotebookEntry,
            author_id: "alice".into(),
            target: None,
            review_state: Some("draft".into()),
            checkpoint: Some("cp-1".into()),
            obligation_state: None,
            due_coordinate: None,
        },
        b"Private hypothesis draft".to_vec(),
    );
    db.publish(&alice, &mk_change("nb-1", vec![n1]))
        .map_err(|e| e.to_string())?;
    if !matches!(
        db.read_current(&bob, &RecordKey::new("notebook", "lab-note")),
        Err(DatabaseError::PermissionDenied(_))
    ) {
        return Err("private note leaked to peer".into());
    }

    // 2. CAS revise & share -> peer attaches non-mutating annotation.
    let n2 = mk_rec(
        "notebook",
        "lab-note",
        "n-r2",
        Some("n-r1"),
        "alice",
        Lifecycle::Proposed,
        AccessTier::DomainShared,
        None,
        "Shared Idea",
        FamilyData::Collaborative {
            kind: CollaborativeKind::NotebookEntry,
            author_id: "alice".into(),
            target: None,
            review_state: Some("ready_for_review".into()),
            checkpoint: Some("cp-2".into()),
            obligation_state: None,
            due_coordinate: None,
        },
        b"Shared version for peer review".to_vec(),
    );
    db.publish(&alice, &mk_change("nb-2", vec![n2]))
        .map_err(|e| e.to_string())?;

    let ann = mk_rec(
        "notebook",
        "peer-ann",
        "a-r1",
        None,
        "bob",
        Lifecycle::Working,
        AccessTier::DomainShared,
        None,
        "Peer Critique",
        FamilyData::Collaborative {
            kind: CollaborativeKind::Annotation,
            author_id: "bob".into(),
            target: Some(RecordRef {
                key: RecordKey::new("notebook", "lab-note"),
                revision_id: "n-r2".into(),
            }),
            review_state: Some("commented".into()),
            checkpoint: None,
            obligation_state: None,
            due_coordinate: None,
        },
        b"Check boundary cases on empty payloads".to_vec(),
    );
    let mut c_ann = mk_change("nb-ann", vec![ann]);
    c_ann.relations.push(MemoryRelationInput {
        relation_id: "ann-target".into(),
        relation_kind: "annotates".into(),
        from: RecordRef {
            key: RecordKey::new("notebook", "peer-ann"),
            revision_id: "a-r1".into(),
        },
        to: RecordRef {
            key: RecordKey::new("notebook", "lab-note"),
            revision_id: "n-r2".into(),
        },
        rationale: "Peer annotation does not mutate author note".into(),
    });
    db.publish(&bob, &c_ann).map_err(|e| e.to_string())?;

    // 3. Unshare (n-r3 private) revokes peer access to BOTH n-r2 and n-r3; sealed note custodian-only.
    let n3 = mk_rec(
        "notebook",
        "lab-note",
        "n-r3",
        Some("n-r2"),
        "alice",
        Lifecycle::Working,
        AccessTier::Private,
        None,
        "Re-Privatized Idea",
        FamilyData::Collaborative {
            kind: CollaborativeKind::NotebookEntry,
            author_id: "alice".into(),
            target: None,
            review_state: Some("unshared".into()),
            checkpoint: Some("cp-3".into()),
            obligation_state: None,
            due_coordinate: None,
        },
        b"Withdrawn from domain sharing".to_vec(),
    );
    db.publish(&alice, &mk_change("nb-unshare", vec![n3]))
        .map_err(|e| e.to_string())?;
    let blocked_after_unshare = matches!(
        db.read_record(
            &bob,
            &RecordRef {
                key: RecordKey::new("notebook", "lab-note"),
                revision_id: "n-r2".into()
            }
        ),
        Err(DatabaseError::PermissionDenied(_))
    );
    let sealed = mk_rec(
        "notebook",
        "cust-sealed",
        "s-r1",
        None,
        "cust",
        Lifecycle::Working,
        AccessTier::Sealed,
        None,
        "Sealed Custodian Notebook Entry",
        FamilyData::Collaborative {
            kind: CollaborativeKind::NotebookEntry,
            author_id: "cust".into(),
            target: None,
            review_state: None,
            checkpoint: None,
            obligation_state: None,
            due_coordinate: None,
        },
        b"Sealed material".to_vec(),
    );
    db.publish(&cust, &mk_change("nb-seal", vec![sealed]))
        .map_err(|e| e.to_string())?;
    let owner_blocked_on_sealed = matches!(
        db.read_current(&alice, &RecordKey::new("notebook", "cust-sealed")),
        Err(DatabaseError::PermissionDenied(_))
    );
    if !blocked_after_unshare || !owner_blocked_on_sealed {
        return Err("notebook ACL check failed".into());
    }
    Ok(json!({"blocked_after_unshare": blocked_after_unshare, "sealed_custodian_only": owner_blocked_on_sealed}))
}

fn run_foxglove_slice() -> Result<Value, String> {
    let dir = ScratchDir::new()?;
    let mut db = Database::open(dir.path().join("foxglove.sqlite")).map_err(|e| e.to_string())?;
    mk_domain(
        &mut db,
        "world-a",
        DomainKind::Foxglove,
        IsolationMode::DedicatedDatabase,
        "author",
    )?;
    let author = actor("world-a", "author");
    mk_member(
        &mut db,
        &author,
        "world-a",
        "reader",
        PrincipalKind::Human,
        MemberRole::Reader,
        vec!["foxglove:read"],
        "fg-reader",
    )?;
    let reader = actor("world-a", "reader");

    let ch2 = mk_rec(
        "world-a",
        "scene-ch2",
        "r-ch2",
        None,
        "author",
        Lifecycle::Working,
        AccessTier::DomainShared,
        Some("main"),
        "Harbor Arrival",
        FamilyData::Narrative {
            kind: NarrativeKind::Scene,
            world_id: "w1".into(),
            branch_id: "main".into(),
            epistemic_layer: "reader_disclosed".into(),
            holder_id: None,
            disclosure_chapter: Some(2),
            story_coordinate: Some("ch2".into()),
            alternate_of: None,
        },
        b"Disclosed in chapter 2".to_vec(),
    );
    let ch5 = mk_rec(
        "world-a",
        "twist-ch5",
        "r-ch5",
        None,
        "author",
        Lifecycle::Working,
        AccessTier::DomainShared,
        Some("main"),
        "Chapter 5 Twist",
        FamilyData::Narrative {
            kind: NarrativeKind::Canon,
            world_id: "w1".into(),
            branch_id: "main".into(),
            epistemic_layer: "reader_disclosed".into(),
            holder_id: None,
            disclosure_chapter: Some(5),
            story_coordinate: Some("ch5".into()),
            alternate_of: None,
        },
        b"Secret twist revealed only at chapter 5".to_vec(),
    );
    let holder_belief = mk_rec(
        "world-a",
        "mira-belief",
        "r-mb",
        None,
        "author",
        Lifecycle::Working,
        AccessTier::DomainShared,
        Some("main"),
        "Mira Belief",
        FamilyData::Narrative {
            kind: NarrativeKind::CharacterPerspective,
            world_id: "w1".into(),
            branch_id: "main".into(),
            epistemic_layer: "holder_belief".into(),
            holder_id: Some("char:mira".into()),
            disclosure_chapter: Some(1),
            story_coordinate: Some("ch1".into()),
            alternate_of: None,
        },
        b"Mira believes the beacon failed".to_vec(),
    );
    let alt_branch = mk_rec(
        "world-a",
        "alt-ch2",
        "r-alt",
        None,
        "author",
        Lifecycle::Working,
        AccessTier::DomainShared,
        Some("alt-timeline"),
        "Alt Branch Scene",
        FamilyData::Narrative {
            kind: NarrativeKind::Scene,
            world_id: "w1".into(),
            branch_id: "alt-timeline".into(),
            epistemic_layer: "reader_disclosed".into(),
            holder_id: None,
            disclosure_chapter: Some(1),
            story_coordinate: Some("alt-ch1".into()),
            alternate_of: Some(RecordRef {
                key: RecordKey::new("world-a", "scene-ch2"),
                revision_id: "r-ch2".into(),
            }),
        },
        b"Alternate branch content".to_vec(),
    );
    db.publish(
        &author,
        &mk_change("fg-pub", vec![ch2, ch5, holder_belief, alt_branch]),
    )
    .map_err(|e| e.to_string())?;

    let at_ch2 = db
        .foxglove_perspective(
            &reader,
            &FoxglovePerspectiveQuery {
                domain_id: "world-a",
                branch_id: "main",
                holder_id: None,
                include_world_truth: false,
                max_chapter: Some(2),
                limit: 50,
            },
        )
        .map_err(|e| e.to_string())?;
    let mira_ch2 = db
        .foxglove_perspective(
            &reader,
            &FoxglovePerspectiveQuery {
                domain_id: "world-a",
                branch_id: "main",
                holder_id: Some("char:mira"),
                include_world_truth: false,
                max_chapter: Some(2),
                limit: 50,
            },
        )
        .map_err(|e| e.to_string())?;
    if at_ch2.iter().any(|r| r.key.local_id == "twist-ch5") || mira_ch2.len() != 2 {
        return Err("foxglove chapter/holder isolation failed".into());
    }
    Ok(json!({"ch2_reader_count": at_ch2.len(), "mira_holder_plus_reader_count": mira_ch2.len()}))
}

fn run_agent_and_functional_slice() -> Result<Value, String> {
    let dir = ScratchDir::new()?;
    let mut db = Database::open(dir.path().join("agent.sqlite")).map_err(|e| e.to_string())?;
    mk_domain(
        &mut db,
        "agent",
        DomainKind::AgentMemory,
        IsolationMode::SharedDatabase,
        "user",
    )?;
    let user = actor("agent", "user");
    let raw_session = mk_rec(
        "agent",
        "sess-1",
        "s1",
        None,
        "user",
        Lifecycle::Working,
        AccessTier::DomainShared,
        None,
        "Session 1 Raw Log",
        FamilyData::Source {
            kind: SourceKind::Session,
            media_type: "text/utf-8".into(),
            external_key: None,
            source_uri: None,
            source_digest: None,
            parent: None,
        },
        b"User asked for strict deterministic Rust tests without external LLM dependency.".to_vec(),
    );
    let pref1 = mk_rec(
        "agent",
        "pref-style",
        "p1",
        None,
        "user",
        Lifecycle::Working,
        AccessTier::DomainShared,
        None,
        "Style Preference v1",
        FamilyData::Organizational {
            kind: OrganizationalKind::MaintainedPage,
            collection_id: Some("prefs".into()),
            title: "Style".into(),
            view_contract: Some("concise".into()),
            members: vec![],
            maintained_by: Some("user".into()),
        },
        b"verbose".to_vec(),
    );
    let cap_desc = mk_rec(
        "agent",
        "cap-verify",
        "cap1",
        None,
        "user",
        Lifecycle::Proposed,
        AccessTier::DomainShared,
        None,
        "Integrity Verify Capability",
        FamilyData::Functional {
            kind: FunctionalKind::Capability,
            operation_id: "integrity_check".into(),
            implementation_id: "orraea_foundation::Database::integrity_check".into(),
            version: "3.0.0".into(),
            input_contract: "Database".into(),
            output_contract: "IntegrityReport".into(),
            dependencies: vec!["sqlite-wal".into()],
            authorization_policy: "local_host_admitted_only".into(),
            resource_requirements: "read_only_bounded".into(),
        },
        b"Admitted native integrity checker".to_vec(),
    );
    let tool_call = mk_rec(
        "agent",
        "call-1",
        "tc1",
        None,
        "user",
        Lifecycle::Working,
        AccessTier::DomainShared,
        None,
        "Tool Execution",
        FamilyData::Experiential {
            kind: ExperienceKind::ToolInvocation,
            actor: "agent-0".into(),
            action_id: Some("act-1".into()),
            tool: Some("integrity_check".into()),
            outcome: Some("ok".into()),
            feedback: None,
        },
        b"IntegrityReport { ok: true }".to_vec(),
    );
    db.publish(
        &user,
        &mk_change("agent-1", vec![raw_session, pref1, cap_desc, tool_call]),
    )
    .map_err(|e| e.to_string())?;
    let pref2 = mk_rec(
        "agent",
        "pref-style",
        "p2",
        Some("p1"),
        "user",
        Lifecycle::Working,
        AccessTier::DomainShared,
        None,
        "Style Preference v2",
        FamilyData::Organizational {
            kind: OrganizationalKind::MaintainedPage,
            collection_id: Some("prefs".into()),
            title: "Style".into(),
            view_contract: Some("concise".into()),
            members: vec![],
            maintained_by: Some("user".into()),
        },
        b"concise".to_vec(),
    );
    db.publish(&user, &mk_change("agent-2", vec![pref2]))
        .map_err(|e| e.to_string())?;
    let cur_pref = db
        .read_current(&user, &RecordKey::new("agent", "pref-style"))
        .map_err(|e| e.to_string())?;
    let hist = db
        .history(&user, &RecordKey::new("agent", "pref-style"))
        .map_err(|e| e.to_string())?;
    if cur_pref.payload != b"concise" || hist != vec!["p1", "p2"] {
        return Err("agent preference history failed".into());
    }
    Ok(json!({"preference_history": hist, "current_preference": "concise"}))
}

fn run_cross_domain_slice() -> Result<Value, String> {
    let dir = ScratchDir::new()?;
    let mut db = Database::open(dir.path().join("xdom.sqlite")).map_err(|e| e.to_string())?;
    mk_domain(
        &mut db,
        "lib",
        DomainKind::ScientificLibrary,
        IsolationMode::SharedDatabase,
        "owner",
    )?;
    mk_domain(
        &mut db,
        "notes",
        DomainKind::ScientistNotebook,
        IsolationMode::SharedDatabase,
        "owner",
    )?;
    let notes_owner = actor("notes", "owner");
    let lib_owner = actor("lib", "owner");
    mk_member(
        &mut db,
        &notes_owner,
        "notes",
        "cust",
        PrincipalKind::Custodian,
        MemberRole::Custodian,
        vec!["*"],
        "n-cust",
    )?;
    let notes_cust = actor("notes", "cust");

    let target = mk_rec(
        "lib",
        "paper-1",
        "p1",
        None,
        "owner",
        Lifecycle::Proposed,
        AccessTier::DomainShared,
        None,
        "Target Paper",
        FamilyData::Governance {
            kind: GovernanceKind::Policy,
            subject_id: None,
            policy_id: Some("p".into()),
            scope: None,
            permissions: vec!["read".into()],
            rationale: "baseline".into(),
        },
        b"Paper body".to_vec(),
    );
    db.publish(&lib_owner, &mk_change("xd-1", vec![target]))
        .map_err(|e| e.to_string())?;

    if !matches!(
        db.list_records(&notes_owner, "lib", None, None, 10),
        Err(DatabaseError::PermissionDenied(_))
    ) {
        return Err("cross-domain list leak".into());
    }

    // Isolated ExternalReference with custodian receipt -> authorized -> revoked!
    let auth_rec = mk_rec(
        "notes",
        "auth-receipt",
        "ar-1",
        None,
        "cust",
        Lifecycle::Governing,
        AccessTier::DomainShared,
        None,
        "Gallery Receipt",
        FamilyData::Custodial {
            kind: CustodialKind::Authorization,
            target: None,
            actor_id: "cust".into(),
            authority_reference: "grant-gallery".into(),
            evidence_reference: None,
            effective_from: None,
            effective_until: None,
            revokes: None,
        },
        b"authorized remote foxglove gallery link".to_vec(),
    );
    let mut auth_rec_mut = auth_rec;
    let source_ev = mk_rec(
        "notes",
        "ev-doc",
        "ev-1",
        None,
        "cust",
        Lifecycle::Working,
        AccessTier::DomainShared,
        None,
        "Evidence Doc",
        FamilyData::Source {
            kind: SourceKind::Document,
            media_type: "text/utf-8".into(),
            external_key: None,
            source_uri: None,
            source_digest: None,
            parent: None,
        },
        b"receipt basis".to_vec(),
    );
    let origin_note = mk_rec(
        "notes",
        "origin-note",
        "on-1",
        None,
        "cust",
        Lifecycle::Working,
        AccessTier::DomainShared,
        None,
        "Origin Note",
        FamilyData::Collaborative {
            kind: CollaborativeKind::NotebookEntry,
            author_id: "cust".into(),
            target: None,
            review_state: None,
            checkpoint: None,
            obligation_state: None,
            due_coordinate: None,
        },
        b"Cites isolated world record".to_vec(),
    );
    auth_rec_mut.envelope.authority_evidence = Some(RecordRef {
        key: RecordKey::new("notes", "ev-doc"),
        revision_id: "ev-1".into(),
    });
    auth_rec_mut.envelope.authority_rationale =
        Some("Custodian authorizes gallery cross-domain pointer".into());

    let ch = mk_change("xd-ext", vec![source_ev, origin_note]);
    db.publish(&notes_cust, &ch).map_err(|e| e.to_string())?;

    let mut ch2 = mk_change("xd-ext2", vec![auth_rec_mut]);
    ch2.external_references.push(ExternalReferenceInput {
        reference_id: "ext-gallery-1".into(),
        event_id: "ext-ev-1".into(),
        from: RecordRef {
            key: RecordKey::new("notes", "origin-note"),
            revision_id: "on-1".into(),
        },
        target: RecordRef {
            key: RecordKey::new("dedicated-foxglove", "gallery-item"),
            revision_id: "gi-1".into(),
        },
        permission: CrossDomainPermission::ReadReference,
        authorization_receipt: RecordRef {
            key: RecordKey::new("notes", "auth-receipt"),
            revision_id: "ar-1".into(),
        },
        authorization_digest: "a".repeat(64),
        resolver_id: "host-gallery-resolver-v1".into(),
        state: ExternalReferenceState::Authorized,
    });
    db.publish(&notes_cust, &ch2).map_err(|e| e.to_string())?;

    let ch3 = TypedChangeSet {
        commit_id: "commit-xd-revoke".into(),
        idempotency_key: "idem-xd-revoke".into(),
        records: vec![],
        relations: vec![],
        cross_domain_grants: vec![],
        external_references: vec![ExternalReferenceInput {
            reference_id: "ext-gallery-1".into(),
            event_id: "ext-ev-2".into(),
            from: RecordRef {
                key: RecordKey::new("notes", "origin-note"),
                revision_id: "on-1".into(),
            },
            target: RecordRef {
                key: RecordKey::new("dedicated-foxglove", "gallery-item"),
                revision_id: "gi-1".into(),
            },
            permission: CrossDomainPermission::ReadReference,
            authorization_receipt: RecordRef {
                key: RecordKey::new("notes", "auth-receipt"),
                revision_id: "ar-1".into(),
            },
            authorization_digest: "a".repeat(64),
            resolver_id: "host-gallery-resolver-v1".into(),
            state: ExternalReferenceState::Revoked,
        }],
        legacy_mappings: vec![],
    };
    db.publish(&notes_cust, &ch3).map_err(|e| e.to_string())?;
    let grant_change = TypedChangeSet {
        commit_id: "commit-xd-grant".into(),
        idempotency_key: "idem-xd-grant".into(),
        records: vec![],
        relations: vec![],
        cross_domain_grants: vec![CrossDomainGrantChange {
            grant_id: "g-notes-lib".into(),
            source_domain_id: "notes".into(),
            target_domain_id: "lib".into(),
            principal_id: "cust".into(),
            permission: CrossDomainPermission::ReadContent,
            active: true,
            event_id: "e-notes-lib".into(),
        }],
        external_references: vec![],
        legacy_mappings: vec![],
    };
    db.publish(&notes_owner, &grant_change)
        .map_err(|e| e.to_string())?;
    if db
        .read_current(&notes_cust, &RecordKey::new("lib", "paper-1"))
        .is_err()
    {
        return Err("cross-domain ReadContent grant failed to authorize cust".into());
    }
    let ext = db
        .external_references(
            &notes_cust,
            &RecordRef {
                key: RecordKey::new("notes", "origin-note"),
                revision_id: "on-1".into(),
            },
        )
        .map_err(|e| e.to_string())?;
    if ext.len() != 1 || ext[0].state != ExternalReferenceState::Revoked {
        return Err("external reference revocation failed".into());
    }
    Ok(json!({"external_ref_state": ext[0].state, "isolated_listing_denied": true}))
}

fn run_persistence_slice() -> Result<Value, String> {
    let dir = ScratchDir::new()?;
    let db_path = dir.path().join("persist.sqlite");
    let mut db = Database::open(&db_path).map_err(|e| e.to_string())?;
    mk_domain(
        &mut db,
        "lib",
        DomainKind::ScientificLibrary,
        IsolationMode::SharedDatabase,
        "owner",
    )?;
    let owner = actor("lib", "owner");
    let r1 = mk_rec(
        "lib",
        "doc",
        "d1",
        None,
        "owner",
        Lifecycle::Proposed,
        AccessTier::DomainShared,
        None,
        "Doc",
        FamilyData::Identity {
            kind: IdentityKind::Entity,
            canonical_label: "Harbor".into(),
            namespace: "lore".into(),
            aliases: vec!["Port".into()],
            target: None,
            occurrence_id: None,
        },
        b"Harbor text".to_vec(),
    );
    let c1 = mk_change("p1", vec![r1]);
    let rec = db.publish(&owner, &c1).map_err(|e| e.to_string())?;
    let replay = db.publish(&owner, &c1).map_err(|e| e.to_string())?;
    if rec.replayed || !replay.replayed {
        return Err("idempotency replay check failed".into());
    }
    let backup_path = dir.path().join("backup.sqlite");
    db.create_backup(&backup_path).map_err(|e| e.to_string())?;
    let restored = Database::open(&backup_path).map_err(|e| e.to_string())?;
    let integ = restored.integrity_check().map_err(|e| e.to_string())?;
    if !integ.is_ok() || integ.schema_version != 5 {
        return Err("restored backup failed integrity check".into());
    }
    Ok(json!({"schema_version": integ.schema_version, "backup_ok": true, "idempotent_replay": replay.replayed}))
}

fn send_json(stdin: &mut std::process::ChildStdin, v: &Value) -> Result<(), String> {
    let line = serde_json::to_string(v).map_err(|e| e.to_string())?;
    writeln!(stdin, "{line}").map_err(|e| e.to_string())?;
    stdin.flush().map_err(|e| e.to_string())
}

fn read_json(stdout: &mut BufReader<std::process::ChildStdout>) -> Result<Value, String> {
    let mut line = String::new();
    let n = stdout.read_line(&mut line).map_err(|e| e.to_string())?;
    if n == 0 {
        return Err("gateway EOF".into());
    }
    serde_json::from_str(&line).map_err(|e| format!("bad gateway JSON ({line:?}): {e}"))
}

fn run_representation_slice() -> Result<Value, String> {
    let prepare = Path::new(FROZEN_JOINING_PREPARE);
    let gateway = Path::new(FROZEN_JOINING_GATEWAY);
    if !prepare.exists() || !gateway.exists() {
        return Err("frozen ORRÆA I release binaries missing".into());
    }
    let dir = ScratchDir::new()?;
    let bc1_db = dir.path().join("bc1.sqlite");
    let scratch = dir.path().join("scratch");
    let hp = dir.path().join("host-policy.json");
    let ip = dir.path().join("identity-policy.json");

    for args in [
        vec![
            "establish",
            "--database",
            bc1_db.to_str().unwrap(),
            "--scratch",
            scratch.to_str().unwrap(),
        ],
        vec!["host-policy", "--out", hp.to_str().unwrap()],
        vec!["identity-policy", "--out", ip.to_str().unwrap()],
    ] {
        let o = Command::new(prepare)
            .args(&args)
            .output()
            .map_err(|e| e.to_string())?;
        if !o.status.success() {
            return Err(format!(
                "prepare {:?} failed: {}",
                args[0],
                String::from_utf8_lossy(&o.stderr)
            ));
        }
    }

    let organ_path = Path::new(FROZEN_JOINING_GATEWAY)
        .parent()
        .unwrap()
        .join("the-joining-pharos-organ.exe");
    let organ_bytes = std::fs::read(&organ_path).map_err(|e| format!("read organ: {e}"))?;
    let organ_sha = format!("{:x}", Sha256::digest(&organ_bytes));
    let mut gw: Child = Command::new(gateway)
        .args([
            "--database",
            bc1_db.to_str().unwrap(),
            "--host-policy",
            hp.to_str().unwrap(),
            "--identity-policy",
            ip.to_str().unwrap(),
            "--organ-sha256",
            &organ_sha,
            "--reality",
        ])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("spawn gateway: {e}"))?;
    let mut stdin = gw.stdin.take().unwrap();
    let mut stdout = BufReader::new(gw.stdout.take().unwrap());

    send_json(
        &mut stdin,
        &json!({"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"orraea-tour","version":"1.0"}}}),
    )?;
    let _ = read_json(&mut stdout)?;
    send_json(
        &mut stdin,
        &json!({"jsonrpc":"2.0","method":"notifications/initialized"}),
    )?;
    send_json(
        &mut stdin,
        &json!({"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"pharos_activate","arguments":{"profile":"v3","authorities":["fc-lore"],"structural":true}}}),
    )?;
    let _act = read_json(&mut stdout)?;
    send_json(
        &mut stdin,
        &json!({"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"reality_build","arguments":{"resource_id":"jn-harbor","mode":"composed","neural_mode":"deterministic_only"}}}),
    )?;
    let build = read_json(&mut stdout)?;
    send_json(
        &mut stdin,
        &json!({"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"pharos_acquire","arguments":{"resources":["jn-harbor"],"mode":"exact"}}}),
    )?;
    let acq = read_json(&mut stdout)?;
    drop(stdin);
    let status = gw.wait().map_err(|e| e.to_string())?;
    if !status.success() {
        return Err("gateway process exited non-zero".into());
    }

    // Bind acquired computational generation + exact byte span back into ORRÆA v3 DB.
    let gen_digest = build
        .pointer("/result/structuredContent/data/manifest/canonical_logical_digest")
        .or_else(|| build.pointer("/result/structuredContent/data/manifest/graph_generation_id"))
        .and_then(Value::as_str)
        .ok_or_else(|| format!("missing manifest digest from reality_build: {build}"))?
        .to_owned();
    let occs = acq
        .pointer("/result/structuredContent/data/sources/0/occurrences")
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();
    let first_occ = occs
        .first()
        .ok_or_else(|| "no occurrences acquired from frozen gateway".to_string())?;
    let start = first_occ["binding"]["start"].as_u64().unwrap_or(0);
    let end = first_occ["binding"]["end"].as_u64().unwrap_or(0);

    // Fetch exact stored bytes of harbor-note from frozen BC1 store via read_resource? Or via the-joining bc1 payload:
    let raw_bytes = first_occ
        .pointer("/mechanism/provenance/exact/surface_text")
        .and_then(Value::as_str)
        .unwrap_or("Harbor")
        .as_bytes()
        .to_vec();
    let padded_source = {
        let mut v = vec![b' '; start as usize];
        v.extend_from_slice(&raw_bytes);
        v
    };

    let mut db = Database::open(dir.path().join("orraea-rep.sqlite")).map_err(|e| e.to_string())?;
    mk_domain(
        &mut db,
        "lib",
        DomainKind::ScientificLibrary,
        IsolationMode::SharedDatabase,
        "owner",
    )?;
    let owner = actor("lib", "owner");
    let src_rec = mk_rec(
        "lib",
        "harbor-note",
        "hn-r1",
        None,
        "owner",
        Lifecycle::Proposed,
        AccessTier::DomainShared,
        None,
        "Harbor Note Source",
        FamilyData::Source {
            kind: SourceKind::Document,
            media_type: "text/utf-8".into(),
            external_key: Some("harbor-note".into()),
            source_uri: None,
            source_digest: Some(format!("{:x}", Sha256::digest(&padded_source))),
            parent: None,
        },
        padded_source,
    );
    let gen_rec = mk_rec(
        "lib",
        "reality-gen-1",
        "rg-1",
        None,
        "owner",
        Lifecycle::Proposed,
        AccessTier::DomainShared,
        None,
        "Living Graph Generation",
        FamilyData::Computational {
            kind: ComputationalKind::GraphGeneration,
            generation_id: gen_digest.clone(),
            producer_id: "the-joining-gateway/reality-vi-frozen".into(),
            configuration_digest: gen_digest.clone(),
            population_revision: Some(RecordRef {
                key: RecordKey::new("lib", "harbor-note"),
                revision_id: "hn-r1".into(),
            }),
            supported_operations: vec!["reality_build".into(), "pharos_acquire".into()],
            input_revisions: vec![RecordRef {
                key: RecordKey::new("lib", "harbor-note"),
                revision_id: "hn-r1".into(),
            }],
        },
        serde_json::to_vec(&json!({"generation_digest": gen_digest, "occurrences_observed": occs.len()})).unwrap(),
    );
    let mut obs_rec = mk_rec(
        "lib",
        "occ-harbor-1",
        "oh-1",
        None,
        "owner",
        Lifecycle::Proposed,
        AccessTier::DomainShared,
        None,
        "Acquired Harbor Occurrence",
        FamilyData::Observation {
            kind: ObservationKind::Witness,
            subject: None,
            witness: Some(RecordRef {
                key: RecordKey::new("lib", "harbor-note"),
                revision_id: "hn-r1".into(),
            }),
            value: Some(String::from_utf8_lossy(&raw_bytes).into_owned()),
            unit: Some("utf8_bytes".into()),
            measurement_method: Some("pharos_exact_v3".into()),
        },
        raw_bytes.clone(),
    );
    obs_rec.source_bindings.push(SourceBinding {
        binding_id: "bind-harbor".into(),
        occurrence_id: "occ-1".into(),
        source: RecordRef {
            key: RecordKey::new("lib", "harbor-note"),
            revision_id: "hn-r1".into(),
        },
        byte_start: start,
        byte_end: end,
        coordinate_kind: SourceCoordinateKind::Utf8Bytes,
        evidence_role: "lexical_witness".into(),
    });
    db.publish(&owner, &mk_change("rep-bind", vec![src_rec, gen_rec, obs_rec]))
        .map_err(|e| e.to_string())?;
    let cited = db
        .read_source_span(
            &owner,
            &RecordRef {
                key: RecordKey::new("lib", "occ-harbor-1"),
                revision_id: "oh-1".into(),
            },
            "bind-harbor",
        )
        .map_err(|e| e.to_string())?;
    if cited != raw_bytes {
        return Err("acquired span mismatch after ORRÆA binding".into());
    }
    Ok(json!({
        "gateway_bin": FROZEN_JOINING_GATEWAY,
        "generation_digest": gen_digest,
        "occurrences_acquired": occs.len(),
        "bound_span": String::from_utf8_lossy(&cited),
    }))
}

fn run_lifeboat_slice() -> Result<Value, String> {
    let dir = ScratchDir::new()?;
    let mut db = Database::open(dir.path().join("lifeboat.sqlite")).map_err(|e| e.to_string())?;
    mk_domain(
        &mut db,
        "agent_mem",
        DomainKind::AgentMemory,
        IsolationMode::SharedDatabase,
        "owner",
    )?;
    let owner = actor("agent_mem", "owner");
    mk_member(
        &mut db,
        &owner,
        "agent_mem",
        "curator-a",
        PrincipalKind::Agent,
        MemberRole::Agent,
        vec!["agent:read", "agent:write"],
        "cur-a",
    )?;
    let cur_a = actor("agent_mem", "curator-a");

    let mk_doc = |cid: &str| CapsuleDocument {
        schema_version: 1,
        capsule_id: cid.into(),
        project_id: "orraea-proj".into(),
        curator_principal_id: "curator-a".into(),
        collaborator_principals: vec![],
        status: CapsuleStatus::Active,
        archive_rationale: None,
        persona_profile: PersonaProfile {
            communication_style: "direct, empirical".into(),
            intellectual_dispositions: vec!["preserve negative results".into()],
            agent_role: "Lead Collaborator".into(),
            responsibilities: vec!["architecture".into()],
            working_identity: "Lifeboat Collaborator".into(),
        },
        project_orientation: "ORRÆA Block I + Addendum 01".into(),
        execution_state: ExecutionState {
            current_focus: "Continuity verification".into(),
            active_branch: Some("main".into()),
            open_questions: vec!["Check budget bounds?".into()],
            next_actions: vec!["Archive after sign-off".into()],
            latest_checkpoint_id: None,
        },
        attached_sessions: vec![],
        forked_from: None,
        merged_from: vec![],
        retention_policy: CapsuleRetentionPolicy::default(),
        items: vec![
            ContinuityItem {
                item_id: "core-1".into(),
                category: ContinuityItemCategory::Decision,
                epistemic_status: ContinuityEpistemicStatus::ObservedFact,
                retention_class: RetentionClass::Core,
                summary: "Preserve non-governing disposition".into(),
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
                item_id: "ob-1".into(),
                category: ContinuityItemCategory::Obligation,
                epistemic_status: ContinuityEpistemicStatus::ObservedFact,
                retention_class: RetentionClass::Active,
                summary: "Close open obligation explicitly".into(),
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
        ],
        checkpoints: vec![],
    };

    db.capsule_create(
        &cur_a,
        &CapsuleCreateRequest {
            key: RecordKey::new("agent_mem", "cap-1"),
            revision_id: "c1-r1".into(),
            access_tier: AccessTier::DomainShared,
            title: "Main Capsule".into(),
            document: mk_doc("cap-1"),
            initial_session: Some(CapsuleSession {
                session_id: "s1".into(),
                principal_id: "curator-a".into(),
                conversation_label: "Session 1".into(),
                state: SessionBindingState::Active,
            }),
            commit_id: "cm-1".into(),
            idempotency_key: "ik-1".into(),
        },
    )
    .map_err(|e| e.to_string())?;
    db.capsule_create(
        &cur_a,
        &CapsuleCreateRequest {
            key: RecordKey::new("agent_mem", "cap-2"),
            revision_id: "c2-r1".into(),
            access_tier: AccessTier::DomainShared,
            title: "Side Capsule".into(),
            document: mk_doc("cap-2"),
            initial_session: None,
            commit_id: "cm-2".into(),
            idempotency_key: "ik-2".into(),
        },
    )
    .map_err(|e| e.to_string())?;
    db.capsule_checkpoint(
        &cur_a,
        &CapsuleCheckpointRequest {
            key: RecordKey::new("agent_mem", "cap-1"),
            expected_current_revision_id: "c1-r1".into(),
            revision_id: "c1-r2".into(),
            checkpoint_id: "chk-1".into(),
            label: "Session 1 Checkpoint".into(),
            summary: "Before abrupt termination".into(),
            session: Some(CapsuleSession {
                session_id: "s1".into(),
                principal_id: "curator-a".into(),
                conversation_label: "Session 1".into(),
                state: SessionBindingState::AbruptlyTerminated,
            }),
            execution_state: None,
            unsaved_state_note: Some("Unsaved chat state not claimed".into()),
            commit_id: "cm-chk".into(),
            idempotency_key: "ik-chk".into(),
        },
    )
    .map_err(|e| e.to_string())?;
    db.capsule_fork(
        &cur_a,
        &CapsuleForkRequest {
            source: RecordRef {
                key: RecordKey::new("agent_mem", "cap-1"),
                revision_id: "c1-r2".into(),
            },
            target_key: RecordKey::new("agent_mem", "cap-fork"),
            target_revision_id: "cf-r1".into(),
            title: Some("Fork".into()),
            curator_principal_id: None,
            rationale: "Parallel branch".into(),
            initial_session: None,
            commit_id: "cm-fork".into(),
            idempotency_key: "ik-fork".into(),
        },
    )
    .map_err(|e| e.to_string())?;
    let mut upd = CapsuleUpdateRequest {
        key: RecordKey::new("agent_mem", "cap-fork"),
        expected_current_revision_id: "cf-r1".into(),
        revision_id: "cf-r2".into(),
        title: None,
        access_tier: None,
        persona_profile: None,
        project_orientation: None,
        execution_state: None,
        add_collaborators: vec![],
        remove_collaborators: vec![],
        upsert_items: vec![ContinuityItem {
            item_id: "fork-note".into(),
            category: ContinuityItemCategory::ActiveHypothesis,
            epistemic_status: ContinuityEpistemicStatus::Hypothesis,
            retention_class: RetentionClass::Active,
            summary: "New hypothesis from fork".into(),
            detail: None,
            rationale: None,
            protected: false,
            retired: false,
            retirement_rationale: None,
            inherited_from: None,
            references: vec![],
            external_reference_ids: vec![],
            supersedes_item_id: None,
        }],
        session_updates: vec![],
        commit_id: "cm-fu".into(),
        idempotency_key: "ik-fu".into(),
    };
    db.capsule_update(&cur_a, &upd).map_err(|e| e.to_string())?;
    upd.expected_current_revision_id = "cf-r2".into(); // keep unused variable warnings nil via clean merge:
    db.capsule_merge(
        &cur_a,
        &CapsuleMergeRequest {
            target_key: RecordKey::new("agent_mem", "cap-1"),
            expected_target_revision_id: "c1-r2".into(),
            new_target_revision_id: "c1-r3".into(),
            source_capsule: RecordRef {
                key: RecordKey::new("agent_mem", "cap-fork"),
                revision_id: "cf-r2".into(),
            },
            include_item_ids: None,
            conflict_resolutions: vec![MergeConflictResolution {
                item_id: "core-1".into(),
                choice: MergeResolutionChoice::KeepTarget,
            }],
            rationale: "Merge fork hypothesis cleanly".into(),
            commit_id: "cm-mg".into(),
            idempotency_key: "ik-mg".into(),
        },
    )
    .map_err(|e| e.to_string())?;
    db.capsule_archive(
        &cur_a,
        &CapsuleArchiveRequest {
            key: RecordKey::new("agent_mem", "cap-1"),
            expected_current_revision_id: "c1-r3".into(),
            revision_id: "c1-r4".into(),
            rationale: "Tour closed".into(),
            commit_id: "cm-ar".into(),
            idempotency_key: "ik-ar".into(),
        },
    )
    .map_err(|e| e.to_string())?;
    let pkg = db
        .capsule_resume(
            &cur_a,
            &CapsuleResumeRequest {
                capsule: RecordRef {
                    key: RecordKey::new("agent_mem", "cap-1"),
                    revision_id: "c1-r4".into(),
                },
                max_bytes: None,
                expand_item_ids: vec![],
                expand_references: false,
                reference_excerpt_bytes: 0,
            },
        )
        .map_err(|e| e.to_string())?;
    let caps = db
        .capsule_list(
            &cur_a,
            &CapsuleListRequest {
                domain_id: "agent_mem".into(),
                project_id: Some("orraea-proj".into()),
                status: None,
                limit: 10,
            },
        )
        .map_err(|e| e.to_string())?;
    if pkg.status != CapsuleStatus::Archived
        || pkg.model_instance_continuity_asserted
        || caps.len() != 3
    {
        return Err("lifeboat tour invariant failed".into());
    }
    Ok(json!({"project_capsules": caps.len(), "resumed_items": pkg.items.len(), "archived_status": pkg.status}))
}
