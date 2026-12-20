use std::cell::Cell;
use std::ops::ControlFlow;

use genesis_graph::{
    traverse, BreadthFirst, CsrGraph, FrontierEntry, FrontierPolicy, GraphAutomaton, GraphEdge,
    GraphProviderError, GraphWorkspace, IncompleteReason, ReadOnlyGraphProvider, SearchStatus,
    TraversalBudget, TraversalError,
};
use genesis_types::{
    AuthoritySnapshotBinding, AutomatonState, Blake3Digest, EdgeId, GraphSnapshotBinding, NodeId,
    PinnedQueryEnvironment, RelationType,
};

struct KeepState;

impl GraphAutomaton for KeepState {
    fn transition(&self, state: AutomatonState, _edge: GraphEdge) -> Option<AutomatonState> {
        Some(state)
    }
}

struct RelationState;

impl GraphAutomaton for RelationState {
    fn transition(&self, _state: AutomatonState, edge: GraphEdge) -> Option<AutomatonState> {
        match edge.relation {
            RelationType::DependsOn => Some(AutomatonState(1)),
            RelationType::MemberOf => Some(AutomatonState(2)),
            _ => None,
        }
    }
}

fn edge(from: u64, to: u64, id: u64, relation: RelationType) -> GraphEdge {
    GraphEdge {
        from: NodeId(from),
        to: NodeId(to),
        edge_id: EdgeId(id),
        relation,
    }
}

fn budget(edges: u64, frontier: usize, states: usize, depth: u32) -> TraversalBudget {
    TraversalBudget::new(edges, frontier, states, depth)
}

#[test]
fn edge_budget_cutoff_is_stable_under_input_edge_order() {
    let nodes = [NodeId(1), NodeId(2), NodeId(3), NodeId(4)];
    let edges = [
        edge(1, 4, 4, RelationType::MemberOf),
        edge(1, 3, 3, RelationType::DependsOn),
        edge(1, 2, 2, RelationType::DependsOn),
    ];
    let first = CsrGraph::from_edges(&nodes, &edges).unwrap();
    let second = CsrGraph::from_edges(&nodes, &[edges[2], edges[0], edges[1]]).unwrap();
    let starts = [(NodeId(1), AutomatonState(0))];
    let mut left_workspace = GraphWorkspace::default();
    let mut right_workspace = GraphWorkspace::default();
    let left = traverse(
        &first,
        &KeepState,
        &BreadthFirst,
        &starts,
        None,
        budget(1, 8, 8, 8),
        &mut left_workspace,
    )
    .unwrap();
    let right = traverse(
        &second,
        &KeepState,
        &BreadthFirst,
        &starts,
        None,
        budget(1, 8, 8, 8),
        &mut right_workspace,
    )
    .unwrap();
    assert_eq!(
        left.status,
        SearchStatus::Incomplete(IncompleteReason::EdgeBudget)
    );
    assert_eq!(left.edges_examined, 1);
    assert_eq!(left.visits, right.visits);
    assert_eq!(left.states_discovered, right.states_discovered);
}

#[test]
fn visited_key_is_the_node_and_automaton_state_product() {
    let nodes = [NodeId(1), NodeId(2), NodeId(3)];
    let graph = CsrGraph::from_edges(
        &nodes,
        &[
            edge(1, 3, 1, RelationType::DependsOn),
            edge(2, 3, 2, RelationType::MemberOf),
        ],
    )
    .unwrap();
    let starts = [
        (NodeId(2), AutomatonState(0)),
        (NodeId(1), AutomatonState(0)),
    ];
    let mut workspace = GraphWorkspace::default();
    let result = traverse(
        &graph,
        &RelationState,
        &BreadthFirst,
        &starts,
        None,
        budget(20, 20, 20, 10),
        &mut workspace,
    )
    .unwrap();
    let states_at_three: Vec<_> = result
        .visits
        .iter()
        .filter(|visit| visit.node == NodeId(3))
        .map(|visit| visit.state)
        .collect();
    assert_eq!(states_at_three, [AutomatonState(1), AutomatonState(2)]);
}

