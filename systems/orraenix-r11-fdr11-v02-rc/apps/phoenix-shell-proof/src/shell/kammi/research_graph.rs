use graph_model::{EdgeId, EdgeVisual, GraphRevision, GraphSnapshot, NodeId, NodeVisual};
use phoenix_scene_archive::PositionRecord;
use phoenix_scene_contract::Manifold;
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};
use std::f32::consts::{PI, TAU};
use std::sync::Arc;

#[derive(Clone, Debug)]
pub struct ResearchGraphNode {
    pub id: u64,
    pub key: String,
    pub kind: String,
    pub title: String,
    pub authority_status: String,
    pub summary: String,
    pub evidence_sha256: Option<String>,
    pub linked_artifact_id: Option<String>,
    pub domain_id: String,
    pub local_id: String,
    pub revision_id: String,
    pub is_current: bool,
    pub family: String,
    pub access_tier: String,
    pub payload_length: u64,
}

#[derive(Clone, Debug)]
pub struct ResearchGraphEdge {
    pub source_key: String,
    pub target_key: String,
    pub relation: String,
    pub relation_id: String,
    pub rationale: String,
    pub created_commit_id: String,
    pub provider_tool: String,
    pub relation_origin: String,
}

#[derive(Clone, Debug)]
pub struct ResearchGraphData {
    pub nodes: Vec<ResearchGraphNode>,
    pub edges: Vec<ResearchGraphEdge>,
    pub snapshot: GraphSnapshot,
    pub manifold_positions: Arc<[Vec<PositionRecord>; 6]>,
    pub latency_ms: u64,
    pub v3_count: usize,
    pub pain_count: usize,
    pub generation_commit_id: String,
    pub domains: Vec<String>,
    pub total_authorized_nodes: usize,
    pub total_authorized_edges: usize,
    pub truncated: bool,
    pub semantics: String,
    pub provider_tool: String,
}

impl ResearchGraphData {
    /// Returns exact counts grouped by `(raw_relation_kind, provider_tool)`, sorted by
    /// descending count then lexicographically. Never merges distinct kinds or providers.
    pub fn relation_kind_counts(&self) -> Vec<(String, String, usize)> {
        let mut counts: HashMap<(String, String), usize> = HashMap::new();
        for e in &self.edges {
            let kind = if e.relation.trim().is_empty() {
                "(unspecified)".to_string()
            } else {
                e.relation.clone()
            };
            let provider = if e.provider_tool.trim().is_empty() {
                "unknown".to_string()
            } else {
                e.provider_tool.clone()
            };
            *counts.entry((kind, provider)).or_insert(0) += 1;
        }
        let mut out: Vec<(String, String, usize)> = counts
            .into_iter()
            .map(|((k, p), c)| (k, p, c))
            .collect();
        out.sort_by(|a, b| b.2.cmp(&a.2).then_with(|| a.0.cmp(&b.0)).then_with(|| a.1.cmp(&b.1)));
        out
    }
}

#[inline]
pub const fn manifold_index(manifold: Manifold) -> usize {
    match manifold {
        Manifold::Hybrid => 0,
        Manifold::Torus => 1,
        Manifold::Hopf => 2,
        Manifold::Caps => 3,
        Manifold::Transit => 4,
        Manifold::Siegel => 5,
    }
}

/// Maps each research node to a stable 0..8 semantic visual layer used for colors,
/// Transit tower rings, Torus minor lanes, Hopf fiber bundles, and Siegel bands.
fn semantic_layer(node: &ResearchGraphNode) -> usize {
    let k = node.kind.trim().to_ascii_lowercase();
    let a = node.authority_status.trim().to_ascii_lowercase();
    let f = node.family.trim().to_ascii_lowercase();
    let d = node.domain_id.trim().to_ascii_lowercase();
    if k.contains("pain") || a.contains("pain") {
        7
    } else if a == "governing" || a == "verified" {
        0
    } else if d == "notebook" || f == "collaborative" || f == "epistemic" {
        2
    } else if k == "experiment" || k == "run" || k == "campaign" || f == "scientific" {
        1
    } else if k == "receipt" || k == "manifest" || f == "operational" {
        3
    } else if k == "artifact" || f == "source" {
        4
    } else if f == "observation" || k == "note" || k == "charter" || k == "protocol" {
        5
    } else {
        6
    }
}

