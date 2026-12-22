package wavefront_ocellus

MAX_QUERY_SCALARS :: 32
SLAB_CAP          :: 64
MAX_RADIUS        :: 2
MAX_INLINE_PREFIX :: 16
MAX_READERS       :: 64
ARENA_CHUNK_SIZE  :: 64 * 1024

Policy :: enum u8 {
	Levenshtein = 0,
	Osa         = 1,
}

Scalar_Width :: enum u8 {
	U8  = 0, // ASCII / Latin-1 (1 B/scalar)
	U16 = 1, // BMP Unicode     (2 B/scalar)
	U32 = 2, // Full Unicode    (4 B/scalar)
}

// 1,984 B fixed array block (31 cache lines) + 64 B metadata tail (1 cache line) = 2,048 B exact (32 cache lines).
Slab_64 :: struct #align(64) {
	planes:       [64]u64, // 512 B: Transposed 64x64 FULL-KEY hash bit-planes
	row_masks:    [64]u64, // 512 B: Row-wise FULL-KEY hash masks
	values:       [64]u64, // 512 B: Map u64 payload (or Set ID)
	offsets:      [64]u32, // 256 B: Start scalar offset inside `scalars`
	lens:         [64]u16, // 128 B: Total key length in Unicode scalars
	sorted_order: [64]u8,  //  64 B: Logical sorted slot order (used by ART leaves)

	// 64 B metadata tail (1 cache line, mirrors ART internal summary fields + ACL region mask).
	char_mask_or:  u64,          // Bitwise OR of row_masks[0..<count]
	created_epoch: u64,          // Writer tx_epoch for in-place uncommitted mutation
	scalars:       []u8,         // Arena-backed packed suffix scalars (u8/u16/u32 LE)
	used_scalars:  u32,          // Next free scalar index in `scalars`
	region_mask:   u32,          // Conservative OR of ConsultsOnly/TwoCell regions in this slab
	prefix_len:    u16,          // 0 in standalone slabs; ART depth in leaves
	min_len:       u16,          // Minimum full key length in slab
	max_len:       u16,          // Maximum full key length in slab
	count:         u8,           // Live slots in 0..=64
	width:         Scalar_Width, // Adaptive scalar width
	_tail_pad:     [16]u8,       // Pad tail to exact 64 B cache line
}

#assert(align_of(Slab_64) == 64)
#assert(size_of(Slab_64) == 2048)
#assert(offset_of(Slab_64, char_mask_or) == 1984)

// Exact 40-byte prefix-resumable Hyyrö OSA/Levenshtein state.
Hyyro_State :: struct {
	vp:      u64, // Init: ~u64(0)
	vn:      u64, // Init: 0
	d0_prev: u64, // Init: ~u64(0)
	pm_prev: u64, // Init: 0
	score:   u64, // Init: u64(q_len)
}

#assert(size_of(Hyyro_State) == 40)

// Cache-packed compiled query: hot prefilter & shift fields fit inside cache line 0 (64 B).
Query_Compiled :: struct #align(64) {
	mask:         u64,
	top_bit:      u64,                     // Valid when len > 0
	top_shift:    u64,                     // Valid when len > 0
	len:          u16,
	radius:       u8,
	policy:       Policy,
	unique_cnt:   u8,
	ext_cnt:      u8,
	_hot_pad:     [34]u8,                  // Pad hot header to exact 64 B
	ascii_peq:    [128]u32,                // O(1) ASCII fast path (valid for len <= 32)
	unique_runes: [MAX_QUERY_SCALARS]rune, // Distinct scalars in q (for lb == k frontier shortcut)
	ext_scalars:  [MAX_QUERY_SCALARS]rune, // Non-ASCII distinct scalars in q
	ext_peq:      [MAX_QUERY_SCALARS]u32,
}

#assert(align_of(Query_Compiled) == 64)
#assert(offset_of(Query_Compiled, ascii_peq) == 64)

Slab_Match :: struct {
	slot:  u8,
	dist:  u8,
	value: u64,
}

Node_Kind :: enum u8 {
	Leaf_Slab = 0,
	Node4     = 1,
	Node16    = 2,
	Node48    = 3,
	Node256   = 4,
	Node_Wide = 5,
}

// Low bit = 1 denotes Leaf_Slab pointer (always 64-byte aligned); 0 denotes internal Node_Header.
Node_Ref :: distinct uintptr

Node_Header :: struct #align(16) {
	char_mask_or:    u64,
	terminal_val:    u64,
	created_epoch:   u64,
	region_mask:     u32, // Conservative OR of terminal_region and children's region_masks
	terminal_region: u32, // Region bitmask for terminal key stored at this node
	min_len:         u16,
	max_len:         u16,
	prefix_len:      u16,
	child_count:     u16,
	kind:            Node_Kind,
	prefix_width:    Scalar_Width,
	has_terminal:    bool,
	prefix_inline:   [MAX_INLINE_PREFIX]u8,
	prefix_ext:      []rune,
}

Node4 :: struct #align(16) {
	using hdr: Node_Header,
	keys:      [4]rune,
	children:  [4]Node_Ref,
}

Node16 :: struct #align(16) {
	using hdr: Node_Header,
	tags:      [16]u8,
	keys:      [16]rune,
	children:  [16]Node_Ref,
}

Node48 :: struct #align(16) {
	using hdr: Node_Header,
	index:     [256]u8, // 0xFF = empty; 0..47 = slot in `children`
	children:  [48]Node_Ref,
}

Node256 :: struct #align(16) {
	using hdr: Node_Header,
	children:  [256]Node_Ref,
}

