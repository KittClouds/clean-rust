package vitalis

// ============================================================================
// VITALIS · vitalis-a001 (VITALIS S4 · The Developmental Economy · Tag: Tempest)
// Pure zero-float bare-metal metabolic economy organ:
//   - Strict 3-currency conservation (Vita, Lux, Memoria):
//       avail[c] >= 0 && issued[c] == avail[c] + reserved[c] + consumed[c]
//   - Bounded 16 B u128 sliding duplicate-rejection bitmap (zero unbounded sets)
//   - Zero unfunded ledger overrides; zero mandatory faculty labels
//   - Transferable 64 B Vitalis_Regulator_64 (zero task Q-values stored inside)
//   - 0 floats, 0 `do`, 0 bright-eye, 0 new ocellus_abi_v2 slots (0..22 intact)
//   - Authority: proposed / Qualification: HOLD (ai_only_self_audit)
// ============================================================================

import "core:crypto/sha2"

VT_POLICY_ID  :: u32(0x5654_0001) // "VT" v1
VT_MAGIC      :: u32(0x5654_0001)
VT_BUS_MAGIC  :: u32(0x4353_0001) // Matches Twin_Tile_Bus_64 CS_BUS_MAGIC

// Currencies
VT_CUR_VITA    :: u8(0)
VT_CUR_LUX     :: u8(1)
VT_CUR_MEMORIA :: u8(2)

// Receipt outcomes
VT_OUT_RESERVED       :: u8(0)
VT_OUT_COMMIT         :: u8(1)
VT_OUT_ABSTAIN_BOGUS  :: u8(2)
VT_OUT_ABSTAIN_CYCLE  :: u8(3)
VT_OUT_ABSTAIN_BUDGET :: u8(4)
VT_OUT_CANCELLED      :: u8(5)

// Metabolic states
VT_ST_ROUTINE       :: u8(0)
VT_ST_UNCERTAINTY   :: u8(1)
VT_ST_DISCOVERY     :: u8(2)
VT_ST_CONSOLIDATION :: u8(3)
VT_ST_DROUGHT       :: u8(4)

// Belnap 4-valued tags
VT_BELNAP_UNKNOWN   :: u8(0)
VT_BELNAP_TRUE      :: u8(1)
VT_BELNAP_FALSE     :: u8(2)
VT_BELNAP_CONTESTED :: u8(3)

// Regulator flags
VT_FLAG_SIGMA_REG    :: u8(1 << 0)
VT_FLAG_INVEST       :: u8(1 << 1)
VT_FLAG_FRAUD_GUARD  :: u8(1 << 2)
VT_FLAG_TRANSPLANTED :: u8(1 << 3)

// ---- Frozen Zero-Padding ABI Structs (with full offset #asserts) ----

Vitalis_Receipt_32 :: struct #align(16) {
	op_id:         u32, // 0..4
	parent_id:     u32, // 4..8
	faculty_mask:  u16, // 8..10
	currency_id:   u8,  // 10
	outcome:       u8,  // 11
	generation:    u16, // 12..14
	reserved_cost: u16, // 14..16
	consumed_cost: u16, // 16..18
	credit_share:  i16, // 18..20
	issue_tick:    u32, // 20..24
	complete_tick: u32, // 24..28
	receipt_crc:   u32, // 28..32
}
#assert(size_of(Vitalis_Receipt_32) == 32 && align_of(Vitalis_Receipt_32) == 16)
#assert(offset_of(Vitalis_Receipt_32, op_id) == 0)
#assert(offset_of(Vitalis_Receipt_32, parent_id) == 4)
#assert(offset_of(Vitalis_Receipt_32, faculty_mask) == 8)
#assert(offset_of(Vitalis_Receipt_32, currency_id) == 10)
#assert(offset_of(Vitalis_Receipt_32, outcome) == 11)
#assert(offset_of(Vitalis_Receipt_32, generation) == 12)
#assert(offset_of(Vitalis_Receipt_32, reserved_cost) == 14)
#assert(offset_of(Vitalis_Receipt_32, consumed_cost) == 16)
#assert(offset_of(Vitalis_Receipt_32, credit_share) == 18)
#assert(offset_of(Vitalis_Receipt_32, issue_tick) == 20)
#assert(offset_of(Vitalis_Receipt_32, complete_tick) == 24)
#assert(offset_of(Vitalis_Receipt_32, receipt_crc) == 28)

