package pantheon_r4

// ============================================================================
// PANTHEON-R4-a001 · Core Types, Receipt ABI & Zero-Alloc Helpers
// Composes frozen paladin, palindromia, and liquid_transducer-a003 (zero edits).
// Zero binary-real, zero loop-control keyword, zero division or remainder.
// ============================================================================

R4_Isomer :: enum u8 {
	LST_ONLY          = 0, // Constituent 3 alone (unprotected noisy channel -> melts at 20% noise)
	PALADIN_LST       = 1, // Leave-one-out ablation: BCH64 -> LST (fooled by wt-4/wt-6 silent bypasses)
	PALINDROMIA_LST   = 2, // Leave-one-out ablation: Palindromia verify -> LST (drops 1..2b noise)
	ISO_C_3TIER_DROP  = 3, // Fast 3-Tier: BCH64 -> Palindromia verify -> Drop bypasses -> LST
	ISO_D_3TIER_HEAL  = 4, // Full 3-Tier: BCH64 -> Palindromia verify -> Escalate bypasses to radius-40 heal -> LST
}

R4_Status :: enum u8 {
	UNSET                  = 0,
	OK_CLEAN               = 1,
	OK_BCH_REPAIRED        = 2, // Tier 1 (PALADIN) repaired 1..2b/block; Tier 2 verified clean
	OK_PAL_HEALED          = 3, // Tier 2 (PALINDROMIA radius=40) rescued a Tier-1 rejection or silent bypass
	DROPPED_TAMPER_CAUGHT  = 4, // Tier 1 or Tier 2 rejected packet safely (0 silent corruption to LST)
	SILENT_WRONG_DELIVERED = 5, // Diagnostic status for ablation/adversarial negative controls
	REFUSED_CONTRACT       = 6,
}

R4_FLAG_BCH_REPAIRED    :: u16(1 << 0)
R4_FLAG_BCH_REJECTED    :: u16(1 << 1)
R4_FLAG_PAL_CAUGHT_BYP  :: u16(1 << 2) // Tier 2 caught a packet that Tier 1 called CLEAN/REPAIRED!
R4_FLAG_PAL_HEALED      :: u16(1 << 3)
R4_FLAG_LST_LOCAL_MELT  :: u16(1 << 4)
R4_FLAG_LST_WHOLE_MELT  :: u16(1 << 5)
R4_FLAG_PAD50_CORRUPT   :: u16(1 << 6) // High 50 unused zero-padding bits of block 5 nonzero

// 64 bytes exact (1 cache line, zero dead padding)
R4_Receipt_64 :: struct #align (64) {
	tick_u64:          u64,       // 0..8
	state_digest:      u64,       // 8..16
	origin_root:       u64,       // 16..24  Chained SplitMix64 digest
	isomer_id:         R4_Isomer, // 24
	status:            R4_Status, // 25
	flags:             u16,       // 26..28
	bch_repaired_bits: u16,       // 28..30
	pal_decode_dist:   u16,       // 30..32
	learned_count:     u16,       // 32..34
	whole_melts:       u16,       // 34..36
	local_melts:       u16,       // 36..38
	silent_wrong:      u16,       // 38..40
	packets_dropped:   u32,       // 40..44
	tier2_escalations: u32,       // 44..48
	other15_acc_pm:    u32,       // 48..52  Unchanged 15-address accuracy permille
	drift_lat_x10:     u32,       // 52..56  Mean drift-learning latency * 10
	aux_digest:        u64,       // 56..64
}
#assert(size_of(R4_Receipt_64) == 64 && align_of(R4_Receipt_64) == 64)

R4_ORIGIN :: u64(0x5234_5041_4C5F_4C53)

R4_Chain :: struct {
	root: u64,
	tick: u64,
}

R4_Rng :: struct {
	state: u64,
}

r4_mix64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	z := x
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

r4_fold64 :: #force_inline proc "contextless" (h, w: u64) -> u64 {
	return r4_mix64((h ~ w) + 0x9e37_79b9_7f4a_7c15)
}

r4_rng_next :: #force_inline proc "contextless" (r: ^R4_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	return r4_mix64(r.state)
}

r4_rng_below :: #force_inline proc "contextless" (r: ^R4_Rng, bound: u32) -> u32 {
	if bound <= 1 { return 0 }
	return u32((u64(u32(r4_rng_next(r))) * u64(bound)) >> 32)
}

r4_receipt_root :: proc "contextless" (prev: u64, r: ^R4_Receipt_64) -> u64 {
	words := transmute([8]u64)r^
	h := prev
	for i in ([7]int{0, 1, 3, 4, 5, 6, 7}) {
		h = r4_fold64(h, words[i])
	}
	return h
}

r4_receipt_seal :: proc "contextless" (ch: ^R4_Chain, r: ^R4_Receipt_64) {
	ch.tick += 1
	r.tick_u64 = ch.tick
	r.origin_root = r4_receipt_root(ch.root, r)
	ch.root = r.origin_root
}

// Exact integer floor(num * 1000 / den) using binary restoring shift-subtract (zero divide operator)
r4_permille :: proc "contextless" (num, den: u64) -> u32 {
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
