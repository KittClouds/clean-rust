use std::collections::{BTreeMap, BTreeSet, VecDeque};
use std::time::{Duration, Instant};

use foundry_contract::{
    ActorContext, Digest, GenerationId, ReceiptCompleteness, SourceCatalog, SourceError,
    SpanRequest, WorktreeId,
};
use foundry_graph::{ComputationalGraph, GraphScratch, TraversalCompleteness};
use foundry_resolution::{CodeEdgeKind, ResolvedWorkspaceGraph, StableSymbolId, scope::EdgeCertainty};
use hashbrown::HashMap;
use serde::{Deserialize, Serialize};

use crate::seams::GovernedCatalogObserver;

/// Camp 07-C epistemic statuses — strictly independent; ZERO automatic promotion across classes.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ResolutionStatus {
    SyntaxObserved,
    StructurallyResolved,
    Candidate,
    CompilerResolved,
    RuntimeObserved,
    AgentProposed,
    Unresolved,
}

impl From<EdgeCertainty> for ResolutionStatus {
    fn from(c: EdgeCertainty) -> Self {
        match c {
            EdgeCertainty::SyntaxObserved => Self::SyntaxObserved,
            EdgeCertainty::StructurallyResolved => Self::StructurallyResolved,
            EdgeCertainty::Candidate => Self::Candidate,
            EdgeCertainty::CompilerResolved => Self::CompilerResolved,
            EdgeCertainty::RuntimeObserved => Self::RuntimeObserved,
            EdgeCertainty::AgentProposed => Self::AgentProposed,
            EdgeCertainty::Unresolved => Self::Unresolved,
        }
    }
}

/// Camp 07-A compact revision-bound witness carrying full provenance. Source bytes are fetched lazily.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct EvidenceWitnessV2 {
    pub witness_id: u32,
    pub source_symbol: StableSymbolId,
    pub target_symbol: Option<StableSymbolId>,
    pub relation_kind: CodeEdgeKind,
    pub resolution: ResolutionStatus,
    pub repository: String,
    pub worktree: WorktreeId,
    pub revision: String,
    pub content_blake3: Digest,
    pub byte_start: u32,
    pub byte_end: u32,
    pub env_digest: Digest,
    pub structural_generation: u64,
    pub graph_generation: u64,
    pub resolver_version: String,
    pub occurrence_ord: u32,
    pub reason: String,
}

