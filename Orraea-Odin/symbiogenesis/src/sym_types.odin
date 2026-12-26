package symbiogenesis

// ============================================================================
// PANTHEON · SYMBIOGENESIS-a001 (Phase I: Cellular Computational Recurrence)
//
// Core principle extracted from Hamdi & Sasano (alphaXiv:2612.nnt, 2026-12-24):
//   Separation of persistent cell states from the (optionally shared) processor
//   updating them, communicating over explicit discrete channels.
//
// Strict Phase I invariants:
//   - Zero floats, zero gradients, zero backprop, zero Transformers
//   - Zero `do`, zero `/` or `%` inside src/*.odin
//   - Zero hardcoded task algorithms inside any learner
//   - Zero task IDs, future inputs, or target answers leaked to learners
//   - Live donor: credit/src (crd_clamp) consumed on update/budget clamps
//   - Phase I stop boundary: NO regenerative hidden memory (CAP/QST3/KINTSUGI)
// ============================================================================

SYM_MAX_N         :: 64
SYM_LANES         :: 2
SYM_SEEDS         :: 8
SYM_MAGIC_VERSION :: u32(0x5359_4D01) // "SYM\x01"

Sym_Topology :: enum u8 {
	INDEPENDENT = 0,
	RING        = 1,
	GRID        = 2,
	STAR        = 3,
	RANDOM      = 4,
	EXPANDER    = 5,
	HYPERCUBE   = 6,
	ALL_TO_ALL  = 7,
}

Sym_Habitat :: enum u8 {
	H0_PARITY         = 0,
	H1_DELAYED_PARITY = 1,
	H2_BINARY_ADD     = 2,
	H3_REVERSAL       = 3,
	H4_BOUNDED_SORT   = 4,
	H5_COMP_BOOLEAN   = 5,
	H6_CHANGING_RULE  = 6,
}

Sym_Control :: enum u8 {
	MONOLITHIC        = 0,
	INDEPENDENT       = 1,
	COMM_FIXED_SHARED = 2,
	COMM_FIXED_DIFF   = 3,
	MULTISTREAM_MIX   = 4,
	SHUFFLED_COMM     = 5,
	DELAYED_COMM      = 6,
	MATCHED_RANDOM    = 7,
	ORACLE_CEILING    = 8, // Separately labelled algorithmic ceiling (NOT a learner!)
}

Sym_Update_Mode :: enum u8 {
	SYNC  = 0,
	ASYNC = 1,
}

Sym_Stop_Mode :: enum u8 {
	FIXED      = 0,
	EARLY_STOP = 1,
}

// 8-byte task-agnostic universal 2-lane cellular processor (pure executable law!).
// Each lane evaluates a learned 4-input Boolean LUT (u16) over 4 wires chosen from:
//   0: self.s0       1: self.s1       2: self.x0       3: self.x1
//   4: msg_xor0      5: msg_or0       6: msg_xor1      7: msg_maj0
//   8: msg_first0    9: msg_first1   10: msg_last0    11: msg_last1
//  12: msg_and0     13: msg_and1     14: const_0      15: const_1
Sym_Proc_8 :: struct {
	lut0: u16, // 0
	lut1: u16, // 2
	sel0: u16, // 4 (4 x 4-bit wire selectors)
	sel1: u16, // 6 (4 x 4-bit wire selectors)
}

#assert(size_of(Sym_Proc_8) == 8)

// Adjacency & adaptive edge-enable bitmask graph for up to 64 cells.
// Each cell i reads senders j where bit j is set in adj[i] (u64 literal mask!).
Sym_Graph :: struct {
	n:       int,
	adj:     [SYM_MAX_N]u64, // 512 B exact
	shuf:    [SYM_MAX_N]u8,  // permutation used strictly by SHUFFLED_COMM control
	edges:   u32,
	min_deg: u32,
	max_deg: u32,
	diam:    i32, // -1 if disconnected
}

// Monolithic 2-bit vs 8-bit state option uses exact packed state bitmasks.
Sym_Tissue :: struct {
	n:          int,
	shared:     bool,
	adaptive_g: bool,
	update_m:   Sym_Update_Mode,
	stop_m:     Sym_Stop_Mode,
	shuffled:   bool,
	delayed:    bool,
	no_comm:    bool,
	procs:      [SYM_MAX_N]Sym_Proc_8,
	edge_mask:  [SYM_MAX_N]u64,
	s0:         u64, // persistent lane 0 state across all 64 cells (8 B!)
	s1:         u64, // persistent lane 1 state across all 64 cells (8 B!)
	prev_s0:    u64, // 1-tick delayed lane 0 state (for DELAYED_COMM)
	prev_s1:    u64, // 1-tick delayed lane 1 state
}

