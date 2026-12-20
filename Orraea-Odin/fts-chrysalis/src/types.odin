package chrysalis

import "core:sync"

NO_INDEX :: u32(0xffff_ffff)

Mutation_State :: enum u8 {
	Live,
	Tombstone,
}

Change_Kind :: enum u8 {
	No_Change,
	Buffer_Modified,
	FST_Rebuilt,
}

Engine_Error :: enum u8 {
	None,
	Wrong_Mode,
	Arena_Limit,
	Invalid_Config,
	Malformed_Checkpoint,
	Bulk_Limit,
}

Config :: struct {
	rebuild_adds:   u32,
	delete_ratio_n: u32,
	delete_ratio_d: u32,
	compact_floor:  u32,
}

Mutation_Result :: struct {
	change: Change_Kind,
	error:  Engine_Error,
}

OVERLAY_BLOCK_CAP       :: 128
OVERLAY_MERGE_THRESHOLD :: 32
OVERLAY_MERGE_MAX       :: 96

Overlay_Pos :: struct {
	block: int,
	index: int,
}

Overlay_Block :: struct {
	prefixes: [OVERLAY_BLOCK_CAP]u64,
	entries:  [OVERLAY_BLOCK_CAP]Mutation_Entry,
	count:    u16,
}

Mutation_Entry :: struct {
	offset: u32,
	length: u32,
	value:  u64,
	state:  Mutation_State,
}

Mutation_Buffer :: struct {
	bytes:          [dynamic]u8,
	dir_max_pfx:    [dynamic]u64,
	blocks:         [dynamic]^Overlay_Block,
	entry_count:    u32,
	live_count:     u32,
	tombstones:     u32,
	retained_bytes: u64,
}

Index_Metrics :: struct {
	num_rebuilds:       u64,
	mutation_count:     u64,
	noop_count:         u64,
	cancelled_entries:  u64,
	base_lookups:       u64,
	compactions:        u64,
	rebuild_time_ns:    u64,
}

FST_Index :: struct {
	lock:           sync.Atomic_RW_Mutex,
	base:           ^FST_Store,
	overlay:        Mutation_Buffer,
	config:         Config,
	map_mode:       bool,
	generation:     u64,
	revision:       u64,
	metrics:        Index_Metrics,
	buffer_touched: bool,
}

FST_Set :: struct {
	index: FST_Index,
}

FST_Map :: struct {
	index: FST_Index,
}

Search_Kind :: enum u8 {
	Match_All,
	Match_None,
	Prefix,
	Substring,
}

Search_Query :: struct {
	kind: Search_Kind,
	bytes: []u8,
}

Search_Hit :: struct {
	offset: u32,
	length: u32,
	value:  u64,
}

Search_Results :: struct {
	bytes: [dynamic]u8,
	hits:  [dynamic]Search_Hit,
}

FST_Node :: struct {
	first_arc: u32,
	arc_count: u32,
	final:     bool,
	lut_idx:   i32,
	value:     u64,
}

FST_Arc :: struct {
	label:  u8,
	target: u32,
	output: u64,
}

FST :: struct {
	nodes:       [dynamic]FST_Node,
	arcs:        [dynamic]FST_Arc,
	wire:        [dynamic]u8,
	wire_root:   u32,
	root:        u32,
	root_output: u64,
	key_count:   u64,
}

FST_Store :: struct {
	refs: u64,
	fst:  FST,
}

FST_Merged_Stream :: struct {
	base:          ^FST_Store,
	overlay:       Mutation_Buffer,
	enumerator:    FST_Enumerator,
	base_key:      []u8,
	base_value:    u64,
	base_ok:       bool,
	overlay_block: int,
	overlay_index: int,
	advance_base:  bool,
}

FST_Input :: struct {
	key:   []u8,
	value: u64,
}

FST_Enumerator_Frame :: struct {
	first_arc:     u32,
	arc_count:     u32,
	next_arc:      u32,
	output_prefix: u64,
	value:         u64,
	final:         bool,
	yielded_it:    bool,
}

FST_Enumerator :: struct {
	fst:            ^FST,
	key:            [dynamic]u8,
	key_len:        int,
	frames:         [dynamic]FST_Enumerator_Frame,
	depth:          int,
	prefix_key_len: int,
	pop_leaf:       bool,
}

