package pantheon_r5

// ============================================================================
// PANTHEON-R5-a001 · Core Types, Receipt ABI & Zero-Alloc Helpers
// Composes frozen ntt and symphonia (zero edits to either donor).
// Zero binary-real, zero loop-control keyword, zero division or remainder.
// ============================================================================

R5_Isomer :: enum u8 {
	SYMPHONIA_64_ONLY = 0, // Constituent 2 alone (ENT_HI = 64 -> structurally blind to p > 64)
	ISO_A_NTT_POLL    = 1, // Blindly polls 4096-pt NTT every 128 ticks
	ISO_B_NTT_ONCE    = 2, // Discovers once and locks without Symphonia confidence wake
	ISO_D_EVENT_GATED = 3, // Parallel Fusion Winner: Symphonia [4..64] || Confidence-Gated NTT [65..256] -> TEMPOLOGOS CRT
}

R5_Status :: enum u8 {
	UNSET                 = 0,
	OK_LOCKED             = 1, // Short &/or long rhythm locked; TEMPOLOGOS coincidence compiled
	OK_RESYNCED           = 2, // Symphonia confidence monitor detected regime shift & NTT re-acquired
	REFUSED_NO_RHYTHM     = 3, // Pure noise, out-of-range period (>256), or jitter — safely declined
	REFUSED_INCOMPATIBLE  = 4, // TEMPOLOGOS atom_and proved short & long atoms never meet
	REFUSED_CONTRACT      = 5,
}

R5_FLAG_SHORT_LOCKED    :: u16(1 << 0)
R5_FLAG_LONG_LOCKED     :: u16(1 << 1)
R5_FLAG_CRT_COMPILED    :: u16(1 << 2)
R5_FLAG_ALIAS_REJECTED  :: u16(1 << 3) // Always-on half-beat grid rejected a 2g/3g or p/2 alias
R5_FLAG_SHIFT_DETECTED  :: u16(1 << 4) // Symphonia hit/miss confidence dropped -> woke NTT
R5_FLAG_JITTER_REFUSED  :: u16(1 << 5)

// 64 bytes exact (1 cache line, zero dead padding)
R5_Receipt_64 :: struct #align (64) {
	tick_u64:           u64,       // 0..8
	coincidence_period: u64,       // 8..16   Compiled TEMPOLOGOS LCM period
	coincidence_offset: u64,       // 16..24  Compiled TEMPOLOGOS CRT offset
	origin_root:        u64,       // 24..32  Chained SplitMix64 digest
	isomer_id:          R5_Isomer, // 32
	status:             R5_Status, // 33
	flags:              u16,       // 34..36
	short_period:       u16,       // 36..38
	short_offset:       u16,       // 38..40
	long_period:        u16,       // 40..42
	long_offset:        u16,       // 42..44
	ntt_calls:          u32,       // 44..48
	f1_permille:        u32,       // 48..52
	work_ops_u32:       u32,       // 52..56
	aux_digest:         u64,       // 56..64
}
#assert(size_of(R5_Receipt_64) == 64 && align_of(R5_Receipt_64) == 64)

R5_ORIGIN :: u64(0x5235_4E54_545F_5359)

R5_Chain :: struct {
	root: u64,
	tick: u64,
}

R5_Rng :: struct {
	state: u64,
}

r5_mix64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	z := x
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

r5_fold64 :: #force_inline proc "contextless" (h, w: u64) -> u64 {
	return r5_mix64((h ~ w) + 0x9e37_79b9_7f4a_7c15)
}

r5_rng_next :: #force_inline proc "contextless" (r: ^R5_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	return r5_mix64(r.state)
}

r5_rng_below :: #force_inline proc "contextless" (r: ^R5_Rng, bound: u32) -> u32 {
	if bound <= 1 { return 0 }
	return u32((u64(u32(r5_rng_next(r))) * u64(bound)) >> 32)
}

r5_receipt_root :: proc "contextless" (prev: u64, r: ^R5_Receipt_64) -> u64 {
	words := transmute([8]u64)r^
	h := prev
	for i in ([7]int{0, 1, 2, 4, 5, 6, 7}) {
		h = r5_fold64(h, words[i])
	}
	return h
}

r5_receipt_seal :: proc "contextless" (ch: ^R5_Chain, r: ^R5_Receipt_64) {
	ch.tick += 1
	r.tick_u64 = ch.tick
	r.origin_root = r5_receipt_root(ch.root, r)
	ch.root = r.origin_root
}

// Exact integer floor(num * 1000 / den) using binary restoring shift-subtract (zero divide operator)
r5_permille :: proc "contextless" (num, den: u64) -> u32 {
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

// Exact F1 permille = floor(2000 * tp / (2*tp + fp + fn)) with zero divide operator.
r5_f1_permille :: proc "contextless" (tp, fp, fn: u64) -> u32 {
	den := (tp << 1) + fp + fn
	if den == 0 { return 0 }
	return r5_permille(tp << 1, den)
}
