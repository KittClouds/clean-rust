package pharos_graph

import sub "../../pharos-substrate/src"

NONE_U32       :: max(u32)
PHGX_MAGIC     :: [8]u8{'P', 'H', 'G', 'X', '0', '1', 0, 0}
PHGX_VERSION   :: u32(1)
MAX_WIRE_BYTES :: u64(1 << 30)
MAX_SECTIONS   :: 32

// Node flags
NODE_FLAG_HAS_INSPECTOR :: u8(1 << 0)
NODE_FLAG_QUARANTINED   :: u8(1 << 1)
NODE_FLAG_ACCEPTED      :: u8(1 << 2)
NODE_FLAG_HAS_PROVENANCE:: u8(1 << 3)

// Edge flags
EDGE_FLAG_ACCEPTED      :: u8(1 << 0)
EDGE_FLAG_CANDIDATE     :: u8(1 << 1)
EDGE_FLAG_MULTI_EV      :: u8(1 << 2) // ev_off indexes `edge_ev_spans` -> slice in `ev_links`

// Header flags
PHGX_FLAG_HAS_CSR       :: u32(1 << 0)
PHGX_FLAG_HAS_NARRATIVE :: u32(1 << 1)
PHGX_FLAG_COMPACTED     :: u32(1 << 2)

Node_Domain :: enum u8 {
	Code_Symbol = 0, // Foundry PharosV11 (Function, Struct, Method, Import, Module, etc.)
	Narrative   = 1, // Pharos Reality (Entity, Event, Episode, Chapter, Paragraph, Sentence, Chunk)
	Virtual     = 2, // Unresolved external / cross-repo placeholder
}

Edge_Certainty :: enum u8 {
	Syntax_Observed       = 0,
	Structurally_Resolved = 1,
	Candidate             = 2,
	Compiler_Resolved     = 3,
	Runtime_Observed      = 4,
	Agent_Proposed        = 5,
	Unresolved            = 6,
}

Evidence_Role :: enum u8 {
	Definition = 0,
	Reference  = 1,
	Call_Site  = 2,
	Mention    = 3,
	Premise    = 4,
	Cue_Span   = 5,
	Inspector  = 6,
	Provenance = 7,
}

String_Ref :: struct {
	offset: u32,
	length: u32,
}

// Pair (offset, length) into `ev_links` for multi-binding edges/nodes.
Ev_Link_Span :: struct {
	offset: u32,
	length: u32,
}

// Snippet-free source evidence binding (kills R05 inspector_ref=0 / provenance_ref=0 gaps).
Evidence_Binding :: struct {
	binding_id:      u64,
	handle:          sub.Text_Handle, // {rev_id, start_byte, end_byte} -> lazy resolve via pharos-substrate
	chunk_id:        u64,
	reason:          String_Ref,
	confidence_bits: u32,
	role:            Evidence_Role,
	flags:           u8,
	_pad:            u16,
}

// Unified Graph Node (64 bytes, 1 exact cache line).
Graph_Node :: struct #align(64) {
	stable_id:   u64,
	acl_mask:    u64,
	name:        String_Ref,
	qualified:   String_Ref,
	source_path: String_Ref,
	repo_or_ns:  String_Ref,
	owner_part:  u32,
	ev_off:      u32, // Start index into `ev_links`
	ev_len:      u16, // 0..N bound Evidence_Bindings
	kind:        u16,
	domain:      Node_Domain,
	flags:       u8,
	_pad:        u16,
}
#assert(size_of(Graph_Node) == 64)

// Hot CSR Edge (24 bytes — fits 2.66 edges per 64B cache line).
// Evidence resolution:
//   - ev_off == NONE_U32: 0 bindings
//   - (flags & EDGE_FLAG_MULTI_EV) == 0: 1 binding at `bindings[ev_off]`
//   - (flags & EDGE_FLAG_MULTI_EV) != 0: N bindings at `edge_ev_spans[ev_off]` -> `ev_links[offset..offset+length]`
CSR_Edge :: struct {
	acl_mask:   u64,
	target:     u32,
	owner_part: u32,
	ev_off:     u32,
	kind:       u16,
	certainty:  Edge_Certainty,
	flags:      u8,
}
#assert(size_of(CSR_Edge) == 24)

Delta_Edge :: struct {
	src:      u32,
	edge:     CSR_Edge,
	next_out: u32,
	next_in:  u32,
	tx_epoch: u64,
}

Edge_Ref :: struct {
	is_delta: bool,
	id:       u32, // base edge_id (`out_edges`/`edge_sources`) or delta edge index (`delta_edges`)
}

