use std::collections::HashMap;
use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::net::TcpStream;
use std::path::PathBuf;
use std::process::Command;
use std::sync::Arc;
use std::time::Duration;

use gpui::{Context, FontWeight, IntoElement, SharedString, Window, div, prelude::*, px, rgb};
use gpui_component::button::{Button, ButtonVariants};
use gpui_component::input::Input;
use gpui_component::input::InputState;
use gpui_component::scroll::ScrollableElement;
use gpui_component::{Disableable, Sizable};
use graph_model::{EdgeId, EdgeVisual, GraphRevision, GraphSnapshot, NodeId, NodeVisual};
use phoenix_scene_archive::PositionRecord;
use phoenix_scene_contract::Manifold;
use serde_json::{Value, json};

use super::kammi::RightSidebarPage;
use super::view::{SHELL_HEADER_HEIGHT, sidebar_surface, tree_row};
use super::{BORDER, CANVAS, PhoenixShell, SURFACE, TEXT, TEXT_MUTED};

const ACCENT: u32 = 0x57e2bb;
const GOLD: u32 = 0xe6a45e;
const CYAN: u32 = 0x66c2ff;
const TREE_PAGE_SIZE: usize = 40;
const SOURCE_CHUNK_LINES: usize = 300;
const SOURCE_CHUNK_BYTES: usize = 32_768;

#[derive(Clone, Debug)]
pub(super) struct FoundrySourceLocation {
    pub repository: String,
    pub worktree: String,
    pub revision: String,
    pub path: String,
    pub symbol: Option<String>,
    pub highlight_line: Option<usize>,
    pub compact_ref: String,
    pub start_line: usize,
    pub end_line: usize,
    pub total_lines: usize,
    pub start_byte: usize,
    pub end_byte: usize,
    pub total_bytes: usize,
    pub line_ending_style: String,
    pub truncated: bool,
    pub next_cursor: Option<String>,
    pub lines: Vec<String>,
}

#[derive(Clone, Debug)]
pub(super) struct FoundryGraphProjectionView {
    pub raw_nodes: Vec<Value>,
    pub raw_edges: Vec<Value>,
    pub snapshot: GraphSnapshot,
    pub manifold_positions: Arc<[Vec<PositionRecord>; 6]>,
}

pub(super) struct FoundryState {
    pub open: bool,
    pub graph_mode: bool,
    pub endpoint_path: PathBuf,
    pub host_bin_path: PathBuf,
    pub search_input: gpui::Entity<InputState>,
    pub find_in_file_input: gpui::Entity<InputState>,
    pub jump_line_input: gpui::Entity<InputState>,
    pub status: String,
    pub maintenance_state: String,
    pub paused: bool,
    pub loading: bool,
    pub selected_repo: Option<String>,
    pub language_filter: Option<String>,
    pub repos: Vec<Value>,
    pub tree_rows: Vec<Value>,
    pub tree_offset: usize,
    pub tree_total: usize,
    pub tree_has_more: bool,
    pub search_hits: Vec<Value>,
    pub saved_investigations: Vec<(&'static str, &'static str)>,
    pub active_source: Option<FoundrySourceLocation>,
    pub nav_back: Vec<FoundrySourceLocation>,
    pub nav_forward: Vec<FoundrySourceLocation>,
    pub inspector_data: Option<Value>,
    pub graph_projection: Option<FoundryGraphProjectionView>,
    // Stage 11-05 monotonic request IDs rejecting out-of-order stale async replies
    pub catalog_req_id: u64,
    pub search_req_id: u64,
    pub source_req_id: u64,
    pub graph_req_id: u64,
}

impl FoundryState {
    pub(super) fn new(window: &mut Window, cx: &mut Context<PhoenixShell>) -> Self {
        let search_input = cx.new(|cx| {
            InputState::new(window, cx).placeholder("Search implementations, symbols, or concepts...")
        });
        let find_in_file_input = cx.new(|cx| {
            InputState::new(window, cx).placeholder("Find within active chunk...")
        });
        let jump_line_input = cx.new(|cx| {
            InputState::new(window, cx).placeholder("Jump to line #...")
        });
        let endpoint_path = std::env::var_os("FOUNDRY_FDR11_ENDPOINT")
            .or_else(|| std::env::var_os("FOUNDRY_FDR10_ENDPOINT"))
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from(r"C:\foundry-fdr11-v02-state\foundry-endpoint.json"));
        let host_bin_path = std::env::var_os("FOUNDRY_FDR11_HOST_BIN")
            .or_else(|| std::env::var_os("FOUNDRY_FDR10_HOST_BIN"))
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from(r"C:\foundry-fdr11-v02-target\release\foundry-host-v11.exe"));

        Self {
            open: false,
            graph_mode: false,
            endpoint_path,
            host_bin_path,
            search_input,
            find_in_file_input,
            jump_line_input,
            status: "Foundry v11 idle · click Discover or Search to query shared authority.".into(),
            maintenance_state: "current".into(),
            paused: false,
            loading: false,
            selected_repo: None,
            language_filter: None,
            repos: Vec::new(),
            tree_rows: Vec::new(),
            tree_offset: 0,
            tree_total: 0,
            tree_has_more: false,
            search_hits: Vec::new(),
            saved_investigations: vec![
                ("Pharos CSR adjacency", "call_graph_csr"),
                ("Chrysalis lookup", "ChrysalisV11"),
                ("GENESIS BM25F", "GenesisV11"),
                ("First Breath 768 Jina", "FirstBreathV11"),
                ("Foundry runtime", "FoundryRuntimeV11"),
                ("Syntax-aware diff", "compute_syntax_aware_diff"),
                ("Grounded archaeology", "GroundedArchaeologyIndex"),
            ],
            active_source: None,
            nav_back: Vec::new(),
            nav_forward: Vec::new(),
            inspector_data: None,
            graph_projection: None,
            catalog_req_id: 0,
            search_req_id: 0,
            source_req_id: 0,
            graph_req_id: 0,
        }
    }
}

/// Computes `(next_offset, total_pages, current_page)` safely for file explorer pagination past 40 files.
pub(super) fn compute_page_bounds(offset: usize, total: usize, page_size: usize) -> (usize, usize) {
    let ps = page_size.max(1);
    let total_pages = if total == 0 { 1 } else { (total + ps - 1) / ps };
    let current_page = (offset / ps) + 1;
    (current_page.min(total_pages), total_pages)
}

/// Monotonic stale-reply check: returns true only if `reply_id` matches the latest dispatched request.
#[inline]
pub(super) fn is_fresh_request(latest_id: u64, reply_id: u64) -> bool {
    latest_id == reply_id
}

