package jesternomics_a002

// ── Project ÆON · JESTERNOMICS-a002 (`The Perfected Court & The Foreign Kingdom`) ──
// Zero floats anywhere. Zero specialist bright-Ocelli imports.
// Zero edits to any of the 25 frozen predecessor roots.

JN2_POLICY_ID :: u32(0xAE02_0001)

Shock_Echo_State_32 :: struct #align(32) {
	last_cleared_tick: [4]u32, // 16 B
	last_det_tick:     u32,    //  4 B
	last_det_dep:      u16,    //  2 B
	last_det_slot:     i8,     //  1 B
	horizon_ticks:     u8,     //  1 B
	osc_score:         [4]u8,  //  4 B
	flags:             u8,     //  1 B
	pad:               [3]u8,  //  3 B
}
#assert(size_of(Shock_Echo_State_32) == 32 && align_of(Shock_Echo_State_32) == 32)

Warper_Guard_Desc_32 :: struct #align(32) {
	digest_64:        u64, //  8 B
	ops_billed:       u32, //  4 B
	guard_id:         u16, //  2 B
	popcnt_bits:      u16, //  2 B
	hom_verified:     u8,  //  1 B
	transform_kind:   u8,  //  1 B (0=AND_MASK, 1=OR_MASK_REFUSED)
	recover_verified: u8,  //  1 B
	flags:            u8,  //  1 B
	pad:              [12]u8,
}
#assert(size_of(Warper_Guard_Desc_32) == 32 && align_of(Warper_Guard_Desc_32) == 32)

Eighth_Chair_State_256 :: struct #align(64) {
	roster_wins:     [28]u16, // 56 B
	roster_tries:    [28]u16, // 56 B
	role_wins:       [7]u16,  // 14 B
	role_tries:      [7]u16,  // 14 B
	role_comp:       [7]u16,  // 14 B
	sentinel_cursor: u16,     //  2 B
	sentinel_audits: u32,     //  4 B
	total_tasks:     u32,     //  4 B
	active_mask:     u8,      //  1 B
	flags:           u8,      //  1 B
	pad:             [90]u8,  // 90 B -> 256 B total
}
#assert(size_of(Eighth_Chair_State_256) <= 256 && size_of(Eighth_Chair_State_256) == 256 && align_of(Eighth_Chair_State_256) == 64)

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

Jester_A002_Core :: struct #align(64) {
	incarnation: u32,
	policy_id:   u32,
	pad0:        [56]u8,
	shock:       Shock_Echo_State_32,
	warper:      Warper_Guard_Desc_32,
	chair:       Eighth_Chair_State_256,
	seed:        Question_Seed_16,
	pad1:        [48]u8,
}
#assert(size_of(Jester_A002_Core) <= 32768 && align_of(Jester_A002_Core) == 64)
#assert(size_of(Jester_A002_Core) == 448)

jn2_mix64 :: #force_inline proc "contextless" (x_in: u64) -> u64 {
	x := x_in + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	return x ~ (x >> 31)
}

jn2_rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x = x ~ (x >> 12)
	x = x ~ (x << 25)
	x = x ~ (x >> 27)
	s^ = x
	return x * 2685821657736338717
}

jn2_rng_range :: #force_inline proc "contextless" (s: ^u64, n: int) -> int {
	if n <= 1 do return 0
	return int(jn2_rng_next(s) % u64(n))
}

jn2_popcnt7 :: #force_inline proc "contextless" (m: int) -> int {
	c := 0; x := m
	for x != 0 { x &= x - 1; c += 1 }
	return c
}

jn2_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off] = u8(v); dst[off+1] = u8(v>>8); dst[off+2] = u8(v>>16); dst[off+3] = u8(v>>24)
}
jn2_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 do dst[off+i] = u8(v >> uint(i*8))
}
jn2_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off+1])<<8) | (u32(src[off+2])<<16) | (u32(src[off+3])<<24)
}
jn2_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0..<8 do v |= u64(src[off+i]) << uint(i*8)
	return v
}
