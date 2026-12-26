package symbiogenesis_a002

// ============================================================================
// PANTHEON · SYMBIOGENESIS-a002 (Phase I-B: Exact Cellular Math Upgrade)
//
// Builds on untouched symbiogenesis-a001 (082-symbiogenesis) and lifts:
//   1. Exact Histogram-LUT4 Projection (vote1[k] >= vote0[k]) — 65,536x collapse
//      of truth-table search space using strictly local training observations!
//   2. Cayley Local Port Labeling (port_l = -1 mod N, port_r = +1 mod N,
//      port_2 = -s mod N, port_3 = +s mod N) — fixes a001's wrap-around bug
//      on nodes 0 and N-1 purely from graph generator orientation!
//   3. Resolves P3 (SHARED vs DIFF) with matched optimization power across
//      homogeneous (H5) and genuinely heterogeneous (H1, H7_ROLE_PIPELINE)!
//   4. Resolves P8 (SHUFFLED_COMM & DELAYED_COMM) on high-accuracy baselines!
//   5. Resolves ASYNC sweep-order confound (SYNC vs FWD vs REV vs SHUF)!
//   6. Tests Error-Gated Edge Pruning (ADAPTIVE_PRUNE_G) from EXPANDER -> RING!
//   7. Tests H4_UNBIASED_SORT under p=0.25, 0.50, 0.75 density shifts!
//
// Zero floats, zero gradients, zero Transformers, zero `do`, zero `/` or `%`.
// Live donor: credit/src.crd_clamp.
// ============================================================================

S2_MAX_N   :: 64
S2_SEEDS   :: 8
S2_MAGIC   :: u32(0x5359_4D02) // "SYM\x02"

S2_Topology :: enum u8 {
	INDEPENDENT = 0,
	RING        = 1,
	GRID        = 2,
	STAR        = 3,
	RANDOM      = 4,
	EXPANDER    = 5,
	HYPERCUBE   = 6,
	ALL_TO_ALL  = 7,
}

S2_Habitat :: enum u8 {
	H0_PARITY         = 0,
	H1_DELAYED_PARITY = 1,
	H2_BINARY_ADD     = 2,
	H3_REVERSAL       = 3,
	H4_BOUNDED_SORT   = 4,
	H5_COMP_BOOLEAN   = 5,
	H6_CHANGING_RULE  = 6,
	H7_ROLE_PIPELINE  = 7, // Heterogeneous 3-role chain: XOR -> COPY -> INVERT
}

S2_Control :: enum u8 {
	MONOLITHIC        = 0,
	INDEPENDENT       = 1,
	COMM_FIXED_SHARED = 2,
	COMM_FIXED_DIFF   = 3,
	MULTISTREAM_MIX   = 4,
	SHUFFLED_COMM     = 5,
	DELAYED_COMM      = 6,
	MATCHED_RANDOM    = 7,
	ADAPTIVE_PRUNE_G  = 8, // Error-gated sparse edge pruning from base topology!
	ORACLE_CEILING    = 9, // Separately labelled algorithmic ceiling (NOT a learner!)
}

S2_Update_Mode :: enum u8 {
	SYNC       = 0,
	ASYNC_FWD  = 1, // 0 -> N-1
	ASYNC_REV  = 2, // N-1 -> 0
	ASYNC_SHUF = 3, // Fixed random permutation (breaks sweep-direction alignment!)
}

S2_Stop_Mode :: enum u8 {
	FIXED      = 0,
	EARLY_STOP = 1,
}

// 8-byte task-agnostic universal 2-lane cellular processor.
// Wire map (0..15, 4-bit exact, Cayley-oriented local ports!):
//   0: self.s0      1: self.s1      2: self.x0      3: self.x1
//   4: port_l.s0    5: port_r.s0    6: port_l.s1    7: port_r.s1
//   8: msg_xor0     9: msg_or0     10: msg_maj0    11: msg_and0
//  12: port_2.s0   13: port_3.s0   14: const_0     15: const_1
// Note: port_l / port_r are Cayley generator ports (-1/+1 mod N on RING/EXPANDER/GRID,
//       lowest/highest active neighbor on RANDOM/STAR/HYPERCUBE). Zero wrap-around flip!
S2_Proc_8 :: struct {
	lut0: u16,
	lut1: u16,
	sel0: u16,
	sel1: u16,
}

