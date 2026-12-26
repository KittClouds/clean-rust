package dragonfly_spanner_a002

CAPTURE_SLOTS     :: 8
CLASS_IDS         :: 64
MAX_EQ_REGS       :: 4
UNSET_POS         :: max(u32)
GLUSHKOV_FAST_CAP :: 64
GLUSHKOV_WIDE_CAP :: 256

Token :: struct {
	id:      u32,
	start:   u32,
	end:     u32,
	classes: u64,
}

Region :: struct {
	first: u32,
	end:   u32,
}

Scope_Config :: struct {
	enabled:     bool,
	open_class:  u8,
	close_class: u8,
}

Prepared_Input :: struct {
	tokens:        []Token,
	regions:       []Region,
	normalization: u32,
	generation:    u64,
}

Compile_Limits :: struct {
	max_rules:        int,
	max_instructions: int,
	max_match_tokens: u32,
	max_repetition:   u32,
	max_depth:        u32,
}

DEFAULT_COMPILE_LIMITS :: Compile_Limits{
	max_rules        = 256,
	max_instructions = 16_384,
	max_match_tokens = 64,
	max_repetition   = 64,
	max_depth        = 64,
}

Scan_Limits :: struct {
	max_input_tokens: int,
	max_active:       int,
	max_work:         u64,
	max_matches:      int,
}

DEFAULT_SCAN_LIMITS :: Scan_Limits{
	max_input_tokens = 1_000_000,
	max_active       = 65_536,
	max_work         = 2_000_000_000,
	max_matches      = 1_000_000,
}

Compile_Status :: enum u8 {
	Ok = 0,
	Too_Many_Rules,
	Duplicate_Rule,
	Class_Out_Of_Range,
	Capture_Out_Of_Range,
	Nested_Capture,
	Empty_Alternation,
	Inverted_Bounds,
	Repetition_Too_Large,
	Pattern_Too_Deep,
	Nullable_Rule,
	Match_Too_Long,
	Program_Too_Large,
	Reg_Out_Of_Range,
	Invalid_Pattern,
}

Compile_Error :: struct {
	status: Compile_Status,
	rule:   u32,
	value:  u64,
	limit:  u64,
}

Scan_Status :: enum u8 {
	Ok = 0,
	Too_Many_Tokens,
	Invalid_Token,
	Tokens_Out_Of_Order,
	Regions_Not_Partition,
}

Scan_Error :: struct {
	status: Scan_Status,
	index:  int,
	value:  int,
	limit:  int,
}

Limit_Reason :: enum u8 {
	Active_Configurations = 0,
	Work                  = 1,
	Matches               = 2,
}

Status_Kind :: enum u8 {
	Complete   = 0,
	Incomplete = 1,
}

Status :: struct {
	kind:   Status_Kind,
	reason: Limit_Reason,
}

Capture_Span :: struct {
	has_value:   bool,
	token_start: u32,
	token_end:   u32,
	byte_start:  u32,
	byte_end:    u32,
}

Match_Record :: struct {
	rule:        u32,
	region:      u32,
	token_start: u32,
	token_end:   u32,
	byte_start:  u32,
	byte_end:    u32,
	cap_offset:  u32,
	cap_len:     u32,
}

Match_View :: struct {
	rule:        u32,
	region:      u32,
	token_start: u32,
	token_end:   u32,
	byte_start:  u32,
	byte_end:    u32,
	captures:    []Capture_Span,
}

Matches :: struct {
	records:       [dynamic]Match_Record,
	spans:         [dynamic]Capture_Span,
	status:        Status,
	normalization: u32,
	generation:    u64,
}

matches_init :: proc() -> Matches {
	return Matches{
		records = make([dynamic]Match_Record, 0, 128),
		spans   = make([dynamic]Capture_Span, 0, 256),
		status  = Status{kind = .Complete},
	}
}

matches_destroy :: proc(m: ^Matches) {
	delete(m.records)
	delete(m.spans)
	m^ = {}
}