/// Synchronous RPC helper run on background executor threads talking to the SINGLE shared `foundry-host-v11`.
/// Authenticates its loopback transport using the owner-session token in `<tokens_dir>/desktop-owner.token`.
pub(super) fn call_shared_foundry_sync(
    endpoint_path: &PathBuf,
    host_bin_path: &PathBuf,
    tool: &str,
    arguments: Value,
) -> Result<Value, String> {
    if endpoint_path.exists() {
        let ep_txt = fs::read_to_string(endpoint_path).map_err(|e| e.to_string())?;
        if let Ok(ep_val) = serde_json::from_str::<Value>(&ep_txt) {
            let addr_opt = if let (Some(h), Some(p)) =
                (ep_val["host"].as_str(), ep_val["port"].as_u64())
            {
                Some(format!("{h}:{p}"))
            } else {
                ep_val["addr"].as_str().map(str::to_owned)
            };
            if let Some(addr) = addr_opt {
                if let Ok(mut stream) = TcpStream::connect(&addr) {
                    let _ = stream.set_nodelay(true);
                    let _ = stream.set_read_timeout(Some(Duration::from_secs(15)));

                    let tok_path = std::env::var_os("FOUNDRY_FDR11_TOKEN_FILE")
                        .map(PathBuf::from)
                        .unwrap_or_else(|| {
                            ep_val["tokens_dir"]
                                .as_str()
                                .map(PathBuf::from)
                                .unwrap_or_else(|| {
                                    endpoint_path
                                        .parent()
                                        .unwrap_or_else(|| std::path::Path::new("."))
                                        .join("tokens")
                                })
                                .join("desktop-owner.token")
                        });
                    let token = fs::read_to_string(&tok_path)
                        .map(|s| s.trim().to_owned())
                        .unwrap_or_default();

                    let payload = json!({
                        "auth_token": token,
                        "tool": tool,
                        "args": arguments,
                    });
                    let line = format!(
                        "{}\n",
                        serde_json::to_string(&payload).map_err(|e| e.to_string())?
                    );
                    stream.write_all(line.as_bytes()).map_err(|e| e.to_string())?;
                    stream.flush().map_err(|e| e.to_string())?;
                    let mut reader = BufReader::new(stream);
                    let mut reply_line = String::new();
                    reader.read_line(&mut reply_line).map_err(|e| e.to_string())?;
                    let rep: Value =
                        serde_json::from_str(&reply_line).map_err(|e| e.to_string())?;
                    if rep["ok"].as_bool() == Some(false) {
                        return Err(rep["error"]
                            .as_str()
                            .unwrap_or("Foundry v11 call rejected")
                            .to_owned());
                    }
                    return Ok(rep);
                }
            }
        }
    }

    if host_bin_path.exists() {
        let mut child = Command::new(host_bin_path)
            .args(["--stdio", "--bind-principal", "desktop-owner"])
            .stdin(std::process::Stdio::piped())
            .stdout(std::process::Stdio::piped())
            .spawn()
            .map_err(|e| format!("spawn foundry-host-v11: {e}"))?;
        let payload = json!({
            "tool": tool,
            "args": arguments,
        });
        if let Some(mut stdin) = child.stdin.take() {
            let _ = writeln!(stdin, "{}", serde_json::to_string(&payload).unwrap_or_default());
        }
        let out = child.wait_with_output().map_err(|e| e.to_string())?;
        let line = String::from_utf8_lossy(&out.stdout);
        let rep: Value =
            serde_json::from_str(line.trim()).map_err(|e| format!("decode stdio reply: {e}"))?;
        if rep["ok"].as_bool() == Some(false) {
            return Err(rep["error"]
                .as_str()
                .unwrap_or("Foundry v11 call rejected")
                .to_owned());
        }
        return Ok(rep);
    }

    Err(format!(
        "Shared foundry-host-v11 unavailable (checked {} and {})",
        endpoint_path.display(),
        host_bin_path.display()
    ))
}

/// Converts a bounded Foundry v11 CSR graph projection into a 6-manifold `GraphSnapshot` for R11 WGPU V2 renderer.
pub(super) fn build_foundry_wgpu_snapshot(proj: &Value) -> FoundryGraphProjectionView {
    let raw_edges = proj["edges"].as_array().cloned().unwrap_or_default();
    let mut node_key_to_slot: HashMap<String, usize> = HashMap::new();
    let mut raw_nodes: Vec<Value> = Vec::new();

    for re in &raw_edges {
        let sk = format!(
            "{}::{}::{}",
            re["src_repo"].as_str().unwrap_or(""),
            re["src_file"].as_str().unwrap_or(""),
            re["src_qualified"].as_str().unwrap_or("?")
        );
        if !node_key_to_slot.contains_key(&sk) {
            let idx = raw_nodes.len();
            node_key_to_slot.insert(sk, idx);
            raw_nodes.push(json!({
                "name": re["src_name"].as_str().unwrap_or("?"),
                "qualified_name": re["src_qualified"].as_str().unwrap_or("?"),
                "repository": re["src_repo"].as_str().unwrap_or("clean-rust"),
                "path": re["src_file"].as_str().unwrap_or(""),
                "is_virtual": re["src_file"].as_str().unwrap_or("") == "<virtual>",
            }));
        }
        let dk = format!(
            "{}::{}::{}",
            re["dst_repo"].as_str().unwrap_or(""),
            re["dst_file"].as_str().unwrap_or(""),
            re["dst_qualified"].as_str().unwrap_or("?")
        );
        if !node_key_to_slot.contains_key(&dk) {
            let idx = raw_nodes.len();
            node_key_to_slot.insert(dk, idx);
            raw_nodes.push(json!({
                "name": re["dst_name"].as_str().unwrap_or("?"),
                "qualified_name": re["dst_qualified"].as_str().unwrap_or("?"),
                "repository": re["dst_repo"].as_str().unwrap_or("clean-rust"),
                "path": re["dst_file"].as_str().unwrap_or(""),
                "is_virtual": re["dst_file"].as_str().unwrap_or("") == "<virtual>",
            }));
        }
    }

    let n = raw_nodes.len().max(1);
    let mut visual_nodes = Vec::with_capacity(raw_nodes.len());
    let mut manifolds: [Vec<PositionRecord>; 6] = Default::default();

    for (slot, rn) in raw_nodes.iter().enumerate() {
        let nid = NodeId((slot as u64) + 1);
        let angle = (slot as f32) / (n as f32) * std::f32::consts::TAU;
        let rad = if slot == 0 {
            0.0
        } else {
            24.0 + ((slot % 4) as f32) * 14.0
        };
        let z = ((slot % 5) as f32 - 2.0) * 8.0;
        let pos = [rad * angle.cos(), rad * angle.sin(), z];

        let is_virt = rn["is_virtual"].as_bool().unwrap_or(false);
        let color = if slot == 0 {
            [0.34, 0.89, 0.73, 1.0]
        } else if is_virt {
            [0.73, 0.56, 1.0, 1.0]
        } else {
            [0.40, 0.76, 1.0, 1.0]
        };

        visual_nodes.push(NodeVisual {
            id: nid,
            position: pos,
            radius: if slot == 0 { 1.8 } else { 1.2 },
            color,
            kind: 1,
            flags: 0,
        });
        for m in 0..6usize {
            let scale = 1.0 + (m as f32) * 0.15;
            manifolds[m].push(PositionRecord {
                position: [pos[0] * scale, pos[1] * scale, pos[2] + (m as f32) * 2.0],
            });
        }
    }

    let mut visual_edges = Vec::with_capacity(raw_edges.len());
    for (ei, re) in raw_edges.iter().enumerate() {
        let sk = format!(
            "{}::{}::{}",
            re["src_repo"].as_str().unwrap_or(""),
            re["src_file"].as_str().unwrap_or(""),
            re["src_qualified"].as_str().unwrap_or("?")
        );
        let dk = format!(
            "{}::{}::{}",
            re["dst_repo"].as_str().unwrap_or(""),
            re["dst_file"].as_str().unwrap_or(""),
            re["dst_qualified"].as_str().unwrap_or("?")
        );
        let (Some(&s_slot), Some(&t_slot)) = (node_key_to_slot.get(&sk), node_key_to_slot.get(&dk))
        else {
            continue;
        };
        let status = re["resolution"].as_str().unwrap_or("unresolved");
        let color = match status {
            "structurally_resolved" => [0.34, 0.89, 0.73, 0.95],
            "candidate" => [0.90, 0.64, 0.37, 0.90],
            "syntax_observed" => [0.40, 0.76, 1.0, 0.85],
            _ => [0.73, 0.56, 1.0, 0.75],
        };
        visual_edges.push(EdgeVisual {
            id: EdgeId((ei as u64) + 1),
            source: NodeId((s_slot as u64) + 1),
            target: NodeId((t_slot as u64) + 1),
            width: 1.5,
            color,
            kind: 1,
            flags: 0,
        });
    }

    FoundryGraphProjectionView {
        raw_nodes,
        raw_edges,
        snapshot: GraphSnapshot::new(GraphRevision(1), visual_nodes, visual_edges),
        manifold_positions: Arc::new(manifolds),
    }
}

