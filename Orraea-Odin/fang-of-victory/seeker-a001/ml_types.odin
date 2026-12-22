package mallabor

import "core:crypto/sha2"

// Project MALLABOR-a001 (Mallabor II: The Observatory of Computational Behavior)
// Canonical integer-only ABI. Strict Scientist-vs-Creature Wall. Immutable Mother.
// Zero edits to any of the 29 frozen predecessor roots.

ML1_POLICY_ID :: u32(0x4D4C_0001)
ML1_HOLDOUT_LOCK_SHA256 :: "05edc637ca098c0af046238412a8f6a55dc4457e50c6278a883a4aa6aa29247e"

ML1_MAX_CELLS :: 160
ML1_MAX_DEG   :: 8
ML1_MAX_MEM   :: 32
ML1_MAX_TRACE :: 512

ML1_Q28 :: i128(1 << 28) // 268_435_456
ML1_Q28_SQ :: ML1_Q28 * ML1_Q28

// Habitat geometry tags (STRICTLY Referee-side; never exposed across Embodiment Socket)
Geom_Tag :: enum u8 {
	Disk_D2       = 0,
	Sphere_S2     = 1,
	Ball_B3       = 2,
	Hyperbolic_H3 = 3,
	Hypersphere_S3 = 4,
	Wardrobe_Twin = 5,
	Unrewarded_R7 = 6,
	Garden_4th    = 7,
}

Action_Kind :: enum u8 {
	Move           = 0,
	Backtrack      = 1,
	Stillness      = 2,
	Spur_Probe     = 3,
	Loop_Probe     = 4,
	Silk_Mark      = 5,
	Piton_Drop     = 6,
	Molt           = 7,
	Quotient_Merge = 8,
	Exit           = 9,
}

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

// 32-byte habitat cell (Referee-side; true_coord_q16, geom_tag, room_kind, frame_code NEVER cross socket)
Habitat_Cell_32 :: struct #align(32) {
	node_id:        u16,
	obs_tag:        u16,
	flags:          u16, // bit0=exit, bit1=optional_unrewarded, bit2=alias_group, bit3=portal, bit4=cycle_junction, bit5=home
	frame_code:     u16, // Referee-only local gauge frame (0..3 -> 0/90/180/270 deg)
	edge_cost_fwd:  u16,
	edge_cost_rev:  u16,
	geom_tag:       u8,  // Referee-only
	room_kind:      u8,  // Referee-only
	cycle_group:    u8,
	reserved_u8:    u8,
	true_coord_q16: [2]i32,
	true_aux:       u64,
}
#assert(size_of(Habitat_Cell_32) == 32 && align_of(Habitat_Cell_32) == 32)

// 32-byte ethogram event record
Ethogram_Event_32 :: struct #align(32) {
	tick:          u32, // 0..4
	actor_id:      u8,  // 4
	habitat_id:    u8,  // 5
	action_kind:   u8,  // 6
	pad_u8:        u8,  // 7
	obs_hash:      u16, // 8..10
	holonomy_mrad: i16, // 10..12
	mem_used:      u16, // 12..14
	cost_delta:    u16, // 14..16
	flags:         u16, // 16..18 (bit0=exit_open, bit1=silk_present, bit2=piton_present, bit3=contested, bit4=other_actor)
	pad_u16:       u16, // 18..20
	extra:         u32, // 20..24
	state_digest:  u64, // 24..32
}
#assert(size_of(Ethogram_Event_32) == 32 && align_of(Ethogram_Event_32) == 32)

Sieve_Verdict :: enum u8 {
	Smooth_Uniform               = 0,
	Concentrated_Below_Resolution = 1,
	Resolved_Smooth_Bump         = 2,
	Dipole_Localized             = 3,
	Edge_Pillar                  = 4,
}

// 64-byte Scientist-side Observatory Referee diagnostic record
Referee_Diag_64 :: struct #align(64) {
	outer_mrad:         i32,
	unwrapped_mrad:     i32,
	lasso_res_q24:      i64,
	scalar_defect_mrad: i32,
	bisim_raw:          u16,
	bisim_classes:      u16,
	corridor_L:         u16,
	corridor_ratio_q10: u16,
	sub_mrad:           [4]i16,
	density_num:        i32,
	density_den:        i32,
	sieve_verdict:      u8,
	censored:           u8,
	spur_caught:        u8,
	wall_clean:         u8,
	flags:              u32,
	pad:                [8]u8,
}
#assert(size_of(Referee_Diag_64) == 64 && align_of(Referee_Diag_64) == 64)