matches_clear :: proc(m: ^Matches) {
	clear(&m.records)
	clear(&m.spans)
	m.status = Status{kind = .Complete}
}

matches_len :: #force_inline proc "contextless" (m: ^Matches) -> int {
	return len(m.records)
}

matches_get :: #force_inline proc "contextless" (m: ^Matches, idx: int) -> Match_View {
	r := m.records[idx]
	return Match_View{
		rule        = r.rule,
		region      = r.region,
		token_start = r.token_start,
		token_end   = r.token_end,
		byte_start  = r.byte_start,
		byte_end    = r.byte_end,
		captures    = m.spans[r.cap_offset : r.cap_offset + r.cap_len],
	}
}

// ---- Pattern AST Arena ----

Pat_Id :: distinct u32
PAT_INVALID :: max(Pat_Id)

Boundary :: enum u8 {
	Region_Start = 0,
	Region_End   = 1,
}

Pat_Kind :: enum u8 {
	Literal       = 0,
	Class         = 1,
	Any           = 2,
	Seq           = 3,
	Alt           = 4,
	Optional      = 5,
	Repeat        = 6,
	Gap           = 7,
	Capture       = 8,
	Boundary      = 9,
	// Layer 2 Sub-Turing Extensions
	Balanced_Skip = 10,
	Same_Scope    = 11,
	Gap_Without   = 12,
	Unordered     = 13,
	Not_Contains  = 14,
	Bind          = 15,
	Eq            = 16,
	Neq           = 17,
}

Pat_Node :: struct {
	kind:              Pat_Kind,
	u8_arg:            u8,    // class_id, capture_id, or eq reg_idx (0..3)
	boundary:          Boundary,
	u32_arg:           u32,   // literal_id
	min_cnt:           u32,
	max_cnt:           u32,
	forbidden_classes: u64,
	child_a:           Pat_Id, // body / first of Unordered / forbidden of Not_Contains
	child_b:           Pat_Id, // second of Unordered
	items_off:         u32,
	items_len:         u32,
}

Pattern_Arena :: struct {
	nodes: [dynamic]Pat_Node,
	lists: [dynamic]Pat_Id,
}

Rule :: struct {
	id:      u32,
	pattern: Pat_Id,
}

pat_arena_init :: proc() -> Pattern_Arena {
	return Pattern_Arena{
		nodes = make([dynamic]Pat_Node, 0, 64),
		lists = make([dynamic]Pat_Id, 0, 128),
	}
}

pat_arena_destroy :: proc(pa: ^Pattern_Arena) {
	delete(pa.nodes)
	delete(pa.lists)
	pa^ = {}
}

pat_add_node :: proc(pa: ^Pattern_Arena, n: Pat_Node) -> Pat_Id {
	id := Pat_Id(len(pa.nodes))
	append(&pa.nodes, n)
	return id
}

pat_literal :: proc(pa: ^Pattern_Arena, tok_id: u32) -> Pat_Id {
	return pat_add_node(pa, Pat_Node{kind = .Literal, u32_arg = tok_id})
}

pat_class :: proc(pa: ^Pattern_Arena, class_id: u8) -> Pat_Id {
	return pat_add_node(pa, Pat_Node{kind = .Class, u8_arg = class_id})
}

pat_any :: proc(pa: ^Pattern_Arena) -> Pat_Id {
	return pat_add_node(pa, Pat_Node{kind = .Any})
}

pat_seq :: proc(pa: ^Pattern_Arena, items: []Pat_Id) -> Pat_Id {
	off := u32(len(pa.lists))
	append(&pa.lists, ..items)
	return pat_add_node(pa, Pat_Node{kind = .Seq, items_off = off, items_len = u32(len(items))})
}

pat_alt :: proc(pa: ^Pattern_Arena, branches: []Pat_Id) -> Pat_Id {
	off := u32(len(pa.lists))
	append(&pa.lists, ..branches)
	return pat_add_node(pa, Pat_Node{kind = .Alt, items_off = off, items_len = u32(len(branches))})
}

