package pharos_substrate

// ── Core Revision & Lazy Snippet-Free Handles ────────────────────────────────

Source_Id :: distinct u32
Rev_Id    :: distinct u32

UNSET_U32 :: max(u32)
DEFAULT_CORE_MAX_BYTES :: u32(65_536)

Text_Handle :: struct {
	rev_id:     Rev_Id,
	start_byte: u32,
	end_byte:   u32,
}

Read_Policy :: enum u8 {
	Require_Current  = 0,
	Allow_Historical = 1,
}

Resolve_Status :: enum u8 {
	Ok                    = 0,
	Unbound               = 1,
	Stale                 = 2,
	Withdrawn             = 3,
	Out_Of_Bounds         = 4,
	Invalid_Utf8_Boundary = 5,
	Digest_Mismatch       = 6,
}

Source_Revision :: struct {
	source_id:     Source_Id,
	rev_id:        Rev_Id,
	blake3_digest: [32]u8,
	byte_len:      u32,
	generation:    u64,
	parent_rev_id: Rev_Id,
	is_current:    bool,
	is_withdrawn:  bool,
	data_off:      u64, // Offset into Source_Table byte arena
}

Source_Table :: struct {
	revisions:      [dynamic]Source_Revision, // Indexed by u32(rev_id) (0 invalid)
	current_by_src: [dynamic]Rev_Id,          // Indexed by u32(source_id) (0 invalid)
	blob_arena:     [dynamic]u8,              // Deduplicated or append-only UTF-8 arena
	dedup_map:      map[[32]u8]u64,           // Optional content dedup (digest -> data_off)
	generation:     u64,
}

// ── Structural Substrate (#soa Flat Arrays, 100% Snippet-Free) ───────────────

Dialogue_Boundary_Hint :: enum u8 {
	None            = 0,
	Opens_Quote     = 1,
	Closes_Quote    = 2,
	Quoted_Sentence = 3,
	Dialogue_Line   = 4,
}

Sentence_Quality :: enum u8 {
	Empty                   = 0,
	Fragment                = 1,
	Complete                = 2,
	Run_On                  = 3,
	No_Terminal_Punctuation = 4,
}

Chapter_Span :: struct {
	handle:          Text_Handle,
	title_handle:    Text_Handle,
	paragraph_start: u32,
	paragraph_end:   u32,
	sentence_start:  u32,
	sentence_end:    u32,
	token_count:     u32,
	content_hash:    u64,
}

Paragraph_Span :: struct {
	handle:         Text_Handle,
	chapter_index:  u32,
	sentence_start: u32,
	sentence_end:   u32,
	token_count:    u32,
	content_hash:   u64,
	dialogue_hint:  Dialogue_Boundary_Hint,
}

Sentence_Span :: struct {
	handle:          Text_Handle,
	paragraph_index: u32,
	chapter_index:   u32,
	token_count:     u32,
	content_hash:    u64,
	quality:         Sentence_Quality,
	dialogue_hint:   Dialogue_Boundary_Hint,
}

Base_Chunk :: struct {
	handle:          Text_Handle,
	sentence_start:  u32,
	sentence_end:    u32,
	paragraph_start: u32,
	paragraph_end:   u32,
	chapter_index:   i32, // -1 if none
	token_count:     u32,
	content_hash:    u64,
	dialogue_hint:   Dialogue_Boundary_Hint,
}

Chunker_Config :: struct {
	chunk_size: u32,
	overlap:    u32,
}

DEFAULT_CHUNKER_CONFIG :: Chunker_Config{
	chunk_size = 500,
	overlap    = 100,
}

Structural_Substrate :: struct {
	rev_id:          Rev_Id,
	byte_len:        u32,
	base_chunks:     #soa[dynamic]Base_Chunk,
	sentences:       #soa[dynamic]Sentence_Span,
	paragraphs:      #soa[dynamic]Paragraph_Span,
	chapters:        #soa[dynamic]Chapter_Span,
	uncovered_bytes: u32, // Always 0 for lossless partitions; measured explicitly for base chunks
}