#assert(size_of(S2_Proc_8) == 8)

S2_Graph :: struct {
	n:        int,
	adj:      [S2_MAX_N]u64,
	port_l:   [S2_MAX_N]u8, // Cayley generator port -1 (or 0xFF if none)
	port_r:   [S2_MAX_N]u8, // Cayley generator port +1 (or 0xFF if none)
	port_2:   [S2_MAX_N]u8, // Secondary generator port (e.g. -s / row-up / dim-1)
	port_3:   [S2_MAX_N]u8, // Secondary generator port (e.g. +s / row-dn / dim-2)
	shuf:     [S2_MAX_N]u8, // Permutation strictly for SHUFFLED_COMM ablation
	sweep:    [S2_MAX_N]u8, // Permutation strictly for ASYNC_SHUF
	edges:    u32,
	min_deg:  u32,
	max_deg:  u32,
	diam:     i32,
}

S2_Tissue :: struct {
	n:         int,
	shared:    bool,
	update_m:  S2_Update_Mode,
	stop_m:    S2_Stop_Mode,
	shuffled:  bool,
	delayed:   bool,
	no_comm:   bool,
	procs:     [S2_MAX_N]S2_Proc_8,
	edge_mask: [S2_MAX_N]u64,
	s0:        u64,
	s1:        u64,
	prev_s0:   u64,
	prev_s1:   u64,
}

S2_Counters :: struct {
	msg_bits:     u64,
	prim_ops:     u64,
	passes_run:   u64,
	passes_max:   u64,
	edges_pruned: u64,
	search_evals: u64,
	obs_count:    u64,
}

S2_Metrics :: struct {
	bit_ok:        u64,
	bit_tot:       u64,
	seq_ok:        u64,
	seq_tot:       u64,
	shift_bit_ok:  u64,
	shift_bit_tot: u64,
	shift_seq_ok:  u64,
	shift_seq_tot: u64,
	// Low-density shift (p=0.25) for H4 anti-shortcut check!
	lo_bit_ok:     u64,
	lo_bit_tot:    u64,
	lo_seq_ok:     u64,
	lo_seq_tot:    u64,
	// For H6_CHANGING_RULE
	p1_ok:         u64,
	p1_tot:        u64,
	p2_ok:         u64,
	p2_tot:        u64,
	ret_a_ok:      u64,
	ret_a_tot:     u64,
	state_bytes:   u32,
	law_bytes:     u32,
	edges_final:   u32,
	edges_init:    u32,
	cnt:           S2_Counters,
}

S2_Receipt_64 :: struct #align(64) {
	magic_ver:   u32,
	habitat_id:  u8,
	control_id:  u8,
	topo_id:     u8,
	n_cells:     u8,
	bit_ok:      u32,
	bit_tot:     u32,
	seq_ok:      u32,
	seq_tot:     u32,
	state_bytes: u32,
	law_bytes:   u32,
	msg_bits:    u64,
	prim_ops:    u64,
	flags:       u64,
	origin_root: u64,
}

#assert(size_of(S2_Receipt_64) == 64 && align_of(S2_Receipt_64) == 64)

s2_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

s2_chain_root :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

s2_popcount64 :: #force_inline proc "contextless" (x: u64) -> u32 {
	v := x
	v -= (v >> 1) & 0x5555_5555_5555_5555
	v = (v & 0x3333_3333_3333_3333) + ((v >> 2) & 0x3333_3333_3333_3333)
	v = (v + (v >> 4)) & 0x0F0F_0F0F_0F0F_0F0F
	return u32((v * 0x0101_0101_0101_0101) >> 56)
}

s2_ctz64 :: #force_inline proc "contextless" (x: u64) -> int {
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

s2_msb64 :: #force_inline proc "contextless" (x: u64) -> int {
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

s2_rand_lt :: #force_inline proc "contextless" (rng: ^u64, bound: int) -> int {
	if bound <= 1 { return 0 }
	mask: u64 = 1
	for mask < u64(bound) { mask <<= 1 }
	mask -= 1
	for {
		r := s2_sm64(rng) & mask
		if int(r) < bound { return int(r) }
	}
}

s2_wrap_add :: #force_inline proc "contextless" (i, s, n: int) -> int {
	v := i + s
	if v >= n { v -= n }
	return v
}
