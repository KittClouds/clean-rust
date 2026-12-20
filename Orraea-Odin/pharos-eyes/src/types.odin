package pharos_eyes

import sub "../../pharos-substrate/src"
import df1 "../../dragonfly-x/src"
import df2 "../../dragonfly-spanner/src"
import cx  "../../chrysalis-x/src"

MAX_SURFACE_BYTES       :: 256
MAX_ALIASES_PER_ENTITY  :: 64
MAX_ADMITTED_KEYS       :: 200_000
MAX_APPROX_SCALARS      :: 32
MAX_APPROX_CAND_SCALARS :: 34
MAX_PHRASE_TOKENS_V1    :: 4

// VPA / Structural Token.classes reserved bits
CLASS_SCOPE_OPEN  :: u8(60)
CLASS_SCOPE_CLOSE :: u8(61)

Norm_Profile :: enum u8 {
	Alex_Surface_V1   = 1, // Exact legacy dragonfly-alex parity
	Pharos_Unicode_V3 = 3, // Full Unicode alphanumeric + >4-token literal surfaces
}

Entity_Kind :: enum u8 {
	Unknown      = 0,
	Character    = 1,
	Location     = 2,
	Npc          = 3,
	Item         = 4,
	Faction      = 5,
	Organization = 6,
	Event        = 7,
	Symbol       = 8, // Foundry code entity compatibility
}

// Stable authority-qualified logical identity (external BC1 / registry identity).
// Strictly separated from generation-local dense surface/posting indices.
Entity_Handle :: struct {
	authority_ns: u32,
	scope_id:     u32, // 0 = global scope
	entity_id:    u64,
	acl_mask:     u64, // 64-bit principal visibility mask (checked pre-exposure)
	kind:         Entity_Kind,
	quarantined:  bool,
	class_bit:    u8,  // Optional 0..59 Token.classes bit projected onto Eye II (0xFF = none)
}

NO_CLASS_BIT :: u8(0xFF)

Surface_Refusal :: enum u8 {
	None = 0,
	Empty,
	No_Meaningful_Token,
	Too_Many_Tokens,  // Only under .Alex_Surface_V1 (>4)
	Too_Long,         // >256 normalized bytes
	Too_Many_Aliases, // >64 aliases on one entity
	Store_Full,       // >200,000 admitted keys
	Duplicate_Surface,
	Entity_Not_Found,
}

Prepared_Token :: struct {
	tok:              df2.Token, // id (FNV-1a-32), raw byte start/end (slice-relative), classes: u64
	norm_start:       u32,       // Slice inside Prepared_Source.norm_bytes
	norm_end:         u32,
	is_stop_word:     bool,
	covered_by_exact: bool,      // Set by Eye I when resolved by an eligible exact/blocked span
}

Prepared_Source :: struct {
	rev_id:         sub.Rev_Id,
	base_raw_byte:  u32,
	profile:        Norm_Profile,
	norm_bytes:     [dynamic]u8,
	norm_raw_start: [dynamic]u32,
	norm_raw_end:   [dynamic]u32,
	tokens:         [dynamic]Prepared_Token,
	df2_tokens:     [dynamic]df2.Token,  // Flat view passed straight to dragonfly-spanner
	df2_regions:    [dynamic]df2.Region, // Sentence/slice regions
}

// ── Authority Registry & Component-Digest Compiled Generation ────────────────

Entity_Slot :: distinct u32

Admitted_Surface :: struct {
	entity_slot: Entity_Slot,
	pattern:     []u8,   // Canonical normalized surface bytes (stop words kept)
	phrase_key:  []u8,   // Meaningful tokens joined by '\x01'
	scope_id:    u32,
}

Authority_Registry :: struct {
	entities:         [dynamic]Entity_Handle,
	alias_counts:     [dynamic]u16,
	surfaces:         [dynamic]Admitted_Surface,
	surface_arena:    [dynamic]u8, // Backing storage for surface patterns & phrase keys
	seen_entity_surf: map[u64]struct{}, // hash(entity_slot, pattern) -> unique check per entity
	approx_anchors:   [dynamic]Approx_Anchor,
	anchor_seen:      map[u64]u32, // hash(anchor_text) -> index in approx_anchors
	anchor_slots:     [dynamic]Entity_Slot,
}

