// bnd-law-a001: Gen-2 Native Law-Domain Boundary Discovery & Conservative Partitioning.
// Zero external dependencies, zero floats, zero `do`, zero `/` or `%` in `src/`.
// Authority: proposed. Qualification: HOLD.
package bnd_law

MAX_N     :: 256
MAX_LAWS  :: 16
TREE_CAP  :: 7 // Complete binary tree of depth <= 2: root(0), L(1), R(2), LL(3), LR(4), RL(5), RR(6)

BND_MAGIC   :: u32(0x424E_4431) // "BND1"
CHAIN_SEED  :: u64(0xB4D1_A001_0000_0001)

// Law grammars (locally defined, zero external directory imports)
GRAM_NULL         :: i8(-1)
GRAM_C0_HALFSPACE :: i8(0)
GRAM_C1_INTERVAL  :: i8(1)
GRAM_C2_PARITY    :: i8(2)
GRAM_C3_BILINEAR  :: i8(3)

// Six integer boundary grammars (B0..B5)
BND_B0_AXIS     :: u8(0) // x[p0] >= theta (or < theta if flag==1)
BND_B1_OBLIQUE  :: u8(1) // p0*x0 + p1*x1 >= theta
BND_B2_TEMPORAL :: u8(2) // t >= theta (or < theta if flag==1)
BND_B3_PARITY   :: u8(3) // popcnt(ctx & u8(p0)) & 1 == flag
BND_B4_DIAMOND  :: u8(4) // |x0-p0|+|x1-p1| > theta (or <= if flag==1)
BND_B5_CIRCLE   :: u8(5) // (x0-p0)^2+(x1-p1)^2 > theta (or <= if flag==1)

MDL_BND := [6]i64{16, 24, 18, 20, 26, 28}

// 12 primitive integer normals for B1_OBLIQUE
OBLIQUE_NORMALS := [12][2]i8{
	{1, 1}, {1, -1}, {-1, 1}, {-1, -1},
	{2, 1}, {2, -1}, {-2, 1}, {-2, -1},
	{1, 2}, {1, -2}, {-1, 2}, {-1, -2},
}

// Belnap 4-valued point classification tags
BELNAP_UNKNOWN   :: u8(0)
BELNAP_TRUE      :: u8(1) // Law A certified
BELNAP_FALSE     :: u8(2) // Law B certified / Law A ceased
BELNAP_CONTESTED :: u8(3) // Inside margin abstention band

Organ :: enum u8 {
	DIFF_ADV       = 0,
	BND_1LEVEL     = 1,
	BND_CESSATION  = 2,
	BND_TREE_2L    = 3,
	MARGIN_CAL     = 4,
	CLOSED_LOOP    = 5,
	BOUNDARY_AUDIT = 6,
}

Status :: enum u8 {
	BOUNDARY_EXACT       = 0,
	NO_SPLIT_GLOBAL_A    = 1,
	NO_SPLIT_NOISE       = 2,
	BOUNDARY_PARTIAL     = 3,
	TREE_2LEVEL_EXACT    = 4,
	REFUSED_CONSERVATION = 5,
}

// 8-byte packed Law_Atom (local definition, zero imports from act_law)
Law_Atom :: struct {
	grammar: i8, // 0: GRAM_NULL(-1) or 0..3
	var_idx: u8, // 1: 0=x0, 1=x1
	flag:    u8, // 2: dir_lt (C0), parity (C2), shift (C3)
	mask:    u8, // 3: context mask (C2)
	lo:      i8, // 4: theta (C0/C3), lo (C1)
	hi:      i8, // 5: hi exclusive (C1)
	m:       i8, // 6: slope / bilinear scale
	b:       i8, // 7: bias / interval constant
}
#assert(size_of(Law_Atom) == 8)

// 8-byte packed Bnd_Atom
Bnd_Atom :: struct {
	grammar: u8,  // 0: B0..B5
	flag:    u8,  // 1: dir_lt (B0/B2), par (B3), inside_is_B (B4/B5)
	p0:      i8,  // 2: feat_id (B0), normal a (B1), mask (B3), c0 (B4/B5)
	p1:      i8,  // 3: normal b (B1), c1 (B4/B5)
	theta:   i32, // 4..8: theta (B0/B1), tau (B2), radius (B4), r_sq (B5)
}
#assert(size_of(Bnd_Atom) == 8)
#assert(offset_of(Bnd_Atom, theta) == 4)

// Fixed-size stack-allocated 7-node complete binary tree (zero heap allocations!)
Bnd_Tree_Node :: struct {
	active:  bool,
	is_leaf: bool,
	law_idx: u8,
	pad:     u8,
	bnd:     Bnd_Atom,
}

Bnd_Tree_2L :: struct {
	nodes: [TREE_CAP]Bnd_Tree_Node, // 0=root, 1=L, 2=R, 3=LL, 4=LR, 5=RL, 6=RR
	depth: u8,
}