fn node_color_and_radius(node: &ResearchGraphNode, degree: u32) -> ([f32; 4], f32) {
    let layer = semantic_layer(node);
    let color = match layer {
        0 => [0.22, 0.90, 0.68, 1.0], // Emerald green — verified / governing
        1 => [0.30, 0.80, 0.98, 1.0], // Cyan — scientific runs / experiments
        2 => [0.80, 0.44, 0.98, 1.0], // Luminous violet — Notebook / collaborative / epistemic
        3 => [0.95, 0.78, 0.30, 1.0], // Warm gold — receipts / manifests / operational
        4 => [0.96, 0.45, 0.70, 1.0], // Rose-magenta — source artifacts
        5 => [0.40, 0.62, 0.98, 1.0], // Cobalt blue — observations / notes / protocols
        6 => [0.50, 0.84, 0.74, 1.0], // Seafoam — other recorded research nodes
        _ => [0.96, 0.35, 0.35, 1.0], // Coral red — empirical pain signals
    };
    let base_radius = match layer {
        0 => 1.55,
        1 => 1.35,
        2 => 1.40,
        7 => 1.45,
        _ => 1.05,
    };
    let hub_boost = (degree as f32 + 1.0).ln() * 0.22;
    (color, (base_radius + hub_boost).min(2.8))
}

fn edge_color(relation: &str) -> [f32; 4] {
    let rel = relation.trim().to_ascii_lowercase();
    if rel.contains("pain") || rel == "contradicts" {
        [0.95, 0.40, 0.40, 0.72]
    } else if rel == "produced" || rel == "verified_by" || rel == "corroborates" {
        [0.30, 0.88, 0.70, 0.52]
    } else if rel == "derived_from" || rel == "extends" || rel == "inspired_by" {
        [0.42, 0.78, 0.98, 0.46]
    } else if rel == "supersedes" || rel == "audits" {
        [0.96, 0.70, 0.32, 0.58]
    } else if rel == "specifies" || rel == "implements" {
        [0.80, 0.48, 0.96, 0.50]
    } else {
        [0.52, 0.64, 0.68, 0.34]
    }
}

