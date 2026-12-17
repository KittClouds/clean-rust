use std::collections::BTreeMap;

use foundry_catalog::CatalogStore;
use foundry_contract::{Digest, GenerationId, SourceError, WorktreeId};
use foundry_resolution::{BuildProvenanceMap, ResolvedFileUnit, resolve_workspace_graph};
use serde::{Deserialize, Serialize};

use crate::adjacency::ComputationalGraph;

pub const FDR06_CONSUMER_ID: &str = "foundry-fdr06-graph";

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum ChangeImpactClass {
    WhitespaceOrDocOnly,
    BodyChanged,
    SignatureOrImportChanged,
    FileDeleted,
    EnvironmentChanged,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ReactiveUpdateReceipt {
    pub previous_generation: GenerationId,
    pub new_generation: GenerationId,
    pub impact_class: ChangeImpactClass,
    pub files_reprocessed: usize,
    pub nodes: usize,
    pub edges: usize,
    pub seal: Digest,
}

/// Manages reactive incremental graph updates synchronized to FDR-02 `CatalogStore` watermarks.
pub struct ReactiveGraphEngine {
    pub env_digest: Digest,
    pub provenance: BuildProvenanceMap,
    pub units: BTreeMap<(String, String), ResolvedFileUnit>, // (worktree_id, file_path)
    pub active_graph: ComputationalGraph,
}

impl ReactiveGraphEngine {
    pub fn build_initial(
        env_digest: Digest,
        provenance: BuildProvenanceMap,
        initial_units: Vec<ResolvedFileUnit>,
        source_gen: GenerationId,
        catalog: Option<&CatalogStore>,
    ) -> Result<Self, SourceError> {
        let mut units = BTreeMap::new();
        for u in initial_units {
            units.insert((u.worktree_id.0.clone(), u.file_path.clone()), u);
        }
        let unit_slice: Vec<ResolvedFileUnit> = units.values().cloned().collect();
        let resolved = resolve_workspace_graph(&unit_slice, &provenance);
        let graph = ComputationalGraph::from_resolved(GenerationId(1), None, env_digest, resolved);
        if let Some(cat) = catalog {
            cat.update_consumer_watermark(FDR06_CONSUMER_ID, source_gen, 0)?;
        }
        Ok(Self {
            env_digest,
            provenance,
            units,
            active_graph: graph,
        })
    }

    pub fn apply_file_update(
        &mut self,
        worktree_id: &WorktreeId,
        file_path: &str,
        new_unit: Option<ResolvedFileUnit>,
        source_gen: GenerationId,
        catalog: Option<&CatalogStore>,
    ) -> Result<ReactiveUpdateReceipt, SourceError> {
        let key = (worktree_id.0.clone(), file_path.to_owned());
        let prev_opt = self.units.get(&key);

        let impact_class = match (prev_opt, &new_unit) {
            (Some(_), None) => {
                self.units.remove(&key);
                ChangeImpactClass::FileDeleted
            }
            (Some(old), Some(new)) if old.structural_fingerprint == new.structural_fingerprint => {
                // Only comments/whitespace/byte offsets shifted
                self.units.insert(key, new.clone());
                ChangeImpactClass::WhitespaceOrDocOnly
            }
            (Some(old), Some(new)) if old.imports == new.imports && signatures_equal(old, new) => {
                self.units.insert(key, new.clone());
                ChangeImpactClass::BodyChanged
            }
            (_, Some(new)) => {
                self.units.insert(key, new.clone());
                ChangeImpactClass::SignatureOrImportChanged
            }
            (None, None) => ChangeImpactClass::WhitespaceOrDocOnly,
        };

        let prev_gen = self.active_graph.generation;
        let next_gen = GenerationId(prev_gen.0 + 1);
        let unit_slice: Vec<ResolvedFileUnit> = self.units.values().cloned().collect();
        let resolved = resolve_workspace_graph(&unit_slice, &self.provenance);
        let new_graph = ComputationalGraph::from_resolved(
            next_gen,
            Some(prev_gen),
            self.env_digest,
            resolved,
        );
        if let Some(cat) = catalog {
            cat.update_consumer_watermark(FDR06_CONSUMER_ID, source_gen, next_gen.0)?;
        }
        let receipt = ReactiveUpdateReceipt {
            previous_generation: prev_gen,
            new_generation: next_gen,
            impact_class,
            files_reprocessed: 1,
            nodes: new_graph.nodes.len(),
            edges: new_graph.outgoing_edges.len(),
            seal: new_graph.seal,
        };
        self.active_graph = new_graph;
        Ok(receipt)
    }
}

fn signatures_equal(a: &ResolvedFileUnit, b: &ResolvedFileUnit) -> bool {
    if a.nodes.len() != b.nodes.len() {
        return false;
    }
    a.nodes.iter().zip(b.nodes.iter()).all(|(x, y)| {
        x.kind == y.kind && x.qualified_name == y.qualified_name && x.signature == y.signature
    })
}
