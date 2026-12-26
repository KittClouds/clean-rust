package aether_mnemosyne

// ============================================================================
// AETHER-MNEMOSYNE · a001 (AETHER Σ1 · The Remembering Field · Tag: Tempest)
// Unified zero-float active dyadic integer field (Aether) + Fast Operator
// External Memory (Mnemosyne / FOEM), machines Σ0..Σ4 + multi-region AXON.
//
// Zero-contamination constitution:
//   - float_hits == 0, do_hits == 0, bright_eye_hits == 0 across src/, cli_a001/, v2/.
//   - 0 warm steady-state heap allocations across 10,000 ops.
//   - 0 edits to frozen predecessors; 0 new ocellus_abi_v2 slots (0..22 preserved).
//   - Vitalis untouched behind glass.
//   - Authority: proposed / Qualification: HOLD (ai_only_self_audit).
// ============================================================================

import "core:crypto/sha2"
import "core:math/bits"

AM_POLICY_ID  :: u32(0x4145_0001) // "AE" v1
AM_MAGIC      :: u32(0x4145_0001)
AM_BUS_MAGIC  :: u32(0x4353_0001) // Matches Twin_Tile_Bus_64 CS_BUS_MAGIC
AM_D          :: 64
AM_LOG2_D     :: 6
AM_Q4_SHIFT   :: 4
AM_MAX_FACTOR :: 32

// Belnap 4-valued epistemic tags
AM_BELNAP_UNKNOWN   :: u8(0)
AM_BELNAP_TRUE      :: u8(1)
AM_BELNAP_FALSE     :: u8(2)
AM_BELNAP_CONTESTED :: u8(3)

// Vernalis phases
AM_PHASE_ACTIVE    :: u8(0)
AM_PHASE_SHELTERED :: u8(1)
AM_PHASE_PROBATION :: u8(2)
AM_PHASE_RETIRED   :: u8(3)

// Machine IDs
AM_M_S0_KV     :: u8(0)
AM_M_S1_HEBB   :: u8(1)
AM_M_S1P_DELTA :: u8(2)
AM_M_S2_FACT   :: u8(3)
AM_M_S3_WHT    :: u8(4)
AM_M_S4_FIELD  :: u8(5)
AM_M_MULTI_REG :: u8(6)

// Region flags
AM_RF_UNITARY_OK     :: u8(1 << 0)
AM_RF_ABSTAINED      :: u8(1 << 1)
AM_RF_DELTA_LOCKED   :: u8(1 << 2)
AM_RF_SPECTRAL_SPARSE :: u8(1 << 3)

// ---- Frozen Zero-Padding ABI Structs (with full offset #asserts!) ----

Aether_Region_64 :: struct #align(64) {
	amp:            [16]i16, // 0..32
	region_id:      u16,     // 32..34
	n_qubits:       u8,      // 34
	p2_norm:        u8,      // 35
	active_basis:   u8,      // 36
	belnap:         u8,      // 37
	vernalis_phase: u8,      // 38
	flags:          u8,      // 39
	hop_count:      u16,     // 40..42
	witness_snr_q4: u16,     // 42..44
	last_op_id:     u16,     // 44..46
	norm_viols:     u16,     // 46..48
	tick_t:         u64,     // 48..56
	custody_digest: u64,     // 56..64
}
#assert(size_of(Aether_Region_64) == 64 && align_of(Aether_Region_64) == 64)
#assert(offset_of(Aether_Region_64, amp) == 0)
#assert(offset_of(Aether_Region_64, region_id) == 32)
#assert(offset_of(Aether_Region_64, n_qubits) == 34)
#assert(offset_of(Aether_Region_64, p2_norm) == 35)
#assert(offset_of(Aether_Region_64, active_basis) == 36)
#assert(offset_of(Aether_Region_64, belnap) == 37)
#assert(offset_of(Aether_Region_64, vernalis_phase) == 38)
#assert(offset_of(Aether_Region_64, flags) == 39)
#assert(offset_of(Aether_Region_64, hop_count) == 40)
#assert(offset_of(Aether_Region_64, witness_snr_q4) == 42)
#assert(offset_of(Aether_Region_64, last_op_id) == 44)
#assert(offset_of(Aether_Region_64, norm_viols) == 46)
#assert(offset_of(Aether_Region_64, tick_t) == 48)
#assert(offset_of(Aether_Region_64, custody_digest) == 56)

