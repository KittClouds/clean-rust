mod agent_control;
mod analytics;
mod appearances;
mod atlas_control;
mod atlas_entities;
mod bible;
mod caps_space;
mod drawer;
mod entity_tags;
mod footer;
mod foundry;
mod graph_controls;
mod graph_toolbar;
mod graph_viewport;
mod hall;
mod sharing;
mod highlights;
mod images;
mod kammi;
mod layout;
mod palette_controls;
mod plot_threads;
mod reader;
mod registry_editor;
mod route_walk_ui;
mod shell_state;
mod source_local;
mod story_evidence;
mod story_ui;
mod style_hub;
mod view;
mod workspace_search;

pub(crate) use kammi::provider::orraenix::enabled as orraenix_enabled;
pub(crate) use kammi::provider::orraenix::smoke as orraenix_workbench_smoke;

pub(crate) use footer::FooterMotionArm;

use crate::graph_window::{GraphWindow, ViewportGeometry};
use crate::lifecycle;
use crate::proof;
use gpui::{AppContext as _, Context, Entity, FocusHandle, SharedString, Task, Timer, Window};
use gpui_component::color_picker::{ColorPickerEvent, ColorPickerState};
use gpui_component::input::{InputEvent, InputState};
use gpui_component::resizable::ResizableState;
use hashbrown::HashSet;
use phoenix_app_core::GraphProvenanceReceipt;
use phoenix_app_core::{KernelCommand, KernelOutcome, KernelSnapshot, PhoenixKernel};
use phoenix_scene_contract::{GraphColorKey, ResidentSceneLoadError};
use phoenix_workspace::{DocumentLease, EntryId, EntryKind, WorkspaceEntry, ROOT_ID};
use smallvec::SmallVec;
use std::cell::{Cell, RefCell};
use std::rc::Rc;
use std::sync::Arc;
use std::time::{Duration, Instant};

const CANVAS: u32 = 0x151718;
const SURFACE: u32 = 0x1a1c1d;
const BORDER: u32 = 0x303534;
const BORDER_BRIGHT: u32 = 0x3c4442;
const TEXT: u32 = 0xdde2e0;
const TEXT_MUTED: u32 = 0x858f8c;
const DANGER: u32 = 0xe46f69;
const LEFT_SIDEBAR_INITIAL_WIDTH: f32 = 344.;
const LEFT_SIDEBAR_MIN_WIDTH: f32 = 240.;
const LEFT_SIDEBAR_MAX_WIDTH: f32 = 520.;
const RIGHT_SIDEBAR_INITIAL_WIDTH: f32 = 320.;
const RIGHT_SIDEBAR_MIN_WIDTH: f32 = 260.;
const RIGHT_SIDEBAR_MAX_WIDTH: f32 = 480.;
const FOOTER_WARNING_PULSE: Duration = Duration::from_millis(1_400);
const KAMMI_UI_EVENT_BATCH: usize = 32;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum EditMode {
    CreateNote,
    CreateFolder,
    Rename,
}

impl EditMode {
    fn label(self) -> &'static str {
        match self {
            Self::CreateNote => "Create note",
            Self::CreateFolder => "Create folder",
            Self::Rename => "Rename",
        }
    }
}

pub struct PhoenixShell {
    kernel: Arc<PhoenixKernel>,
    editor: Entity<velotype::Editor>,
    editor_lease: Option<Arc<DocumentLease>>,
    editor_document: Option<EntryId>,
    reader: reader::ReaderPanel,
    search: workspace_search::SearchPanel,
    hall: hall::HallState,
    foundry: foundry::FoundryState,
    sharing: sharing::Sharing,
    graph: Rc<RefCell<Option<GraphWindow>>>,
    caps_inspection: (bool, u8, bool),
    graph_geometry: Rc<Cell<Option<ViewportGeometry>>>,
    scene_error: Option<ResidentSceneLoadError>,
    graph_init_error: Option<String>,
    graph_host_start_pending: bool,
    analysis_warm_pending: bool,
    analysis_warm_started: Option<Instant>,
    atlas_review_filter: atlas_control::ReviewFilter,
    continuity: atlas_control::ContinuityPanel,
    analysis_warm_error: Option<gpui::SharedString>,
    runtime_cache: RefCell<atlas_control::RuntimeCache>,
    graph_rebuild_pending: bool,
    graph_provenance: Option<GraphProvenanceReceipt>,
    source_scope_cache: RefCell<phoenix_app_core::SourceScopeCache>,
    source_open: source_local::SourceOpenState,
    story_strip: story_ui::StoryStrip,
    appearances: appearances::AppearancePanel,
    bible: bible::BiblePanel,
    plot_threads: plot_threads::PlotThreadPanel,
    route_walk_dismissed: u64,
    graph_shelf: Option<graph_toolbar::GraphShelf>,
    drawer_tabs_hidden: bool,
    rebuild_after_warm: bool,
    proof_pending: bool,
    soak_mode: bool,
    expanded: HashSet<EntryId>,
    name_input: Entity<InputState>,
    atlas_search: Entity<InputState>,
    images: images::ImagesState,
    entity_name_input: Entity<InputState>,
    entity_aliases_input: Entity<InputState>,
    graph_color_pickers: Vec<Entity<ColorPickerState>>,
    entity_editor: Option<registry_editor::RegistryEditorState>,
    kammi: kammi::KammiState,
    _agent_control_runtime: phoenix_agent_control::AgentControlRuntime,
    agent_control_task: Option<Task<()>>,
    agent_receipts: agent_control::AgentReceiptJournal,
    edit_mode: EditMode,
    delete_armed: Option<EntryId>,
    left_open: bool,
    right_open: bool,
    right_sidebar_page: kammi::RightSidebarPage,
    left_sidebar_width: f32,
    right_sidebar_width: f32,
    drawer_layout: drawer::DrawerLayout,
    drawer_resize_state: Entity<ResizableState>,
    drawer_tab: drawer::DrawerTab,
    footer_motion_arm: FooterMotionArm,
    footer_pulse_until: Option<Instant>,
    graph_sidebar_panel: style_hub::GraphSidebarPanel,
    style_hub_summary_cache: RefCell<style_hub::TopologySummaryCache>,
    atlas_control_section: atlas_control::AtlasControlSection,
    atlas_control_focus: FocusHandle,
    atlas_selected_candidate: Option<phoenix_app_core::AtlasCandidateId>,
    highlight_reprojection_task: Option<Task<()>>,
    analytics_refresh_task: Option<Task<()>>,
    text_analytics: phoenix_text_analytics::TextAnalytics,
    analytics_selected_lens: phoenix_text_analytics::LensKind,
    analytics_highlight: Option<analytics::AnalyticsHighlight>,
    analytics_expanded: bool,
    document_metrics: footer::DocumentMetrics,
    status: SharedString,
}