pat_optional :: proc(pa: ^Pattern_Arena, body: Pat_Id) -> Pat_Id {
	return pat_add_node(pa, Pat_Node{kind = .Optional, child_a = body})
}

pat_repeat :: proc(pa: ^Pattern_Arena, body: Pat_Id, min_c, max_c: u32) -> Pat_Id {
	return pat_add_node(pa, Pat_Node{kind = .Repeat, child_a = body, min_cnt = min_c, max_cnt = max_c})
}

pat_gap :: proc(pa: ^Pattern_Arena, min_c, max_c: u32) -> Pat_Id {
	return pat_add_node(pa, Pat_Node{kind = .Gap, min_cnt = min_c, max_cnt = max_c})
}

pat_capture :: proc(pa: ^Pattern_Arena, cap_id: u8, body: Pat_Id) -> Pat_Id {
	return pat_add_node(pa, Pat_Node{kind = .Capture, u8_arg = cap_id, child_a = body})
}

pat_boundary :: proc(pa: ^Pattern_Arena, b: Boundary) -> Pat_Id {
	return pat_add_node(pa, Pat_Node{kind = .Boundary, boundary = b})
}

// Layer 2 Constructors
pat_balanced_skip :: proc(pa: ^Pattern_Arena, min_tokens, max_tokens: u32) -> Pat_Id {
	return pat_add_node(pa, Pat_Node{kind = .Balanced_Skip, min_cnt = min_tokens, max_cnt = max_tokens})
}

pat_same_scope :: proc(pa: ^Pattern_Arena, body: Pat_Id) -> Pat_Id {
	return pat_add_node(pa, Pat_Node{kind = .Same_Scope, child_a = body})
}

pat_gap_without :: proc(pa: ^Pattern_Arena, min_c, max_c: u32, forbidden_classes: u64) -> Pat_Id {
	return pat_add_node(pa, Pat_Node{kind = .Gap_Without, min_cnt = min_c, max_cnt = max_c, forbidden_classes = forbidden_classes})
}

pat_unordered :: proc(pa: ^Pattern_Arena, a, b: Pat_Id, max_gap: u32, forbidden_classes: u64 = 0) -> Pat_Id {
	return pat_add_node(pa, Pat_Node{kind = .Unordered, child_a = a, child_b = b, max_cnt = max_gap, forbidden_classes = forbidden_classes})
}

pat_not_contains :: proc(pa: ^Pattern_Arena, body, forbidden: Pat_Id) -> Pat_Id {
	return pat_add_node(pa, Pat_Node{kind = .Not_Contains, child_a = body, child_b = forbidden})
}

pat_bind :: proc(pa: ^Pattern_Arena, reg: u8, inner: Pat_Id) -> Pat_Id {
	return pat_add_node(pa, Pat_Node{kind = .Bind, u8_arg = reg, child_a = inner})
}

pat_eq :: proc(pa: ^Pattern_Arena, reg: u8) -> Pat_Id {
	return pat_add_node(pa, Pat_Node{kind = .Eq, u8_arg = reg})
}

pat_neq :: proc(pa: ^Pattern_Arena, reg: u8) -> Pat_Id {
	return pat_add_node(pa, Pat_Node{kind = .Neq, u8_arg = reg})
}

// ---- Glushkov Compiled Structures ----

Pos_Kind :: enum u8 {
	Literal       = 0,
	Class         = 1,
	Any           = 2,
	Balanced_Jump = 3, // Layer 2 VPA: jumps i -> match_close[i] + 1 in O(1)
}

Eq_Reg_Op :: enum u8 {
	None = 0,
	Bind = 1,
	Eq   = 2,
	Neq  = 3,
}

