use super::provider::{LabAction, LabResultPayload};
use super::store::KammiStoreV1;
use super::KammiPanel;
use crate::shell::{PhoenixShell, BORDER, SURFACE, TEXT, TEXT_MUTED};
use gpui::{div, prelude::*, rgb, Context, FontWeight, IntoElement, SharedString};
use gpui_component::button::{Button, ButtonVariants};
use gpui_component::input::Input;
use gpui_component::scroll::ScrollableElement;
use gpui_component::Sizable;
use phoenix_kammi_store::{ProposalKind, ProposalStatus, VaultClassification, VaultPolicy};

const ACCENT: u32 = 0x57e2bb;
const CARD_BG: u32 = 0x1c1f20;
const WARN: u32 = 0xe6a45e;
const DANGER: u32 = 0xee7777;

impl PhoenixShell {
    pub(super) fn trigger_lab_search(&mut self, query: String, cx: &mut Context<Self>) {
        self.kammi.library_loading = true;
        self.kammi.library_status = Some(format!("Searching lab library for \"{query}\"..."));
        self.kammi.library_artifact_view = None;
        if let Err(err) = self
            .kammi
            .provider
            .try_lab_action(LabAction::SearchLibrary { query })
        {
            self.kammi.library_loading = false;
            self.kammi.library_status = Some(format!("Lab search failed: {err}"));
        }
        cx.notify();
    }

    pub(super) fn trigger_pain_signals(&mut self, cx: &mut Context<Self>) {
        self.kammi.library_loading = true;
        self.kammi.library_status = Some("Loading live Kammi V3 pain signals...".into());
        if let Err(err) = self
            .kammi
            .provider
            .try_lab_action(LabAction::FetchPainSignals)
        {
            self.kammi.library_loading = false;
            self.kammi.library_status = Some(format!("Pain query failed: {err}"));
        }
        cx.notify();
    }

    pub(super) fn trigger_read_artifact(
        &mut self,
        artifact_id: String,
        title: String,
        cx: &mut Context<Self>,
    ) {
        self.kammi.library_loading = true;
        self.kammi.library_status = Some(format!("Reading {artifact_id}..."));
        if let Err(err) = self
            .kammi
            .provider
            .try_lab_action(LabAction::ReadArtifact { artifact_id, title })
        {
            self.kammi.library_loading = false;
            self.kammi.library_status = Some(format!("Artifact read failed: {err}"));
        }
        cx.notify();
    }

    pub(super) fn trigger_refresh_board(&mut self, cx: &mut Context<Self>) {
        self.kammi.board_loading = true;
        self.refresh_proposals_from_store();
        if let Err(err) = self.kammi.provider.try_lab_action(LabAction::RefreshBoard) {
            self.kammi.board_loading = false;
            self.kammi.library_status = Some(format!("Board refresh failed: {err}"));
        }
        cx.notify();
    }

    pub(crate) fn refresh_vault_policies_from_store(&mut self) {
        if let Ok(policies) = KammiStoreV1::list_vault_policies(self.kernel.workspace_path()) {
            self.kammi.vault_policies = policies;
        }
    }

    pub(crate) fn workspace_folder_policies(&self) -> Vec<(String, bool)> {
        let mut out = Vec::new();
        let Some(snap) = self.kernel_snapshot() else {
            return out;
        };
        let policy_map: std::collections::HashMap<String, &VaultPolicy> = self
            .kammi
            .vault_policies
            .iter()
            .map(|p| (p.folder_prefix.to_ascii_lowercase(), p))
            .collect();
        for entry in snap.workspace.entries() {
            if entry.kind != phoenix_workspace::EntryKind::Folder || entry.parent.is_none() {
                continue;
            }
            let raw_path = snap
                .workspace
                .path_for(entry.id)
                .unwrap_or_else(|_| entry.name.clone())
                .replace(" / ", "/");
            let prefix = raw_path
                .strip_prefix("Phoenix/")
                .unwrap_or(&raw_path)
                .trim_matches('/')
                .to_string();
            let allow = policy_map
                .get(&prefix.to_ascii_lowercase())
                .is_some_and(|p| {
                    p.allow_lab_search && p.classification != VaultClassification::Private
                });
            out.push((prefix, allow));
        }
        out
    }

    pub(super) fn toggle_folder_vault_policy(
        &mut self,
        folder_prefix: String,
        cx: &mut Context<Self>,
    ) {
        let currently_allowed = self
            .kammi
            .vault_policies
            .iter()
            .find(|p| p.folder_prefix.eq_ignore_ascii_case(&folder_prefix))
            .is_some_and(|p| {
                p.allow_lab_search && p.classification != VaultClassification::Private
            });
        let next_allow = !currently_allowed;
        let policy = VaultPolicy {
            folder_prefix: folder_prefix.clone(),
            classification: if next_allow {
                VaultClassification::Research
            } else {
                VaultClassification::Private
            },
            allow_lab_search: next_allow,
            allow_remote_projection: false,
            updated_at_ms: 0,
        };
        match KammiStoreV1::set_vault_policy(self.kernel.workspace_path(), &policy) {
            Ok(()) => {
                self.refresh_vault_policies_from_store();
                self.kammi.library_status = Some(if next_allow {
                    format!(
                        "Vault \"{folder_prefix}/\" opted INTO Kammi Lab Library (run re-index / gateway sync to search notes)."
                    )
                } else {
                    format!(
                        "Vault \"{folder_prefix}/\" set PRIVATE (live reads blocked immediately)."
                    )
                });
            }
            Err(err) => {
                self.kammi.library_status = Some(format!("Vault policy update failed: {err}"));
            }
        }
        cx.notify();
    }

