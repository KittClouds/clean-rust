use std::fs::{self, OpenOptions};
use std::io::{Read, Write};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use gpui::{div, prelude::*, px, rgb, Context, Entity, Task, Timer};
use gpui_component::button::{Button, ButtonVariants};
use gpui_component::scroll::ScrollableElement;
use gpui_component::{Disableable, Sizable};
use serde_json::{json, Value};
use uuid::Uuid;

use super::view::{sidebar_surface, tree_row};
use super::{PhoenixShell, BORDER, DANGER, TEXT_MUTED};

const ACCENT: u32 = 0x57e2bb;
const MAX_LOCAL_DRAFT_BYTES: usize = 1024 * 1024;

#[derive(Clone)]
pub(super) struct HallBinding {
    pub(super) series_id: String,
    pub(super) series_title: String,
    pub(super) book_id: String,
    pub(super) book_title: String,
    pub(super) book_note_id: String,
    pub(super) book_revision: u64,
    pub(super) chapter_key: String,
    pub(super) variant_index: u64,
    pub(super) title: String,
    pub(super) sha256: String,
    pub(super) base_text: String,
    pub(super) draft_text: String,
    pub(super) crlf: bool,
}

impl HallBinding {
    /// Deterministic non-zero `EntryId` for this Hall manuscript revision family,
    /// distinct from workspace note IDs (`bit 62` set).
    pub(super) fn reader_entry_id(&self) -> phoenix_workspace::EntryId {
        let mut hasher = blake3::Hasher::new();
        hasher.update(b"phoenix.hall.reader-entry/v1\0");
        hasher.update(self.book_note_id.as_bytes());
        hasher.update(b"\0");
        hasher.update(self.chapter_key.as_bytes());
        hasher.update(&self.variant_index.to_le_bytes());
        let bytes = hasher.finalize();
        let raw = u64::from_le_bytes(bytes.as_bytes()[0..8].try_into().unwrap());
        phoenix_workspace::EntryId((raw & ((1u64 << 62) - 1)) | (1u64 << 62) | 1)
    }

    /// Revision-bound Reader/Kernel document lease for the currently saved
    /// Hall chapter revision.
    pub(super) fn reader_lease(&self) -> std::sync::Arc<phoenix_workspace::DocumentLease> {
        let content: std::sync::Arc<str> = std::sync::Arc::from(self.base_text.as_str());
        std::sync::Arc::new(phoenix_workspace::DocumentLease {
            entry_id: self.reader_entry_id(),
            revision: phoenix_workspace::DocumentRevision(self.book_revision),
            content_hash: phoenix_workspace::ContentHash::of(content.as_bytes()),
            content,
        })
    }

    /// Book-level narrator voice key shared across every chapter in this Hall book.
    pub(super) fn reader_book_key(&self) -> [u8; 32] {
        blake3::derive_key(
            "phoenix.hall.reader-book/v1",
            self.book_note_id.as_bytes(),
        )
    }

    /// Book-level `StoryBookId` so Bible entity voice links span every chapter
    /// in the same Hall of Chronicles book.
    pub(super) fn story_book_id(&self) -> phoenix_workspace::StoryBookId {
        let key = self.reader_book_key();
        let raw = u64::from_le_bytes(key[0..8].try_into().unwrap());
        phoenix_workspace::StoryBookId::Book((raw & ((1u64 << 62) - 1)) | (1u64 << 62) | 1)
    }
}

pub(super) struct HallState {
    pub(super) open: bool,
    pub(super) catalog: Value,
    pub(super) selected_series: usize,
    pub(super) selected_book: usize,
    pub(super) active: Option<HallBinding>,
    pub(super) history: Vec<Value>,
    pub(super) status: String,
    recovery_root: PathBuf,
    recovery_task: Option<Task<()>>,
}

impl HallState {
    pub(super) fn new(workspace_path: PathBuf) -> Self {
        let recovery_root = std::env::var_os("PHOENIX_R08_RECOVERY_DIR")
            .map(PathBuf::from)
            .unwrap_or_else(|| workspace_path.join(".phoenix-r08").join("recovery"));
        Self {
            open: false,
            catalog: Value::Null,
            selected_series: 0,
            selected_book: 0,
            active: None,
            history: Vec::new(),
            status: "Hall is not connected. Select Hall to load the admitted catalog.".into(),
            recovery_root,
            recovery_task: None,
        }
    }

    fn series(&self) -> &[Value] {
        self.catalog["series"].as_array().map_or(&[], Vec::as_slice)
    }