fn stable_hash_u64(id: u64, salt: u64) -> u64 {
    let mut v = id ^ salt.wrapping_mul(0x9e37_79b9_7f4a_7c15);
    v = (v ^ (v >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
    v = (v ^ (v >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
    v ^ (v >> 31)
}

fn signed_unit(id: u64, salt: u64) -> f32 {
    let v = stable_hash_u64(id, salt);
    (v >> 40) as f32 / ((1_u32 << 24) - 1) as f32 * 2.0 - 1.0
}

/// Computes all 6 deterministic 3D manifold coordinate arrays once per Research Graph
/// generation so toolbar manifold clicks swap GPU position buffers in < 1 ms without
/// rebuilding topology or touching SQLite.
///
/// Order matches `Manifold::ALL`: `[Hybrid, Torus, Hopf, Caps, Transit, Siegel]`.
pub fn compute_six_manifold_positions(
    nodes: &[ResearchGraphNode],
    degrees: &[u32],
    primary_hub: &[usize],
) -> [Vec<PositionRecord>; 6] {
    let n = nodes.len();
    let mut hybrid = vec![PositionRecord { position: [0.0; 3] }; n];
    let mut torus = vec![PositionRecord { position: [0.0; 3] }; n];
    let mut hopf = vec![PositionRecord { position: [0.0; 3] }; n];
    let mut caps = vec![PositionRecord { position: [0.0; 3] }; n];
    let mut transit = vec![PositionRecord { position: [0.0; 3] }; n];
    let mut siegel = vec![PositionRecord { position: [0.0; 3] }; n];

    if n == 0 {
        return [hybrid, torus, hopf, caps, transit, siegel];
    }

    let layers: Vec<usize> = nodes.iter().map(semantic_layer).collect();

    // Group node slots by semantic layer, ordered deterministically by (primary_hub, degree desc, id).
    let mut by_layer: [Vec<usize>; 8] = Default::default();
    for (slot, &layer) in layers.iter().enumerate() {
        by_layer[layer.min(7)].push(slot);
    }
    for group in &mut by_layer {
        group.sort_unstable_by(|&a, &b| {
            primary_hub[a]
                .cmp(&primary_hub[b])
                .then_with(|| degrees[b].cmp(&degrees[a]))
                .then_with(|| nodes[a].local_id.cmp(&nodes[b].local_id))
                .then_with(|| nodes[a].id.cmp(&nodes[b].id))
        });
    }

    // Compact active layers vertically so Transit never leaves empty vertical gaps.
    let active_layers: Vec<usize> = (0..8).filter(|&l| !by_layer[l].is_empty()).collect();
    let active_count = active_layers.len().max(1);
    let mut layer_rank = [0usize; 8];
    for (rank, &l) in active_layers.iter().enumerate() {
        layer_rank[l] = rank;
    }

    // 1) TRANSIT — iconic multi-ring tapered vertical tower (R05/R06 aesthetic).
    let layer_spacing = 10.5_f32;
    let y_center = (active_count as f32 - 1.0) * 0.5;
    for &l in &active_layers {
        let group = &by_layer[l];
        let count = group.len();
        let rank_from_top = layer_rank[l];
        let y = (y_center - rank_from_top as f32) * layer_spacing;
        // Gentle tapered lantern silhouette: slightly narrower at top/bottom, wide in the middle.
        let t = if active_count <= 1 {
            0.5
        } else {
            rank_from_top as f32 / (active_count - 1) as f32
        };
        let outer_radius = 22.0 + 18.0 * (0.55 + 0.45 * (t * PI).sin());
        let tracks = count.div_ceil(180).max(1);
        let per_track = count.div_ceil(tracks).max(1);
        for (idx, &slot) in group.iter().enumerate() {
            let track = idx / per_track;
            let track_count = per_track.min(count - track * per_track).max(1);
            let phase = (idx % per_track) as f32 / track_count as f32 * TAU;
            let track_scale = 1.0 - 0.52 * (track as f32 / tracks.max(2) as f32);
            let r = outer_radius * track_scale;
            transit[slot].position = [r * phase.cos(), y, r * phase.sin()];
        }
    }

    // 2) HYBRID — clustered 3D radial galaxy by semantic layer + hub elevation.
    let golden_angle: f32 = 2.399_963_2;
    for &l in &active_layers {
        let group = &by_layer[l];
        let count = group.len().max(1) as f32;
        let cluster_angle = (layer_rank[l] as f32 / active_count as f32) * TAU;
        let cluster_dist = if active_count <= 1 { 0.0 } else { 24.0 };
        let cx = cluster_dist * cluster_angle.cos();
        let cz = cluster_dist * cluster_angle.sin();
        let cy = (y_center - layer_rank[l] as f32) * 3.8;
        for (idx, &slot) in group.iter().enumerate() {
            let deg = degrees[slot] as f32;
            let frac = (idx as f32 + 0.5) / count;
            let local_r = (frac.sqrt() * 17.0) / (1.0 + (deg + 1.0).ln() * 0.22);
            let theta = idx as f32 * golden_angle;
            let y_off = (deg + 1.0).ln() * 1.6 + signed_unit(nodes[slot].id, 11) * 2.2;
            hybrid[slot].position = [
                cx + local_r * theta.cos(),
                cy + y_off,
                cz + local_r * theta.sin(),
            ];
        }
    }

    // 3) TORUS — smooth 3D toroidal embedding stratified by layer & degree.
    let inv_n = 1.0 / (n.max(1) as f32);
    for (ord, &slot) in active_layers
        .iter()
        .flat_map(|&l| by_layer[l].iter())
        .enumerate()
    {
        let layer = layers[slot];
        let deg = degrees[slot] as f32;
        let id = nodes[slot].id;
        let major = 26.0 + (deg + 1.0).ln() * 1.4;
        let minor = 7.5 + (layer_rank[layer] as f32) * 0.95;
        let theta = (ord as f32 * inv_n) * TAU + signed_unit(id, 21) * 0.14;
        let phi = (layer_rank[layer] as f32 / active_count as f32) * TAU
            + (ord as f32 * 0.017)
            + signed_unit(id, 22) * 0.45;
        let ring = major + minor * phi.cos();
        torus[slot].position = [ring * theta.cos(), minor * phi.sin(), ring * theta.sin()];
    }

    // 4) HOPF — S^3 -> S^2 fiber circles stereographically projected into R^3.
    for &l in &active_layers {
        let group = &by_layer[l];
        let count = group.len().max(1);
        let base_lat = 0.28 * PI + (layer_rank[l] as f32 / active_count.max(2) as f32) * 0.46 * PI;
        let fibers = (count.div_ceil(96)).clamp(3, 18);
        let per_fiber = count.div_ceil(fibers).max(1);
        for (idx, &slot) in group.iter().enumerate() {
            let fiber = idx / per_fiber;
            let in_fiber = idx % per_fiber;
            let fiber_len = per_fiber.min(count - fiber * per_fiber).max(1);
            let eta = (base_lat * 0.5).clamp(0.18, 1.38);
            let xi1 = (fiber as f32 / fibers as f32) * TAU + (layer_rank[l] as f32 * 0.35);
            let xi2 = (in_fiber as f32 / fiber_len as f32) * TAU;
            let x1 = eta.cos() * xi1.cos();
            let x2 = eta.cos() * xi1.sin();
            let x3 = eta.sin() * xi2.cos();
            let x4 = eta.sin() * xi2.sin();
            let denom = (1.18 - x4).max(0.28);
            let scale = 19.0 / denom;
            hopf[slot].position = [x1 * scale, x3 * scale, x2 * scale];
        }
    }

    // 5) CAPS — hierarchical concentric domes (hubs at inner core, leaves on outer dome).
    for &l in &active_layers {
        let group = &by_layer[l];
        let count = group.len().max(1);
        let shell_base = 10.0 + layer_rank[l] as f32 * 4.8;
        let dome_angle = (layer_rank[l] as f32 / active_count as f32) * TAU;
        for (idx, &slot) in group.iter().enumerate() {
            let deg = degrees[slot] as f32;
            let u = (idx as f32 + 0.5) / count as f32;
            let phi = (1.0 - 1.55 * u).clamp(-0.92, 0.96).acos();
            let theta = dome_angle + idx as f32 * golden_angle;
            let r = (shell_base + u * 8.0) - (deg + 1.0).ln() * 1.1;
            let r = r.max(4.5);
            caps[slot].position = [
                r * phi.sin() * theta.cos(),
                r * phi.cos() * 0.85,
                r * phi.sin() * theta.sin(),
            ];
        }
    }

    // 6) SIEGEL — horizontal semantic bands with coherent hub neighborhoods.
    let band_spacing = 14.0_f32;
    let x_center = (active_count as f32 - 1.0) * 0.5;
    for &l in &active_layers {
        let group = &by_layer[l];
        let bx = (layer_rank[l] as f32 - x_center) * band_spacing;
        for &slot in group {
            let id = nodes[slot].id;
            let anchor = nodes[primary_hub[slot]].id;
            let deg = degrees[slot] as f32;
            siegel[slot].position = [
                bx + signed_unit(id, 41) * 3.6,
                signed_unit(anchor, 42) * 14.0 + signed_unit(id, 43) * 3.2 + (deg + 1.0).ln() * 1.2,
                signed_unit(anchor, 44) * 18.0 + signed_unit(id, 45) * 4.8,
            ];
        }
    }

    [hybrid, torus, hopf, caps, transit, siegel]
}

fn finalize_research_graph(
    mut nodes_out: Vec<ResearchGraphNode>,
    raw_edges: Vec<ResearchGraphEdge>,
    latency_ms: u64,
    v3_count: usize,
    pain_count: usize,
    generation_commit_id: String,
    domains: Vec<String>,
    total_authorized_nodes: usize,
    total_authorized_edges: usize,
    truncated: bool,
    semantics: String,
    provider_tool: String,
) -> ResearchGraphData {
    let mut key_to_slot: HashMap<String, usize> = HashMap::with_capacity(nodes_out.len());
    for (slot, node) in nodes_out.iter().enumerate() {
        key_to_slot.insert(node.key.clone(), slot);
    }

    let mut degrees = vec![0u32; nodes_out.len()];
    let mut edge_pairs: Vec<(usize, usize, ResearchGraphEdge)> = Vec::with_capacity(raw_edges.len());
    for e in raw_edges {
        let (Some(&src_slot), Some(&dst_slot)) =
            (key_to_slot.get(&e.source_key), key_to_slot.get(&e.target_key))
        else {
            continue;
        };
        if src_slot == dst_slot {
            continue;
        }
        degrees[src_slot] = degrees[src_slot].saturating_add(1);
        degrees[dst_slot] = degrees[dst_slot].saturating_add(1);
        edge_pairs.push((src_slot, dst_slot, e));
    }

    // Assign each node its highest-degree adjacent neighbor as its local structural hub.
    let mut primary_hub: Vec<usize> = (0..nodes_out.len()).collect();
    for &(src, dst, _) in &edge_pairs {
        if degrees[dst] > degrees[primary_hub[src]] {
            primary_hub[src] = dst;
        }
        if degrees[src] > degrees[primary_hub[dst]] {
            primary_hub[dst] = src;
        }
    }

    let manifolds = compute_six_manifold_positions(&nodes_out, &degrees, &primary_hub);
    let initial_positions = &manifolds[manifold_index(Manifold::Transit)];

    let mut visual_nodes = Vec::with_capacity(nodes_out.len());
    for (slot, node) in nodes_out.iter_mut().enumerate() {
        let (color, radius) = node_color_and_radius(node, degrees[slot]);
        visual_nodes.push(NodeVisual {
            id: NodeId(node.id),
            position: initial_positions[slot].position,
            radius,
            color,
            kind: semantic_layer(node) as u16,
            flags: 0,
        });
    }

    let mut edges_out = Vec::with_capacity(edge_pairs.len());
    let mut visual_edges = Vec::with_capacity(edge_pairs.len());
    for (src_slot, dst_slot, e) in edge_pairs {
        let eid = EdgeId((visual_edges.len() as u64) + 1);
        visual_edges.push(EdgeVisual {
            id: eid,
            source: NodeId(nodes_out[src_slot].id),
            target: NodeId(nodes_out[dst_slot].id),
            width: 1.4,
            color: edge_color(&e.relation),
            kind: 0,
            flags: 0,
        });
        edges_out.push(e);
    }

    let snapshot = GraphSnapshot::new(GraphRevision(1), visual_nodes, visual_edges);
    ResearchGraphData {
        nodes: nodes_out,
        edges: edges_out,
        snapshot,
        manifold_positions: Arc::new(manifolds),
        latency_ms,
        v3_count,
        pain_count,
        generation_commit_id,
        domains,
        total_authorized_nodes,
        total_authorized_edges,
        truncated,
        semantics,
        provider_tool,
    }
}

/// Decodes a compact columnar `orraenix.graph_snapshot/v1` response directly into a
/// full 6-manifold `ResearchGraphData` with exact revision-bound provenance.
pub fn build_research_graph_from_orraenix_snapshot(
    snap: &Value,
    latency_ms: u64,
) -> ResearchGraphData {
    let table = |key: &str| -> Vec<String> {
        snap.get(key)
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .map(|v| v.as_str().unwrap_or_default().to_owned())
                    .collect()
            })
            .unwrap_or_default()
    };
    let domains = table("domains");
    let families = table("families");
    let record_kinds = table("record_kinds");
    let lifecycles = table("lifecycles");
    let access_tiers = table("access_tiers");
    let relation_kinds = table("relation_kinds");
    let commit_ids = table("commit_ids");

    let lookup = |tbl: &[String], v: Option<&Value>| -> String {
        v.and_then(Value::as_u64)
            .and_then(|i| tbl.get(i as usize))
            .cloned()
            .unwrap_or_default()
    };

    let raw_nodes = snap
        .get("nodes")
        .and_then(Value::as_array)
        .map(Vec::as_slice)
        .unwrap_or(&[]);
    let raw_edges = snap
        .get("edges")
        .and_then(Value::as_array)
        .map(Vec::as_slice)
        .unwrap_or(&[]);

    let mut nodes_out = Vec::with_capacity(raw_nodes.len());
    let mut pain_count = 0usize;
    for (idx, item) in raw_nodes.iter().enumerate() {
        let Some(arr) = item.as_array() else {
            continue;
        };
        let domain_id = lookup(&domains, arr.first());
        let local_id = arr
            .get(1)
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_owned();
        let revision_id = arr
            .get(2)
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_owned();
        let is_current = arr.get(3).and_then(Value::as_bool).unwrap_or(true);
        let family = lookup(&families, arr.get(4));
        let kind = lookup(&record_kinds, arr.get(5));
        let authority_status = lookup(&lifecycles, arr.get(6));
        let access_tier = lookup(&access_tiers, arr.get(7));
        let title_raw = arr.get(8).and_then(Value::as_str).unwrap_or_default();
        let title = if title_raw.is_empty() {
            local_id.clone()
        } else {
            title_raw.to_owned()
        };
        let payload_digest = arr
            .get(9)
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_owned();
        let payload_length = arr.get(10).and_then(Value::as_u64).unwrap_or(0);

        if kind.eq_ignore_ascii_case("pain_signal") || kind.to_ascii_lowercase().contains("pain") {
            pain_count += 1;
        }

        let material = json!([&domain_id, &local_id, &revision_id]);
        let key = format!(
            "research:{}",
            blake3::hash(material.to_string().as_bytes()).to_hex()
        );
        let handle = json!({
            "origin": &domain_id,
            "reference": {
                "key": { "domain_id": &domain_id, "local_id": &local_id },
                "revision_id": &revision_id
            }
        })
        .to_string();
        let status_tag = if is_current { "current" } else { "historical" };
        let summary = format!("{domain_id}/{local_id}@{revision_id} ({family} · {status_tag})");

        nodes_out.push(ResearchGraphNode {
            id: (idx as u64) + 1,
            key,
            kind,
            title,
            authority_status,
            summary,
            evidence_sha256: (!payload_digest.is_empty()).then_some(payload_digest),
            linked_artifact_id: Some(handle),
            domain_id,
            local_id,
            revision_id,
            is_current,
            family,
            access_tier,
            payload_length,
        });
    }

    let mut edges_out = Vec::with_capacity(raw_edges.len());
    for item in raw_edges {
        let Some(arr) = item.as_array() else {
            continue;
        };
        let Some(from_idx) = arr.first().and_then(Value::as_u64).map(|v| v as usize) else {
            continue;
        };
        let Some(to_idx) = arr.get(1).and_then(Value::as_u64).map(|v| v as usize) else {
            continue;
        };
        let (Some(src), Some(dst)) = (nodes_out.get(from_idx), nodes_out.get(to_idx)) else {
            continue;
        };
        let relation = lookup(&relation_kinds, arr.get(2));
        let relation_id = arr
            .get(3)
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_owned();
        let rationale = arr
            .get(4)
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_owned();
        let created_commit_id = match arr.get(5) {
            Some(Value::Number(_)) => lookup(&commit_ids, arr.get(5)),
            Some(Value::String(s)) => s.clone(),
            _ => String::new(),
        };
        edges_out.push(ResearchGraphEdge {
            source_key: src.key.clone(),
            target_key: dst.key.clone(),
            relation,
            relation_id,
            rationale,
            created_commit_id,
            provider_tool: "orraenix::graph_snapshot".to_string(),
            relation_origin: "recorded_memory_relation".to_string(),
        });
    }

    let v3_count = nodes_out.len().saturating_sub(pain_count);
    let generation_commit_id = snap
        .get("generation_commit_id")
        .and_then(Value::as_str)
        .unwrap_or("unknown")
        .to_owned();
    let total_authorized_nodes = snap
        .get("total_authorized_nodes")
        .and_then(Value::as_u64)
        .map(|v| v as usize)
        .unwrap_or(nodes_out.len());
    let total_authorized_edges = snap
        .get("total_authorized_edges")
        .and_then(Value::as_u64)
        .map(|v| v as usize)
        .unwrap_or(edges_out.len());
    let truncated = snap
        .get("truncated")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let semantics = snap
        .get("semantics")
        .and_then(Value::as_str)
        .unwrap_or("recorded_relations_not_entailment")
        .to_owned();

    finalize_research_graph(
        nodes_out,
        edges_out,
        latency_ms,
        v3_count,
        pain_count,
        generation_commit_id,
        domains,
        total_authorized_nodes,
        total_authorized_edges,
        truncated,
        semantics,
        "orraenix::graph_snapshot".to_string(),
    )
}

fn is_allowed_research_key(key: &str, namespace: Option<&str>) -> bool {
    let trimmed = key.trim();
    if trimmed.is_empty() || trimmed.starts_with("custody:") {
        return false;
    }
    if let Some(ns) = namespace.map(|s| s.trim().to_ascii_lowercase()) {
        if ns == "custody" {
            return false;
        }
    }
    trimmed.starts_with("research:") || trimmed.starts_with("agent:pain:")
}

fn insert_research_node(
    node_map: &mut HashMap<String, ResearchGraphNode>,
    ordered_keys: &mut Vec<String>,
    raw: &Value,
    force_pain: bool,
) {
    let Some(key) = raw.get("key").and_then(Value::as_str).map(str::trim) else {
        return;
    };
    let ns = raw.get("namespace").and_then(Value::as_str);
    if !is_allowed_research_key(key, ns) || node_map.contains_key(key) {
        return;
    }
    let kind = if force_pain || key.starts_with("agent:pain:") {
        "pain_signal".to_string()
    } else {
        raw.get("kind")
            .and_then(Value::as_str)
            .unwrap_or("research")
            .to_string()
    };
    let authority_status = if force_pain || key.starts_with("agent:pain:") {
        "pain_signal".to_string()
    } else {
        raw.get("authority_status")
            .and_then(Value::as_str)
            .unwrap_or("proposed")
            .to_string()
    };
    let summary_src = raw
        .get("summary")
        .and_then(Value::as_str)
        .or_else(|| raw.get("lesson").and_then(Value::as_str))
        .unwrap_or("");
    let title_src = raw.get("title").and_then(Value::as_str).unwrap_or(key);

    let id = (ordered_keys.len() as u64) + 1;
    ordered_keys.push(key.to_string());
    node_map.insert(
        key.to_string(),
        ResearchGraphNode {
            id,
            key: key.to_string(),
            kind,
            title: title_src.to_string(),
            authority_status,
            summary: summary_src.to_string(),
            evidence_sha256: raw
                .get("evidence_sha256")
                .and_then(Value::as_str)
                .map(ToString::to_string),
            linked_artifact_id: raw
                .get("linked_artifact_id")
                .and_then(Value::as_str)
                .map(ToString::to_string),
            domain_id: raw
                .get("domain_id")
                .and_then(Value::as_str)
                .unwrap_or("library")
                .to_string(),
            local_id: raw
                .get("local_id")
                .and_then(Value::as_str)
                .unwrap_or(key)
                .to_string(),
            revision_id: raw
                .get("revision_id")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_string(),
            is_current: raw.get("is_current").and_then(Value::as_bool).unwrap_or(true),
            family: raw
                .get("family")
                .and_then(Value::as_str)
                .unwrap_or("scientific")
                .to_string(),
            access_tier: raw
                .get("access_tier")
                .and_then(Value::as_str)
                .unwrap_or("domain_shared")
                .to_string(),
            payload_length: raw
                .get("payload_length")
                .and_then(Value::as_u64)
                .unwrap_or(0),
        },
    );
}

pub fn build_research_graph_snapshot(
    v3_nodes: &[Value],
    pain_signals: &[Value],
    lineage_batches: &[Value],
    latency_ms: u64,
) -> ResearchGraphData {
    let mut node_map: HashMap<String, ResearchGraphNode> = HashMap::new();
    let mut ordered_keys: Vec<String> = Vec::new();
    let mut raw_edges: Vec<ResearchGraphEdge> = Vec::new();
    let mut edge_dedupe: HashSet<(String, String, String)> = HashSet::new();

    for n in v3_nodes {
        insert_research_node(&mut node_map, &mut ordered_keys, n, false);
    }
    let v3_count = ordered_keys.len();

    for p in pain_signals {
        insert_research_node(&mut node_map, &mut ordered_keys, p, true);
        if let (Some(pain_key), Some(targets)) = (
            p.get("key").and_then(Value::as_str),
            p.get("metadata")
                .and_then(|m| m.get("targets"))
                .and_then(Value::as_array),
        ) {
            for t in targets {
                if let Some(tk) = t.as_str() {
                    if is_allowed_research_key(tk, None) {
                        let k = (pain_key.to_string(), tk.to_string(), "pain_for".to_string());
                        if edge_dedupe.insert(k) {
                            raw_edges.push(ResearchGraphEdge {
                                source_key: pain_key.to_string(),
                                target_key: tk.to_string(),
                                relation: "pain_for".to_string(),
                                relation_id: String::new(),
                                rationale: String::new(),
                                created_commit_id: String::new(),
                                provider_tool: "kammi_v3::pain_target".to_string(),
                                relation_origin: "recorded_pain_target".to_string(),
                            });
                        }
                    }
                }
            }
        }
    }
    let pain_count = ordered_keys.len().saturating_sub(v3_count);

    for batch in lineage_batches {
        let start_key = batch
            .get("start_key")
            .and_then(Value::as_str)
            .unwrap_or("")
            .trim();
        let Some(hits) = batch.get("hits").and_then(Value::as_array) else {
            continue;
        };
        for hit in hits {
            let Some(node) = hit.get("node") else {
                continue;
            };
            insert_research_node(&mut node_map, &mut ordered_keys, node, false);
            let Some(target_key) = node.get("key").and_then(Value::as_str).map(str::trim) else {
                continue;
            };
            let rel = hit
                .get("via_edge")
                .and_then(|e| e.get("kind").or_else(|| e.get("relation")))
                .and_then(Value::as_str)
                .unwrap_or("relates_to");
            let src = hit
                .get("via_edge")
                .and_then(|e| e.get("source_key"))
                .and_then(Value::as_str)
                .unwrap_or(start_key)
                .trim();
            let dst = hit
                .get("via_edge")
                .and_then(|e| e.get("target_key"))
                .and_then(Value::as_str)
                .unwrap_or(target_key)
                .trim();
            if is_allowed_research_key(src, None)
                && is_allowed_research_key(dst, None)
                && src != dst
            {
                let dedupe_key = (src.to_string(), dst.to_string(), rel.to_string());
                if edge_dedupe.insert(dedupe_key) {
                    raw_edges.push(ResearchGraphEdge {
                        source_key: src.to_string(),
                        target_key: dst.to_string(),
                        relation: rel.to_string(),
                        relation_id: hit
                            .get("via_edge")
                            .and_then(|e| e.get("relation_id"))
                            .and_then(Value::as_str)
                            .unwrap_or_default()
                            .to_string(),
                        rationale: hit
                            .get("via_edge")
                            .and_then(|e| e.get("rationale"))
                            .and_then(Value::as_str)
                            .unwrap_or_default()
                            .to_string(),
                        created_commit_id: hit
                            .get("via_edge")
                            .and_then(|e| e.get("created_commit_id"))
                            .and_then(Value::as_str)
                            .unwrap_or_default()
                            .to_string(),
                        provider_tool: hit
                            .get("via_edge")
                            .and_then(|e| e.get("provider_tool"))
                            .and_then(Value::as_str)
                            .unwrap_or("kammi_v3::lineage")
                            .to_string(),
                        relation_origin: hit
                            .get("via_edge")
                            .and_then(|e| e.get("relation_origin"))
                            .and_then(Value::as_str)
                            .unwrap_or("recorded_lineage_edge")
                            .to_string(),
                    });
                }
            }
        }
    }

    let nodes_out: Vec<ResearchGraphNode> = ordered_keys
        .iter()
        .filter_map(|k| node_map.remove(k))
        .collect();
    let total_n = nodes_out.len();
    let total_e = raw_edges.len();
    finalize_research_graph(
        nodes_out,
        raw_edges,
        latency_ms,
        v3_count,
        pain_count,
        "legacy".to_string(),
        vec!["library".to_string()],
        total_n,
        total_e,
        false,
        "recorded_relations_not_entailment".to_string(),
        "kammi_v3::lineage".to_string(),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn snapshot_excludes_custody_and_validates_with_lineage_and_pain() {
        let v3 = vec![
            json!({
                "key": "research:phoenix-qps-revc",
                "namespace": "research",
                "kind": "experiment",
                "title": "QPS RevC",
                "authority_status": "proposed",
                "summary": "Gate C NO-GO"
            }),
            json!({
                "key": "custody:v1-terminal-freeze",
                "namespace": "custody",
                "kind": "receipt",
                "title": "FORBIDDEN"
            }),
        ];
        let pains = vec![json!({
            "key": "agent:pain:qps-prefill-parity",
            "namespace": "agent",
            "title": "Prefill parity regression",
            "summary": "L1 vs L0 drift",
            "metadata": { "targets": ["research:phoenix-qps-revc"] }
        })];
        let lineage = vec![json!({
            "start_key": "research:phoenix-qps-revc",
            "hits": [{
                "depth": 1,
                "via_edge": { "kind": "produced", "source_key": "research:phoenix-qps-revc", "target_key": "research:qps-receipt" },
                "node": {
                    "key": "research:qps-receipt",
                    "namespace": "research",
                    "kind": "receipt",
                    "title": "QPS Closeout Receipt",
                    "authority_status": "verified",
                    "summary": "Exact hash verified"
                }
            }]
        })];

        let data = build_research_graph_snapshot(&v3, &pains, &lineage, 42);
        assert!(data.nodes.iter().all(|n| !n.key.starts_with("custody:")));
        assert_eq!(data.nodes.len(), 3);
        assert_eq!(data.edges.len(), 2);
        assert!(data.snapshot.validate().is_ok());
        for lane in data.manifold_positions.iter() {
            assert_eq!(lane.len(), 3);
            assert!(lane.iter().all(|p| p.position.iter().all(|v| v.is_finite())));
        }
    }

    #[test]
    fn orraenix_columnar_snapshot_decodes_provenance_and_six_manifolds() {
        let snap = json!({
            "schema": "orraenix.graph_snapshot/v1",
            "unchanged": false,
            "generation_commit_id": "c-test-001",
            "domains": ["library", "notebook"],
            "semantics": "recorded_relations_not_entailment",
            "total_authorized_nodes": 3,
            "total_authorized_edges": 2,
            "node_offset": 0,
            "truncated": true,
            "families": ["scientific", "collaborative", "source"],
            "record_kinds": ["run", "note", "artifact"],
            "lifecycles": ["proposed", "verified"],
            "access_tiers": ["domain_shared"],
            "relation_kinds": ["derived_from", "produced"],
            "commit_ids": ["c-test-001"],
            "nodes": [
                [0, "run-1", "rev-1", true, 0, 0, 0, 0, "Run 1", "aaaa", 128],
                [1, "note-1", "rev-2", false, 1, 1, 0, 0, "Note 1", "bbbb", 64],
                [0, "art-1", "rev-3", true, 2, 2, 1, 0, "Artifact 1", "cccc", 256]
            ],
            "edges": [
                [1, 0, 0, "rel-1", "Note derived from run", 0],
                [0, 2, 1, "rel-2", "Run produced artifact", 0]
            ]
        });
        let data = build_research_graph_from_orraenix_snapshot(&snap, 17);
        assert_eq!(data.generation_commit_id, "c-test-001");
        assert!(data.truncated);
        assert_eq!(data.nodes.len(), 3);
        assert_eq!(data.edges.len(), 2);
        assert_eq!(data.nodes[1].domain_id, "notebook");
        assert!(!data.nodes[1].is_current);
        assert_eq!(data.edges[0].relation_id, "rel-1");
        assert_eq!(data.edges[0].rationale, "Note derived from run");
        assert_eq!(data.edges[0].created_commit_id, "c-test-001");
        assert_eq!(data.edges[0].provider_tool, "orraenix::graph_snapshot");
        assert_eq!(data.edges[0].relation_origin, "recorded_memory_relation");
        let counts = data.relation_kind_counts();
        assert_eq!(
            counts,
            vec![
                ("derived_from".into(), "orraenix::graph_snapshot".into(), 1),
                ("produced".into(), "orraenix::graph_snapshot".into(), 1),
            ]
        );
        assert!(data.snapshot.validate().is_ok());
        for m in Manifold::ALL {
            let lane = &data.manifold_positions[manifold_index(m)];
            assert_eq!(lane.len(), 3);
            assert!(lane.iter().all(|p| p.position.iter().all(|v| v.is_finite())));
        }
    }
}