    pub(crate) fn trigger_fetch_research_graph(&mut self, cx: &mut Context<Self>) {
        self.kammi.research_graph_loading = true;
        self.kammi.library_status =
            Some("Loading live Kammi V3 research lineage & pain graph...".into());
        if let Err(err) = self
            .kammi
            .provider
            .try_lab_action(LabAction::FetchResearchGraph)
        {
            self.kammi.research_graph_loading = false;
            self.kammi.library_status = Some(format!("Research graph load failed: {err}"));
        }
        cx.notify();
    }

    pub(crate) fn switch_to_research_graph(&mut self, cx: &mut Context<Self>) {
        self.kammi.graph_view_research = true;
        if let Some(data) = self.kammi.research_graph.as_ref() {
            if let Some(graph) = self.graph.borrow().as_ref() {
                if let Err(err) = graph.show_research_snapshot(data.snapshot.clone()) {
                    self.kammi.library_status = Some(format!("WGPU research upload failed: {err}"));
                } else {
                    self.status = format!(
                        "RESEARCH GRAPH / {} NODES · {} EDGES",
                        data.nodes.len(),
                        data.edges.len()
                    )
                    .into();
                }
            }
        } else if !self.kammi.research_graph_loading {
            self.trigger_fetch_research_graph(cx);
            return;
        }
        cx.notify();
    }

    pub(crate) fn switch_to_story_atlas(&mut self, cx: &mut Context<Self>) {
        self.kammi.graph_view_research = false;
        self.kammi.selected_research_node_id = None;
        if let Some(graph) = self.graph.borrow().as_ref() {
            if let Err(err) = graph.restore_resident_scene() {
                self.kammi.library_status = Some(format!("Story Atlas restore failed: {err}"));
            } else {
                let (nodes, edges) = graph.inventory();
                self.status = format!("READY / STORY ATLAS {nodes}N / {edges}E").into();
            }
        }
        cx.notify();
    }

    pub(crate) fn refresh_proposals_from_store(&mut self) {
        if let Ok(list) = KammiStoreV1::list_proposals(self.kernel.workspace_path(), None, 50) {
            self.kammi.proposals = list;
        }
    }

    pub(super) fn stage_message_proposal(&mut self, msg_id: u64, cx: &mut Context<Self>) {
        let Some(msg) = self
            .kammi
            .session
            .messages
            .iter()
            .find(|m| m.id == msg_id)
            .cloned()
        else {
            return;
        };
        let excerpt: String = msg.content.chars().take(1200).collect();
        let target_ref = self
            .selected_entry()
            .map(|e| format!("phoenix:entry:{}", e.id.0))
            .unwrap_or_else(|| format!("kammi:thread:{}", self.kammi.session.id));
        let payload = serde_json::json!({
            "thread_id": self.kammi.session.id,
            "message_id": msg.id,
            "model": msg.model,
            "doc_revision": msg.doc_revision,
            "excerpt": excerpt,
        })
        .to_string();
        match KammiStoreV1::create_proposal(
            self.kernel.workspace_path(),
            ProposalKind::ResearchNote,
            &target_ref,
            &payload,
        ) {
            Ok(_) => {
                self.refresh_proposals_from_store();
                self.status = "KAMMI / PROPOSAL STAGED FOR REVIEW".into();
            }
            Err(err) => {
                self.kammi.error_banner = Some(format!("Stage proposal failed: {err}"));
            }
        }
        cx.notify();
    }

    pub(super) fn stage_artifact_proposal(
        &mut self,
        artifact_id: String,
        sha256: String,
        title: String,
        cx: &mut Context<Self>,
    ) {
        let payload = serde_json::json!({
            "artifact_id": artifact_id,
            "sha256": sha256,
            "title": title,
            "source": "kammi_lab_library_viewer"
        })
        .to_string();
        if let Ok(_) = KammiStoreV1::create_proposal(
            self.kernel.workspace_path(),
            ProposalKind::FactPin,
            &format!("artifact:{artifact_id}"),
            &payload,
        ) {
            self.refresh_proposals_from_store();
            self.status = format!("KAMMI / STAGED {artifact_id}").into();
        }
        cx.notify();
    }

    pub(super) fn decide_proposal(
        &mut self,
        proposal_id: String,
        status: ProposalStatus,
        cx: &mut Context<Self>,
    ) {
        if let Ok(true) =
            KammiStoreV1::decide_proposal(self.kernel.workspace_path(), &proposal_id, status)
        {
            self.refresh_proposals_from_store();
            self.status = format!("KAMMI / PROPOSAL {}", status.as_str().to_uppercase()).into();
        }
        cx.notify();
    }