Approx_Anchor :: struct {
	key_off:  u32,
	key_len:  u32,
	slot_off: u32,
	slot_len: u32,
}

Surface_Bucket :: struct {
	off: u32,
	len: u32,
}

Compile_Reuse_Stats :: struct {
	reused_eye1: bool,
	reused_eye2: bool,
	reused_eye3: bool,
}

Compiled_Generation :: struct {
	generation_id:    u64,
	profile:          Norm_Profile,
	authority_digest: [32]u8,
	lexicon_digest:   [32]u8,
	approx_digest:    [32]u8,
	rules_digest:     [32]u8,

	entities:         []Entity_Handle,

	// Eye I: Dragonfly-X (+ Two-Tier Bentley-Saxe Incremental Delta)
	eye1:               df1.Automaton,
	eye1_moved:         bool,
	eye1_buckets:       [dynamic]Surface_Bucket, // Indexed by pat_id (0 .. pat_count-1)
	eye1_slot_pool:     [dynamic]Entity_Slot,
	eye1_delta:         ^df1.Dynamic_Dragonfly,
	eye1_surface_count: u32,
	eye1_reg_ptr:       ^Authority_Registry,
	eye1_pat_arena:     [dynamic]u8,
	eye1_pat_offs:      [dynamic]u32,
	eye1_pat_lens:      [dynamic]u32,
	eye1_pat_next:      [dynamic]i32,
	eye1_hash_head:     map[u64]i32,

	// Eye II: Dragonfly-II-X
	eye2:             df2.Program,
	eye2_moved:       bool,
	rule_arena_owned: df2.Pattern_Arena,

	// Eye III: Chrysalis-X Shifted-Cut
	eye3:             cx.Shifted_Cut_Index,
	eye3_moved:       bool,
	eye3_buckets:     []Surface_Bucket, // Indexed by Shifted_Cut value (bucket_idx)
	eye3_slot_pool:   []Entity_Slot,
	eye3_str_off:     []u32, // Raw normalized anchor bytes offset per bucket
	eye3_str_len:     []u16,
	eye3_str_arena:   []u8,
}

// ── Selective Three-Eyes Orchestrator & Evidence Batch ───────────────────────

Recruitment_Mode :: enum u8 {
	Exact_Only      = 0, // Eye I only
	Structural_Only = 1, // Eye II only (over prepared + caller-annotated tokens)
	Approx_Only     = 2, // Eye III only (explicit unresolved tokens)
	Compose         = 3, // Selective Eye I -> Eye II -> targeted Eye III
	Diagnostic_All  = 4, // Run all three unconditionally for oracle comparison
}

Eyes_Policy :: struct {
	mode:               Recruitment_Mode,
	scope_id:           u32,         // Query scope (matches handle.scope_id == 0 || == scope_id)
	principal_acl:      u64,         // Checked BEFORE exposure or counting toward limits
	legacy_alex_approx: bool,        // Enable dragonfly-lev::alex_profile admission gate on Eye III
	approx_radius:      u8,          // 0..=2
	approx_on_cue_only: bool,        // Fire Eye III only on tokens inside/near Eye II cue hits
	// Explicit per-organ budgets (PH-03 P0/P4 — never silent truncation):
	max_exact_matches:  u32,
	max_struct_work:    u64,
	max_struct_matches: u32,
	max_approx_queries: u32,
	max_approx_results: u32,
	max_total_evidence: u32,
}

DEFAULT_EYES_POLICY :: Eyes_Policy{
	mode               = .Compose,
	scope_id           = 0,
	principal_acl      = max(u64),
	legacy_alex_approx = false,
	approx_radius      = 1,
	approx_on_cue_only = false,
	max_exact_matches  = 1_000_000,
	max_struct_work    = 2_000_000_000,
	max_struct_matches = 1_000_000,
	max_approx_queries = 1_000_000,
	max_approx_results = 1_000_000,
	max_total_evidence = 2_000_000,
}

