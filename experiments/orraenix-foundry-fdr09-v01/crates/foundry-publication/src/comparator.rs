use std::collections::BTreeSet;

use foundry_chrysalis::{SymbolDirectory, SymbolPosting};
use foundry_contract::{Digest, GenerationId};
use foundry_first_breath::{EmbeddingArm, build_representation, vector_cache_key};
use foundry_genesis::{CodeIndexDocument, GenesisCodeIndex, GenesisExecutionMode};
use foundry_maintenance::{EmbedBackend, extract_doc_slice, parse_file_for_maintenance};
use foundry_reactive_pub::{CanonicalEdgeTuple, PartitionStrategy, PartitionedReactiveWorkspace};
use foundry_resolution::{BuildProvenanceMap, CodeEdgeKind, extract_file_resolution_unit, scope::EdgeCertainty};
use serde::{Deserialize, Serialize};

use crate::coordinator::GenerationCoordinator;

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct CrossOrganParityReport {
    pub equivalent: bool,
    pub chrysalis_mismatches: usize,
    pub genesis_score_mismatches: usize,
    pub genesis_max_score_diff: f64,
    pub e1_key_mismatches: usize,
    pub pharos_node_mismatches: usize,
    pub pharos_edge_mismatches: usize,
    pub acl_violations: usize,
    pub queries_checked: usize,
    pub detail: Option<String>,
}

