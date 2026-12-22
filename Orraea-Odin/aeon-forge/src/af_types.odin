package aeon_forge

// ── Project ÆON Arc B (`aeon-forge-a001`) · Canonical Zero-Heap AST VM ABI ──
// Zero floats anywhere. Zero specialist bright-Ocelli imports.
// Zero hand-coded macro lambdas: every macro executes its Expr_Node_16 bytecode!

ONES       :: u32(0xFFFF_FFFF)
VALID_MASK :: u32(0xFFFF_FFFC) // bits 2..31 = 30 valid temporal ticks per 32-bit trace

ATOM_A     :: u16(0)
ATOM_B     :: u16(1)
ATOM_C     :: u16(2)
ATOM_D     :: u16(3)
ATOM_E     :: u16(4)
ATOM_ONES  :: u16(5)
ATOM_COUNT :: 6

// Operand encoding inside Macro_Template_64.nodes[i].arg0/arg1:
//   0x0000..0x00FF : concrete ATOM index (5 = CONST_1)
//   0x0100..0x01FF : template PARAM index (0 = p0, 1 = p1)
//   0x0200..0x02FF : local node index inside template.nodes[k] (k < i)
REF_ATOM_BASE  :: u16(0x0000)
REF_PARAM_BASE :: u16(0x0100)
REF_LOCAL_BASE :: u16(0x0200)
REF_KIND_MASK  :: u16(0xFF00)
REF_IDX_MASK   :: u16(0x00FF)

Op_Kind :: enum u8 {
	Atom         = 0,
	Param        = 1,
	Step1        = 2,
	Delay2       = 3,
	Xor          = 4,
	And          = 5,
	Eq           = 6,
	Select       = 7,
	Macro_Unary  = 8,
	Macro_Binary = 9,
}

Hand_Posture :: enum u8 {
	Open_Hand     = 0,
	Closed_Hand   = 1,
	Growing_Hand  = 2,
	Borrowed_Hand = 3,
	Empty_Hand    = 4,
}

// 16 B exact: single AST instruction / pool node.
Expr_Node_16 :: struct #align(16) {
	op:       Op_Kind, // 0
	arity:    u8,      // 1
	arg0:     u16,     // 2..4
	arg1:     u16,     // 4..6
	arg2:     u16,     // 6..8
	macro_id: u16,     // 8..10
	depth:    u8,      // 10
	flags:    u8,      // 11
	sig_32:   u32,     // 12..16
}

#assert(size_of(Expr_Node_16) == 16)
#assert(align_of(Expr_Node_16) == 16)

// 64 B exact: compiled reusable AST bytecode macro (ZERO lambdas!).
Macro_Template_64 :: struct #align(64) {
	nodes:          [3]Expr_Node_16, // 0..48
	node_count:     u8,              // 48
	arity:          u8,              // 49 (1=unary, 2=binary)
	dormant_flag:   u8,              // 50 (1=suppressed by FL-08 / Closed Hand)
	hand_tier:      u8,              // 51 (Hand_Posture tier tag)
	uses:           u16,             // 52..54
	rent_score:     i16,             // 54..56
	lineage_digest: u64,             // 56..64
}

#assert(size_of(Macro_Template_64) == 64)
#assert(align_of(Macro_Template_64) == 64)

MAX_MACROS :: 16
MAX_HAND_SLOTS :: 8

Forge_Core_State :: struct #align(64) {
	incarnation:      u32,
	macro_count:      u32,
	active_posture:   Hand_Posture,
	_pad0:            [7]u8,
	posture_counts:   [5]u32,
	posture_wins:     [5]u32,
	_pad1:            [8]u8,
	macros:           [MAX_MACROS]Macro_Template_64,
	total_evals:      u64,
	total_suppressed: u64,
	total_harvested:  u64,
	_pad2:            u64,
}

#assert(size_of(Forge_Core_State) <= 32768)
#assert(align_of(Forge_Core_State) == 64)

// Fixed-capacity reusable synthesizer scratch (allocated ONCE, 0 warm allocs!).
SYNTH_POOL_CAP :: 65536
SYNTH_HASH_CAP :: 131072 // power of 2
SYNTH_HASH_MSK :: SYNTH_HASH_CAP - 1