// ── Seed Lookup Intrusive Bucket Storage (Zero per-symbol heap allocs) ───────

Seed_Link :: struct {
	node_idx: u32,
	next:     u32,
}

// ── Partition Input Specification ────────────────────────────────────────────

Partition_Input_Binding :: struct {
	binding_id:      u64,
	handle:          sub.Text_Handle,
	chunk_id:        u64,
	reason:          string,
	confidence:      f32,
	role:            Evidence_Role,
	flags:           u8,
}

Partition_Input_Node :: struct {
	stable_id:   u64,
	acl_mask:    u64,
	name:        string,
	qualified:   string,
	source_path: string,
	repo_or_ns:  string,
	kind:        u16,
	domain:      Node_Domain,
	flags:       u8,
	ev_indices:  []u32, // Indices into `new_bindings` passed to build/replace
}

Partition_Input_Edge :: struct {
	src_stable_id: u64,
	dst_stable_id: u64,
	acl_mask:      u64,
	kind:          u16,
	certainty:     Edge_Certainty,
	flags:         u8,
	ev_indices:    []u32, // Indices into `new_bindings` passed to build/replace
}

// ── All 15 PHXGG001 Binary Record Structures ─────────────────────────────────

Document_Record :: struct {
	id:                   u64,
	source_id:            String_Ref,
	source_len:           u32,
	chunk_count:          u32,
	sentence_count:       u32,
	span_count:           u32,
	entity_count:         u32,
	mention_count:        u32,
	accepted_edge_count:  u32,
	candidate_edge_count: u32,
}

Chunk_Record :: struct {
	id:              u64,
	content_hash:    u64,
	start:           u32,
	end:             u32,
	sentence_start:  u32,
	sentence_end:    u32,
	paragraph_start: u32,
	paragraph_end:   u32,
	chapter_index:   u32,
	token_count:     u32,
}

Sentence_Record :: struct {
	id:              u64,
	content_hash:    u64,
	start:           u32,
	end:             u32,
	paragraph_index: u32,
	chapter_index:   u32,
	token_count:     u32,
	quality:         u16,
	dialogue_hint:   u16,
}

Span_Record :: struct {
	id:            u64,
	content_hash:  u64,
	label:         String_Ref,
	start:         u32,
	end:           u32,
	parent_index:  u32,
	child_start:   u32,
	child_end:     u32,
	token_count:   u32,
	kind:          u16,
	dialogue_hint: u16,
	reserved:      u32,
}

Entity_Record :: struct {
	id:            u64,
	label:         String_Ref,
	custom_kind:   String_Ref,
	mention_count: u32,
	kind:          u16,
	source_mask:   u16,
	ev_off:        u32, // Link into `ev_links` -> Evidence_Binding
	ev_len:        u16,
	_pad:          u16,
}

Mention_Record :: struct {
	id:              u64,
	entity_id:       u64,
	evidence_id:     u64,
	chunk_id:        u64,
	start:           u32,
	end:             u32,
	sentence_index:  u32,
	confidence_bits: u32,
	flags:           u32,
	reserved:        u32,
}

Evidence_Record :: struct {
	id:        u64,
	entity_id: u64,
	chunk_id:  u64,
	start:     u32,
	end:       u32,
}

Accepted_Edge_Record :: struct {
	id:          u64,
	source_id:   u64,
	target_id:   u64,
	evidence_id: u64,
	weight_bits: u32,
	relation:    u16,
	flags:       u16,
}

Candidate_Edge_Record :: struct {
	candidate_id:  [32]u8,
	source_id:     u64,
	target_id:     u64,
	premise_start: u32,
	premise_end:   u32,
	relation:      u16,
	flags:         u16,
	evidence_id:   u64, // Non-zero provenance link (fixes R05 provenance_ref=0 gap)
}

Adjudication_Record :: struct {
	candidate_id:       [32]u8,
	contradiction_bits: u32,
	entailment_bits:    u32,
	neutral_bits:       u32,
	label:              u16,
	flags:              u16,
}

Decision_Record :: struct {
	id:                  u64,
	candidate_id:        [32]u8,
	reason:              String_Ref,
	decided_at_revision: u64,
	status:              u16,
	flags:               u16,
	reserved:            u32,
}

Capability_Record :: struct {
	name:      String_Ref,
	producer:  String_Ref,
	supported: u16,
	emitted:   u16,
	flags:     u32,
}

Identity_Record :: struct {
	name:          String_Ref,
	runtime:       String_Ref,
	artifact_hash: [32]u8,
	config_hash:   [32]u8,
}

