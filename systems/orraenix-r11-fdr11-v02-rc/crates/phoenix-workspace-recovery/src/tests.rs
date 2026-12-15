use super::*;
use phoenix_app_core::{KernelCommand, KernelError, PhoenixKernel};
use phoenix_workspace::{EntryId, WorkspaceDocument, WorkspaceError};

#[test]
fn verified_recovery_keeps_source_identity_and_only_one_active_root() -> Result<()> {
    let base = std::env::temp_dir().join(format!("phoenix-recovery-{}", uuid::Uuid::new_v4()));
    let original = base.join("original").join("workspace.json");
    let scene = base.join("scene");
    let kernel = PhoenixKernel::start_production_at_root(original.clone(), scene.clone())?;
    let original_identity = kernel.workspace_writer().identity().clone();
    let lease = kernel
        .snapshot()?
        .active_document_lease
        .context("fixture lease")?;
    kernel.execute(KernelCommand::SaveDocument {
        lease: lease.token(),
        content: "# Lantern\n\nA saved revision.".into(),
    })?;
    let lease = kernel
        .snapshot()?
        .active_document_lease
        .context("saved fixture lease")?;
    assert!(matches!(
        PhoenixKernel::start(original.with_file_name("other.json"), None),
        Err(KernelError::Workspace(WorkspaceError::WorkspaceInUse(_)))
    ));
    assert!(matches!(
        PhoenixKernel::start_production_at_root(
            base.join("other").join("workspace.json"),
            scene.clone()
        ),
        Err(KernelError::Workspace(WorkspaceError::WorkspaceInUse(_)))
    ));
    assert!(create_backup(&original, Some(&scene), &base.join("busy")).is_err());
    kernel.shutdown()?;
    drop(kernel);

    let bundle = base.join("backup");
    let backup = create_backup(&original, Some(&scene), &bundle)?;
    let left = base.join("restored-a");
    let right = base.join("restored-b");
    restore_backup(&bundle, &left, false)?;
    restore_backup(&bundle, &right, false)?;
    let resume = left.join("workspace.json");
    let alternate = right.join("workspace.json");
    assert_eq!(
        inspect_standby(&resume)?.recall_namespace,
        Some(original_identity.recall_namespace)
    );
    assert_eq!(inspect_standby(&alternate)?.backup_hash, backup.backup_hash);
    assert!(matches!(
        PhoenixKernel::start(resume.clone(), None),
        Err(KernelError::Workspace(WorkspaceError::RecoveryStandby(_)))
    ));
    assert!(activate_backup(&resume, false).is_err());
    let original_open = PhoenixKernel::start_production_at_root(original.clone(), scene)?;
    assert!(activate_backup(&resume, true).is_err());
    original_open.shutdown()?;
    drop(original_open);
    activate_backup(&resume, true)?;

    assert!(matches!(
        PhoenixKernel::start(original.clone(), None),
        Err(KernelError::Workspace(
            WorkspaceError::WorkspaceLineageElsewhere(_)
        ))
    ));
    assert!(matches!(
        PhoenixKernel::start(alternate.clone(), None),
        Err(KernelError::Workspace(WorkspaceError::RecoveryStandby(_)))
    ));
    let reopened = PhoenixKernel::start_production(resume.clone())?;
    assert_eq!(reopened.workspace_writer().identity(), &original_identity);
    assert_eq!(
        reopened
            .snapshot()?
            .active_document_lease
            .context("recovered lease")?
            .token(),
        lease.token()
    );
    assert!(activate_backup(&alternate, true).is_err());
    reopened.shutdown()?;
    drop(reopened);

    let manifest_path = bundle.join(MANIFEST);
    let (mut manifest, _) = BackupManifest::read(&manifest_path)?;
    let missing = manifest
        .files
        .iter()
        .find(|file| file.path.ends_with(".psa"))
        .context("scene dependency")?
        .path
        .clone();
    // Make every supplied payload hash consistent while omitting a
    // dependency required by the current scene pointer.
    manifest.files.retain(|file| file.path != missing);
    fs::remove_file(bundle.join(PAYLOAD).join(files::relative(&missing)?))?;
    fs::write(&manifest_path, serde_json::to_vec_pretty(&manifest)?)?;
    assert!(verify_backup(&bundle).is_err());
    fs::remove_dir_all(base)?;
    Ok(())
}

