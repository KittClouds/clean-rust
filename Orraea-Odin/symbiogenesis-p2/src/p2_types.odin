package symbiogenesis_p2

// ============================================================================
// PANTHEON · SYMBIOGENESIS-P2 (Phase II)
// Plastic Communication (Fano PG(2,2) vs 24 Random 7-Node Configs)
//   + LIVE Coupled cap-frozen (080) & synaptogenesis-frozen (081)!
//
// Zero floats, zero gradients, zero `do`, zero `/` or `%` inside src/*.odin.
// Zero edits to any frozen predecessor directory.
// ============================================================================

P2_N          :: 7
P2_PAIRS      :: 21 // C(7, 2) = 21 unique pairs
P2_LINES      :: 7
P2_LINE_K     :: 3
P2_MAGIC      :: u32(0x5350_3201) // "SP2\x01"
P2_RAND_HYP_N :: 12
P2_RAND_REG_N :: 8
P2_MUT_N      :: 4

// Exact Fano Plane PG(2,2) matching the uploaded GW-POLYMER diagram (0-indexed: 0..6 = 1..7):
//   Outer sides: {1,4,2}, {1,5,3}, {2,6,3}
//   Medians:     {1,7,6}, {2,7,5}, {3,7,4}
//   Circle:      {4,5,6}
P2_FANO_LINES :: [P2_LINES]u8{
	(1 << 0) | (1 << 3) | (1 << 1), // {1, 4, 2}
	(1 << 0) | (1 << 4) | (1 << 2), // {1, 5, 3}
	(1 << 1) | (1 << 5) | (1 << 2), // {2, 6, 3}
	(1 << 0) | (1 << 6) | (1 << 5), // {1, 7, 6}
	(1 << 1) | (1 << 6) | (1 << 4), // {2, 7, 5}
	(1 << 2) | (1 << 6) | (1 << 3), // {3, 7, 4}
	(1 << 3) | (1 << 4) | (1 << 5), // {4, 5, 6}
}

P2_Config_Kind :: enum u8 {
	FANO_HYPER   = 0,
	FANO_DRAWING = 1,
	WHEEL_7      = 2,
	RING_7       = 3,
	K7_CEILING   = 4,
	RANDOM_HYP3  = 5,
	RANDOM_REG4  = 6,
	FANO_MUTANT  = 7,
}

P2_Config :: struct {
	kind:          P2_Config_Kind,
	id:            u16,
	lines:         [P2_LINES]u8, // 7-bit node mask per line/cell (popcount == 3 for hyp3)
	adj:           [P2_N]u8,     // pairwise adjacency graph for simple graphs
	edges:         u32,
	diam:          i32,
	pairs_covered: u32,          // k / 21 unique pairs co-occurring in >=1 cell/line!
	triads_hit:    u32,          // # of exact 3-node lines present (for Fano check)
	is_fano_pg22:  bool,
	// Static & Plastic PAIR_XOR results across all 21 hidden pairs
	static_solved: u32,
	static_total:  u32,
	plastic_solved:u32,
	plastic_rewires:u32,
	// Also test PAIR_AND_XOR (non-linear triple interaction across 35 triples? sampled 21!)
	nl_bit_ok:     u64,
	nl_bit_tot:    u64,
	msg_bits:      u64,
}

P2_Couple_Arm :: enum u8 {
	PLAIN_UNREG        = 0,
	SYNAPTO_ONLY       = 1,
	CAP_ONLY           = 2,
	COUPLED_CAP_SYNAPTO= 3,
}

P2_Couple_Report :: struct {
	arm:             P2_Couple_Arm,
	seeds:           u32,
	// Online noise + unannounced return axis (from LIVE synaptogenesis-frozen Ctx_Bank!)
	a1_ok, a1_tot:   u64,
	b1_ok, b1_tot:   u64,
	r1_ok, r1_tot:   u64,
	b2_ok, b2_tot:   u64,
	r2_ok, r2_tot:   u64,
	sg_wakes:        u64,
	sg_births:       u64,
	// Abstraction & conservation axis (from LIVE cap-frozen Cap_Model!)
	cap_p1_sum, cap_p1_n: u64,
	cap_p2_sum, cap_p2_n: u64,
	cap_p3_sum, cap_p3_n: u64,
	cap_pack_b_sum:  u64,
	cap_revs:        u64,
	cap_wakes:       u64,
	cap_births:      u64,
	cap_checks:      u64,
	cap_drifts:      u64,
	// Joint synergy metric: combined physical static struct bytes!
	total_struct_b:  u32,
	sg_struct_b:     u32,
	cap_struct_b:    u32,
	origin_root:     u64,
}

P2_Receipt_64 :: struct #align(64) {
	magic_ver:   u32,
	kind_id:     u8,
	arm_id:      u8,
	pairs_cov:   u8,
	n_nodes:     u8,
	static_ok:   u32,
	plastic_ok:  u32,
	cap_drifts:  u32,
	cap_revs:    u32,
	cap_wakes:   u32,
	sg_wakes:    u32,
	total_b:     u32,
	msg_bits:    u64,
	unseen_sum:  u64,
	origin_root: u64,
}

#assert(size_of(P2_Receipt_64) == 64 && align_of(P2_Receipt_64) == 64)

p2_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

p2_chain_root :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

p2_popcount8 :: #force_inline proc "contextless" (x: u8) -> u32 {
	v := u32(x)
	v -= (v >> 1) & 0x55
	v = (v & 0x33) + ((v >> 2) & 0x33)
	return (v + (v >> 4)) & 0x0F
}

p2_ctz8 :: #force_inline proc "contextless" (x: u8) -> int {
	if x == 0 { return 8 }
	n := 0
	v := x
	if (v & 0xF) == 0 { n += 4; v >>= 4 }
	if (v & 0x3) == 0 { n += 2; v >>= 2 }
	if (v & 0x1) == 0 { n += 1 }
	return n
}

p2_rand_lt :: #force_inline proc "contextless" (rng: ^u64, bound: int) -> int {
	if bound <= 1 { return 0 }
	mask: u64 = 1
	for mask < u64(bound) { mask <<= 1 }
	mask -= 1
	for {
		r := p2_sm64(rng) & mask
		if int(r) < bound { return int(r) }
	}
}
