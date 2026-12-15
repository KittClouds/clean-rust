mod entity_dialogue;
mod restart;
use restart::ReaderRestart;
mod worker;
use entity_dialogue::linked_dialogue;
use super::PhoenixShell;
use gpui::{Context, Task, Timer};
use std::time::Duration;
use worker::{Bridge, Command, Status};

pub(super) use worker::entity_cast::catalog as entity_voice_catalog;

#[derive(Default)]
pub(super) struct ReaderPanel {
    pub(in crate::shell) panel_width: f32,
    pub open: bool,
    pub(super) sidebar: bool,
    previous_right_open: bool,
    details: bool,
    plain: bool,
    retiring: bool,
    pending_listen: bool,
    pub(in crate::shell) selection_mode: bool,
    pub(in crate::shell) settings: bool,
    pub(in crate::shell) preferred_speed: u16,
    selection_request: u64,
    bridge: Option<Bridge>,
    status: Status,
    task: Option<Task<()>>,
    lease: Option<std::sync::Arc<phoenix_workspace::DocumentLease>>,
    editor_revision: u64,
    painted: Option<u32>,
    voice_choices: Vec<(String, phoenix_reader_session::VoiceChoice)>,
    selected_voice: Option<phoenix_reader_session::VoiceChoice>,
    restart_segment: Option<ReaderRestart>,
    cast_restart_segment: Option<ReaderRestart>,
    studio: Option<studio::StudioInputs>,
    voice_book: Option<[u8; 32]>,
    voice_details: Vec<VoiceDetail>,
    voice_tab: VoiceTab,
    notice: String,
    audition: Option<audition::Audition>,
    audition_then_listen: bool,
    enrollment: Option<enrollment::Enrollment>,
    /// Last glow sent to the atlas: (revision, segment, playing, follow).
    glow_sent: Option<(crate::graph_window::ReaderGlowBinding, u32, bool, bool)>,
    pub(in crate::shell) glow_follow: bool,
    /// The Reader is speaking but the graph is behind its revision.
    pub(in crate::shell) glow_stale: bool,
    /// Scrubber track bounds from the last paint, and the fraction being
    /// dragged (the seek is sent on release).
    pub(in crate::shell) scrub_bounds:
        std::rc::Rc<std::cell::Cell<Option<gpui::Bounds<gpui::Pixels>>>>,
    pub(in crate::shell) scrub_drag: Option<f32>,
}
impl PhoenixShell {
    pub(super) fn active_reader_lease(&self) -> Option<std::sync::Arc<phoenix_workspace::DocumentLease>> {
        self.editor_lease
            .clone()
            .or_else(|| self.hall.active.as_ref().map(|h| h.reader_lease()))
    }

    pub(super) fn active_story_book(&self) -> Option<phoenix_workspace::StoryBookId> {
        if let Some(hall) = self.hall.active.as_ref() {
            return Some(hall.story_book_id());
        }
        let lease = self.editor_lease.as_ref()?;
        self.kernel_snapshot()?
            .workspace
            .story_book_for(lease.entry_id)
    }

    fn reader_restart_for_segment(&self, segment: u32) -> Option<ReaderRestart> {
        let lease = self.reader.lease.as_ref()?;
        let document = lease.token();
        (!self.reader.selection_mode
            && !self.reader.status.finished
            && (segment as usize) < self.reader.status.segments
            && self.active_reader_lease().is_some_and(|active| active.token() == document))
        .then_some(ReaderRestart { document, plain: self.reader.plain, segment })
    }

