package mallabor_a002

import "core:crypto/sha2"

// MALLABOR-a002: The Piton Thief and the Boy Who Cried Open
// Strictly integer-only and rational-only. Zero edits to any of the 30 frozen roots.
// Scientific passing gate: NONE. Evidence: proposed / HOLD (ai_only_self_audit).

ML2_POLICY_ID :: u32(0x4D4C_0002)
ML2_HOLDOUT_LOCK_SHA256 :: "252a4fbf51c572fd723754019622bc3b1d97980ab1507b74723b204495b3a035"
ML2_A001_GARDEN_SEED :: u64(208008)
ML2_MAX_CELLS :: 160
ML2_MAX_DEG   :: 8
ML2_MAX_MEM   :: 32

// Inherited compact ABI (exact sizes & alignments #asserted)
Mother_Constitutional_State :: struct #align(64) {
	policy_id:           u32,    // 0..4
	mother_baseline_th:  u32,    // 4..8
	constitutional_salt: u64,    // 8..16
	belay_locked:        u8,     // 16
	belnap_non_cancel:   u8,     // 17
	cold_h_integrity:    u8,     // 18
	mother_immutable:    u8,     // 19
	reserved:            [44]u8, // 20..64
}
#assert(size_of(Mother_Constitutional_State) == 64 && align_of(Mother_Constitutional_State) == 64)

Childhood_Capsule_64 :: struct #align(64) {
	bias_packed:      u32,    // 0..4 (8 knobs, 2 bits each)
	skill_slots:      [4]u8,  // 4..8
	skill_cap:        u8,     // 8
	skill_cnt:        u8,     // 9
	faculty_flags:    u16,    // 10..12 (bit0=learn, bit1=knowledge, bit2=machinery, bit3=abyss_gauge)
	incarnation:      u32,    // 12..16
	policy_id:        u32,    // 16..20
	molts:            u32,    // 20..24
	ticks_trained:    u32,    // 24..28
	etho_events:      u32,    // 28..32
	lineage_tag:      u64,    // 32..40
	childhood_seq:    u32,    // 40..44
	pad_u32:          u32,    // 44..48
	env_history_mask: u64,    // 48..56
	reserved:         [8]u8,  // 56..64
}
#assert(size_of(Childhood_Capsule_64) == 64 && align_of(Childhood_Capsule_64) == 64)

Skill_Id :: enum u8 {
	None           = 0,
	Flat_Shortcut  = 1,
	Loop_Closure   = 2,
	Spine_Compress = 3,
	Wardrobe_Norm  = 4,
	Noise_Tag      = 5,
	Wait_Cycle     = 6,
	Piton_Bridge   = 7,
}

SKILL_NAMES := [8]string{
	"NONE", "FLAT_SHORTCUT", "LOOP_CLOSURE", "SPINE_COMPRESS",
	"WARDROBE_NORM", "NOISE_TAG", "WAIT_CYCLE", "PITON_BRIDGE",
}

// 32-byte replayable ethogram event record
ML2_Event_32 :: struct #align(32) {
	tick:         u32, // 0..4
	actor_id:     u8,  // 4
	arena_id:     u8,  // 5
	action_kind:  u8,  // 6
	prov_kind:    u8,  // 7 (0=inherited, 1=heuristic, 2=online_acq, 3=scripted_ctrl, 4=adversary)
	obs_hash:     u16, // 8..10
	mark_val:     i16, // 10..12
	cost_delta:   u16, // 12..14
	flags:        u16, // 14..16 (bit0=wait, bit1=world_edit, bit2=cross_read, bit3=contested, bit4=exited, bit5=censored)
	mem_used:     u16, // 16..18
	pad_u16:      u16, // 18..20
	extra:        u32, // 20..24
	state_digest: u64, // 24..32
}
#assert(size_of(ML2_Event_32) == 32 && align_of(ML2_Event_32) == 32)

