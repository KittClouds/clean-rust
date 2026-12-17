use super::source::{from_range, NameEvidence, ResolvedFact, SentenceSpans};
use super::*;
use crate::appearances::{
    Appearance, AppearanceChapter, AppearanceIndex, AppearanceKey, AppearanceKind,
};
use crate::{EditBibleFact, KernelCommand, KernelOutcome, PinBibleFact, StoryBookCommand};
use phoenix_graph_generation_v2::SpeakerClass;
use phoenix_scene_contract::EntityKind;
use phoenix_workspace::{
    BibleFields, BibleKind, BibleScope, ContentHash, DocumentRevision, RegistryEntityDraft,
};
use std::{error::Error, path::PathBuf};

type TestResult = Result<(), Box<dyn Error>>;

fn text_lease() -> DocumentLease {
    let content: Arc<str> = "Mara passed away. Earlier quote. A weak cue. Mara speaks. Then she speaks again. The end.          North.  South.  West. East.  Morning.".into();
    DocumentLease {
        entry_id: EntryId(3),
        revision: DocumentRevision(1),
        content_hash: ContentHash::of(content.as_bytes()),
        content,
    }
}

fn token_for(lease: &DocumentLease, text: &str) -> Evidence {
    let start = lease.content.find(text).expect("fixture text") as u32;
    from_range(lease, start, start + text.len() as u32).expect("valid fixture span")
}

fn resolved<'a>(id: u64, key: &'a str, value: &'a str, evidence: Evidence) -> ResolvedFact<'a> {
    ResolvedFact {
        id,
        revision: id,
        key,
        value,
        evidence,
        document_order: 0,
        source_end: evidence.end,
    }
}

#[test]
fn end_state_uses_later_authoritative_dialogue_and_presence_gaps_are_informational() {
    let lease = text_lease();
    let book = StoryBookId::SingleNote(lease.entry_id);
    let key = AppearanceKey {
        lease: lease.token(),
        generation: [0; 32],
        registry_revision: 1,
        book,
        workspace_revision: 1,
    };
    let mark = |text: &str, kind| {
        let range = token_for(&lease, text);
        Appearance {
            entity: 1,
            start: range.start,
            end: range.end,
            kind,
        }
    };
    let chapters = (0..9)
        .map(|i| AppearanceChapter {
            title: format!("Chapter {i}").into(),
            start: i * 15,
            end: (i + 1) * 15,
        })
        .collect();
    let gap_rows = [0, 1, 5, 7].map(|i| {
        let start = i * 15;
        Appearance {
            entity: 1,
            start,
            end: start + 3,
            kind: AppearanceKind::Mention,
        }
    });
    let attributed = token_for(&lease, "Mara speaks.");
    let index = AppearanceIndex::continuity_fixture(
        key,
        chapters,
        &gap_rows,
        &[
            mark(
                "A weak cue.",
                AppearanceKind::Dialogue(SpeakerClass::ActionBeat),
            ),
            mark(
                "Mara speaks.",
                AppearanceKind::Dialogue(SpeakerClass::Assigned),
            ),
            mark(
                "Then she speaks again.",
                AppearanceKind::Dialogue(SpeakerClass::Direct),
            ),
        ],
    );
    let facts = HashMap::from_iter([(
        1,
        vec![resolved(
            1,
            "Status",
            "dead",
            token_for(&lease, "Mara passed away."),
        )],
    )]);
    let spans = SentenceSpans::new(&[], &lease);
    let findings = rules::evaluate(
        &facts,
        &EntityRegistry::empty(),
        Some(&index),
        &spans,
        0,
        &[],
        &[],
    );
    let later = findings
        .iter()
        .find(|row| row.reason.rule() == ContinuityRule::EndState)
        .unwrap();
    assert_eq!(later.b, attributed);
    assert_eq!(
        findings
            .iter()
            .filter(|row| row.reason.rule() == ContinuityRule::EndState)
            .count(),
        1
    );

    let chapters = (0..9)
        .map(|i| AppearanceChapter {
            title: format!("Chapter {i}").into(),
            start: i * 15,
            end: (i + 1) * 15,
        })
        .collect();
    let index = AppearanceIndex::continuity_fixture(key, chapters, &gap_rows, &[]);
    let findings = rules::evaluate(
        &HashMap::new(),
        &EntityRegistry::empty(),
        Some(&index),
        &spans,
        0,
        &[],
        &[],
    );
    assert_eq!(findings.len(), 1);
    assert!(matches!(
        &findings[0].reason,
        Reason::LongAbsence { missed_chapters: 3 }
    ));
    assert_eq!((findings[0].a.start, findings[0].b.start), (15, 75));
}

