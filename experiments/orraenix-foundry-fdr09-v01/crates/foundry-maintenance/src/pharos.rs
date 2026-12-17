use std::collections::BTreeSet;

use foundry_contract::{Digest, GenerationId, SourceError};
use foundry_governed::GovernedCatalogObserver;
use foundry_reactive_pub::{FileKey, PartitionPublishStats, PartitionStrategy, PartitionedReactiveWorkspace};
use foundry_resolution::{BuildProvenanceMap, ResolvedFileUnit};
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct PharosWorkCounters {
    pub changed_files: u64,
    pub parsed_files: u64,
    pub resolved_files: u64,
    pub recomputed_nodes: u64,
    pub recomputed_edges: u64,
    pub reused_partitions: u64,
    pub rebuilt_partitions: u64,
    pub last_incremental_ms: f64,
}

/// Differential Pharos graph maintainer inheriting `PartitionedReactiveWorkspace` and `GovernedGraph`.
pub struct PharosMaintainer {
    pub workspace: PartitionedReactiveWorkspace,
    pub graph_generation: u64,
    pub counters: PharosWorkCounters,
}

impl PharosMaintainer {
    pub fn build_cold(
        strategy: PartitionStrategy,
        env_digest: Digest,
        provenance: BuildProvenanceMap,
        initial_units: Vec<ResolvedFileUnit>,
        source_gen: GenerationId,
        observer: Option<&GovernedCatalogObserver<'_>>,
    ) -> Result<(Self, PartitionPublishStats), SourceError> {
        let mut init_resolved = initial_units.len() as u64;
        let (ws, stats) = PartitionedReactiveWorkspace::build_cold(
            strategy,
            env_digest,
            provenance,
            initial_units,
            source_gen,
            GenerationId(1),
            observer,
        )?;
        if stats.total_partitions == 0 {
            init_resolved = 0;
        }
        let counters = PharosWorkCounters {
            changed_files: init_resolved,
            parsed_files: init_resolved,
            resolved_files: init_resolved,
            recomputed_nodes: stats.recomputed_nodes as u64,
            recomputed_edges: stats.recomputed_edges as u64,
            reused_partitions: stats.reused_partitions as u64,
            rebuilt_partitions: stats.rebuilt_partitions as u64,
            last_incremental_ms: stats.incremental_wall_ms,
        };
        Ok((
            Self {
                workspace: ws,
                graph_generation: 1,
                counters,
            },
            stats,
        ))
    }

    pub fn apply_incremental(
        &mut self,
        mutations: Vec<(FileKey, Option<ResolvedFileUnit>)>,
        source_gen: GenerationId,
        observer: Option<&GovernedCatalogObserver<'_>>,
        parsed_file_count: u64,
    ) -> Result<(PartitionPublishStats, BTreeSet<FileKey>), SourceError> {
        let mut_len = mutations.len() as u64;
        let next_gen = self.graph_generation + 1;
        let (stats, affected) = self.workspace.apply_mutations_incremental(
            mutations,
            source_gen,
            GenerationId(next_gen),
            observer,
        )?;
        self.graph_generation = next_gen;
        self.counters.changed_files += mut_len;
        self.counters.parsed_files += parsed_file_count;
        self.counters.resolved_files += affected.len() as u64;
        self.counters.recomputed_nodes += stats.recomputed_nodes as u64;
        self.counters.recomputed_edges += stats.recomputed_edges as u64;
        self.counters.reused_partitions += stats.reused_partitions as u64;
        self.counters.rebuilt_partitions += stats.rebuilt_partitions as u64;
        self.counters.last_incremental_ms = stats.incremental_wall_ms;
        Ok((stats, affected))
    }
}