// ── Zipper Interval Overlay (Flat Sorted Forest + Cross-Boundary Overlaps) ──

Interval_Kind :: enum u8 {
	Chapter        = 0,
	Paragraph      = 1,
	Sentence       = 2,
	Base_Chunk     = 3,
	Partition_Core = 4,
	Lens_Chunk     = 5,
	Custom_Span    = 6,
}

Interval_Entry :: struct {
	start_byte: u32,
	end_byte:   u32,
	max_end:    u32, // Prefix running maximum of end_byte for O(log N + K) interval pruning
	kind:       Interval_Kind,
	sub_tag:    u8,  // e.g. Lens_Kind or Partition index tag
	flags:      u16,
	item_idx:   u32, // Index into #soa array or slice
}

Overlay_Index :: struct {
	rev_id:     Rev_Id,
	byte_len:   u32,
	entries:    [dynamic]Interval_Entry,
	is_sorted:  bool,
}

// ── Ingestion Core/Halo Partitions (Provably 0 Uncovered Bytes) ──────────────

Partition_Config :: struct {
	max_core_bytes: u32,
	halo_sentences: u32,
	halo_min_bytes: u32,
}

DEFAULT_PARTITION_CONFIG :: Partition_Config{
	max_core_bytes = DEFAULT_CORE_MAX_BYTES,
	halo_sentences = 2,
	halo_min_bytes = 512,
}

Core_Halo_Partition :: struct {
	index:          u32,
	core_handle:    Text_Handle, // Contiguous [core_start, core_end): union covers [0..byte_len) with 0 gaps!
	halo_handle:    Text_Handle, // Expanded [halo_start, halo_end) enclosing core_handle
	sentence_start: u32,
	sentence_end:   u32,
}

Partition_Set :: struct {
	rev_id:          Rev_Id,
	byte_len:        u32,
	partitions:      #soa[dynamic]Core_Halo_Partition,
	uncovered_bytes: u32, // Verified 0
}

// ── Dynamic Lens Chunker (8 Lenses, Snippet-Free, Zero scirs2_text) ──────────

Lens_Kind :: enum u8 {
	Entity        = 0,
	Relationship  = 1,
	Event         = 2,
	Temporal      = 3,
	Causal        = 4,
	Attribute     = 5,
	Worldbuilding = 6,
	Evidence      = 7,
}

LENS_COUNT :: 8

Lens_Cue_Kind :: enum u8 {
	Entity_Alias  = 0,
	Relation_Cue  = 1,
	Event_Cue     = 2,
	Temporal_Cue  = 3,
	Causal_Cue    = 4,
	Evidence_Cue  = 5,
	Structure_Cue = 6,
	Guard_Cue     = 7,
}

External_Cue :: struct {
	start_byte: u32,
	end_byte:   u32,
	kind:       Lens_Cue_Kind,
	cue_id:     u32,
}

External_Mention :: struct {
	mention_id:     u64,
	start_byte:     u32,
	end_byte:       u32,
	sentence_index: u32,
	kind:           u8, // 0=Named, 1=Nominal, 2=Pronoun
	vote_mask:      u16,
	norm_hash:      u64,
}

External_Hint_Kind :: enum u8 {
	Entity_Dense_Region  = 0,
	Entity_Pair          = 1,
	Named_Event          = 2,
	Role_Title_Appos     = 3,
	Alias_Identity       = 4,
	Dialogue_Speaker     = 5,
	Relationship         = 6,
	Adjudication         = 7,
}

External_Hint :: struct {
	hint_id:        u32,
	kind:           External_Hint_Kind,
	start_byte:     u32,
	end_byte:       u32,
	sentence_start: u32,
	sentence_end:   u32,
}