impl PhoenixShell {
    pub(super) fn open_foundry_sidebar(&mut self, cx: &mut Context<Self>) {
        self.left_open = true;
        self.hall.open = false;
        self.search.open = false;
        self.foundry.open = true;
        if self.foundry.repos.is_empty() && !self.foundry.loading {
            self.refresh_foundry_catalog(cx);
        } else {
            cx.notify();
        }
    }

    pub(super) fn close_foundry_modes(&mut self) {
        self.foundry.open = false;
        self.foundry.active_source = None;
        self.foundry.graph_mode = false;
    }

    pub(super) fn refresh_foundry_catalog(&mut self, cx: &mut Context<Self>) {
        self.foundry.catalog_req_id = self.foundry.catalog_req_id.wrapping_add(1);
        let req_id = self.foundry.catalog_req_id;

        let ep = self.foundry.endpoint_path.clone();
        let bin = self.foundry.host_bin_path.clone();
        let repo_filter = self.foundry.selected_repo.clone().unwrap_or_default();
        let offset = self.foundry.tree_offset;
        self.foundry.loading = true;
        self.foundry.status = "Connecting to shared Foundry v11 authority...".into();
        cx.notify();

        let bg = cx.background_executor().clone();
        cx.spawn(async move |shell, async_cx| {
            let res = bg
                .spawn(async move {
                    let disc = call_shared_foundry_sync(
                        &ep,
                        &bin,
                        "codebase_discover",
                        json!({"max_bytes": 16384}),
                    )?;
                    let stat = call_shared_foundry_sync(&ep, &bin, "codebase_status", json!({}))?;
                    let tree = call_shared_foundry_sync(
                        &ep,
                        &bin,
                        "foundry_browse_tree",
                        json!({"repository": repo_filter, "offset": offset, "limit": TREE_PAGE_SIZE}),
                    )?;
                    Ok::<_, String>((disc, stat, tree))
                })
                .await;
            let _ = shell.update(async_cx, |this, cx| {
                if !is_fresh_request(this.foundry.catalog_req_id, req_id) {
                    return;
                }
                this.foundry.loading = false;
                match res {
                    Ok((disc, stat, tree)) => {
                        this.foundry.repos =
                            disc["repositories"].as_array().cloned().unwrap_or_default();
                        let paused = stat["watcher_paused"].as_bool().unwrap_or(false);
                        let degraded = stat["semantic"]["degraded_semantic_coverage"]
                            .as_bool()
                            .unwrap_or(false);
                        this.foundry.paused = paused;
                        this.foundry.maintenance_state = if paused {
                            "paused".into()
                        } else if degraded {
                            "degraded".into()
                        } else {
                            "current".into()
                        };
                        this.foundry.tree_rows =
                            tree["files"].as_array().cloned().unwrap_or_default();
                        this.foundry.tree_total =
                            tree["total_files"].as_u64().unwrap_or(0) as usize;
                        this.foundry.tree_has_more =
                            tree["has_more"].as_bool().unwrap_or(false);
                        let (cur_p, tot_p) = compute_page_bounds(
                            this.foundry.tree_offset,
                            this.foundry.tree_total,
                            TREE_PAGE_SIZE,
                        );
                        let sem_label = stat["semantic"]["backend_label"]
                            .as_str()
                            .unwrap_or("unknown");
                        this.foundry.status = format!(
                            "Foundry v11 {} · {} repos · {} files (p.{cur_p}/{tot_p}) · {sem_label}",
                            this.foundry.maintenance_state.to_uppercase(),
                            this.foundry.repos.len(),
                            this.foundry.tree_total
                        );
                    }
                    Err(e) => {
                        this.foundry.status = format!("Foundry unavailable: {e}");
                    }
                }
                cx.notify();
            });
        })
        .detach();
    }

