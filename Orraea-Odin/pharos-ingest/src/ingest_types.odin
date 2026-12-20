package pharos_ingest

import "core:sync"
import kt  "../../kitsune-trace/src"
import sub "../../pharos-substrate/src"
import eye "../../pharos-eyes/src"
import grp "../../pharos-graph/src"
import df2 "../../dragonfly-spanner/src"

// ── 5-Tier Change Classification & Invalidation Architecture ─────────────────

Change_Tier :: enum u8 {
	No_Op                  = 0,
	Whitespace_Offset_Only = 1,
	Body_Local             = 2,
	Export_Or_Alias        = 3,
	Env_Changed            = 4,
}

Partition_Fingerprint :: struct {
	part_id:        u32,
	rev_id:         sub.Rev_Id,
	content_blake3: [32]u8,    // Full raw source bytes BLAKE3
	token_blake3:   [32]u8,    // Normalized token sequence BLAKE3 (detects Whitespace_Offset_Only)
	export_blake3:  [32]u8,    // Partition exports / signatures / definitions digest
	footprint:      kt.Footprint,
	had_zero_hits:  bool,      // Empty-hit docs eligible for new alias wakeup via doc_token_bloom
}

// Per-partition current input state & edit hints tracked by coordinator
Partition_Input_State :: struct {
	part_id:           u32,
	source_id:         sub.Source_Id,
	rev_id:            sub.Rev_Id,
	domain:            grp.Node_Domain,
	acl_mask:          u64,
	scope_id:          u32,
	export_keys:       [dynamic]string, // Names/symbols exported/defined by this partition
	ref_keys:          [dynamic]string, // External names/aliases referenced by this partition
	outgoing_targets:  [dynamic]u32,    // Explicit partition IDs this partition resolved into
	// Optional byte edit range hint from editor for local_edit_converge
	has_edit_hint:     bool,
	edit_start:        u32,
	edit_old_end:      u32,
	edit_new_len:      u32,
	// Cached substrate & lens state for incremental reuse
	struct_sub:        sub.Structural_Substrate,
	lenses:            sub.Lens_Result,
	parts:             sub.Partition_Set,
	has_substrate:     bool,
}

Dependency_Index :: struct {
	// 1. Positive reverse deps: target_part_id -> dependent part_ids
	reverse_part_deps:   map[u32][dynamic]u32,
	// 2. Forward deps (so updating part P removes old P -> targets cleanly): part_id -> target part_ids
	forward_part_deps:   map[u32][dynamic]u32,
	// 3. Negative & name watchers: normalized name/alias hash -> watching part_ids
	name_watchers:       map[u64][dynamic]u32,
	// Forward ref index: part_id -> watched name hashes (for clean watcher removal on re-parse)
	part_watched_names:  map[u32][dynamic]u64,
	// 4. Token-bloom per partition: 256-bit (4x u64) normalized token bloom filter
	doc_token_bloom:     map[u32][4]u64,
	// 5. Scope/trait watchers: scope_or_trait_hash -> watching part_ids
	scope_watchers:      map[u64][dynamic]u32,
	// Cached export key set per name_hash: tracks how many partitions define each symbol (ambiguity upgrades/downgrades)
	export_def_owners:   map[u64][dynamic]u32,
}

Invalidation_Plan :: struct {
	directly_changed:        [dynamic]u32,
	dirty_partitions:        [dynamic]u32, // Strictly sorted deduplicated dirty frontier
	tiers:                   [dynamic]Change_Tier, // Parallel to directly_changed (or keyed via scratch)
	positive_propagations:   u32,
	negative_propagations:   u32,
	empty_doc_alias_wakeups: u32,
	whitespace_only_skipped: u32,
	noop_skipped:            u32,
	untouched_partitions:    u32,
}

// ── Mutation Batch Input ─────────────────────────────────────────────────────

Source_Mutation :: struct {
	part_id:       u32,
	source_id:     sub.Source_Id,
	raw_bytes:     []u8,
	domain:        grp.Node_Domain,
	acl_mask:      u64,
	scope_id:      u32,
	export_names:  []string, // Exported symbol/entity names owned by this partition (optional for prose docs)
	ref_names:     []string, // Referenced symbol/entity names (optional; prose refs auto-extracted from Eye/tokens)
	call_targets:  []u32,    // Explicit cross-partition call targets (code mode)
	has_edit_hint: bool,
	edit_start:    u32,
	edit_old_end:  u32,
	edit_new_len:  u32,
}

Alias_Mutation :: struct {
	slot:        eye.Entity_Slot,
	surface:     string,
	add_approx:  bool,
}

