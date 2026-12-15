# GENESIS graph kernel contract · v0.1.0

## Scope

`genesis-graph` is a standalone deterministic traversal kernel over immutable, read-only graph
providers. Local `NodeId` values are scoped to one substrate; `NodeIdentity` adds a `SubstrateId`
and does not imply equivalence across Phoenix and Kammi. Query results bind topology and authority
through one `PinnedQueryEnvironment`. The dependency-free, `no_std`-capable `genesis-types` crate
also supplies `AutomatonState`, `EdgeId`, `RelationType`, `AuthorityTier`, and `SourceBinding`. The original
eight ROB-02A predicates stay distinct from the four Phoenix structural-containment relations;
`genesis-verify` only accepts the frozen ROB predicate subset. This prepares compatible coordinates for a future
`living-tms` crate without adding schema translations here.

The crate currently implements an owned compact CSR provider and a borrowed portable flat-CSR
byte view. It does **not** parse Phoenix `.pgg2`, open or verify a mapped artifact file, connect
to Kammi V3, or publish graph changes. Those adapters require their own pinned format and source
identity contracts.

## Deterministic traversal rules

- Providers emit outgoing edges in strict ascending `(relation_type, target_node_id, edge_id)`
  order. The kernel checks the order while consuming each adjacency list and fails closed on a
  violation.
- The current supported query is ordinary typed reachability with visited key exactly
  `(node_id, automaton_state)`. Reaching one node in two legal automaton states keeps both states.
  Depth-limited visitation relies on shallowest-first expansion, so the default is canonical BFS.
- The `FrontierPolicy` seam may only provide priority. It must explicitly promise
  shallowest-first expansion or the kernel rejects it. Equal priorities use canonical
  `(node_id, automaton_state)` ordering. Future non-BFS policies need a versioned state/dominance
  contract before use.
- `edges_examined` counts each canonical edge passed to the automaton, including edges rejected
  by it. A boundary edge observed only to detect exhaustion is not passed to the automaton. The
  state budget counts unique `(node,state)` pairs, not unique vertices; `visits` counts popped
  product states. There is no separate unique-vertex budget. A refused insertion is charged in
  the deterministic order state budget, frontier budget, then depth budget. This graph kernel does
  not inspect source text, so it has no source-byte budget; source inspection belongs to a separate
  binding/resolution operation with its own byte accounting.
- Provider truncation is reported as `Incomplete(ProviderTruncated)`; a partial adjacency list
  cannot masquerade as complete exhaustion. A provider revision change fails closed as an error.
- The first applicable cutoff is reported as `Incomplete`, with its reason. Edge, frontier,
  discovered-state, and depth limits are explicit and have hard upper bounds.
- Provider, automaton and policy work is in-process. No multi-hop MCP or JSON-RPC round trips are
  part of this kernel.
- `TraversalResult` carries the provider's `PinnedQueryEnvironment` when available. Real adapters
  must pin topology and authority together for the whole query; an authority event publishes a
  new pair and invalidates dependent results. A final permission check before delivery is separate
  from snapshot reproducibility. Synthetic in-memory providers may leave the binding absent.

The only built-in frontier policy is breadth-first. Bounded searches that stop under edge or
frontier limits may return a different incomplete prefix under a future policy, so such partial
outputs must never be presented as complete reachability.

## Storage surfaces

`CsrGraph` is an offline-built `Box`/array CSR. Its build path canonicalizes edge order; its query
path streams edges from contiguous arrays. `FlatCsrView` borrows node, offset, and edge byte
slices, validates directory shape, endpoints and canonical adjacency once at construction, then
decodes each 20-byte little-endian edge directly during traversal without making a neighbor
vector. A caller that builds the view over an mmap must keep the mapped generation pinned and
hash-verified for the view's lifetime.

The view is a portable export contract, not a direct adapter for either existing system. Before
integration:

- Kammi V3 needs a pinned read-only graph snapshot or compact CSR export whose revision is checked
  for the whole query. Traversal must stay in-process rather than crossing the MCP payload limit
  at each hop.
- The current Phoenix V2 generation does mmap its page records, but its structural-edge page is a
  global list rather than canonical source-indexed CSR. A direct provider cannot promise bounded
  canonical neighbor traversal from that page alone. Phoenix therefore needs either a versioned
  CSR page/sidecar bound to the exact `.pgg2` generation, or an explicitly measured transient
  adjacency index. The renderer `.psa` scene is not an admissible graph source.
- Both adapters must provide deterministic adjacency and surface stale generation changes as a
  provider error. No production graph publication, identity migration, or bridge replacement is
  part of this crate.

## Resource and correctness boundary

Each worker owns a reusable `GraphWorkspace`. It retains frontier, start, visited and visit
capacities between calls, and the result borrows the visit slice until the workspace is reused.
The number of discovered states, frontier entries, edges examined, and depth are bounded by the
caller budget and crate-wide ceilings. There is no unbounded traversal or per-hop neighbor
allocation.

Tests cover canonical sorting, flat-view decoding and validation, order-independent budget
cutoff, `(node,state)` identity, rejected-edge accounting, provider truncation and revision change,
and exhaustive small-graph comparisons over cycles, parallel edges, reversed edges and depth
limits. These are synthetic kernel tests; they do not qualify `.pgg2` or Kammi data adapters.