    pub(super) fn trigger_foundry_search(&mut self, query: String, cx: &mut Context<Self>) {
        if query.trim().is_empty() {
            return;
        }
        self.foundry.search_req_id = self.foundry.search_req_id.wrapping_add(1);
        let req_id = self.foundry.search_req_id;

        let ep = self.foundry.endpoint_path.clone();
        let bin = self.foundry.host_bin_path.clone();
        let repo_opt = self.foundry.selected_repo.clone();
        self.foundry.loading = true;
        self.foundry.status = format!("Searching Foundry v11 for \"{query}\"...");
        cx.notify();

        let bg = cx.background_executor().clone();
        cx.spawn(async move |shell, async_cx| {
            let res = bg
                .spawn(async move {
                    let mut args = json!({
                        "query": query,
                        "mode": "adaptive",
                        "limit": 16,
                        "max_bytes": 16384
                    });
                    if let Some(r) = repo_opt {
                        args["repository"] = Value::String(r);
                    }
                    call_shared_foundry_sync(&ep, &bin, "codebase_search", args)
                })
                .await;
            let _ = shell.update(async_cx, |this, cx| {
                if !is_fresh_request(this.foundry.search_req_id, req_id) {
                    return;
                }
                this.foundry.loading = false;
                match res {
                    Ok(v) => {
                        this.foundry.search_hits =
                            v["results"].as_array().cloned().unwrap_or_default();
                        this.foundry.status =
                            format!("Foundry search: {} hit(s)", this.foundry.search_hits.len());
                    }
                    Err(e) => this.foundry.status = format!("Foundry search error: {e}"),
                }
                cx.notify();
            });
        })
        .detach();
    }

    /// Stage 11-05 full source reader: opens ANY line > 400 or byte offset > 16 KiB cleanly with chunk cursor paging!
    pub(super) fn open_foundry_source_window(
        &mut self,
        repo: String,
        path: String,
        symbol: Option<String>,
        highlight_line: Option<usize>,
        start_line: Option<usize>,
        start_byte: Option<usize>,
        cursor: Option<String>,
        push_history: bool,
        cx: &mut Context<Self>,
    ) {
        if push_history {
            if let Some(prev) = self.foundry.active_source.clone() {
                self.foundry.nav_back.push(prev);
                self.foundry.nav_forward.clear();
            }
        }
        self.foundry.source_req_id = self.foundry.source_req_id.wrapping_add(1);
        let req_id = self.foundry.source_req_id;

        let ep = self.foundry.endpoint_path.clone();
        let bin = self.foundry.host_bin_path.clone();
        self.foundry.loading = true;
        cx.notify();

        let effective_start_line = start_line.or_else(|| {
            highlight_line.map(|hl| hl.saturating_sub(20).max(1))
        });

        let repo_bg = repo.clone();
        let path_bg = path.clone();
        let bg = cx.background_executor().clone();
        cx.spawn(async move |shell, async_cx| {
            let res = bg
                .spawn(async move {
                    let mut read_args = json!({
                        "repository": repo_bg,
                        "path": path_bg,
                        "max_lines": SOURCE_CHUNK_LINES,
                        "max_bytes": SOURCE_CHUNK_BYTES,
                    });
                    if let Some(cur) = cursor {
                        read_args["cursor"] = Value::String(cur);
                    } else if let Some(sb) = start_byte {
                        read_args["start_byte"] = json!(sb);
                    } else if let Some(sl) = effective_start_line {
                        read_args["start_line"] = json!(sl);
                    } else {
                        read_args["start_line"] = json!(1);
                    }
                    let read_res =
                        call_shared_foundry_sync(&ep, &bin, "codebase_read", read_args)?;
                    let insp_res = call_shared_foundry_sync(
                        &ep,
                        &bin,
                        "foundry_inspector",
                        json!({ "repository": repo_bg, "path": path_bg }),
                    )
                    .ok();
                    Ok::<_, String>((read_res, insp_res))
                })
                .await;
            let _ = shell.update(async_cx, |this, cx| {
                if !is_fresh_request(this.foundry.source_req_id, req_id) {
                    return;
                }
                this.foundry.loading = false;
                match res {
                    Ok((read_res, insp_opt)) => {
                        let text = read_res["source_text"].as_str().unwrap_or("");
                        let sl = read_res["start_line"].as_u64().unwrap_or(1) as usize;
                        let el = read_res["end_line"].as_u64().unwrap_or(sl as u64) as usize;
                        let rev = read_res["revision"].as_str().unwrap_or("").to_owned();
                        let loc = FoundrySourceLocation {
                            repository: read_res["repository"].as_str().unwrap_or(&repo).to_owned(),
                            worktree: read_res["worktree"].as_str().unwrap_or("main").to_owned(),
                            revision: rev.clone(),
                            path: read_res["path"].as_str().unwrap_or(&path).to_owned(),
                            symbol: symbol.clone(),
                            highlight_line,
                            compact_ref: format!("{repo}/{path}@{rev}:L{sl}-L{el}"),
                            start_line: sl,
                            end_line: el,
                            total_lines: read_res["total_lines"].as_u64().unwrap_or(0) as usize,
                            start_byte: read_res["start_byte"].as_u64().unwrap_or(0) as usize,
                            end_byte: read_res["end_byte"].as_u64().unwrap_or(0) as usize,
                            total_bytes: read_res["total_bytes"].as_u64().unwrap_or(0) as usize,
                            line_ending_style: read_res["line_ending_style"]
                                .as_str()
                                .unwrap_or("lf")
                                .to_owned(),
                            truncated: read_res["truncated"].as_bool().unwrap_or(false),
                            next_cursor: read_res["next_cursor"].as_str().map(str::to_owned),
                            lines: text.lines().map(str::to_owned).collect(),
                        };
                        this.foundry.active_source = Some(loc);
                        if let Some(insp) = insp_opt {
                            this.foundry.inspector_data = Some(insp);
                            this.right_open = true;
                            this.right_sidebar_page = RightSidebarPage::Foundry;
                        }
                        this.foundry.status =
                            format!("FOUNDRY READER / {path} (L{sl}–L{el})");
                    }
                    Err(e) => this.foundry.status = format!("Open source failed: {e}"),
                }
                cx.notify();
            });
        })
        .detach();
    }

    pub(super) fn open_foundry_source(
        &mut self,
        repo: String,
        path: String,
        symbol: Option<String>,
        highlight_line: Option<usize>,
        cx: &mut Context<Self>,
    ) {
        self.open_foundry_source_window(repo, path, symbol, highlight_line, None, None, None, true, cx);
    }