#[test]
fn published_sentence_cannot_carry_a_markdown_fence_into_the_source_link() {
    use bytemuck::Zeroable;
    use phoenix_graph_generation_v2::SentenceRecord;

    let mut lease = text_lease();
    lease.content = "```\r\n\r\nMara spoke clearly.\r\n\r\nA second paragraph.".into();
    lease.content_hash = ContentHash::of(lease.content.as_bytes());
    let mut sentence = SentenceRecord::zeroed();
    sentence.end = lease.content.len() as u32;
    let spans = SentenceSpans::new(&[sentence], &lease);
    let evidence = spans.expand(token_for(&lease, "Mara"));
    assert_eq!(evidence.quote(&lease), Some("Mara spoke clearly."));
}

fn entity(label: &str) -> RegistryEntityDraft {
    RegistryEntityDraft {
        label: label.into(),
        kind: EntityKind::Character,
        custom_kind: None,
        origin_document: None,
        aliases: None,
    }
}

#[test]
fn variant_requires_two_distinct_bindings_and_has_stable_identity() -> TestResult {
    let mut registry = EntityRegistry::empty();
    let first = registry.create_entity(entity("Mara"))?.entity_id;
    let second = registry.create_entity(entity("MARA's"))?.entity_id;
    let lease = text_lease();
    let spans = SentenceSpans::new(&[], &lease);
    let raw_a = token_for(&lease, "Mara passed away.");
    let raw_b = token_for(&lease, "Mara speaks.");
    let witnesses = [
        NameEvidence {
            entity: first,
            raw: raw_a,
            sentence: raw_a,
        },
        NameEvidence {
            entity: second,
            raw: raw_b,
            sentence: raw_b,
        },
    ];
    let evaluate = || {
        rules::evaluate(
            &HashMap::new(),
            &registry,
            None,
            &spans,
            0,
            &witnesses,
            &[vec![first, second].into_boxed_slice()],
        )
    };
    let findings = evaluate();
    assert_eq!(findings.len(), 1);
    assert_eq!(findings[0].reason.rule(), ContinuityRule::NameVariant);
    assert_eq!(evaluate()[0].id, findings[0].id);
    assert_ne!(findings[0].a, findings[0].b);
    let missing = rules::evaluate(
        &HashMap::new(),
        &registry,
        None,
        &spans,
        0,
        &witnesses[..1],
        &[],
    );
    assert!(missing.is_empty());
    Ok(())
}

fn create_kernel(suffix: &str) -> Result<(PathBuf, Arc<PhoenixKernel>), Box<dyn Error>> {
    let path = std::env::temp_dir()
        .join(format!(
            "phoenix-continuity-{}-{suffix}",
            std::process::id()
        ))
        .join("workspace.json");
    let kernel = PhoenixKernel::start(path.clone(), None)?;
    Ok((path, kernel))
}

fn write_fact(
    kernel: &PhoenixKernel,
    note: EntryId,
    name: u64,
    content: &str,
    value: &str,
    kind: BibleKind,
    supersedes: Option<u64>,
) -> Result<u64, Box<dyn Error>> {
    kernel.execute(KernelCommand::SelectEntry(note))?;
    let snapshot = kernel.snapshot()?;
    let opening = snapshot
        .active_document_lease
        .ok_or("expected source note")?;
    if opening.content.as_ref() != content {
        kernel.execute(KernelCommand::SaveDocument {
            lease: opening.token(),
            content: content.into(),
        })?;
    }
    let snapshot = kernel.snapshot()?;
    let lease = snapshot
        .active_document_lease
        .ok_or("expected saved note")?;
    let command = KernelCommand::PinBibleFact(Box::new(PinBibleFact {
        lease: lease.token(),
        expected: snapshot.story_bible.unwrap().revision(),
        range: 0..content.len(),
        entity_id: name,
        fields: BibleFields {
            key: "Status".into(),
            value: value.into(),
            kind,
            scope: BibleScope::Book,
        },
        supersedes,
    }));
    let KernelOutcome::BibleFactSaved(id) = kernel.execute(command)?.outcome else {
        return Err("expected saved fact".into());
    };
    Ok(id)
}