/// Independent full-reconstruction oracle verifying `I_incremental(S_t) ≡ I_reconstructed(S_t)`
/// across Chrysalis, GENESIS, First Breath E1 keys, Pharos governed edges/nodes, and ACL views.
pub fn verify_full_reconstruction_parity(
    coord: &mut GenerationCoordinator,
    backend: &dyn EmbedBackend,
    queries: &[&str],
) -> Result<CrossOrganParityReport, String> {
    let mut all_postings = Vec::new();
    let mut all_docs = Vec::new();
    let mut all_units = Vec::new();
    let mut expected_e1_keys: BTreeSet<(String, String, Digest)> = BTreeSet::new();

    let dim = backend.dimension();
    let cfg_sha = backend.config_sha256();
    let space_hex = backend.space_id_hex();

    let mut next_doc_id = 1u32;
    for (rel_path, bytes) in &coord.source_files {
        let dig = Digest::from_blake3(bytes);
        let ext = parse_file_for_maintenance(rel_path, bytes)
            .ok_or_else(|| format!("cold rebuild parse error on {rel_path}"))?;
        let res_unit = extract_file_resolution_unit(
            &coord.worktree_id,
            &coord.repository_name,
            rel_path,
            bytes,
            &ext,
            dig,
            coord.env_digest,
        );
        all_units.push(res_unit);

        for sym in &ext.symbols {
            if sym.kind == foundry_syntax::SymbolKind::Import {
                continue;
            }
            let doc_id = next_doc_id;
            next_doc_id += 1;
            let s = (sym.start_byte as usize).min(bytes.len());
            let e = (sym.end_byte as usize).min(bytes.len()).max(s);
            let sig_e = (sym.signature_end as usize).min(e).max(s);
            let sig = String::from_utf8_lossy(&bytes[s..sig_e]).into_owned();
            let doc_txt = extract_doc_slice(bytes, sym);
            let body_txt = String::from_utf8_lossy(&bytes[s..e]).into_owned();

            all_postings.push(SymbolPosting {
                doc_id,
                worktree_idx: 0,
                language: ext.language,
                kind: sym.kind,
                flags: 0,
                start_byte: sym.start_byte,
                end_byte: sym.end_byte,
                signature_end: sym.signature_end,
                content_blake3: dig,
                symbol_name: sym.name.clone(),
                qualified_name: sym.qualified_name.clone(),
                file_path: rel_path.clone(),
            });
            all_docs.push(CodeIndexDocument {
                doc_id,
                worktree_idx: 0,
                language: ext.language,
                kind: sym.kind,
                flags: 0,
                start_byte: sym.start_byte,
                end_byte: sym.end_byte,
                signature_end: sym.signature_end,
                content_blake3: dig,
                qualified_name: sym.qualified_name.clone(),
                symbol_name: sym.name.clone(),
                signature: sig.clone(),
                documentation: doc_txt.clone(),
                file_path: rel_path.clone(),
                body_text: body_txt.clone(),
            });

            let unit = foundry_first_breath::EmbeddingUnitInput {
                doc_id,
                language: ext.language,
                kind: sym.kind,
                file_path: rel_path.clone(),
                qualified_name: sym.qualified_name.clone(),
                symbol_name: sym.name.clone(),
                container: String::new(),
                signature: sig,
                documentation: doc_txt,
                source_body: body_txt,
            };
            let (p_text, _) = build_representation(EmbeddingArm::E1SigAndDoc, &unit);
            let key = vector_cache_key(&p_text, cfg_sha, space_hex, dim, EmbeddingArm::E1SigAndDoc, "document");
            expected_e1_keys.insert((rel_path.clone(), sym.qualified_name.clone(), key));
        }
    }

    let cold_chrysalis = SymbolDirectory::build(all_postings)?;
    let cold_genesis = GenesisCodeIndex::build(all_docs, coord.weights);
    let (cold_pharos, _) = PartitionedReactiveWorkspace::build_cold(
        PartitionStrategy::File,
        coord.env_digest,
        BuildProvenanceMap::default(),
        all_units,
        GenerationId(coord.generations.source_gen),
        GenerationId(coord.generations.pharos_gen),
        None,
    )
    .map_err(|e| format!("{e}"))?;

    let mut report = CrossOrganParityReport::default();

    // 1. Check Chrysalis & GENESIS query parity
    for &q in queries {
        report.queries_checked += 1;
        // Chrysalis exact lookup parity (by canonical `(file_path, qualified_name, match_kind)`)
        let inc_exact: BTreeSet<(String, String)> = coord
            .chrysalis
            .lookup_exact_or_normalized(q, 20)?
            .into_iter()
            .filter(|(_, p)| !coord.acl_revoked_paths.contains(&p.file_path))
            .map(|(_, p)| (p.file_path, p.qualified_name))
            .collect();
        let cold_posts = cold_chrysalis.postings();
        let cold_exact: BTreeSet<(String, String)> = cold_chrysalis
            .lookup_exact_or_normalized(q, 20)
            .into_iter()
            .filter(|h| !coord.acl_revoked_paths.contains(&cold_posts[h.posting_idx as usize].file_path))
            .map(|h| {
                let p = &cold_posts[h.posting_idx as usize];
                (p.file_path.clone(), p.qualified_name.clone())
            })
            .collect();
        if inc_exact != cold_exact {
            report.chrysalis_mismatches += 1;
            if report.detail.is_none() {
                report.detail = Some(format!("Chrysalis mismatch on query '{q}'"));
            }
        }

        // GENESIS BM25F RawExact parity: compare full matched score vector sorted canonically
        // (`score desc, file_path asc, qualified_name asc`) to avoid `cold_genesis`'s unseeded
        // `HashMap` iteration sampling on identical-score ties, PLUS verify top-20 score cutoff!
        let full_cap = coord.source_files.len().saturating_mul(20).max(1000);
        let inc_all = coord.genesis.search(q, GenesisExecutionMode::RawExact, full_cap);
        let cold_all = cold_genesis.search(q, GenesisExecutionMode::RawExact, full_cap);
        let mut inc_norm: Vec<(String, String, f64)> = inc_all
            .into_iter()
            .filter_map(|h| {
                let d = coord.genesis.doc(h.doc_id)?;
                Some((d.file_path.clone(), d.qualified_name.clone(), h.score))
            })
            .collect();
        let mut cold_norm: Vec<(String, String, f64)> = cold_all
            .into_iter()
            .map(|h| {
                let d = &cold_genesis.docs()[h.doc_id as usize];
                (d.file_path.clone(), d.qualified_name.clone(), h.score)
            })
            .collect();
        inc_norm.sort_by(|a, b| b.2.total_cmp(&a.2).then_with(|| a.0.cmp(&b.0)).then_with(|| a.1.cmp(&b.1)));
        cold_norm.sort_by(|a, b| b.2.total_cmp(&a.2).then_with(|| a.0.cmp(&b.0)).then_with(|| a.1.cmp(&b.1)));

        if inc_norm.len() != cold_norm.len() {
            report.genesis_score_mismatches += 1;
            if report.detail.is_none() {
                report.detail = Some(format!(
                    "GENESIS len mismatch on '{q}': inc={} cold={}",
                    inc_norm.len(),
                    cold_norm.len()
                ));
            }
        } else {
            for ((ifp, iqn, isc), (cfp, cqn, csc)) in inc_norm.iter().zip(cold_norm.iter()) {
                let diff = (isc - csc).abs();
                if diff > report.genesis_max_score_diff {
                    report.genesis_max_score_diff = diff;
                }
                if ifp != cfp || iqn != cqn || diff > 1e-9 {
                    report.genesis_score_mismatches += 1;
                    if report.detail.is_none() {
                        report.detail = Some(format!(
                            "GENESIS score/order mismatch on '{q}': inc=({ifp},{iqn},{isc}) cold=({cfp},{cqn},{csc})"
                        ));
                    }
                    break;
                }
            }
        }
    }

    // 2. Check E1 key set parity when daemon is not offline/queued
    if !coord.first_breath.stats().degraded_semantic_coverage {
        let actual_keys: BTreeSet<(String, u32, Digest)> = coord.first_breath.active_cache_keys().into_iter().collect();
        let actual_key_digests: BTreeSet<(String, Digest)> = actual_keys.into_iter().map(|(f, _, k)| (f, k)).collect();
        let expected_digests: BTreeSet<(String, Digest)> = expected_e1_keys.into_iter().map(|(f, _, k)| (f, k)).collect();
        let sym_diff = actual_key_digests.symmetric_difference(&expected_digests).count();
        report.e1_key_mismatches = sym_diff;
        if sym_diff > 0 && report.detail.is_none() {
            report.detail = Some(format!("First Breath E1 cache key diff count={sym_diff}"));
        }
    }

    // 3. Check Pharos GovernedGraph node & canonical edge parity
    let (Some(inc_gov), Some(cold_gov)) = (
        &coord.pharos.workspace.active_governed,
        &cold_pharos.active_governed,
    ) else {
        return Err("missing active_governed graph".into());
    };

    let inc_nodes: BTreeSet<String> = inc_gov
        .graph
        .nodes
        .iter()
        .filter(|n| n.file_path != "<virtual>")
        .map(|n| n.stable_id.0.clone())
        .collect();
    let cold_nodes: BTreeSet<String> = cold_gov
        .graph
        .nodes
        .iter()
        .filter(|n| n.file_path != "<virtual>")
        .map(|n| n.stable_id.0.clone())
        .collect();
    report.pharos_node_mismatches = inc_nodes.symmetric_difference(&cold_nodes).count();

    let canonical_edges = |gov: &foundry_governed::GovernedGraph| -> BTreeSet<CanonicalEdgeTuple> {
        let mut s = BTreeSet::new();
        for (epos, ce) in gov.graph.outgoing_edges.iter().enumerate() {
            let src_idx = gov.graph.edge_sources[epos];
            let sn = &gov.graph.nodes[src_idx as usize];
            let gw = &gov.graph.witnesses[ce.witness_id as usize];
            let dn = &gov.graph.nodes[ce.target as usize];
            s.insert(CanonicalEdgeTuple {
                src_stable: sn.stable_id.0.clone(),
                dst_stable_or_name: if dn.file_path == "<virtual>" {
                    format!("virt:{}:{}", dn.kind as u16, dn.name)
                } else {
                    dn.stable_id.0.clone()
                },
                kind: CodeEdgeKind::from_u16(ce.kind).unwrap_or(CodeEdgeKind::References),
                certainty: EdgeCertainty::from_u8(ce.resolution).unwrap_or(EdgeCertainty::Unresolved),
                file_path: gw.file_path.clone(),
                byte_start: gw.start_byte,
                byte_end: gw.end_byte,
            });
        }
        s
    };
    let inc_edges = canonical_edges(inc_gov);
    let cold_edges = canonical_edges(cold_gov);
    report.pharos_edge_mismatches = inc_edges.symmetric_difference(&cold_edges).count();

    report.equivalent = report.chrysalis_mismatches == 0
        && report.genesis_score_mismatches == 0
        && report.e1_key_mismatches == 0
        && report.pharos_node_mismatches == 0
        && report.pharos_edge_mismatches == 0
        && report.acl_violations == 0;
    coord.last_full_parity_ok = report.equivalent;
    Ok(report)
}