#[test]
fn result_carries_topology_and_authority_pinned_together() {
    let environment = PinnedQueryEnvironment {
        topology: GraphSnapshotBinding {
            revision: 44,
            generation_hash: Blake3Digest([0x5a; 32]),
        },
        authority: AuthoritySnapshotBinding {
            revision: 12,
            generation_hash: Blake3Digest([0xa5; 32]),
        },
    };
    let graph = CsrGraph::from_edges_bound(&[NodeId(1)], &[], Some(environment)).unwrap();
    let starts = [(NodeId(1), AutomatonState(0))];
    let mut workspace = GraphWorkspace::default();
    let result = traverse(
        &graph,
        &KeepState,
        &BreadthFirst,
        &starts,
        None,
        budget(20, 20, 20, 10),
        &mut workspace,
    )
    .unwrap();
    assert_eq!(result.query_environment, Some(environment));
}

#[test]
fn non_breadth_first_policy_is_rejected_for_depth_dominance() {
    struct ReverseDepth;
    impl FrontierPolicy for ReverseDepth {
        fn priority(&self, entry: &FrontierEntry) -> i64 {
            entry.depth as i64
        }
    }
    let graph = CsrGraph::from_edges(&[NodeId(1)], &[]).unwrap();
    let starts = [(NodeId(1), AutomatonState(0))];
    let mut workspace = GraphWorkspace::default();
    let error = traverse(
        &graph,
        &KeepState,
        &ReverseDepth,
        &starts,
        None,
        budget(20, 20, 20, 10),
        &mut workspace,
    )
    .unwrap_err();
    assert_eq!(error, TraversalError::PolicyDoesNotPreserveShallowestFirst);
}

struct UnsortedProvider([GraphEdge; 2]);

impl ReadOnlyGraphProvider for UnsortedProvider {
    fn for_each_outgoing<F>(&self, node: NodeId, mut visitor: F) -> Result<(), GraphProviderError>
    where
        F: FnMut(GraphEdge) -> ControlFlow<()>,
    {
        for edge in self.0 {
            if edge.from == node && visitor(edge).is_break() {
                break;
            }
        }
        Ok(())
    }
}

#[test]
fn kernel_rejects_a_provider_that_breaks_canonical_order() {
    let graph = UnsortedProvider([
        edge(1, 3, 1, RelationType::MemberOf),
        edge(1, 2, 2, RelationType::DependsOn),
    ]);
    let starts = [(NodeId(1), AutomatonState(0))];
    let mut workspace = GraphWorkspace::default();
    let error = traverse(
        &graph,
        &KeepState,
        &BreadthFirst,
        &starts,
        None,
        budget(20, 20, 20, 10),
        &mut workspace,
    )
    .unwrap_err();
    assert_eq!(error, TraversalError::NonCanonicalNeighbors(NodeId(1)));
}

#[test]
fn frontier_and_depth_budgets_are_explicit_incomplete_results() {
    let nodes = [NodeId(1), NodeId(2), NodeId(3)];
    let graph = CsrGraph::from_edges(
        &nodes,
        &[
            edge(1, 2, 1, RelationType::DependsOn),
            edge(1, 3, 2, RelationType::DependsOn),
        ],
    )
    .unwrap();
    let starts = [(NodeId(1), AutomatonState(0))];
    let mut workspace = GraphWorkspace::default();
    let frontier_limited = traverse(
        &graph,
        &KeepState,
        &BreadthFirst,
        &starts,
        None,
        budget(20, 1, 20, 10),
        &mut workspace,
    )
    .unwrap();
    assert_eq!(
        frontier_limited.status,
        SearchStatus::Incomplete(IncompleteReason::FrontierBudget)
    );

    let depth_limited = traverse(
        &graph,
        &KeepState,
        &BreadthFirst,
        &starts,
        None,
        budget(20, 20, 20, 0),
        &mut workspace,
    )
    .unwrap();
    assert_eq!(
        depth_limited.status,
        SearchStatus::Incomplete(IncompleteReason::DepthBudget)
    );
}

struct TruncatedProvider(GraphEdge);

impl ReadOnlyGraphProvider for TruncatedProvider {
    fn for_each_outgoing<F>(&self, node: NodeId, mut visitor: F) -> Result<(), GraphProviderError>
    where
        F: FnMut(GraphEdge) -> ControlFlow<()>,
    {
        if self.0.from == node {
            let _ = visitor(self.0);
            return Err(GraphProviderError::IncompleteAdjacency);
        }
        Ok(())
    }
}