    pub(super) fn take_reader_for_shutdown(&mut self) -> Option<Bridge> {
        worker::warm::release_now();
        let bridge = self.reader.bridge.take();
        if let Some(b) = &bridge {
            b.send(Command::Stop);
        }
        bridge
    }
    pub(super) fn open_reader(&mut self, cx: &mut Context<Self>) {
        if !self.reader.open {
            self.reader.previous_right_open = self.right_open;
            self.right_open = false;
            self.reader.sidebar = true;
        }
        self.reader.open = true;
        self.editor.update(cx, |editor, cx| {
            editor.set_selection_toolbar_requires_selection(true, cx)
        });
        if let Err(error) = self.load_reader_voice_choices() {
            self.reader.status.phase = worker::presentation::Phase::Failed;
            self.reader.status.message = format!("Voice library: {error:#}");
        }
        worker::warm::prewarm(
            self.kernel.workspace_path().to_path_buf(),
            self.reader.selected_voice,
        );
        if self.reader.task.is_none() {
            self.reader.task = Some(cx.spawn(async move |shell, cx| loop {
                Timer::after(Duration::from_millis(100)).await;
                if shell
                    .update(cx, |this, cx| {
                        this.poll_voice_audition(cx);
                        this.poll_voice_enrollment(cx);
                        if let Some(bridge) = &this.reader.bridge {
                            let status = bridge.status.lock().unwrap().clone();
                            if status == this.reader.status {
                                if this.reader.open { this.sync_reader_glow(); }
                                return;
                            }
                            let message = this.reader.status.message.clone();
                            let phase = this.reader.status.phase;
                            this.reader.status = status;
                            if this.reader.status.finished
                                && this.reader.status.message.starts_with("Cast saved")
                            {
                                this.reader.restart_segment =
                                    this.reader.cast_restart_segment.take();
                                this.reader.notice = this.reader.status.message.clone();
                                this.reader.studio = None;
                            } else if this.reader.status.finished {
                                this.reader.cast_restart_segment = None;
                            }
                            if this.reader.lease.is_none() {
                                this.reader.status.message = message;
                                this.reader.status.phase = phase;
                            }
                            this.refresh_reader_highlight(cx);
                            if this.reader.open {
                                cx.notify();
                            }
                        }
                    })
                    .is_err()
                {
                    break;
                }
            }));
        }
        cx.notify();
    }
    pub(super) fn close_reader(&mut self, cx: &mut Context<Self>) {
        if let Some(enrollment) = &self.reader.enrollment {
            enrollment.cancel();
        }
        self.reader.open = false;
        if self.reader.status.requested {
            self.reader_command(Command::Pause, cx);
        }
        self.sync_reader_glow();
        worker::warm::release();
        self.editor.update(cx, |editor, cx| {
            editor.set_selection_toolbar_requires_selection(false, cx)
        });
        self.reader.sidebar = false;
        self.right_open = self.reader.previous_right_open;
        cx.notify();
    }
    fn start_reader_document(&mut self, plain: bool, cx: &mut Context<Self>) {
        if self
            .reader
            .bridge
            .as_ref()
            .is_some_and(|b| !b.status.lock().unwrap().finished)
        {
            self.reader.status.message =
                "Stop the current Reader before loading another saved revision.".into();
            cx.notify();
            return;
        }
        if self.hall.dirty() || self.editor.read(cx).is_dirty() {
            self.reader.status.message = "Save the edited document before starting narration.".into();
            cx.notify();
            return;
        }
        let Some(lease) = self.active_reader_lease() else {
            self.reader.status.phase = worker::presentation::Phase::Failed;
            self.reader.status.message = "Open and save a note or Hall chapter first.".into();
            cx.notify();
            return;
        };
        if !self.refresh_reader_book_voice() {
            cx.notify();
            return;
        }
        self.reader.status = worker::Status {
            phase: worker::presentation::Phase::Preparing,
            ..Default::default()
        };
        self.reader.editor_revision = self.editor.read(cx).document_revision();
        self.reader.selection_mode = false;
        self.reader.lease = Some(lease.clone());
        self.reader.painted = None;
        let workspace = self.kernel.workspace_path().to_path_buf();
        let explicit_book = self.active_story_book();
        let linked = self.kernel_snapshot().map_or_else(Vec::new, |snapshot| {
            linked_dialogue(&snapshot, &lease, explicit_book, &workspace)
        });
        let restart = self.reader.restart_segment.take()
            .and_then(|position| position.for_document(lease.token(), plain));
        self.reader.bridge = Some(worker::start_with_linked_dialogue(
            workspace,
            lease,
            plain,
            self.reader.selected_voice,
            restart,
            linked,
        ));
        if self.reader.preferred_speed != 0 {
            self.reader_command(Command::Speed(self.reader.preferred_speed), cx);
        }
        cx.notify();
    }