    fn books(&self) -> &[Value] {
        self.series()
            .get(self.selected_series)
            .and_then(|series| series["books"].as_array())
            .map_or(&[], Vec::as_slice)
    }

    fn selected_book(&self) -> Option<&Value> {
        self.books().get(self.selected_book)
    }

    fn rpc(request: Value) -> Result<Value, String> {
        let exe = std::env::var_os("PHOENIX_HALL_STORE_EXE")
            .map(PathBuf::from)
            .or_else(|| {
                std::env::current_exe().ok().and_then(|path| {
                    let sibling = path.with_file_name("phoenix_hall_store.exe");
                    sibling.exists().then_some(sibling)
                })
            })
            .ok_or_else(|| "Hall store bridge is not configured".to_string())?;
        if !exe.is_absolute() || !exe.is_file() {
            return Err("configured Hall store bridge path is unavailable".into());
        }
        let mut command = Command::new(exe);
        if let Some(fixture) = std::env::var_os("PHOENIX_HALL_FIXTURE_DATA_DIR") {
            command.arg("--fixture-data-dir").arg(fixture);
        } else if std::env::var_os("PHOENIX_HALL_LOCAL_OWNER_WRITES").is_some() {
            command.arg("--local-owner-writes");
        }
        let mut child = command
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .map_err(|error| format!("could not start Hall store bridge: {error}"))?;
        let mut input = child
            .stdin
            .take()
            .ok_or_else(|| "Hall store bridge stdin unavailable".to_string())?;
        serde_json::to_writer(
            &mut input,
            &json!({"schema":"phoenix.hall.request/v1","request":request}),
        )
        .map_err(|error| error.to_string())?;
        input.write_all(b"\n").map_err(|error| error.to_string())?;
        drop(input);
        let output = child
            .wait_with_output()
            .map_err(|error| format!("Hall store bridge did not finish: {error}"))?;
        if !output.status.success() {
            let diagnostic = String::from_utf8_lossy(&output.stderr);
            return Err(format!("Hall store bridge failed: {}", diagnostic.trim()));
        }
        let response: Value = serde_json::from_slice(&output.stdout)
            .map_err(|error| format!("Hall store bridge returned invalid JSON: {error}"))?;
        if response["ok"] != true {
            return Err(response["error"]
                .as_str()
                .unwrap_or("Hall store request was refused")
                .to_owned());
        }
        response
            .get("result")
            .cloned()
            .ok_or_else(|| "Hall store response has no result".into())
    }

    fn recovery_prefix(binding: &HallBinding) -> String {
        let key = format!(
            "{}\0{}\0{}",
            binding.book_note_id, binding.chapter_key, binding.variant_index
        );
        format!("{}-", blake3::hash(key.as_bytes()).to_hex())
    }

    fn read_recovery(&self, binding: &HallBinding) -> Result<Option<String>, String> {
        let prefix = Self::recovery_prefix(binding);
        let Ok(entries) = fs::read_dir(&self.recovery_root) else {
            return Ok(None);
        };
        let mut paths = entries
            .filter_map(Result::ok)
            .map(|entry| entry.path())
            .filter(|path| {
                path.file_name()
                    .and_then(|name| name.to_str())
                    .is_some_and(|name| name.starts_with(&prefix) && name.ends_with(".json"))
            })
            .collect::<Vec<_>>();
        paths.sort();
        let Some(path) = paths.pop() else {
            return Ok(None);
        };
        let mut bytes = Vec::new();
        OpenOptions::new()
            .read(true)
            .open(path)
            .map_err(|error| error.to_string())?
            .take((MAX_LOCAL_DRAFT_BYTES + 64 * 1024) as u64)
            .read_to_end(&mut bytes)
            .map_err(|error| error.to_string())?;
        if bytes.len() > MAX_LOCAL_DRAFT_BYTES + 64 * 1024 {
            return Err("local recovery draft exceeds the 1 MiB source limit".into());
        }
        let draft: Value = serde_json::from_slice(&bytes).map_err(|error| error.to_string())?;
        if draft["schema"] != "phoenix.hall.recovery/v1"
            || draft["book_note_id"] != binding.book_note_id
            || draft["book_revision"].as_u64() != Some(binding.book_revision)
            || draft["chapter_key"] != binding.chapter_key
            || draft["variant_index"].as_u64() != Some(binding.variant_index)
            || draft["base_sha256"] != binding.sha256
        {
            return Ok(None);
        }
        Ok(draft["text"].as_str().map(ToOwned::to_owned))
    }

