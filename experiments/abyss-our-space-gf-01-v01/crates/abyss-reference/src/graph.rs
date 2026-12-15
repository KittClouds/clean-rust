use abyss_contract::{
    AuthorizedScope, Evaluation, ObjectId, PermissionState, RefusalReason, RelationDirection,
    RelationType, RepresentationGeneration, TypedRelation, UnknownReason, UnsupportedReason,
};
use std::collections::HashMap;

const MAX_CLOSURE_NODES: usize = 256;
const MAX_REFERENCE_GRAPH_NODES: usize = 16_384;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum GraphCompleteness {
    Complete,
    Incomplete,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum GraphError {
    TooManyNodes,
    DuplicateNode(ObjectId),
    DanglingEndpoint(u64),
    InvalidProvenance,
    StaleSourceSnapshot,
    ClosurePopulationTooLarge,
    InvalidEndpoint(usize),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct GraphSnapshot {
    pub generation: RepresentationGeneration,
    pub nodes: Vec<ObjectId>,
    pub edges: Vec<TypedRelation>,
    pub completeness: GraphCompleteness,
}

impl GraphSnapshot {
    pub fn new(
        generation: RepresentationGeneration,
        nodes: Vec<ObjectId>,
        edges: Vec<TypedRelation>,
        completeness: GraphCompleteness,
    ) -> Result<Self, GraphError> {
        if nodes.len() > MAX_REFERENCE_GRAPH_NODES {
            return Err(GraphError::TooManyNodes);
        }
        let mut indices = HashMap::with_capacity(nodes.len());
        for (index, node) in nodes.iter().copied().enumerate() {
            if indices.insert(node, index).is_some() {
                return Err(GraphError::DuplicateNode(node));
            }
        }
        for edge in &edges {
            if !indices.contains_key(&edge.from) || !indices.contains_key(&edge.to) {
                return Err(GraphError::DanglingEndpoint(edge.relation_id));
            }
            edge.provenance
                .validate_span(edge.span)
                .map_err(|_| GraphError::InvalidProvenance)?;
        }
        Ok(Self {
            generation,
            nodes,
            edges,
            completeness,
        })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TraversalDirection {
    FollowTypedDirection,
    IgnoreDirection,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ReachabilitySemantics {
    NonEmptyPath,
    Reflexive,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ReachabilityValue {
    pub reachable: bool,
    pub states_discovered: usize,
    pub edges_examined: usize,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ReachabilityObservation {
    pub result: Evaluation<ReachabilityValue>,
    pub edges_examined: usize,
    pub states_discovered: usize,
}

fn adjacency(
    graph: &GraphSnapshot,
    scope: &AuthorizedScope,
    kinds: &[RelationType],
    direction: TraversalDirection,
) -> Result<Vec<Vec<usize>>, GraphError> {
    if graph.generation.source_snapshot != scope.source_snapshot {
        return Err(GraphError::StaleSourceSnapshot);
    }
    let indices: HashMap<ObjectId, usize> = graph
        .nodes
        .iter()
        .copied()
        .enumerate()
        .map(|(index, object)| (object, index))
        .collect();
    let mut outgoing = vec![Vec::new(); graph.nodes.len()];
    for edge in &graph.edges {
        if !kinds.contains(&edge.kind) {
            continue;
        }
        if !scope.allows_relation(edge) {
            continue;
        }
        let from = indices[&edge.from];
        let to = indices[&edge.to];
        outgoing[from].push(to);
        match (direction, edge.direction) {
            (TraversalDirection::IgnoreDirection, _) | (_, RelationDirection::Undirected) => {
                outgoing[to].push(from);
            }
            _ => {}
        }
    }
    for neighbors in &mut outgoing {
        neighbors.sort_unstable();
        neighbors.dedup();
    }
    Ok(outgoing)
}

pub fn exact_reachability(
    graph: &GraphSnapshot,
    scope: &AuthorizedScope,
    start: ObjectId,
    target: ObjectId,
    kinds: &[RelationType],
    direction: TraversalDirection,
    semantics: ReachabilitySemantics,
) -> Result<ReachabilityObservation, GraphError> {
    if scope.permission != PermissionState::Granted {
        let reason = match scope.permission {
            PermissionState::Denied => RefusalReason::PermissionDenied,
            PermissionState::Unavailable => RefusalReason::PermissionUnavailable,
            PermissionState::Granted => unreachable!(),
        };
        return Ok(ReachabilityObservation {
            result: Evaluation::Refused(reason),
            edges_examined: 0,
            states_discovered: 0,
        });
    }
    if scope.authority_snapshot.is_none() {
        return Ok(ReachabilityObservation {
            result: Evaluation::Refused(RefusalReason::AuthorityUnavailable),
            edges_examined: 0,
            states_discovered: 0,
        });
    }
    if graph.generation.source_snapshot != scope.source_snapshot {
        return Err(GraphError::StaleSourceSnapshot);
    }
    if !scope.allows_object(start) || !scope.allows_object(target) {
        return Ok(ReachabilityObservation {
            result: Evaluation::Refused(RefusalReason::PermissionDenied),
            edges_examined: 0,
            states_discovered: 0,
        });
    }
    let Some(start_index) = graph.nodes.iter().position(|node| *node == start) else {
        return Ok(ReachabilityObservation {
            result: Evaluation::Unknown(UnknownReason::RequiredObservationMissing),
            edges_examined: 0,
            states_discovered: 0,
        });
    };
    let Some(target_index) = graph.nodes.iter().position(|node| *node == target) else {
        return Ok(ReachabilityObservation {
            result: Evaluation::Unknown(UnknownReason::RequiredObservationMissing),
            edges_examined: 0,
            states_discovered: 0,
        });
    };
    if graph.completeness == GraphCompleteness::Incomplete {
        return Ok(ReachabilityObservation {
            result: Evaluation::Unknown(UnknownReason::SourceIncomplete),
            edges_examined: 0,
            states_discovered: 0,
        });
    }
    if kinds
        .iter()
        .any(|kind| !scope.allowed_relations.contains(kind))
    {
        return Ok(ReachabilityObservation {
            result: Evaluation::Unsupported(UnsupportedReason::RelationOutsideScope),
            edges_examined: 0,
            states_discovered: 0,
        });
    }
    let adjacency = adjacency(graph, scope, kinds, direction)?;
    let mut visited = vec![false; graph.nodes.len()];
    let mut queue = Vec::with_capacity(graph.nodes.len().min(64));
    visited[start_index] = true;
    queue.push(start_index);
    let mut found = semantics == ReachabilitySemantics::Reflexive && start_index == target_index;
    let mut cursor = 0;
    let mut examined = 0;
    while cursor < queue.len() {
        let current = queue[cursor];
        cursor += 1;
        for &next in &adjacency[current] {
            examined += 1;
            if next == target_index {
                found = true;
            }
            if !visited[next] {
                visited[next] = true;
                queue.push(next);
            }
        }
    }
    let reachable = if start_index == target_index {
        found
    } else {
        visited[target_index]
    };
    let value = ReachabilityValue {
        reachable,
        states_discovered: queue.len(),
        edges_examined: examined,
    };
    Ok(ReachabilityObservation {
        result: Evaluation::Exact(value),
        edges_examined: examined,
        states_discovered: queue.len(),
    })
}

/// Small-population Floyd-Warshall oracle, independent of the BFS path.
pub fn boolean_transitive_closure(
    node_count: usize,
    edges: &[(usize, usize)],
    undirected: bool,
    semantics: ReachabilitySemantics,
) -> Result<Vec<bool>, GraphError> {
    if node_count > MAX_CLOSURE_NODES {
        return Err(GraphError::ClosurePopulationTooLarge);
    }
    let mut reach = vec![false; node_count * node_count];
    for &(from, to) in edges {
        if from >= node_count || to >= node_count {
            return Err(GraphError::InvalidEndpoint(from.max(to)));
        }
        reach[from * node_count + to] = true;
        if undirected {
            reach[to * node_count + from] = true;
        }
    }
    if semantics == ReachabilitySemantics::Reflexive {
        for node in 0..node_count {
            reach[node * node_count + node] = true;
        }
    }
    for via in 0..node_count {
        for from in 0..node_count {
            if !reach[from * node_count + via] {
                continue;
            }
            for to in 0..node_count {
                if reach[via * node_count + to] {
                    reach[from * node_count + to] = true;
                }
            }
        }
    }
    Ok(reach)
}

/// Iterative Kosaraju reference; output component members and components are sorted.
pub fn strongly_connected_components(
    graph: &GraphSnapshot,
    scope: &AuthorizedScope,
    kinds: &[RelationType],
) -> Result<Evaluation<Vec<Vec<ObjectId>>>, GraphError> {
    if scope.permission != PermissionState::Granted {
        let reason = match scope.permission {
            PermissionState::Denied => RefusalReason::PermissionDenied,
            PermissionState::Unavailable => RefusalReason::PermissionUnavailable,
            PermissionState::Granted => unreachable!(),
        };
        return Ok(Evaluation::Refused(reason));
    }
    if scope.authority_snapshot.is_none() {
        return Ok(Evaluation::Refused(RefusalReason::AuthorityUnavailable));
    }
    if graph.completeness == GraphCompleteness::Incomplete {
        return Ok(Evaluation::Unknown(UnknownReason::SourceIncomplete));
    }
    let outgoing = adjacency(
        graph,
        scope,
        kinds,
        TraversalDirection::FollowTypedDirection,
    )?;
    let mut incoming = vec![Vec::new(); graph.nodes.len()];
    for (from, neighbors) in outgoing.iter().enumerate() {
        for &to in neighbors {
            incoming[to].push(from);
        }
    }
    let mut visited = vec![false; graph.nodes.len()];
    let mut order = Vec::with_capacity(graph.nodes.len());
    for root in 0..graph.nodes.len() {
        if visited[root] {
            continue;
        }
        let mut stack = vec![(root, 0usize)];
        visited[root] = true;
        while let Some((node, next_index)) = stack.pop() {
            if next_index < outgoing[node].len() {
                stack.push((node, next_index + 1));
                let next = outgoing[node][next_index];
                if !visited[next] {
                    visited[next] = true;
                    stack.push((next, 0));
                }
            } else {
                order.push(node);
            }
        }
    }
    visited.fill(false);
    let mut components = Vec::new();
    for &root in order.iter().rev() {
        if visited[root] {
            continue;
        }
        let mut component = Vec::new();
        let mut stack = vec![root];
        visited[root] = true;
        while let Some(node) = stack.pop() {
            component.push(graph.nodes[node]);
            for &next in &incoming[node] {
                if !visited[next] {
                    visited[next] = true;
                    stack.push(next);
                }
            }
        }
        component.sort_unstable();
        components.push(component);
    }
    components.sort_by_key(|component| component.first().copied());
    Ok(Evaluation::Exact(components))
}

#[cfg(test)]
mod tests {
    use super::*;
    use abyss_contract::{Digest32, NamespaceId, RevisionId, SourceBinding, SourceByteSpan};

    fn setup(complete: GraphCompleteness) -> (GraphSnapshot, AuthorizedScope, Vec<ObjectId>) {
        let ns = NamespaceId(4);
        let nodes: Vec<_> = (0..5)
            .map(|local| ObjectId {
                namespace: ns,
                local,
            })
            .collect();
        let digest = Digest32([7; 32]);
        let generation = RepresentationGeneration {
            body: abyss_contract::BodyId(1),
            generation: abyss_contract::GenerationId(3),
            source_snapshot: digest,
            configuration: Digest32([8; 32]),
        };
        let mut edges = Vec::new();
        for (id, from, to, direction) in [
            (1, 0, 1, RelationDirection::Directed),
            (2, 1, 2, RelationDirection::Directed),
            (3, 2, 1, RelationDirection::Directed),
            (4, 3, 4, RelationDirection::Undirected),
        ] {
            let source = nodes[from as usize];
            let binding = SourceBinding {
                source,
                revision: RevisionId {
                    object: source,
                    sequence: 1,
                },
                content_digest: Digest32([id as u8; 32]),
                byte_len: 10,
            };
            edges.push(TypedRelation {
                relation_id: id,
                from: nodes[from as usize],
                kind: if id == 4 {
                    RelationType(10)
                } else {
                    RelationType(9)
                },
                to: nodes[to as usize],
                direction,
                scope_id: 10,
                provenance: binding,
                span: SourceByteSpan { start: 0, end: 1 },
            });
        }
        let graph = GraphSnapshot::new(generation, nodes.clone(), edges, complete).unwrap();
        let scope = AuthorizedScope {
            scope_id: 10,
            namespace: ns,
            source_snapshot: digest,
            authority_snapshot: Some(Digest32([2; 32])),
            permission: PermissionState::Granted,
            allowed_relations: vec![RelationType(9), RelationType(10)],
        };
        (graph, scope, nodes)
    }

    #[test]
    fn bfs_matches_independent_closure_for_directed_cycles_and_all_pairs() {
        let (graph, scope, nodes) = setup(GraphCompleteness::Complete);
        let pairs: Vec<_> = graph
            .edges
            .iter()
            .map(|edge| {
                (
                    nodes.iter().position(|x| *x == edge.from).unwrap(),
                    nodes.iter().position(|x| *x == edge.to).unwrap(),
                )
            })
            .collect();
        let closure = boolean_transitive_closure(
            nodes.len(),
            &pairs[..3],
            false,
            ReachabilitySemantics::Reflexive,
        )
        .unwrap();
        for (from, start) in nodes.iter().enumerate() {
            for (to, target) in nodes.iter().enumerate() {
                let observation = exact_reachability(
                    &graph,
                    &scope,
                    *start,
                    *target,
                    &[RelationType(9)],
                    TraversalDirection::FollowTypedDirection,
                    ReachabilitySemantics::Reflexive,
                )
                .unwrap();
                let Evaluation::Exact(value) = observation.result else {
                    panic!("unexpected non-exact result")
                };
                if graph
                    .edges
                    .iter()
                    .filter(|edge| edge.kind == RelationType(9))
                    .count()
                    == 3
                {
                    assert_eq!(value.reachable, closure[from * nodes.len() + to]);
                }
            }
        }
    }

    #[test]
    fn undirected_edges_are_reversible_but_directed_edges_are_not() {
        let (graph, scope, nodes) = setup(GraphCompleteness::Complete);
        let reverse_directed = exact_reachability(
            &graph,
            &scope,
            nodes[2],
            nodes[0],
            &[RelationType(9)],
            TraversalDirection::FollowTypedDirection,
            ReachabilitySemantics::Reflexive,
        )
        .unwrap();
        let Evaluation::Exact(reverse_directed) = reverse_directed.result else {
            panic!("unexpected")
        };
        assert!(!reverse_directed.reachable);
        let reverse_undirected = exact_reachability(
            &graph,
            &scope,
            nodes[4],
            nodes[3],
            &[RelationType(10)],
            TraversalDirection::FollowTypedDirection,
            ReachabilitySemantics::NonEmptyPath,
        )
        .unwrap();
        let Evaluation::Exact(value) = reverse_undirected.result else {
            panic!("unexpected")
        };
        assert!(value.reachable);
    }

    #[test]
    fn incomplete_graph_never_turns_missing_path_into_negative() {
        let (graph, scope, nodes) = setup(GraphCompleteness::Incomplete);
        let observation = exact_reachability(
            &graph,
            &scope,
            nodes[0],
            nodes[4],
            &[RelationType(9)],
            TraversalDirection::FollowTypedDirection,
            ReachabilitySemantics::Reflexive,
        )
        .unwrap();
        assert_eq!(
            observation.result,
            Evaluation::Unknown(UnknownReason::SourceIncomplete)
        );
    }

    #[test]
    fn unavailable_authority_is_a_refusal() {
        let (graph, mut scope, nodes) = setup(GraphCompleteness::Complete);
        scope.authority_snapshot = None;
        let observation = exact_reachability(
            &graph,
            &scope,
            nodes[0],
            nodes[1],
            &[RelationType(9)],
            TraversalDirection::FollowTypedDirection,
            ReachabilitySemantics::Reflexive,
        )
        .unwrap();
        assert_eq!(
            observation.result,
            Evaluation::Refused(RefusalReason::AuthorityUnavailable)
        );
    }

    #[test]
    fn reflexivity_and_nonempty_self_paths_are_distinct() {
        let (graph, scope, nodes) = setup(GraphCompleteness::Complete);
        let reflexive = exact_reachability(
            &graph,
            &scope,
            nodes[4],
            nodes[4],
            &[RelationType(9)],
            TraversalDirection::FollowTypedDirection,
            ReachabilitySemantics::Reflexive,
        )
        .unwrap();
        let nonempty_isolated = exact_reachability(
            &graph,
            &scope,
            nodes[4],
            nodes[4],
            &[RelationType(9)],
            TraversalDirection::FollowTypedDirection,
            ReachabilitySemantics::NonEmptyPath,
        )
        .unwrap();
        let nonempty_cycle = exact_reachability(
            &graph,
            &scope,
            nodes[1],
            nodes[1],
            &[RelationType(9)],
            TraversalDirection::FollowTypedDirection,
            ReachabilitySemantics::NonEmptyPath,
        )
        .unwrap();
        assert!(matches!(
            reflexive.result,
            Evaluation::Exact(ReachabilityValue {
                reachable: true,
                ..
            })
        ));
        assert!(matches!(
            nonempty_isolated.result,
            Evaluation::Exact(ReachabilityValue {
                reachable: false,
                ..
            })
        ));
        assert!(matches!(
            nonempty_cycle.result,
            Evaluation::Exact(ReachabilityValue {
                reachable: true,
                ..
            })
        ));
    }

    #[test]
    fn wrong_snapshot_missing_node_and_denied_permission_fail_closed() {
        let (graph, mut scope, nodes) = setup(GraphCompleteness::Complete);
        scope.source_snapshot = Digest32([99; 32]);
        assert_eq!(
            exact_reachability(
                &graph,
                &scope,
                nodes[0],
                nodes[1],
                &[RelationType(9)],
                TraversalDirection::FollowTypedDirection,
                ReachabilitySemantics::Reflexive
            ),
            Err(GraphError::StaleSourceSnapshot)
        );
        scope.source_snapshot = graph.generation.source_snapshot;
        let absent = ObjectId {
            namespace: nodes[0].namespace,
            local: 999,
        };
        let missing = exact_reachability(
            &graph,
            &scope,
            nodes[0],
            absent,
            &[RelationType(9)],
            TraversalDirection::FollowTypedDirection,
            ReachabilitySemantics::Reflexive,
        )
        .unwrap();
        assert_eq!(
            missing.result,
            Evaluation::Unknown(UnknownReason::RequiredObservationMissing)
        );
        scope.permission = PermissionState::Denied;
        let denied = exact_reachability(
            &graph,
            &scope,
            nodes[0],
            nodes[1],
            &[RelationType(9)],
            TraversalDirection::FollowTypedDirection,
            ReachabilitySemantics::Reflexive,
        )
        .unwrap();
        assert_eq!(
            denied.result,
            Evaluation::Refused(RefusalReason::PermissionDenied)
        );
    }

    #[test]
    fn invalid_snapshot_records_are_rejected() {
        let (graph, _, nodes) = setup(GraphCompleteness::Complete);
        assert_eq!(
            GraphSnapshot::new(
                graph.generation,
                vec![nodes[0], nodes[0]],
                Vec::new(),
                GraphCompleteness::Complete
            ),
            Err(GraphError::DuplicateNode(nodes[0]))
        );
        let edge = graph.edges[0];
        let missing_edge = TypedRelation {
            to: ObjectId {
                namespace: nodes[0].namespace,
                local: 100,
            },
            ..edge
        };
        assert_eq!(
            GraphSnapshot::new(
                graph.generation,
                nodes,
                vec![missing_edge],
                GraphCompleteness::Complete
            ),
            Err(GraphError::DanglingEndpoint(edge.relation_id))
        );
    }

    #[test]
    fn scc_reports_cycle_and_singletons_deterministically() {
        let (graph, scope, nodes) = setup(GraphCompleteness::Complete);
        let Evaluation::Exact(components) =
            strongly_connected_components(&graph, &scope, &[RelationType(9)]).unwrap()
        else {
            panic!("unexpected")
        };
        assert!(components.contains(&vec![nodes[1], nodes[2]]));
        assert!(components.contains(&vec![nodes[0]]));
    }
}