Stage_Receipt_Record :: struct {
	name:           String_Ref,
	span_id:        u64,
	parent_span_id: u64,
	elapsed_micros: u64,
	output_count:   u64,
	flags:          u32,
	reserved:       u32,
}

Narrative_Tables :: struct {
	documents:      [dynamic]Document_Record,
	chunks:         [dynamic]Chunk_Record,
	sentences:      [dynamic]Sentence_Record,
	spans:          [dynamic]Span_Record,
	entities:       [dynamic]Entity_Record,
	mentions:       [dynamic]Mention_Record,
	evidence:       [dynamic]Evidence_Record,
	accepted_edges: [dynamic]Accepted_Edge_Record,
	candidate_edges:[dynamic]Candidate_Edge_Record,
	adjudications:  [dynamic]Adjudication_Record,
	decisions:      [dynamic]Decision_Record,
	capabilities:   [dynamic]Capability_Record,
	identities:     [dynamic]Identity_Record,
	stage_receipts: [dynamic]Stage_Receipt_Record,
}

// ── Main Graph Structure (Dual-Index CSR++ + Deltas + Evidence Arena) ────────

Compaction_Policy :: struct {
	auto_compact:        bool,
	dead_ratio_percent:  u32, // Auto-compact when dead_base_edges * 100 / max(1, len(out_edges)) >= threshold
	min_delta_to_compact: u32,
}

DEFAULT_COMPACTION_POLICY :: Compaction_Policy{
	auto_compact         = true,
	dead_ratio_percent   = 20,
	min_delta_to_compact = 64,
}

Pharos_Graph :: struct {
	generation_id:      u64,
	tx_epoch:           u64,
	vault_epoch:        u64,
	bc1_commit_id:      [32]u8,
	env_digest:         [32]u8,
	compact_policy:     Compaction_Policy,

	// Dense nodes (stable_id preserved across partition updates)
	nodes:              [dynamic]Graph_Node,
	node_dead:          [dynamic]u64, // 1-bit per node_idx
	stable_to_idx:      map[u64]u32,

	// Immutable Base CSR (Out + In referencing same edge_id)
	out_offsets:        [dynamic]u32, // len = base_node_count + 1 (delta nodes have empty base range)
	out_edges:          [dynamic]CSR_Edge,
	in_offsets:         [dynamic]u32, // len = base_node_count + 1
	in_edge_ids:        [dynamic]u32,
	edge_sources:       [dynamic]u32, // len = len(out_edges)
	base_edge_dead:     [dynamic]u64, // 1-bit per base edge_id

	// Intrusive Per-Node Delta Chains (O(changed_edges) patching)
	delta_out_head:     [dynamic]u32, // len = len(nodes)
	delta_in_head:      [dynamic]u32, // len = len(nodes)
	delta_edges:        [dynamic]Delta_Edge,
	delta_edge_dead:    [dynamic]u64, // 1-bit per delta edge idx

	// Partition Ownership (O(changed_files) tombstoning)
	part_base_edges:    map[u32][dynamic]u32,
	part_delta_edges:   map[u32][dynamic]u32,
	part_nodes:         map[u32][dynamic]u32, // Current node_idx owned by partition

	// Evidence Arena + Shared UTF-8 String Slab (100% snippet-free!)
	strings:            [dynamic]u8,
	bindings:           [dynamic]Evidence_Binding,
	ev_links:           [dynamic]u32, // Indices into `bindings`
	edge_ev_spans:      [dynamic]Ev_Link_Span,

	// Flat Open Seed Lookups (casefolded qualified / name -> intrusive chain in seed_links)
	by_qual_lower:      map[u64]u32,
	by_name_lower:      map[u64]u32,
	seed_links:         [dynamic]Seed_Link,

	// Stats & Narrative Tables
	live_nodes:         u32,
	live_edges:         u32,
	dead_base_edges:    u32,
	dead_delta_edges:   u32,
	compaction_count:   u64,
	narrative:          Narrative_Tables,
}

// ── Traversal API Types & Zero-Alloc Scratch ─────────────────────────────────

Traversal_Direction :: enum u8 {
	Outgoing = 0,
	Incoming = 1,
	Both     = 2,
}

Traversal_Edge_View :: struct {
	src_idx:        u32,
	dst_idx:        u32,
	src_stable_id:  u64,
	dst_stable_id:  u64,
	src_name:       string,
	dst_name:       string,
	kind:           u16,
	certainty:      Edge_Certainty,
	flags:          u8,
	depth:          u32,
	primary_ev_id:  u64,
	ev_count:       u16,
	edge_ref:       Edge_Ref,
}