    fn write_recovery(&self, binding: &HallBinding) -> Result<(), String> {
        if binding.draft_text.len() > MAX_LOCAL_DRAFT_BYTES {
            return Err("local recovery draft exceeds the 1 MiB source limit".into());
        }
        fs::create_dir_all(&self.recovery_root).map_err(|error| error.to_string())?;
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_nanos();
        let path = self.recovery_root.join(format!(
            "{}-{now:020}-{}.json",
            Self::recovery_prefix(binding).trim_end_matches('-'),
            Uuid::new_v4().simple()
        ));
        let payload = serde_json::to_vec(&json!({
            "schema":"phoenix.hall.recovery/v1",
            "book_note_id":binding.book_note_id,
            "book_revision":binding.book_revision,
            "chapter_key":binding.chapter_key,
            "variant_index":binding.variant_index,
            "base_sha256":binding.sha256,
            "text":binding.draft_text
        }))
        .map_err(|error| error.to_string())?;
        let mut file = OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&path)
            .map_err(|error| error.to_string())?;
        file.write_all(&payload)
            .map_err(|error| error.to_string())?;
        file.sync_all().map_err(|error| error.to_string())?;
        let prefix = Self::recovery_prefix(binding);
        let mut old = fs::read_dir(&self.recovery_root)
            .map_err(|error| error.to_string())?
            .filter_map(Result::ok)
            .map(|entry| entry.path())
            .filter(|candidate| {
                candidate != &path
                    && candidate
                        .file_name()
                        .and_then(|name| name.to_str())
                        .is_some_and(|name| name.starts_with(&prefix) && name.ends_with(".json"))
            })
            .collect::<Vec<_>>();
        old.sort();
        while old.len() > 1 {
            let remove = old.remove(0);
            let _ = fs::remove_file(remove);
        }
        Ok(())
    }

    fn remove_recovery(&self, binding: &HallBinding) {
        let prefix = Self::recovery_prefix(binding);
        if let Ok(entries) = fs::read_dir(&self.recovery_root) {
            for entry in entries.filter_map(Result::ok) {
                let path = entry.path();
                if path
                    .file_name()
                    .and_then(|name| name.to_str())
                    .is_some_and(|name| name.starts_with(&prefix) && name.ends_with(".json"))
                {
                    let _ = fs::remove_file(path);
                }
            }
        }
    }

    fn persist_selection(&self, binding: &HallBinding) {
        if fs::create_dir_all(&self.recovery_root).is_err() {
            return;
        }
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_nanos();
        let path = self.recovery_root.join(format!(
            "last-selection-{now:020}-{}.json",
            Uuid::new_v4().simple()
        ));
        let payload = json!({
            "schema":"phoenix.hall.selection/v1",
            "series_id":binding.series_id,
            "book_id":binding.book_id,
            "book_note_id":binding.book_note_id,
            "chapter_key":binding.chapter_key,
            "variant_index":binding.variant_index
        });
        if let Ok(bytes) = serde_json::to_vec(&payload) {
            if let Ok(mut file) = OpenOptions::new().write(true).create_new(true).open(&path) {
                if file.write_all(&bytes).is_ok() && file.sync_all().is_ok() {
                    if let Ok(entries) = fs::read_dir(&self.recovery_root) {
                        let mut old = entries
                            .filter_map(Result::ok)
                            .map(|entry| entry.path())
                            .filter(|candidate| {
                                candidate != &path
                                    && candidate
                                        .file_name()
                                        .and_then(|name| name.to_str())
                                        .is_some_and(|name| {
                                            name.starts_with("last-selection-")
                                                && name.ends_with(".json")
                                        })
                            })
                            .collect::<Vec<_>>();
                        old.sort();
                        while old.len() > 1 {
                            let _ = fs::remove_file(old.remove(0));
                        }
                    }
                }
            }
        }
    }

    fn last_selection(&self) -> Option<Value> {
        let entries = fs::read_dir(&self.recovery_root).ok()?;
        let mut paths = entries
            .filter_map(Result::ok)
            .map(|entry| entry.path())
            .filter(|path| {
                path.file_name()
                    .and_then(|name| name.to_str())
                    .is_some_and(|name| {
                        name.starts_with("last-selection-") && name.ends_with(".json")
                    })
            })
            .collect::<Vec<_>>();
        paths.sort();
        let bytes = fs::read(paths.pop()?).ok()?;
        serde_json::from_slice(&bytes).ok()
    }
}

