package pantheon_equilibria_a001

// ============================================================================
// PANTHEON-EQUILIBRIA-a001: Types, Coexistence State (P_t, K_t, H_t),
// AXON Generation-Fenced Messages, Serialization & PRNG.
// Zero floats, zero do, pure integer-native arithmetic.
// ============================================================================

Eq_Rng :: struct {
	state : u64,
}

eq_rng_init :: #force_inline proc "contextless" (seed: u64) -> Eq_Rng {
	return Eq_Rng{state = seed ~ 0x9E37_79B9_7F4A_7C15}
}

eq_rng_u64 :: #force_inline proc "contextless" (r: ^Eq_Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

eq_rng_range :: #force_inline proc "contextless" (r: ^Eq_Rng, limit: u64) -> u64 {
	if limit <= 1 {
		return 0
	}
	return eq_rng_u64(r) % limit
}

eq_mix64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01B3
}

// Coexistence lifecycle state separating K_t (committed), H_t (provisional), and P_t (operational)
Eq_Coex_State :: struct {
	k_lut         : u64,     // Committed knowledge K_t
	h_lut         : u64,     // Provisional challenger H_t
	h_valid       : u64,     // Bitmask of addresses with active provisional H_t
	h_active      : u64,     // Bitmask currently governed by H_t (operational expression P_t)
	ev_k          : [64]i16, // Evidence against incumbent K_t
	ev_h          : [64]i16, // Evidence against provisional H_t
	axon_gen      : u32,     // Current generation fence
	dendrite_mask : u32,     // Active neighbor bitmask
}

eq_coex_predict :: #force_inline proc "contextless" (s: ^Eq_Coex_State, addr: u8) -> u8 {
	a := addr & 63
	bit := u64(1) << a
	if (s.h_active & bit) != 0 {
		return u8((s.h_lut >> a) & 1)
	}
	return u8((s.k_lut >> a) & 1)
}

// Deterministic serialization of actual coexistence state (32 B header + active fields)
EQ_STATE_BYTES :: 32

eq_coex_serialize :: proc "contextless" (s: ^Eq_Coex_State, buf: []u8) -> (written: int, ok: bool) {
	if len(buf) < EQ_STATE_BYTES {
		return 0, false
	}
	put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
		for b in 0 ..< 8 { dst[off + b] = u8((v >> uint(b * 8)) & 0xFF) }
	}
	put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
		for b in 0 ..< 4 { dst[off + b] = u8((v >> uint(b * 8)) & 0xFF) }
	}
	put_u64(buf, 0, s.k_lut)
	put_u64(buf, 8, s.h_lut)
	put_u64(buf, 16, s.h_active)
	put_u32(buf, 24, s.axon_gen)
	put_u32(buf, 28, s.dendrite_mask)
	return EQ_STATE_BYTES, true
}

eq_coex_deserialize :: proc "contextless" (buf: []u8) -> (s: Eq_Coex_State, ok: bool) {
	if len(buf) < EQ_STATE_BYTES {
		return s, false
	}
	get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
		v: u64 = 0
		for b in 0 ..< 8 { v |= u64(src[off + b]) << uint(b * 8) }
		return v
	}
	get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
		v: u32 = 0
		for b in 0 ..< 4 { v |= u32(src[off + b]) << uint(b * 8) }
		return v
	}
	s.k_lut = get_u64(buf, 0)
	s.h_lut = get_u64(buf, 8)
	s.h_active = get_u64(buf, 16)
	s.h_valid = s.h_active
	s.axon_gen = get_u32(buf, 24)
	s.dendrite_mask = get_u32(buf, 28)
	return s, true
}

// AXON generation-fenced evidence message with provenance ID
Eq_Axon_Msg :: struct {
	src_cell   : u16,
	addr       : u8,
	val        : u8,
	gen        : u32,
	provenance : u64, // origin observation ID for shared-ancestry deduplication
}

Eq_Arm_Row :: struct {
	arm         : string,
	acc_pct     : int,
	stable_pct  : int,
	local_pct   : int,
	global_pct  : int,
	burst_pct   : int,
	recur_pct   : int,
	false_melts : int,
	stale_rej   : int,
	msgs        : int,
}

Eq_Forge_Row :: struct {
	name        : string,
	acc_pct     : int,
	false_melts : int,
	recur_pct   : int,
	skipped_ops : u64,
	verdict     : string,
}

Eq_Axon_Report :: struct {
	stale_injected          : int,
	stale_rejected          : int,
	stale_rej_pct           : int,
	dup_witness_injected    : int,
	dup_witness_dedup       : int,
	fixed_lesion_acc_pct    : int,
	adaptive_lesion_acc_pct : int,
	pruned                  : int,
	reconnected             : int,
}
