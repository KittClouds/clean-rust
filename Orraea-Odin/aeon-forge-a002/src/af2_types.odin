package aeon_forge_a002

// ── Project ÆON · AEON-FORGE-a002 · The Algebra of Search & The Inner Web ──
// Zero floats anywhere. Zero specialist bright-Ocelli imports.
// Zero hand-coded macro lambdas: every macro executes its Macro_Template_64 AST bytecode.
// Strictly preserves all a001 files and predecessor roots byte-for-byte.

ONES       :: u32(0xFFFF_FFFF)
VALID_MASK :: u32(0xFFFF_FFFC) // bits 2..31 = 30 valid temporal positions
OFF_W      :: u8(255)          // Checked BEFORE scaling/arithmetic!
W_CORE     :: u16(4)           // Quarter-step integer grid!
HORIZON_Q  :: 48               // 12 * 4 = 48
B_TOURN    :: 15000            // Shared total candidate eval budget across ALL lanes!

ATOM_A    :: u16(0)
ATOM_B    :: u16(1)
ATOM_C    :: u16(2)
ATOM_D    :: u16(3)
ATOM_E    :: u16(4)
ATOM_ONES :: u16(5)
ATOM_CNT  :: 6

// 3 independent 32-bit training traces (90 valid bits total!) — eliminates (7/8)^30 single-trace collisions!
Env3 :: struct {
	w: [ATOM_CNT][3]u32,
}

Op_ID :: enum u8 {
	Atom = 0,
	S1   = 1,
	Xor  = 2,
	And  = 3,
	D2   = 4, // S1(S1(p0))                    c_exp=8,  ops=2, comm=false, zpres=true
	L1X  = 5, // XOR(S1(p0), p1)               c_exp=8,  ops=2, comm=false, zpres=true
	D3   = 6, // S1(S1(S1(p0)))                c_exp=12, ops=3, comm=false, zpres=true
	Eq   = 7, // XOR(XOR(p0, p1), 1)           c_exp=12, ops=2, comm=true,  zpres=false
	Nand = 8, // XOR(AND(p0, p1), 1)           c_exp=12, ops=2, comm=true,  zpres=false
	Or   = 9, // XOR(XOR(p0, p1), AND(p0, p1)) c_exp=20, ops=3, comm=true,  zpres=true
	D2_Prim = 10, // forensic R1/R2 only
	Eq_Prim = 11, // forensic R1 only
}

NUM_MACROS :: 6 // Op_ID 4..9
MAC_BASE   :: 4

REF_ATOM_BASE  :: u16(0x0000)
REF_PARAM_BASE :: u16(0x0100)
REF_LOCAL_BASE :: u16(0x0200)
REF_KIND_MASK  :: u16(0xFF00)
REF_IDX_MASK   :: u16(0x00FF)

Expr_Node_16 :: struct #align(16) {
	op:       Op_ID, // 0
	arity:    u8,    // 1
	arg0:     u16,   // 2..4
	arg1:     u16,   // 4..6
	macro_id: u16,   // 6..8
	cost:     u16,   // 8..10
	depth:    u8,    // 10
	flags:    u8,    // 11
	sig_32:   u32,   // 12..16
}
#assert(size_of(Expr_Node_16) == 16 && align_of(Expr_Node_16) == 16)

Macro_Template_64 :: struct #align(64) {
	nodes:          [3]Expr_Node_16, // 0..48
	node_count:     u8,              // 48
	arity:          u8,              // 49
	commutes:       u8,              // 50
	zero_pres:      u8,              // 51
	c_expand:       u8,              // 52
	dormant:        u8,              // 53
	uses:           u16,             // 54..56
	lineage_digest: u64,             // 56..64
}
#assert(size_of(Macro_Template_64) == 64 && align_of(Macro_Template_64) == 64)

// Exact 32 B contextual transition silk edge (max 32 edges = 1,024 B!)
Plastic_Edge_32 :: struct #align(32) {
	parent_op: u8,
	child_op:  u8,
	active:    u8,
	_pad:      u8,
	support:   u32,
	oppose:    u32,
	last_task: u32,
	_rsv:      [16]u8,
}
#assert(size_of(Plastic_Edge_32) == 32 && align_of(Plastic_Edge_32) == 32)

// Exact 16 B gauge slot for A8/A9!
Search_Gauge_16 :: struct #align(16) {
	w:         [NUM_MACROS]u8, // 0..6
	miss:      u8,             // 6
	id:        u8,             // 7
	wins:      u32,            // 8..12
	last_cost: u32,            // 12..16
}
#assert(size_of(Search_Gauge_16) == 16 && align_of(Search_Gauge_16) == 16)