Entity_Mutation :: struct {
	handle:         eye.Entity_Handle,
	canonical_name: string,
	aliases:        []string,
	add_approx:     bool,
}

// ── Atomic EBR Cohort Publication & Certified Diff Feed ──────────────────────

Consistency_Policy :: enum u8 {
	Strict_Current  = 0,
	Latest_Coherent = 1,
	Pinned_Cohort   = 2,
	Historical      = 3,
}

Publication_Fault :: enum u8 {
	None                                = 0,
	Abort_Staging_Before_Swap           = 1,
	Crash_After_Commit_Before_Watermark = 2,
	Corrupt_Staged_Manifest             = 3,
}

Coherent_Cohort_Pointer :: struct {
	cohort_id:        u64,
	source_gen:       u64,
	substrate_gen:    u64,
	eyes_gen:         u64,
	graph_gen:        u64,
	permission_epoch: u64,
	vault_epoch:      u64,
	bc1_commit_id:    [32]u8,
	manifest_blake3:  [32]u8,
	published_ms:     u64,
}

Diff_Entity_Kind :: enum u8 {
	Node   = 0,
	Edge   = 1,
	Chunk  = 2,
	Symbol = 3,
}

Diff_Op :: enum u8 {
	Insert = 0,
	Update = 1,
	Delete = 2,
}

Certified_Diff_Entry :: struct {
	entity_kind: Diff_Entity_Kind,
	op:          Diff_Op,
	part_id:     u32,
	stable_id:   u64,
	aux_id:      u64,
	acl_mask:    u64,
}

Certified_Diff_Feed :: struct {
	from_cohort_id: u64,
	to_cohort_id:   u64,
	entries:        [dynamic]Certified_Diff_Entry,
	feed_blake3:    [32]u8,
}

// ── External Proposal Ingress Seam (Quarantine Wall) ─────────────────────────

Proposal_Source :: enum u8 {
	External_NER   = 1,
	External_NLI   = 2,
	BC1_Authority  = 3,
	Agent_Proposed = 4,
}

External_Proposal :: struct {
	source:          Proposal_Source,
	producer_id:     u32,
	producer_name:   string,
	runtime_name:    string,
	artifact_hash:   [32]u8,
	config_hash:     [32]u8,
	handle:          sub.Text_Handle,
	src_stable_id:   u64,
	dst_stable_id:   u64, // 0 = mention-only proposal
	relation_kind:   u16,
	confidence_bits: u32,
	entailment_bits: u32,
	contradict_bits: u32,
	acl_mask:        u64,
}

Proposal_Reject_Reason :: enum u8 {
	Ok = 0,
	Invalid_Source_Binding,
	Stale_Revision,
	Withdrawn_Revision,
	Missing_Source_Node,
	Unauthorized_Promote,
	Candidate_Not_Found,
}

Stored_Candidate :: struct {
	candidate_id: [32]u8,
	proposal:     External_Proposal,
	evidence_id:  u64,
	binding_idx:  u32,
	promoted:     bool,
}

Durable_Decision :: struct {
	decision_id:         u64,
	candidate_id:        [32]u8,
	reason:              string,
	decided_at_revision: u64,
	approve:             bool, // true -> promote Candidate_Edge to Accepted_Edge; false -> reject
	authority_source:    Proposal_Source,
	bc1_commit_id:       [32]u8,
}

// ── Clean Twin-Bedrock Provider Interface (BC0 / BC1 Seam) ───────────────────

Bedrock_Commit_Result :: struct {
	vault_epoch:   u64,
	bc1_commit_id: [32]u8,
	ok:            bool,
}

Bedrock_Provider :: struct {
	user_data:      rawptr,
	commit_proc:    proc(user: rawptr, cohort: ^Coherent_Cohort_Pointer, phgx_bytes: []u8) -> Bedrock_Commit_Result,
	resolve_proc:   proc(user: rawptr, handle: sub.Text_Handle, policy: sub.Read_Policy) -> ([]u8, sub.Resolve_Status),
}

// ── EBR Live Reader Slot & Metrics ───────────────────────────────────────────

Reader_Cohort_View :: struct {
	active_readers:  i64, // Atomic counter protecting EBR slot reclamation
	meta:            Coherent_Cohort_Pointer,
	graph:           grp.Pharos_Graph,
	retired:         bool,
	synced_once:     bool,
	needs_full_sync: bool,
	pending_parts:   [dynamic]u32,
}

Ingest_Stage_Stats :: struct {
	recomputed_partitions:   u32,
	untouched_partitions:    u32,
	noop_partitions:         u32,
	whitespace_only_parts:   u32,
	body_local_parts:        u32,
	export_alias_parts:      u32,
	empty_doc_wakeups:       u32,
	reused_prefix_sentences: u32,
	reused_suffix_sentences: u32,
	eye1_reused:             bool,
	eye2_reused:             bool,
	eye3_reused:             bool,
	rolled_back:             bool,
}

