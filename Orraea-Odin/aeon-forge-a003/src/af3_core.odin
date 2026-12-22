package aeon_forge_a003

// ── Project ÆON · AEON-FORGE-a003 · Four Scientific Cautions Validation ──
// Zero floats anywhere. Zero specialist bright-Ocelli imports.
// Zero edits to a001, a002, or any frozen predecessor root.

ONES       :: u32(0xFFFF_FFFF)
VALID_MASK :: u32(0xFFFF_FFFC)
OFF_W      :: u8(255)
W_CORE     :: u16(4)
HORIZON_Q  :: 48
B_MODE_G   :: 15000
B_MODE_P   :: 50000

ATOM_A    :: u16(0)
ATOM_B    :: u16(1)
ATOM_C    :: u16(2)
ATOM_D    :: u16(3)
ATOM_E    :: u16(4)
ATOM_ONES :: u16(5)
ATOM_CNT  :: 6
NUM_MACROS :: 6
MAC_BASE   :: 4

Env3 :: struct { w: [ATOM_CNT][3]u32 }

Op_ID :: enum u8 {
	Atom = 0, S1 = 1, Xor = 2, And = 3,
	D2 = 4, L1X = 5, D3 = 6, Eq = 7, Nand = 8, Or = 9,
}

REF_ATOM_BASE  :: u16(0x0000)
REF_PARAM_BASE :: u16(0x0100)
REF_LOCAL_BASE :: u16(0x0200)
REF_KIND_MASK  :: u16(0xFF00)
REF_IDX_MASK   :: u16(0x00FF)

Expr_Node_16 :: struct #align(16) {
	op: Op_ID, arity: u8, arg0: u16, arg1: u16, macro_id: u16, cost: u16, depth: u8, flags: u8, sig_32: u32,
}
#assert(size_of(Expr_Node_16) == 16 && align_of(Expr_Node_16) == 16)

Macro_Template_64 :: struct #align(64) {
	nodes: [3]Expr_Node_16,
	node_count: u8, arity: u8, commutes: u8, zero_pres: u8, c_expand: u8, dormant: u8,
	uses: u16, lineage_digest: u64,
}
#assert(size_of(Macro_Template_64) == 64 && align_of(Macro_Template_64) == 64)

Search_Gauge_16 :: struct #align(16) {
	w: [NUM_MACROS]u8, miss: u8, id: u8, wins: u32, last_cost: u32,
}
#assert(size_of(Search_Gauge_16) == 16 && align_of(Search_Gauge_16) == 16)

Work_Vec :: struct {
	candidate_eval, ast_op, lookup, match_scan, update, verify, sync_birth, skipped_pair: u64,
}
work_add :: #force_inline proc "contextless" (d: ^Work_Vec, s: Work_Vec) {
	d.candidate_eval += s.candidate_eval; d.ast_op += s.ast_op; d.lookup += s.lookup
	d.match_scan += s.match_scan; d.update += s.update; d.verify += s.verify
	d.sync_birth += s.sync_birth; d.skipped_pair += s.skipped_pair
}
tariff_v1 :: #force_inline proc "contextless" (v: Work_Vec) -> u64 {
	return v.candidate_eval + v.ast_op + v.lookup + v.match_scan + v.update + v.verify + v.sync_birth * 4
}

af3_mix64 :: #force_inline proc "contextless" (x_in: u64) -> u64 {
	x := x_in + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	return x ~ (x >> 31)
}
af3_rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^; x = x ~ (x >> 12); x = x ~ (x << 25); x = x ~ (x >> 27); s^ = x
	return x * 2685821657736338717
}

af3_make_env1 :: proc "contextless" (seed: u64, perm := [5]u8{0, 1, 2, 3, 4}) -> (env: [ATOM_CNT]u32) {
	s := af3_mix64(seed); if s == 0 do s = 0x2026_1220_CAFE_BABE
	raw: [5]u32
	for i in 0..<5 do raw[i] = u32(af3_rng_next(&s))
	for i in 0..<5 do env[i] = raw[perm[i]]
	env[5] = ONES
	return env
}
af3_make_env3 :: proc "contextless" (seed: u64, slot: u64, perm := [5]u8{0, 1, 2, 3, 4}) -> (e3: Env3) {
	e0 := af3_make_env1(seed ~ (slot * 0xBF58_476D), perm)
	e1 := af3_make_env1(seed ~ (slot * 0x94D0_49BB) ~ 0x1111_1111, perm)
	e2 := af3_make_env1(seed ~ (slot * 0x517C_C1B7) ~ 0x2222_2222, perm)
	for i in 0..<ATOM_CNT { e3.w[i][0] = e0[i]; e3.w[i][1] = e1[i]; e3.w[i][2] = e2[i] }
	return e3
}

af3_macro_digest :: proc "contextless" (tpl: ^Macro_Template_64) -> u64 {
	h: u64 = 0x517c_c1b7_2722_0a95
	h = af3_mix64(h ~ u64(tpl.node_count) ~ (u64(tpl.arity) << 8) ~ (u64(tpl.zero_pres) << 16))
	for i in 0..<int(tpl.node_count) {
		nd := tpl.nodes[i]
		h = af3_mix64(h ~ (u64(nd.op) | (u64(nd.arg0) << 8) | (u64(nd.arg1) << 24)))
	}
	return h
}

