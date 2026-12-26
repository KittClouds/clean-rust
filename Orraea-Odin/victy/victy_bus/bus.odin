package victy_bus

import "core:crypto/sha2"

VICTY_POLICY_ID :: u32(0x4D4C_0001) // Matches frozen Fang_of_Victory Mother anchor (0x4D4C_0001)!
VICTY_MAX_DEG   :: 8
VICTY_MAX_MEM   :: 32

VICTY_MASK_W0_SPINE  :: u16(1 << 0)
VICTY_MASK_W1_BROOD  :: u16(1 << 1)
VICTY_MASK_W2_JESTER :: u16(1 << 2)
VICTY_MASK_W3_CHILD  :: u16(1 << 3)
VICTY_MASK_W4_WARPER :: u16(1 << 4)
VICTY_MASK_DEFAULT   :: VICTY_MASK_W0_SPINE | VICTY_MASK_W1_BROOD | VICTY_MASK_W2_JESTER | VICTY_MASK_W3_CHILD

Victy_Tile_Id :: enum u8 {
	Backplane = 255,
	W0_Spine  = 0,
	W1_Brood  = 1,
	W2_Jester = 2,
	W3_Child  = 3,
	W4_Warper = 4,
}

Victy_Skill_Id :: enum u8 {
	None           = 0,
	Flat_Shortcut  = 1,
	Loop_Closure   = 2,
	Spine_Compress = 3,
	Wardrobe_Norm  = 4,
	Noise_Tag      = 5,
	Wait_Cycle     = 6,
	Piton_Bridge   = 7,
}

Victy_Action :: enum u8 {
	Move       = 0,
	Stillness  = 2,
	Silk_Mark  = 5,
	Piton_Drop = 6,
	Exit       = 9,
}

Victy_Obs :: struct {
	obs_tag:      u16,
	n_ports:      u8,
	adm_mask:     u8,
	last_cost:    u16,
	last_delta:   i16,
	is_exit:      bool,
	has_silk:     u8,
	has_piton:    bool,
	rev_blocked:  bool,
	use_tags:     bool,
	port_costs:   [VICTY_MAX_DEG]u16,
	port_silk:    [VICTY_MAX_DEG]u8,
	port_piton:   [VICTY_MAX_DEG]bool,
	port_pit_own: [VICTY_MAX_DEG]i8,
	port_obs:     [VICTY_MAX_DEG]u16,
	actor_id:     u8,
}

Victy_Cmd :: struct {
	kind: Victy_Action,
	port: u8,
}

Mother_Constitutional_State :: struct #align(64) {
	policy_id:           u32,
	mother_baseline_th:  u32,
	constitutional_salt: u64,
	belay_locked:        u8,
	belnap_non_cancel:   u8,
	cold_h_integrity:    u8,
	mother_immutable:    u8,
	reserved:            [44]u8,
}
#assert(size_of(Mother_Constitutional_State) == 64 && align_of(Mother_Constitutional_State) == 64)

Childhood_Capsule_64 :: struct #align(64) {
	bias_packed:      u32,
	skill_slots:      [4]u8,
	skill_cap:        u8,
	skill_cnt:        u8,
	faculty_flags:    u16,
	incarnation:      u32,
	policy_id:        u32,
	molts:            u32,
	ticks_trained:    u32,
	etho_events:      u32,
	lineage_tag:      u64,
	childhood_seq:    u32,
	pad_u32:          u32,
	env_history_mask: u64,
	reserved:         [8]u8,
}
#assert(size_of(Childhood_Capsule_64) == 64 && align_of(Childhood_Capsule_64) == 64)

Omega_Seam_Frame_64 :: struct #align(64) {
	tick:        u32,
	warp_gen:    u32,
	obs_key:     u32,
	signal_word: u32, // b0..7=contrad(socket|echo), b8..15=mem_used, b16..23=wait_streak, b24..31=rev_blocked
	mask_bits:   u16,
	obs_tag:     u16,
	ledger_cost: u32,
	last_cost:   u16,
	last_delta:  i16,
	flags:       u32,
	payload:     [32]u8,
}
#assert(size_of(Omega_Seam_Frame_64) == 64 && align_of(Omega_Seam_Frame_64) == 64)

