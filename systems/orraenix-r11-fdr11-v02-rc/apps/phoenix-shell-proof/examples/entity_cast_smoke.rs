//! Real-device cast and narrator fallback on a copied, published workspace.
#[path = "../src/shell/reader/entity_dialogue.rs"]
mod entity_dialogue;
#[path = "../src/shell/reader/worker.rs"]
#[allow(dead_code)]
mod worker;

use anyhow::Context;
use phoenix_app_core::{appearances::AppearanceIndex, PhoenixKernel};
use phoenix_reader_session::{plan_markdown, ByteRange, PlannerConfig};
use phoenix_workspace::{DocumentLease, EntityMedia, MediaChange};
use std::{
    path::PathBuf,
    sync::Arc,
    thread,
    time::{Duration, Instant},
};
use worker::{
    entity_cast::{catalog, choice, overlay, LinkedDialogue},
    Command,
};

fn main() -> anyhow::Result<()> {
    let workspace = PathBuf::from(
        std::env::args_os()
            .nth(1)
            .context("copied workspace.json")?,
    );
    let publication = workspace.with_file_name("scene-publications-v1");
    let kernel = PhoenixKernel::start_production_at_root(workspace.clone(), publication)?;
    let snapshot = kernel.snapshot()?;
    let lease = snapshot
        .active_document_lease
        .clone()
        .context("active saved note")?;
    let index = AppearanceIndex::build(&snapshot, &lease).context("published speaker evidence")?;
    let scratch = tempfile::tempdir()?;
    let links = scratch.path().join("workspace.json");
    let voices = catalog(&workspace)?;
    let resolve_voice = |name: &str| {
        voices
            .iter()
            .find(|row| row.0 == name)
            .map(|row| row.1)
            .with_context(|| format!("missing {name}"))
    };
    let narrator = resolve_voice("Supertonic M1")?;
    let actor = resolve_voice("Supertonic F1")?;
    let mut config = worker::Config::read(&workspace)?;
    config.load_voices()?;
    let plan = plan_markdown(
        *blake3::hash(workspace.to_string_lossy().as_bytes()).as_bytes(),
        &lease,
        PlannerConfig {
            max_segment_bytes: 512,
            ..Default::default()
        },
    )?
    .plan;
    let mut candidates = Vec::new();
    for character in index.characters.iter() {
        candidates.extend(character.dialogue().iter().map(|span| LinkedDialogue {
            range: ByteRange {
                start: span.start,
                end: span.end,
            },
            entity: character.id,
            character_name: None,
            voice: actor,
        }));
    }
    candidates.sort_unstable_by_key(|line| (line.range.start, line.range.end));
    let cast = overlay(
        &plan,
        &lease.content,
        &config,
        Some(choice(narrator)),
        &candidates,
    )?
    .context("no fully contained dialogue passages")?;
    let passage = cast
        .assignments
        .first()
        .context("no eligible passages")?
        .source;
    let segment = plan
        .spec()
        .segments
        .iter()
        .position(|row| row.source == passage)
        .context("passage missing")? as u32;
    let entity = candidates
        .iter()
        .find(|line| line.range.overlaps(passage))
        .context("no speaker")?
        .entity;
    let registry = &snapshot.entity_registry;
    let name = registry
        .entities()
        .iter()
        .find(|row| row.id == entity)
        .context("speaker missing")?
        .label
        .as_str();

    EntityMedia::update(
        &links,
        index.key.book,
        entity,
        registry,
        MediaChange::Voice(Some(actor)),
    )?;
    let dialogue = entity_dialogue::linked_dialogue(&snapshot, &lease, None, &links);
    println!(
        "entity={entity} speaker={name} segment={segment} bounds={:?}",
        passage
    );
    confirm(
        &workspace,
        &lease,
        narrator,
        segment,
        dialogue,
        "Supertonic F1",
    )?;

    let unavailable = phoenix_workspace::EntityVoice {
        fingerprint: [17; 32],
        ..actor
    };
    EntityMedia::update(
        &links,
        index.key.book,
        entity,
        registry,
        MediaChange::Voice(Some(unavailable)),
    )?;
    let fallback = entity_dialogue::linked_dialogue(&snapshot, &lease, None, &links);
    anyhow::ensure!(!fallback.is_empty(), "fallback had no bound speech");
    confirm(
        &workspace,
        &lease,
        narrator,
        segment,
        fallback,
        "Supertonic M1",
    )?;

    let mut changed = (*lease).clone();
    changed.revision.0 += 1;
    anyhow::ensure!(
        entity_dialogue::linked_dialogue(&snapshot, &changed, None, &links).is_empty(),
        "stale graph supplied a voice"
    );
    kernel.shutdown()?;
    println!("ENTITY_CAST_SMOKE_PASSED");
    Ok(())
}

fn confirm(
    path: &std::path::Path,
    lease: &Arc<DocumentLease>,
    narrator: phoenix_workspace::EntityVoice,
    segment: u32,
    lines: Vec<LinkedDialogue>,
    expected: &str,
) -> anyhow::Result<()> {
    let reader = worker::start_with_linked_dialogue(
        path.to_owned(),
        Arc::clone(lease),
        false,
        Some(choice(narrator)),
        Some(segment),
        lines,
    );
    reader.send(Command::Play);
    let deadline = Instant::now() + Duration::from_secs(120);
    let result = loop {
        let status = reader.status.lock().unwrap().clone();
        if status.playing && status.segment == segment && !status.voice_name.is_empty() {
            break Ok(status.voice_name);
        }
        if status.finished || Instant::now() >= deadline {
            break Err(anyhow::anyhow!("{}", status.message));
        }
        thread::sleep(Duration::from_millis(20));
    };
    reader.shutdown();
    let actual = result?;
    anyhow::ensure!(
        actual == expected,
        "expected {expected}, read with {actual}"
    );
    println!("audible transport selected {actual}");
    Ok(())
}