MAX_EDGES :: 32
AF2_Core_State :: struct #align(64) {
	incarnation: u32,
	policy_id:   u32,
	macro_count: u32,
	_pad0:       u32,
	macros:      [NUM_MACROS]Macro_Template_64,
	edges:       [MAX_EDGES]Plastic_Edge_32,
	gauges:      [7]Search_Gauge_16,
	_pad1:       [16]u8,
}
#assert(size_of(AF2_Core_State) <= 32768 && align_of(AF2_Core_State) == 64)

// Work-class vector (identical common tariff applied to every arm!)
Work_Vec :: struct {
	candidate_eval: u64,
	ast_op:         u64,
	lookup:         u64,
	match_scan:     u64,
	update:         u64,
	verify:         u64,
	sync_birth:     u64,
	skipped_pair:   u64,
}

work_add :: #force_inline proc "contextless" (d: ^Work_Vec, s: Work_Vec) {
	d.candidate_eval += s.candidate_eval
	d.ast_op         += s.ast_op
	d.lookup         += s.lookup
	d.match_scan     += s.match_scan
	d.update         += s.update
	d.verify         += s.verify
	d.sync_birth     += s.sync_birth
	d.skipped_pair   += s.skipped_pair
}

tariff_v1 :: #force_inline proc "contextless" (v: Work_Vec) -> u64 {
	return v.candidate_eval + v.ast_op + v.lookup + v.match_scan + v.update + v.verify + v.sync_birth * 4
}
tariff_v2 :: #force_inline proc "contextless" (v: Work_Vec) -> u64 {
	return v.candidate_eval + v.ast_op * 3 + v.lookup + v.match_scan * 2 + v.update * 2 + v.verify * 2 + v.sync_birth * 8
}
tariff_v3 :: #force_inline proc "contextless" (v: Work_Vec) -> u64 {
	return v.candidate_eval + v.ast_op + v.lookup + v.match_scan + v.update + v.verify + v.sync_birth * 4 + v.skipped_pair
}

// Deterministic SplitMix64 / XorShift64 (zero floats!)
af2_mix64 :: #force_inline proc "contextless" (x_in: u64) -> u64 {
	x := x_in + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	return x ~ (x >> 31)
}
af2_rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x = x ~ (x >> 12)
	x = x ~ (x << 25)
	x = x ~ (x >> 27)
	s^ = x
	return x * 2685821657736338717
}

af2_make_env1 :: proc "contextless" (seed: u64, perm := [5]u8{0, 1, 2, 3, 4}) -> (env: [ATOM_CNT]u32) {
	s := af2_mix64(seed)
	if s == 0 do s = 0x2026_1220_CAFE_BABE
	raw: [5]u32
	for i in 0..<5 do raw[i] = u32(af2_rng_next(&s))
	for i in 0..<5 do env[i] = raw[perm[i]]
	env[5] = ONES
	return env
}

af2_make_env3 :: proc "contextless" (seed: u64, slot: u64, perm := [5]u8{0, 1, 2, 3, 4}) -> (e3: Env3) {
	e0 := af2_make_env1(seed ~ (slot * 0xBF58_476D), perm)
	e1 := af2_make_env1(seed ~ (slot * 0x94D0_49BB) ~ 0x1111_1111, perm)
	e2 := af2_make_env1(seed ~ (slot * 0x517C_C1B7) ~ 0x2222_2222, perm)
	for i in 0..<ATOM_CNT {
		e3.w[i][0] = e0[i]
		e3.w[i][1] = e1[i]
		e3.w[i][2] = e2[i]
	}
	return e3
}

af2_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	for i in 0..<4 do dst[off + i] = u8(v >> uint(i * 8))
}
af2_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> (v: u32) {
	for i in 0..<4 do v |= u32(src[off + i]) << uint(i * 8)
	return v
}
af2_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 do dst[off + i] = u8(v >> uint(i * 8))
}
af2_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> (v: u64) {
	for i in 0..<8 do v |= u64(src[off + i]) << uint(i * 8)
	return v
}

af2_macro_digest :: proc "contextless" (tpl: ^Macro_Template_64) -> u64 {
	h: u64 = 0x517c_c1b7_2722_0a95
	h = af2_mix64(h ~ u64(tpl.node_count) ~ (u64(tpl.arity) << 8) ~ (u64(tpl.zero_pres) << 16))
	for i in 0..<int(tpl.node_count) {
		nd := tpl.nodes[i]
		w := u64(nd.op) | (u64(nd.arg0) << 8) | (u64(nd.arg1) << 24) | (u64(nd.macro_id) << 40)
		h = af2_mix64(h ~ w)
	}
	return h
}