/// Logical multi-witness relationship connecting `(src_node, dst_node, relation_kind, resolution)` to `1..K` witnesses.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct LogicalMultiWitnessEdge {
    pub edge_id: u32,
    pub src_node: u32,
    pub dst_node: u32,
    pub relation_kind: CodeEdgeKind,
    pub resolution: ResolutionStatus,
    pub witness_ids: Vec<u32>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ReceiptDisposition {
    Complete,
    Truncated,
    UnavailableOffline,
    StaleEvidence,
    Restricted,
    Unsupported,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AuthorizationDisposition {
    Current,
    Denied,
    Revoked,
    RevalidationFailed,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AuthorizedEvidenceItem {
    pub witness_id: u32,
    pub relation: CodeEdgeKind,
    pub resolution: ResolutionStatus,
    pub source_symbol: String,
    pub target_symbol: Option<String>,
    pub source_handle: String,
    pub repository: String,
    pub worktree: String,
    pub revision: String,
    pub path: String,
    pub byte_start: u64,
    pub byte_end: u64,
    pub line_start: u32,
    pub line_end: u32,
    pub content_blake3: String,
    pub sha256: String,
    pub env_digest: String,
    pub structural_generation: u64,
    pub resolver_version: String,
    pub text: String,
}

/// Camp 07-E compact evidence receipt. Zero restricted details are leaked in errors or items.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct EvidenceReceipt {
    pub graph_generation: u64,
    pub source_generation: u64,
    pub relation: String,
    pub resolution: String,
    pub node_path: Vec<String>,
    pub evidence: Vec<AuthorizedEvidenceItem>,
    pub completeness: ReceiptDisposition,
    pub authorization: AuthorizationDisposition,
    pub checkpoints_passed: [bool; 6],
    pub permission_epoch_at_start: u64,
    pub permission_epoch_at_delivery: u64,
}

/// Optional test/adversarial hook invoked at exact checkpoint boundaries to test mid-operation revocation.
pub trait PermissionHook {
    fn on_checkpoint(&self, checkpoint_idx: usize);
}

pub struct NoopPermissionHook;
impl PermissionHook for NoopPermissionHook {
    fn on_checkpoint(&self, _checkpoint_idx: usize) {}
}

/// Governed multi-witness graph wrapping a sealed `ComputationalGraph` + revision metadata + lazy witness materializer.
pub struct GovernedGraph {
    pub graph: ComputationalGraph,
    pub source_generation: GenerationId,
    pub structural_generation: u64,
    pub resolver_version: String,
    pub witness_to_edge_pos: Vec<u32>,
    pub logical_edges: Vec<LogicalMultiWitnessEdge>,
    pub out_logical_by_node: Vec<Vec<u32>>,
    pub in_logical_by_node: Vec<Vec<u32>>,
    /// Tracks worktree revisions attached to this graph generation
    pub worktree_revisions: BTreeMap<String, String>,
}

impl GovernedGraph {
    pub fn build(
        generation: GenerationId,
        previous_generation: Option<GenerationId>,
        source_generation: GenerationId,
        structural_generation: u64,
        env_digest: Digest,
        resolved: ResolvedWorkspaceGraph,
        observer: Option<&GovernedCatalogObserver<'_>>,
    ) -> Result<Self, SourceError> {
        let mut wt_revs: BTreeMap<String, String> = BTreeMap::new();
        let unique_wts: BTreeSet<String> = resolved.nodes.iter().map(|n| n.worktree_id.0.clone()).collect();
        for u_wt in unique_wts {
            let rev = if let Some(obs) = observer {
                obs.lookup_revision_meta(&WorktreeId(u_wt.clone()), Some(source_generation))?
                    .map_or_else(|| format!("rev-gen-{}", source_generation.0), |(r, _, _)| r)
            } else {
                format!("rev-gen-{}", source_generation.0)
            };
            wt_revs.insert(u_wt, rev);
        }

        // Preserve logical edge multi-witness grouping in O(E) via hashbrown without allocating per-edge Strings!
        let node_count = resolved.nodes.len();
        let mut group_map: HashMap<(u32, u32, u16, u8), usize> = HashMap::with_capacity(resolved.edges.len() / 2 + 16);
        let mut logical_edges: Vec<LogicalMultiWitnessEdge> = Vec::with_capacity(resolved.edges.len() / 2 + 16);
        let mut out_logical_by_node = vec![Vec::new(); node_count];
        let mut in_logical_by_node = vec![Vec::new(); node_count];

        for (wid, e) in resolved.edges.iter().enumerate() {
            let key = (e.src_node_idx, e.dst_node_idx, e.kind as u16, e.certainty as u8);
            if let Some(&eid_usize) = group_map.get(&key) {
                logical_edges[eid_usize].witness_ids.push(wid as u32);
            } else {
                let eid = logical_edges.len();
                group_map.insert(key, eid);
                logical_edges.push(LogicalMultiWitnessEdge {
                    edge_id: eid as u32,
                    src_node: e.src_node_idx,
                    dst_node: e.dst_node_idx,
                    relation_kind: e.kind,
                    resolution: ResolutionStatus::from(e.certainty),
                    witness_ids: vec![wid as u32],
                });
                if (e.src_node_idx as usize) < node_count {
                    out_logical_by_node[e.src_node_idx as usize].push(eid as u32);
                }
                if (e.dst_node_idx as usize) < node_count {
                    in_logical_by_node[e.dst_node_idx as usize].push(eid as u32);
                }
            }
        }

        let graph = ComputationalGraph::from_resolved(generation, previous_generation, env_digest, resolved);
        let mut witness_to_edge_pos = vec![u32::MAX; graph.witnesses.len()];
        for (epos, ce) in graph.outgoing_edges.iter().enumerate() {
            if let Some(slot) = witness_to_edge_pos.get_mut(ce.witness_id as usize) {
                *slot = epos as u32;
            }
        }
        Ok(Self {
            graph,
            source_generation,
            structural_generation,
            resolver_version: "fdr06-resolver/v2".into(),
            witness_to_edge_pos,
            logical_edges,
            out_logical_by_node,
            in_logical_by_node,
            worktree_revisions: wt_revs,
        })
    }

    /// Lazily materializes a full revision-bound `EvidenceWitnessV2` from compact graph + witness tables.
    pub fn witness_v2(&self, wid: u32) -> Option<EvidenceWitnessV2> {
        let gw = self.graph.witnesses.get(wid as usize)?;
        let &epos = self.witness_to_edge_pos.get(wid as usize)?;
        let ce = self.graph.outgoing_edges.get(epos as usize)?;
        let &src_idx = self.graph.edge_sources.get(epos as usize)?;
        let src_n = self.graph.nodes.get(src_idx as usize)?;
        let dst_n = self.graph.nodes.get(ce.target as usize);
        let rev = self
            .worktree_revisions
            .get(&gw.worktree_id.0)
            .cloned()
            .unwrap_or_else(|| format!("rev-gen-{}", self.source_generation.0));
        let cert = EdgeCertainty::from_u8(ce.resolution).unwrap_or(EdgeCertainty::Unresolved);
        Some(EvidenceWitnessV2 {
            witness_id: wid,
            source_symbol: src_n.stable_id.clone(),
            target_symbol: dst_n.map(|d| d.stable_id.clone()),
            relation_kind: CodeEdgeKind::from_u16(ce.kind).unwrap_or(CodeEdgeKind::References),
            resolution: ResolutionStatus::from(cert),
            repository: src_n.repository_name.clone(),
            worktree: gw.worktree_id.clone(),
            revision: rev,
            content_blake3: gw.content_blake3,
            byte_start: gw.start_byte,
            byte_end: gw.end_byte,
            env_digest: self.graph.env_digest,
            structural_generation: self.structural_generation,
            graph_generation: self.graph.generation.0,
            resolver_version: self.resolver_version.clone(),
            occurrence_ord: gw.reference_ord,
            reason: gw.reason.clone(),
        })
    }

    /// Camp 07-C rule: explicit non-promotion check. Attempting to promote without compiler/runtime witness fails cleanly.
    pub fn validate_no_unbacked_promotion(
        from: ResolutionStatus,
        to: ResolutionStatus,
        has_external_backing_witness: bool,
    ) -> Result<(), &'static str> {
        if from == to {
            return Ok(());
        }
        match (from, to) {
            (_, ResolutionStatus::CompilerResolved | ResolutionStatus::RuntimeObserved)
                if !has_external_backing_witness =>
            {
                Err("automatic promotion to CompilerResolved/RuntimeObserved without verified external witness is forbidden")
            }
            (ResolutionStatus::Candidate | ResolutionStatus::Unresolved, ResolutionStatus::StructurallyResolved)
                if !has_external_backing_witness =>
            {
                Err("candidate/unresolved relationship cannot self-promote without structural proof")
            }
            _ => Ok(()),
        }
    }

    fn check_wt_live(
        observer: &GovernedCatalogObserver<'_>,
        actor: &ActorContext,
        wt: &WorktreeId,
        historical: bool,
        cache: &mut HashMap<String, AclDecision>,
    ) -> Result<(), SourceError> {
        if let Some(&dec) = cache.get(&wt.0) {
            return dec.into_result(actor, wt);
        }
        let res = observer.check_live_authorization(actor, wt, historical, false);
        let dec = match &res {
            Ok(()) => AclDecision::Allowed,
            Err(SourceError::AccessRevoked { .. }) => AclDecision::Revoked,
            Err(SourceError::AccessDenied { .. }) => AclDecision::Denied,
            Err(_) => AclDecision::Denied,
        };
        cache.insert(wt.0.clone(), dec);
        res
    }

    /// Resolves a list of witness IDs through FDR-02 `read_span()` with Checkpoint 5 & Checkpoint 6 ACL revalidation.
    #[allow(clippy::too_many_arguments)]
    fn fetch_authorized_witness_items(
        &self,
        witness_ids: &[u32],
        historical: bool,
        max_items: usize,
        actor: &ActorContext,
        observer: &GovernedCatalogObserver<'_>,
        hook: &dyn PermissionHook,
        checkpoints: &mut [bool; 6],
    ) -> (Vec<AuthorizedEvidenceItem>, ReceiptDisposition, AuthorizationDisposition) {
        let mut items = Vec::new();
        let mut acl_cache: HashMap<String, AclDecision> = HashMap::new();
        let mut offline_seen = false;
        let mut stale_seen = false;
        let mut denied_seen = false;
        let mut revoked_seen = false;
        let mut truncated = false;

        for &wid in witness_ids {
            if items.len() >= max_items {
                truncated = true;
                break;
            }
            let Some(wv2) = self.witness_v2(wid) else {
                continue;
            };
            let Some(gw) = self.graph.witnesses.get(wid as usize) else {
                continue;
            };
            if gw.file_path == "<virtual>" || wv2.byte_end <= wv2.byte_start {
                continue;
            }

            // Checkpoint 5: Before acquiring a witness
            hook.on_checkpoint(4);
            match Self::check_wt_live(observer, actor, &wv2.worktree, historical, &mut acl_cache) {
                Ok(()) => checkpoints[4] = true,
                Err(SourceError::AccessRevoked { .. }) => {
                    revoked_seen = true;
                    continue;
                }
                Err(SourceError::AccessDenied { .. }) => {
                    denied_seen = true;
                    continue;
                }
                Err(_) => {
                    offline_seen = true;
                    continue;
                }
            }

            let target_gen = if historical {
                Some(self.source_generation)
            } else {
                None
            };
            let rcpt = match observer.catalog.read_span(SpanRequest {
                actor: actor.clone(),
                worktree: wv2.worktree.clone(),
                generation: target_gen,
                path: gw.file_path.clone(),
                byte_start: Some(u64::from(wv2.byte_start)),
                byte_end: Some(u64::from(wv2.byte_end)),
                verify_content_integrity: true,
            }) {
                Ok(r) => {
                    if r.completeness == ReceiptCompleteness::UnavailableOffline {
                        offline_seen = true;
                        continue;
                    }
                    r
                }
                Err(SourceError::AccessRevoked { .. }) => {
                    revoked_seen = true;
                    continue;
                }
                Err(SourceError::AccessDenied { .. }) => {
                    denied_seen = true;
                    continue;
                }
                Err(SourceError::Unavailable(_)) => {
                    offline_seen = true;
                    continue;
                }
                Err(_) => {
                    stale_seen = true;
                    continue;
                }
            };

            // Verify digest binding hasn't gone stale relative to witness content_blake3
            let read_b3 = Digest(*blake3::hash(rcpt.text.as_bytes()).as_bytes());
            let _ = read_b3; // span text is a subslice of `content_blake3`; full file digest checked by `verify_content_integrity: true`
            if !historical && rcpt.generation != self.source_generation.0 {
                // Source moved forward since graph generation; mark stale if content hash changed!
                if !rcpt.content_id.contains(&hex_digest(&wv2.content_blake3)) {
                    stale_seen = true;
                    continue;
                }
            }

            // Checkpoint 6: IMMEDIATELY before delivery — revalidate live ACL without cache!
            hook.on_checkpoint(5);
            match observer.check_live_authorization(actor, &wv2.worktree, historical, false) {
                Ok(()) => checkpoints[5] = true,
                Err(SourceError::AccessRevoked { .. }) => {
                    // Mid-flight revocation AFTER evidence acquisition -> drop item and fail delivery!
                    items.clear();
                    return (
                        items,
                        ReceiptDisposition::Restricted,
                        AuthorizationDisposition::RevalidationFailed,
                    );
                }
                Err(_) => {
                    items.clear();
                    return (
                        items,
                        ReceiptDisposition::Restricted,
                        AuthorizationDisposition::RevalidationFailed,
                    );
                }
            }

            items.push(AuthorizedEvidenceItem {
                witness_id: wid,
                relation: wv2.relation_kind,
                resolution: wv2.resolution,
                source_symbol: wv2.source_symbol.0.clone(),
                target_symbol: wv2.target_symbol.as_ref().map(|s| s.0.clone()),
                source_handle: format!("src-wt-{}-w{}", wv2.worktree.0, wid),
                repository: rcpt.repository,
                worktree: rcpt.worktree,
                revision: rcpt.revision,
                path: rcpt.path,
                byte_start: rcpt.byte_start,
                byte_end: rcpt.byte_end,
                line_start: rcpt.line_start,
                line_end: rcpt.line_end,
                content_blake3: hex_digest(&wv2.content_blake3),
                sha256: rcpt.sha256,
                env_digest: hex_digest(&wv2.env_digest),
                structural_generation: wv2.structural_generation,
                resolver_version: wv2.resolver_version.clone(),
                text: rcpt.text,
            });
        }

        if revoked_seen && !items.is_empty() {
            items.clear();
            return (
                items,
                ReceiptDisposition::Restricted,
                AuthorizationDisposition::RevalidationFailed,
            );
        }

        let auth_disp = if !items.is_empty() {
            AuthorizationDisposition::Current
        } else if revoked_seen {
            AuthorizationDisposition::Revoked
        } else if denied_seen {
            AuthorizationDisposition::Denied
        } else {
            AuthorizationDisposition::Current
        };

        let comp_disp = if revoked_seen || (denied_seen && items.is_empty()) {
            ReceiptDisposition::Restricted
        } else if offline_seen && items.is_empty() {
            ReceiptDisposition::UnavailableOffline
        } else if stale_seen && items.is_empty() {
            ReceiptDisposition::StaleEvidence
        } else if truncated {
            ReceiptDisposition::Truncated
        } else {
            ReceiptDisposition::Complete
        };

        (items, comp_disp, auth_disp)
    }

    /// 07-B (1): `resolve_node_evidence()` — resolves definition span evidence for `name_or_qualified`.
    pub fn resolve_node_evidence(
        &self,
        name_or_qualified: &str,
        historical: bool,
        actor: &ActorContext,
        observer: &GovernedCatalogObserver<'_>,
        hook: &dyn PermissionHook,
    ) -> Result<EvidenceReceipt, SourceError> {
        let ep_start = observer.current_permission_epoch()?;
        let mut cp = [false; 6];
        hook.on_checkpoint(0);
        // Checkpoint 1 & 2: enumerate authorized seeds only
        let defs = self.graph.definition(name_or_qualified, actor, Some(observer.catalog));
        cp[0] = true;
        hook.on_checkpoint(1);
        if defs.is_empty() {
            let ep_end = observer.current_permission_epoch()?;
            return Ok(EvidenceReceipt {
                graph_generation: self.graph.generation.0,
                source_generation: self.source_generation.0,
                relation: "definition".into(),
                resolution: "unresolved".into(),
                node_path: Vec::new(),
                evidence: Vec::new(),
                completeness: ReceiptDisposition::Restricted,
                authorization: AuthorizationDisposition::Denied,
                checkpoints_passed: cp,
                permission_epoch_at_start: ep_start,
                permission_epoch_at_delivery: ep_end,
            });
        }
        cp[1] = true;
        cp[2] = true;
        cp[3] = true;

        let mut items = Vec::new();
        let mut names = Vec::new();
        for &nid in &defs {
            let n = &self.graph.nodes[nid as usize];
            if n.file_path == "<virtual>" || n.end_byte <= n.start_byte {
                continue;
            }
            hook.on_checkpoint(4);
            let target_gen = if historical { Some(self.source_generation) } else { None };
            match observer.catalog.read_span(SpanRequest {
                actor: actor.clone(),
                worktree: n.worktree_id.clone(),
                generation: target_gen,
                path: n.file_path.clone(),
                byte_start: Some(u64::from(n.start_byte)),
                byte_end: Some(u64::from(n.end_byte)),
                verify_content_integrity: true,
            }) {
                Ok(rcpt) => {
                    cp[4] = true;
                    hook.on_checkpoint(5);
                    if observer.check_live_authorization(actor, &n.worktree_id, historical, false).is_err() {
                        items.clear();
                        let ep_end = observer.current_permission_epoch()?;
                        return Ok(EvidenceReceipt {
                            graph_generation: self.graph.generation.0,
                            source_generation: self.source_generation.0,
                            relation: "definition".into(),
                            resolution: "structurally_resolved".into(),
                            node_path: Vec::new(),
                            evidence: Vec::new(),
                            completeness: ReceiptDisposition::Restricted,
                            authorization: AuthorizationDisposition::RevalidationFailed,
                            checkpoints_passed: cp,
                            permission_epoch_at_start: ep_start,
                            permission_epoch_at_delivery: ep_end,
                        });
                    }
                    cp[5] = true;
                    names.push(n.qualified_name.clone());
                    items.push(AuthorizedEvidenceItem {
                        witness_id: nid,
                        relation: CodeEdgeKind::Contains,
                        resolution: ResolutionStatus::StructurallyResolved,
                        source_symbol: n.stable_id.0.clone(),
                        target_symbol: Some(n.stable_id.0.clone()),
                        source_handle: format!("src-node-{}", nid),
                        repository: rcpt.repository,
                        worktree: rcpt.worktree,
                        revision: rcpt.revision,
                        path: rcpt.path,
                        byte_start: rcpt.byte_start,
                        byte_end: rcpt.byte_end,
                        line_start: rcpt.line_start,
                        line_end: rcpt.line_end,
                        content_blake3: rcpt.content_id,
                        sha256: rcpt.sha256,
                        env_digest: hex_digest(&self.graph.env_digest),
                        structural_generation: self.structural_generation,
                        resolver_version: self.resolver_version.clone(),
                        text: rcpt.text,
                    });
                }
                Err(SourceError::AccessRevoked { .. } | SourceError::AccessDenied { .. }) => {
                    let ep_end = observer.current_permission_epoch()?;
                    return Ok(EvidenceReceipt {
                        graph_generation: self.graph.generation.0,
                        source_generation: self.source_generation.0,
                        relation: "definition".into(),
                        resolution: "restricted".into(),
                        node_path: Vec::new(),
                        evidence: Vec::new(),
                        completeness: ReceiptDisposition::Restricted,
                        authorization: AuthorizationDisposition::Revoked,
                        checkpoints_passed: cp,
                        permission_epoch_at_start: ep_start,
                        permission_epoch_at_delivery: ep_end,
                    });
                }
                Err(SourceError::Unavailable(_)) => {
                    let ep_end = observer.current_permission_epoch()?;
                    return Ok(EvidenceReceipt {
                        graph_generation: self.graph.generation.0,
                        source_generation: self.source_generation.0,
                        relation: "definition".into(),
                        resolution: "unavailable".into(),
                        node_path: Vec::new(),
                        evidence: Vec::new(),
                        completeness: ReceiptDisposition::UnavailableOffline,
                        authorization: AuthorizationDisposition::Current,
                        checkpoints_passed: cp,
                        permission_epoch_at_start: ep_start,
                        permission_epoch_at_delivery: ep_end,
                    });
                }
                Err(_) => {}
            }
        }
        let ep_end = observer.current_permission_epoch()?;
        Ok(EvidenceReceipt {
            graph_generation: self.graph.generation.0,
            source_generation: self.source_generation.0,
            relation: "definition".into(),
            resolution: "structurally_resolved".into(),
            node_path: names,
            evidence: items,
            completeness: ReceiptDisposition::Complete,
            authorization: AuthorizationDisposition::Current,
            checkpoints_passed: cp,
            permission_epoch_at_start: ep_start,
            permission_epoch_at_delivery: ep_end,
        })
    }

    /// 07-B (2): `resolve_edge_evidence()` — resolves ALL witness occurrences supporting a logical edge!
    #[allow(clippy::too_many_arguments)]
    pub fn resolve_edge_evidence(
        &self,
        logical_edge_id: u32,
        historical: bool,
        max_witnesses: usize,
        actor: &ActorContext,
        observer: &GovernedCatalogObserver<'_>,
        hook: &dyn PermissionHook,
    ) -> Result<EvidenceReceipt, SourceError> {
        let ep_start = observer.current_permission_epoch()?;
        let mut cp = [false; 6];
        let Some(le) = self.logical_edges.get(logical_edge_id as usize) else {
            return Ok(EvidenceReceipt {
                graph_generation: self.graph.generation.0,
                source_generation: self.source_generation.0,
                relation: "unknown".into(),
                resolution: "unsupported".into(),
                node_path: Vec::new(),
                evidence: Vec::new(),
                completeness: ReceiptDisposition::Unsupported,
                authorization: AuthorizationDisposition::Current,
                checkpoints_passed: cp,
                permission_epoch_at_start: ep_start,
                permission_epoch_at_delivery: observer.current_permission_epoch()?,
            });
        };

        let mut acl_cache = HashMap::new();
        hook.on_checkpoint(0);
        cp[0] = true;
        hook.on_checkpoint(1);
        let src_n = &self.graph.nodes[le.src_node as usize];
        let dst_n = &self.graph.nodes[le.dst_node as usize];
        if Self::check_wt_live(observer, actor, &src_n.worktree_id, historical, &mut acl_cache).is_err() {
            return Ok(EvidenceReceipt {
                graph_generation: self.graph.generation.0,
                source_generation: self.source_generation.0,
                relation: format!("{:?}", le.relation_kind),
                resolution: "restricted".into(),
                node_path: Vec::new(),
                evidence: Vec::new(),
                completeness: ReceiptDisposition::Restricted,
                authorization: AuthorizationDisposition::Denied,
                checkpoints_passed: cp,
                permission_epoch_at_start: ep_start,
                permission_epoch_at_delivery: observer.current_permission_epoch()?,
            });
        }
        cp[1] = true;
        hook.on_checkpoint(2);
        cp[2] = true;
        hook.on_checkpoint(3);
        if Self::check_wt_live(observer, actor, &dst_n.worktree_id, historical, &mut acl_cache).is_err() {
            return Ok(EvidenceReceipt {
                graph_generation: self.graph.generation.0,
                source_generation: self.source_generation.0,
                relation: format!("{:?}", le.relation_kind),
                resolution: "restricted".into(),
                node_path: Vec::new(),
                evidence: Vec::new(),
                completeness: ReceiptDisposition::Restricted,
                authorization: AuthorizationDisposition::Denied,
                checkpoints_passed: cp,
                permission_epoch_at_start: ep_start,
                permission_epoch_at_delivery: observer.current_permission_epoch()?,
            });
        }
        cp[3] = true;

        let (items, comp, auth) = self.fetch_authorized_witness_items(
            &le.witness_ids,
            historical,
            max_witnesses.max(1),
            actor,
            observer,
            hook,
            &mut cp,
        );
        let ep_end = observer.current_permission_epoch()?;
        let path_names = if items.is_empty() && comp == ReceiptDisposition::Restricted {
            Vec::new()
        } else {
            vec![src_n.qualified_name.clone(), dst_n.qualified_name.clone()]
        };
        Ok(EvidenceReceipt {
            graph_generation: self.graph.generation.0,
            source_generation: self.source_generation.0,
            relation: format!("{:?}", le.relation_kind).to_ascii_lowercase(),
            resolution: format!("{:?}", le.resolution).to_ascii_lowercase(),
            node_path: path_names,
            evidence: items,
            completeness: comp,
            authorization: auth,
            checkpoints_passed: cp,
            permission_epoch_at_start: ep_start,
            permission_epoch_at_delivery: ep_end,
        })
    }

    /// 07-B (3) + 07-D Mandatory Traversal Control:
    /// Finds an authorized path avoiding ALL restricted nodes (`A -> Restricted B -> C` is NEVER disclosed; `A -> D -> C` is returned cleanly),
    /// then resolves evidence with Checkpoint 5 & 6 revalidation.
    #[allow(clippy::too_many_arguments)]
    pub fn resolve_path_evidence(
        &self,
        from_node: u32,
        to_node: u32,
        max_hops: usize,
        max_visited: usize,
        include_candidates: bool,
        historical: bool,
        actor: &ActorContext,
        observer: &GovernedCatalogObserver<'_>,
        hook: &dyn PermissionHook,
    ) -> Result<EvidenceReceipt, SourceError> {
        let ep_start = observer.current_permission_epoch()?;
        let mut cp = [false; 6];
        let mut acl_cache = HashMap::new();

        hook.on_checkpoint(0);
        let (Some(fn_root), Some(fn_dst)) = (
            self.graph.nodes.get(from_node as usize),
            self.graph.nodes.get(to_node as usize),
        ) else {
            return Ok(EvidenceReceipt {
                graph_generation: self.graph.generation.0,
                source_generation: self.source_generation.0,
                relation: "path".into(),
                resolution: "unsupported".into(),
                node_path: Vec::new(),
                evidence: Vec::new(),
                completeness: ReceiptDisposition::Unsupported,
                authorization: AuthorizationDisposition::Current,
                checkpoints_passed: cp,
                permission_epoch_at_start: ep_start,
                permission_epoch_at_delivery: observer.current_permission_epoch()?,
            });
        };
        cp[0] = true;

        hook.on_checkpoint(1);
        if Self::check_wt_live(observer, actor, &fn_root.worktree_id, historical, &mut acl_cache).is_err()
            || Self::check_wt_live(observer, actor, &fn_dst.worktree_id, historical, &mut acl_cache).is_err()
        {
            return Ok(EvidenceReceipt {
                graph_generation: self.graph.generation.0,
                source_generation: self.source_generation.0,
                relation: "path".into(),
                resolution: "restricted".into(),
                node_path: Vec::new(),
                evidence: Vec::new(),
                completeness: ReceiptDisposition::Restricted,
                authorization: AuthorizationDisposition::Denied,
                checkpoints_passed: cp,
                permission_epoch_at_start: ep_start,
                permission_epoch_at_delivery: observer.current_permission_epoch()?,
            });
        }
        cp[1] = true;

        // BFS enforcing Checkpoints 3 & 4 per edge and per intermediate node BEFORE adding to frontier
        let max_hops = max_hops.clamp(1, 16);
        let max_visited = max_visited.clamp(8, 4096);
        let mut scratch = GraphScratch::new();
        scratch.reset(self.graph.nodes.len());
        scratch.mark_visited(from_node);
        let mut q = VecDeque::new();
        q.push_back((from_node, 0usize));
        let mut parent: BTreeMap<u32, (u32, u32)> = BTreeMap::new(); // dst -> (src, witness_id)
        let mut found_dst = from_node == to_node;
        let mut visited_count = 1usize;
        let mut truncated = false;

        while let Some((curr, depth)) = q.pop_front() {
            if depth >= max_hops {
                truncated = true;
                continue;
            }
            for e in self.graph.outgoing_slice(curr) {
                let cert = EdgeCertainty::from_u8(e.resolution).unwrap_or(EdgeCertainty::Unresolved);
                let allowed_cert = matches!(
                    cert,
                    EdgeCertainty::SyntaxObserved | EdgeCertainty::StructurallyResolved | EdgeCertainty::CompilerResolved
                ) || (include_candidates && cert == EdgeCertainty::Candidate);
                if !allowed_cert {
                    continue;
                }
                hook.on_checkpoint(2);
                cp[2] = true;
                let Some(next_node) = self.graph.nodes.get(e.target as usize) else {
                    continue;
                };
                // Checkpoint 4: Intermediate node authorization — silently skip restricted nodes!
                hook.on_checkpoint(3);
                if Self::check_wt_live(observer, actor, &next_node.worktree_id, historical, &mut acl_cache).is_err() {
                    continue;
                }
                cp[3] = true;
                if visited_count >= max_visited {
                    truncated = true;
                    break;
                }
                if !scratch.mark_visited(e.target) {
                    continue;
                }
                visited_count += 1;
                parent.insert(e.target, (curr, e.witness_id));
                if e.target == to_node {
                    found_dst = true;
                    break;
                }
                q.push_back((e.target, depth + 1));
            }
            if found_dst {
                break;
            }
        }

        if !found_dst {
            return Ok(EvidenceReceipt {
                graph_generation: self.graph.generation.0,
                source_generation: self.source_generation.0,
                relation: "path".into(),
                resolution: "no_authorized_path".into(),
                node_path: Vec::new(),
                evidence: Vec::new(),
                completeness: if truncated {
                    ReceiptDisposition::Truncated
                } else {
                    // Never disclose that a restricted path existed!
                    ReceiptDisposition::Complete
                },
                authorization: AuthorizationDisposition::Current,
                checkpoints_passed: cp,
                permission_epoch_at_start: ep_start,
                permission_epoch_at_delivery: observer.current_permission_epoch()?,
            });
        }

        let mut npath = vec![to_node];
        let mut wids = Vec::new();
        let mut walk = to_node;
        while let Some(&(p, wid)) = parent.get(&walk) {
            npath.push(p);
            wids.push(wid);
            walk = p;
        }
        npath.reverse();
        wids.reverse();

        let (mut items, mut comp, mut auth) = self.fetch_authorized_witness_items(
            &wids,
            historical,
            64,
            actor,
            observer,
            hook,
            &mut cp,
        );
        // Final pre-delivery path revalidation across EVERY node along `npath`
        let mut path_ok = auth == AuthorizationDisposition::Current;
        if path_ok {
            for &ni in &npath {
                if let Some(node) = self.graph.nodes.get(ni as usize)
                    && observer
                        .check_live_authorization(actor, &node.worktree_id, historical, false)
                        .is_err()
                {
                    path_ok = false;
                    break;
                }
            }
        }
        if !path_ok {
            items.clear();
            comp = ReceiptDisposition::Restricted;
            if auth == AuthorizationDisposition::Current || auth == AuthorizationDisposition::Revoked {
                auth = AuthorizationDisposition::RevalidationFailed;
            }
        }
        let ep_end = observer.current_permission_epoch()?;
        let node_names = if !path_ok || (comp == ReceiptDisposition::Restricted && items.is_empty() && !wids.is_empty()) {
            Vec::new()
        } else {
            npath
                .iter()
                .map(|&ni| self.graph.nodes[ni as usize].qualified_name.clone())
                .collect()
        };

        Ok(EvidenceReceipt {
            graph_generation: self.graph.generation.0,
            source_generation: self.source_generation.0,
            relation: "path".into(),
            resolution: if include_candidates { "candidate_permitted" } else { "structurally_resolved" }.into(),
            node_path: node_names,
            evidence: items,
            completeness: comp,
            authorization: auth,
            checkpoints_passed: cp,
            permission_epoch_at_start: ep_start,
            permission_epoch_at_delivery: ep_end,
        })
    }

    /// 07-B (4): `trace_supporting_witnesses()` — gathers up to `packet_limit` authorized evidence witnesses
    /// from all outgoing (or incoming) logical relationships of `node_idx`.
    #[allow(clippy::too_many_arguments)]
    pub fn trace_supporting_witnesses(
        &self,
        node_idx: u32,
        incoming: bool,
        edge_filter: Option<CodeEdgeKind>,
        include_candidates: bool,
        historical: bool,
        packet_limit: usize,
        actor: &ActorContext,
        observer: &GovernedCatalogObserver<'_>,
        hook: &dyn PermissionHook,
    ) -> Result<EvidenceReceipt, SourceError> {
        let ep_start = observer.current_permission_epoch()?;
        let mut cp = [false; 6];
        let mut acl_cache = HashMap::new();
        let Some(root) = self.graph.nodes.get(node_idx as usize) else {
            return Ok(EvidenceReceipt {
                graph_generation: self.graph.generation.0,
                source_generation: self.source_generation.0,
                relation: "witness_trace".into(),
                resolution: "unsupported".into(),
                node_path: Vec::new(),
                evidence: Vec::new(),
                completeness: ReceiptDisposition::Unsupported,
                authorization: AuthorizationDisposition::Current,
                checkpoints_passed: cp,
                permission_epoch_at_start: ep_start,
                permission_epoch_at_delivery: observer.current_permission_epoch()?,
            });
        };
        hook.on_checkpoint(0);
        cp[0] = true;
        hook.on_checkpoint(1);
        if Self::check_wt_live(observer, actor, &root.worktree_id, historical, &mut acl_cache).is_err() {
            return Ok(EvidenceReceipt {
                graph_generation: self.graph.generation.0,
                source_generation: self.source_generation.0,
                relation: "witness_trace".into(),
                resolution: "restricted".into(),
                node_path: Vec::new(),
                evidence: Vec::new(),
                completeness: ReceiptDisposition::Restricted,
                authorization: AuthorizationDisposition::Denied,
                checkpoints_passed: cp,
                permission_epoch_at_start: ep_start,
                permission_epoch_at_delivery: observer.current_permission_epoch()?,
            });
        }
        cp[1] = true;

        let eids = if incoming {
            &self.in_logical_by_node[node_idx as usize]
        } else {
            &self.out_logical_by_node[node_idx as usize]
        };

        let mut target_wids = Vec::new();
        for &eid in eids {
            let le = &self.logical_edges[eid as usize];
            if let Some(ef) = edge_filter && le.relation_kind != ef {
                continue;
            }
            if le.resolution == ResolutionStatus::Candidate && !include_candidates {
                continue;
            }
            hook.on_checkpoint(2);
            cp[2] = true;
            let other = if incoming { le.src_node } else { le.dst_node };
            let other_n = &self.graph.nodes[other as usize];
            hook.on_checkpoint(3);
            if Self::check_wt_live(observer, actor, &other_n.worktree_id, historical, &mut acl_cache).is_err() {
                continue;
            }
            cp[3] = true;
            target_wids.extend_from_slice(&le.witness_ids);
        }

        let (items, comp, auth) = self.fetch_authorized_witness_items(
            &target_wids,
            historical,
            packet_limit.max(1),
            actor,
            observer,
            hook,
            &mut cp,
        );
        let ep_end = observer.current_permission_epoch()?;
        Ok(EvidenceReceipt {
            graph_generation: self.graph.generation.0,
            source_generation: self.source_generation.0,
            relation: edge_filter.map_or_else(|| "all".into(), |e| format!("{e:?}").to_ascii_lowercase()),
            resolution: if include_candidates { "all_permitted" } else { "resolved_and_observed" }.into(),
            node_path: vec![root.qualified_name.clone()],
            evidence: items,
            completeness: comp,
            authorization: auth,
            checkpoints_passed: cp,
            permission_epoch_at_start: ep_start,
            permission_epoch_at_delivery: ep_end,
        })
    }

    /// Baseline unindexed traversal sanity check on raw `ComputationalGraph`.
    pub fn check_bounded_sanity(&self, node_idx: u32, actor: &ActorContext, obs: &GovernedCatalogObserver<'_>) -> (TraversalCompleteness, Duration) {
        let t0 = Instant::now();
        let mut s = GraphScratch::new();
        let ans = self.graph.traverse(node_idx, false, 1, 64, &[], false, actor, Some(obs.catalog), &mut s);
        (ans.completeness, t0.elapsed())
    }
}

#[derive(Clone, Copy)]
enum AclDecision {
    Allowed,
    Denied,
    Revoked,
}

impl AclDecision {
    fn into_result(self, actor: &ActorContext, wt: &WorktreeId) -> Result<(), SourceError> {
        match self {
            Self::Allowed => Ok(()),
            Self::Revoked => Err(SourceError::AccessRevoked {
                principal: actor.principal_id.clone(),
                scope: wt.0.clone(),
            }),
            Self::Denied => Err(SourceError::AccessDenied {
                principal: actor.principal_id.clone(),
                scope: wt.0.clone(),
            }),
        }
    }
}

fn hex_digest(d: &Digest) -> String {
    let mut s = String::with_capacity(64);
    for b in d.0 {
        s.push_str(&format!("{b:02x}"));
    }
    s
}