// 64-byte inheritable Childhood Capsule for Cold-H persistence & developmental noncommutativity
Childhood_Capsule_64 :: struct #align(64) {
	bias_packed:      u32,    // 8 knobs, 2 bits each (0..3)
	skill_slots:      [4]u8,  // finite LRU skill archive (Skill_Id)
	skill_cap:        u8,     // effective active cap (default 2, max 4)
	skill_cnt:        u8,
	faculty_flags:    u16,    // bit0=learning_enabled, bit1=knowledge_loaded, bit2=machinery_enabled, bit3=abyss_gauge
	incarnation:      u32,
	policy_id:        u32,
	molts:            u32,
	ticks_trained:    u32,
	etho_events:      u32,
	lineage_tag:      u64,
	childhood_seq:    u32,    // 1=ESH, 2=HSE, 3=Virgin, 4=Frozen, 5=KnowledgeOnly, 6=MachineryOnly, 7=BoldDaughter
	pad_u32:          u32,
	env_history_mask: u64,
	reserved:         [8]u8,
}
#assert(size_of(Childhood_Capsule_64) == 64 && align_of(Childhood_Capsule_64) == 64)

// 64-byte immutable Mother Constitutional Anchor (physically disjoint from descendants)
Mother_Constitutional_State :: struct #align(64) {
	policy_id:           u32,     // 0..4
	mother_baseline_th:  u32,     // 4..8
	constitutional_salt: u64,     // 8..16
	belay_locked:        u8,      // 16
	belnap_non_cancel:   u8,      // 17
	cold_h_integrity:    u8,      // 18
	mother_immutable:    u8,      // 19
	reserved:            [44]u8,  // 20..64
}
#assert(size_of(Mother_Constitutional_State) == 64 && align_of(Mother_Constitutional_State) == 64)

// Opaque Embodiment Socket observation (STRICT WALL: zero coordinates, zero geom_tag, zero room_kind, zero frame_code)
Socket_Obs :: struct {
	obs_tag:          u16,
	n_ports:          u8,
	admissible_mask:  u8,  // bit p = port p traversable
	last_step_cost:   u16,
	last_delta_tag:   i16, // signed relative transport pulse from own previous step (NOT global compass)
	is_exit_here:     bool,
	is_exit_open:     bool,
	is_unrewarded:    bool,
	has_silk_mark:    u8,
	has_piton:        bool,
	other_actor_cnt:  u8,
	corridor_vib:     u8,  // 0=none, 1..3=opaque vibration code
	port_costs:       [ML1_MAX_DEG]u16,
	port_silk:        [ML1_MAX_DEG]u8,
	port_piton:       [ML1_MAX_DEG]bool,
	port_obs_hint:    [ML1_MAX_DEG]u16, // adjacent door surface appearance ONLY (can alias!)
	env_tick_phase:   u8,  // observable environmental pulse (0..15) for periodic doors
	rev_blocked:      bool,
}

Socket_Action :: enum u8 {
	Move_Port      = 0,
	Backtrack      = 1,
	Wait_Still     = 2,
	Spur_Probe     = 3,
	Loop_Probe     = 4,
	Drop_Silk      = 5,
	Drop_Piton     = 6,
	Enter_Exit     = 7,
}

Socket_Cmd :: struct {
	kind: Socket_Action,
	port: u8,
}

// Compact Seeker working state <= 32 KiB (#asserted). ZERO geometry/coordinate fields!
Seeker_Mem_Slot :: struct {
	obs_key:      u32, // hash of local appearance + transition signature (NEVER true node_id!)
	visit_cnt:    u16,
	last_port:    u8,
	status_flags: u8,  // bit0=valid, bit1=contested, bit2=noisy_tagged, bit3=piton_marked
	est_delta:    i16,
	est_cost:     u16,
	back_port:    u8,
	pad_u8:       u8,
	port_tries:   [4]u8,
}

