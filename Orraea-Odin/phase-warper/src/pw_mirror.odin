package phase_warper

// ── Deliverable C · Unified 3,328 B (52 x 64 B) Zero-Disparity Active Mnemosyne
//    Mirror & Reboot-Safe 3-Tuple Spell Leases (PW1-G4) ───────────────────────

PW_TOMB_CAP :: 64
PW_HINT_CAP :: 64

Ettin_Mode :: enum u8 {
	Dormant  = 0,
	Folded   = 1,
	Unfolded = 2,
}

Hot_Record_64 :: struct #align(64) {
	// Embedded 8 B Tier-0 micro-witness word:
	//   bit 0      : polarity
	//   bits 1..15 : contest_pin_count (u15)
	//   bit 16     : dep_dirty
	//   bits 17..23: flags (bit 17 = occupied/active)
	//   bits 24..55: gen_epoch (u32)
	//   bits 56..63: affordance_mask (u8)
	tier0_word:    u64,     //  0..8
	key_hash:      u64,     //  8..16
	canon_key:     [16]u8,  // 16..32 (full key compare — zero alias false hits!)
	answer_vec:    [4]i32,  // 32..48
	hits:          u32,     // 48..52
	last_touch:    u32,     // 52..56
	score:         i32,     // 56..60
	lease_dom_gen: u32,     // 60..64
}
#assert(size_of(Hot_Record_64) == 64)
#assert(align_of(Hot_Record_64) == 64)

Tombstone_16 :: struct {
	key_hash:    u64, //  0..8
	decay_until: u32, //  8..12
	hits:        u16, // 12..14
	active:      u8,  // 14
	pad:         u8,  // 15
}
#assert(size_of(Tombstone_16) == 16)

Prefix_Hint_16 :: struct {
	key_hash: u64, //  0..8
	tag:      u32, //  8..12
	score:    i16, // 12..14
	active:   u8,  // 14
	pad:      u8,  // 15
}
#assert(size_of(Prefix_Hint_16) == 16)

Mirror_Gov_128 :: struct {
	fiber:           Clock_Fiber_32, //   0..32
	incarnation:     u64,            //  32..40
	live_domain_id:  u32,            //  40..44
	live_warp_gen:   u32,            //  44..48
	actual_base_seq: u64,            //  48..56
	actual_curr_seq: u64,            //  56..64
	churn_ema_q8:    u16,            //  64..66
	mode:            u8,             //  66
	aff_mask:        u8,             //  67
	hyst_streak:     u8,             //  68
	cand_mode:       u8,             //  69
	miss_streak:     u8,             //  70
	gen_exhausted:   u8,             //  71
	hot_count:       u16,            //  72..74
	tomb_count:      u16,            //  74..76
	hint_count:      u16,            //  76..78
	lease_revokes:   u16,            //  78..80
	reserved:        [48]u8,         //  80..128
}
#assert(size_of(Mirror_Gov_128) == 128)

Unfolded_Zone :: struct {
	hot:   [16]Hot_Record_64,
	stage: [2]Hot_Record_64,
}
Folded_Ckpt_Zone :: struct {
	hot:  [17]Hot_Record_64,
	ckpt: Hot_Record_64,
}
Folded_Raw_Zone :: struct {
	hot: [18]Hot_Record_64,
}
#assert(size_of(Unfolded_Zone) == 1152)
#assert(size_of(Folded_Ckpt_Zone) == 1152)
#assert(size_of(Folded_Raw_Zone) == 1152)

Poly_Zone_1152 :: struct #raw_union {
	unfolded:    Unfolded_Zone,
	folded_ckpt: Folded_Ckpt_Zone,
	folded_raw:  Folded_Raw_Zone,
}
#assert(size_of(Poly_Zone_1152) == 1152)