Synth_Arena :: struct {
	nodes:      []Expr_Node_16,
	vals:       []u32,
	node_count: int,
	layer_lo:   [8]int,
	layer_hi:   [8]int,
	seen_keys:  []u32,
	seen_stamp: []u32,
	cur_stamp:  u32,
}

synth_arena_init :: proc(a: ^Synth_Arena, alloc := context.allocator) {
	a.nodes      = make([]Expr_Node_16, SYNTH_POOL_CAP, alloc)
	a.vals       = make([]u32, SYNTH_POOL_CAP, alloc)
	a.seen_keys  = make([]u32, SYNTH_HASH_CAP, alloc)
	a.seen_stamp = make([]u32, SYNTH_HASH_CAP, alloc)
	a.cur_stamp  = 0
	a.node_count = 0
}

synth_arena_destroy :: proc(a: ^Synth_Arena, alloc := context.allocator) {
	if len(a.nodes) > 0      do delete(a.nodes, alloc)
	if len(a.vals) > 0       do delete(a.vals, alloc)
	if len(a.seen_keys) > 0  do delete(a.seen_keys, alloc)
	if len(a.seen_stamp) > 0 do delete(a.seen_stamp, alloc)
	a^ = {}
}

synth_arena_reset :: #force_inline proc "contextless" (a: ^Synth_Arena) {
	a.node_count = 0
	a.cur_stamp += 1
	if a.cur_stamp == 0 {
		// Rare wraparound after 4B runs
		for i in 0..<SYNTH_HASH_CAP do a.seen_stamp[i] = 0
		a.cur_stamp = 1
	}
	for i in 0..<8 {
		a.layer_lo[i] = 0
		a.layer_hi[i] = 0
	}
}

synth_seen_insert :: #force_inline proc "contextless" (a: ^Synth_Arena, key: u32) -> bool {
	// Murmur3 fmix32 hash for uniform distribution on 30-bit masks.
	h := key
	h = h ~ (h >> 16)
	h *= 0x85eb_ca6b
	h = h ~ (h >> 13)
	h *= 0xc2b2_ae35
	h = h ~ (h >> 16)
	idx := int(h & SYNTH_HASH_MSK)
	for {
		if a.seen_stamp[idx] != a.cur_stamp {
			a.seen_stamp[idx] = a.cur_stamp
			a.seen_keys[idx]  = key
			return true
		}
		if a.seen_keys[idx] == key do return false
		idx = (idx + 1) & SYNTH_HASH_MSK
	}
}

synth_seen_contains :: #force_inline proc "contextless" (a: ^Synth_Arena, key: u32) -> bool {
	h := key
	h = h ~ (h >> 16)
	h *= 0x85eb_ca6b
	h = h ~ (h >> 13)
	h *= 0xc2b2_ae35
	h = h ~ (h >> 16)
	idx := int(h & SYNTH_HASH_MSK)
	for {
		if a.seen_stamp[idx] != a.cur_stamp do return false
		if a.seen_keys[idx] == key do return true
		idx = (idx + 1) & SYNTH_HASH_MSK
	}
}

// Fast deterministic SplitMix64 / XorShift64 PRNG (zero floats!).
af_rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x = x ~ (x >> 12)
	x = x ~ (x << 25)
	x = x ~ (x >> 27)
	s^ = x
	return x * 2685821657736338717
}

af_mix64 :: #force_inline proc "contextless" (x_in: u64) -> u64 {
	x := x_in + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	return x ~ (x >> 31)
}

af_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	for i in 0..<4 do dst[off + i] = u8(v >> uint(i * 8))
}
af_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> (v: u32) {
	for i in 0..<4 do v |= u32(src[off + i]) << uint(i * 8)
	return v
}
af_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 do dst[off + i] = u8(v >> uint(i * 8))
}
af_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> (v: u64) {
	for i in 0..<8 do v |= u64(src[off + i]) << uint(i * 8)
	return v
}

af_make_env :: proc "contextless" (seed: u64) -> (env: [ATOM_COUNT]u32) {
	s := af_mix64(seed)
	if s == 0 do s = 0x2026_1220_CAFE_BABE
	env[0] = u32(af_rng_next(&s))
	env[1] = u32(af_rng_next(&s))
	env[2] = u32(af_rng_next(&s))
	env[3] = u32(af_rng_next(&s))
	env[4] = u32(af_rng_next(&s))
	env[5] = ONES
	return env
}