    pub(super) fn read_editor_selection(
        &mut self,
        text: &str,
        revision: u64,
        cx: &mut Context<Self>,
    ) {
        if text.trim().is_empty() || self.editor.read(cx).document_revision() != revision {
            return;
        }
        let Some(source) = self.active_reader_lease() else {
            self.status = "READ SELECTION / OPEN A NOTE OR HALL CHAPTER FIRST".into();
            cx.notify();
            return;
        };
        self.open_reader(cx);
        if self.hall.dirty() || self.editor.read(cx).is_dirty() {
            self.on_editor_event(
                self.editor.clone(),
                &velotype::EditorEvent::SaveRequested,
                cx,
            );
            if self.hall.dirty() || self.editor.read(cx).is_dirty() {
                self.status = "READ SELECTION / SAVE FAILED".into();
                cx.notify();
                return;
            }
        }
        let Some(source) = self
            .active_reader_lease()
            .filter(|lease| lease.entry_id == source.entry_id)
        else {
            return;
        };
        let selected: std::sync::Arc<str> = std::sync::Arc::from(text);
        let selection = std::sync::Arc::new(phoenix_workspace::DocumentLease {
            entry_id: source.entry_id,
            revision: source.revision,
            content_hash: phoenix_workspace::ContentHash::of(selected.as_bytes()),
            content: selected,
        });
        let previous = self.reader.bridge.take();
        let audition = self.reader.audition.take();
        self.reader.audition_then_listen = false;
        self.reader.selection_request = self.reader.selection_request.wrapping_add(1);
        let request = self.reader.selection_request;
        self.reader.lease = None;
        self.reader.status.phase = worker::presentation::Phase::Preparing;
        self.reader.status.message = "Preparing selected text…".into();
        self.reader.retiring = previous.is_some() || audition.is_some();
        let workspace = self.kernel.workspace_path().to_path_buf();
        let voice = self.reader.selected_voice;
        let editor_revision = self.editor.read(cx).document_revision();
        let retired = cx.background_executor().spawn(async move {
            if let Some(previous) = previous {
                previous.shutdown();
            }
            if let Some(audition) = audition {
                audition.shutdown();
            }
        });
        cx.spawn(async move |shell, cx| {
            retired.await;
            let _ = shell.update(cx, |this, cx| {
                if this.reader.selection_request != request {
                    return;
                }
                this.reader.retiring = false;
                if this.editor.read(cx).document_revision() != editor_revision
                    || this
                        .active_reader_lease()
                        .is_none_or(|lease| lease.token() != source.token())
                {
                    this.reader.status.phase = worker::presentation::Phase::Changed;
                    this.reader.status.message = "The note changed. Select the text again.".into();
                    cx.notify();
                    return;
                }
                this.reader.editor_revision = editor_revision;
                this.reader.selection_mode = true;
                this.reader.lease = Some(source);
                this.reader.bridge = Some(worker::start_selection_with_voice(
                    workspace, selection, voice,
                ));
                if this.reader.preferred_speed != 0 {
                    this.reader_command(Command::Speed(this.reader.preferred_speed), cx);
                }
                this.reader_command(Command::Play, cx);
            });
        })
        .detach();
        cx.notify();
    }
    fn reader_command(&mut self, command: Command, cx: &mut Context<Self>) {
        if matches!(command, Command::Assign { .. }) && self.reader.selection_mode {
            self.reader.status.message = "Open the full note to cast a passage.".into();
            cx.notify();
            return;
        }
        if matches!(command, Command::Assign { .. })
            && (self.reader.lease.is_none() || self.reader.status.finished)
        {
            self.reader.status.message = "Load the saved document before casting a passage.".into();
            cx.notify();
            return;
        }
        if let Some(bridge) = &self.reader.bridge {
            bridge.send(command);
        }
        cx.notify();
    }
}
/// Which engine's voices the voice panel lists.
#[derive(Clone, Copy, Default, PartialEq, Eq)]
pub(in crate::shell) enum VoiceTab {
    #[default]
    Breeze,
    Qwen,
    Cpu,
}
struct VoiceDetail {
    description: String,
    reference: bool,
    tab: VoiceTab,
    directed: bool,
}
mod highlight;

impl PhoenixShell {
    pub(super) fn refresh_reader_book_voice(&mut self) -> bool {
        if self.reader.voice_book == Some(self.reader_book_key()) {
            return true;
        }
        self.reader.voice_book = None;
        self.reader.selected_voice = None;
        self.reader.notice.clear();
        if let Err(error) = self.load_reader_voice_choices() {
            self.reader.status.phase = worker::presentation::Phase::Failed;
            self.reader.status.message = format!("Voice library: {error:#}");
            return false;
        }
        true
    }

    fn load_reader_voice_choices(&mut self) -> anyhow::Result<()> {
        let mut config = worker::Config::read(self.kernel.workspace_path())?;
        config.load_voices()?;
        anyhow::ensure!(config.voices.len() <= 257, "Too many voice profiles");
        let choices = config
            .voices
            .iter()
            .map(|v| {
                Ok((
                    v.profile.name.clone(),
                    phoenix_reader_session::VoiceChoice::of(&v.profile)?,
                ))
            })
            .collect::<anyhow::Result<Vec<_>>>()?;
        let book = self.reader_book_key();
        if self.reader.voice_book != Some(book) || self.reader.selected_voice.is_none() {
            let library =
                phoenix_reader_session::VoiceLibrary::open(config.storage.join("voices"))?;
            self.reader.selected_voice = library
                .selected(book)?
                .or_else(|| choices.first().map(|(_, c)| *c));
        }
        self.reader.voice_book = Some(book);
        self.reader.voice_details = config
            .voices
            .iter()
            .map(|v| VoiceDetail {
                description: v.profile.description.clone(),
                reference: v.profile.reference.is_some(),
                tab: if v.supertonic_style.is_some() {
                    VoiceTab::Cpu
                } else if v.qwen {
                    VoiceTab::Qwen
                } else {
                    VoiceTab::Breeze
                },
                directed: v.profile.reference.is_some() && !v.profile.default_delivery.is_empty(),
            })
            .collect();
        self.reader.voice_choices = choices;
        Ok(())
    }
}

mod audition;
mod cast_panel;
mod enrollment;
mod studio;
mod transport;
