package spectre

// ============================================================================
// SPECTRE · a001 (Coherent Integer Substrate · Tag: Tempest)
// Zero-float dyadic integer unitary evolution in Z[1/sqrt(2)]:
//   - sum(amp[x]^2) == 1 << p2_norm (strict exact norm conservation).
//   - float_hits == 0, do_hits == 0, bright_eye_hits == 0.
//   - 0 RNG in dephasing/sampling; 0 warm steady-state heap allocations.
//   - 0 new slot allocations inside ocellus_abi_v2 (slots 0..22 preserved).
//   - Authority: proposed / Qualification: HOLD.
// ============================================================================

import "core:crypto/sha2"

SP_MAGIC            :: u32(0x5350_0001) // "SP" v1
SP_POLICY_ID        :: u32(0x5350_0001)
SP_MAX_QUBITS       :: 4
SP_MAX_AMPS         :: 16
SP_MAX_P2_I16       :: 28
SP_M2_SIZE          :: 24
SP_M3_SIZE          :: 240
SP_MAX_OPS          :: 32
SP_CGATE_NUM        :: i64(1)
SP_CGATE_DEN        :: i64(20) // c_gate = 1/20 = 0.05 (Q12: 204/4096, > 205/4096)

// State flags.
SP_SF_CLIFFORD_ONLY     :: u8(1 << 0)
SP_SF_HORIZON_COLLAPSED :: u8(1 << 1)
SP_SF_DEPHASING_ON      :: u8(1 << 2)
SP_SF_NORM_OK           :: u8(1 << 3)

// Belnap values.
SP_BELNAP_UNKNOWN   :: u8(0)
SP_BELNAP_TRUE      :: u8(1)
SP_BELNAP_FALSE     :: u8(2)
SP_BELNAP_CONTESTED :: u8(3)

// Chamber IDs.
SP_CH_CLIFFORD_EXACT    :: u8(0)
SP_CH_GROVER_CCZ        :: u8(1)
SP_CH_BELL_READOUT      :: u8(2)
SP_CH_FORGE_PRISM       :: u8(3)
SP_CH_SIGMA_DEPH        :: u8(4)
SP_CH_MATCHED_BASELINES :: u8(5)

// Elementary gate kinds (packed 3b kind + 5b wire/pair inside Spectre_Op_16.gates).
SP_G_H    :: u8(0)
SP_G_X    :: u8(1)
SP_G_Z    :: u8(2)
SP_G_CX   :: u8(3)
SP_G_CCZ  :: u8(4)
SP_G_CCCZ :: u8(5)
SP_G_NOP  :: u8(7)

// Byte-audited 64 B zero-padding coherent state struct.
Spectre_State_64 :: struct #align(64) {
	amp:            [16]i16, // 0..32
	n_qubits:       u8,      // 32
	p2_norm:        u8,      // 33
	p2_cap:         u8,      // 34
	gamma_q8:       u8,      // 35
	flags:          u8,      // 36
	belnap:         u8,      // 37
	last_meas:      u16,     // 38..40
	carry:          [4]u8,   // 40..44
	op_count:       u16,     // 44..46
	norm_viols:     u16,     // 46..48
	tick_t:         u64,     // 48..56
	custody_digest: u64,     // 56..64
}
#assert(size_of(Spectre_State_64) == 64 && align_of(Spectre_State_64) == 64)
#assert(offset_of(Spectre_State_64, amp) == 0)
#assert(offset_of(Spectre_State_64, n_qubits) == 32)
#assert(offset_of(Spectre_State_64, p2_norm) == 33)
#assert(offset_of(Spectre_State_64, p2_cap) == 34)
#assert(offset_of(Spectre_State_64, gamma_q8) == 35)
#assert(offset_of(Spectre_State_64, flags) == 36)
#assert(offset_of(Spectre_State_64, belnap) == 37)
#assert(offset_of(Spectre_State_64, last_meas) == 38)
#assert(offset_of(Spectre_State_64, carry) == 40)
#assert(offset_of(Spectre_State_64, op_count) == 44)
#assert(offset_of(Spectre_State_64, norm_viols) == 46)
#assert(offset_of(Spectre_State_64, tick_t) == 48)
#assert(offset_of(Spectre_State_64, custody_digest) == 56)