Mallabor_Core_State :: struct #align(64) {
	mother:           Mother_Constitutional_State, // 64 B
	mother_sha_pre:   [32]u8,
	mother_sha_post:  [32]u8,
	capsule:          Childhood_Capsule_64,        // 64 B
	mem_slots:        [ML1_MAX_MEM]Seeker_Mem_Slot,
	mem_cap:          u8,
	mem_used:         u8,
	spine_len:        u8,
	spine_cap:        u8,
	spine_ports:      [64]u8,      // local backtrack ports only (no global IDs!)
	spine_keys:       [64]u32,     // local appearance keys on retreat spine
	accum_delta:      i32,         // gauge-invariant closed-loop sum of relative deltas
	last_obs_key:     u32,
	last_action_port: u8,
	prev_step_valid:  bool,
	noise_streak:     u8,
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
	rng_state:        u64,
}
#assert(size_of(Mallabor_Core_State) <= 32768)

// Canonical integer-only PRNG (SplitMix64)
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

// Knob pack/unpack helpers
ml_pack_bias :: #force_inline proc "contextless" (b: [8]u8) -> u32 {
	v: u32 = 0
	for i in 0..<8 { v |= u32(b[i] & 3) << uint(2 * i) }
	return v
}
ml_get_knob :: #force_inline proc "contextless" (packed: u32, idx: int) -> u8 {
	return u8((packed >> uint(2 * idx)) & 3)
}
ml_set_knob :: #force_inline proc "contextless" (packed: u32, idx: int, val: u8) -> u32 {
	c := val
	if c > 3 do c = 3
	mask := u32(3) << uint(2 * idx)
	return (packed & ~mask) | (u32(c) << uint(2 * idx))
}

ml_has_skill :: proc "contextless" (cap: ^Childhood_Capsule_64, s: Skill_Id) -> bool {
	n := int(cap.skill_cnt)
	if n > 4 do n = 4
	for i in 0..<n {
		if cap.skill_slots[i] == u8(s) do return true
	}
	return false
}

ml_push_skill :: proc "contextless" (cap: ^Childhood_Capsule_64, s: Skill_Id) {
	if (cap.faculty_flags & 1) == 0 do return // learning disabled (D_Frozen)
	lim := int(cap.skill_cap)
	if lim <= 0 do return
	if lim > 4 do lim = 4
	n := int(cap.skill_cnt)
	if n > lim do n = lim
	// Remove existing copy (LRU bump to tail)
	pos := -1
	for i in 0..<n {
		if cap.skill_slots[i] == u8(s) { pos = i; break }
	}
	if pos >= 0 {
		for i := pos; i + 1 < n; i += 1 { cap.skill_slots[i] = cap.skill_slots[i + 1] }
		cap.skill_slots[n - 1] = u8(s)
		return
	}
	if n < lim {
		cap.skill_slots[n] = u8(s)
		cap.skill_cnt = u8(n + 1)
	} else {
		for i := 0; i + 1 < lim; i += 1 { cap.skill_slots[i] = cap.skill_slots[i + 1] }
		cap.skill_slots[lim - 1] = u8(s)
		cap.skill_cnt = u8(lim)
	}
}