    pub(super) fn trigger_foundry_graph(
        &mut self,
        symbol: String,
        hops: usize,
        cx: &mut Context<Self>,
    ) {
        self.foundry.graph_req_id = self.foundry.graph_req_id.wrapping_add(1);
        let req_id = self.foundry.graph_req_id;

        let ep = self.foundry.endpoint_path.clone();
        let bin = self.foundry.host_bin_path.clone();
        self.foundry.loading = true;
        self.foundry.status = format!("Loading CSR Foundry graph ({symbol}, hops={hops})...");
        cx.notify();

        let bg = cx.background_executor().clone();
        cx.spawn(async move |shell, async_cx| {
            let res = bg
                .spawn(async move {
                    call_shared_foundry_sync(
                        &ep,
                        &bin,
                        "foundry_graph_projection",
                        json!({ "symbol": symbol, "limit": 80 }),
                    )
                })
                .await;
            let _ = shell.update(async_cx, |this, cx| {
                if !is_fresh_request(this.foundry.graph_req_id, req_id) {
                    return;
                }
                this.foundry.loading = false;
                match res {
                    Ok(proj) => {
                        let view_data = build_foundry_wgpu_snapshot(&proj);
                        let n_cnt = view_data.snapshot.nodes.len();
                        let e_cnt = view_data.snapshot.edges.len();
                        let ev = proj["edges_visited"].as_u64().unwrap_or(0);
                        let manifold = this
                            .kernel_snapshot()
                            .map(|s| s.graph_view.manifold)
                            .unwrap_or(Manifold::Transit);
                        this.foundry.graph_mode = true;
                        this.kammi.graph_view_research = false;
                        this.drawer_tab = crate::shell::drawer::DrawerTab::Graph;
                        if !this.drawer_layout.is_open() {
                            this.toggle_drawer(cx);
                        }
                        if let Some(graph) = this.graph.borrow().as_ref() {
                            if let Err(err) = graph.show_research_snapshot(
                                view_data.snapshot.clone(),
                                Arc::clone(&view_data.manifold_positions),
                                manifold,
                            ) {
                                this.foundry.status = format!("WGPU Foundry upload failed: {err}");
                            } else {
                                this.status =
                                    format!("FOUNDRY CSR GRAPH / {n_cnt}N · {e_cnt}E ({ev} visited)")
                                        .into();
                            }
                        }
                        this.foundry.graph_projection = Some(view_data);
                        this.right_open = true;
                        this.right_sidebar_page = RightSidebarPage::Foundry;
                    }
                    Err(e) => this.foundry.status = format!("Foundry graph failed: {e}"),
                }
                cx.notify();
            });
        })
        .detach();
    }

    pub(super) fn trigger_foundry_maintenance_action(
        &mut self,
        action: &'static str,
        cx: &mut Context<Self>,
    ) {
        let ep = self.foundry.endpoint_path.clone();
        let bin = self.foundry.host_bin_path.clone();
        let bg = cx.background_executor().clone();
        cx.spawn(async move |shell, async_cx| {
            let res = bg
                .spawn(async move {
                    call_shared_foundry_sync(
                        &ep,
                        &bin,
                        "foundry_maintenance_control",
                        json!({ "action": action }),
                    )
                })
                .await;
            let _ = shell.update(async_cx, |this, cx| {
                if let Ok(v) = res {
                    let paused = v["watcher_paused"].as_bool().unwrap_or(this.foundry.paused);
                    this.foundry.paused = paused;
                    this.foundry.maintenance_state =
                        if paused { "paused".into() } else { "current".into() };
                    this.foundry.status =
                        format!("Maintenance {action} -> {}", this.foundry.maintenance_state);
                }
                cx.notify();
            });
        })
        .detach();
    }

    pub(super) fn on_foundry_graph_node_selected(&mut self, node_id: u64, cx: &mut Context<Self>) {
        let Some(proj) = self.foundry.graph_projection.as_ref() else {
            return;
        };
        let slot = (node_id as usize).saturating_sub(1);
        let Some(rn) = proj.raw_nodes.get(slot).cloned() else {
            return;
        };
        let repo = rn["repository"].as_str().unwrap_or("clean-rust").to_owned();
        let path = rn["path"].as_str().unwrap_or("").to_owned();
        let sym = rn["name"].as_str().map(str::to_owned);
        if !path.is_empty() && path != "<virtual>" {
            self.open_foundry_source(repo, path, sym, None, cx);
        }
    }