// Genuine AST bytecode macro bank (ZERO lambdas!).
af2_build_macro_bank :: proc "contextless" () -> (b: [NUM_MACROS]Macro_Template_64) {
	// 0: M_D2 = S1(S1(p0))
	b[0] = {
		nodes = {{op = .S1, arity = 1, arg0 = REF_PARAM_BASE + 0}, {op = .S1, arity = 1, arg0 = REF_LOCAL_BASE + 0}, {}},
		node_count = 2, arity = 1, commutes = 0, zero_pres = 1, c_expand = 8,
	}
	// 1: M_L1X = XOR(S1(p0), p1)  [NON-COMMUTING!]
	b[1] = {
		nodes = {{op = .S1, arity = 1, arg0 = REF_PARAM_BASE + 0}, {op = .Xor, arity = 2, arg0 = REF_LOCAL_BASE + 0, arg1 = REF_PARAM_BASE + 1}, {}},
		node_count = 2, arity = 2, commutes = 0, zero_pres = 1, c_expand = 8,
	}
	// 2: M_D3 = S1(S1(S1(p0)))
	b[2] = {
		nodes = {{op = .S1, arity = 1, arg0 = REF_PARAM_BASE + 0}, {op = .S1, arity = 1, arg0 = REF_LOCAL_BASE + 0}, {op = .S1, arity = 1, arg0 = REF_LOCAL_BASE + 1}},
		node_count = 3, arity = 1, commutes = 0, zero_pres = 1, c_expand = 12,
	}
	// 3: M_EQ = XOR(XOR(p0, p1), ONE)  [zero_pres=0!]
	b[3] = {
		nodes = {{op = .Xor, arity = 2, arg0 = REF_PARAM_BASE + 0, arg1 = REF_PARAM_BASE + 1}, {op = .Xor, arity = 2, arg0 = REF_LOCAL_BASE + 0, arg1 = REF_ATOM_BASE + ATOM_ONES}, {}},
		node_count = 2, arity = 2, commutes = 1, zero_pres = 0, c_expand = 12,
	}
	// 4: M_NAND = XOR(AND(p0, p1), ONE)  [zero_pres=0!]
	b[4] = {
		nodes = {{op = .And, arity = 2, arg0 = REF_PARAM_BASE + 0, arg1 = REF_PARAM_BASE + 1}, {op = .Xor, arity = 2, arg0 = REF_LOCAL_BASE + 0, arg1 = REF_ATOM_BASE + ATOM_ONES}, {}},
		node_count = 2, arity = 2, commutes = 1, zero_pres = 0, c_expand = 12,
	}
	// 5: M_OR = XOR(XOR(p0, p1), AND(p0, p1))  [c_expand=20!]
	b[5] = {
		nodes = {
			{op = .Xor, arity = 2, arg0 = REF_PARAM_BASE + 0, arg1 = REF_PARAM_BASE + 1},
			{op = .And, arity = 2, arg0 = REF_PARAM_BASE + 0, arg1 = REF_PARAM_BASE + 1},
			{op = .Xor, arity = 2, arg0 = REF_LOCAL_BASE + 0, arg1 = REF_LOCAL_BASE + 1},
		},
		node_count = 3, arity = 2, commutes = 1, zero_pres = 1, c_expand = 20,
	}
	for i in 0..<NUM_MACROS do b[i].lineage_digest = af2_macro_digest(&b[i])
	return b
}

@(private)
resolve_ref :: #force_inline proc "contextless" (ref: u16, a0, a1: u32, loc: [3]u32) -> u32 {
	k := ref & REF_KIND_MASK
	i := ref & REF_IDX_MASK
	if k == REF_PARAM_BASE do return a0 if i == 0 else a1
	if k == REF_LOCAL_BASE do return loc[i % 3]
	return ONES if i == ATOM_ONES else 0
}

// Interprets Macro_Template_64 bytecode strictly (ZERO lambdas!).
af2_exec_macro :: proc "contextless" (bank: []Macro_Template_64, mid: int, a0, a1: u32) -> u32 {
	if mid < 0 || mid >= len(bank) do return 0
	tpl := &bank[mid]
	n := int(tpl.node_count)
	if n <= 0 || n > 3 do return 0
	loc: [3]u32
	for i in 0..<n {
		nd := tpl.nodes[i]
		v0 := resolve_ref(nd.arg0, a0, a1, loc)
		switch nd.op {
		case .S1:  loc[i] = v0 << 1
		case .Xor: loc[i] = v0 ~ resolve_ref(nd.arg1, a0, a1, loc)
		case .And: loc[i] = v0 & resolve_ref(nd.arg1, a0, a1, loc)
		case .Atom, .D2, .L1X, .D3, .Eq, .Nand, .Or, .D2_Prim, .Eq_Prim: loc[i] = 0
		}
	}
	return loc[n - 1]
}