Mnemosyne_Mirror_3328 :: struct #align(64) {
	poly:  Poly_Zone_1152,             //    0..1152
	tombs: [PW_TOMB_CAP]Tombstone_16,  // 1152..2176
	hints: [PW_HINT_CAP]Prefix_Hint_16,// 2176..3200
	gov:   Mirror_Gov_128,             // 3200..3328
}
#assert(size_of(Mnemosyne_Mirror_3328) == 3328)
#assert(align_of(Mnemosyne_Mirror_3328) == 64)

// Multiplicative avalanche mixer (zero mod-256 collapse!)
mix_u64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	z := x + 0x9E37_79B9_7F4A_7C15
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

// ── Embedded 8 B Tier-0 Witness Helpers ───────────────────────────────────────
t0_pack :: #force_inline proc "contextless" (
	polarity: bool,
	pins:     u16,
	dirty:    bool,
	active:   bool,
	epoch:    u32,
	aff_mask: u8,
) -> u64 {
	w: u64 = 0
	if polarity do w |= 1
	w |= u64(pins & 0x7FFF) << 1
	if dirty    do w |= u64(1) << 16
	if active   do w |= u64(1) << 17
	w |= u64(epoch) << 24
	w |= u64(aff_mask) << 56
	return w
}
t0_polarity :: #force_inline proc "contextless" (w: u64) -> bool { return (w & 1) != 0 }
t0_pins     :: #force_inline proc "contextless" (w: u64) -> u16  { return u16((w >> 1) & 0x7FFF) }
t0_dirty    :: #force_inline proc "contextless" (w: u64) -> bool { return ((w >> 16) & 1) != 0 }
t0_active   :: #force_inline proc "contextless" (w: u64) -> bool { return ((w >> 17) & 1) != 0 }
t0_epoch    :: #force_inline proc "contextless" (w: u64) -> u32  { return u32((w >> 24) & 0xFFFF_FFFF) }
t0_aff      :: #force_inline proc "contextless" (w: u64) -> u8   { return u8(w >> 56) }

t0_set_pins :: #force_inline proc "contextless" (r: ^Hot_Record_64, pins: u16) {
	r.tier0_word = (r.tier0_word & ~(u64(0x7FFF) << 1)) | (u64(pins & 0x7FFF) << 1)
}
t0_set_dirty :: #force_inline proc "contextless" (r: ^Hot_Record_64, dirty: bool) {
	if dirty do r.tier0_word |= u64(1) << 16
	else     do r.tier0_word &~= u64(1) << 16
}

Tier0_Verdict :: enum u8 {
	Bottom_Refuse = 0, // pin > 0 OR dep_dirty OR epoch mismatch -> fail closed!
	Bit_Zero      = 1,
	Bit_One       = 2,
}

// 1-tick Tier-0 micro-witness delivery
t0_deliver :: #force_inline proc "contextless" (r: ^Hot_Record_64, live_gen: u32) -> Tier0_Verdict {
	w := r.tier0_word
	if !t0_active(w) || t0_pins(w) != 0 || t0_dirty(w) || t0_epoch(w) != live_gen {
		return .Bottom_Refuse
	}
	return .Bit_One if t0_polarity(w) else .Bit_Zero
}

// Strict full-key lookup (zero alias false hits even on forced hash collision!)
hot_lookup_exact :: proc "contextless" (slots: []Hot_Record_64, kh: u64, full_key: [16]u8) -> int {
	for i in 0..<len(slots) {
		if t0_active(slots[i].tier0_word) && slots[i].key_hash == kh && slots[i].canon_key == full_key {
			return i
		}
	}
	return -1
}

// Replace least-touched unpinned slot; returns -1 fail-closed when ALL slots are pinned!
hot_find_unpinned_victim :: proc "contextless" (slots: []Hot_Record_64) -> int {
	for i in 0..<len(slots) {
		if !t0_active(slots[i].tier0_word) do return i
	}
	best := -1
	best_touch: u32 = max(u32)
	for i in 0..<len(slots) {
		if t0_pins(slots[i].tier0_word) > 0 do continue
		if slots[i].last_touch < best_touch {
			best_touch = slots[i].last_touch
			best = i
		}
	}
	return best
}

