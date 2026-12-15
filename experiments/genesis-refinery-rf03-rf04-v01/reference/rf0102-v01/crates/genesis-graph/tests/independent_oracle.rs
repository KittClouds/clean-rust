use std::collections::BTreeSet;

use genesis_graph::{
    traverse, BreadthFirst, CsrGraph, GraphAutomaton, GraphEdge, GraphWorkspace, SearchStatus,
    TraversalBudget,
};
use genesis_types::{AutomatonState, EdgeId, NodeId, RelationType};

fn edge(from: u64, to: u64, id: u64, relation: RelationType) -> GraphEdge {
    GraphEdge {
        from: NodeId(from),
        to: NodeId(to),
        edge_id: EdgeId(id),
        relation,
    }
}

struct SmallAutomaton;

impl GraphAutomaton for SmallAutomaton {
    fn transition(&self, state: AutomatonState, edge: GraphEdge) -> Option<AutomatonState> {
        match (state.0, edge.relation) {
            (0, RelationType::DependsOn) => Some(AutomatonState(1)),
            (1, RelationType::DependsOn) => Some(AutomatonState(1)),
            (1, RelationType::MemberOf) => Some(AutomatonState(2)),
            (2, RelationType::DependsOn) => Some(AutomatonState(0)),
            (0, RelationType::Implements) => Some(AutomatonState(2)),
            _ => None,
        }
    }
}

/// Deliberately simple exhaustive walk enumerator. It does not use the kernel's visited set,
/// adjacency representation, frontier heap, or budget controller. The graphs are tiny and depth
/// is bounded, so duplicate paths are acceptable in this reference implementation.
fn exhaustive_reachable(
    edges: &[GraphEdge],
    starts: &[(NodeId, AutomatonState)],
    max_depth: u32,
) -> BTreeSet<(NodeId, AutomatonState)> {
    let mut reached: BTreeSet<_> = starts.iter().copied().collect();
    let mut layer = starts.to_vec();
    for _depth in 0..max_depth {
        let mut next_layer = Vec::new();
        for (node, state) in layer {
            for edge in edges.iter().filter(|edge| edge.from == node) {
                if let Some(next_state) = SmallAutomaton.transition(state, *edge) {
                    let next = (edge.to, next_state);
                    reached.insert(next);
                    next_layer.push(next);
                }
            }
        }
        layer = next_layer;
    }
    reached
}

#[test]
fn kernel_matches_exhaustive_oracle_on_cycles_parallel_and_reversed_edges() {
    let nodes = (1..=4).map(NodeId).collect::<Vec<_>>();
    let edges = [
        edge(1, 2, 1, RelationType::DependsOn),
        edge(1, 2, 2, RelationType::DependsOn), // parallel edge, distinct identity
        edge(2, 3, 3, RelationType::MemberOf),
        edge(3, 1, 4, RelationType::DependsOn), // cycle back to the root
        edge(2, 1, 5, RelationType::DependsOn), // directed reverse edge
        edge(1, 3, 6, RelationType::Implements), // a second automaton route
        edge(4, 1, 7, RelationType::DependsOn), // unreachable when starting at node 1
    ];
    let graph = CsrGraph::from_edges(&nodes, &edges).unwrap();
    let starts = [(NodeId(1), AutomatonState(0))];
    let budget = TraversalBudget::new(100, 100, 100, 8);
    let expected = exhaustive_reachable(&edges, &starts, budget.max_depth);
    let mut workspace = GraphWorkspace::default();
    let actual = traverse(
        &graph,
        &SmallAutomaton,
        &BreadthFirst,
        &starts,
        None,
        budget,
        &mut workspace,
    )
    .unwrap();
    let actual_states: BTreeSet<_> = actual
        .visits
        .iter()
        .map(|visit| (visit.node, visit.state))
        .collect();

    assert_eq!(actual.status, SearchStatus::Exhausted);
    assert_eq!(actual_states, expected);
    assert!(actual_states.contains(&(NodeId(1), AutomatonState(0))));
    assert!(actual_states.contains(&(NodeId(1), AutomatonState(1))));
    assert!(!actual_states.iter().any(|(node, _)| *node == NodeId(4)));
}

#[test]
fn depth_budgets_match_exhaustive_reachability_at_each_small_limit() {
    let nodes = (1..=4).map(NodeId).collect::<Vec<_>>();
    let edges = [
        edge(1, 2, 1, RelationType::DependsOn),
        edge(2, 3, 2, RelationType::MemberOf),
        edge(3, 1, 3, RelationType::DependsOn),
        edge(2, 1, 4, RelationType::DependsOn),
        edge(1, 3, 5, RelationType::Implements),
    ];
    let graph = CsrGraph::from_edges(&nodes, &edges).unwrap();
    let starts = [(NodeId(1), AutomatonState(0))];

    for max_depth in 0..=5 {
        let expected = exhaustive_reachable(&edges, &starts, max_depth);
        let mut workspace = GraphWorkspace::default();
        let result = traverse(
            &graph,
            &SmallAutomaton,
            &BreadthFirst,
            &starts,
            None,
            TraversalBudget::new(100, 100, 100, max_depth),
            &mut workspace,
        )
        .unwrap();
        let actual: BTreeSet<_> = result
            .visits
            .iter()
            .map(|visit| (visit.node, visit.state))
            .collect();
        assert_eq!(actual, expected, "max_depth={max_depth}");
    }
}