// Keep the import annotation in the catalog, outside the navigation label.
fn series_label(title: &str) -> &str {
    title
        .strip_suffix(" (working label; official series title not supplied)")
        .unwrap_or(title)
}

impl PhoenixShell {
    pub(super) fn open_hall_sidebar(&mut self, cx: &mut Context<Self>) {
        self.left_open = true;
        self.search.open = false;
        self.close_foundry_modes();
        self.hall.open = true;
        self.refresh_hall_catalog();
        if let Some(selection) = self.hall.last_selection() {
            if selection["schema"] == "phoenix.hall.selection/v1" {
                if let Some(series_index) = self
                    .hall
                    .series()
                    .iter()
                    .position(|series| series["series_id"] == selection["series_id"])
                {
                    self.hall.selected_series = series_index;
                    if let Some(book_index) = self.hall.books().iter().position(|book| {
                        book["book_id"] == selection["book_id"]
                            && book["note_id"] == selection["book_note_id"]
                    }) {
                        self.hall.selected_book = book_index;
                        let chapter = selection["chapter_key"]
                            .as_str()
                            .unwrap_or_default()
                            .to_owned();
                        if let Some(variant) = selection["variant_index"].as_u64() {
                            self.open_hall_chapter(chapter, variant, self.editor.clone(), cx);
                        }
                    }
                }
            }
        }
        cx.notify();
    }

    pub(super) fn refresh_hall_catalog(&mut self) {
        let draft_is_dirty = self.hall.dirty();
        match HallState::rpc(json!({"action":"catalog"})) {
            Ok(catalog) => {
                self.hall.catalog = catalog;
                self.hall.status = if draft_is_dirty {
                    "Unsaved draft retained · Hall catalog refreshed.".into()
                } else {
                    "Hall catalog loaded from the local authorized store.".into()
                };
                let series_count = self.hall.series().len();
                if self.hall.selected_series >= series_count {
                    self.hall.selected_series = 0;
                }
                let book_count = self.hall.books().len();
                if self.hall.selected_book >= book_count {
                    self.hall.selected_book = 0;
                }
            }
            Err(error) => {
                self.hall.catalog = Value::Null;
                self.hall.status = if draft_is_dirty {
                    format!("Unsaved draft retained · Hall refresh failed · {error}")
                } else {
                    format!("Hall unavailable · {error}")
                };
            }
        }
    }

    pub(super) fn select_hall_series(&mut self, index: usize, cx: &mut Context<Self>) {
        if self.hall.dirty() {
            self.hall.status = "Save or discard the current chapter draft before switching.".into();
        } else {
            self.hall.selected_series = index;
            self.hall.selected_book = 0;
            self.hall.history.clear();
        }
        cx.notify();
    }

    pub(super) fn select_hall_book(&mut self, index: usize, cx: &mut Context<Self>) {
        if self.hall.dirty() {
            self.hall.status = "Save or discard the current chapter draft before switching.".into();
        } else {
            self.hall.selected_book = index;
            self.hall.history.clear();
        }
        cx.notify();
    }