af3_build_macro_bank :: proc "contextless" () -> (b: [NUM_MACROS]Macro_Template_64) {
	b[0] = {nodes = {{op=.S1, arity=1, arg0=REF_PARAM_BASE}, {op=.S1, arity=1, arg0=REF_LOCAL_BASE}, {}}, node_count=2, arity=1, commutes=0, zero_pres=1, c_expand=8}
	b[1] = {nodes = {{op=.S1, arity=1, arg0=REF_PARAM_BASE}, {op=.Xor, arity=2, arg0=REF_LOCAL_BASE, arg1=REF_PARAM_BASE+1}, {}}, node_count=2, arity=2, commutes=0, zero_pres=1, c_expand=8}
	b[2] = {nodes = {{op=.S1, arity=1, arg0=REF_PARAM_BASE}, {op=.S1, arity=1, arg0=REF_LOCAL_BASE}, {op=.S1, arity=1, arg0=REF_LOCAL_BASE+1}}, node_count=3, arity=1, commutes=0, zero_pres=1, c_expand=12}
	b[3] = {nodes = {{op=.Xor, arity=2, arg0=REF_PARAM_BASE, arg1=REF_PARAM_BASE+1}, {op=.Xor, arity=2, arg0=REF_LOCAL_BASE, arg1=REF_ATOM_BASE+ATOM_ONES}, {}}, node_count=2, arity=2, commutes=1, zero_pres=0, c_expand=8}
	b[4] = {nodes = {{op=.And, arity=2, arg0=REF_PARAM_BASE, arg1=REF_PARAM_BASE+1}, {op=.Xor, arity=2, arg0=REF_LOCAL_BASE, arg1=REF_ATOM_BASE+ATOM_ONES}, {}}, node_count=2, arity=2, commutes=1, zero_pres=0, c_expand=8}
	b[5] = {nodes = {{op=.Xor, arity=2, arg0=REF_PARAM_BASE, arg1=REF_PARAM_BASE+1}, {op=.And, arity=2, arg0=REF_PARAM_BASE, arg1=REF_PARAM_BASE+1}, {op=.Xor, arity=2, arg0=REF_LOCAL_BASE, arg1=REF_LOCAL_BASE+1}}, node_count=3, arity=2, commutes=1, zero_pres=1, c_expand=12}
	for i in 0..<NUM_MACROS do b[i].lineage_digest = af3_macro_digest(&b[i])
	return b
}

@(private)
resolve_ref :: #force_inline proc "contextless" (ref: u16, a0, a1: u32, loc: [3]u32) -> u32 {
	k := ref & REF_KIND_MASK; i := ref & REF_IDX_MASK
	if k == REF_PARAM_BASE do return a0 if i == 0 else a1
	if k == REF_LOCAL_BASE do return loc[i % 3]
	return ONES if i == ATOM_ONES else 0
}

af3_exec_macro :: proc "contextless" (bank: []Macro_Template_64, mid: int, a0, a1: u32) -> u32 {
	if mid < 0 || mid >= len(bank) do return 0
	tpl := &bank[mid]; n := int(tpl.node_count)
	if n <= 0 || n > 3 do return 0
	loc: [3]u32
	for i in 0..<n {
		nd := tpl.nodes[i]; v0 := resolve_ref(nd.arg0, a0, a1, loc)
		switch nd.op {
		case .S1:  loc[i] = v0 << 1
		case .Xor: loc[i] = v0 ~ resolve_ref(nd.arg1, a0, a1, loc)
		case .And: loc[i] = v0 & resolve_ref(nd.arg1, a0, a1, loc)
		case .Atom, .D2, .L1X, .D3, .Eq, .Nand, .Or: loc[i] = 0
		}
	}
	return loc[n - 1]
}

task_truth :: proc "contextless" (fn_id: int, env: [ATOM_CNT]u32) -> u32 {
	A, B, C, D := env[0], env[1], env[2], env[3]
	switch fn_id {
	case 0:  return ~((A << 2) ~ B)
	case 1:  return ~(((A << 2) ~ B) ~ C)
	case 2:  return (A << 3) ~ B
	case 3:  return (A << 2) ~ B ~ C
	case 4:  return A | B
	case 5:  return (~(A & B)) ~ C
	case 6:  return (A & B) | ((~A) & C)
	case 7:  return (A | B) ~ (C | D)
	case 8:  return (A & B) | ((A ~ B) & C)
	case 9:  return A ~ (A << 1)
	case 10: return (A << 1) ~ B
	case 11: return ((A << 1) ~ B) ~ C
	case 12: return (~((A << 2) ~ B)) ~ D
	case 13: return ~((A << 3) ~ B)
	case 14: return ~(A | B)
	case 15: return ((A << 1) ~ B) & (C << 2)
	case 16: return (A ~ (A << 1)) ~ (B ~ (B << 1))
	case 17: return (A ~ B) ~ ((A & B) << 1)
	case 18: return A ~ B ~ C
	case 19: return A & (B << 1)
	case 20: return ((A << 1) ~ B) & D
	case 21: return (A & B) ~ (C & D)
	case 22: return (A ~ (A << 1)) ~ (B << 2)
	// Extra Mode-P exact targets
	case 23: return A << 2
	case 24: return ~(A ~ B)
	}
	return 0
}
