use anyhow::{ensure, Result};
use hashbrown::HashSet;
use phoenix_memory_contract::VerifiedGraphGenerationV3;
use phoenix_memory_runtime::{PolicyDecisionLedgerV1, VerifiedCurrentMemoryProjectionV1};
use phoenix_workspace::{
    open_document, EntityMedia, EntityRegistry, EntryId, EntryKind, WorkspaceDocument,
    WorkspaceIdentity,
};
use std::fs;
use std::path::{Path, PathBuf};

use super::{
    files, inventory, NoteRecord, PayloadInspection, RuntimeDependency, SceneBinding, SCENES,
};

pub(super) fn payload(root: &Path, path: &Path) -> Result<PayloadInspection> {
    let reader_root = inventory::portable_reader_root(path)?;
    inspect(root, path, &root.join(SCENES), reader_root.as_deref())
}

pub(super) fn source_summary(
    root: &Path,
    path: &Path,
    scene_root: &Path,
) -> Result<PayloadInspection> {
    let reader_root = inventory::reader_for_backup(path)?.map(|reader| reader.storage);
    inspect(root, path, scene_root, reader_root.as_deref())
}

fn inspect(
    root: &Path,
    path: &Path,
    scene_root: &Path,
    reader_root: Option<&Path>,
) -> Result<PayloadInspection> {
    let workspace = WorkspaceDocument::load(path)?;
    let mut notes = Vec::new();
    for entry in workspace
        .entries()
        .iter()
        .filter(|entry| entry.kind == EntryKind::Note)
    {
        let lease = open_document(path, &workspace, entry.id)?;
        notes.push(NoteRecord {
            entry_id: entry.id.0,
            revision: lease.revision.0,
            hash: lease.content_hash.0,
        });
    }
    let registry = EntityRegistry::load_or_empty(path)?;
    phoenix_workspace::StoryBible::load(path)?;
    phoenix_workspace::PlotThreads::load(path)?;
    phoenix_workspace::ContinuityDecisions::load(path)?;
    phoenix_workspace::load_highlight_palette_or_default(path)?;
    let media = EntityMedia::load(path)?;
    media.verify_portraits(path)?;
    if let Some(voices) = reader_root.map(|root| root.join("voices")) {
        for voice in media.voice_links() {
            phoenix_reader_session::verify_recovery_voice(
                &voices,
                phoenix_reader_session::VoiceChoice {
                    id: voice.id,
                    revision: voice.revision,
                    fingerprint: voice.fingerprint,
                },
            )?;
        }
    } else {
        ensure!(
            media.voice_links().next().is_none(),
            "entity voice link requires the Reader store"
        );
    }
    let scene = inspect_scene(path, scene_root, &workspace, &registry)?;
    inspect_memory(root)?;
    let workspace_path = path;
    let reader = reader_root
        .map(|path| {
            phoenix_reader_session::inspect_reader_recovery(
                path,
                |binding| {
                    if !notes.iter().any(|note| {
                        note.entry_id == binding.entry
                            && note.revision == binding.revision
                            && note.hash == binding.content
                    }) {
                        return Ok(None);
                    }
                    open_document(workspace_path, &workspace, EntryId(binding.entry))
                        .map(|lease| Some(lease.content))
                        .map_err(|err| std::io::Error::other(err.to_string()).into())
                },
                |path, profile| {
                    let reference = profile.reference.as_ref().ok_or(
                        phoenix_reader_session::Error::Invalid(
                            "voice profile has no reference binding",
                        ),
                    )?;
                    let asset = phoenix_tts_native::VoiceAsset::open(
                        path,
                        reference.encoded,
                        reference.model,
                        reference.codec,
                    )
                    .map_err(|err| std::io::Error::other(format!("{}: {err}", path.display())))?;
                    if blake3::hash(asset.transcript().as_bytes()).as_bytes()
                        != &reference.transcript
                    {
                        return Err(phoenix_reader_session::Error::Invalid(
                            "reference transcript mismatch",
                        ));
                    }
                    Ok(())
                },
            )
        })
        .transpose()?;
    let mut rebindable_runtimes = Vec::new();
    let reader_path = path.with_extension("reader.json");
    if files::exists(&reader_path)? {
        let reader: serde_json::Value =
            serde_json::from_slice(&files::read_bounded(&reader_path, 1024 * 1024)?)?;
        for (name, pointer) in [
            ("breeze.worker", "/worker"),
            ("breeze.model", "/model"),
            ("breeze.libraries", "/dll_directory"),
            ("supertonic.runner", "/supertonic/runner"),
            ("supertonic.models", "/supertonic/models"),
            ("qwen.worker", "/qwen/worker"),
            ("qwen.talker", "/qwen/talker"),
            ("qwen.codec", "/qwen/codec"),
        ] {
            record_runtime(&mut rebindable_runtimes, &reader, name, pointer);
        }
    }
    let kammi_path = root.join("workspace-v1.json.kammi-v1.json");
    let kammi_history = files::exists(&kammi_path)?;
    if kammi_history {
        let history: serde_json::Value =
            serde_json::from_slice(&files::read_bounded(&kammi_path, 8 * 1024 * 1024)?)?;
        ensure!(
            history["format"].as_str() == Some("kammi-v1") && history["sessions"].is_array(),
            "invalid Kammi history"
        );
        record_runtime(
            &mut rebindable_runtimes,
            &history,
            "kammi.llama-server",
            "/settings/llama_cpp/server_path",
        );
        record_runtime(
            &mut rebindable_runtimes,
            &history,
            "kammi.gguf",
            "/settings/llama_cpp/model_path",
        );
    }
    Ok(PayloadInspection {
        remembered_note: workspace.active_entry().map(|id| id.0),
        notes,
        scene,
        reader,
        kammi_history,
        rebindable_runtimes,
    })
}

