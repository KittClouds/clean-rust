package uni_bus

import "core:crypto/sha2"

UNI_POLICY_ID :: u32(0x4D4C_0001) // Exact Seeker policy identity preserved (pure Omega lineage!)
UNI_MAX_DEG   :: 8
UNI_MAX_MEM   :: 32

UNI_MASK_W0_SPINE  :: u16(1 << 0)
UNI_MASK_W1_BROOD  :: u16(1 << 1)
UNI_MASK_W2_JESTER :: u16(1 << 2)
UNI_MASK_W3_CHILD  :: u16(1 << 3)
UNI_MASK_W4_WARPER :: u16(1 << 4) // Optional plug-in slot reserved for future Phase Warper lift
UNI_MASK_DEFAULT   :: UNI_MASK_W0_SPINE | UNI_MASK_W1_BROOD | UNI_MASK_W2_JESTER | UNI_MASK_W3_CHILD

Uni_Tile_Id :: enum u8 {
	Backplane = 255,
	W0_Spine  = 0,
	W1_Brood  = 1,
	W2_Jester = 2,
	W3_Child  = 3,
	W4_Warper = 4,
}

Uni_Action :: enum u8 {
	Move_Port  = 0,
	Backtrack  = 1,
	Wait_Still = 2,
	Spur_Probe = 3,
	Loop_Probe = 4,
	Drop_Silk  = 5,
	Drop_Piton = 6,
	Enter_Exit = 7,
}

Uni_Skill_Id :: enum u8 {
	None           = 0,
	Flat_Shortcut  = 1,
	Loop_Closure   = 2,
	Spine_Compress = 3,
	Wardrobe_Norm  = 4,
	Noise_Tag      = 5,
	Wait_Cycle     = 6,
	Piton_Bridge   = 7,
}

Uni_Cmd :: struct {
	kind: Uni_Action,
	port: u8,
}

// Opaque Embodiment Socket observation (strict Wall: zero coordinates/geom/frame/node_id)
Uni_Obs :: struct {
	obs_tag:         u16,
	n_ports:         u8,
	admissible_mask: u8,
	last_step_cost:  u16,
	last_delta_tag:  i16,
	is_exit_here:    bool,
	is_exit_open:    bool,
	is_unrewarded:   bool,
	has_silk_mark:   u8,
	has_piton:       bool,
	other_actor_cnt: u8,
	corridor_vib:    u8,
	port_costs:      [UNI_MAX_DEG]u16,
	port_silk:       [UNI_MAX_DEG]u8,
	port_piton:      [UNI_MAX_DEG]bool,
	port_obs_hint:   [UNI_MAX_DEG]u16,
	env_tick_phase:  u8,
	rev_blocked:     bool,
}

// Immutable Constitutional Backplane (NOT a tile! Verified pre/post via SHA-256)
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

// Inheritable 64 B Childhood Capsule (owned by Tile Omega-3)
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

// Phase-1 immutable broadcast bus frame (exact 64 B, #align(64))
Omega_Seam_Frame_64 :: struct #align(64) {
	tick:            u32,
	warp_gen:        u32,
	obs_key:         u32,
	signal_word:     u32, // packed proprioceptive signals: s0=contrad, s1=mem, s2=yield, s3=rev_blocked
	mask_bits:       u16, // active tile_authority_mask
	obs_tag:         u16,
	ledger_cost:     u32,
	last_cost:       u16,
	last_delta:      i16,
	flags:           u32, // b0=exit_here, b1=exit_open, b2=unrewarded, b3=piton, b4=last_contested
	payload:         [32]u8,
}
#assert(size_of(Omega_Seam_Frame_64) == 64 && align_of(Omega_Seam_Frame_64) == 64)

// Phase-2 tile proposal packet (exact 64 B, #align(64))
Omega_Tile_Proposal_64 :: struct #align(64) {
	src_tile_id:   u8,
	action_kind:   u8,
	port:          u8,
	skill_push:    u8,   // 0=none, else Uni_Skill_Id
	flags:         u32,  // b0=has_cmd, b1=has_bias, b2=has_skill, b3=inc_molt, b4=reset_curiosity, b5=has_seed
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

UNI_PROP_HAS_CMD    :: u32(1 << 0)
UNI_PROP_HAS_BIAS   :: u32(1 << 1)
UNI_PROP_HAS_SKILL  :: u32(1 << 2)
UNI_PROP_INC_MOLT   :: u32(1 << 3)
UNI_PROP_SEED_ALERT :: u32(1 << 4)
UNI_PROP_HAS_CAPS   :: u32(1 << 5)

Uni_Rng :: struct { state: u64 }

uni_rng_init :: #force_inline proc "contextless" (seed: u64) -> Uni_Rng {
	return Uni_Rng{state = seed ~ 0x9e37_79b9_7f4a_7c15}
}
uni_rng_next :: #force_inline proc "contextless" (r: ^Uni_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
uni_rng_range :: #force_inline proc "contextless" (r: ^Uni_Rng, n: int) -> int {
	if n <= 1 { return 0 }
	return int(uni_rng_next(r) % u64(n))
}
uni_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
uni_iabs32 :: #force_inline proc "contextless" (x: i32) -> i32 { return -x if x < 0 else x }

uni_pack_bias :: #force_inline proc "contextless" (b: [8]u8) -> u32 {
	v: u32 = 0
	for i in 0 ..< 8 { v |= u32(b[i] & 3) << uint(2 * i) }
	return v
}
uni_get_knob :: #force_inline proc "contextless" (packed: u32, idx: int) -> u8 {
	return u8((packed >> uint(2 * idx)) & 3)
}
uni_set_knob :: #force_inline proc "contextless" (packed: u32, idx: int, val: u8) -> u32 {
	c := val
	if c > 3 { c = 3 }
	mask := u32(3) << uint(2 * idx)
	return (packed & ~mask) | (u32(c) << uint(2 * idx))
}
uni_has_skill_raw :: proc "contextless" (slots: [4]u8, cnt: u8, s: Uni_Skill_Id) -> bool {
	n := int(cnt)
	if n > 4 { n = 4 }
	for i in 0 ..< n {
		if slots[i] == u8(s) { return true }
	}
	return false
}

uni_put_u16 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u16) {
	dst[off] = u8(v); dst[off + 1] = u8(v >> 8)
}
uni_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off] = u8(v); dst[off + 1] = u8(v >> 8); dst[off + 2] = u8(v >> 16); dst[off + 3] = u8(v >> 24)
}
uni_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0 ..< 8 { dst[off + i] = u8(v >> uint(i * 8)) }
}
uni_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off + 1]) << 8) | (u32(src[off + 2]) << 16) | (u32(src[off + 3]) << 24)
}
uni_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0 ..< 8 { v |= u64(src[off + i]) << uint(i * 8) }
	return v
}

uni_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

uni_mother_sha256 :: proc(m: ^Mother_Constitutional_State) -> [32]u8 {
	raw := ([^]u8)(m)[:size_of(Mother_Constitutional_State)]
	return uni_sha256_bytes(raw)
}

uni_make_mother :: proc "contextless" () -> Mother_Constitutional_State {
	base := [8]u8{1, 1, 1, 1, 1, 1, 1, 1}
	return Mother_Constitutional_State{
		policy_id           = UNI_POLICY_ID,
		mother_baseline_th  = uni_pack_bias(base),
		constitutional_salt = 0x5EED_4D4C_CA11_2026,
		belay_locked        = 1,
		belnap_non_cancel   = 1,
		cold_h_integrity    = 1,
		mother_immutable    = 1,
	}
}

uni_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0 ..< 32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}