Node_Wide :: struct #align(16) {
	using hdr: Node_Header,
	keys:      []rune,
	children:  []Node_Ref,
}

// ---- Per-Epoch Bump Arena ----

Arena_Chunk :: struct {
	data: []u8,
	used: int,
}

Epoch_Arena :: struct {
	chunks:          [dynamic]Arena_Chunk,
	total_allocated: int,
}

// ---- EBR Reader Slot & Persistent ART Root ----

Epoch_Slot :: struct #align(64) {
	pinned_epoch: u64,
}

#assert(align_of(Epoch_Slot) == 64)

Retired_Arena :: struct {
	retire_epoch: u64,
	arena:        ^Epoch_Arena,
}

Snapshot :: struct {
	root:        Node_Ref,
	epoch:       u64,
	reader_slot: int,
}

// ---- TwoCell / ConsultsOnly ACL View (Blowup #2 Guard) ----

TwoCell_View :: struct {
	permitted_view_p: u32,  // Bitmask P_i of permitted cells/regions
	consult_region_r: u32,  // Requested consultation region R (must satisfy R ⊆ P_i)
	hidden_cells:     u32,  // Cells explicitly classified hidden (sanity disjunct from P_i)
	strict_acl:       bool, // Refuse fail-closed immediately on any tainted node/slab
}

TwoCell_Trace_Entry :: struct {
	kind:        Node_Kind,
	depth:       u16,
	region_mask: u32,
	min_len:     u16,
	max_len:     u16,
	char_mask:   u64,
}

// ---- Flight Moments 0-Wait Guard (Blowup #5 Guard) ----

Flight_Refusal :: enum u8 {
	Ok_Zero_Wait                 = 0,
	Refused_Global_Stat_Drift    = 1,
	Refused_Rebalance_In_Flight  = 2,
	Refused_Depth_At_Or_Beyond_D = 3,
	Refused_Horizon_Overlap      = 4,
	Refused_Global_Stat_Mutation = 5,
}

Pending_Mutation :: struct {
	active:              bool,
	hop_depth_d:         u16,
	is_rebalancing:      bool,
	mutates_global_stat: bool,
	path_prefix:         [MAX_QUERY_SCALARS]rune,
	path_len:            u16,
}

Flight_Guard :: struct {
	pinned_stat_epoch:  u64,
	current_stat_epoch: u64,
	pending:            Pending_Mutation,
}

Flight_Result :: struct {
	allowed:                 bool,
	bit_identical_guarantee: bool,
	reason:                  Flight_Refusal,
	matches_emitted:         u32,
	nodes_popped:            u32,
	slabs_verified:          u32,
}

// ---- Wavefront Iterator & Zero-Alloc Caller Scratch ----

Wave_Frame :: struct {
	ref:         Node_Ref,
	depth:       u16,
	state:       Hyyro_State,
	prefix_done: bool,
}

Wavefront_Match :: struct {
	dist:  u8,
	value: u64,
}

Wave_Status :: enum u8 {
	Complete           = 0,
	Incomplete_Work    = 1,
	Incomplete_Results = 2,
	Incomplete_Scratch = 3,
	Refused_Acl        = 4,
}

Wavefront_Scratch :: struct {
	nodes:        [MAX_RADIUS + 1][]Wave_Frame,
	ready:        [MAX_RADIUS + 1][]Wavefront_Match,
	slab_matches: []Slab_Match,
	trace:        []TwoCell_Trace_Entry, // Optional; nil disables tracing
	owned:        bool,
}

Wavefront_Iter :: struct {
	q:                        Query_Compiled,
	scratch:                  ^Wavefront_Scratch,
	nodes_len:                [MAX_RADIUS + 1]int,
	ready_len:                [MAX_RADIUS + 1]int,
	cur_cost:                 u8,
	work_used:                u32,
	work_limit:               u32,
	results_used:             u32,
	results_limit:            u32,
	nodes_popped:             u32,
	slabs_verified:           u32,
	slabs_prefilter_survived: u32,
	keys_scored:              u32,
	acl_blocked_nodes:        u32,
	consult_mask:             u32,
	trace_len:                int,
	two_cell:                 ^TwoCell_View,
	status:                   Wave_Status,
	finished:                 bool,
}

// ---- Structural O(Delta log N) Diff Iterator ----

ART_KV :: struct {
	key:   []rune,
	value: u64,
}

Diff_Op :: enum u8 {
	Insert = 0,
	Delete = 1,
	Update = 2,
}

Diff_Entry :: struct {
	op:      Diff_Op,
	key:     []rune,
	old_val: u64,
	new_val: u64,
}

Diff_Edge_Child :: struct {
	r:   rune,
	ref: Node_Ref,
}

Diff_Frame_Kind :: enum u8 {
	Pair           = 0,
	Subtree        = 1,
	Merge_Leaf     = 2,
	Merge_Children = 3,
	Merge_KV       = 4,
	Restore_Prefix = 5,
}

Diff_Frame :: struct {
	kind:       Diff_Frame_Kind,
	a:          Node_Ref,
	b:          Node_Ref,
	op:         Diff_Op,
	depth:      int,
	target_len: int,
	ia:         int,
	ib:         int,
	ca:         []Diff_Edge_Child,
	cb:         []Diff_Edge_Child,
	kva:        []ART_KV,
	kvb:        []ART_KV,
}

Diff_Iter :: struct {
	stack:            [dynamic]Diff_Frame,
	pfx:              [dynamic]rune,
	skipped_subtrees: int,
	finished:         bool,
}