fn inspect_scene(
    workspace_path: &Path,
    scene_root: &Path,
    workspace: &WorkspaceDocument,
    registry: &EntityRegistry,
) -> Result<Option<SceneBinding>> {
    let Some(receipt) =
        phoenix_app_core::verify_recovery_scene(workspace_path, scene_root, workspace, registry)?
    else {
        return Ok(None);
    };
    Ok(Some(SceneBinding {
        generation: receipt.generation_id,
        source_note: receipt.document_id,
        nodes: receipt.node_count,
        edges: receipt.edge_count,
        entities: receipt.entity_count,
        archive_hash: receipt.archive_cohort_hash,
        product_index_hash: receipt.product_index_hash,
    }))
}

fn inspect_memory(root: &Path) -> Result<()> {
    let mut generations = HashSet::new();
    let mut namespaces = HashSet::new();
    for path in paths_with_extension(&root.join("memory-authority-v3"), "phxgg3")? {
        let generation = VerifiedGraphGenerationV3::open(&path)?;
        generations.insert(generation.header().generation_hash);
        namespaces.insert(generation.header().namespace_hash);
    }
    if let Some(identity) = WorkspaceIdentity::read(root)? {
        if identity.legacy_namespace {
            ensure!(
                namespaces.contains(&identity.recall_namespace),
                "verified legacy namespace artifact is missing"
            );
        }
    }
    let ledger_path = root.join("memory-runtime-v1").join("policy-ledger");
    let ledger_sequence = if files::exists(&ledger_path)? {
        let ledger = PolicyDecisionLedgerV1::open(&ledger_path)?;
        for receipt in ledger.receipts() {
            ensure!(
                generations.contains(&receipt.header().source_generation_hash),
                "policy decision references an absent memory generation"
            );
        }
        ledger.sequence()
    } else {
        0
    };
    let projections = root.join("memory-runtime-v1").join("projections");
    for path in paths_with_extension(&projections, "phxmemory")? {
        let projection = VerifiedCurrentMemoryProjectionV1::open(path)?;
        ensure!(
            generations.contains(&projection.header().source_generation_hash),
            "memory projection references an absent generation"
        );
        ensure!(
            projection.header().ledger_sequence <= ledger_sequence,
            "memory projection references absent policy decisions"
        );
    }
    Ok(())
}

fn paths_with_extension(root: &Path, extension: &str) -> Result<Vec<PathBuf>> {
    if !files::exists(root)? {
        return Ok(Vec::new());
    }
    files::plain(root, true)?;
    let mut paths = Vec::new();
    for entry in fs::read_dir(root)? {
        let path = entry?.path();
        if path.extension().and_then(|ext| ext.to_str()) == Some(extension) {
            files::plain(&path, false)?;
            paths.push(path);
        }
    }
    Ok(paths)
}

fn record_runtime(
    out: &mut Vec<RuntimeDependency>,
    config: &serde_json::Value,
    name: &str,
    pointer: &str,
) {
    if let Some(path) = config
        .pointer(pointer)
        .and_then(serde_json::Value::as_str)
        .filter(|path| !path.is_empty())
    {
        out.push(RuntimeDependency {
            component: name.to_owned(),
            configured_path: path.to_owned(),
        });
    }
}