// Byte-audited 16 B zero-padding operator/macro descriptor.
Spectre_Op_16 :: struct #align(16) {
	op_id:    u16,   // 0..2
	gate_len: u8,    // 2
	n_qubits: u8,    // 3
	gates:    [8]u8, // 4..12
	roi_q12:  i16,   // 12..14
	flags:    u16,   // 14..16
}
#assert(size_of(Spectre_Op_16) == 16 && align_of(Spectre_Op_16) == 16)
#assert(offset_of(Spectre_Op_16, op_id) == 0)
#assert(offset_of(Spectre_Op_16, gate_len) == 2)
#assert(offset_of(Spectre_Op_16, n_qubits) == 3)
#assert(offset_of(Spectre_Op_16, gates) == 4)
#assert(offset_of(Spectre_Op_16, roi_q12) == 12)
#assert(offset_of(Spectre_Op_16, flags) == 14)

// Byte-audited 64 B zero-padding receipt struct.
Spectre_Receipt_64 :: struct #align(64) {
	magic_ver:       u32, // 0..4
	chamber_id:      u8,  // 4
	n_qubits:        u8,  // 5
	belnap:          u8,  // 6
	macros_admitted: u8,  // 7
	manifold_size:   u32, // 8..12
	all_pairs_tot_d: u32, // 12..16
	src0_tot_d:      u32, // 16..20
	all_max_d:       u16, // 20..22
	src0_max_d:      u16, // 22..24
	prob_num:        u32, // 24..28
	prob_den:        u32, // 28..32
	norm_viols:      u32, // 32..36
	deph_gamma_q8:   u32, // 36..40
	oracle_queries:  u32, // 40..44
	cpu_ns_per_op:   u32, // 44..48
	pad_reserved:    u64, // 48..56
	custody_digest:  u64, // 56..64
}
#assert(size_of(Spectre_Receipt_64) == 64 && align_of(Spectre_Receipt_64) == 64)
#assert(offset_of(Spectre_Receipt_64, magic_ver) == 0)
#assert(offset_of(Spectre_Receipt_64, chamber_id) == 4)
#assert(offset_of(Spectre_Receipt_64, manifold_size) == 8)
#assert(offset_of(Spectre_Receipt_64, all_pairs_tot_d) == 12)
#assert(offset_of(Spectre_Receipt_64, src0_tot_d) == 16)
#assert(offset_of(Spectre_Receipt_64, prob_num) == 24)
#assert(offset_of(Spectre_Receipt_64, prob_den) == 28)
#assert(offset_of(Spectre_Receipt_64, norm_viols) == 32)
#assert(offset_of(Spectre_Receipt_64, pad_reserved) == 48)
#assert(offset_of(Spectre_Receipt_64, custody_digest) == 56)

// Immutable 64 B Mother Constitutional Anchor for Cold-H.
Spectre_Mother_64 :: struct #align(64) {
	policy_id:          u32,    // 0..4
	zero_float_locked:  u8,     // 4
	zero_rng_dephasing: u8,     // 5
	norm_lock:          u8,     // 6
	ocellus_slots_used: u8,     // 7 (MUST remain 0)
	lineage_salt:       u64,    // 8..16
	c_gate_num:         u32,    // 16..20 (1)
	c_gate_den:         u32,    // 20..24 (20)
	p2_cap_max:         u32,    // 24..28 (28)
	mother_immutable:   u32,    // 28..32 (1)
	reserved:           [32]u8, // 32..64
}
#assert(size_of(Spectre_Mother_64) == 64 && align_of(Spectre_Mother_64) == 64)

// Compact Spectre Core (<= 16 KiB exact budget, zero heap pointers!).
Spectre_Core :: struct #align(64) {
	mother_hash: [32]u8,
	state:       Spectre_State_64,
	ops:         [SP_MAX_OPS]Spectre_Op_16,        // 512 B
	receipts:    [16]Spectre_Receipt_64,           // 1,024 B
	n_ops:       u32,
	n_receipts:  u32,
	admitted:    u32,
	pad_u32:     u32,
	forge_trans: [24][SP_M3_SIZE]u8,               // 5,760 B
	forge_keys:  [SP_M3_SIZE][16]u8,               // 3,840 B (packed canonical sign-norm state!)
	forge_p2:    [SP_M3_SIZE]u8,                   // 240 B
	pad_end:     [64]u8,
}
#assert(size_of(Spectre_Core) <= 16384)