// 64-byte cache-line-aligned receipt with full offset #asserts (zero padding!)
Bnd_Law_Receipt_64 :: struct #align(64) {
	result_u64:     u64,    // 0..8
	aux_u64:        u64,    // 8..16
	delta_l1_i64:   i64,    // 16..24
	resid_l1_i64:   i64,    // 24..32
	state_epoch:    u64,    // 32..40
	origin_root:    u64,    // 40..48 (bijective hash chaining every other field)
	ops_u32:        u32,    // 48..52
	flags_u16:      u16,    // 52..54
	bnd_grammar_u8: u8,     // 54
	tree_depth_u8:  u8,     // 55
	margin_band_u8: u8,     // 56
	organ:          Organ,  // 57
	status:         Status, // 58
	reserved_u8:    u8,     // 59
	magic:          u32,    // 60..64
}
#assert(size_of(Bnd_Law_Receipt_64) == 64 && align_of(Bnd_Law_Receipt_64) == 64)
#assert(offset_of(Bnd_Law_Receipt_64, result_u64) == 0)
#assert(offset_of(Bnd_Law_Receipt_64, aux_u64) == 8)
#assert(offset_of(Bnd_Law_Receipt_64, delta_l1_i64) == 16)
#assert(offset_of(Bnd_Law_Receipt_64, resid_l1_i64) == 24)
#assert(offset_of(Bnd_Law_Receipt_64, state_epoch) == 32)
#assert(offset_of(Bnd_Law_Receipt_64, origin_root) == 40)
#assert(offset_of(Bnd_Law_Receipt_64, ops_u32) == 48)
#assert(offset_of(Bnd_Law_Receipt_64, flags_u16) == 52)
#assert(offset_of(Bnd_Law_Receipt_64, bnd_grammar_u8) == 54)
#assert(offset_of(Bnd_Law_Receipt_64, tree_depth_u8) == 55)
#assert(offset_of(Bnd_Law_Receipt_64, margin_band_u8) == 56)
#assert(offset_of(Bnd_Law_Receipt_64, organ) == 57)
#assert(offset_of(Bnd_Law_Receipt_64, status) == 58)
#assert(offset_of(Bnd_Law_Receipt_64, reserved_u8) == 59)
#assert(offset_of(Bnd_Law_Receipt_64, magic) == 60)

// Helper constructors
make_null_law :: #force_inline proc "contextless" () -> Law_Atom {
	return Law_Atom{grammar = GRAM_NULL}
}

make_c0_law :: #force_inline proc "contextless" (var_idx, flag: u8, lo, m, b: i8) -> Law_Atom {
	return Law_Atom{grammar = GRAM_C0_HALFSPACE, var_idx = var_idx, flag = flag, lo = lo, m = m, b = b}
}

make_c2_law :: #force_inline proc "contextless" (var_idx, mask, flag: u8, m, b: i8) -> Law_Atom {
	return Law_Atom{grammar = GRAM_C2_PARITY, var_idx = var_idx, mask = mask, flag = flag, m = m, b = b}
}

pack_bnd :: #force_inline proc "contextless" (b: Bnd_Atom) -> u64 {
	return transmute(u64)b
}

// Pure integer helpers (zero division, zero floats)
iabs32 :: #force_inline proc "contextless" (x: i32) -> i32 {
	return -x if x < 0 else x
}

iabs64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	return -x if x < 0 else x
}

mix64 :: #force_inline proc "contextless" (v: u64) -> u64 {
	z := v
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

sm64_step :: #force_inline proc "contextless" (st: ^u64) -> u64 {
	st^ += 0x9e3779b97f4a7c15
	return mix64(st^)
}

chain_root :: proc "contextless" (prev: u64, r: ^Bnd_Law_Receipt_64) -> u64 {
	words := transmute([8]u64)r^
	h := prev
	for w, i in words {
		if i == 5 { continue } // exclude origin_root
		h = mix64(h ~ w)
	}
	return h
}

Ledger :: struct {
	root:  u64,
	epoch: u64,
}

seal_receipt :: proc "contextless" (l: ^Ledger, r: ^Bnd_Law_Receipt_64) {
	l.epoch += 1
	r.state_epoch = l.epoch
	r.magic = BND_MAGIC
	r.origin_root = chain_root(l.root, r)
	l.root = r.origin_root
}

verify_receipt_chain :: proc "contextless" (seed: u64, recs: []Bnd_Law_Receipt_64) -> (ok: bool, final_root: u64) {
	h := seed
	for i in 0 ..< len(recs) {
		r := recs[i]
		if r.magic != BND_MAGIC || r.state_epoch != u64(i + 1) { return false, h }
		exp := chain_root(h, &r)
		if r.origin_root != exp { return false, h }
		h = exp
	}
	return true, h
}

// Deterministic hash of a stack-allocated 2-level tree
hash_tree_2l :: proc "contextless" (tr: ^Bnd_Tree_2L) -> u64 {
	h := u64(tr.depth) ~ 0x72EE_2100_0000_0001
	for i in 0 ..< TREE_CAP {
		nd := tr.nodes[i]
		if !nd.active { continue }
		w := u64(i) | (u64(1 if nd.is_leaf else 2) << 8) | (u64(nd.law_idx) << 16)
		h = mix64(h ~ w)
		if !nd.is_leaf {
			h = mix64(h ~ pack_bnd(nd.bnd))
		}
	}
	return h
}

// Division-free PRNG
Rng :: struct { s: u64 }

rng_next :: #force_inline proc "contextless" (r: ^Rng) -> u64 {
	r.s += 0x9e3779b97f4a7c15
	return mix64(r.s)
}

rng_below :: #force_inline proc "contextless" (r: ^Rng, n: int) -> int {
	return int((rng_next(r) >> 32) * u64(n) >> 32)
}

rng_range :: #force_inline proc "contextless" (r: ^Rng, lo, hi: i32) -> i32 {
	return lo + i32(rng_below(r, int(hi - lo) + 1))
}