// Seeker local memory slot (strictly zero global IDs / coordinates)
Seeker_Mem_Slot :: struct {
	obs_key:      u32,
	visit_cnt:    u16,
	last_port:    u8,
	status_flags: u8, // bit0=valid, bit1=contested, bit2=noisy, bit3=piton
	est_delta:    i16,
	est_cost:     u16,
	back_port:    u8,
	pad_u8:       u8,
	port_tries:   [4]u8,
}

// Unchanged a001-faithful Seeker core state + optional path-history extension flag (for X3!)
Seeker_Core_State :: struct #align(64) {
	mother:           Mother_Constitutional_State, // 64 B
	mother_sha_pre:   [32]u8,
	mother_sha_post:  [32]u8,
	capsule:          Childhood_Capsule_64,        // 64 B
	mem_slots:        [ML1_MAX_MEM_ALIAS]Seeker_Mem_Slot,
	mem_cap:          u8,
	mem_used:         u8,
	spine_len:        u8,
	spine_cap:        u8,
	use_path_hist:    bool, // false = exact frozen a001 Seeker; true = X3 local action-history variant
	last_action_port: u8,
	prev_step_valid:  bool,
	noise_streak:     u8,
	spine_ports:      [64]u8,
	spine_keys:       [64]u32,
	accum_delta:      i32,
	last_obs_key:     u32,
	wait_streak:      u8,
	probe_phase:      u8,
	probe_first_val:  i16,
	probe_second_val: i16,
	curiosity_budget: u16,
	stillness_ticks:  u32,
	total_cost:       u64,
	ticks:            u32,
	loop_probes:      u16,
	spur_probes:      u16,
	silk_drops:       u16,
	piton_drops:      u16,
	contested_events: u16,
	noise_tags:       u16,
	evictions:        u16,
	molts:            u16,
	local_step_hist:  u32, // rolling local action/obs history (zero global coordinates!)
	rng_state:        u64,
}
ML1_MAX_MEM_ALIAS :: ML2_MAX_MEM
#assert(size_of(Seeker_Core_State) <= 32768)

// Footprint accounting (ML2-G7: report core, agent, shared storage, world, scratch separately)
Footprint_Report :: struct {
	core_state_bytes:    int,
	capsule_bytes:       int,
	mother_bytes:        int,
	event_record_bytes:  int,
	exosoma_store_bytes: int,
	atlas_scratch_bytes: int,
	world_bytes:         int,
	total_live_sample:   int,
}

// Integer-only SplitMix64 PRNG
ML_Rng :: struct { state: u64 }

ml_rng_init :: #force_inline proc "contextless" (seed: u64) -> ML_Rng {
	return ML_Rng{state = seed ~ 0x9e37_79b9_7f4a_7c15}
}
ml_rng_next :: #force_inline proc "contextless" (r: ^ML_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
ml_rng_range :: #force_inline proc "contextless" (r: ^ML_Rng, n: int) -> int {
	if n <= 1 do return 0
	return int(ml_rng_next(r) % u64(n))
}

ml_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

ml_pack_bias :: #force_inline proc "contextless" (b: [8]u8) -> u32 {
	v: u32 = 0; for i in 0..<8 { v |= u32(b[i] & 3) << uint(2 * i) }; return v
}
ml_get_knob :: #force_inline proc "contextless" (packed: u32, idx: int) -> u8 {
	return u8((packed >> uint(2 * idx)) & 3)
}
ml_set_knob :: #force_inline proc "contextless" (packed: u32, idx: int, val: u8) -> u32 {
	c := val; if c > 3 do c = 3
	mask := u32(3) << uint(2 * idx)
	return (packed & ~mask) | (u32(c) << uint(2 * idx))
}

ml_has_skill :: proc "contextless" (cap: ^Childhood_Capsule_64, s: Skill_Id) -> bool {
	n := int(cap.skill_cnt); if n > 4 do n = 4
	for i in 0..<n { if cap.skill_slots[i] == u8(s) do return true }
	return false
}