Omega_Tile_Proposal_64 :: struct #align(64) {
	src_tile_id:   u8,
	action_kind:   u8,
	port:          u8,
	skill_push:    u8,
	flags:         u32,
	warp_gen:      u32,
	cost_billed:   u32,
	bias_packed:   u32,
	faculty_flags: u16,
	skill_cnt:     u8,
	molt_slot:     i8,
	skill_slots:   [4]u8,
	obs_key_out:   u32,
	payload:       [32]u8,
}
#assert(size_of(Omega_Tile_Proposal_64) == 64 && align_of(Omega_Tile_Proposal_64) == 64)

VICTY_PROP_HAS_CMD      :: u32(1 << 0)
VICTY_PROP_HAS_BIAS     :: u32(1 << 1)
VICTY_PROP_HAS_SKILL    :: u32(1 << 2)
VICTY_PROP_INC_MOLT     :: u32(1 << 3)
VICTY_PROP_SEED_ALERT   :: u32(1 << 4)
VICTY_PROP_HAS_CAPS     :: u32(1 << 5)
VICTY_PROP_CONTRAD_ECHO :: u32(1 << 6)

Victy_Rng :: struct { state: u64 }

victy_rng_next :: #force_inline proc "contextless" (r: ^Victy_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
victy_rng_range :: #force_inline proc "contextless" (r: ^Victy_Rng, n: int) -> int {
	if n <= 1 { return 0 }
	return int(victy_rng_next(r) % u64(n))
}
victy_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
victy_iabs32 :: #force_inline proc "contextless" (x: i32) -> i32 { return -x if x < 0 else x }
victy_get_knob :: #force_inline proc "contextless" (packed: u32, idx: int) -> u8 {
	return u8((packed >> uint(2 * idx)) & 3)
}
victy_has_skill_raw :: proc "contextless" (slots: [4]u8, cnt: u8, s: Victy_Skill_Id) -> bool {
	n := int(cnt); if n > 4 { n = 4 }
	for i in 0 ..< n { if slots[i] == u8(s) { return true } }
	return false
}
victy_put_u16 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u16) {
	dst[off] = u8(v); dst[off + 1] = u8(v >> 8)
}
victy_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off] = u8(v); dst[off + 1] = u8(v >> 8); dst[off + 2] = u8(v >> 16); dst[off + 3] = u8(v >> 24)
}
victy_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0 ..< 8 { dst[off + i] = u8(v >> uint(i * 8)) }
}
victy_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off + 1]) << 8) | (u32(src[off + 2]) << 16) | (u32(src[off + 3]) << 24)
}
victy_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0 ..< 8 { v |= u64(src[off + i]) << uint(i * 8) }
	return v
}
victy_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}
victy_mother_sha256 :: proc(m: ^Mother_Constitutional_State) -> [32]u8 {
	raw := ([^]u8)(m)[:size_of(Mother_Constitutional_State)]
	return victy_sha256_bytes(raw)
}
victy_capsule_digest :: proc(c: ^Childhood_Capsule_64) -> [32]u8 {
	buf: [64]u8
	victy_put_u32(buf[:], 0, c.bias_packed)
	for i in 0 ..< 4 { buf[4 + i] = c.skill_slots[i] }
	buf[8] = c.skill_cap; buf[9] = c.skill_cnt
	victy_put_u16(buf[:], 10, c.faculty_flags)
	victy_put_u32(buf[:], 12, c.incarnation)
	victy_put_u32(buf[:], 16, c.policy_id)
	victy_put_u32(buf[:], 20, c.molts)
	victy_put_u32(buf[:], 24, c.ticks_trained)
	victy_put_u32(buf[:], 28, c.etho_events)
	victy_put_u64(buf[:], 32, c.lineage_tag)
	victy_put_u32(buf[:], 40, c.childhood_seq)
	victy_put_u32(buf[:], 44, c.pad_u32)
	victy_put_u64(buf[:], 48, c.env_history_mask)
	for i in 0 ..< 8 { buf[56 + i] = c.reserved[i] }
	return victy_sha256_bytes(buf[:])
}
victy_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0 ..< 32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}