    pub(super) fn open_hall_chapter(
        &mut self,
        chapter_key: String,
        variant_index: u64,
        editor: Entity<velotype::Editor>,
        cx: &mut Context<Self>,
    ) {
        if self.hall.dirty() || editor.read_with(cx, |editor, _| editor.is_dirty()) {
            self.hall.status =
                "Save or discard the current chapter draft before opening another.".into();
            cx.notify();
            return;
        }
        let Some(series) = self.hall.series().get(self.hall.selected_series).cloned() else {
            self.hall.status = "No Hall series is available.".into();
            cx.notify();
            return;
        };
        let Some(book) = self.hall.selected_book().cloned() else {
            self.hall.status = "No Hall book is selected.".into();
            cx.notify();
            return;
        };
        let Some(book_note_id) = book["note_id"].as_str() else {
            self.hall.status = "Hall book index is missing its source identity.".into();
            cx.notify();
            return;
        };
        let Some(book_revision) = book["revision"].as_u64() else {
            self.hall.status = "Hall book index is missing its revision.".into();
            cx.notify();
            return;
        };
        let opened = HallState::rpc(json!({
            "action":"open","book_note_id":book_note_id,"book_revision":book_revision,
            "chapter_key":chapter_key,"variant_index":variant_index,"require_current":true
        }));
        match opened {
            Ok(record) => {
                let text = record["text"].as_str().unwrap_or_default().to_owned();
                let mut binding = HallBinding {
                    series_id: series["series_id"].as_str().unwrap_or_default().to_owned(),
                    series_title: series["title"].as_str().unwrap_or("Series").to_owned(),
                    book_id: book["book_id"].as_str().unwrap_or_default().to_owned(),
                    book_title: book["title"].as_str().unwrap_or("Book").to_owned(),
                    book_note_id: book_note_id.to_owned(),
                    book_revision,
                    chapter_key,
                    variant_index,
                    title: record["title"]
                        .as_str()
                        .unwrap_or("Untitled chapter")
                        .to_owned(),
                    sha256: record["sha256"].as_str().unwrap_or_default().to_owned(),
                    crlf: text.contains("\r\n"),
                    base_text: text.clone(),
                    draft_text: text,
                };
                self.hall.history.clear();
                match self.hall.read_recovery(&binding) {
                    Ok(Some(draft)) => {
                        binding.draft_text = draft;
                        self.hall.status = "Recovered local draft · save to commit or discard to restore the source.".into();
                    }
                    Ok(None) => {
                        self.hall.status = format!(
                            "Opened {} / {} · revision {} · {} bytes",
                            binding.book_title,
                            binding.chapter_key,
                            binding.book_revision,
                            record["byte_len"].as_u64().unwrap_or(0),
                        )
                    }
                    Err(error) => {
                        self.hall.status = format!("Recovery draft could not be read · {error}")
                    }
                }
                self.editor_lease = None;
                self.editor_document = None;
                self.invalidate_reader_document(cx);
                let _ = self.kernel.execute(phoenix_app_core::KernelCommand::MountExternalDocument(
                    binding.reader_lease(),
                ));
                self.hall.active = Some(binding.clone());
                self.hall.persist_selection(&binding);
                editor.update(cx, |editor, cx| {
                    editor.replace_embedded_document(binding.draft_text, cx);
                    editor.mark_embedded_saved(cx);
                });
                self.hall.schedule_recovery(editor, cx);
                self.initialize_highlights(cx);
                if let Some(graph) = self.graph.borrow().as_ref() {
                    let _ = graph.sync_kernel_state();
                }
                cx.notify();
            }
            Err(error) => {
                self.hall.status = format!("Open refused · {error}");
                cx.notify();
            }
        }
    }

    pub(super) fn update_hall_draft(
        &mut self,
        editor: Entity<velotype::Editor>,
        cx: &mut Context<Self>,
    ) {
        let Some(binding) = self.hall.active.as_mut() else {
            return;
        };
        binding.draft_text = editor.read_with(cx, |editor, cx| editor.host_document_text(cx));
        self.hall.schedule_recovery(editor, cx);
    }

    pub(super) fn save_hall_chapter(
        &mut self,
        editor: Entity<velotype::Editor>,
        cx: &mut Context<Self>,
    ) {
        let Some(mut binding) = self.hall.active.clone() else {
            self.hall.status = "No Hall chapter is open.".into();
            cx.notify();
            return;
        };
        let mut text = editor.read_with(cx, |editor, cx| editor.host_document_text(cx));
        if binding.crlf {
            text = text.replace("\r\n", "\n").replace('\n', "\r\n");
        }
        if text.len() > MAX_LOCAL_DRAFT_BYTES {
            self.hall.status = "Save refused · chapter exceeds the 1 MiB Hall limit.".into();
            cx.notify();
            return;
        }
        if text == binding.base_text {
            self.hall.status = format!(
                "Saved · source revision {} is unchanged",
                binding.book_revision
            );
            cx.notify();
            return;
        }
        let operation_id = format!("phoenix-{}", Uuid::new_v4().simple());
        let request = json!({
            "action":"commit","operation_id":operation_id,
            "book_note_id":binding.book_note_id,"expected_book_revision":binding.book_revision,
            "chapter_key":binding.chapter_key,"variant_index":binding.variant_index,
            "title":binding.title,"expected_sha256":binding.sha256,"text":text
        });
        match HallState::rpc(request) {
            Ok(receipt) => {
                binding.book_revision = receipt["book_revision"]
                    .as_u64()
                    .unwrap_or(binding.book_revision);
                binding.sha256 = receipt["sha256"].as_str().unwrap_or_default().to_owned();
                binding.base_text = text.clone();
                binding.draft_text = text;
                self.hall.remove_recovery(&binding);
                self.hall.active = Some(binding.clone());
                self.hall.recovery_task = None;
                self.hall.history.clear();
                self.invalidate_reader_document(cx);
                let _ = self.kernel.execute(phoenix_app_core::KernelCommand::MountExternalDocument(
                    binding.reader_lease(),
                ));
                self.hall.status = format!(
                    "Saved · revision {} · {} bytes · search indexing pending",
                    binding.book_revision,
                    receipt["byte_len"].as_u64().unwrap_or(0),
                );
                editor.update(cx, |editor, cx| editor.mark_embedded_saved(cx));
                self.initialize_highlights(cx);
                self.refresh_hall_catalog();
            }
            Err(error) => {
                self.hall.status = format!("Save blocked · draft retained · {error}");
                if let Some(active) = self.hall.active.as_mut() {
                    active.draft_text = text;
                    self.hall.schedule_recovery(editor, cx);
                }
            }
        }
        cx.notify();
    }