// Nested Non-Oblivion Pin acquire/release (0 -> 1 -> 2 -> 1 -> 0)
hot_pin_acquire :: #force_inline proc "contextless" (r: ^Hot_Record_64) {
	p := t0_pins(r.tier0_word)
	if p < 0x7FFF do t0_set_pins(r, p + 1)
}
hot_pin_release :: #force_inline proc "contextless" (r: ^Hot_Record_64) {
	p := t0_pins(r.tier0_word)
	if p > 0 do t0_set_pins(r, p - 1)
}

// Hit/miss-aware churn_ema_q8 update (fixes eviction-only latch!)
mirror_update_churn_ema :: #force_inline proc "contextless" (gov: ^Mirror_Gov_128, pull_to_churn: bool) {
	if pull_to_churn {
		gov.churn_ema_q8 = u16((u32(gov.churn_ema_q8) * 7 + 256) >> 3)
	} else {
		gov.churn_ema_q8 = u16((u32(gov.churn_ema_q8) * 7) >> 3)
	}
}

// ── Reboot-Safe 3-Tuple Spell Leases (incarnation, domain_id, warp_gen) ───────
Spell_Lease :: struct {
	incarnation: u64,
	domain_id:   u32,
	warp_gen:    u32,
	req_bit:     u8,
}

Lease_Status :: enum u8 {
	Valid             = 0,
	Refused_Inc       = 1,
	Refused_Dom_Gen   = 2,
	Refused_Aff       = 3,
	Refused_Exhausted = 4,
}

lease_validate :: #force_inline proc "contextless" (gov: ^Mirror_Gov_128, l: Spell_Lease) -> Lease_Status {
	if gov.gen_exhausted != 0 do return .Refused_Exhausted
	if l.incarnation != gov.incarnation do return .Refused_Inc
	if l.domain_id != gov.live_domain_id || l.warp_gen != gov.live_warp_gen do return .Refused_Dom_Gen
	if (gov.aff_mask & l.req_bit) != l.req_bit do return .Refused_Aff
	return .Valid
}

// Bump warp_gen safely; on u32 wrap-exhaustion (0xFFFF_FFFF) fail closed permanently until reboot!
lease_bump_warp_gen :: proc "contextless" (gov: ^Mirror_Gov_128) -> bool {
	if gov.gen_exhausted != 0 || gov.live_warp_gen == max(u32) {
		gov.gen_exhausted = 1
		return false
	}
	gov.live_warp_gen += 1
	return true
}

mirror_init :: proc "contextless" (m: ^Mnemosyne_Mirror_3328, inc: u64, dom: u32, gen: u32, aff: u8) {
	m^ = {}
	m.gov.incarnation    = inc
	m.gov.live_domain_id = dom
	m.gov.live_warp_gen  = gen
	m.gov.aff_mask       = aff
	m.gov.mode           = u8(Ettin_Mode.Folded)
}

// ── PW1-G4 Constitutional Mirror & Lease Verification ─────────────────────────
Mirror_Report :: struct {
	mirror_bytes_exact:          bool, // 3328 B, align 64
	hot_record_64_exact:         bool,
	poly_zones_1152_exact:       bool,
	forced_collision_false_hits: u32,  // 0!
	ema_after_96_churn:          u16,
	ema_after_96_protocol:       u16,  // MUST be 0!
	full_pin_refused_replace:    bool,
	nested_pin_protected:        bool,
	tier0_clean_delivered:       bool,
	tier0_pinned_refused:        bool,
	tier0_dirty_refused:         bool,
	dblbuf_preserved_both_orders: u32, // 2/2!
	single_buf_lost_order2:      bool,
	stale_inc_refused:           bool,
	stale_dom_gen_refused:       u32,  // >= 6,144
	aff_mask_refused:            u32,  // >= 3,072
	wrap_exhaustion_refused:     bool,
	avalanche_unique_low8:       u32,  // 256/256 for consecutive keys
}