FOEM_Factor_32 :: struct #align(16) {
	key_bits:       u64, // 0..8
	val_bits:       u64, // 8..16
	coeff_q4:       i16, // 16..18
	op_kind:        u8,  // 18
	vernalis_phase: u8,  // 19
	hit_count:      u16, // 20..22
	conflict_cnt:   u16, // 22..24
	birth_epoch:    u32, // 24..28
	cold_h_key:     u32, // 28..32
}
#assert(size_of(FOEM_Factor_32) == 32 && align_of(FOEM_Factor_32) == 16)
#assert(offset_of(FOEM_Factor_32, key_bits) == 0)
#assert(offset_of(FOEM_Factor_32, val_bits) == 8)
#assert(offset_of(FOEM_Factor_32, coeff_q4) == 16)
#assert(offset_of(FOEM_Factor_32, op_kind) == 18)
#assert(offset_of(FOEM_Factor_32, vernalis_phase) == 19)
#assert(offset_of(FOEM_Factor_32, hit_count) == 20)
#assert(offset_of(FOEM_Factor_32, conflict_cnt) == 22)
#assert(offset_of(FOEM_Factor_32, birth_epoch) == 24)
#assert(offset_of(FOEM_Factor_32, cold_h_key) == 28)

Aether_Receipt_64 :: struct #align(64) {
	magic_ver:      u32, // 0..4
	machine_id:     u8,  // 4
	dim_d:          u8,  // 5
	belnap:         u8,  // 6
	norm_ok:        u8,  // 7
	recall_hits:    u32, // 8..12
	recall_total:   u32, // 12..16
	bogus_refused:  u32, // 16..20
	bogus_total:    u32, // 20..24
	comp_exact:     u32, // 24..28
	comp_total:     u32, // 28..32
	payload_bytes:  u32, // 32..36
	axon_ops_sent:  u32, // 36..40
	norm_viols:     u32, // 40..44
	mean_hops_q8:   u32, // 44..48
	elapsed_us:     u32, // 48..52
	pad_reserved:   u32, // 52..56
	custody_digest: u64, // 56..64
}
#assert(size_of(Aether_Receipt_64) == 64 && align_of(Aether_Receipt_64) == 64)
#assert(offset_of(Aether_Receipt_64, magic_ver) == 0)
#assert(offset_of(Aether_Receipt_64, machine_id) == 4)
#assert(offset_of(Aether_Receipt_64, dim_d) == 5)
#assert(offset_of(Aether_Receipt_64, belnap) == 6)
#assert(offset_of(Aether_Receipt_64, norm_ok) == 7)
#assert(offset_of(Aether_Receipt_64, recall_hits) == 8)
#assert(offset_of(Aether_Receipt_64, recall_total) == 12)
#assert(offset_of(Aether_Receipt_64, bogus_refused) == 16)
#assert(offset_of(Aether_Receipt_64, bogus_total) == 20)
#assert(offset_of(Aether_Receipt_64, comp_exact) == 24)
#assert(offset_of(Aether_Receipt_64, comp_total) == 28)
#assert(offset_of(Aether_Receipt_64, payload_bytes) == 32)
#assert(offset_of(Aether_Receipt_64, axon_ops_sent) == 36)
#assert(offset_of(Aether_Receipt_64, norm_viols) == 40)
#assert(offset_of(Aether_Receipt_64, mean_hops_q8) == 44)
#assert(offset_of(Aether_Receipt_64, elapsed_us) == 48)
#assert(offset_of(Aether_Receipt_64, pad_reserved) == 52)
#assert(offset_of(Aether_Receipt_64, custody_digest) == 56)

// Spectre_Op_16-compatible 16 B fast operator descriptor (zero-padding)
AM_Fast_Op_16 :: struct #align(16) {
	op_id:    u16,   // 0..2
	gate_len: u8,    // 2
	n_qubits: u8,    // 3
	gates:    [8]u8, // 4..12 (packed 3b kind + 5b wire/pair)
	roi_q12:  i16,   // 12..14
	flags:    u16,   // 14..16
}
#assert(size_of(AM_Fast_Op_16) == 16 && align_of(AM_Fast_Op_16) == 16)