// Explicit work, communication, and footprint counters (zero unbilled ops!).
Sym_Counters :: struct {
	msg_bits:     u64,
	prim_ops:     u64,
	passes_run:   u64,
	passes_max:   u64,
	search_evals: u64,
	obs_count:    u64,
}

Sym_Metrics :: struct {
	bit_ok:       u64,
	bit_tot:      u64,
	seq_ok:       u64,
	seq_tot:      u64,
	shift_bit_ok: u64,
	shift_bit_tot:u64,
	shift_seq_ok: u64,
	shift_seq_tot:u64,
	// For H6_CHANGING_RULE
	p1_bit_ok:    u64,
	p1_bit_tot:   u64,
	p2_bit_ok:    u64,
	p2_bit_tot:   u64,
	ret_a_ok:     u64,
	ret_a_tot:    u64,
	recov_evals:  u64,
	state_bits:   u32,
	state_bytes:  u32,
	law_bytes:    u32,
	cnt:          Sym_Counters,
}

Sym_Receipt_64 :: struct #align(64) {
	magic_ver:   u32, // 0
	habitat_id:  u8,  // 4
	control_id:  u8,  // 5
	topo_id:     u8,  // 6
	n_cells:     u8,  // 7
	bit_ok:      u32, // 8
	bit_tot:     u32, // 12
	seq_ok:      u32, // 16
	seq_tot:     u32, // 20
	state_bytes: u32, // 24
	law_bytes:   u32, // 28
	msg_bits:    u64, // 32
	prim_ops:    u64, // 40
	flags:       u64, // 48
	origin_root: u64, // 56
}

#assert(size_of(Sym_Receipt_64) == 64 && align_of(Sym_Receipt_64) == 64)

sym_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

sym_chain_root :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

sym_popcount64 :: #force_inline proc "contextless" (x: u64) -> u32 {
	v := x
	v -= (v >> 1) & 0x5555_5555_5555_5555
	v = (v & 0x3333_3333_3333_3333) + ((v >> 2) & 0x3333_3333_3333_3333)
	v = (v + (v >> 4)) & 0x0F0F_0F0F_0F0F_0F0F
	return u32((v * 0x0101_0101_0101_0101) >> 56)
}

// Trailing zero count (branch-safe zero-div/mod) for finding lowest active neighbor bit.
sym_ctz64 :: #force_inline proc "contextless" (x: u64) -> int {
	if x == 0 { return 64 }
	n := 0
	v := x
	if (v & 0xFFFF_FFFF) == 0 { n += 32; v >>= 32 }
	if (v & 0xFFFF) == 0      { n += 16; v >>= 16 }
	if (v & 0xFF) == 0        { n += 8;  v >>= 8  }
	if (v & 0xF) == 0         { n += 4;  v >>= 4  }
	if (v & 0x3) == 0         { n += 2;  v >>= 2  }
	if (v & 0x1) == 0         { n += 1 }
	return n
}

// Highest set bit index (0..63) for finding highest active neighbor bit.
sym_msb64 :: #force_inline proc "contextless" (x: u64) -> int {
	if x == 0 { return -1 }
	n := 0
	v := x
	if (v >> 32) != 0 { n += 32; v >>= 32 }
	if (v >> 16) != 0 { n += 16; v >>= 16 }
	if (v >> 8) != 0  { n += 8;  v >>= 8  }
	if (v >> 4) != 0  { n += 4;  v >>= 4  }
	if (v >> 2) != 0  { n += 2;  v >>= 2  }
	if (v >> 1) != 0  { n += 1 }
	return n
}

// Random index in [0, bound) strictly via rejection sampling (ZERO `/` or `%`!).
sym_rand_lt :: #force_inline proc "contextless" (rng: ^u64, bound: int) -> int {
	if bound <= 1 { return 0 }
	mask: u64 = 1
	for mask < u64(bound) { mask <<= 1 }
	mask -= 1
	for {
		r := sym_sm64(rng) & mask
		if int(r) < bound { return int(r) }
	}
}
