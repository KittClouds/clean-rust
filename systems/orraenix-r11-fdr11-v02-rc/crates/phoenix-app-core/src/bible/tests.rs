use super::*;
use crate::{KernelCommand, PhoenixKernel, StoryBookCommand};
use phoenix_scene_contract::EntityKind;
use phoenix_workspace::{
    BibleKind, BibleScope, RegistryEntityDraft, StoryBookId, StoryEvidenceResolution,
};
use std::{error::Error, path::PathBuf};

type TestResult = Result<(), Box<dyn Error>>;

fn create(kernel: &PhoenixKernel, label: &str) -> Result<u64, Box<dyn Error>> {
    let receipt = kernel.execute(KernelCommand::CreateRegistryEntity(Box::new(
        RegistryEntityDraft {
            label: label.into(),
            kind: EntityKind::Character,
            custom_kind: None,
            origin_document: None,
            aliases: None,
        },
    )))?;
    match receipt.outcome {
        KernelOutcome::RegistryEntityEdited(entity) => Ok(entity.entity_id),
        _ => Err("expected an entity receipt".into()),
    }
}

fn fields(value: &str, scope: BibleScope) -> BibleFields {
    BibleFields {
        key: "Allegiance".into(),
        value: value.into(),
        kind: BibleKind::Established,
        scope,
    }
}

fn fixture(suffix: &str) -> Result<(PathBuf, Arc<PhoenixKernel>), Box<dyn Error>> {
    let path = std::env::temp_dir()
        .join(format!("phoenix-bible-{}-{suffix}", std::process::id()))
        .join("workspace.json");
    let kernel = PhoenixKernel::start(path.clone(), None)?;
    kernel.execute(KernelCommand::SelectEntry(EntryId(3)))?;
    Ok((path, kernel))
}

fn pin(
    kernel: &PhoenixKernel,
    lease: DocumentLeaseToken,
    expected: u64,
    range: Range<usize>,
    entity_id: u64,
    fields: BibleFields,
    supersedes: Option<u64>,
) -> Result<u64, KernelError> {
    let receipt = kernel.execute(KernelCommand::PinBibleFact(Box::new(PinBibleFact {
        lease,
        expected,
        range,
        entity_id,
        fields,
        supersedes,
    })))?;
    let KernelOutcome::BibleFactSaved(id) = receipt.outcome else {
        panic!("expected a Bible receipt")
    };
    Ok(id)
}