    pub(super) fn render_foundry_sidebar(&self, cx: &mut Context<Self>) -> impl IntoElement {
        let st_color = match self.foundry.maintenance_state.as_str() {
            "current" => ACCENT,
            "updating" | "recovering" => CYAN,
            "degraded" | "paused" | "stale" => GOLD,
            _ => 0xee7777,
        };
        let (cur_page, total_pages) =
            compute_page_bounds(self.foundry.tree_offset, self.foundry.tree_total, TREE_PAGE_SIZE);
        let can_prev_page = self.foundry.tree_offset > 0;
        let can_next_page = self.foundry.tree_has_more;

        sidebar_surface()
            .child(
                div()
                    .h(px(SHELL_HEADER_HEIGHT))
                    .flex()
                    .items_center()
                    .justify_between()
                    .px_2()
                    .border_b_1()
                    .border_color(rgb(BORDER))
                    .child(
                        div()
                            .flex()
                            .gap_1()
                            .child(
                                Button::new("f-mode-ws")
                                    .label("WORKSPACE")
                                    .small()
                                    .ghost()
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        this.show_workspace_files(cx);
                                    })),
                            )
                            .child(
                                Button::new("f-mode-hall")
                                    .label("HALL")
                                    .small()
                                    .ghost()
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        this.open_hall_sidebar(cx);
                                    })),
                            )
                            .child(Button::new("f-mode-foundry").label("FOUNDRY").small()),
                    )
                    .child(
                        div()
                            .text_xs()
                            .font_weight(FontWeight::BOLD)
                            .text_color(rgb(st_color))
                            .child(self.foundry.maintenance_state.to_uppercase()),
                    ),
            )
            .child(
                div()
                    .p_2()
                    .flex()
                    .flex_col()
                    .gap_2()
                    .child(
                        div()
                            .flex()
                            .gap_1()
                            .child(div().flex_1().child(Input::new(&self.foundry.search_input).small()))
                            .child(
                                Button::new("f-search-go")
                                    .label("FIND")
                                    .small()
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        let q = this.foundry.search_input.read(cx).value().to_string();
                                        this.trigger_foundry_search(q, cx);
                                    })),
                            ),
                    )
                    .child(
                        div()
                            .flex()
                            .flex_wrap()
                            .gap_1()
                            .child(
                                Button::new("f-maint-pause")
                                    .label(if self.foundry.paused { "Resume" } else { "Pause" })
                                    .small()
                                    .ghost()
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        let act = if this.foundry.paused { "resume" } else { "pause" };
                                        this.trigger_foundry_maintenance_action(act, cx);
                                    })),
                            )
                            .child(
                                Button::new("f-maint-rec")
                                    .label("Reconcile")
                                    .small()
                                    .ghost()
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        this.trigger_foundry_maintenance_action("reconcile", cx);
                                    })),
                            )
                            .child(
                                Button::new("f-lang-all")
                                    .label("All")
                                    .small()
                                    .when(self.foundry.language_filter.is_some(), |b| b.ghost())
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        this.foundry.language_filter = None;
                                        cx.notify();
                                    })),
                            )
                            .child(
                                Button::new("f-lang-rs")
                                    .label("Rust")
                                    .small()
                                    .when(self.foundry.language_filter.as_deref() != Some("rust"), |b| b.ghost())
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        this.foundry.language_filter = Some("rust".into());
                                        cx.notify();
                                    })),
                            )
                            .child(
                                Button::new("f-lang-py")
                                    .label("Python")
                                    .small()
                                    .when(self.foundry.language_filter.as_deref() != Some("python"), |b| b.ghost())
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        this.foundry.language_filter = Some("python".into());
                                        cx.notify();
                                    })),
                            ),
                    ),
            )
            .child(
                div()
                    .flex_1()
                    .min_h_0()
                    .overflow_y_scrollbar()
                    .px_2()
                    .flex()
                    .flex_col()
                    .gap_2()
                    .child(div().text_xs().text_color(rgb(TEXT_MUTED)).child(self.foundry.status.clone()))
                    .child(div().text_xs().font_weight(FontWeight::BOLD).text_color(rgb(ACCENT)).child("REPOSITORIES"))
                    .children(self.foundry.repos.iter().enumerate().map(|(idx, r)| {
                        let rname = r["repo_name"].as_str().unwrap_or("").to_owned();
                        let files = r["files_indexed"].as_u64().unwrap_or(0);
                        let br = r["branch"].as_str().unwrap_or("working");
                        let selected = self.foundry.selected_repo.as_deref() == Some(rname.as_str());
                        let r_click = rname.clone();
                        tree_row(0, if selected { "v" } else { ">" }, selected, format!("{rname} ({br}) · {files}"))
                            .id(("foundry-repo", idx))
                            .on_click(cx.listener(move |this, _, _, cx| {
                                this.foundry.selected_repo =
                                    if this.foundry.selected_repo.as_deref() == Some(&r_click) {
                                        None
                                    } else {
                                        Some(r_click.clone())
                                    };
                                this.foundry.tree_offset = 0;
                                this.refresh_foundry_catalog(cx);
                            }))
                    }))
                    .when(!self.foundry.search_hits.is_empty(), |box_el| {
                        box_el
                            .child(div().mt_2().text_xs().font_weight(FontWeight::BOLD).text_color(rgb(GOLD)).child("SEARCH HITS"))
                            .children(self.foundry.search_hits.iter().enumerate().map(|(i, h)| {
                                let sym = h["qualified_name"].as_str().unwrap_or("").to_owned();
                                let repo = h["repository"].as_str().unwrap_or("").to_owned();
                                let path = h["path"].as_str().unwrap_or("").to_owned();
                                let sym_short = h["symbol_name"].as_str().unwrap_or("").to_owned();
                                let line_st = h["line_start"].as_u64().map(|n| n as usize);
                                Button::new(SharedString::from(format!("fhit-{i}")))
                                    .label(format!("{sym} ({path}:L{})", line_st.unwrap_or(1)))
                                    .small()
                                    .ghost()
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        this.open_foundry_source(
                                            repo.clone(),
                                            path.clone(),
                                            Some(sym_short.clone()),
                                            line_st,
                                            cx,
                                        );
                                    }))
                            }))
                    })
                    .child(
                        div()
                            .mt_2()
                            .flex()
                            .items_center()
                            .justify_between()
                            .child(
                                div()
                                    .text_xs()
                                    .font_weight(FontWeight::BOLD)
                                    .text_color(rgb(ACCENT))
                                    .child(format!("FILES (p.{cur_page}/{total_pages})")),
                            )
                            .child(
                                div()
                                    .flex()
                                    .gap_1()
                                    .child(
                                        Button::new("f-tree-prev")
                                            .label("Prev 40")
                                            .small()
                                            .ghost()
                                            .disabled(!can_prev_page)
                                            .on_click(cx.listener(|this, _, _, cx| {
                                                this.foundry.tree_offset =
                                                    this.foundry.tree_offset.saturating_sub(TREE_PAGE_SIZE);
                                                this.refresh_foundry_catalog(cx);
                                            })),
                                    )
                                    .child(
                                        Button::new("f-tree-next")
                                            .label("Next 40")
                                            .small()
                                            .ghost()
                                            .disabled(!can_next_page)
                                            .on_click(cx.listener(|this, _, _, cx| {
                                                this.foundry.tree_offset += TREE_PAGE_SIZE;
                                                this.refresh_foundry_catalog(cx);
                                            })),
                                    ),
                            ),
                    )
                    .children(self.foundry.tree_rows.iter().enumerate().map(|(i, row)| {
                        let repo = row["repository"].as_str().unwrap_or("").to_owned();
                        let rel = row["path"].as_str().unwrap_or("").to_owned();
                        let lines = row["line_count"].as_u64().unwrap_or(0);
                        tree_row(1, "-", false, format!("{rel} ({lines}L)"))
                            .id(("foundry-file", i))
                            .on_click(cx.listener(move |this, _, _, cx| {
                                this.open_foundry_source(repo.clone(), rel.clone(), None, None, cx);
                            }))
                    }))
                    .child(div().mt_2().text_xs().font_weight(FontWeight::BOLD).text_color(rgb(CYAN)).child("SAVED INVESTIGATIONS"))
                    .children(self.foundry.saved_investigations.iter().enumerate().map(|(i, (title, q))| {
                        let q_owned = (*q).to_owned();
                        Button::new(SharedString::from(format!("finv-{i}")))
                            .label(*title)
                            .small()
                            .ghost()
                            .on_click(cx.listener(move |this, _, _, cx| {
                                this.trigger_foundry_graph(q_owned.clone(), 2, cx);
                            }))
                    })),
            )
    }

    pub(super) fn render_foundry_source_reader(
        &self,
        src: &FoundrySourceLocation,
        cx: &mut Context<Self>,
    ) -> impl IntoElement {
        let find_q = self.foundry.find_in_file_input.read(cx).value().to_string().to_ascii_lowercase();
        let copy_ref = src.compact_ref.clone();
        let sym_name = src.symbol.clone().unwrap_or_else(|| "main".into());
        let repo_prev = src.repository.clone();
        let path_prev = src.path.clone();
        let prev_start_line = src.start_line.saturating_sub(SOURCE_CHUNK_LINES).max(1);
        let can_prev_chunk = src.start_line > 1;

        let repo_next = src.repository.clone();
        let path_next = src.path.clone();
        let next_cursor = src.next_cursor.clone();
        let next_start_line = src.end_line + 1;
        let can_next_chunk = src.truncated || src.end_line < src.total_lines;

        let repo_jump = src.repository.clone();
        let path_jump = src.path.clone();

        div()
            .flex_1()
            .min_w_0()
            .min_h_0()
            .flex()
            .flex_col()
            .bg(rgb(CANVAS))
            .child(
                div()
                    .h(px(SHELL_HEADER_HEIGHT))
                    .px_3()
                    .flex()
                    .items_center()
                    .justify_between()
                    .border_b_1()
                    .border_color(rgb(BORDER))
                    .bg(rgb(SURFACE))
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap_2()
                            .child(
                                Button::new("f-nav-back")
                                    .label("<")
                                    .small()
                                    .ghost()
                                    .disabled(self.foundry.nav_back.is_empty())
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        if let Some(prev) = this.foundry.nav_back.pop() {
                                            if let Some(cur) = this.foundry.active_source.replace(prev) {
                                                this.foundry.nav_forward.push(cur);
                                            }
                                            cx.notify();
                                        }
                                    })),
                            )
                            .child(
                                Button::new("f-nav-fwd")
                                    .label(">")
                                    .small()
                                    .ghost()
                                    .disabled(self.foundry.nav_forward.is_empty())
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        if let Some(nxt) = this.foundry.nav_forward.pop() {
                                            if let Some(cur) = this.foundry.active_source.replace(nxt) {
                                                this.foundry.nav_back.push(cur);
                                            }
                                            cx.notify();
                                        }
                                    })),
                            )
                            .child(
                                div()
                                    .text_xs()
                                    .text_color(rgb(ACCENT))
                                    .child(format!(
                                        "FOUNDRY (READ-ONLY) / {} / {} / L{}–L{} of {}",
                                        src.repository,
                                        src.path,
                                        src.start_line,
                                        src.end_line,
                                        src.total_lines
                                    )),
                            ),
                    )
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap_1()
                            .child(
                                Button::new("f-src-prev-chunk")
                                    .label("PREV CHUNK")
                                    .small()
                                    .ghost()
                                    .disabled(!can_prev_chunk)
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        this.open_foundry_source_window(
                                            repo_prev.clone(),
                                            path_prev.clone(),
                                            None,
                                            None,
                                            Some(prev_start_line),
                                            None,
                                            None,
                                            false,
                                            cx,
                                        );
                                    })),
                            )
                            .child(
                                Button::new("f-src-next-chunk")
                                    .label("NEXT CHUNK")
                                    .small()
                                    .ghost()
                                    .disabled(!can_next_chunk)
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        this.open_foundry_source_window(
                                            repo_next.clone(),
                                            path_next.clone(),
                                            None,
                                            None,
                                            if next_cursor.is_none() {
                                                Some(next_start_line)
                                            } else {
                                                None
                                            },
                                            None,
                                            next_cursor.clone(),
                                            false,
                                            cx,
                                        );
                                    })),
                            )
                            .child(
                                Button::new("f-src-graph")
                                    .label("CALL GRAPH")
                                    .small()
                                    .ghost()
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        this.trigger_foundry_graph(sym_name.clone(), 2, cx);
                                    })),
                            )
                            .child(
                                Button::new("f-src-copy")
                                    .label("COPY REF")
                                    .small()
                                    .ghost()
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        cx.write_to_clipboard(gpui::ClipboardItem::new_string(
                                            copy_ref.clone(),
                                        ));
                                        this.status = format!("COPIED {copy_ref}").into();
                                        cx.notify();
                                    })),
                            )
                            .child(
                                Button::new("f-src-close")
                                    .label("CLOSE")
                                    .small()
                                    .ghost()
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        this.foundry.active_source = None;
                                        cx.notify();
                                    })),
                            ),
                    ),
            )
            .child(
                div()
                    .px_3()
                    .py_1()
                    .border_b_1()
                    .border_color(rgb(BORDER))
                    .flex()
                    .items_center()
                    .gap_2()
                    .child(div().w_48().child(Input::new(&self.foundry.find_in_file_input).small()))
                    .child(div().w_32().child(Input::new(&self.foundry.jump_line_input).small()))
                    .child(
                        Button::new("f-jump-line-go")
                            .label("GO LINE")
                            .small()
                            .ghost()
                            .on_click(cx.listener(move |this, _, _, cx| {
                                let raw = this.foundry.jump_line_input.read(cx).value().to_string();
                                if let Ok(target) = raw.trim().parse::<usize>() {
                                    let clamped = target.max(1);
                                    this.open_foundry_source_window(
                                        repo_jump.clone(),
                                        path_jump.clone(),
                                        None,
                                        Some(clamped),
                                        Some(clamped.saturating_sub(15).max(1)),
                                        None,
                                        None,
                                        false,
                                        cx,
                                    );
                                }
                            })),
                    )
                    .child(
                        div().text_xs().text_color(rgb(TEXT_MUTED)).child(format!(
                            "rev: {} · wt: {} · bytes {}..{}/{} · {}",
                            src.revision,
                            src.worktree,
                            src.start_byte,
                            src.end_byte,
                            src.total_bytes,
                            src.line_ending_style
                        )),
                    ),
            )
            .child(
                div()
                    .flex_1()
                    .min_h_0()
                    .overflow_y_scrollbar()
                    .p_3()
                    .flex()
                    .flex_col()
                    .children(src.lines.iter().enumerate().map(|(idx, line)| {
                        let lno = src.start_line + idx;
                        let matched = (!find_q.is_empty()
                            && line.to_ascii_lowercase().contains(&find_q))
                            || src.highlight_line == Some(lno);
                        let trimmed = line.trim_start();
                        let line_color = if trimmed.starts_with("//") || trimmed.starts_with('#') {
                            0x7a9a8f
                        } else if trimmed.starts_with("pub ")
                            || trimmed.starts_with("fn ")
                            || trimmed.starts_with("def ")
                        {
                            ACCENT
                        } else if trimmed.starts_with("struct ")
                            || trimmed.starts_with("enum ")
                            || trimmed.starts_with("impl ")
                            || trimmed.starts_with("class ")
                        {
                            CYAN
                        } else {
                            TEXT
                        };
                        div()
                            .flex()
                            .gap_3()
                            .px_2()
                            .when(matched, |row| row.bg(rgb(0x13382e)))
                            .child(
                                div()
                                    .w_12()
                                    .text_xs()
                                    .text_color(rgb(TEXT_MUTED))
                                    .child(format!("{lno:>5}")),
                            )
                            .child(div().flex_1().text_xs().text_color(rgb(line_color)).child(line.clone()))
                    })),
            )
    }

    pub(super) fn render_foundry_inspector(&self, cx: &mut Context<Self>) -> impl IntoElement {
        let insp = self.foundry.inspector_data.as_ref();
        let str_or = |key: &str| -> String {
            insp.and_then(|v| v[key].as_str())
                .filter(|s| !s.is_empty())
                .unwrap_or("Unavailable")
                .to_owned()
        };
        let symbols_vec = insp
            .and_then(|v| v["symbols"].as_array())
            .cloned()
            .unwrap_or_default();
        let witness_edges = self
            .foundry
            .graph_projection
            .as_ref()
            .map(|g| g.raw_edges.clone())
            .unwrap_or_default();
        let insp_repo = str_or("repository");
        let insp_path = str_or("path");

        div()
            .w_full()
            .min_w_0()
            .flex_1()
            .min_h_0()
            .flex()
            .flex_col()
            .overflow_hidden()
            .border_l_1()
            .border_color(rgb(BORDER))
            .bg(rgb(SURFACE))
            .child(self.render_right_sidebar_header(cx))
            .child(
                div()
                    .flex_1()
                    .min_h_0()
                    .overflow_y_scrollbar()
                    .p_3()
                    .flex()
                    .flex_col()
                    .gap_2()
                    .child(
                        div()
                            .text_xs()
                            .font_weight(FontWeight::BOLD)
                            .text_color(rgb(ACCENT))
                            .child("FOUNDRY v11 INSPECTOR"),
                    )
                    .child(
                        div()
                            .text_sm()
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(rgb(TEXT))
                            .child(insp_path.clone()),
                    )
                    .child(div().text_xs().text_color(rgb(TEXT_MUTED)).child(format!(
                        "{} · wt {} · rev {}",
                        insp_repo,
                        str_or("worktree"),
                        str_or("revision")
                    )))
                    .child(
                        div()
                            .text_xs()
                            .font_weight(FontWeight::BOLD)
                            .text_color(rgb(CYAN))
                            .child(format!("FILE SYMBOLS ({})", symbols_vec.len())),
                    )
                    .children(symbols_vec.into_iter().take(24).enumerate().map(|(i, s)| {
                        let sname = s["symbol_name"].as_str().unwrap_or("?").to_owned();
                        let lno = s["line_start"].as_u64().unwrap_or(1) as usize;
                        let rp = insp_repo.clone();
                        let pp = insp_path.clone();
                        Button::new(SharedString::from(format!("finsp-sym-{i}")))
                            .label(format!("{sname} (L{lno})"))
                            .small()
                            .ghost()
                            .on_click(cx.listener(move |this, _, _, cx| {
                                this.open_foundry_source(
                                    rp.clone(),
                                    pp.clone(),
                                    Some(sname.clone()),
                                    Some(lno),
                                    cx,
                                );
                            }))
                    }))
                    .child(
                        div()
                            .mt_2()
                            .text_xs()
                            .font_weight(FontWeight::BOLD)
                            .text_color(rgb(GOLD))
                            .child(format!("GRAPH EDGE WITNESSES ({})", witness_edges.len())),
                    )
                    .children(witness_edges.into_iter().take(18).enumerate().map(|(i, e)| {
                        let src_n = e["src_name"].as_str().unwrap_or("?");
                        let dst_n = e["dst_name"].as_str().unwrap_or("?");
                        let rel = e["relation"].as_str().unwrap_or("rel");
                        let res = e["resolution"].as_str().unwrap_or("unresolved");
                        let w_repo = e["src_repo"].as_str().unwrap_or("clean-rust").to_owned();
                        let w_file = e["witness_file"].as_str().unwrap_or("").to_owned();
                        let w_byte = e["witness_start_byte"].as_u64().unwrap_or(0) as usize;
                        let label = format!("{src_n} -[{rel}/{res}]-> {dst_n}");
                        Button::new(SharedString::from(format!("finsp-edge-{i}")))
                            .label(label)
                            .small()
                            .ghost()
                            .disabled(w_file.is_empty() || w_file == "<virtual>")
                            .on_click(cx.listener(move |this, _, _, cx| {
                                this.open_foundry_source_window(
                                    w_repo.clone(),
                                    w_file.clone(),
                                    None,
                                    None,
                                    None,
                                    Some(w_byte),
                                    None,
                                    true,
                                    cx,
                                );
                            }))
                    })),
            )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pagination_walks_cleanly_past_40_files() {
        assert_eq!(compute_page_bounds(0, 125, 40), (1, 4));
        assert_eq!(compute_page_bounds(40, 125, 40), (2, 4));
        assert_eq!(compute_page_bounds(80, 125, 40), (3, 4));
        assert_eq!(compute_page_bounds(120, 125, 40), (4, 4));
    }

    #[test]
    fn stale_async_request_ids_are_rejected() {
        assert!(is_fresh_request(5, 5));
        assert!(!is_fresh_request(5, 4));
        assert!(!is_fresh_request(6, 5));
    }

    #[test]
    fn graph_projection_preserves_witness_edge_coordinates() {
        let proj = json!({
            "edges": [
                {
                    "src_name": "alpha",
                    "src_qualified": "mod::alpha",
                    "src_repo": "clean-rust",
                    "src_file": "src/lib.rs",
                    "dst_name": "beta",
                    "dst_qualified": "mod::beta",
                    "dst_repo": "clean-rust",
                    "dst_file": "src/lib.rs",
                    "relation": "calls",
                    "resolution": "structurally_resolved",
                    "witness_file": "src/lib.rs",
                    "witness_start_byte": 1024,
                    "witness_end_byte": 1040
                }
            ]
        });
        let view = build_foundry_wgpu_snapshot(&proj);
        assert_eq!(view.snapshot.nodes.len(), 2);
        assert_eq!(view.snapshot.edges.len(), 1);
        assert_eq!(view.raw_edges[0]["witness_start_byte"].as_u64(), Some(1024));
    }

    #[test]
    fn unavailable_host_returns_clean_error() {
        let missing_ep = PathBuf::from(r"C:\nonexistent_fdr11_ep_99999.json");
        let missing_bin = PathBuf::from(r"C:\nonexistent_fdr11_host_99999.exe");
        let err = call_shared_foundry_sync(&missing_ep, &missing_bin, "codebase_status", json!({}))
            .expect_err("unavailable host must return clean error");
        assert!(err.contains("unavailable"));
    }
}
