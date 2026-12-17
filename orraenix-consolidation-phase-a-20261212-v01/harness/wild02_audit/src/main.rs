use kammi_hybrid_runtime::generation::GenerationStore;
use serde_json::json;
use sha2::{Digest, Sha256};
use hashbrown::HashMap;
use std::path::PathBuf;

fn digest_lines(lines: impl IntoIterator<Item = String>) -> String {
    let mut h = Sha256::new();
    for line in lines {
        h.update((line.len() as u64).to_le_bytes());
        h.update(line.as_bytes());
    }
    format!("{:x}", h.finalize())
}

fn edge_line(edge: &phoenix_wild_02::proof_graph::TypedEdge) -> String {
    format!(
        "{}|{}|{:?}|{}|{:016x}|{}",
        edge.from_id,
        edge.to_id,
        edge.kind,
        edge.accepted,
        edge.score.to_bits(),
        edge.reject_reasons.join("\u{1f}")
    )
}

fn text_index_hash(map: &HashMap<String, Vec<u64>>) -> String {
    let mut keys: Vec<_> = map.keys().collect();
    keys.sort();
    digest_lines(keys.into_iter().map(|key| {
        let values = map[key].iter().map(u64::to_string).collect::<Vec<_>>().join(",");
        format!("{key}\u{1e}{values}")
    }))
}

fn graph_report(store_path: &str) -> serde_json::Value {
    let loaded = GenerationStore::new(PathBuf::from(store_path))
        .open_current()
        .expect("validated generation open failed");
    let graph = &loaded.wild02_graph;
    let ordered_edges: Vec<String> = graph.all_edges.iter().map(edge_line).collect();
    let mut set_edges = ordered_edges.clone();
    set_edges.sort();

    let mut node_ids: Vec<_> = graph.nodes.keys().copied().collect();
    node_ids.sort_unstable();
    let node_lines = node_ids.into_iter().map(|id| {
        let node = &graph.nodes[&id];
        let mut domain_sig: Vec<_> = node.domain_sig.iter().cloned().collect();
        domain_sig.sort();
        let discourse = &node.discourse;
        let validity = node.validity.as_ref().map(|v| json!({"from_ms": v.from_ms, "to_ms": v.to_ms}));
        let value = json!({
            "id": node.id,
            "org_namespace": node.org_namespace,
            "source_bucket": node.source_bucket,
            "domain_sig": domain_sig,
            "discourse": {
                "asserted_clauses": &discourse.asserted_clauses,
                "refuted_or_quoted_clauses": &discourse.refuted_or_quoted_clauses,
                "is_unratified_or_draft": discourse.is_unratified_or_draft,
                "is_partial_pending": discourse.is_partial_pending,
                "is_revocation_bulletin": discourse.is_revocation_bulletin,
                "is_retroactive_correction": discourse.is_retroactive_correction,
                "is_negative_ruling": discourse.is_negative_ruling,
                "is_affirmative_ruling": discourse.is_affirmative_ruling,
                "is_cutover_notice": discourse.is_cutover_notice,
                "is_superseded_or_expired": discourse.is_superseded_or_expired,
                "aliases": &discourse.aliases,
                "preconditions": discourse.preconditions.iter().map(|p| (&p.key, &p.value)).collect::<Vec<_>>(),
                "concept_ngrams": &discourse.concept_ngrams,
            },
            "validity": validity,
            "asserted_at_ms": node.asserted_at_ms,
            "codes": &node.codes,
            "entities": &node.entities,
            "is_authoritative": node.is_authoritative,
        });
        serde_json::to_string(&value).expect("node JSON serialization")
    });

    let mut adj_ids: Vec<_> = graph.adj.keys().copied().collect();
    adj_ids.sort_unstable();
    let mut adj_ordered = Vec::new();
    let mut adj_set = Vec::new();
    for id in adj_ids {
        for edge in &graph.adj[&id] {
            let line = edge_line(edge);
            adj_ordered.push(format!("{id}|{line}"));
            adj_set.push(format!("{id}|{line}"));
        }
    }
    adj_set.sort();

    let mut counter_keys: Vec<_> = graph.counterevidence_by_target.keys().copied().collect();
    counter_keys.sort_unstable();
    let counter_lines = counter_keys.into_iter().map(|key| {
        let values = graph.counterevidence_by_target[&key].iter().map(u64::to_string).collect::<Vec<_>>().join(",");
        format!("{key}|{values}")
    });

    json!({
        "generation_id": loaded.manifest.generation_id,
        "corpus_snapshot_sha256": loaded.manifest.corpus_snapshot_sha256,
        "node_count": graph.nodes.len(),
        "all_edge_count": graph.all_edges.len(),
        "accepted_edge_count": graph.all_edges.iter().filter(|e| e.accepted).count(),
        "ordered_edge_sha256": digest_lines(ordered_edges),
        "edge_set_sha256": digest_lines(set_edges),
        "node_record_sha256": digest_lines(node_lines),
        "adjacency_order_sha256": digest_lines(adj_ordered),
        "adjacency_set_sha256": digest_lines(adj_set),
        "counterevidence_sha256": digest_lines(counter_lines),
        "code_index_sha256": text_index_hash(&graph.code_to_nodes),
        "alias_index_sha256": text_index_hash(&graph.alias_to_nodes),
        "concept_index_sha256": text_index_hash(&graph.concept_to_nodes),
        "entity_index_sha256": text_index_hash(&graph.entity_to_nodes),
        "build_nanos": graph.build_nanos,
        "estimated_memory_bytes": graph.estimated_memory_bytes,
    })
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() != 3 {
        eprintln!("usage: orraenix-wild02-audit <store-a> <store-b>");
        std::process::exit(2);
    }
    let a = graph_report(&args[1]);
    let b = graph_report(&args[2]);
    println!("{}", json!({"a": a, "b": b}));
}