Vitalis_Treasury_64 :: struct #align(64) {
	avail:       [3]i32, // 0..12
	reserved:    [3]i32, // 12..24
	consumed:    [3]i32, // 24..36
	issued:      [3]i32, // 36..48
	win_mask_lo: u64,    // 48..56
	win_mask_hi: u64,    // 56..64
}
#assert(size_of(Vitalis_Treasury_64) == 64 && align_of(Vitalis_Treasury_64) == 64)
#assert(offset_of(Vitalis_Treasury_64, avail) == 0)
#assert(offset_of(Vitalis_Treasury_64, reserved) == 12)
#assert(offset_of(Vitalis_Treasury_64, consumed) == 24)
#assert(offset_of(Vitalis_Treasury_64, issued) == 36)
#assert(offset_of(Vitalis_Treasury_64, win_mask_lo) == 48)
#assert(offset_of(Vitalis_Treasury_64, win_mask_hi) == 56)

Vitalis_Regulator_64 :: struct #align(64) {
	magic_ver:       u32,    // 0..4
	metabolic_state: u8,     // 4
	belnap:          u8,     // 5
	surprise:        u8,     // 6
	flags:           u8,     // 7
	ratio_vita_q8:   u16,    // 8..10
	ratio_lux_q8:    u16,    // 10..12
	ratio_mem_q8:    u16,    // 12..14
	expl_period:     u16,    // 14..16
	surprise_thr:    u16,    // 16..18
	invest_roi_q8:   u16,    // 18..20
	fraud_strikes:   u16,    // 20..22
	lease_period:    u16,    // 22..24
	win_base:        u32,    // 24..28
	total_reclaimed: u32,    // 28..32
	trust_q8:        [8]u8,  // 32..40
	total_viols:     u32,    // 40..44
	pad_zero:        u32,    // 44..48
	tick_t:          u64,    // 48..56
	custody_digest:  u64,    // 56..64
}
#assert(size_of(Vitalis_Regulator_64) == 64 && align_of(Vitalis_Regulator_64) == 64)
#assert(offset_of(Vitalis_Regulator_64, magic_ver) == 0)
#assert(offset_of(Vitalis_Regulator_64, metabolic_state) == 4)
#assert(offset_of(Vitalis_Regulator_64, belnap) == 5)
#assert(offset_of(Vitalis_Regulator_64, surprise) == 6)
#assert(offset_of(Vitalis_Regulator_64, flags) == 7)
#assert(offset_of(Vitalis_Regulator_64, ratio_vita_q8) == 8)
#assert(offset_of(Vitalis_Regulator_64, ratio_lux_q8) == 10)
#assert(offset_of(Vitalis_Regulator_64, ratio_mem_q8) == 12)
#assert(offset_of(Vitalis_Regulator_64, expl_period) == 14)
#assert(offset_of(Vitalis_Regulator_64, surprise_thr) == 16)
#assert(offset_of(Vitalis_Regulator_64, invest_roi_q8) == 18)
#assert(offset_of(Vitalis_Regulator_64, fraud_strikes) == 20)
#assert(offset_of(Vitalis_Regulator_64, lease_period) == 22)
#assert(offset_of(Vitalis_Regulator_64, win_base) == 24)
#assert(offset_of(Vitalis_Regulator_64, total_reclaimed) == 28)
#assert(offset_of(Vitalis_Regulator_64, trust_q8) == 32)
#assert(offset_of(Vitalis_Regulator_64, total_viols) == 40)
#assert(offset_of(Vitalis_Regulator_64, pad_zero) == 44)
#assert(offset_of(Vitalis_Regulator_64, tick_t) == 48)
#assert(offset_of(Vitalis_Regulator_64, custody_digest) == 56)

// Immutable 64 B Mother Constitutional Anchor
VT_Mother_64 :: struct #align(64) {
	policy_id:           u32,    // 0..4
	bus_magic:           u32,    // 4..8
	constitutional_salt: u64,    // 8..16
	zero_float_locked:   u8,     // 16
	zero_warm_alloc:     u8,     // 17
	zero_override_lock:  u8,     // 18
	cold_h_integrity:    u8,     // 19
	no_mandatory_labels: u8,     // 20
	ocellus_slots_used:  u8,     // 21 (MUST stay 0)
	pad_u16:             u16,    // 22..24
	reserved:            [40]u8, // 24..64
}
#assert(size_of(VT_Mother_64) == 64 && align_of(VT_Mother_64) == 64)