#[test]
fn legacy_rollback_reopens_without_migrating_the_source() -> Result<()> {
    let base = std::env::temp_dir().join(format!("phoenix-pre-migration-{}", uuid::Uuid::new_v4()));
    let source = base.join("source").join("workspace.json");
    let workspace = WorkspaceDocument::seeded();
    workspace.save_atomic(&source)?;
    let base_lease = phoenix_workspace::open_document(&source, &workspace, EntryId(3))?;
    let saved = phoenix_workspace::commit_document(
        &source,
        &workspace,
        base_lease.token(),
        "Saved fixture.",
    )?;
    let bundle = base.join("bundle");
    assert_eq!(create_backup(&source, None, &bundle)?.workspace_id, None);
    let destination = base.join("rollback");
    assert!(restore_backup(&bundle, &destination, false).is_err());
    restore_backup(&bundle, &destination, true)?;
    let path = destination.join("workspace.json");
    let reopened = WorkspaceDocument::load(&path)?;
    assert_eq!(
        phoenix_workspace::open_document(&path, &reopened, EntryId(3))?.token(),
        saved.token()
    );
    assert!(WorkspaceIdentity::read(&destination)?.is_none());
    fs::remove_dir_all(base)?;
    Ok(())
}

#[test]
fn recovery_rejects_escaped_and_reserved_windows_paths() {
    for path in [
        "../body",
        "voices/../body",
        "C:/body",
        r"voices\file",
        "note.txt:stream",
        "NUL.txt",
        "dir./x",
        "dir /x",
        "/root",
        "//share",
    ] {
        assert!(files::relative(path).is_err(), "{path}");
    }
    assert!(files::relative("Reader assets/évidence.lab").is_ok());
}

#[test]
fn migration_and_replay_keep_the_exact_legacy_conversation_source_id() -> Result<()> {
    use phoenix_memory_contract::{deterministic_id, ParticipantRole};
    use phoenix_memory_coordinator::{CommittedTurn, ConversationKey, IngestTurn, IngestionOrigin};
    use std::sync::Arc;

    let root =
        std::env::temp_dir().join(format!("phoenix-legacy-binding-{}", uuid::Uuid::new_v4()));
    let original = root.join("origin").join("workspace.json");
    WorkspaceDocument::seeded().save_atomic(&original)?;
    let digest = *blake3::hash(original.to_string_lossy().as_bytes()).as_bytes();
    let external_id: Arc<[u8]> = Arc::from(&b"fixture-conversation"[..]);
    let expected = deterministic_id(b"source/conversation", &[&digest, &external_id]);
    let turn = || IngestTurn {
        conversation: ConversationKey {
            external_id: Arc::clone(&external_id),
            started_at_millis: 3000,
        },
        committed_turn: CommittedTurn {
            external_id: Arc::from(&b"fixture-turn"[..]),
            ordinal: 0,
            role: ParticipantRole::User,
            event_time_millis: 3000,
            reply_to_ordinal: None,
            actor_entity_id: 91,
            model_identity_index: None,
            content: "Remember the lantern.".into(),
            origin: IngestionOrigin::ExternalConversation,
        },
    };
    let legacy = phoenix_app_core::ResidentMemory::open(&original, 0)?;
    assert_eq!(legacy.conversation_source_id(&external_id).0, expected);
    let legacy_generation = legacy.ingest_turn(turn())?;
    assert_eq!(legacy_generation.graph.header().namespace_hash, digest);
    drop((legacy, legacy_generation));

    let migrated = PhoenixKernel::start(original.clone(), None)?;
    assert_eq!(
        migrated.workspace_writer().identity().recall_namespace,
        digest
    );
    assert!(migrated.workspace_writer().identity().legacy_namespace);
    let bound_id = migrated.workspace_writer().identity().workspace_id.clone();
    migrated.shutdown()?;
    drop(migrated);
    let bundle = root.join("bundle");
    create_backup(&original, None, &bundle)?;
    let destination = root.join("recovered");
    restore_backup(&bundle, &destination, false)?;
    let recovered = destination.join("workspace.json");
    activate_backup(&recovered, true)?;
    let restored = PhoenixKernel::start(recovered, None)?;
    assert_eq!(
        restored.workspace_writer().identity().workspace_id,
        bound_id
    );
    restored.execute(KernelCommand::IngestMemoryTurn(Box::new(turn())))?;
    let namespace = restored.workspace_writer().identity().recall_namespace;
    let anchored = restored
        .snapshot()?
        .resident_memory
        .publication
        .context("replayed publication")?;
    assert_eq!(anchored.graph.header().namespace_hash, digest);
    assert_eq!(
        deterministic_id(b"source/conversation", &[&namespace, &external_id]),
        expected
    );
    drop(anchored);
    restored.shutdown()?;
    drop(restored);
    fs::remove_dir_all(root)?;
    Ok(())
}