Pipeline_State_Error :: enum u8 {
	Ok = 0,
	Fault_Aborted,
	Manifest_Corrupted,
	Policy_Stale_Source,
	Policy_Pinned_Unavailable,
}

// Node/Edge snapshot entry for Certified_Diff_Feed calculation & replay verification
Diff_Snap_Node :: struct {
	stable_id: u64,
	part_id:   u32,
	acl_mask:  u64,
}

Diff_Snap_Edge :: struct {
	edge_key_hash: u64, // hash(src_id, dst_id, kind)
	part_id:       u32,
	src_id:        u64,
	dst_id:        u64,
	acl_mask:      u64,
}

// Unified Living Pipeline Coordinator
Ingest_Coordinator :: struct {
	// Authoritative sources & registries
	sources:          sub.Source_Table,
	registry:         eye.Authority_Registry,
	profile:          eye.Norm_Profile,
	eyes_gen:         eye.Compiled_Generation,
	has_eyes_gen:     bool,
	rules:            [dynamic]df2.Rule,
	rule_arena:       df2.Pattern_Arena,
	scope_cfg:        df2.Scope_Config,
	env_digest:       [32]u8,

	// Per-partition state & dependency tracking
	part_states:      map[u32]Partition_Input_State,
	fingerprints:     map[u32]Partition_Fingerprint,
	deps:             Dependency_Index,
	ordered_parts:    [dynamic]u32, // Sorted active part_ids

	// Mutable working graph (staged updates happen here or on cloned generation before EBR swap)
	working_graph:    grp.Pharos_Graph,

	// Atomic EBR reader publication (0 lock contention for readers!)
	ebr_slots:        [2]Reader_Cohort_View, // Ping-pong live + previous coherent generation (or retired pool)
	active_ebr_slot:  i32,                   // Atomic index (0 or 1)
	ebr_write_lock:   sync.Mutex,            // Serializes writers cleanly
	pinned_history:   [dynamic]Coherent_Cohort_Pointer,
	retired_slots:    [dynamic]^Reader_Cohort_View,

	// Generation counters & watermark
	cohort_seq:       u64,
	source_gen:       u64,
	substrate_gen:    u64,
	eyes_gen_id:      u64,
	graph_gen_id:     u64,
	permission_epoch: u64,
	vault_epoch:      u64,
	bc1_commit_id:    [32]u8,
	watermark_cohort: u64,

	// External proposals & durable decisions
	candidates:       map[[32]u8]Stored_Candidate,
	decisions:        [dynamic]Durable_Decision,
	next_ev_id:       u64,
	bedrock:          Bedrock_Provider,

	// Previous diff snapshot maps (reused with 0 steady-state allocs)
	diff_initialized: bool,
	prev_diff_nodes:  map[u64]Diff_Snap_Node,
	cur_diff_nodes:   map[u64]Diff_Snap_Node,
	prev_diff_edges:  map[u64]Diff_Snap_Edge,
	cur_diff_edges:   map[u64]Diff_Snap_Edge,
	prev_part_nodes:  map[u32][dynamic]u64,
	prev_part_edges:  map[u32][dynamic]u64,
	last_diff:        Certified_Diff_Feed,

	// Reusable scratch arenas (0 steady-state allocations on No_Op / warm incremental)
	plan:             Invalidation_Plan,
	direct_t_digs:    [dynamic][32]u8,
	direct_blooms:    [dynamic][4]u64,
	dirty_set_tmp:    map[u32]struct{},
	sub_scratch:      sub.Substrate_Scratch,
	lens_dfa:         sub.Lens_Automaton,
	eyes_scratch:     eye.Eyes_Scratch,
	eyes_batch:       eye.Evidence_Batch,
	prep_tmp:         eye.Prepared_Source,
	last_stats:       Ingest_Stage_Stats,

	// Staging scratch buffers for partition graph projection
	proj_nodes:       [dynamic]grp.Partition_Input_Node,
	proj_edges:       [dynamic]grp.Partition_Input_Edge,
	proj_binds:       [dynamic]grp.Partition_Input_Binding,
	proj_ev_pool:     [dynamic]u32,
	proj_ev_lens:     [dynamic]int,
	proj_mentions:    [dynamic]sub.External_Mention,
	proj_cues:        [dynamic]sub.External_Cue,
	proj_str_buf:     [dynamic]u8,
	norm_tmp_buf:     [dynamic]u8,
	proj_str_ranges:  [dynamic][2]int,
}
