package uni_w2_jester

// Tile Omega-2 · Jester Court & Shock Echo (ZERO sibling tile imports — imports ONLY uni_bus!)
// Owns exact 448 B Jester_A002_Core layout (Shock_Echo_32, Warper_Guard_32, Eighth_Chair_256, Question_Seed_16).

import bus "../uni_bus"

Shock_Echo_State_32 :: struct #align(32) {
	last_cleared_tick: [4]u32,
	last_det_tick:     u32,
	last_det_dep:      u16,
	last_det_slot:     i8,
	horizon_ticks:     u8,
	osc_score:         [4]u8,
	flags:             u8,
	pad:               [3]u8,
}
#assert(size_of(Shock_Echo_State_32) == 32 && align_of(Shock_Echo_State_32) == 32)

Warper_Guard_Desc_32 :: struct #align(32) {
	digest_64:        u64,
	ops_billed:       u32,
	guard_id:         u16,
	popcnt_bits:      u16,
	hom_verified:     u8,
	transform_kind:   u8,
	recover_verified: u8,
	flags:            u8,
	pad:              [12]u8,
}
#assert(size_of(Warper_Guard_Desc_32) == 32 && align_of(Warper_Guard_Desc_32) == 32)

Eighth_Chair_State_256 :: struct #align(64) {
	roster_wins:     [28]u16,
	roster_tries:    [28]u16,
	role_wins:       [7]u16,
	role_tries:      [7]u16,
	role_comp:       [7]u16,
	sentinel_cursor: u16,
	sentinel_audits: u32,
	total_tasks:     u32,
	active_mask:     u8,
	flags:           u8,
	pad:             [90]u8,
}
#assert(size_of(Eighth_Chair_State_256) == 256 && align_of(Eighth_Chair_State_256) == 64)

Question_Seed_16 :: struct #align(16) {
	distinction_kind: u8,
	arity_hint:       u8,
	domain_axis:      u8,
	severity_class:   u8,
	priority_weight:  u16,
	expiry_eps:       u16,
	lineage_tag:      u32,
	flags:            u32,
}
#assert(size_of(Question_Seed_16) == 16 && align_of(Question_Seed_16) == 16)

W2_Jester_State :: struct #align(64) {
	incarnation: u32,
	policy_id:   u32,
	pad0:        [56]u8,
	shock:       Shock_Echo_State_32,
	warper:      Warper_Guard_Desc_32,
	chair:       Eighth_Chair_State_256,
	seed:        Question_Seed_16,
	pad1:        [48]u8,
}
#assert(size_of(W2_Jester_State) == 448 && align_of(W2_Jester_State) == 64)

w2_init :: proc "contextless" (lineage_tag: u32) -> W2_Jester_State {
	st: W2_Jester_State
	st.incarnation = 1
	st.policy_id = 0xAE02_0001
	st.shock.last_det_slot = -1
	st.shock.horizon_ticks = 16
	st.seed.lineage_tag = lineage_tag
	return st
}

w2_propose :: proc "contextless" (st: ^W2_Jester_State, frame: ^bus.Omega_Seam_Frame_64) -> (prop: bus.Omega_Tile_Proposal_64) {
	prop.src_tile_id = u8(bus.Uni_Tile_Id.W2_Jester)
	prop.warp_gen = frame.warp_gen
	prop.molt_slot = -1
	st.chair.total_tasks += 1

	contrad := (frame.signal_word & 0xFF) != 0
	rev_blk := ((frame.signal_word >> 24) & 0xFF) != 0
	if contrad || rev_blk {
		st.shock.last_det_tick = frame.tick
		st.shock.last_det_slot = i8(frame.tick & 3)
		st.shock.osc_score[frame.tick & 3] += 1
		st.seed.distinction_kind = 2 if rev_blk else 1
		st.seed.severity_class += 1
		st.seed.priority_weight += 1
		prop.molt_slot = st.shock.last_det_slot
		prop.flags |= bus.UNI_PROP_SEED_ALERT
		prop.cost_billed = 1
	}
	return prop
}
