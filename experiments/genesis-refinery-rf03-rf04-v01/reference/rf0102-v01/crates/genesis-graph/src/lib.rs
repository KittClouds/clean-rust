#![forbid(unsafe_code)]

//! Deterministic, bounded graph traversal over immutable providers.
//!
//! The traversal kernel owns legality, state deduplication, budgets, and result
//! ordering. A provider must expose neighbors in canonical `(relation, target,
//! edge_id)` order. The included CSR implementations are useful for tests and
//! compact exports; production `.pgg2` and Kammi snapshot adapters remain
//! separate integration work and must pin/hash-check their source generation.

use std::collections::{BinaryHeap, HashSet};
use std::ops::ControlFlow;

use genesis_types::{AutomatonState, EdgeId, NodeId, PinnedQueryEnvironment, RelationType};

mod csr;
pub use csr::{CsrBuildError, CsrGraph, FlatCsrView, FlatCsrViewError, EDGE_RECORD_BYTES};

/// Errors an immutable provider can report without allocating a diagnostic string.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum GraphProviderError {
    CorruptSnapshot,
    RevisionChanged,
    AccessDenied,
    Io,
    /// The provider intentionally returned only part of this node's adjacency.
    IncompleteAdjacency,
}

/// A typed directed edge emitted by a graph provider.
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct GraphEdge {
    pub from: NodeId,
    pub to: NodeId,
    pub edge_id: EdgeId,
    pub relation: RelationType,
}

impl GraphEdge {
    pub const fn canonical_key(self) -> (RelationType, NodeId, EdgeId) {
        (self.relation, self.to, self.edge_id)
    }
}

/// Read-only graph surface. Implementations should stream from pinned storage;
/// they must not allocate a per-query neighbor vector or call MCP per hop.
pub trait ReadOnlyGraphProvider {
    /// Visit outgoing edges in ascending `(relation, target_node_id, edge_id)` order.
    /// Return `IncompleteAdjacency` only when the source itself is truncated. A consumer
    /// `ControlFlow::Break` caused by its own budget is not provider truncation.
    fn for_each_outgoing<F>(&self, node: NodeId, visitor: F) -> Result<(), GraphProviderError>
    where
        F: FnMut(GraphEdge) -> ControlFlow<()>;

    /// Exact topology and authority generations pinned together for the traversal. A production
    /// adapter must return the pair it actually holds, not independently sampled live versions.
    fn query_environment(&self) -> Option<PinnedQueryEnvironment> {
        None
    }

    /// Optional exact degree metadata used only by frontier policies.
    fn out_degree_hint(&self, _node: NodeId) -> Option<u32> {
        None
    }
}

/// Deterministic automaton transition. Returning `None` rejects an edge.
pub trait GraphAutomaton {
    fn transition(&self, state: AutomatonState, edge: GraphEdge) -> Option<AutomatonState>;
}

/// Frontier metadata supplied to policies. Policies may rank but cannot bypass
/// edge legality, budget checks, visited-state checks, or evidence verification.
#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub struct FrontierEntry {
    pub node: NodeId,
    pub state: AutomatonState,
    pub depth: u32,
    pub via_edge: Option<EdgeId>,
    pub out_degree_hint: Option<u32>,
}

/// A policy only returns a priority. Equal priorities are always resolved by
/// the kernel's canonical `(node, automaton_state)` tie-break.
pub trait FrontierPolicy {
    fn priority(&self, entry: &FrontierEntry) -> i64;

    /// True only when a smaller depth is always expanded before a larger depth. The current
    /// visited key is `(node, automaton_state)`, so the kernel rejects policies that cannot
    /// preserve shallowest-arrival dominance under a hop limit.
    fn preserves_shallowest_first(&self) -> bool {
        false
    }
}

#[derive(Clone, Copy, Debug)]
struct QueuedFrontier {
    priority: i64,
    entry: FrontierEntry,
}

impl QueuedFrontier {
    fn new<P: FrontierPolicy>(entry: FrontierEntry, policy: &P) -> Self {
        Self {
            priority: policy.priority(&entry),
            entry,
        }
    }
}

impl PartialEq for QueuedFrontier {
    fn eq(&self, other: &Self) -> bool {
        self.priority == other.priority && self.entry == other.entry
    }
}

impl Eq for QueuedFrontier {}