Glushkov_Pos :: struct {
	kind:              Pos_Kind,
	class_id:          u8,
	req_start_bound:   bool,   // Must start at region.first (only meaningful when p in first_mask)
	req_end_bound:     bool,   // Must end at region.end (only meaningful when p in last_mask)
	eq_reg_op:         Eq_Reg_Op,
	eq_reg_idx:        u8,
	min_bal_tokens:    u16,    // Balanced_Jump [min, max]
	max_bal_tokens:    u16,
	literal_id:        u32,
	forbidden_classes: u64,    // Layer 2 Gap_Without
	same_scope_enter:  u8,     // Bitmask/group entering Same_Scope
	same_scope_exit:   u8,     // Bitmask/group exiting Same_Scope
	cap_inst_ids:      [CAPTURE_SLOTS]u16, // Enclosing unique Capture AST instance ID per slot (0 = none)
}

// Positions that sit inside the same capture instances.
Cap_Group :: struct {
	mask:  u64,
	insts: [CAPTURE_SLOTS]u16,
}

Trigger_Kind :: enum u8 {
	Mandatory_Literal = 0,
	Mandatory_Class   = 1,
	Generic           = 2,
}

Anchor_Spec :: struct {
	kind:                Trigger_Kind,
	anchor_pos_mask:     u64,     // Glushkov positions forming mandatory cutset (<= 64 fast tier)
	anchor_wide_words:   []u64,   // Fallback wide cutset when pos_count > 64
	min_left_tokens:     u16,
	max_left_tokens:     u16,
	min_right_tokens:    u16,
	max_right_tokens:    u16,
	anchor_literals:     [8]u32,
	anchor_literal_cnt:  u8,
	anchor_class_mask:   u64,
	left_can_hit_anchor: bool,
	is_cut_point:        bool,    // True when every path crosses anchor at single deterministic cutset
}

// Local exact fallback node pool for pathological rules (has_empty_cap / Not_Contains / Layer 2 eq_regs if needed)
Compiled_Rule :: struct {
	id:               u32,
	slots:            u8,
	pos_count:        u16,
	min_tokens:       u16,
	max_tokens:       u16,
	uses_vpa:         bool,
	uses_eq_regs:     bool,
	uses_same_scope:  bool,
	has_not_contains: bool,
	has_empty_cap:    bool, // Empty Capture inside rule -> route through exact local window interpreter
	anchor:           Anchor_Spec,

	// Fast <= 64-position bit-parallel Glushkov tables
	first_mask:       u64,
	last_mask:        u64,
	follow:           []u64,
	follow_rev:       []u64,

	// Precomputed token_match masks when rule has no Region boundaries, no eq_regs, and no Balanced_Jump
	fast_mask_ready:  bool,
	any_pos_mask:     u64,       // Positions satisfied by any token without forbidden_classes/eq
	class_pos_mask:   [64]u64,   // Extra positions enabled per token class bit

	// Wide > 64-position fallback (multiples of u64 words)
	wide_stride:      u16,
	wide_first:       []u64,
	wide_last:        []u64,
	wide_follow:      []u64,
	wide_follow_rev:  []u64,

	positions:        []Glushkov_Pos,
	cap_groups:       []Cap_Group, // Fast tier only: positions split by enclosing capture instances

	// Clone of pattern AST (ONLY retained when has_empty_cap || has_not_contains)
	aux_arena:        Pattern_Arena,
	aux_root:         Pat_Id,
	not_contains_idx: i32, // Index into sub-rule table if has_not_contains
}

Lit_Bucket :: struct {
	key:       u32, // token.id (when occupied; check `valid`)
	valid:     bool,
	rules_off: u32,
	rules_len: u32,
}

Program :: struct {
	scope_cfg:        Scope_Config,
	rules:            []Compiled_Rule,
	aux_rules:        []Compiled_Rule, // Sub-automata for Not_Contains predicates
	lit_table:        []Lit_Bucket,    // Power-of-2 open-addressed robin-hood/linear table
	lit_table_mask:   u32,
	lit_rule_pool:    []u32,
	class_dispatch:   [64][]u32,
	active_cls_mask:  u64,
	generic_rules:    []u32,
	uses_vpa:         bool,
	max_rule_tokens:  u16,
	total_positions:  int,
}