Engine_Kind :: enum u8 {
	Exact_Aho          = 1, // Eye I (Dragonfly-X)
	Structural_Spanner = 2, // Eye II (Dragonfly-II-X)
	Approx_Osa         = 3, // Eye III (Chrysalis-X Shifted-Cut)
}

Evidence_Tier :: enum u8 {
	Observation = 0, // Direct lexical/structural witness
	Candidate   = 1, // Unresolved/ambiguous/approximate candidate (never Accepted authority)
}

Match_Disposition :: enum u8 {
	Resolved_Unique = 0, // Single eligible authorized entity
	Ambiguous_Tie   = 1, // Multiple eligible entities (all handles preserved; occupies S14 interval)
	Quarantined     = 2, // Matched quarantined entity (occupies S14 interval; flagged explicitly)
	Structural_Hit  = 3, // Eye II rule hit with capture spans
}

Evidence_Capture :: struct {
	has_value:   bool,
	token_start: u32,
	token_end:   u32,
	raw_start:   u32,
	raw_end:     u32,
}

Evidence_Record :: struct {
	engine:         Engine_Kind,
	tier:           Evidence_Tier,
	disposition:    Match_Disposition,
	edit_distance:  u8, // 0 for Eye I/II; 0..=2 for Eye III
	rev_id:         sub.Rev_Id,
	generation_id:  u64,
	rule_or_pat_id: u32,
	raw_start:      u32, // Exact original UTF-8 byte start
	raw_end:        u32, // Exact original UTF-8 byte end (exclusive)
	tok_start:      u32,
	tok_end:        u32,
	handles_off:    u32, // Slice into Evidence_Batch.handle_pool
	handles_len:    u16,
	caps_off:       u32, // Slice into Evidence_Batch.cap_pool
	caps_len:       u8,
}

Batch_Status_Kind :: enum u8 {
	Complete   = 0,
	Incomplete = 1,
}

Batch_Limit_Reason :: enum u8 {
	None             = 0,
	Exact_Budget     = 1,
	Struct_Work      = 2,
	Struct_Active    = 3,
	Struct_Matches   = 4,
	Approx_Queries   = 5,
	Approx_Results   = 6,
	Total_Evidence   = 7,
}

Batch_Diagnostics :: struct {
	exact_scanned_bytes:      u64,
	exact_hits_emitted:       u32,
	struct_hits_emitted:      u32,
	approx_queries_run:       u32,
	approx_oversized_skipped: u32, // >32 scalars explicit typed refusal counter
	approx_hits_emitted:      u32,
	partitions_scanned:       u32,
	status:                   Batch_Status_Kind,
	reason:                   Batch_Limit_Reason,
	source_status:            sub.Resolve_Status,
}

Evidence_Batch :: struct {
	records:     [dynamic]Evidence_Record,
	handle_pool: [dynamic]Entity_Handle,
	cap_pool:    [dynamic]Evidence_Capture,
	diag:        Batch_Diagnostics,
}

// Legacy compatibility verdict matching dragonfly-lev::alex_profile
Legacy_Approx_Status :: enum u8 {
	Exact       = 0,
	Approximate = 1,
	Rejected    = 2,
	Unsupported = 3, // > 32 scalars
}

Legacy_Approx_Verdict :: struct {
	status:   Legacy_Approx_Status,
	distance: u8,
	radius:   u8,
}

// ── Reusable Eyes_Scratch (Zero Steady-State Allocations) ────────────────────

Seam_Key :: struct {
	engine:         Engine_Kind,
	rule_or_pat_id: u32,
	raw_start:      u32,
	raw_end:        u32,
	cap_hash:       u64,
}

Eyes_Scratch :: struct {
	prep:         Prepared_Source,
	df1_scratch:  df1.Scratch,
	df1_matches:  [dynamic]df1.Match,
	df1_filtered: [dynamic]df1.Match,
	df2_scratch:  df2.Scratch,
	df2_matches:  df2.Matches,
	cx_matches:   [dynamic]cx.SC_Match,
	query_runes:  [dynamic]rune,
	cand_runes:   [dynamic]rune,
	auth_handles: [dynamic]Entity_Handle,
	cue_near_tok: [dynamic]bool,
	seam_seen:    map[Seam_Key]u32,
	seam_stamp:   u32,
}