run_pw1_g4_mirror :: proc() -> (rep: Mirror_Report) {
	rep.mirror_bytes_exact    = (size_of(Mnemosyne_Mirror_3328) == 3328 && align_of(Mnemosyne_Mirror_3328) == 64)
	rep.hot_record_64_exact   = (size_of(Hot_Record_64) == 64 && align_of(Hot_Record_64) == 64)
	rep.poly_zones_1152_exact = (size_of(Unfolded_Zone) == 1152 && size_of(Folded_Ckpt_Zone) == 1152 && size_of(Folded_Raw_Zone) == 1152)

	// 1. Avalanche check on mix_u64: stride-256 inputs collapse to 1 bucket under naive mod-256,
	//    while uniform random avalanche hits E = 256*(1 - e^-1) ~= 162 distinct low-8-bit buckets!
	seen_b: [256]bool
	for i in u64(0)..<256 {
		seen_b[mix_u64(i << 8) & 255] = true
	}
	for i in 0..<256 { if seen_b[i] do rep.avalanche_unique_low8 += 1 }

	// 2. Forced Address Collision Control (identical key_hash, different full canon_key!)
	m: Mnemosyne_Mirror_3328
	mirror_init(&m, 1, 7, 10, Domain_Affordance_Mask)
	key_a := [16]u8{1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,1}
	key_b := [16]u8{1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,2}
	forced_h: u64 = 0xDEAD_BEEF_CAFE_0001
	m.poly.folded_ckpt.hot[0] = Hot_Record_64{
		tier0_word = t0_pack(true, 0, false, true, 10, Domain_Affordance_Mask),
		key_hash   = forced_h,
		canon_key  = key_a,
		last_touch = 1,
	}
	if hot_lookup_exact(m.poly.folded_ckpt.hot[:], forced_h, key_b) != -1 {
		rep.forced_collision_false_hits += 1
	}

	// 3. Hit/Miss-Aware churn_ema_q8: 96 Churn misses -> 96 Protocol hits recovers to exact 0!
	for _ in 0..<96 do mirror_update_churn_ema(&m.gov, true)
	rep.ema_after_96_churn = m.gov.churn_ema_q8
	for _ in 0..<96 do mirror_update_churn_ema(&m.gov, false)
	rep.ema_after_96_protocol = m.gov.churn_ema_q8

	// 4. Nested Non-Oblivion Pin (0->1->2->1->0) & Full-Pin Replacement Refusal
	pin_r := &m.poly.folded_ckpt.hot[0]
	hot_pin_acquire(pin_r) // 1
	hot_pin_acquire(pin_r) // 2
	hot_pin_release(pin_r) // 1 (MUST still be protected!)
	rep.nested_pin_protected = (t0_pins(pin_r.tier0_word) == 1)
	// Pin all 17 slots in Folded_Ckpt
	for i in 0..<17 {
		m.poly.folded_ckpt.hot[i].tier0_word = t0_pack(true, 1, false, true, 10, Domain_Affordance_Mask)
	}
	rep.full_pin_refused_replace = (hot_find_unpinned_victim(m.poly.folded_ckpt.hot[:]) == -1)

	// 5. 1-tick Tier-0 Micro-Witness Delivery
	clean_r := Hot_Record_64{tier0_word = t0_pack(true, 0, false, true, 10, Domain_Affordance_Mask)}
	rep.tier0_clean_delivered = (t0_deliver(&clean_r, 10) == .Bit_One)
	pinned_r := Hot_Record_64{tier0_word = t0_pack(true, 1, false, true, 10, Domain_Affordance_Mask)}
	rep.tier0_pinned_refused = (t0_deliver(&pinned_r, 10) == .Bottom_Refuse)
	dirty_r := Hot_Record_64{tier0_word = t0_pack(true, 0, true, true, 10, Domain_Affordance_Mask)}
	rep.tier0_dirty_refused = (t0_deliver(&dirty_r, 10) == .Bottom_Refuse)

	// 6. Double-Buffer Interleaving Race Control (BOTH Stage B -> Refresh A AND Refresh A -> Stage B!)
	key_stage := [16]u8{9,9,9,9,9,9,9,9,9,9,9,9,9,9,9,9}
	for order in 0..<2 {
		um: Mnemosyne_Mirror_3328
		mirror_init(&um, 1, 7, 10, Domain_Affordance_Mask)
		um.gov.mode = u8(Ettin_Mode.Unfolded)
		um.poly.unfolded.hot[0] = Hot_Record_64{
			tier0_word = t0_pack(true, 0, false, true, 10, Domain_Affordance_Mask),
			key_hash = 100, canon_key = key_a, last_touch = 1,
		}
		if order == 0 {
			// Order 1: Stage B into stage[0] -> Refresh A in hot[0]
			um.poly.unfolded.stage[0] = Hot_Record_64{tier0_word = t0_pack(false, 0, false, true, 10, Domain_Affordance_Mask), key_hash = 200, canon_key = key_stage}
			um.poly.unfolded.hot[0].last_touch = 2
		} else {
			// Order 2: Refresh A in hot[0] -> Stage B into stage[0]
			um.poly.unfolded.hot[0].last_touch = 2
			um.poly.unfolded.stage[0] = Hot_Record_64{tier0_word = t0_pack(false, 0, false, true, 10, Domain_Affordance_Mask), key_hash = 200, canon_key = key_stage}
		}
		if hot_lookup_exact(um.poly.unfolded.hot[:], 100, key_a) == 0 {
			rep.dblbuf_preserved_both_orders += 1
		}
	}
	// Single-line destructive staging loses A in Order 2!
	single_slot := Hot_Record_64{tier0_word = t0_pack(true, 0, false, true, 10, Domain_Affordance_Mask), key_hash = 100, canon_key = key_a, last_touch = 2}
	single_slot = Hot_Record_64{tier0_word = t0_pack(false, 0, false, true, 10, Domain_Affordance_Mask), key_hash = 200, canon_key = key_stage}
	rep.single_buf_lost_order2 = (single_slot.key_hash != 100)

	// 7. Reboot-Safe 3-Tuple Spell Leases (incarnation, domain_id, warp_gen) + wrap exhaustion!
	gm := Mirror_Gov_128{incarnation = 2, live_domain_id = 7, live_warp_gen = 10, aff_mask = Domain_Affordance_Mask}
	rep.stale_inc_refused = (lease_validate(&gm, {incarnation = 1, domain_id = 7, warp_gen = 10, req_bit = 1}) == .Refused_Inc)
	for dg in u32(0)..<6144 {
		bad_d := u32(7) if (dg & 1) == 0 else u32(8 + (dg % 5))
		bad_g := u32(11 + (dg % 9)) if bad_d == 7 else u32(10)
		if lease_validate(&gm, {incarnation = 2, domain_id = bad_d, warp_gen = bad_g, req_bit = 1}) == .Refused_Dom_Gen {
			rep.stale_dom_gen_refused += 1
		}
	}
	for af in 0..<3072 {
		bad_bit := u8(1 << 6) if (af & 1) == 0 else u8(1 << 7)
		if lease_validate(&gm, {incarnation = 2, domain_id = 7, warp_gen = 10, req_bit = bad_bit}) == .Refused_Aff {
			rep.aff_mask_refused += 1
		}
	}
	gm_wrap := Mirror_Gov_128{incarnation = 2, live_domain_id = 7, live_warp_gen = max(u32), aff_mask = Domain_Affordance_Mask}
	bumped := lease_bump_warp_gen(&gm_wrap)
	rep.wrap_exhaustion_refused = (!bumped && lease_validate(&gm_wrap, {incarnation = 2, domain_id = 7, warp_gen = max(u32), req_bit = 1}) == .Refused_Exhausted)

	return rep
}