Dedup_Key :: struct {
	rule_idx:    u32,
	token_start: u32,
	token_end:   u32,
	cap_hash:    u64,
}

Dedup_Entry :: struct {
	key:   Dedup_Key,
	stamp: u32,
}

Eval_Cap :: struct {
	has_val: bool,
	start:   u32,
	end:     u32,
}

Eval_State :: struct {
	pos:       u32,
	reg_bound: u8,
	regs:      [MAX_EQ_REGS]u32,
	caps:      [CAPTURE_SLOTS]Eval_Cap,
}

DEDUP_RING_SIZE :: 4096
DEDUP_RING_MASK :: DEDUP_RING_SIZE - 1

Scratch :: struct {
	// Layer 2 VPA region prepass (0 steady-state allocs)
	scope_depth: [dynamic]i32,
	match_close: [dynamic]u32,
	vpa_stack:   [dynamic]u32,

	// Capture-DAG / Local Window working buffers (reused across scans -> 0 steady-state allocs)
	wide_buf_a:  [dynamic]u64,
	wide_buf_b:  [dynamic]u64,
	fwd_masks:   [dynamic]u64,
	dedup_ring:  [DEDUP_RING_SIZE]Dedup_Entry,
	seen_caps:   map[Dedup_Key]u32, // Overflow fallback when > 32 active collisions at same token
	seen_stamp:  u32,
	temp_caps:   [CAPTURE_SLOTS]Capture_Span,
	temp_locs:   [dynamic]Match_Record,
	temp_spans:  [dynamic]Capture_Span,
	eval_a:      [dynamic]Eval_State,
	eval_b:      [dynamic]Eval_State,
	eval_res:    [dynamic]Eval_State,
	eval_nest:   [dynamic]Eval_State,
	eval_forb_a: [dynamic]Eval_State,
	eval_forb_b: [dynamic]Eval_State,
	sub_matches: Matches, // Reusable Matches buffer for Not_Contains check
}

scratch_init :: proc() -> Scratch {
	return Scratch{
		scope_depth = make([dynamic]i32, 0, 1024),
		match_close = make([dynamic]u32, 0, 1024),
		vpa_stack   = make([dynamic]u32, 0, 64),
		wide_buf_a  = make([dynamic]u64, 0, 32),
		wide_buf_b  = make([dynamic]u64, 0, 32),
		fwd_masks   = make([dynamic]u64, 0, 128),
		seen_caps   = make(map[Dedup_Key]u32, 128),
		seen_stamp  = 1,
		temp_locs   = make([dynamic]Match_Record, 0, 64),
		temp_spans  = make([dynamic]Capture_Span, 0, 256),
		eval_a      = make([dynamic]Eval_State, 0, 64),
		eval_b      = make([dynamic]Eval_State, 0, 64),
		eval_res    = make([dynamic]Eval_State, 0, 64),
		eval_nest   = make([dynamic]Eval_State, 0, 64),
		eval_forb_a = make([dynamic]Eval_State, 0, 32),
		eval_forb_b = make([dynamic]Eval_State, 0, 32),
		sub_matches = matches_init(),
	}
}

scratch_destroy :: proc(sc: ^Scratch) {
	delete(sc.scope_depth)
	delete(sc.match_close)
	delete(sc.vpa_stack)
	delete(sc.wide_buf_a)
	delete(sc.wide_buf_b)
	delete(sc.fwd_masks)
	delete(sc.seen_caps)
	delete(sc.temp_locs)
	delete(sc.temp_spans)
	delete(sc.eval_a)
	delete(sc.eval_b)
	delete(sc.eval_res)
	delete(sc.eval_nest)
	delete(sc.eval_forb_a)
	delete(sc.eval_forb_b)
	matches_destroy(&sc.sub_matches)
	sc^ = {}
}
