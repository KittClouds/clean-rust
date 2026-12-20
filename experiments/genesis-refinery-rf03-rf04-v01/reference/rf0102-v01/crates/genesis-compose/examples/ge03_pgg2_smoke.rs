use genesis_compose::traverse_pinned;
use genesis_graph::{GraphAutomaton, GraphEdge, GraphWorkspace, SearchStatus, TraversalBudget};
use genesis_phoenix_adapter::Pgg2Fixture;
use genesis_types::{AutomatonState, RelationType};

struct StructuralContainment;

impl GraphAutomaton for StructuralContainment {
    fn transition(&self, state: AutomatonState, edge: GraphEdge) -> Option<AutomatonState> {
        match (state.0, edge.relation) {
            (0, RelationType::DocumentContainsChapter) => Some(AutomatonState(1)),
            (1, RelationType::ChapterContainsParagraph) => Some(AutomatonState(2)),
            _ => None,
        }
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let fixture = Pgg2Fixture::open_selected_r05_entity_candidate()?;
    let stats = fixture.stats();
    let binding = fixture.binding();
    let graph = fixture.build_transient_csr()?;
    let start = (fixture.root_node(), AutomatonState(0));
    let mut workspace = GraphWorkspace::default();
    let trace = traverse_pinned(
        &graph,
        &StructuralContainment,
        &[start],
        None,
        TraversalBudget::new(100_000, 20_000, 20_000, 128),
        &mut workspace,
    )?;
    if trace.query_environment != binding.environment {
        return Err("graph trace environment differs from the pinned PGG2".into());
    }
    println!(
        "fixture_sha256={:02x?}; nodes={}; structural_edges={}; source_nodes={}; edges_examined={}; product_states={}; status={:?}; topology_revision={}; authority_revision={}; production_modified=false; cross_substrate_identity_inferred=false",
        binding.file_sha256,
        stats.node_count,
        stats.structural_edge_count,
        fixture.structural_source_nodes().count(),
        trace.edges_examined,
        trace.states_discovered,
        trace.status,
        trace.query_environment.topology.revision,
        trace.query_environment.authority.revision,
    );
    if matches!(trace.status, SearchStatus::Incomplete(_)) {
        return Err("pinned PGG2 smoke traversal hit a declared budget".into());
    }
    Ok(())
}
