package pantheon_r6

// ============================================================================
// PANTHEON-R6-a001 · Core Types, Receipt ABI & Zero-Alloc Helpers
// Composes frozen holo, walshveil, and paladin (zero edits to any donor).
// Zero binary-real, zero loop-control keyword, zero division or remainder.
// ============================================================================

R6_Isomer :: enum u8 {
	HOLO_SDM_ONLY      = 0, // Constituent 1 alone: raw bipolar superposition without codebook (fails K >= 2)
	ISO_A_SDM_BCH      = 1, // Kill control: raw bipolar SDM + Paladin BCH64 (still fails K >= 2)
	ISO_B_WV_HOLO      = 2, // Holo router/bind + WalshVeil HOLO_DEMUX (0 crosstalk, exact CRUD, fails N15)
	ISO_C_COMPACT_4X16 = 3, // Holo + WV HOLO_DEMUX (4x16b limbs) + Paladin BCH64 (2x compact, 100% N15 detect)
	ISO_D_BITLANE_HEAL = 4, // Holo + WV HOLO_DEMUX (64x1b bipolar lanes) + Paladin BCH64 (100% detect + heal)
}

R6_Status :: enum u8 {
	UNSET                 = 0,
	OK_CLEAN              = 1, // Exact record recovered with 0 syndrome and 0 remainder
	OK_UPSERTED           = 2, // In-place additive delta upsert/delete applied cleanly
	OK_HEALED_ALL         = 3, // Stealth N15 frame tamper detected AND all records uniquely repaired by BCH64
	CAUGHT_TAMPER_REFUSED = 4, // Corruption detected (BCH64 syndrome, oob lane, or WV remainder) — fail-closed
	SILENT_WRONG_DATA     = 5, // Diagnostic status for ablation / negative controls
	REFUSED_CONTRACT      = 6,
}

R6_FLAG_BCH_REPAIRED   :: u16(1 << 0)
R6_FLAG_BCH_REJECTED   :: u16(1 << 1)
R6_FLAG_WV_REM_NONZERO :: u16(1 << 2)
R6_FLAG_LANE_OOB       :: u16(1 << 3)
R6_FLAG_STEALTH_LEFT0  :: u16(1 << 4) // Frame tamper divided evenly (left == 0) — invisible to WalshVeil alone
R6_FLAG_KEY_NOT_FOUND  :: u16(1 << 5)

// 64 bytes exact (1 cache line, zero dead padding)
R6_Receipt_64 :: struct #align (64) {
	tick_u64:      u64,       // 0..8
	bank_digest:   u64,       // 8..16
	origin_root:   u64,       // 16..24  Chained SplitMix64 digest
	isomer_id:     R6_Isomer, // 24
	status:        R6_Status, // 25
	flags:         u16,       // 26..28
	n_banks:       u16,       // 28..30
	records_live:  u16,       // 30..32
	upserts_done:  u32,       // 32..36
	reads_exact:   u32,       // 36..40
	bch_repaired:  u32,       // 40..44
	tamper_caught: u32,       // 44..48
	silent_wrong:  u32,       // 48..52
	storage_bytes: u32,       // 52..56  Honest footprint of frames + key directory
	aux_digest:    u64,       // 56..64
}
#assert(size_of(R6_Receipt_64) == 64 && align_of(R6_Receipt_64) == 64)

R6_ORIGIN :: u64(0x5236_484F_4C4F_5756)

R6_Chain :: struct {
	root: u64,
	tick: u64,
}

R6_Rng :: struct {
	state: u64,
}

r6_mix64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	z := x
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

r6_fold64 :: #force_inline proc "contextless" (h, w: u64) -> u64 {
	return r6_mix64((h ~ w) + 0x9e37_79b9_7f4a_7c15)
}

r6_rng_next :: #force_inline proc "contextless" (r: ^R6_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	return r6_mix64(r.state)
}

r6_rng_below :: #force_inline proc "contextless" (r: ^R6_Rng, bound: u32) -> u32 {
	if bound <= 1 { return 0 }
	return u32((u64(u32(r6_rng_next(r))) * u64(bound)) >> 32)
}

r6_receipt_root :: proc "contextless" (prev: u64, r: ^R6_Receipt_64) -> u64 {
	words := transmute([8]u64)r^
	h := prev
	for i in ([7]int{0, 1, 3, 4, 5, 6, 7}) {
		h = r6_fold64(h, words[i])
	}
	return h
}

r6_receipt_seal :: proc "contextless" (ch: ^R6_Chain, r: ^R6_Receipt_64) {
	ch.tick += 1
	r.tick_u64 = ch.tick
	r.origin_root = r6_receipt_root(ch.root, r)
	ch.root = r.origin_root
}

// Exact integer floor(num * 1000 / den) using binary restoring shift-subtract (zero divide operator)
r6_permille :: proc "contextless" (num, den: u64) -> u32 {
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
