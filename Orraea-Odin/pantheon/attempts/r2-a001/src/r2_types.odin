package pantheon_r2

// ============================================================================
// PANTHEON-R2-a001 · Core Types, Receipt ABI & Zero-Alloc Helpers
// Composes frozen yggdrasil and ferryman (zero edits to either donor).
// Zero binary-real, zero loop-control keyword, zero division or remainder.
// ============================================================================

R2_Isomer :: enum u8 {
	FLAT_SCAN             = 0, // Exact flat scan baseline
	YGG_RENT_ONLY         = 1, // Constituent 1: yggdrasil incremental expand + permanent RENT drop
	FIXED_REBUILD_8       = 2, // Blind periodic genesis_build every 8 epochs
	ISO_A_BLIND_TIDE      = 3, // Sequential kill control: Tide rebuilds without cluster probe or RENT
	ISO_B_TIDE_PROBE      = 4, // Regulatory: Tide + 64-pt cluster probe (no RENT -> blind to query-only shift)
	ISO_D_TIDE_RENT_PROBE = 5, // Parallel Fusion Winner: Tide || RENT + Pre-Rebuild Probe + Resurrection
}

R2_Status :: enum u8 {
	UNSET              = 0,
	OK_MATERIALIZED    = 1, // Active exact Zoom_Tree
	OK_REBUILT         = 2, // Tide-triggered rebuild completed after cluster probe passed
	OK_DEMATERIALIZED  = 3, // Dropped cleanly to flat scan (RENT or diffuse probe - 0 wasted rebuild)
	OK_RESURRECTED     = 4, // Recovered from flat scan back to Zoom_Tree after re-clustering
	OK_CALIBRATED_W1   = 5, // Bidirectional W1 geometric calibration receipt
	REFUSED_CONTRACT   = 6,
}

R2_FLAG_TIDE_FIRED       :: u16(1 << 0)
R2_FLAG_RENT_DROPPED     :: u16(1 << 1)
R2_FLAG_PROBE_CLUSTERED  :: u16(1 << 2)
R2_FLAG_PROBE_DIFFUSE    :: u16(1 << 3)
R2_FLAG_RESURRECTED      :: u16(1 << 4)
R2_FLAG_RIGID_FALSE_TRIG :: u16(1 << 5)

// 64 bytes exact (1 cache line, zero dead padding)
R2_Receipt_64 :: struct #align (64) {
	tick_u64:          u64,       // 0..8
	tide_work_i64:     i64,       // 8..16   Live Ferryman Tide W_T
	total_work_u64:    u64,       // 16..24  Cumulative coordinate ops (build + expand + route + probe + query)
	origin_root:       u64,       // 24..32  Chained SplitMix64 digest
	isomer_id:         R2_Isomer, // 32
	status:            R2_Status, // 33
	flags:             u16,       // 34..36
	rebuilds_u16:      u16,       // 36..38
	resurrections_u16: u16,       // 38..40
	crossings_u32:     u32,       // 40..44  Points routed across 2-adic balls
	exact_errs_u32:    u32,       // 44..48  Must stay 0 against exact flat_topk
	work_ratio_pm:     u32,       // 48..52  Reported permille vs flat scan
	rank_conc_pm:      u32,       // 52..56  Calibrated W1 rank concordance permille
	aux_digest:        u64,       // 56..64  Exact top-k hit digest or W1 vector digest
}
#assert(size_of(R2_Receipt_64) == 64 && align_of(R2_Receipt_64) == 64)

R2_ORIGIN :: u64(0x5232_5947_475F_464D)

R2_Chain :: struct {
	root: u64,
	tick: u64,
}

R2_Rng :: struct {
	state: u64,
}

r2_mix64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	z := x
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

r2_fold64 :: #force_inline proc "contextless" (h, w: u64) -> u64 {
	return r2_mix64((h ~ w) + 0x9e37_79b9_7f4a_7c15)
}

r2_rng_next :: #force_inline proc "contextless" (r: ^R2_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	return r2_mix64(r.state)
}

r2_rng_below :: #force_inline proc "contextless" (r: ^R2_Rng, bound: u32) -> u32 {
	if bound <= 1 { return 0 }
	return u32((u64(u32(r2_rng_next(r))) * u64(bound)) >> 32)
}

r2_rng_range_i32 :: #force_inline proc "contextless" (r: ^R2_Rng, lo, hi: i32) -> i32 {
	if hi <= lo { return lo }
	span := u32(hi - lo + 1)
	return lo + i32(r2_rng_below(r, span))
}

r2_receipt_root :: proc "contextless" (prev: u64, r: ^R2_Receipt_64) -> u64 {
	words := transmute([8]u64)r^
	h := prev
	for i in ([7]int{0, 1, 2, 4, 5, 6, 7}) {
		h = r2_fold64(h, words[i])
	}
	return h
}

r2_receipt_seal :: proc "contextless" (th: ^R2_Chain, r: ^R2_Receipt_64) {
	th.tick += 1
	r.tick_u64 = th.tick
	r.origin_root = r2_receipt_root(th.root, r)
	th.root = r.origin_root
}

// Exact integer floor(num * 1000 / den) using binary restoring shift-subtract (zero divide operator)
r2_permille :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 { return 0 }
	u := num * 1000
	if u < den { return 0 }
	q: u64 = 0
	sh: uint = 0
	for (den << sh) <= (u >> 1) && sh < 62 { sh += 1 }
	for {
		ds := den << sh
		if u >= ds { u -= ds; q |= u64(1) << sh }
		if sh == 0 { break }
		sh -= 1
	}
	return u32(q)
}