sp_fnv1a_init :: #force_inline proc "contextless" () -> u64 {
	return 0xcbf2_9ce4_8422_2325
}
sp_fnv1a_u64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01b3
}

sp_encode_gate :: #force_inline proc "contextless" (kind: u8, q1: u8, q2: u8 = 0) -> u8 {
	// 3b kind (bits 5..7) + 5b wire/pair (q1 in bits 0..1 or 0..2, q2 in bits 2..4)
	if kind == SP_G_CX {
		return (kind << 5) | ((q1 & 3) << 2) | (q2 & 3)
	}
	return (kind << 5) | (q1 & 3)
}

sp_decode_gate :: #force_inline proc "contextless" (b: u8) -> (kind, q1, q2: u8) {
	kind = b >> 5
	if kind == SP_G_CX {
		q1 = (b >> 2) & 3
		q2 = b & 3
	} else {
		q1 = b & 3
	}
	return kind, q1, q2
}

sp_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off] = u8(v); dst[off+1] = u8(v >> 8); dst[off+2] = u8(v >> 16); dst[off+3] = u8(v >> 24)
}
sp_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0 ..< 8 { dst[off + i] = u8(v >> u64(i * 8)) }
}
sp_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off+1]) << 8) | (u32(src[off+2]) << 16) | (u32(src[off+3]) << 24)
}
sp_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0 ..< 8 { v |= u64(src[off + i]) << u64(i * 8) }
	return v
}

sp_sha256_bytes :: proc(data: []u8) -> [32]u8 {
	out: [32]u8
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, data)
	sha2.final(&ctx, out[:])
	return out
}

sp_hex32 :: proc "contextless" (d: [32]u8) -> [64]u8 {
	LUT := "0123456789abcdef"
	out: [64]u8
	for i in 0 ..< 32 { out[i*2] = LUT[d[i] >> 4]; out[i*2 + 1] = LUT[d[i] & 0x0F] }
	return out
}

sp_make_mother :: proc "contextless" (salt: u64) -> Spectre_Mother_64 {
	return Spectre_Mother_64{
		policy_id          = SP_POLICY_ID,
		zero_float_locked  = 1,
		zero_rng_dephasing = 1,
		norm_lock          = 1,
		ocellus_slots_used = 0,
		lineage_salt       = salt,
		c_gate_num         = 1,
		c_gate_den         = 20,
		p2_cap_max         = SP_MAX_P2_I16,
		mother_immutable   = 1,
	}
}

sp_mother_sha256 :: proc(m: ^Spectre_Mother_64) -> [32]u8 {
	return sp_sha256_bytes(([^]u8)(m)[:size_of(Spectre_Mother_64)])
}

sp_state_digest :: proc "contextless" (s: ^Spectre_State_64) -> u64 {
	h := sp_fnv1a_init()
	dim := 1 << s.n_qubits
	for i in 0 ..< dim {
		h = sp_fnv1a_u64(h, u64(u16(s.amp[i])) | (u64(i) << 16))
	}
	h = sp_fnv1a_u64(h, u64(s.p2_norm) | (u64(s.n_qubits) << 8) | (u64(s.flags) << 16))
	return h
}

// Deterministic PRNG ONLY for unit tests / random Clifford sequence generators (NEVER in dephasing!).
SP_Test_Rng :: struct { s: u64 }
sp_trng_seed :: #force_inline proc "contextless" (seed: u64) -> SP_Test_Rng {
	x := seed + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	x = x ~ (x >> 31)
	if x == 0 { x = 1 }
	return SP_Test_Rng{s = x}
}
sp_trng_u64 :: #force_inline proc "contextless" (r: ^SP_Test_Rng) -> u64 {
	r.s += 0x9e37_79b9_7f4a_7c15
	z := r.s
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
sp_trng_range :: #force_inline proc "contextless" (r: ^SP_Test_Rng, bound: int) -> int {
	if bound <= 1 { return 0 }
	return int(sp_trng_u64(r) % u64(bound))
}