// Immutable 64 B Mother Constitutional Anchor
AM_Mother_64 :: struct #align(64) {
	policy_id:           u32,    // 0..4
	bus_magic:           u32,    // 4..8
	constitutional_salt: u64,    // 8..16
	zero_float_locked:   u8,     // 16
	zero_warm_alloc:     u8,     // 17
	belnap_non_cancel:   u8,     // 18
	cold_h_integrity:    u8,     // 19
	vitalis_quarantined: u8,     // 20 (MUST stay 1)
	ocellus_slots_used:  u8,     // 21 (MUST stay 0)
	pad_u16:             u16,    // 22..24
	reserved:            [40]u8, // 24..64
}
#assert(size_of(AM_Mother_64) == 64 && align_of(AM_Mother_64) == 64)

// Top-level Aether_Core — strictly <= 32 KiB (32,768 B)!
Aether_Core :: struct #align(64) {
	mother:    AM_Mother_64,            // 64 B
	regions:   [4]Aether_Region_64,     // 256 B
	factors:   [AM_MAX_FACTOR]FOEM_Factor_32, // 1,024 B
	m_del:     [AM_D][AM_D]i16,         // 8,192 B (Σ1+ Q4 Integer Delta-Rule FOEM)
	m_heb:     [AM_D][AM_D]i16,         // 8,192 B (Σ1 Hebbian baseline)
	wht_diag:  [AM_D]i16,               // 128 B (Σ3 Conjugate WHT diagonal!)
	fast_ops:  [4]AM_Fast_Op_16,        // 64 B (Σ4A learned operators)
	receipts:  [7]Aether_Receipt_64,    // 448 B
	n_factors: u32,
	tick_t:    u64,
}
#assert(size_of(Aether_Core) <= 32768)

// ---- Deterministic SplitMix64 & Pure-Integer Helpers ----

AM_Rng :: struct {
	s: u64,
}

am_rng_seed :: #force_inline proc "contextless" (seed: u64) -> AM_Rng {
	return AM_Rng{s = seed * 0x9E37_79B9_7F4A_7C15 + 0xBF58_476D_1CE4_E5B9}
}

am_rng_u64 :: #force_inline proc "contextless" (r: ^AM_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

am_rng_range :: #force_inline proc "contextless" (r: ^AM_Rng, n: int) -> int {
	return int(am_rng_u64(r) % u64(n))
}

am_rng_choice_u64_bipolar :: #force_inline proc "contextless" (r: ^AM_Rng) -> u64 {
	return am_rng_u64(r)
}

am_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(bits.count_ones(x))
}

// Exact signed dot product between two packed 64-bit bipolar vectors in {-1,+1}^64:
// bit=1 -> +1, bit=0 -> -1. dot(a, b) = 64 - 2 * popcount(a ^ b)!
am_bipolar_dot64 :: #force_inline proc "contextless" (a, b: u64) -> i64 {
	return 64 - 2 * i64(am_pop64(a ~ b))
}

am_unpack64 :: #force_inline proc "contextless" (packed: u64, dst: ^[AM_D]i8) {
	for i in 0 ..< AM_D {
		dst[i] = 1 if ((packed >> uint(i)) & 1) != 0 else -1
	}
}

am_pack64_from_i64 :: #force_inline proc "contextless" (raw: ^[AM_D]i64) -> u64 {
	out: u64 = 0
	for i in 0 ..< AM_D {
		if raw[i] >= 0 {
			out |= u64(1) << uint(i)
		}
	}
	return out
}

am_agree_bits :: #force_inline proc "contextless" (pred_bits, true_bits: u64) -> int {
	return AM_D - am_pop64(pred_bits ~ true_bits)
}

am_make_mother :: proc "contextless" () -> AM_Mother_64 {
	return AM_Mother_64{
		policy_id           = AM_POLICY_ID,
		bus_magic           = AM_BUS_MAGIC,
		constitutional_salt = 0x5EED_4145_CA11_2026,
		zero_float_locked   = 1,
		zero_warm_alloc     = 1,
		belnap_non_cancel   = 1,
		cold_h_integrity    = 1,
		vitalis_quarantined = 1,
		ocellus_slots_used  = 0,
	}
}

am_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 {
		sha2.update(&ctx, data)
	}
	sha2.final(&ctx, out[:])
	return out
}

am_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0 ..< 32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}