#[test]
fn reader_bookmark_cast_and_portrait_dependencies_survive_recovery() -> Result<()> {
    use phoenix_reader_session::{
        plan_plain_chapter, CastProfile, DocumentBinding, ReaderSession, SessionStore,
        SnapshotStore, VoiceLibrary, VoiceProfile,
    };
    use phoenix_workspace::{
        EntityMedia, EntityPortrait, MediaChange, RegistryEntityDraft, StoryBookId,
    };

    let root =
        std::env::temp_dir().join(format!("phoenix-reader-recovery-{}", uuid::Uuid::new_v4()));
    let original = root.join("writer").join("workspace.json");
    WorkspaceDocument::seeded().save_atomic(&original)?;
    let kernel = PhoenixKernel::start(original.clone(), None)?;
    let lease = kernel
        .snapshot()?
        .active_document_lease
        .context("fixture source")?;
    kernel.execute(KernelCommand::SaveDocument {
        lease: lease.token(),
        content: "Mara waits. The lantern burns.".into(),
    })?;
    let snapshot = kernel.snapshot()?;
    let lease = snapshot
        .active_document_lease
        .context("fixture saved lease")?;
    let owner = kernel.workspace_writer();
    let plan = plan_plain_chapter(
        &lease.content,
        DocumentBinding::from_lease(owner.identity().recall_namespace, &lease)?,
    )?;
    let reader = original.parent().context("fixture root")?.join("reader");
    let snapshots = SnapshotStore::open(reader.join("snapshots"))?;
    snapshots.retain(&lease)?;
    snapshots.retain_plan(&plan)?;
    let voices = VoiceLibrary::open(reader.join("voices"))?;
    let choice = voices.save(&VoiceProfile {
        id: [18; 32],
        revision: 1,
        name: "Fixture narrator".into(),
        description: "Clear narration.".into(),
        reference: None,
        default_delivery: String::new(),
        seed: 42,
    })?;
    let mut old_key = blake3::Hasher::new();
    old_key.update(original.as_os_str().to_string_lossy().as_bytes());
    old_key.update(&lease.entry_id.0.to_le_bytes());
    let old_key = *old_key.finalize().as_bytes();
    assert_eq!(owner.identity().reader_book_key(lease.entry_id), old_key);
    voices.select(old_key, choice)?;
    voices.save_cast(
        &CastProfile {
            revision: 1,
            document: plan.spec().document,
            narrator: choice,
            members: Vec::new(),
            assignments: Vec::new(),
        },
        &lease.content,
        &plan,
    )?;
    let mut sessions = SessionStore::open(reader.join("sessions"))?;
    let mut listening = ReaderSession::new([9; 32], &plan, choice.fingerprint)?;
    listening.bookmark(42)?;
    sessions.checkpoint(&listening, &plan, 0, true)?;
    fs::write(
        original.with_extension("reader.json"),
        serde_json::to_vec(&serde_json::json!({"storage": reader}))?,
    )?;
    let entity = match kernel
        .execute(KernelCommand::CreateRegistryEntity(Box::new(
            RegistryEntityDraft {
                label: "Mara".into(),
                kind: serde_json::from_value(serde_json::json!("character"))?,
                custom_kind: None,
                origin_document: None,
                aliases: None,
            },
        )))?
        .outcome
    {
        phoenix_app_core::KernelOutcome::RegistryEntityEdited(entity) => entity.entity_id,
        _ => anyhow::bail!("fixture entity missing"),
    };
    let png = root.join("portrait.png");
    let pixels = hex_png();
    fs::write(&png, &pixels)?;
    let portrait = EntityPortrait::import_owned(owner, &png, None)?;
    EntityMedia::update_owned(
        owner,
        StoryBookId::SingleNote(lease.entry_id),
        entity,
        &kernel.snapshot()?.entity_registry,
        MediaChange::Portrait(Some(portrait.clone())),
    )?;
    drop((sessions, snapshots, voices));
    kernel.shutdown()?;
    drop(kernel);

    let bundle = root.join("bundle");
    let evidence = create_backup(&original, None, &bundle)?
        .reader
        .context("Reader proof")?;
    assert_eq!(
        (
            evidence.voices,
            evidence.casts,
            evidence.sessions,
            evidence.bookmarks,
            evidence.selections,
        ),
        (1, 1, 1, 1, 1)
    );
    let restored = root.join("restored");
    restore_backup(&bundle, &restored, false)?;
    let destination = restored.join("workspace.json");
    assert_eq!(inspect_standby(&destination)?.reader, Some(evidence));
    let restored_identity = WorkspaceIdentity::read(&restored)?.context("restore identity")?;
    let restored_voices = VoiceLibrary::open(restored.join(READER_STORAGE).join("voices"))?;
    assert_eq!(
        restored_voices.selected(restored_identity.reader_book_key(lease.entry_id))?,
        Some(choice)
    );
    drop(restored_voices);
    let portrait_path = portrait.open(&destination)?;
    assert!(portrait_path.starts_with(&restored));
    assert_eq!(fs::read(&portrait_path)?, pixels);
    fs::remove_dir_all(root)?;
    Ok(())
}

fn hex_png() -> Vec<u8> {
    let hex = "89504e470d0a1a0a0000000d4948445200000001000000010804000000b51c0c020000000b4944415478da6364f80f00010501012718e3660000000049454e44ae426082";
    hex.as_bytes()
        .chunks_exact(2)
        .map(|pair| u8::from_str_radix(std::str::from_utf8(pair).unwrap(), 16).unwrap())
        .collect()
}