#[test]
fn book_conflict_and_both_dismissal_scopes_survive_restart() -> TestResult {
    let (path, kernel) = create_kernel("restart")?;
    let snapshot = kernel.snapshot()?;
    let KernelOutcome::StoryBookSaved(book_id) = kernel
        .execute(KernelCommand::SetStoryBook(Box::new(StoryBookCommand {
            expected_workspace_revision: snapshot.workspace.revision(),
            id: None,
            title: "Two chapters".into(),
            documents: vec![EntryId(3), EntryId(5)],
        })))?
        .outcome
    else {
        return Err("expected book".into());
    };
    let book = StoryBookId::Book(book_id);
    let KernelOutcome::RegistryEntityEdited(result) = kernel
        .execute(KernelCommand::CreateRegistryEntity(Box::new(entity(
            "Mara",
        ))))?
        .outcome
    else {
        return Err("expected new entity".into());
    };
    let subject = result.entity_id;
    let old = write_fact(
        &kernel,
        EntryId(3),
        subject,
        "Mara fell.",
        "gone",
        BibleKind::Established,
        None,
    )?;
    write_fact(
        &kernel,
        EntryId(3),
        subject,
        "Mara fell.",
        "dead",
        BibleKind::Established,
        Some(old),
    )?;
    write_fact(
        &kernel,
        EntryId(5),
        subject,
        "Mara greeted the guard.",
        "Alive",
        BibleKind::Established,
        None,
    )?;
    write_fact(
        &kernel,
        EntryId(5),
        subject,
        "Mara greeted the guard.",
        "  alive",
        BibleKind::Established,
        None,
    )?;
    let last = write_fact(
        &kernel,
        EntryId(5),
        subject,
        "Mara greeted the guard.",
        "transformed",
        BibleKind::Rumor,
        None,
    )?;
    let review = kernel.scan_continuity()?;
    assert!(!review.has_verified_graph);
    assert_eq!(review.findings.len(), 1);
    assert_eq!(
        review.findings[0].reason.rule(),
        ContinuityRule::ConflictingFacts
    );
    assert_eq!(review.quote(review.findings[0].a), Some("Mara fell."));
    assert_eq!(
        review.quote(review.findings[0].b),
        Some("Mara greeted the guard.")
    );
    let row = ContinuityDismissal::Finding(review.findings[0].id);
    let entity = ContinuityDismissal::Entity {
        rule: ContinuityRule::ConflictingFacts,
        entity: subject,
    };
    kernel.set_continuity_dismissal(book, row, true)?;
    kernel.set_continuity_dismissal(book, entity, true)?;
    kernel.shutdown()?;
    drop(kernel);
    let reopened = PhoenixKernel::start(path.clone(), None)?;
    let review = reopened.scan_continuity()?;
    assert_eq!(review.findings.len(), 1);
    assert!(review.decisions.finding_hidden(&review.findings[0]));
    assert!(reopened
        .set_continuity_dismissal(book, row, false)?
        .finding_hidden(&review.findings[0]));
    assert!(!reopened
        .set_continuity_dismissal(book, entity, false)?
        .finding_hidden(&review.findings[0]));

    let expected = reopened.snapshot()?.story_bible.unwrap().revision();
    reopened.execute(KernelCommand::EditBibleFact(Box::new(EditBibleFact {
        document: EntryId(5),
        expected,
        id: last,
        fields: BibleFields {
            key: "Status".into(),
            value: "transformed".into(),
            kind: BibleKind::Established,
            scope: BibleScope::Passage,
        },
    })))?;
    assert_eq!(reopened.scan_continuity()?.findings.len(), 1);
    reopened.shutdown()?;
    drop(reopened);
    std::fs::remove_dir_all(path.parent().unwrap())?;
    Ok(())
}

#[test]
#[ignore = "run explicitly for the continuity rule benchmark"]
fn benchmark_distinct_values() {
    let lease = text_lease();
    let source = token_for(&lease, "Mara passed away.");
    let input = (0..16384)
        .map(|id| {
            resolved(
                id,
                "Status",
                if id % 2 == 0 { "dead" } else { "alive" },
                source,
            )
        })
        .collect();
    let facts = HashMap::from_iter([(1, input)]);
    let start = std::time::Instant::now();
    let result = rules::evaluate(
        std::hint::black_box(&facts),
        &EntityRegistry::empty(),
        None,
        &SentenceSpans::new(&[], &lease),
        0,
        &[],
        &[],
    );
    assert_eq!(result.len(), 1);
    eprintln!(
        "Continuity grouped 16,384 assertions in {:?}",
        start.elapsed()
    );
}