impl PartialOrd for QueuedFrontier {
    fn partial_cmp(&self, other: &Self) -> Option<std::cmp::Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for QueuedFrontier {
    fn cmp(&self, other: &Self) -> std::cmp::Ordering {
        self.priority
            .cmp(&other.priority)
            .then_with(|| other.entry.cmp(&self.entry))
    }
}

#[derive(Clone, Copy, Debug, Default)]
pub struct BreadthFirst;

impl FrontierPolicy for BreadthFirst {
    fn priority(&self, entry: &FrontierEntry) -> i64 {
        -(entry.depth as i64)
    }

    fn preserves_shallowest_first(&self) -> bool {
        true
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct TraversalBudget {
    pub max_edges_examined: u64,
    pub max_frontier: usize,
    pub max_states: usize,
    pub max_depth: u32,
}

impl TraversalBudget {
    pub const MAX_EDGES: u64 = 2_000_000;
    pub const MAX_FRONTIER: usize = 65_536;
    pub const MAX_STATES: usize = 250_000;
    pub const MAX_DEPTH: u32 = 4_096;

    pub const fn new(
        max_edges_examined: u64,
        max_frontier: usize,
        max_states: usize,
        max_depth: u32,
    ) -> Self {
        Self {
            max_edges_examined,
            max_frontier,
            max_states,
            max_depth,
        }
    }

    fn valid(self) -> bool {
        self.max_edges_examined <= Self::MAX_EDGES
            && self.max_frontier <= Self::MAX_FRONTIER
            && self.max_states <= Self::MAX_STATES
            && self.max_depth <= Self::MAX_DEPTH
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum IncompleteReason {
    EdgeBudget,
    FrontierBudget,
    StateBudget,
    DepthBudget,
    ProviderTruncated,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum SearchStatus {
    TargetFound,
    Exhausted,
    Incomplete(IncompleteReason),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct TraversalVisit {
    pub node: NodeId,
    pub state: AutomatonState,
    pub depth: u32,
    pub via_edge: Option<EdgeId>,
}

#[derive(Debug)]
pub struct TraversalResult<'a> {
    pub status: SearchStatus,
    pub query_environment: Option<PinnedQueryEnvironment>,
    pub edges_examined: u64,
    pub states_discovered: usize,
    pub visits: &'a [TraversalVisit],
}

/// Per-worker mutable state. Clear and reuse it between queries; it never
/// shares mutable state with the immutable provider or automaton.
#[derive(Default)]
pub struct GraphWorkspace {
    frontier: BinaryHeap<QueuedFrontier>,
    roots: Vec<(NodeId, AutomatonState)>,
    visited: HashSet<(NodeId, AutomatonState)>,
    visits: Vec<TraversalVisit>,
    edges_examined: u64,
}

impl GraphWorkspace {
    pub fn clear(&mut self) {
        self.frontier.clear();
        self.roots.clear();
        self.visited.clear();
        self.visits.clear();
        self.edges_examined = 0;
    }

    pub fn retained_capacities(&self) -> (usize, usize, usize, usize) {
        (
            self.frontier.capacity(),
            self.roots.capacity(),
            self.visited.capacity(),
            self.visits.capacity(),
        )
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum TraversalError {
    InvalidBudget,
    TooManyStarts,
    PolicyDoesNotPreserveShallowestFirst,
    NonCanonicalNeighbors(NodeId),
    EdgeSourceMismatch { expected: NodeId, actual: NodeId },
    Provider(GraphProviderError),
}

/// Execute bounded BFS-style reachability over the product state `(node, automaton_state)`.
///
/// Starts are canonicalized before insertion. Provider order is checked as it
/// is consumed, so a hash-map-backed provider cannot make budget cutoffs drift.
pub fn traverse<'w, G, A, P>(
    graph: &G,
    automaton: &A,
    policy: &P,
    starts: &[(NodeId, AutomatonState)],
    target: Option<(NodeId, AutomatonState)>,
    budget: TraversalBudget,
    workspace: &'w mut GraphWorkspace,
) -> Result<TraversalResult<'w>, TraversalError>
where
    G: ReadOnlyGraphProvider,
    A: GraphAutomaton,
    P: FrontierPolicy,
{
    if !budget.valid() {
        return Err(TraversalError::InvalidBudget);
    }
    if !policy.preserves_shallowest_first() {
        return Err(TraversalError::PolicyDoesNotPreserveShallowestFirst);
    }
    let query_environment = graph.query_environment();
    workspace.clear();
    if starts.len() > TraversalBudget::MAX_STATES {
        return Err(TraversalError::TooManyStarts);
    }
    workspace.roots.extend_from_slice(starts);
    workspace.roots.sort_unstable();
    workspace.roots.dedup();
    let mut incomplete = None;
    workspace.roots.reverse();
    while let Some((node, state)) = workspace.roots.pop() {
        if workspace.visited.len() >= budget.max_states {
            incomplete.get_or_insert(IncompleteReason::StateBudget);
            break;
        }
        if workspace.frontier.len() >= budget.max_frontier {
            incomplete.get_or_insert(IncompleteReason::FrontierBudget);
            break;
        }
        workspace.visited.insert((node, state));
        let entry = FrontierEntry {
            node,
            state,
            depth: 0,
            via_edge: None,
            out_degree_hint: graph.out_degree_hint(node),
        };
        workspace.frontier.push(QueuedFrontier::new(entry, policy));
    }

    while !workspace.frontier.is_empty() {
        let current = workspace
            .frontier
            .pop()
            .expect("frontier checked non-empty")
            .entry;
        workspace.visits.push(TraversalVisit {
            node: current.node,
            state: current.state,
            depth: current.depth,
            via_edge: current.via_edge,
        });

        if target == Some((current.node, current.state)) {
            if graph.query_environment() != query_environment {
                return Err(TraversalError::Provider(
                    GraphProviderError::RevisionChanged,
                ));
            }
            return Ok(result(
                workspace,
                SearchStatus::TargetFound,
                query_environment,
            ));
        }

        let mut previous_key = None;
        let mut stop_for = None;
        let mut edge_budget = false;
        let provider_result = graph.for_each_outgoing(current.node, |edge| {
            if edge.from != current.node {
                stop_for = Some(TraversalError::EdgeSourceMismatch {
                    expected: current.node,
                    actual: edge.from,
                });
                return ControlFlow::Break(());
            }
            let key = edge.canonical_key();
            if previous_key.is_some_and(|previous| previous > key) {
                stop_for = Some(TraversalError::NonCanonicalNeighbors(current.node));
                return ControlFlow::Break(());
            }
            previous_key = Some(key);

            if workspace.edges_examined == budget.max_edges_examined {
                edge_budget = true;
                return ControlFlow::Break(());
            }
            workspace.edges_examined += 1;
            let Some(next_state) = automaton.transition(current.state, edge) else {
                return ControlFlow::Continue(());
            };
            let next_key = (edge.to, next_state);
            if workspace.visited.contains(&next_key) {
                return ControlFlow::Continue(());
            }
            if workspace.visited.len() >= budget.max_states {
                incomplete.get_or_insert(IncompleteReason::StateBudget);
                return ControlFlow::Break(());
            }
            if workspace.frontier.len() >= budget.max_frontier {
                incomplete.get_or_insert(IncompleteReason::FrontierBudget);
                return ControlFlow::Break(());
            }
            if current.depth >= budget.max_depth {
                incomplete.get_or_insert(IncompleteReason::DepthBudget);
                return ControlFlow::Break(());
            }
            workspace.visited.insert(next_key);
            let entry = FrontierEntry {
                node: edge.to,
                state: next_state,
                depth: current.depth + 1,
                via_edge: Some(edge.edge_id),
                out_degree_hint: graph.out_degree_hint(edge.to),
            };
            workspace.frontier.push(QueuedFrontier::new(entry, policy));
            ControlFlow::Continue(())
        });

        if let Some(error) = stop_for {
            return Err(error);
        }
        if graph.query_environment() != query_environment {
            return Err(TraversalError::Provider(
                GraphProviderError::RevisionChanged,
            ));
        }

        match provider_result {
            Ok(()) => {}
            Err(GraphProviderError::IncompleteAdjacency) => {
                incomplete.get_or_insert(IncompleteReason::ProviderTruncated);
                break;
            }
            Err(error) => return Err(TraversalError::Provider(error)),
        }

        if edge_budget {
            incomplete.get_or_insert(IncompleteReason::EdgeBudget);
            break;
        }
    }

    let status = match incomplete {
        Some(reason) => SearchStatus::Incomplete(reason),
        None => SearchStatus::Exhausted,
    };
    if graph.query_environment() != query_environment {
        return Err(TraversalError::Provider(
            GraphProviderError::RevisionChanged,
        ));
    }
    Ok(result(workspace, status, query_environment))
}

fn result<'w>(
    workspace: &'w GraphWorkspace,
    status: SearchStatus,
    query_environment: Option<PinnedQueryEnvironment>,
) -> TraversalResult<'w> {
    TraversalResult {
        status,
        query_environment,
        edges_examined: workspace.edges_examined,
        states_discovered: workspace.visited.len(),
        visits: &workspace.visits,
    }
}
