use genesis_graph::{
    traverse, BreadthFirst, GraphAutomaton, GraphWorkspace, ReadOnlyGraphProvider, SearchStatus,
    TraversalBudget, TraversalVisit,
};
use genesis_types::{AutomatonState, NodeId, PinnedQueryEnvironment};

use crate::CompositionError;

/// Owned, bounded traversal receipt with topology and authority snapshots pinned together.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct GraphTrace {
    pub query_environment: PinnedQueryEnvironment,
    pub status: SearchStatus,
    pub edges_examined: u64,
    pub states_discovered: usize,
    pub visits: Box<[TraversalVisit]>,
}

/// Run the frozen breadth-first traversal over an immutable provider, and require the provider
/// to identify the topology/authority pair actually held for this query. The trace is context for
/// inspection only; it is not used to infer a mapping to retrieved documents or witness entities.
pub fn traverse_pinned<G, A>(
    graph: &G,
    automaton: &A,
    starts: &[(NodeId, AutomatonState)],
    target: Option<(NodeId, AutomatonState)>,
    budget: TraversalBudget,
    workspace: &mut GraphWorkspace,
) -> Result<GraphTrace, CompositionError>
where
    G: ReadOnlyGraphProvider,
    A: GraphAutomaton,
{
    let result = traverse(
        graph,
        automaton,
        &BreadthFirst,
        starts,
        target,
        budget,
        workspace,
    )
    .map_err(CompositionError::Traversal)?;
    let query_environment = result
        .query_environment
        .ok_or(CompositionError::UnpinnedGraphProvider)?;
    Ok(GraphTrace {
        query_environment,
        status: result.status,
        edges_examined: result.edges_examined,
        states_discovered: result.states_discovered,
        visits: result.visits.to_vec().into_boxed_slice(),
    })
}