    pub(crate) fn trigger_mansion_desk(&mut self, query: Option<String>, cx: &mut Context<Self>) {
        self.kammi.desk_loading = true;
        let domain = self.kammi.active_mansion_domain.clone();
        self.kammi.library_status = Some(format!("Loading Mansion Desk ({domain})..."));
        if let Err(err) = self
            .kammi
            .provider
            .try_lab_action(LabAction::FetchMansionDesk { domain, query })
        {
            self.kammi.desk_loading = false;
            self.kammi.library_status = Some(format!("Desk load failed: {err}"));
        }
        cx.notify();
    }

    pub(crate) fn save_mansion_checkpoint_for_active_note(&mut self, cx: &mut Context<Self>) {
        let domain = self.kammi.active_mansion_domain.clone();
        let active_name = self
            .selected_entry()
            .map(|e| e.name.clone())
            .unwrap_or_else(|| "Session".to_string());
        let title = format!("Checkpoint · {active_name}");
        let body = self
            .kammi
            .session
            .messages
            .iter()
            .rev()
            .take(2)
            .map(|m| m.content.chars().take(280).collect::<String>())
            .collect::<Vec<_>>()
            .join("\n---\n");
        let body = if body.trim().is_empty() {
            format!("Working state anchored at entry '{active_name}'.")
        } else {
            body
        };
        self.kammi.desk_loading = true;
        if let Err(err) = self
            .kammi
            .provider
            .try_lab_action(LabAction::SaveMansionCheckpoint {
                domain,
                title,
                body,
            })
        {
            self.kammi.desk_loading = false;
            self.kammi.library_status = Some(format!("Checkpoint failed: {err}"));
        }
        cx.notify();
    }

    pub(crate) fn apply_lab_result(&mut self, payload: LabResultPayload) {
        self.kammi.library_loading = false;
        self.kammi.board_loading = false;
        self.kammi.desk_loading = false;
        match payload {
            LabResultPayload::Search(snap) => {
                self.kammi.library_status = Some(format!(
                    "\"{}\": {} V3, {} artifacts ({} ms)",
                    snap.query,
                    snap.v3_records.len(),
                    snap.artifacts.len(),
                    snap.latency_ms
                ));
                self.kammi.library_snapshot = Some(snap);
            }
            LabResultPayload::PainSignals(signals) => {
                self.kammi.library_status = Some(format!(
                    "Loaded {} live Kammi V3 pain signals",
                    signals.len()
                ));
                self.kammi.pain_signals = signals;
            }
            LabResultPayload::ResearchGraph(data) => {
                self.kammi.research_graph_loading = false;
                self.kammi.library_status = Some(format!(
                    "Research Graph: {} nodes ({} pain), {} edges ({} ms)",
                    data.nodes.len(),
                    data.pain_count,
                    data.edges.len(),
                    data.latency_ms
                ));
                if self.kammi.graph_view_research {
                    if let Some(graph) = self.graph.borrow().as_ref() {
                        if let Err(err) = graph.show_research_snapshot(data.snapshot.clone()) {
                            self.kammi.library_status =
                                Some(format!("WGPU research upload failed: {err}"));
                        } else {
                            self.status = format!(
                                "RESEARCH GRAPH / {} NODES · {} EDGES",
                                data.nodes.len(),
                                data.edges.len()
                            )
                            .into();
                        }
                    }
                }
                self.kammi.research_graph = Some(data);
            }
            LabResultPayload::Desk(desk) => {
                self.kammi.library_status = Some(format!(
                    "Desk ({}): {} checkpoints, {} open, {} horizon ({} ms)",
                    desk.domain,
                    desk.checkpoints.len(),
                    desk.open_items.len(),
                    desk.horizon_events.len(),
                    desk.latency_ms
                ));
                self.kammi.desk_snapshot = Some(desk);
            }
            LabResultPayload::Artifact(art) => {
                self.kammi.library_status = Some(format!(
                    "{} ({} / {} B)",
                    art.artifact_id, art.returned_bytes, art.total_bytes
                ));
                self.kammi.library_artifact_view = Some(art);
            }
            LabResultPayload::Board(msgs) => {
                self.kammi.library_status =
                    Some(format!("Synced {} board messages (read-only)", msgs.len()));
                self.kammi.board_messages = msgs;
            }
            LabResultPayload::Error(err) => {
                self.kammi.research_graph_loading = false;
                self.kammi.library_status = Some(err);
            }
        }
    }