#[test]
fn pinned_facts_survive_edit_restart_merge_and_missing_evidence() -> TestResult {
    let (path, kernel) = fixture("durable")?;
    let initial = kernel.snapshot()?;
    let first = initial
        .active_document_lease
        .as_ref()
        .ok_or("source note unavailable")?;
    let KernelOutcome::StoryBookSaved(book) = kernel
        .execute(KernelCommand::SetStoryBook(Box::new(StoryBookCommand {
            expected_workspace_revision: initial.workspace.revision(),
            id: None,
            title: "Lantern Book".into(),
            documents: vec![first.entry_id, EntryId(5)],
        })))?
        .outcome
    else {
        return Err("book was not created".into());
    };
    let book = StoryBookId::Book(book);
    let a = create(&kernel, "Mara")?;
    let b = create(&kernel, "Red Lantern")?;
    let quote = "Mara pledged her sword.";
    let text = format!("Two guards came down the long street leading to the gate. {quote} The lanterns went out as snowfall covered the courtyard.");
    kernel.execute(KernelCommand::SaveDocument {
        lease: first.token(),
        content: text.clone().into(),
    })?;
    let saved = kernel.snapshot()?;
    let lease = saved
        .active_document_lease
        .ok_or("saved note unavailable")?;
    let start = text.find(quote).ok_or("fixture quote missing")?;
    let range = start..start + quote.len();
    assert!(matches!(
        pin(
            &kernel,
            first.token(),
            0,
            range.clone(),
            a,
            fields("Lanterns", BibleScope::Book),
            None
        ),
        Err(KernelError::DocumentLeaseNotActive),
    ));
    assert!(pin(
        &kernel,
        lease.token(),
        0,
        range.clone(),
        u64::MAX,
        fields("Lanterns", BibleScope::Book),
        None
    )
    .is_err());
    let id = pin(
        &kernel,
        lease.token(),
        0,
        range.clone(),
        a,
        fields("Lanterns", BibleScope::Book),
        None,
    )?;
    let other = pin(
        &kernel,
        lease.token(),
        1,
        range.clone(),
        b,
        fields("Guard", BibleScope::Passage),
        None,
    )?;
    kernel.execute(KernelCommand::EditBibleFact(Box::new(EditBibleFact {
        document: lease.entry_id,
        expected: 2,
        id,
        fields: fields("City Lanterns", BibleScope::Book),
    })))?;
    let replacement = pin(
        &kernel,
        lease.token(),
        3,
        range.clone(),
        a,
        fields("Harbor Lanterns", BibleScope::Book),
        Some(id),
    )?;
    kernel.execute(KernelCommand::MergeRegistryEntities {
        kept: a,
        absorbed: b,
    })?;
    let after_merge = kernel.snapshot()?;
    assert_eq!(after_merge.story_bible.as_ref().unwrap().revision(), 4);
    assert_eq!(after_merge.workspace.revision(), saved.workspace.revision());
    kernel.shutdown()?;
    drop(kernel);

    let kernel = PhoenixKernel::start(path.clone(), None)?;
    let snapshot = kernel.snapshot()?;
    let bible = snapshot.story_bible.as_ref().unwrap();
    let facts: Vec<_> = bible
        .facts_for(book, a, &snapshot.entity_registry)
        .collect();
    assert_eq!(
        facts.iter().map(|fact| fact.id).collect::<Vec<_>>(),
        [id, other, replacement]
    );
    assert_eq!(facts[0].fields.value, "City Lanterns");
    assert_eq!(facts[1].entity_id, b);
    assert_eq!(facts[1].fields.scope, BibleScope::Passage);
    assert_eq!(facts[2].supersedes, Some(id));
    assert_eq!(facts[0].evidence.quote(), quote);
    assert_eq!(
        facts[0].resolve_evidence(Some(book), &lease),
        StoryEvidenceResolution::Exact(range.clone())
    );
    assert_eq!(
        facts[0].resolve_evidence(Some(StoryBookId::SingleNote(lease.entry_id)), &lease),
        StoryEvidenceResolution::OutsideScope
    );

    let prefix = "New opening. ";
    kernel.execute(KernelCommand::SaveDocument {
        lease: lease.token(),
        content: format!("{prefix}{text}").into(),
    })?;
    let edited = kernel
        .snapshot()?
        .active_document_lease
        .ok_or("relocated note unavailable")?;
    assert_eq!(
        facts[0].resolve_evidence(Some(book), &edited),
        StoryEvidenceResolution::Relocated(range.start + prefix.len()..range.end + prefix.len())
    );
    kernel.execute(KernelCommand::SaveDocument {
        lease: edited.token(),
        content: "The passage was removed.".into(),
    })?;
    let missing = kernel
        .snapshot()?
        .active_document_lease
        .ok_or("saved note unavailable")?;
    assert_eq!(
        facts[0].resolve_evidence(Some(book), &missing),
        StoryEvidenceResolution::Missing
    );
    assert_eq!(facts[0].evidence.quote(), quote);
    kernel.execute(KernelCommand::SelectEntry(EntryId(5)))?;
    kernel.execute(KernelCommand::RemoveBibleFact {
        document: EntryId(5),
        expected: 4,
        id: other,
    })?;
    let current = kernel.snapshot()?;
    assert!(current.story_bible.as_ref().unwrap().fact(other).is_none());
    assert!(current.story_bible.as_ref().unwrap().fact(id).is_some());

    kernel.shutdown()?;
    drop(kernel);
    std::fs::remove_dir_all(path.parent().unwrap())?;
    Ok(())
}

#[test]
fn stale_writer_reloads_without_overwriting_committed_facts() -> TestResult {
    let (path, first) = fixture("stale")?;
    let entity = create(&first, "Mara")?;
    let lease = first
        .snapshot()?
        .active_document_lease
        .ok_or("source note unavailable")?;
    first.execute(KernelCommand::SaveDocument {
        lease: lease.token(),
        content: "Mara waits.".into(),
    })?;
    let lease = first
        .snapshot()?
        .active_document_lease
        .ok_or("saved note unavailable")?;
    assert!(matches!(
        PhoenixKernel::start(path.clone(), None),
        Err(KernelError::Workspace(WorkspaceError::WorkspaceInUse(_)))
    ));
    let id = pin(
        &first,
        lease.token(),
        0,
        0..4,
        entity,
        fields("Lanterns", BibleScope::Book),
        None,
    )?;
    assert!(matches!(
        pin(
            &first,
            lease.token(),
            0,
            0..4,
            entity,
            fields("Guard", BibleScope::Book),
            None
        ),
        Err(KernelError::Workspace(WorkspaceError::StaleBible {
            expected: 0,
            actual: 1
        })),
    ));
    first.shutdown()?;
    drop(first);
    let second = PhoenixKernel::start(path.clone(), None)?;
    let refreshed = second.snapshot()?.story_bible.unwrap();
    assert_eq!(refreshed.fact(id).unwrap().fields.value, "Lanterns");
    second.shutdown()?;
    drop(second);
    std::fs::remove_dir_all(path.parent().unwrap())?;
    Ok(())
}