impl PhoenixShell {
    #[allow(clippy::too_many_arguments)]
    pub fn new(
        proof_mode: bool,
        soak_mode: bool,
        design_preview: bool,
        footer_motion_arm: FooterMotionArm,
        kernel: Arc<PhoenixKernel>,
        scene_error: Option<ResidentSceneLoadError>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Self {
        let parent = match graph_viewport::parent_window_handle(window) {
            Ok(parent) => Some(parent),
            Err(error) => {
                lifecycle::mark_proof_failed();
                eprintln!("PHOENIX_EMBEDDED_GRAPH_PARENT_FAILED {error:#}");
                None
            }
        };
        let mut expanded = HashSet::new();
        expanded.insert(ROOT_ID);
        expanded.insert(EntryId(2));
        expanded.insert(EntryId(4));
        let status = scene_error.as_ref().map_or_else(
            || "READY / SHARED NATIVE KERNEL ONLINE".into(),
            |error| format!("GRAPH BLOCKED / {error}").into(),
        );
        let name_input = cx.new(|cx| InputState::new(window, cx).placeholder("Name this item..."));
        let atlas_search =
            cx.new(|cx| InputState::new(window, cx).placeholder("Search canonical entities..."));
        let images_prompt = cx
            .new(|cx| InputState::new(window, cx).placeholder("Describe the image to generate..."));
        let entity_name_input =
            cx.new(|cx| InputState::new(window, cx).placeholder("Entity name..."));
        let entity_aliases_input = cx.new(|cx| {
            InputState::new(window, cx).placeholder("Other names, comma separated (Quicksave, Q)")
        });
        let initial_graph_snapshot = kernel.snapshot().ok();
        let initial_palette = initial_graph_snapshot
            .as_ref()
            .map(|snapshot| *snapshot.highlight_palette)
            .unwrap_or_default();
        let initial_scene_available =
            initial_graph_snapshot.is_some_and(|snapshot| snapshot.resident_scene.is_some());
        let graph_color_pickers = GraphColorKey::ALL
            .into_iter()
            .map(|key| {
                cx.new(|cx| {
                    ColorPickerState::new(window, cx)
                        .default_value(palette_controls::initial_picker_color(initial_palette, key))
                })
            })
            .collect::<Vec<_>>();
        let mut kammi = kammi::KammiState::new(window, cx).expect("initialize Kammi state");
        if let Ok(Some(store)) = kammi::store::KammiStoreV1::load(kernel.workspace_path()) {
            kammi.settings = store.settings.normalize();
            let reasoning_index = kammi.settings.reasoning.slider_index();
            kammi.reasoning_slider.update(cx, |slider, cx| {
                slider.set_value(reasoning_index, window, cx);
            });
            let system_prompt = kammi.settings.system_prompt.clone();
            kammi.system_prompt_input.update(cx, |input, cx| {
                input.set_value(system_prompt, window, cx);
            });
            let llama_server = kammi.settings.llama_cpp.server_path.clone();
            kammi.llama_server_input.update(cx, |input, cx| {
                input.set_value(llama_server, window, cx);
            });
            let llama_model = kammi.settings.llama_cpp.model_path.clone();
            kammi.llama_model_input.update(cx, |input, cx| {
                input.set_value(llama_model, window, cx);
            });
            let llama_endpoint = kammi.settings.llama_cpp.endpoint.clone();
            kammi.llama_endpoint_input.update(cx, |input, cx| {
                input.set_value(llama_endpoint, window, cx);
            });
            let mut sessions: std::collections::VecDeque<_> = store.sessions.into_iter().collect();
            for session in &mut sessions {
                session.interrupt_orphaned_streams();
            }
            if let Some(selected_id) = store.selected_session {
                if let Some(pos) = sessions.iter().position(|s| s.id == selected_id) {
                    if let Some(session) = sessions.remove(pos) {
                        kammi.session = session;
                    }
                }
            }
            kammi.history = sessions;
            let highest_id = kammi
                .history
                .iter()
                .map(kammi::session::KammiSession::max_identity)
                .fold(kammi.session.max_identity(), u64::max);
            kammi.next_request_id = highest_id.saturating_add(1);
        }
        if let Ok(proposals) =
            kammi::store::KammiStoreV1::list_proposals(kernel.workspace_path(), None, 50)
        {
            kammi.proposals = proposals;
        }
        let history_search_input = kammi.history_search_input.clone();
        cx.subscribe(
            &history_search_input,
            |shell: &mut Self, _, event: &InputEvent, cx| {
                if matches!(event, InputEvent::Change) {
                    let q = shell
                        .kammi
                        .history_search_input
                        .read(cx)
                        .value()
                        .trim()
                        .to_string();
                    shell.kammi.history_search_hits = if q.is_empty() {
                        Vec::new()
                    } else {
                        kammi::store::KammiStoreV1::search_messages(
                            shell.kernel.workspace_path(),
                            &q,
                            20,
                        )
                        .unwrap_or_default()
                    };
                    cx.notify();
                }
            },
        )
        .detach();
        let atlas_control_focus = atlas_control::focus_handle(cx);
        cx.subscribe(
            &atlas_search,
            |_shell: &mut Self, _, event: &InputEvent, cx| {
                if matches!(event, InputEvent::Change) {
                    cx.notify();
                }
            },
        )
        .detach();
        for (key, picker) in GraphColorKey::ALL
            .into_iter()
            .zip(graph_color_pickers.iter())
        {
            cx.subscribe(
                picker,
                move |shell: &mut Self, _, event: &ColorPickerEvent, cx| {
                    shell.on_graph_color_change(key, event, cx);
                },
            )
            .detach();
        }
        let restored_shell_state = match shell_state::ShellStateV1::load(kernel.workspace_path()) {
            Ok(state) => state,
            Err(error) => {
                eprintln!("PHOENIX_SHELL_STATE_IGNORED {error:#}");
                None
            }
        };
        if let Some(state) = restored_shell_state.as_ref() {
            if let Ok(snapshot) = kernel.snapshot() {
                let restored_view = state.rebind_graph_view(snapshot.graph_view.authority);
                if let Err(error) =
                    kernel.execute(KernelCommand::SetGraphView(Box::new(restored_view)))
                {
                    eprintln!("PHOENIX_SHELL_VIEW_STATE_IGNORED {error}");
                }
            }
        }
        let editor_lease = kernel
            .snapshot()
            .ok()
            .and_then(|snapshot| snapshot.active_document_lease);
        let hall = hall::HallState::new(kernel.workspace_path().to_owned());
        let foundry = foundry::FoundryState::new(window, cx);
        let initial_markdown = editor_lease
            .as_ref()
            .map(|lease| lease.content.to_string())
            .unwrap_or_default();
        let document_metrics = footer::DocumentMetrics::from_text(&initial_markdown);
        let text_analytics = phoenix_text_analytics::analyze(&initial_markdown);
        let footer_pulse_until =
            initial_footer_pulse_deadline(footer_motion_arm, document_metrics, Instant::now());
        let (word_band, character_band) = document_metrics.band_names();
        let (word_count, character_count) = document_metrics.counts();
        eprintln!(
            "PHOENIX_FOOTER_AB arm={} words={} chars={} word_band={word_band} char_band={character_band}",
            footer_motion_arm.as_str(),
            word_count,
            character_count,
        );
        let editor = cx.new(|cx| velotype::Editor::embedded_from_markdown(cx, initial_markdown));
        cx.subscribe(&editor, Self::on_editor_event).detach();
        cx.subscribe_in(&editor, window, |this, _, event, window, cx| match event {
            velotype::EditorEvent::PinStoryFactRequested { range, revision } => {
                this.begin_bible_pin(range.clone(), *revision, window, cx)
            }
            velotype::EditorEvent::PlotThreadRequested {
                range,
                revision,
                add,
            } => this.begin_plot_anchor(range.clone(), *revision, *add, window, cx),
            _ => {}
        })
        .detach();
        let restored_layout = restored_shell_state
            .as_ref()
            .map(shell_state::ShellStateV1::drawer_layout)
            .unwrap_or_else(|| {
                drawer::DrawerLayout::new(proof_mode || soak_mode || design_preview)
            });
        let (agent_control_tx, agent_control_rx) = async_channel::bounded(32);
        let agent_control_runtime =
            phoenix_agent_control::spawn_control_runtime(kernel.workspace_path(), agent_control_tx)
                .expect("start local Phoenix agent control endpoint");
        let agent_receipts = agent_control::AgentReceiptJournal::open(kernel.workspace_path())
            .expect("open Phoenix agent idempotency receipts");
        let plot_threads = plot_threads::PlotThreadPanel::new(kernel.workspace_path(), window, cx);
        let mut shell = Self {
            kernel,
            editor,
            editor_document: editor_lease.as_ref().map(|lease| lease.entry_id),
            editor_lease,
            reader: reader::ReaderPanel::default(),
            search: workspace_search::SearchPanel::new(window, cx),
            hall,
            foundry,
            sharing: Default::default(),
            graph: Rc::new(RefCell::new(None)),
            caps_inspection: (false, 4, false),
            graph_geometry: Rc::new(Cell::new(None)),
            scene_error,
            graph_init_error: parent
                .is_none()
                .then(|| "GPUI parent window handle is unavailable".into()),
            graph_host_start_pending: false,
            analysis_warm_pending: false,
            analysis_warm_started: None,
            atlas_review_filter: Default::default(),
            continuity: atlas_control::ContinuityPanel::default(),
            analysis_warm_error: None,
            runtime_cache: RefCell::default(),
            graph_rebuild_pending: false,
            graph_provenance: None,
            source_scope_cache: RefCell::default(),
            source_open: source_local::SourceOpenState::default(),
            story_strip: story_ui::StoryStrip::default(),
            appearances: appearances::AppearancePanel::default(),
            bible: bible::BiblePanel::new(window, cx),
            plot_threads,
            route_walk_dismissed: 0,
            graph_shelf: None,
            drawer_tabs_hidden: false,
            rebuild_after_warm: false,
            proof_pending: proof_mode || soak_mode,
            soak_mode,
            expanded,
            name_input,
            atlas_search,
            images: images::ImagesState::new(images_prompt),
            entity_name_input,
            entity_aliases_input,
            graph_color_pickers,
            entity_editor: None,
            kammi,
            _agent_control_runtime: agent_control_runtime,
            agent_control_task: None,
            agent_receipts,
            edit_mode: EditMode::CreateNote,
            delete_armed: None,
            left_open: restored_shell_state
                .as_ref()
                .is_none_or(|state| state.left_open),
            right_open: restored_shell_state
                .as_ref()
                .is_none_or(|state| state.right_open),
            right_sidebar_page: restored_shell_state
                .as_ref()
                .map_or(kammi::RightSidebarPage::Inspector, |state| {
                    state.right_sidebar_page
                }),
            left_sidebar_width: restored_shell_state
                .as_ref()
                .map_or(LEFT_SIDEBAR_INITIAL_WIDTH, |state| {
                    state.left_sidebar_width()
                }),
            right_sidebar_width: restored_shell_state
                .as_ref()
                .map_or(RIGHT_SIDEBAR_INITIAL_WIDTH, |state| {
                    state.right_sidebar_width()
                }),
            drawer_layout: restored_layout,
            drawer_resize_state: cx.new(|_| ResizableState::default()),
            drawer_tab: restored_shell_state
                .as_ref()
                .map_or(drawer::DrawerTab::Graph, |state| state.drawer_tab),
            footer_motion_arm,
            footer_pulse_until,
            graph_sidebar_panel: restored_shell_state
                .as_ref()
                .map_or(style_hub::GraphSidebarPanel::Registry, |state| {
                    state.graph_sidebar_panel
                }),
            style_hub_summary_cache: RefCell::new(style_hub::TopologySummaryCache::default()),
            atlas_control_section: atlas_control::AtlasControlSection::Overview,
            atlas_control_focus,
            atlas_selected_candidate: None,
            highlight_reprojection_task: None,
            analytics_refresh_task: None,
            text_analytics,
            analytics_selected_lens: phoenix_text_analytics::LensKind::Echo,
            analytics_highlight: None,
            analytics_expanded: false,
            document_metrics,
            status,
        };
        shell.start_agent_control_loop(agent_control_rx, cx);
        shell.start_kammi_event_loop(cx);
        shell.refresh_vault_policies_from_store();
        shell.initialize_highlights(cx);
        if shell.kernel.analysis_runtime_info().configured
            && std::env::var("PHOENIX_NATIVE_PREWARM_MODELS")
                .ok()
                .is_some_and(|value| {
                    matches!(
                        value.trim().to_ascii_lowercase().as_str(),
                        "1" | "true" | "yes"
                    )
                })
        {
            shell.start_analysis_model_warm(window, cx);
        }
        // A saved note can advance beyond its last published graph. The
        // editor remains usable until a new build starts the graph host.
        // When ORRÆNIX is enabled, also start the graph host in standby so the
        // live ORRÆNIX Research Graph renders immediately even with 0 Story Atlas entities.
        let orraenix_live = kammi::provider::orraenix::enabled();
        if shell.scene_error.is_none() && (initial_scene_available || orraenix_live) {
            if let Some(parent) = parent {
                shell.start_graph_host(parent, window, cx);
            }
        }
        if !initial_scene_available && orraenix_live && shell.scene_error.is_none() {
            let _ = shell
                .kernel
                .execute(KernelCommand::SetManifold(phoenix_scene_contract::Manifold::Transit));
            shell.kammi.graph_view_research = true;
            shell.trigger_fetch_research_graph(cx);
        }
        let shell_entity = cx.entity().downgrade();
        window.on_window_should_close(cx, move |_, cx| {
            shell_entity
                .update(cx, |this, _| {
                    this.save_shell_state();
                    this.save_kammi_history();
                    true
                })
                .unwrap_or(true)
        });
        cx.on_app_quit(|this, cx| {
            let reader = this.take_reader_for_shutdown();
            this.save_shell_state();
            this.save_kammi_history();
            let graph = this.graph.borrow_mut().take();
            let background = cx.background_executor().clone();
            async move {
                if let Some(reader) = reader {
                    background.spawn(async move { reader.shutdown() }).await;
                }
                if let Some(mut graph) = graph {
                    if let Err(error) = background.spawn(async move { graph.shutdown() }).await {
                        lifecycle::mark_proof_failed();
                        eprintln!("PHOENIX_EMBEDDED_GRAPH_SHUTDOWN_FAILED {error:#}");
                    }
                }
            }
        })
        .detach();
        shell
    }

    fn save_shell_state(&self) {
        if let Err(error) =
            shell_state::ShellStateV1::capture(self).save(self.kernel.workspace_writer())
        {
            eprintln!("PHOENIX_SHELL_STATE_SAVE_FAILED {error:#}");
        }
    }

    fn save_kammi_history(&self) {
        if let Err(error) = kammi::store::KammiStoreV1::save(
            self.kernel.workspace_writer(),
            &self.kammi.settings,
            &self.kammi.session,
            &self.kammi.history,
        ) {
            eprintln!("PHOENIX_KAMMI_HISTORY_SAVE_FAILED {error:#}");
        }
    }

    fn start_kammi_event_loop(&mut self, cx: &mut Context<Self>) {
        let receiver = self.kammi.provider.events().clone();
        self.kammi.provider_task = Some(cx.spawn(async move |shell, async_cx| {
            while let Ok(event) = receiver.recv().await {
                let mut events = SmallVec::<[kammi::provider::ProviderEvent; 8]>::new();
                events.push(event);
                while events.len() < KAMMI_UI_EVENT_BATCH {
                    match receiver.try_recv() {
                        Ok(event) => events.push(event),
                        Err(_) => break,
                    }
                }
                if shell
                    .update(async_cx, |shell, cx| {
                        let mut changed = false;
                        for event in events {
                            changed |= shell.apply_kammi_event(event);
                        }
                        if changed {
                            cx.notify();
                        }
                    })
                    .is_err()
                {
                    break;
                }
            }
        }));
    }

    fn apply_kammi_event(&mut self, event: kammi::provider::ProviderEvent) -> bool {
        match event {
            kammi::provider::ProviderEvent::Started { request_id } => {
                if self.kammi.active_request_id() != Some(request_id) {
                    return false;
                }
            }
            kammi::provider::ProviderEvent::ToolCallStarted {
                request_id,
                tool_name,
            } => {
                if self.kammi.active_request_id() != Some(request_id) {
                    return false;
                }
                self.status = format!("KAMMI / MCP TOOL {tool_name}...").into();
            }
            kammi::provider::ProviderEvent::ToolCallFinished {
                request_id,
                tool_name,
                ok,
                latency_ms,
                summary,
            } => {
                if self.kammi.active_request_id() != Some(request_id) {
                    return false;
                }
                if let Some(message) = self.kammi.session.streaming_assistant_mut(request_id) {
                    message.tool_badges.push(kammi::session::ToolCallBadge {
                        tool_name: tool_name.clone(),
                        ok,
                        latency_ms,
                        summary,
                    });
                }
                self.status = format!("KAMMI / MCP {} ({} ms)", tool_name, latency_ms).into();
            }
            kammi::provider::ProviderEvent::Delta { request_id, text } => {
                if self.kammi.active_request_id() != Some(request_id) {
                    return false;
                }
                if let Some(message) = self.kammi.session.streaming_assistant_mut(request_id) {
                    message.content.push_str(&text);
                } else {
                    return false;
                }
            }
            kammi::provider::ProviderEvent::Finished { request_id } => {
                self.kammi.finish(request_id);
                self.save_kammi_history();
            }
            kammi::provider::ProviderEvent::Failed { request_id, error } => {
                self.kammi.fail(request_id, error);
                self.save_kammi_history();
            }
            kammi::provider::ProviderEvent::Cancelled { request_id } => {
                self.kammi.cancelled(request_id);
                self.save_kammi_history();
            }
            kammi::provider::ProviderEvent::LocalServerState(state) => {
                self.kammi.local_server_state = state;
                self.status = format!("KAMMI / LOCAL MODEL {state:?}").into();
            }
            kammi::provider::ProviderEvent::LocalServerControlFailed { error, state } => {
                self.kammi.error_banner = Some(error);
                self.kammi.local_server_state = state;
            }
            kammi::provider::ProviderEvent::Fatal { error } => {
                self.kammi.generation = kammi::GenerationState::Failed {
                    message: error.clone(),
                };
                self.kammi.error_banner = Some(error);
                self.status = "KAMMI BLOCKED / PROVIDER RUNTIME UNAVAILABLE".into();
            }
            kammi::provider::ProviderEvent::LabResult(id, payload) => {
                if !self.kammi.provider.accepts_lab_result(id) {
                    return false;
                }
                self.apply_lab_result(payload);
            }
        }
        true
    }

    fn start_graph_host(
        &mut self,
        parent: crate::graph_window::ParentWindowHandle,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        // Diagnostic-only A/B arm. Production never sets this variable. Keeping
        // the switch in the same binary lets memory probes isolate GPUI/editor
        // residency from wgpu/driver residency without comparing stale builds.
        if std::env::var_os("PHOENIX_MEMORY_PROBE_DISABLE_GRAPH").is_some() {
            self.status = "MEMORY PROBE / GRAPH HOST DISABLED".into();
            return;
        }
        if self.graph_host_start_pending || self.graph.borrow().is_some() {
            return;
        }
        self.graph_host_start_pending = true;
        let kernel = Arc::clone(&self.kernel);
        let (ui_sender, ui_receiver) = async_channel::bounded(1);
        cx.spawn(async move |shell, async_cx| {
            while ui_receiver.recv().await.is_ok() {
                if shell
                    .update(async_cx, |this, cx| {
                        if this.kammi.graph_view_research || this.foundry.graph_mode {
                            let picked = this
                                .graph
                                .borrow()
                                .as_ref()
                                .and_then(|graph| graph.selected_research_node());
                            if this.kammi.graph_view_research {
                                this.kammi.selected_research_node_id = picked;
                            } else if this.foundry.graph_mode {
                                if let Some(nid) = picked {
                                    this.on_foundry_graph_node_selected(nid, cx);
                                }
                            }
                        }
                        cx.notify();
                        cx.refresh_windows();
                    })
                    .is_err()
                {
                    break;
                }
            }
        })
        .detach();
        let background = cx.background_executor().clone();
        cx.spawn_in(window, async move |shell, async_cx| {
            let result = background
                .spawn(async move {
                    GraphWindow::start(parent, kernel, ui_sender)
                        .map_err(|error| format!("{error:#}"))
                })
                .await;
            if let Err(error) = shell.update(async_cx, |this, cx| {
                this.graph_host_start_pending = false;
                match result {
                    Ok(graph) => {
                        let (node_count, edge_count) = graph.inventory();
                        if let Some(geometry) = this.graph_geometry.get() {
                            if let Err(error) = graph.set_viewport(geometry) {
                                lifecycle::mark_proof_failed();
                                this.graph_init_error = Some(format!("{error:#}"));
                                this.status = format!("GRAPH BLOCKED / {error:#}").into();
                                *this.graph.borrow_mut() = Some(graph);
                                cx.notify();
                                return;
                            }
                        }
                        let (space, depth, cutaway) = this.caps_inspection;
                        if let Err(error) = graph.inspect_caps(space, depth, cutaway) {
                            this.status = format!("CAPS / {error:#}").into();
                        }
                        *this.graph.borrow_mut() = Some(graph);
                        this.graph_init_error = None;
                        if this.kammi.graph_view_research {
                            if let Some(data) = this.kammi.research_graph.clone() {
                                let manifold = this
                                    .kernel_snapshot()
                                    .map(|s| s.graph_view.manifold)
                                    .unwrap_or(phoenix_scene_contract::Manifold::Transit);
                                if let Some(g) = this.graph.borrow().as_ref() {
                                    if let Err(err) = g.show_research_snapshot(
                                        data.snapshot.clone(),
                                        Arc::clone(&data.manifold_positions),
                                        manifold,
                                    ) {
                                        this.kammi.library_status =
                                            Some(format!("WGPU research upload failed: {err}"));
                                    } else {
                                        let trunc = if data.truncated { " · TRUNCATED" } else { "" };
                                        this.status = format!(
                                            "RESEARCH GRAPH / {}N · {}E{trunc}",
                                            data.nodes.len(),
                                            data.edges.len()
                                        )
                                        .into();
                                    }
                                }
                            } else {
                                this.status = "RESEARCH GRAPH / LOADING LIVE ORRÆNIX...".into();
                            }
                        } else {
                            this.status =
                                format!("READY / EMBEDDED GRAPH {node_count}N / {edge_count}E")
                                    .into();
                        }
                    }
                    Err(error) => {
                        lifecycle::mark_proof_failed();
                        this.graph_init_error = Some(error.clone());
                        this.status = format!("GRAPH BLOCKED / {error}").into();
                    }
                }
                cx.notify();
            }) {
                lifecycle::mark_proof_failed();
                eprintln!("PHOENIX_EMBEDDED_GRAPH_DELIVERY_FAILED {error:#}");
            }
        })
        .detach();
    }

    fn schedule_proof(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if !self.proof_pending || self.graph.borrow().is_none() {
            return;
        }
        self.proof_pending = false;
        let graph = Rc::clone(&self.graph);
        let proof_handle = graph.borrow().as_ref().map(|native| native.proof_handle());
        let kernel = Arc::clone(&self.kernel);
        let editor = self.editor.clone();
        let init_error = self.graph_init_error.clone();
        let soak_mode = self.soak_mode;
        let background = cx.background_executor().clone();
        cx.spawn_in(window, async move |shell, async_cx| {
            Timer::after(Duration::from_millis(250)).await;
            let mut shell_soak = None;
            if soak_mode {
                let mut result = proof::ShellSoakProof::default();
                for _ in 0..200 {
                    if shell
                        .update(async_cx, |this, cx| this.toggle_drawer(cx))
                        .is_err()
                    {
                        lifecycle::mark_proof_failed();
                        break;
                    }
                    result.drawer_toggles += 1;
                    Timer::after(Duration::from_millis(2)).await;
                }
                for cycle in 0..80_u32 {
                    if shell
                        .update(async_cx, |this, cx| {
                            let height = drawer::DRAWER_MIN_HEIGHT + (cycle % 31) as f32 * 8.0;
                            let width = 236.0 + (cycle % 29) as f32 * 7.0;
                            this.drawer_layout.set_height(height);
                            this.drawer_layout.set_atlas_width(width);
                            if cycle % 10 == 0 {
                                this.left_open = false;
                                result.left_sidebar_collapses += 1;
                            } else if cycle % 10 == 1 {
                                this.left_open = true;
                            }
                            if cycle % 12 == 0 {
                                this.right_open = false;
                                result.right_sidebar_collapses += 1;
                            } else if cycle % 12 == 1 {
                                this.right_open = true;
                            }
                            cx.notify();
                        })
                        .is_err()
                    {
                        lifecycle::mark_proof_failed();
                        break;
                    }
                    result.layout_resize_cycles += 1;
                    Timer::after(Duration::from_millis(3)).await;
                }
                let _ = shell.update(async_cx, |this, cx| {
                    this.left_open = true;
                    this.right_open = true;
                    this.drawer_layout.set_height(drawer::DRAWER_INITIAL_HEIGHT);
                    cx.notify();
                });
                Timer::after(Duration::from_millis(100)).await;
                shell_soak = Some(result);
            }
            let proof_result = match proof_handle {
                Some(handle) => Some(
                    background
                        .spawn(async move { handle.run().map_err(|error| format!("{error:#}")) })
                        .await,
                ),
                None => None,
            };
            let graph_to_shutdown = graph.borrow_mut().take();
            let shutdown_error = match graph_to_shutdown {
                Some(mut graph) => background
                    .spawn(async move { graph.shutdown().map_err(|error| format!("{error:#}")) })
                    .await
                    .err(),
                None => Some("embedded graph host vanished before shutdown".into()),
            };
            if let Err(error) = async_cx.update(|_, cx| {
                proof::execute(
                    &kernel,
                    &editor,
                    cx,
                    proof::ExecutionReport {
                        init_error,
                        proof_result,
                        shutdown_error,
                        soak_mode,
                        shell_soak,
                    },
                );
                cx.quit();
            }) {
                lifecycle::mark_proof_failed();
                eprintln!("PHOENIX_SHELL_CUT1_PROOF_QUIT_FAILED {error:#}");
            }
        })
        .detach();
    }

    fn set_edit_mode(&mut self, mode: EditMode, window: &mut Window, cx: &mut Context<Self>) {
        self.edit_mode = mode;
        self.delete_armed = None;
        self.right_open = true;
        self.right_sidebar_page = kammi::RightSidebarPage::Inspector;
        self.reader.sidebar = false;
        let value = if mode == EditMode::Rename {
            self.selected_entry()
                .map(|entry| entry.name.clone())
                .unwrap_or_default()
        } else {
            String::new()
        };
        self.name_input
            .update(cx, |input, cx| input.set_value(value, window, cx));
        cx.notify();
    }

    fn commit_edit(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let name = self.name_input.read(cx).value().to_string();
        let active = self.active_entry();
        let command = match self.edit_mode {
            EditMode::CreateNote | EditMode::CreateFolder => {
                let kind = if self.edit_mode == EditMode::CreateNote {
                    EntryKind::Note
                } else {
                    EntryKind::Folder
                };
                KernelCommand::CreateEntry { kind, name }
            }
            EditMode::Rename => KernelCommand::RenameEntry { id: active, name },
        };
        let verb = self.edit_mode.label();
        match self.kernel.execute(command) {
            Ok(receipt) => {
                if let KernelOutcome::EntryCreated(created) = receipt.outcome {
                    if let Ok(snapshot) = self.kernel.snapshot() {
                        if let Ok(parent) = snapshot.workspace.parent_for_create(created) {
                            self.expanded.insert(parent);
                        }
                    }
                    self.select_entry(created, cx);
                }
                self.status = format!(
                    "COMMITTED / {verb} / KERNEL REVISION {} / SEQUENCE {}",
                    receipt.kernel_revision, receipt.sequence
                )
                .into();
                self.name_input
                    .update(cx, |input, cx| input.set_value("", window, cx));
                self.edit_mode = EditMode::CreateNote;
            }
            Err(error) => self.status = format!("BLOCKED / {error}").into(),
        }
        cx.notify();
    }

    fn delete_selected(&mut self, cx: &mut Context<Self>) {
        let selected = self.active_entry();
        if self.editor_lease.is_some() && self.editor.read_with(cx, |editor, _| editor.is_dirty()) {
            self.status = "BLOCKED / SAVE THE ACTIVE NOTE BEFORE DELETING IT".into();
            cx.notify();
            return;
        }
        if selected == ROOT_ID {
            self.status = "BLOCKED / THE WORKSPACE ROOT IS IMMUTABLE".into();
            cx.notify();
            return;
        }
        if self.delete_armed != Some(selected) {
            self.delete_armed = Some(selected);
            self.status = "CONFIRM / PRESS DELETE AGAIN TO REMOVE THE ENTIRE BRANCH".into();
            cx.notify();
            return;
        }
        let parent = self
            .kernel
            .snapshot()
            .ok()
            .and_then(|snapshot| {
                snapshot
                    .workspace
                    .entry(selected)
                    .and_then(|entry| entry.parent)
            })
            .unwrap_or(ROOT_ID);
        match self.kernel.execute(KernelCommand::DeleteEntry(selected)) {
            Ok(receipt) => {
                let removed = match receipt.outcome {
                    KernelOutcome::EntriesDeleted(count) => count,
                    _ => 0,
                };
                let _ = self.kernel.execute(KernelCommand::SelectEntry(parent));
                self.reload_editor_from_kernel(cx);
                self.initialize_highlights(cx);
                self.delete_armed = None;
                self.status = format!(
                    "COMMITTED / REMOVED {removed} ITEM(S) / SEQUENCE {}",
                    receipt.sequence
                )
                .into();
            }
            Err(error) => self.status = format!("BLOCKED / {error}").into(),
        }
        cx.notify();
    }

    fn select_entry(&mut self, id: EntryId, cx: &mut Context<Self>) {
        self.delete_armed = None;
        if id != self.active_entry() && !self.commit_dirty_editor_before_selection(cx) {
            return;
        }
        if self
            .kernel
            .snapshot()
            .ok()
            .and_then(|snapshot| snapshot.workspace.entry(id).cloned())
            .is_some_and(|entry| entry.kind == EntryKind::Folder)
            && !self.expanded.remove(&id)
        {
            self.expanded.insert(id);
        }
        match self.kernel.execute(KernelCommand::SelectEntry(id)) {
            Ok(receipt) => {
                self.reload_editor_from_kernel(cx);
                self.initialize_highlights(cx);
                self.status =
                    format!("READY / DOCUMENT LEASE / SEQUENCE {}", receipt.sequence).into();
            }
            Err(error) => self.status = format!("BLOCKED / {error}").into(),
        }
        cx.notify();
    }

    fn commit_dirty_editor_before_selection(&mut self, cx: &mut Context<Self>) -> bool {
        if self.hall.dirty() {
            self.hall.status =
                "Save or discard the Hall chapter draft before switching to a workspace note."
                    .into();
            cx.notify();
            return false;
        }
        if !self.editor.read_with(cx, |editor, _| editor.is_dirty()) {
            return true;
        }
        let Some(lease) = self.editor_lease.as_ref().map(Arc::clone) else {
            self.status = "NOTE SWITCH BLOCKED / NO ACTIVE DOCUMENT LEASE".into();
            cx.notify();
            return false;
        };
        let content: Arc<str> = Arc::from(
            self.editor
                .read_with(cx, |editor, cx| editor.host_document_text(cx)),
        );
        match self.kernel.execute(KernelCommand::SaveDocument {
            lease: lease.token(),
            content,
        }) {
            Ok(_) => {
                if let Ok(snapshot) = self.kernel.snapshot() {
                    self.editor_lease = snapshot.active_document_lease;
                }
                self.editor
                    .update(cx, |editor, cx| editor.mark_embedded_saved(cx));
                true
            }
            Err(error) => {
                if let Ok(snapshot) = self.kernel.snapshot() {
                    self.editor_lease = snapshot.active_document_lease;
                }
                self.status = format!("NOTE SWITCH BLOCKED / AUTO-SAVE FAILED / {error}").into();
                cx.notify();
                false
            }
        }
    }

    fn on_editor_event(
        &mut self,
        editor: Entity<velotype::Editor>,
        event: &velotype::EditorEvent,
        cx: &mut Context<Self>,
    ) {
        if let velotype::EditorEvent::SourceLocationChanged(location) = event {
            if editor.read(cx).document_revision() == location.revision {
                self.appearances
                    .set_location(self.editor_document, location.clone());
                if self.drawer_tab == drawer::DrawerTab::Story && self.drawer_layout.is_open() {
                    cx.notify();
                }
            }
            return;
        }
        if matches!(event, velotype::EditorEvent::DocumentChanged { .. }) {
            if self.hall.active.is_some() {
                self.update_hall_draft(editor.clone(), cx);
            }
            self.invalidate_reader_document(cx);
            let next_metrics = editor.read_with(cx, |editor, cx| {
                footer::DocumentMetrics::from_text(&editor.host_document_text(cx))
            });
            self.arm_footer_pulse_for_band_change(next_metrics);
            self.document_metrics = next_metrics;
            self.schedule_highlight_reprojection(editor, cx);
            self.schedule_text_analytics_refresh(cx);
            cx.notify();
            return;
        }
        if let velotype::EditorEvent::EntityTagRequested(request) = event {
            self.tag_entity_selection(editor, request, cx);
            return;
        }
        if let velotype::EditorEvent::ReadSelectionRequested { text, revision } = event {
            self.read_editor_selection(text, *revision, cx);
            return;
        }
        if !matches!(event, velotype::EditorEvent::SaveRequested) {
            return;
        }
        if self.hall.active.is_some() {
            self.save_hall_chapter(editor, cx);
            return;
        }
        let Some(lease) = self.editor_lease.as_ref().map(Arc::clone) else {
            self.status = "BLOCKED / NO ACTIVE KERNEL DOCUMENT LEASE".into();
            cx.notify();
            return;
        };
        let content: Arc<str> =
            Arc::from(editor.read_with(cx, |editor, cx| editor.host_document_text(cx)));
        match self.kernel.execute(KernelCommand::SaveDocument {
            lease: lease.token(),
            content,
        }) {
            Ok(receipt) => {
                if let Ok(snapshot) = self.kernel.snapshot() {
                    self.editor_lease = snapshot.active_document_lease;
                }
                editor.update(cx, |editor, cx| editor.mark_embedded_saved(cx));
                self.initialize_highlights(cx);
                self.refresh_workspace_search(cx);
                let document_revision = self
                    .editor_lease
                    .as_ref()
                    .map(|lease| lease.revision.0)
                    .unwrap_or(0);
                self.status = format!(
                    "SAVED / DOCUMENT REVISION {document_revision} / SEQUENCE {}",
                    receipt.sequence
                )
                .into();
            }
            Err(error) => {
                if let Ok(snapshot) = self.kernel.snapshot() {
                    self.editor_lease = snapshot.active_document_lease;
                }
                self.status = format!("SAVE BLOCKED / {error}").into();
            }
        }
        cx.notify();
    }

    fn reload_editor_from_kernel(&mut self, cx: &mut Context<Self>) {
        if self.hall.active.is_some() {
            if self.hall.dirty() || self.editor.read_with(cx, |editor, _| editor.is_dirty()) {
                self.hall.status =
                    "Workspace switch blocked · save or discard the Hall draft first.".into();
                cx.notify();
                return;
            }
            self.hall.active = None;
        }
        let next = self
            .kernel
            .snapshot()
            .ok()
            .and_then(|snapshot| snapshot.active_document_lease);
        let unchanged = self.editor_document == next.as_ref().map(|lease| lease.entry_id)
            && self.editor_lease.as_deref().map(DocumentLease::token)
                == next.as_deref().map(DocumentLease::token);
        if unchanged {
            return;
        }
        self.invalidate_reader_document(cx);
        let markdown = next
            .as_ref()
            .map(|lease| lease.content.to_string())
            .unwrap_or_default();
        let next_metrics = footer::DocumentMetrics::from_text(&markdown);
        self.text_analytics = phoenix_text_analytics::analyze(&markdown);
        self.analytics_highlight = None;
        self.analytics_expanded = false;
        self.document_metrics = next_metrics;
        self.footer_pulse_until =
            initial_footer_pulse_deadline(self.footer_motion_arm, next_metrics, Instant::now());
        self.editor.update(cx, |editor, cx| {
            editor.replace_embedded_document(markdown, cx)
        });
        self.editor_document = next.as_ref().map(|lease| lease.entry_id);
        self.editor_lease = next;
        if self.reader.open {
            self.refresh_reader_book_voice();
        }
        self.refresh_workspace_search(cx);
    }

    fn arm_footer_pulse_for_band_change(&mut self, next: footer::DocumentMetrics) {
        if self.document_metrics.band_names() != next.band_names() {
            self.footer_pulse_until =
                initial_footer_pulse_deadline(self.footer_motion_arm, next, Instant::now());
        }
    }

    fn footer_pulse_active(&self) -> bool {
        self.footer_pulse_until
            .is_some_and(|deadline| Instant::now() < deadline)
    }

    fn kernel_snapshot(&self) -> Option<KernelSnapshot> {
        self.kernel.snapshot().ok()
    }

    fn active_entry(&self) -> EntryId {
        self.kernel_snapshot()
            .map(|snapshot| snapshot.active_entry)
            .unwrap_or(ROOT_ID)
    }

    fn selected_entry(&self) -> Option<WorkspaceEntry> {
        let snapshot = self.kernel_snapshot()?;
        snapshot.workspace.entry(snapshot.active_entry).cloned()
    }
}

fn initial_footer_pulse_deadline(
    arm: FooterMotionArm,
    metrics: footer::DocumentMetrics,
    now: Instant,
) -> Option<Instant> {
    let (word_band, character_band) = metrics.band_names();
    let actionable = [word_band, character_band]
        .into_iter()
        .any(|band| matches!(band, "warning" | "danger" | "over_limit"));
    (arm == FooterMotionArm::Pulse && actionable).then(|| now + FOOTER_WARNING_PULSE)
}