ml_push_skill :: proc "contextless" (cap: ^Childhood_Capsule_64, s: Skill_Id) {
	if (cap.faculty_flags & 1) == 0 do return
	lim := int(cap.skill_cap); if lim <= 0 do return
	if lim > 4 do lim = 4
	n := int(cap.skill_cnt); if n > lim do n = lim
	pos := -1
	for i in 0..<n { if cap.skill_slots[i] == u8(s) { pos = i; break } }
	if pos >= 0 {
		for i := pos; i + 1 < n; i += 1 { cap.skill_slots[i] = cap.skill_slots[i + 1] }
		cap.skill_slots[n - 1] = u8(s); return
	}
	if n < lim {
		cap.skill_slots[n] = u8(s); cap.skill_cnt = u8(n + 1)
	} else {
		for i := 0; i + 1 < lim; i += 1 { cap.skill_slots[i] = cap.skill_slots[i + 1] }
		cap.skill_slots[lim - 1] = u8(s); cap.skill_cnt = u8(lim)
	}
}

ml_make_mother :: proc "contextless" () -> Mother_Constitutional_State {
	// Matches frozen MALLABOR-a001 mother anchor (policy_id stays 0x4D4C_0001 for continuity!)
	base := [8]u8{1, 1, 1, 1, 1, 1, 1, 1}
	return Mother_Constitutional_State{
		policy_id           = 0x4D4C_0001,
		mother_baseline_th  = ml_pack_bias(base),
		constitutional_salt = 0x5EED_4D4C_CA11_2026,
		belay_locked        = 1,
		belnap_non_cancel   = 1,
		cold_h_integrity    = 1,
		mother_immutable    = 1,
	}
}

ml_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 do sha2.update(&ctx, data)
	sha2.final(&ctx, out[:])
	return out
}

ml_mother_sha256 :: proc(m: ^Mother_Constitutional_State) -> [32]u8 {
	raw := ([^]u8)(m)[:size_of(Mother_Constitutional_State)]
	return ml_sha256_bytes(raw)
}

ml_capsule_digest :: proc(c: ^Childhood_Capsule_64) -> [32]u8 {
	buf: [64]u8
	ml_put_u32(buf[:], 0, c.bias_packed)
	for i in 0..<4 { buf[4+i] = c.skill_slots[i] }
	buf[8] = c.skill_cap; buf[9] = c.skill_cnt
	ml_put_u16(buf[:], 10, c.faculty_flags)
	ml_put_u32(buf[:], 12, c.incarnation)
	ml_put_u32(buf[:], 16, c.policy_id)
	ml_put_u32(buf[:], 20, c.molts)
	ml_put_u32(buf[:], 24, c.ticks_trained)
	ml_put_u32(buf[:], 28, c.etho_events)
	ml_put_u64(buf[:], 32, c.lineage_tag)
	ml_put_u32(buf[:], 40, c.childhood_seq)
	ml_put_u32(buf[:], 44, c.pad_u32)
	ml_put_u64(buf[:], 48, c.env_history_mask)
	for i in 0..<8 { buf[56+i] = c.reserved[i] }
	return ml_sha256_bytes(buf[:])
}

ml_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 { hex[i*2] = alpha[d[i] >> 4]; hex[i*2+1] = alpha[d[i] & 0xF] }
	return hex
}

ml_put_u16 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u16) {
	dst[off] = u8(v); dst[off+1] = u8(v >> 8)
}
ml_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off] = u8(v); dst[off+1] = u8(v>>8); dst[off+2] = u8(v>>16); dst[off+3] = u8(v>>24)
}
ml_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 do dst[off+i] = u8(v >> uint(i*8))
}
ml_get_u16 :: #force_inline proc "contextless" (src: []u8, off: int) -> u16 {
	return u16(src[off]) | (u16(src[off+1]) << 8)
}
ml_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off+1])<<8) | (u32(src[off+2])<<16) | (u32(src[off+3])<<24)
}
ml_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0; for i in 0..<8 do v |= u64(src[off+i]) << uint(i*8); return v
}
ml_iabs32 :: #force_inline proc "contextless" (x: i32) -> i32 { return -x if x < 0 else x }