    pub(super) fn discard_hall_draft(
        &mut self,
        editor: Entity<velotype::Editor>,
        cx: &mut Context<Self>,
    ) {
        let Some(binding) = self.hall.active.as_mut() else {
            return;
        };
        binding.draft_text = binding.base_text.clone();
        let replacement = binding.base_text.clone();
        let binding = binding.clone();
        self.hall.remove_recovery(&binding);
        self.hall.recovery_task = None;
        editor.update(cx, |editor, cx| {
            editor.replace_embedded_document(replacement, cx);
            editor.mark_embedded_saved(cx);
        });
        self.hall.status = format!(
            "Draft discarded · restored source revision {}",
            binding.book_revision
        );
        cx.notify();
    }

    pub(super) fn load_hall_history(&mut self, cx: &mut Context<Self>) {
        let Some(binding) = self.hall.active.as_ref() else {
            return;
        };
        match HallState::rpc(json!({
            "action":"history","book_note_id":binding.book_note_id,
            "chapter_key":binding.chapter_key,"variant_index":binding.variant_index
        })) {
            Ok(value) => {
                self.hall.history = value["revisions"].as_array().cloned().unwrap_or_default();
                self.hall.status = format!("{} saved revisions", self.hall.history.len());
            }
            Err(error) => self.hall.status = format!("History unavailable · {error}"),
        }
        cx.notify();
    }

    pub(super) fn restore_hall_history(
        &mut self,
        revision: u64,
        editor: Entity<velotype::Editor>,
        cx: &mut Context<Self>,
    ) {
        let Some(mut binding) = self.hall.active.clone() else {
            return;
        };
        if self.hall.dirty() {
            self.hall.status = "Save or discard the current draft before restoring history.".into();
            cx.notify();
            return;
        }
        match HallState::rpc(json!({
            "action":"open","book_note_id":binding.book_note_id,
            "book_revision":revision,"chapter_key":binding.chapter_key,
            "variant_index":binding.variant_index,"require_current":false
        })) {
            Ok(record) => {
                binding.draft_text = record["text"].as_str().unwrap_or_default().to_owned();
                let recovered = binding.draft_text.clone();
                self.invalidate_reader_document(cx);
                let _ = self.kernel.execute(phoenix_app_core::KernelCommand::MountExternalDocument(
                    binding.reader_lease(),
                ));
                self.hall.active = Some(binding.clone());
                editor.update(cx, |editor, cx| {
                    editor.replace_embedded_document(recovered, cx);
                    editor.mark_embedded_saved(cx);
                });
                self.initialize_highlights(cx);
                self.hall.status = format!(
                    "History revision {revision} loaded as a local draft · save to create a new revision"
                );
                self.hall.schedule_recovery(editor, cx);
            }
            Err(error) => self.hall.status = format!("History restore refused · {error}"),
        }
        cx.notify();
    }
}

impl HallState {
    pub(super) fn dirty(&self) -> bool {
        self.active
            .as_ref()
            .is_some_and(|binding| binding.draft_text != binding.base_text)
    }

    fn schedule_recovery(
        &mut self,
        editor: Entity<velotype::Editor>,
        cx: &mut Context<PhoenixShell>,
    ) {
        let Some(active) = self.active.as_ref() else {
            return;
        };
        if active.draft_text == active.base_text {
            return;
        }
        let identity = (
            active.book_note_id.clone(),
            active.chapter_key.clone(),
            active.variant_index,
        );
        self.recovery_task = Some(cx.spawn(async move |shell, cx| {
            Timer::after(Duration::from_millis(700)).await;
            let _ = shell.update(cx, |shell, cx| {
                let Some(binding) = shell.hall.active.as_mut() else {
                    return;
                };
                if (
                    binding.book_note_id.clone(),
                    binding.chapter_key.clone(),
                    binding.variant_index,
                ) != identity
                {
                    return;
                }
                binding.draft_text =
                    editor.read_with(cx, |editor, cx| editor.host_document_text(cx));
                let binding = binding.clone();
                let result = shell.hall.write_recovery(&binding);
                shell.hall.status = match result {
                    Ok(()) => "Unsaved draft · recovery copy written locally".into(),
                    Err(error) => format!("Unsaved draft · recovery write failed · {error}"),
                };
                cx.notify();
            });
        }));
    }
}