#[test]
fn provider_truncation_is_reported_as_incomplete_not_as_complete_exhaustion() {
    let graph = TruncatedProvider(edge(1, 2, 1, RelationType::DependsOn));
    let starts = [(NodeId(1), AutomatonState(0))];
    let mut workspace = GraphWorkspace::default();
    let result = traverse(
        &graph,
        &KeepState,
        &BreadthFirst,
        &starts,
        None,
        budget(20, 20, 20, 10),
        &mut workspace,
    )
    .unwrap();
    assert_eq!(
        result.status,
        SearchStatus::Incomplete(IncompleteReason::ProviderTruncated)
    );
    assert_eq!(result.edges_examined, 1);
}

struct ChangedRevisionProvider;

impl ReadOnlyGraphProvider for ChangedRevisionProvider {
    fn for_each_outgoing<F>(&self, _node: NodeId, _visitor: F) -> Result<(), GraphProviderError>
    where
        F: FnMut(GraphEdge) -> ControlFlow<()>,
    {
        Err(GraphProviderError::RevisionChanged)
    }
}

#[test]
fn provider_revision_change_fails_closed() {
    let starts = [(NodeId(1), AutomatonState(0))];
    let mut workspace = GraphWorkspace::default();
    let error = traverse(
        &ChangedRevisionProvider,
        &KeepState,
        &BreadthFirst,
        &starts,
        None,
        budget(20, 20, 20, 10),
        &mut workspace,
    )
    .unwrap_err();
    assert_eq!(
        error,
        TraversalError::Provider(GraphProviderError::RevisionChanged)
    );
}

struct MidTraversalRevisionChange {
    revision: Cell<u64>,
    edge: GraphEdge,
}

impl ReadOnlyGraphProvider for MidTraversalRevisionChange {
    fn for_each_outgoing<F>(&self, node: NodeId, mut visitor: F) -> Result<(), GraphProviderError>
    where
        F: FnMut(GraphEdge) -> ControlFlow<()>,
    {
        if node == self.edge.from {
            let _ = visitor(self.edge);
            self.revision.set(2);
        }
        Ok(())
    }

    fn query_environment(&self) -> Option<PinnedQueryEnvironment> {
        let revision = self.revision.get();
        Some(PinnedQueryEnvironment {
            topology: GraphSnapshotBinding {
                revision,
                generation_hash: Blake3Digest([revision as u8; 32]),
            },
            authority: AuthoritySnapshotBinding {
                revision: 4,
                generation_hash: Blake3Digest([4; 32]),
            },
        })
    }
}

#[test]
fn topology_change_during_a_query_invalidates_the_pinned_environment() {
    let graph = MidTraversalRevisionChange {
        revision: Cell::new(1),
        edge: edge(1, 2, 1, RelationType::DependsOn),
    };
    let starts = [(NodeId(1), AutomatonState(0))];
    let mut workspace = GraphWorkspace::default();
    let error = traverse(
        &graph,
        &KeepState,
        &BreadthFirst,
        &starts,
        None,
        budget(20, 20, 20, 10),
        &mut workspace,
    )
    .unwrap_err();
    assert_eq!(
        error,
        TraversalError::Provider(GraphProviderError::RevisionChanged)
    );
}

#[test]
fn automaton_rejected_edges_are_still_charged_as_examined() {
    let graph = CsrGraph::from_edges(
        &[NodeId(1), NodeId(2)],
        &[edge(1, 2, 1, RelationType::Implements)],
    )
    .unwrap();
    let starts = [(NodeId(1), AutomatonState(0))];
    let mut workspace = GraphWorkspace::default();
    let result = traverse(
        &graph,
        &RelationState,
        &BreadthFirst,
        &starts,
        None,
        budget(20, 20, 20, 10),
        &mut workspace,
    )
    .unwrap();
    assert_eq!(result.edges_examined, 1);
    assert_eq!(result.states_discovered, 1);
    assert_eq!(result.status, SearchStatus::Exhausted);
}