// Mother constitutional anchor
ml_make_mother :: proc "contextless" () -> Mother_Constitutional_State {
	base := [8]u8{1, 1, 1, 1, 1, 1, 1, 1}
	return Mother_Constitutional_State{
		policy_id           = ML1_POLICY_ID,
		belay_locked        = 1,
		belnap_non_cancel   = 1,
		cold_h_integrity    = 1,
		mother_immutable    = 1,
		mother_baseline_th  = ml_pack_bias(base),
		constitutional_salt = 0x5EED_4D4C_CA11_2026,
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
	buf[8] = c.skill_cap
	buf[9] = c.skill_cnt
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
	for i in 0..<32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}

ml_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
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
ml_iabs128 :: #force_inline proc "contextless" (x: i128) -> i128 { return -x if x < 0 else x }
ml_iabs64 :: #force_inline proc "contextless" (x: i64) -> i64 { return -x if x < 0 else x }
ml_iabs32 :: #force_inline proc "contextless" (x: i32) -> i32 { return -x if x < 0 else x }

// Exact integer square root on u128 (bitwise non-restoring — zero rounding drift!)
ml_isqrt_u128 :: proc "contextless" (n: u128) -> u128 {
	if n == 0 do return 0
	rem := n
	res: u128 = 0
	bit: u128 = u128(1) << 126
	for bit > rem { bit >>= 2 }
	for bit != 0 {
		if rem >= res + bit {
			rem -= res + bit
			res = (res >> 1) + bit
		} else {
			res >>= 1
		}
		bit >>= 2
	}
	return res
}

// Exact GCD on u128 & normalized rational Rat128
ml_gcd_u128 :: proc "contextless" (a_in, b_in: u128) -> u128 {
	a := a_in; b := b_in
	for b != 0 {
		t := a % b
		a = b
		b = t
	}
	return a
}

Rat128 :: struct {
	num: i128,
	den: i128, // strictly > 0
}

ml_rat :: proc "contextless" (num, den: i128) -> Rat128 {
	if den == 0 do return Rat128{0, 1}
	n := num; d := den
	if d < 0 { n = -n; d = -d }
	if n == 0 do return Rat128{0, 1}
	g := i128(ml_gcd_u128(u128(ml_iabs128(n)), u128(d)))
	return Rat128{n / g, d / g}
}

ml_rat_add :: proc "contextless" (a, b: Rat128) -> Rat128 {
	return ml_rat(a.num * b.den + b.num * a.den, a.den * b.den)
}
ml_rat_sub :: proc "contextless" (a, b: Rat128) -> Rat128 {
	return ml_rat(a.num * b.den - b.num * a.den, a.den * b.den)
}
ml_rat_mul :: proc "contextless" (a, b: Rat128) -> Rat128 {
	return ml_rat(a.num * b.num, a.den * b.den)
}
ml_rat_div :: proc "contextless" (a, b: Rat128) -> Rat128 {
	return ml_rat(a.num * b.den, a.den * b.num)
}
ml_rat_eq :: #force_inline proc "contextless" (a, b: Rat128) -> bool {
	return a.num == b.num && a.den == b.den
}
ml_rat_gt :: #force_inline proc "contextless" (a, b: Rat128) -> bool {
	return a.num * b.den > b.num * a.den
}

// Exact integer vectoring CORDIC atan2 returning milliradians * 65536 (sum before rounding!)
ML_CORDIC_PI_Q16 :: i64(205887416)
ML_CORDIC_ATAN_MRAD_Q16 := [28]i64{
	51471854, 30385610, 16054922, 8149729, 4090679, 2047334, 1023917,
	511990, 255999, 128000, 64000, 32000, 16000, 8000, 4000, 2000,
	1000, 500, 250, 125, 62, 31, 16, 8, 4, 2, 1, 0,
}

ml_cordic_atan2_mrad_q16 :: proc "contextless" (y_in, x_in: i128) -> i64 {
	if x_in == 0 && y_in == 0 do return 0
	x := x_in; y := y_in
	// Keep magnitude comfortably inside i128 without losing precision
	for ml_iabs128(x) > (i128(1) << 40) || ml_iabs128(y) > (i128(1) << 40) {
		x >>= 1; y >>= 1
	}
	ang: i64 = 0
	if x < 0 {
		if y >= 0 { ang = ML_CORDIC_PI_Q16; x = -x; y = -y }
		else      { ang = -ML_CORDIC_PI_Q16; x = -x; y = -y }
	}
	for i in 0..<28 {
		if y > 0 {
			nx := x + (y >> uint(i))
			ny := y - (x >> uint(i))
			x = nx; y = ny; ang += ML_CORDIC_ATAN_MRAD_Q16[i]
		} else if y < 0 {
			nx := x - (y >> uint(i))
			ny := y + (x >> uint(i))
			x = nx; y = ny; ang -= ML_CORDIC_ATAN_MRAD_Q16[i]
		} else {
			break
		}
	}
	return ang
}

ml_mrad_round :: #force_inline proc "contextless" (mrad_q16: i64) -> i32 {
	if mrad_q16 >= 0 do return i32((mrad_q16 + 32768) >> 16)
	return -i32(((-mrad_q16) + 32768) >> 16)
}