Lens_Edge_Kind :: enum u8 {
	Same_Normalized_Surface = 0,
	Known_Alias_Match       = 1,
	Fuzzy_Alias_Match       = 2,
	Apposition              = 3,
	Dependency_Core_Arg     = 4,
	Speaker_Continuity      = 5,
	Pronoun_Candidate       = 6,
	Nearby_Repetition       = 7,
	Model_Label_Compat      = 8,
}

External_Mention_Edge :: struct {
	left_idx:  u32, // Index in mentions slice (or looked up)
	right_idx: u32,
	kind:      Lens_Edge_Kind,
}

Lens_Chunker_Config :: struct {
	enabled_mask:     u8, // Bitmask of Lens_Kind (default 0xFF = all 8)
	ctx_sentences:    [LENS_COUNT]u8,
	max_chunk_bytes:  u32,
}

DEFAULT_LENS_CONFIG :: Lens_Chunker_Config{
	enabled_mask    = 0xFF,
	ctx_sentences   = {1, 1, 1, 1, 1, 1, 1, 1},
	max_chunk_bytes = 1_800,
}

// Snippet-free Lens_Chunk: carries only byte handles, structural bounds, and pooled IDs
Lens_Chunk :: struct {
	id_hash:          u64,
	lens:             Lens_Kind,
	handle:           Text_Handle,
	base_chunk_start: u32,
	base_chunk_end:   u32,
	sentence_start:   u32,
	sentence_end:     u32,
	trigger_off:      u32,
	trigger_len:      u16,
	mention_off:      u32,
	mention_len:      u16,
	ext_cue_off:      u32,
	ext_cue_len:      u16,
	ext_hint_off:     u32,
	ext_hint_len:     u16,
	content_hash:     u64,
}

Lens_Result :: struct {
	chunks:       #soa[dynamic]Lens_Chunk,
	trigger_pool: [dynamic]u16, // Trigger phrase dictionary IDs (0 text copies!)
	mention_pool: [dynamic]u64, // Mention IDs
	ext_cue_pool: [dynamic]u32, // External cue IDs
	ext_hint_pool:[dynamic]u32, // External hint IDs
	counts_by_lens: [LENS_COUNT]u32,
}

// ── Reusable Workspace Scratch (0 Steady-State Allocations) ──────────────────

Sentence_Cue_Mask :: struct {
	lens_bits:    u8,     // Which static trigger lenses fired in this sentence
	trigger_bits: [3]u64, // Bitmask of up to 192 static trigger phrase IDs matched in sentence
	flags:        u16,    // Extra flags (year-anchor, citation, effect-lead, cause-lead, etc.)
	mention_off:  u32,
	mention_len:  u16,
	cue_off:      u32,
	cue_len:      u16,
	hint_off:     u32,
	hint_len:     u16,
}

Draft_Key :: struct {
	lens:  u8,
	start: u32,
	end:   u32,
	hash:  u64,
}

Substrate_Scratch :: struct {
	// Structural parser temp buffers (0 steady-state allocs)
	para_starts:    [dynamic]u32,
	para_ends:      [dynamic]u32,
	para_chap:      [dynamic]u32,
	chap_starts:    [dynamic]u32,
	chap_ends:      [dynamic]u32,
	chap_tstarts:   [dynamic]u32,
	chap_tends:     [dynamic]u32,
	// Lens AC / cue temp buffers
	sent_cues:      [dynamic]Sentence_Cue_Mask,
	sent_mentions:  [dynamic]u32,
	sent_ext_cues:  [dynamic]u32,
	sent_ext_hints: [dynamic]u32,
	seen_drafts:    map[Draft_Key]u32,
	seen_stamp:     u32,
	tmp_triggers:   [dynamic]u16,
	tmp_mentions:   [dynamic]u64,
	tmp_cues:       [dynamic]u32,
	tmp_hints:      [dynamic]u32,
}