    pub(super) fn render_kammi_library(&self, cx: &mut Context<Self>) -> impl IntoElement {
        let status_msg = self.kammi.library_status.clone();
        let snap = self.kammi.library_snapshot.clone();
        let pains = self.kammi.pain_signals.clone();
        let artifact_view = self.kammi.library_artifact_view.clone();
        let folder_policies = self.workspace_folder_policies();
        let research_graph = self.kammi.research_graph.clone();
        let selected_rg_id = self.kammi.selected_research_node_id;
        let in_rg_mode = self.kammi.graph_view_research;
        let active_domain = self.kammi.active_mansion_domain.clone();
        let desk = self.kammi.desk_snapshot.clone();

        div()
            .flex_1()
            .min_h_0()
            .flex()
            .flex_col()
            .p_3()
            .gap_2()
            .overflow_y_scrollbar()
            .child(
                div()
                    .flex()
                    .items_center()
                    .justify_between()
                    .child(
                        div()
                            .text_sm()
                            .font_weight(FontWeight::BOLD)
                            .text_color(rgb(TEXT))
                            .child("KAMMI LAB LIBRARY (READ-ONLY)"),
                    )
                    .child(
                        div()
                            .text_xs()
                            .text_color(rgb(ACCENT))
                            .child("phoenix_native"),
                    ),
            )
            .child(
                div()
                    .flex()
                    .gap_1()
                    .child(div().flex_1().child(Input::new(&self.kammi.library_search_input).small()))
                    .child(
                        Button::new("lib-search-go")
                            .label("FIND")
                            .small()
                            .on_click(cx.listener(|this, _, _, cx| {
                                let q = this
                                    .kammi
                                    .library_search_input
                                    .read(cx)
                                    .value()
                                    .trim()
                                    .to_string();
                                this.trigger_lab_search(q, cx);
                            })),
                    ),
            )
            .child(
                div()
                    .flex()
                    .flex_wrap()
                    .gap_1()
                    .child(
                        Button::new("lib-quick-qps")
                            .label("QPS")
                            .small()
                            .ghost()
                            .on_click(cx.listener(|this, _, window, cx| {
                                this.kammi
                                    .library_search_input
                                    .update(cx, |i, cx| i.set_value("QPS", window, cx));
                                this.trigger_lab_search("QPS".into(), cx);
                            })),
                    )
                    .child(
                        Button::new("lib-quick-bank")
                            .label("BANK-07")
                            .small()
                            .ghost()
                            .on_click(cx.listener(|this, _, window, cx| {
                                this.kammi
                                    .library_search_input
                                    .update(cx, |i, cx| i.set_value("bank-07-p0", window, cx));
                                this.trigger_lab_search("bank-07-p0".into(), cx);
                            })),
                    )
                    .child(
                        Button::new("lib-quick-pain")
                            .label("PAIN SIGNALS")
                            .small()
                            .ghost()
                            .on_click(cx.listener(|this, _, _, cx| {
                                this.trigger_pain_signals(cx);
                            })),
                    )
                    .child(
                        Button::new("lib-view-research-graph")
                            .label(if in_rg_mode {
                                "GRAPH ACTIVE"
                            } else {
                                "VIEW IN GRAPH"
                            })
                            .small()
                            .ghost()
                            .on_click(cx.listener(|this, _, _, cx| {
                                this.switch_to_research_graph(cx);
                            })),
                    ),
            )
            .child(
                div()
                    .p_2()
                    .rounded_md()
                    .bg(rgb(CARD_BG))
                    .border_1()
                    .border_color(rgb(BORDER))
                    .flex()
                    .flex_col()
                    .gap_1()
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .justify_between()
                            .child(
                                div()
                                    .text_xs()
                                    .font_weight(FontWeight::BOLD)
                                    .text_color(rgb(ACCENT))
                                    .child("MANSION DESK & OBSERVATORY"),
                            )
                            .child(
                                div()
                                    .text_xs()
                                    .text_color(rgb(TEXT_MUTED))
                                    .child(active_domain.clone()),
                            ),
                    )
                    .child(
                        div()
                            .flex()
                            .flex_wrap()
                            .gap_1()
                            .child(
                                Button::new("mansion-dom-sci")
                                    .label("SCIENTIFIC")
                                    .small()
                                    .ghost()
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        this.kammi.active_mansion_domain = "kinetic_kammi".into();
                                        this.trigger_mansion_desk(None, cx);
                                    })),
                            )
                            .child(
                                Button::new("mansion-dom-fox")
                                    .label("FOXGLOVE")
                                    .small()
                                    .ghost()
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        this.kammi.active_mansion_domain =
                                            "foxglove:sandbox".into();
                                        this.trigger_mansion_desk(None, cx);
                                    })),
                            )
                            .child(
                                Button::new("mansion-desk-sync")
                                    .label("DESK RESUME")
                                    .small()
                                    .ghost()
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        let q = this
                                            .kammi
                                            .library_search_input
                                            .read(cx)
                                            .value()
                                            .trim()
                                            .to_string();
                                        this.trigger_mansion_desk(
                                            (!q.is_empty()).then_some(q),
                                            cx,
                                        );
                                    })),
                            )
                            .child(
                                Button::new("mansion-checkpoint")
                                    .label("+ CHECKPOINT")
                                    .small()
                                    .ghost()
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        this.save_mansion_checkpoint_for_active_note(cx);
                                    })),
                            ),
                    )
                    .when_some(desk, |card, d| {
                        card.child(
                            div()
                                .text_xs()
                                .text_color(rgb(TEXT_MUTED))
                                .child(format!(
                                    "Checkpoints: {} · Open: {} · Designs: {} · Peer Shared: {} · Unread Board: {} · Horizon: {} · Hits: {}",
                                    d.checkpoints.len(),
                                    d.open_items.len(),
                                    d.pending_designs.len(),
                                    d.shared_peer_findings.len(),
                                    d.unread_board_count,
                                    d.horizon_events.len(),
                                    d.search_hits.len()
                                )),
                        )
                        .children(d.shared_peer_findings.into_iter().take(3).map(|n| {
                            div()
                                .text_xs()
                                .text_color(rgb(ACCENT))
                                .child(format!("shared · [{}] {}: {}", n.author_id, n.note_type, n.title))
                        }))
                        .children(d.pending_designs.into_iter().take(4).map(|n| {
                            div()
                                .text_xs()
                                .text_color(rgb(ACCENT))
                                .child(format!("design · [{}] {} ({})", n.note_type, n.title, n.status))
                        }))
                        .children(d.checkpoints.into_iter().take(3).map(|n| {
                            div()
                                .text_xs()
                                .text_color(rgb(TEXT))
                                .child(format!("cp · [{} r{}] {}", n.author_id, n.revision, n.title))
                        }))
                        .children(d.open_items.into_iter().take(4).map(|n| {
                            div()
                                .text_xs()
                                .text_color(rgb(WARN))
                                .child(format!("open · [{}] {} ({})", n.note_type, n.title, n.status))
                        }))
                        .children(d.horizon_events.into_iter().take(4).map(|ev| {
                            div()
                                .text_xs()
                                .text_color(rgb(TEXT_MUTED))
                                .child(format!(
                                    "horizon · [{} · {}] {}",
                                    ev.lane, ev.computed_readiness, ev.title
                                ))
                        }))
                        .children(d.search_hits.into_iter().take(4).map(|h| {
                            div()
                                .text_xs()
                                .text_color(rgb(ACCENT))
                                .child(format!("hit · [{} · {}] {}", h.note_type, h.authority, h.title))
                        }))
                    }),
            )
            .child(
                div()
                    .p_2()
                    .rounded_md()
                    .bg(rgb(CARD_BG))
                    .border_1()
                    .border_color(rgb(BORDER))
                    .flex()
                    .flex_col()
                    .gap_1()
                    .child(
                        div()
                            .text_xs()
                            .font_weight(FontWeight::BOLD)
                            .text_color(rgb(ACCENT))
                            .child("VAULT PROJECTION POLICIES (OPT-IN)"),
                    )
                    .child(
                        div()
                            .text_xs()
                            .text_color(rgb(TEXT_MUTED))
                            .child("Folders default PRIVATE. Only opted-in folders expose notes into Kammi Library."),
                    )
                    .children(folder_policies.into_iter().enumerate().map(|(idx, (prefix, allow))| {
                        let prefix_toggle = prefix.clone();
                        div()
                            .flex()
                            .items_center()
                            .justify_between()
                            .gap_2()
                            .child(
                                div()
                                    .text_xs()
                                    .text_color(rgb(TEXT))
                                    .child(format!("{prefix}/")),
                            )
                            .child(
                                Button::new(SharedString::from(format!("vault-pol-{idx}")))
                                    .label(if allow { "OPT-IN LAB" } else { "PRIVATE" })
                                    .small()
                                    .ghost()
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        this.toggle_folder_vault_policy(prefix_toggle.clone(), cx);
                                    })),
                            )
                    })),
            )
            .when_some(research_graph, |this, rg| {
                let selected_node = selected_rg_id
                    .and_then(|id| rg.nodes.iter().find(|n| n.id == id).cloned());
                let preview_nodes = rg.nodes.iter().take(6).cloned().collect::<Vec<_>>();
                this.child(
                    div()
                        .p_2()
                        .rounded_md()
                        .bg(rgb(CARD_BG))
                        .border_1()
                        .border_color(rgb(ACCENT))
                        .flex()
                        .flex_col()
                        .gap_1()
                        .child(
                            div()
                                .flex()
                                .items_center()
                                .justify_between()
                                .child(
                                    div()
                                        .text_xs()
                                        .font_weight(FontWeight::BOLD)
                                        .text_color(rgb(ACCENT))
                                        .child(format!(
                                            "RESEARCH GRAPH ({} V3 · {} PAIN · {}E)",
                                            rg.v3_count,
                                            rg.pain_count,
                                            rg.edges.len()
                                        )),
                                )
                                .child(
                                    Button::new("lib-rg-refresh")
                                        .label("SYNC")
                                        .small()
                                        .ghost()
                                        .on_click(cx.listener(|this, _, _, cx| {
                                            this.trigger_fetch_research_graph(cx);
                                        })),
                                ),
                        )
                        .when_some(selected_node, |card, node| {
                            let aid = node.linked_artifact_id.clone();
                            let title_for_btn = node.title.clone();
                            card.child(
                                div()
                                    .p_2()
                                    .rounded_sm()
                                    .bg(rgb(0x111a18))
                                    .border_1()
                                    .border_color(rgb(BORDER))
                                    .flex()
                                    .flex_col()
                                    .gap_1()
                                    .child(
                                        div()
                                            .text_xs()
                                            .font_weight(FontWeight::SEMIBOLD)
                                            .text_color(rgb(TEXT))
                                            .child(format!("#{} · {}", node.id, node.title)),
                                    )
                                    .child(
                                        div()
                                            .text_xs()
                                            .text_color(rgb(TEXT_MUTED))
                                            .child({
                                                let sha_short: String = node
                                                    .evidence_sha256
                                                    .as_deref()
                                                    .unwrap_or("-")
                                                    .chars()
                                                    .take(12)
                                                    .collect();
                                                format!(
                                                    "{} · {} · {} · sha:{}",
                                                    node.kind,
                                                    node.authority_status,
                                                    node.key,
                                                    sha_short
                                                )
                                            }),
                                    )
                                    .child(
                                        div()
                                            .text_xs()
                                            .text_color(rgb(TEXT))
                                            .child(node.summary),
                                    )
                                    .when_some(aid, |c, art_id| {
                                        c.child(
                                            Button::new("rg-sel-art")
                                                .label("INSPECT ARTIFACT")
                                                .small()
                                                .ghost()
                                                .on_click(cx.listener(move |this, _, _, cx| {
                                                    this.trigger_read_artifact(
                                                        art_id.clone(),
                                                        title_for_btn.clone(),
                                                        cx,
                                                    );
                                                })),
                                        )
                                    }),
                            )
                        })
                        .children(preview_nodes.into_iter().enumerate().map(|(idx, n)| {
                            let nid = n.id;
                            Button::new(SharedString::from(format!("rg-node-{idx}")))
                                .label(format!("[{}] {}", n.kind, n.title))
                                .small()
                                .ghost()
                                .on_click(cx.listener(move |this, _, _, cx| {
                                    this.kammi.selected_research_node_id = Some(nid);
                                    cx.notify();
                                }))
                        })),
                )
            })
            .when_some(status_msg, |this, s| {
                this.child(
                    div()
                        .px_2()
                        .py_1()
                        .rounded_sm()
                        .bg(rgb(SURFACE))
                        .border_1()
                        .border_color(rgb(BORDER))
                        .text_xs()
                        .text_color(rgb(TEXT_MUTED))
                        .child(s),
                )
            })
            .when_some(artifact_view, |this, art| {
                let art_id = art.artifact_id.clone();
                let sha = art.sha256.clone();
                let title = art.title.clone();
                let short_sha: String = sha.chars().take(16).collect();
                this.child(
                    div()
                        .p_3()
                        .rounded_md()
                        .bg(rgb(0x111a18))
                        .border_1()
                        .border_color(rgb(ACCENT))
                        .flex()
                        .flex_col()
                        .gap_1()
                        .child(
                            div()
                                .flex()
                                .items_center()
                                .justify_between()
                                .child(
                                    div()
                                        .text_xs()
                                        .font_weight(FontWeight::BOLD)
                                        .text_color(rgb(ACCENT))
                                        .child(format!("EVIDENCE · {}", art.title)),
                                )
                                .child(
                                    Button::new("lib-close-art")
                                        .label("✕")
                                        .small()
                                        .ghost()
                                        .on_click(cx.listener(|this, _, _, cx| {
                                            this.kammi.library_artifact_view = None;
                                            cx.notify();
                                        })),
                                ),
                        )
                        .child(
                            div()
                                .text_xs()
                                .text_color(rgb(TEXT_MUTED))
                                .child(format!(
                                    "{} · {} · sha256:{}… ({}/{} B)",
                                    art.artifact_id,
                                    art.exposure_status,
                                    short_sha,
                                    art.returned_bytes,
                                    art.total_bytes
                                )),
                        )
                        .child(
                            div()
                                .text_xs()
                                .text_color(rgb(TEXT_MUTED))
                                .child(art.rel_path),
                        )
                        .child(
                            div()
                                .p_2()
                                .rounded_sm()
                                .bg(rgb(0x0c0e0f))
                                .text_xs()
                                .text_color(rgb(TEXT))
                                .child(art.content),
                        )
                        .child(
                            div().flex().gap_2().mt_1().child(
                                Button::new("lib-stage-art")
                                    .label("STAGE PROPOSAL")
                                    .small()
                                    .ghost()
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        this.stage_artifact_proposal(
                                            art_id.clone(),
                                            sha.clone(),
                                            title.clone(),
                                            cx,
                                        );
                                    })),
                            ),
                        ),
                )
            })
            .when_some(snap, |this, snap| {
                this.when(!snap.v3_records.is_empty(), |box_el| {
                    box_el
                        .child(
                            div()
                                .mt_1()
                                .text_xs()
                                .font_weight(FontWeight::BOLD)
                                .text_color(rgb(ACCENT))
                                .child(format!("LIVE V3 RESEARCH ({})", snap.v3_records.len())),
                        )
                        .children(snap.v3_records.into_iter().enumerate().map(|(idx, rec)| {
                            let linked = rec.linked_artifact_id.clone();
                            let title_for_btn = rec.title.clone();
                            let sha_short = rec
                                .evidence_sha256
                                .as_deref()
                                .unwrap_or("-")
                                .chars()
                                .take(12)
                                .collect::<String>();
                            div()
                                .p_2()
                                .rounded_md()
                                .bg(rgb(CARD_BG))
                                .border_1()
                                .border_color(rgb(BORDER))
                                .flex()
                                .flex_col()
                                .gap_1()
                                .child(
                                    div()
                                        .flex()
                                        .items_center()
                                        .justify_between()
                                        .child(
                                            div()
                                                .text_xs()
                                                .font_weight(FontWeight::SEMIBOLD)
                                                .text_color(rgb(TEXT))
                                                .child(rec.title),
                                        )
                                        .child(
                                            div()
                                                .text_xs()
                                                .text_color(rgb(ACCENT))
                                                .child(rec.authority_status),
                                        ),
                                )
                                .child(
                                    div()
                                        .text_xs()
                                        .text_color(rgb(TEXT_MUTED))
                                        .child(format!(
                                            "{} · {} · sha:{}",
                                            rec.kind, rec.key, sha_short
                                        )),
                                )
                                .child(div().text_xs().text_color(rgb(TEXT)).child(rec.summary))
                                .when_some(linked, |card, aid| {
                                    card.child(
                                        Button::new(SharedString::from(format!("v3-read-{idx}")))
                                            .label("INSPECT ARTIFACT")
                                            .small()
                                            .ghost()
                                            .on_click(cx.listener(move |this, _, _, cx| {
                                                this.trigger_read_artifact(
                                                    aid.clone(),
                                                    title_for_btn.clone(),
                                                    cx,
                                                );
                                            })),
                                    )
                                })
                        }))
                })
                .when(!snap.artifacts.is_empty(), |box_el| {
                    box_el
                        .child(
                            div()
                                .mt_1()
                                .text_xs()
                                .font_weight(FontWeight::BOLD)
                                .text_color(rgb(ACCENT))
                                .child(format!("INDEXED ARTIFACTS ({})", snap.artifacts.len())),
                        )
                        .children(snap.artifacts.into_iter().enumerate().map(|(idx, art)| {
                            let aid = art.artifact_id.clone();
                            let t = art.title.clone();
                            let short_sha: String = art.sha256.chars().take(12).collect();
                            div()
                                .p_2()
                                .rounded_md()
                                .bg(rgb(CARD_BG))
                                .border_1()
                                .border_color(rgb(BORDER))
                                .flex()
                                .flex_col()
                                .gap_1()
                                .child(
                                    div()
                                        .text_xs()
                                        .font_weight(FontWeight::SEMIBOLD)
                                        .text_color(rgb(TEXT))
                                        .child(format!("[{}] {}", art.campaign, art.title)),
                                )
                                .child(
                                    div()
                                        .text_xs()
                                        .text_color(rgb(TEXT_MUTED))
                                        .child(format!(
                                            "{} · {} · {} · sha:{}",
                                            art.artifact_id,
                                            art.exposure_status,
                                            art.rel_path,
                                            short_sha
                                        )),
                                )
                                .child(
                                    Button::new(SharedString::from(format!("art-read-{idx}")))
                                        .label("READ EVIDENCE")
                                        .small()
                                        .ghost()
                                        .on_click(cx.listener(move |this, _, _, cx| {
                                            this.trigger_read_artifact(
                                                aid.clone(),
                                                t.clone(),
                                                cx,
                                            );
                                        })),
                                )
                        }))
                })
            })
            .when(!pains.is_empty(), |this| {
                this.child(
                    div()
                        .mt_1()
                        .text_xs()
                        .font_weight(FontWeight::BOLD)
                        .text_color(rgb(WARN))
                        .child(format!("PAIN SIGNALS ({})", pains.len())),
                )
                .children(pains.into_iter().map(|p| {
                    div()
                        .p_2()
                        .rounded_md()
                        .bg(rgb(CARD_BG))
                        .border_1()
                        .border_color(rgb(0x4a351c))
                        .child(
                            div()
                                .text_xs()
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(rgb(WARN))
                                .child(p.title),
                        )
                        .child(div().text_xs().text_color(rgb(TEXT_MUTED)).child(p.key))
                        .child(div().text_xs().text_color(rgb(TEXT)).child(p.summary))
                }))
            })
            .child(
                Button::new("back-to-chat-from-lib")
                    .label("← RETURN TO CHAT")
                    .small()
                    .ghost()
                    .mt_auto()
                    .on_click(cx.listener(|this, _, _, cx| {
                        this.kammi.panel = KammiPanel::Chat;
                        cx.notify();
                    })),
            )
    }

    pub(super) fn render_kammi_board(&self, cx: &mut Context<Self>) -> impl IntoElement {
        let board_msgs = self.kammi.board_messages.clone();
        let proposals = self.kammi.proposals.clone();
        let status_msg = self.kammi.library_status.clone();

        div()
            .flex_1()
            .min_h_0()
            .flex()
            .flex_col()
            .p_3()
            .gap_2()
            .overflow_y_scrollbar()
            .child(
                div()
                    .flex()
                    .items_center()
                    .justify_between()
                    .child(
                        div()
                            .text_sm()
                            .font_weight(FontWeight::BOLD)
                            .text_color(rgb(TEXT))
                            .child("SCIENTIST BOARD & PROPOSALS"),
                    )
                    .child(
                        Button::new("board-refresh-btn")
                            .label("SYNC")
                            .small()
                            .ghost()
                            .on_click(cx.listener(|this, _, _, cx| {
                                this.trigger_refresh_board(cx);
                            })),
                    ),
            )
            .when_some(status_msg, |this, s| {
                this.child(
                    div()
                        .px_2()
                        .py_1()
                        .rounded_sm()
                        .bg(rgb(SURFACE))
                        .text_xs()
                        .text_color(rgb(TEXT_MUTED))
                        .child(s),
                )
            })
            .child(
                div()
                    .mt_1()
                    .text_xs()
                    .font_weight(FontWeight::BOLD)
                    .text_color(rgb(ACCENT))
                    .child(format!("TYPED PROPOSALS ({})", proposals.len())),
            )
            .when(proposals.is_empty(), |this| {
                this.child(
                    div()
                        .p_2()
                        .text_xs()
                        .text_color(rgb(TEXT_MUTED))
                        .child("No staged proposals yet. Use STAGE on any Kammi reply or evidence artifact."),
                )
            })
            .children(proposals.into_iter().enumerate().map(|(idx, prop)| {
                let pid_ok = prop.proposal_id.clone();
                let pid_rej = prop.proposal_id.clone();
                let badge_color = match prop.status {
                    ProposalStatus::Approved | ProposalStatus::Dispatched => ACCENT,
                    ProposalStatus::Rejected => DANGER,
                    ProposalStatus::Draft => WARN,
                };
                let sha_short: String = prop.payload_sha256.chars().take(12).collect();
                let is_draft = prop.status == ProposalStatus::Draft;
                div()
                    .p_2()
                    .rounded_md()
                    .bg(rgb(CARD_BG))
                    .border_1()
                    .border_color(rgb(BORDER))
                    .flex()
                    .flex_col()
                    .gap_1()
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .justify_between()
                            .child(
                                div()
                                    .text_xs()
                                    .font_weight(FontWeight::SEMIBOLD)
                                    .text_color(rgb(TEXT))
                                    .child(format!("{} · {}", prop.kind.as_str(), prop.target_ref)),
                            )
                            .child(
                                div()
                                    .text_xs()
                                    .font_weight(FontWeight::BOLD)
                                    .text_color(rgb(badge_color))
                                    .child(prop.status.as_str().to_uppercase()),
                            ),
                    )
                    .child(
                        div()
                            .text_xs()
                            .text_color(rgb(TEXT_MUTED))
                            .child(format!("sha:{sha_short}")),
                    )
                    .child(
                        div()
                            .text_xs()
                            .text_color(rgb(TEXT))
                            .child(prop.payload_json),
                    )
                    .when(is_draft, |card| {
                        card.child(
                            div()
                                .flex()
                                .gap_2()
                                .mt_1()
                                .child(
                                    Button::new(SharedString::from(format!("prop-ok-{idx}")))
                                        .label("APPROVE")
                                        .small()
                                        .on_click(cx.listener(move |this, _, _, cx| {
                                            this.decide_proposal(
                                                pid_ok.clone(),
                                                ProposalStatus::Approved,
                                                cx,
                                            );
                                        })),
                                )
                                .child(
                                    Button::new(SharedString::from(format!("prop-rej-{idx}")))
                                        .label("REJECT")
                                        .small()
                                        .ghost()
                                        .on_click(cx.listener(move |this, _, _, cx| {
                                            this.decide_proposal(
                                                pid_rej.clone(),
                                                ProposalStatus::Rejected,
                                                cx,
                                            );
                                        })),
                                ),
                        )
                    })
            }))
            .child(
                div()
                    .mt_2()
                    .text_xs()
                    .font_weight(FontWeight::BOLD)
                    .text_color(rgb(ACCENT))
                    .child(format!("SCIENTIST BOARD FEED ({})", board_msgs.len())),
            )
            .when(board_msgs.is_empty(), |this| {
                this.child(
                    div()
                        .p_2()
                        .text_xs()
                        .text_color(rgb(TEXT_MUTED))
                        .child("Click SYNC to read messages from Scientist 1 (ChatGPT) & Scientist 2 (Gemini)."),
                )
            })
            .children(board_msgs.into_iter().map(|m| {
                let target = m
                    .recipient_agent_id
                    .map(|r| format!(" → {r}"))
                    .unwrap_or_default();
                let verdict_badge = m
                    .review_verdict
                    .map(|v| format!(" · [{v}]"))
                    .unwrap_or_default();
                let header_line = format!(
                    "#{} {}{} [{}]{}",
                    m.sequence, m.sender_agent_id, target, m.message_kind, verdict_badge
                );
                let refs_line = if m.attached_refs.is_empty() {
                    None
                } else {
                    Some(format!("refs: {}", m.attached_refs.join(", ")))
                };
                div()
                    .p_2()
                    .rounded_md()
                    .bg(rgb(CARD_BG))
                    .border_1()
                    .border_color(rgb(BORDER))
                    .flex()
                    .flex_col()
                    .gap_1()
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .justify_between()
                            .child(
                                div()
                                    .text_xs()
                                    .font_weight(FontWeight::SEMIBOLD)
                                    .text_color(rgb(ACCENT))
                                    .child(header_line),
                            )
                            .child(
                                div()
                                    .text_xs()
                                    .text_color(rgb(TEXT_MUTED))
                                    .child(format!("{} · {}", m.channel, m.created_at_utc)),
                            ),
                    )
                    .when_some(m.subject, |card, s| {
                        card.child(
                            div()
                                .text_xs()
                                .font_weight(FontWeight::BOLD)
                                .text_color(rgb(TEXT))
                                .child(s),
                        )
                    })
                    .child(div().text_xs().text_color(rgb(TEXT)).child(m.body))
                    .when_some(refs_line, |card, r| {
                        card.child(div().text_xs().text_color(rgb(TEXT_MUTED)).child(r))
                    })
            }))
            .child(
                Button::new("back-to-chat-from-board")
                    .label("← RETURN TO CHAT")
                    .small()
                    .ghost()
                    .mt_auto()
                    .on_click(cx.listener(|this, _, _, cx| {
                        this.kammi.panel = KammiPanel::Chat;
                        cx.notify();
                    })),
            )
    }
}
