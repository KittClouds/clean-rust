package phase_warper_tile

// Standalone 3,328 B Mirror, Tier-0 Micro-Witness, Pin-Drain Fail-Closed & Reboot-Safe Spell Leases!
// Mirrors Seeker's phase-warper/src/pw_mirror.odin exact byte layout without modifying it.

PWT_TOMB_CAP :: 64
PWT_HINT_CAP :: 64

Ettin_Mode :: enum u8 { Dormant = 0, Folded = 1, Unfolded = 2 }

Hot_Record_64 :: struct #align(64) {
	tier0_word:    u64,
	key_hash:      u64,
	canon_key:     [16]u8,
	answer_vec:    [4]i32,
	hits:          u32,
	last_touch:    u32,
	score:         i32,
	lease_dom_gen: u32,
}
#assert(size_of(Hot_Record_64) == 64 && align_of(Hot_Record_64) == 64)

Tombstone_16 :: struct { key_hash: u64, decay_until: u32, hits: u16, active: u8, pad: u8 }
Prefix_Hint_16 :: struct { key_hash: u64, tag: u32, score: i16, active: u8, pad: u8 }
#assert(size_of(Tombstone_16) == 16 && size_of(Prefix_Hint_16) == 16)

Mirror_Gov_128 :: struct {
	fiber:           Clock_Fiber_32,
	incarnation:     u64,
	live_domain_id:  u32,
	live_warp_gen:   u32,
	actual_base_seq: u64,
	actual_curr_seq: u64,
	churn_ema_q8:    u16,
	mode:            u8,
	aff_mask:        u8,
	hyst_streak:     u8,
	cand_mode:       u8,
	miss_streak:     u8,
	gen_exhausted:   u8,
	hot_count:       u16,
	tomb_count:      u16,
	hint_count:      u16,
	lease_revokes:   u16,
	reserved:        [48]u8,
}
#assert(size_of(Mirror_Gov_128) == 128)

Poly_Zone_1152 :: struct #raw_union {
	unfolded:    struct { hot: [16]Hot_Record_64, stage: [2]Hot_Record_64 },
	folded_ckpt: struct { hot: [17]Hot_Record_64, ckpt: Hot_Record_64 },
	folded_raw:  struct { hot: [18]Hot_Record_64 },
}
#assert(size_of(Poly_Zone_1152) == 1152)

Mirror_3328 :: struct #align(64) {
	poly:  Poly_Zone_1152,
	tombs: [PWT_TOMB_CAP]Tombstone_16,
	hints: [PWT_HINT_CAP]Prefix_Hint_16,
	gov:   Mirror_Gov_128,
}
#assert(size_of(Mirror_3328) == 3328 && align_of(Mirror_3328) == 64)

Spell_Lease :: struct {
	incarnation: u64,
	domain_id:   u32,
	warp_gen:    u32,
	req_bit:     u8,
}

Lease_Status :: enum u8 { Valid = 0, Refused_Inc = 1, Refused_Dom_Gen = 2, Refused_Aff = 3, Refused_Exhausted = 4 }

pwt_t0_pack :: #force_inline proc "contextless" (pol: bool, pins: u16, dirty, active: bool, epoch: u32, aff: u8) -> u64 {
	w: u64 = 0
	if pol { w |= 1 }
	w |= u64(pins & 0x7FFF) << 1
	if dirty { w |= u64(1) << 16 }
	if active { w |= u64(1) << 17 }
	w |= u64(epoch) << 24
	w |= u64(aff) << 56
	return w
}

pwt_t0_pins :: #force_inline proc "contextless" (w: u64) -> u16 { return u16((w >> 1) & 0x7FFF) }
pwt_t0_active :: #force_inline proc "contextless" (w: u64) -> bool { return ((w >> 17) & 1) != 0 }

pwt_mirror_init :: proc "contextless" (m: ^Mirror_3328, inc: u64, dom: u32, gen: u32, aff: u8) {
	m^ = {}
	m.gov.incarnation = inc
	m.gov.live_domain_id = dom
	m.gov.live_warp_gen = gen
	m.gov.aff_mask = aff
	m.gov.mode = u8(Ettin_Mode.Folded)
}

pwt_find_unpinned_victim :: proc "contextless" (slots: []Hot_Record_64) -> int {
	for i in 0 ..< len(slots) { if !pwt_t0_active(slots[i].tier0_word) { return i } }
	best := -1; bt: u32 = max(u32)
	for i in 0 ..< len(slots) {
		if pwt_t0_pins(slots[i].tier0_word) > 0 { continue }
		if slots[i].last_touch < bt { bt = slots[i].last_touch; best = i }
	}
	return best
}

pwt_lease_validate :: #force_inline proc "contextless" (gov: ^Mirror_Gov_128, l: Spell_Lease) -> Lease_Status {
	if gov.gen_exhausted != 0 { return .Refused_Exhausted }
	if l.incarnation != gov.incarnation { return .Refused_Inc }
	if l.domain_id != gov.live_domain_id || l.warp_gen != gov.live_warp_gen { return .Refused_Dom_Gen }
	if (gov.aff_mask & l.req_bit) != l.req_bit { return .Refused_Aff }
	return .Valid
}

pwt_lease_bump_warp_gen :: proc "contextless" (gov: ^Mirror_Gov_128) -> bool {
	if gov.gen_exhausted != 0 || gov.live_warp_gen == max(u32) {
		gov.gen_exhausted = 1
		return false
	}
	gov.live_warp_gen += 1
	gov.lease_revokes += 1
	return true
}