Traversal_Result :: struct {
	seeds:            [dynamic]u32,
	edges:            [dynamic]Traversal_Edge_View,
	edges_visited:    u64,
	nodes_visited:    u64,
	truncated:        bool,
}

Path_Result :: struct {
	found:                      bool,
	hops:                       [dynamic]Traversal_Edge_View,
	edges_visited:              u64,
	nodes_visited:              u64,
	blocked_intermediate_count: u64,
}

BFS_Entry :: struct {
	node_idx: u32,
	depth:    u32,
}

Seen_Edge_Key :: struct {
	src:           u32,
	dst:           u32,
	kind:          u16,
	_pad:          u16,
	primary_ev_id: u64,
}

Seen_Edge_Slot :: struct {
	key:   Seen_Edge_Key,
	stamp: u32,
}

Adj_Sort_Entry :: struct {
	nbr_stable_id: u64,
	primary_ev_id: u64,
	nbr_idx:       u32,
	edge_ref:      Edge_Ref,
	kind:          u16,
	certainty:     Edge_Certainty,
	flags:         u8,
	ev_count:      u16,
}

Traversal_Scratch :: struct {
	visited_stamp:  [dynamic]u32,
	target_stamp:   [dynamic]u32,
	cur_stamp:      u32,
	cur_t_stamp:    u32,
	parent_node:    [dynamic]u32,
	parent_edge:    [dynamic]Edge_Ref,
	parent_view:    [dynamic]Traversal_Edge_View,
	bfs_queue:      [dynamic]BFS_Entry,
	starts_buf:     [dynamic]u32,
	targets_buf:    [dynamic]u32,
	adj_buf:        [dynamic]Adj_Sort_Entry,
	seen_table:     [dynamic]Seen_Edge_Slot, // Power-of-two flat hash table (0 allocs on steady-state)
	seen_count:     u32,
	lower_buf:      [dynamic]u8,
	inspect_buf:    [dynamic]sub.Resolve_Status,
}

Inspected_Span :: struct {
	binding_id: u64,
	role:       Evidence_Role,
	status:     sub.Resolve_Status,
	text:       []u8, // Slice directly into Source_Table (zero copy)
}

// ── "PHGX01" Checked Wire Header & Sections ──────────────────────────────────

PHGX_Section_Kind :: enum u16 {
	Document       = 1,
	Chunks         = 2,
	Sentences      = 3,
	Spans          = 4,
	Strings        = 5,
	Entities       = 6,
	Mentions       = 7,
	Evidence       = 8,
	AcceptedEdges  = 9,
	CandidateEdges = 10,
	Adjudications  = 11,
	Decisions      = 12,
	Capabilities   = 13,
	Identities     = 14,
	StageReceipts  = 15,

	// CSR++ + Evidence Bindings + Partition Ownership sections
	Nodes          = 101,
	NodeDead       = 102,
	OutOffsets     = 103,
	OutEdges       = 104,
	InOffsets      = 105,
	InEdgeIds      = 106,
	EdgeSources    = 107,
	BaseEdgeDead   = 108,
	Bindings       = 109,
	EvLinks        = 110,
	EdgeEvSpans    = 111,
}

PHGX_Header :: struct #align(64) {
	magic:           [8]u8,
	version:         u32,
	header_size:     u32,
	section_count:   u32,
	flags:           u32,
	total_len:       u64,
	generation_id:   u64,
	vault_epoch:     u64,
	_reserved0:      u64,
	_reserved1:      u64,
	bc1_commit_id:   [32]u8,
	env_digest:      [32]u8,
	content_hash:    [32]u8,
	generation_hash: [32]u8,
}
#assert(size_of(PHGX_Header) % 64 == 0)

PHGX_Section_Desc :: struct {
	kind:        u16,
	flags:       u16,
	record_size: u32,
	offset:      u64, // Must be 64-byte aligned
	length:      u64,
	count:       u64,
	hash:        [32]u8,
}
#assert(size_of(PHGX_Section_Desc) == 64)

PHGX_Error :: enum u8 {
	None = 0,
	Truncated,
	Too_Large,
	Bad_Magic,
	Bad_Version,
	Bad_Header_Size,
	Bad_Section_Count,
	Bad_Total_Length,
	Bad_Generation_Hash,
	Bad_Section_Alignment,
	Bad_Section_Bounds,
	Bad_Section_Record_Size,
	Bad_Section_Hash,
	Bad_CSR_Offsets,
	Bad_Edge_Target,
	Bad_Edge_Source,
	Bad_Evidence_Bounds,
	Bad_String_Bounds,
	Duplicate_Section,
}