impl PhoenixShell {
    pub(super) fn render_hall_sidebar(&self, cx: &mut Context<Self>) -> impl IntoElement {
        let mut content = div().flex_1().min_h_0().overflow_y_scrollbar().py_2();
        if self.hall.series().is_empty() {
            content = content.child(
                div()
                    .p_3()
                    .text_sm()
                    .text_color(rgb(DANGER))
                    .child(self.hall.status.clone()),
            );
        } else {
            let mut open_button_id = 0usize;
            for (series_index, series) in self.hall.series().iter().enumerate() {
                let selected = series_index == self.hall.selected_series;
                let label = series["title"]
                    .as_str()
                    .map(series_label)
                    .unwrap_or("Untitled series")
                    .to_owned();
                content = content.child(
                    tree_row(0, if selected { "v" } else { ">" }, false, label)
                        .id(("hall-series", series_index))
                        .on_click(cx.listener(move |this, _, _, cx| {
                            this.select_hall_series(series_index, cx)
                        })),
                );
                if selected {
                    for (book_index, book) in self.hall.books().iter().enumerate() {
                        let book_selected = book_index == self.hall.selected_book;
                        let book_label = book["title"].as_str().unwrap_or("Book").to_owned();
                        content = content.child(
                            tree_row(1, if book_selected { "v" } else { ">" }, false, book_label)
                                .id(("hall-book", book_index))
                                .on_click(cx.listener(move |this, _, _, cx| {
                                    this.select_hall_book(book_index, cx)
                                })),
                        );
                        if book_selected {
                            if let Some(chapters) = book["chapters"].as_array() {
                                for chapter in chapters {
                                    let Some(key) = chapter["key"].as_str() else {
                                        continue;
                                    };
                                    let key_owned = key.to_owned();
                                    let title = chapter["title"].as_str().unwrap_or(key).to_owned();
                                    let status = chapter["status"].as_str().unwrap_or("unknown");
                                    let variants = chapter["variants"]
                                        .as_array()
                                        .map_or(&[][..], Vec::as_slice);
                                    if variants.is_empty() || status == "gap" {
                                        content = content.child(
                                            div()
                                                .pl(px(60.))
                                                .py_1()
                                                .text_xs()
                                                .text_color(rgb(TEXT_MUTED))
                                                .child(format!("{key} · {title} · {status}")),
                                        );
                                    } else {
                                        for variant in variants {
                                            let Some(index) = variant["index"].as_u64() else {
                                                continue;
                                            };
                                            let button_id = open_button_id;
                                            open_button_id += 1;
                                            let variant_title =
                                                variant["title"].as_str().unwrap_or(&title);
                                            let label = if variants.len() > 1 {
                                                format!("{key} · {variant_title} · variant {index}")
                                            } else {
                                                format!("{key} · {variant_title}")
                                            };
                                            let selected =
                                                self.hall.active.as_ref().is_some_and(|active| {
                                                    series["series_id"] == active.series_id
                                                        && book["book_id"] == active.book_id
                                                        && active.chapter_key == key_owned
                                                        && active.variant_index == index
                                                });
                                            let chapter_for_click = key_owned.clone();
                                            content = content.child(
                                                tree_row(2, "-", selected, label)
                                                    .id(("hall-open", button_id))
                                                    .on_click(cx.listener(
                                                        move |this, _, _, cx| {
                                                            this.open_hall_chapter(
                                                                chapter_for_click.clone(),
                                                                index,
                                                                this.editor.clone(),
                                                                cx,
                                                            )
                                                        },
                                                    )),
                                            );
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        let mut sidebar = sidebar_surface().child(
            div()
                .h(px(super::view::SHELL_HEADER_HEIGHT))
                .flex_shrink_0()
                .flex()
                .items_center()
                .justify_between()
                .px_3()
                .border_b_1()
                .border_color(rgb(BORDER))
                .child(
                    div()
                        .text_xs()
                        .text_color(rgb(TEXT_MUTED))
                        .child("HALL OF CHRONICLES"),
                )
                .child(
                    div()
                        .flex()
                        .gap_1()
                        .child(
                            Button::new("hall-show-files")
                                .label("Files")
                                .small()
                                .ghost()
                                .on_click(cx.listener(|this, _, _, cx| {
                                    this.show_workspace_files(cx);
                                })),
                        )
                        .child(
                            Button::new("hall-refresh")
                                .label("Refresh")
                                .small()
                                .ghost()
                                .on_click(cx.listener(|this, _, _, cx| {
                                    this.refresh_hall_catalog();
                                    cx.notify();
                                })),
                        ),
                ),
        );
        let mode = if std::env::var_os("PHOENIX_HALL_FIXTURE_DATA_DIR").is_some() {
            "DISPOSABLE FIXTURE · WRITES ENABLED"
        } else if std::env::var_os("PHOENIX_HALL_LOCAL_OWNER_WRITES").is_some() {
            "LOCAL FOXGLOVE STORE · OWNER WRITES ENABLED"
        } else {
            "LOCAL FOXGLOVE STORE · READ ONLY"
        };
        sidebar = sidebar.child(
            div()
                .px_3()
                .py_1()
                .text_xs()
                .text_color(rgb(if mode.starts_with("DISPOSABLE") {
                    ACCENT
                } else {
                    TEXT_MUTED
                }))
                .child(mode),
        );
        if let Some(active) = self.hall.active.as_ref() {
            sidebar = sidebar.child(
                div()
                    .mx_3()
                    .mt_1()
                    .flex_shrink_0()
                    .rounded_md()
                    .border_1()
                    .border_color(rgb(BORDER))
                    .p_2()
                    .text_xs()
                    .text_color(rgb(TEXT_MUTED))
                    .child(format!(
                        "{} / {}  -  variant {}  -  rev {}  /  {}",
                        active.book_title,
                        active.chapter_key,
                        active.variant_index,
                        active.book_revision,
                        series_label(&active.series_title)
                    )),
            );
            sidebar = sidebar.child(
                div()
                    .flex()
                    .flex_shrink_0()
                    .gap_1()
                    .px_2()
                    .py_1()
                    .border_b_1()
                    .border_color(rgb(BORDER))
                    .child(
                        Button::new("hall-history")
                            .label("History")
                            .small()
                            .ghost()
                            .on_click(cx.listener(|this, _, _, cx| this.load_hall_history(cx))),
                    )
                    .child(
                        Button::new("hall-save")
                            .label(if self.hall.dirty() { "Save" } else { "Saved" })
                            .small()
                            .when(!self.hall.dirty(), |button| button.ghost())
                            .on_click(cx.listener(|this, _, _, cx| {
                                this.save_hall_chapter(this.editor.clone(), cx)
                            })),
                    )
                    .child(
                        Button::new("hall-discard")
                            .label("Discard")
                            .small()
                            .ghost()
                            .when(!self.hall.dirty(), |button| button.disabled(true))
                            .on_click(cx.listener(|this, _, _, cx| {
                                this.discard_hall_draft(this.editor.clone(), cx)
                            })),
                    ),
            );
            if !self.hall.history.is_empty() {
                sidebar = sidebar.child(
                    div()
                        .px_3()
                        .pt_2()
                        .text_xs()
                        .text_color(rgb(TEXT_MUTED))
                        .child("HISTORY · restore opens a new draft"),
                );
                for entry in &self.hall.history {
                    let Some(revision) = entry["book_revision"].as_u64() else {
                        continue;
                    };
                    sidebar = sidebar.child(
                        Button::new(("hall-restore", revision))
                            .label(format!(
                                "Revision {revision} · {} bytes",
                                entry["byte_len"].as_u64().unwrap_or(0)
                            ))
                            .small()
                            .ghost()
                            .on_click(cx.listener(move |this, _, _, cx| {
                                this.restore_hall_history(revision, this.editor.clone(), cx)
                            })),
                    );
                }
            }
        }
        sidebar = sidebar.child(content).child(
            div()
                .px_3()
                .py_2()
                .border_t_1()
                .border_color(rgb(BORDER))
                .text_xs()
                .text_color(rgb(
                    if self.hall.status.contains("refused") || self.hall.status.contains("blocked")
                    {
                        DANGER
                    } else {
                        TEXT_MUTED
                    },
                ))
                .child(self.hall.status.clone()),
        );
        sidebar
    }
}

#[cfg(test)]
#[path = "hall_tests.rs"]
mod tests;