// Top-level Vitalis_Core — strictly <= 16 KiB (16,384 B)!
Vitalis_Core :: struct #align(64) {
	mother:           VT_Mother_64,          // 64 B
	treasury:         Vitalis_Treasury_64,   // 64 B
	regulator:        Vitalis_Regulator_64,  // 64 B
	receipts:         [64]Vitalis_Receipt_32, // 2,048 B bounded causal ring
	q_ctx:            [4][4]i32,             // 64 B
	q_coal:           [16]i32,               // 64 B
	fac_last:         [4]i32,                // 16 B
	data_k:           [16]i32,               // 64 B
	data_v:           [16]i32,               // 64 B
	data_t:           [16]i32,               // 64 B
	data_f:           [16]i32,               // 64 B
	ghost_k:          [16]i32,               // 64 B
	ghost_t:          [16]i32,               // 64 B
	next_op_id:       u32,
	receipt_head:     u32,
	generation:       u32,
	dup_rejected:     u32,
	abstained_budget: u32,
	abstained_cycle:  u32,
	abstained_bogus:  u32,
	conserv_viols:    u32,
}
#assert(size_of(Vitalis_Core) <= 16384)

// ---- Pure-Integer Helpers & SplitMix64 (exact parity with Stage 1 Python!) ----

VT_Rng :: struct {
	s: u64,
}

vt_rng_seed :: #force_inline proc "contextless" (seed: u64) -> VT_Rng {
	return VT_Rng{s = seed * 0x9E37_79B9_7F4A_7C15 + 0xBF58_476D_1CE4_E5B9}
}

vt_rng_u64 :: #force_inline proc "contextless" (r: ^VT_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

vt_clamp :: #force_inline proc "contextless" (v, lo, hi: i32) -> i32 {
	if v < lo { return lo }
	if v > hi { return hi }
	return v
}

vt_q_update :: #force_inline proc "contextless" (q_val, target_q4: i32) -> i32 {
	d := target_q4 - q_val
	if d == 0 { return q_val }
	ad := -d if d < 0 else d
	step := ad >> 4
	if step < 1 { step = 1 }
	return q_val + (step if d > 0 else -step)
}

vt_pop16 :: #force_inline proc "contextless" (m: u32) -> i32 {
	x := m & 0xFFFF
	c: i32 = 0
	for x != 0 {
		x &= (x - 1)
		c += 1
	}
	return c
}

vt_receipt_crc :: #force_inline proc "contextless" (r: ^Vitalis_Receipt_32) -> u32 {
	h := u32(0x811C_9DC5)
	h = (h ~ r.op_id) * 0x0100_0193
	h = (h ~ r.parent_id) * 0x0100_0193
	h = (h ~ (u32(r.faculty_mask) | (u32(r.currency_id) << 16) | (u32(r.outcome) << 24))) * 0x0100_0193
	h = (h ~ (u32(r.reserved_cost) | (u32(r.consumed_cost) << 16))) * 0x0100_0193
	h = (h ~ u32(i32(r.credit_share))) * 0x0100_0193
	h = (h ~ r.issue_tick) * 0x0100_0193
	return h ~ r.complete_tick
}

vt_make_mother :: proc "contextless" () -> VT_Mother_64 {
	return VT_Mother_64{
		policy_id           = VT_POLICY_ID,
		bus_magic           = VT_BUS_MAGIC,
		constitutional_salt = 0x5EED_5654_CA11_2026,
		zero_float_locked   = 1,
		zero_warm_alloc     = 1,
		zero_override_lock  = 1,
		cold_h_integrity    = 1,
		no_mandatory_labels = 1,
		ocellus_slots_used  = 0,
	}
}

vt_make_default_regulator :: proc "contextless" () -> Vitalis_Regulator_64 {
	return Vitalis_Regulator_64{
		magic_ver       = VT_MAGIC,
		metabolic_state = VT_ST_ROUTINE,
		belnap          = VT_BELNAP_TRUE,
		surprise        = 0,
		flags           = VT_FLAG_SIGMA_REG | VT_FLAG_INVEST | VT_FLAG_FRAUD_GUARD,
		ratio_vita_q8   = 176,
		ratio_lux_q8    = 48,
		ratio_mem_q8    = 32,
		expl_period     = 16,
		surprise_thr    = 48,
		invest_roi_q8   = 256,
		fraud_strikes   = 0,
		lease_period    = 64,
		win_base        = 1,
		total_reclaimed = 0,
		trust_q8        = {255, 255, 255, 255, 255, 255, 255, 255},
		total_viols     = 0,
		pad_zero        = 0,
	}
}

vt_core_init :: proc "contextless" (core: ^Vitalis_Core) {
	core^ = {}
	core.mother = vt_make_mother()
	core.regulator = vt_make_default_regulator()
	core.next_op_id = 1
	core.generation = 1
}

vt_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 {
		sha2.update(&ctx, data)
	}
	sha2.final(&ctx, out[:])
	return out
}

vt_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0 ..< 32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}
