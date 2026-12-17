use graph_model::{EdgeId, EdgeVisual, GraphRevision, GraphSnapshot, NodeId, NodeVisual};
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::f32::consts::TAU;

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
}

#[derive(Clone, Debug)]
pub struct ResearchGraphEdge {
    pub source_key: String,
    pub target_key: String,
    pub relation: String,
}

#[derive(Clone, Debug)]
pub struct ResearchGraphData {
    pub nodes: Vec<ResearchGraphNode>,
    pub edges: Vec<ResearchGraphEdge>,
    pub snapshot: GraphSnapshot,
    pub latency_ms: u64,
    pub v3_count: usize,
    pub pain_count: usize,
}

fn node_color_and_radius(kind: &str, authority: &str) -> ([f32; 4], f32, f32) {
    let k = kind.trim().to_ascii_lowercase();
    let a = authority.trim().to_ascii_lowercase();
    if k.contains("pain") || a.contains("pain") {
        // Coral red for empirical pain signals
        ([0.95, 0.36, 0.36, 1.0], 13.5, -28.0)
    } else if a == "verified" || a == "governing" {
        // Emerald green for verified/governing research records
        ([0.22, 0.88, 0.68, 1.0], 15.0, 28.0)
    } else if k == "receipt" || k == "artifact" {
        // Warm gold for deliverables/receipts
        ([0.92, 0.74, 0.30, 1.0], 10.5, -6.0)
    } else {
        // Cyan-teal for experiments & hypotheses
        ([0.32, 0.76, 0.96, 1.0], 12.5, 6.0)
    }
}

fn edge_color(relation: &str) -> [f32; 4] {
    let rel = relation.trim().to_ascii_lowercase();
    if rel.contains("pain") {
        [0.95, 0.42, 0.42, 0.88]
    } else if rel == "produced" {
        [0.34, 0.88, 0.70, 0.82]
    } else if rel == "derived_from" {
        [0.42, 0.78, 0.98, 0.80]
    } else if rel == "contradicts" || rel == "supersedes" {
        [0.96, 0.68, 0.30, 0.85]
    } else {
        [0.52, 0.64, 0.62, 0.65]
    }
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
    let (_color, _, _) = node_color_and_radius(&kind, &authority_status);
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
                    });
                }
            }
        }
    }

    // Build deterministic 3D layered coordinates + Visual buffers
    let total = ordered_keys.len().max(1);
    let mut nodes_out = Vec::with_capacity(ordered_keys.len());
    let mut visual_nodes = Vec::with_capacity(ordered_keys.len());
    let mut key_to_id: HashMap<String, NodeId> = HashMap::with_capacity(ordered_keys.len());

    for (idx, key) in ordered_keys.iter().enumerate() {
        let Some(node) = node_map.remove(key) else {
            continue;
        };
        let (color, radius, z_layer) = node_color_and_radius(&node.kind, &node.authority_status);
        let ring = if node.kind == "pain_signal" {
            430.0
        } else if node.authority_status == "verified" || node.authority_status == "governing" {
            165.0
        } else if node.kind == "artifact" || node.kind == "receipt" {
            340.0
        } else {
            255.0 + ((idx % 3) as f32) * 32.0
        };
        let angle = (idx as f32 / total as f32) * TAU;
        let x = ring * angle.cos();
        let y = ring * angle.sin();
        let node_id = NodeId(node.id);
        key_to_id.insert(node.key.clone(), node_id);
        visual_nodes.push(NodeVisual {
            id: node_id,
            position: [x, y, z_layer],
            radius,
            color,
            kind: 0,
            flags: 0,
        });
        nodes_out.push(node);
    }

    let mut edges_out = Vec::new();
    let mut visual_edges = Vec::new();
    for e in raw_edges {
        let (Some(&src), Some(&dst)) = (key_to_id.get(&e.source_key), key_to_id.get(&e.target_key))
        else {
            continue;
        };
        if src == dst {
            continue;
        }
        let eid = EdgeId((visual_edges.len() as u64) + 1);
        visual_edges.push(EdgeVisual {
            id: eid,
            source: src,
            target: dst,
            width: 2.0,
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
        latency_ms,
        v3_count,
        pain_count,
    }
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
    }
}
