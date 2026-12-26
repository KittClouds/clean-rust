package cap_frozen

// ============================================================================
// CAP-FROZEN (Conservative Abstraction Plasticity) · Conservative Abstraction Plasticity (CAP)
//
// Core invariant:
//   C = F + E
//   Crystallize L = s * (u (x) v):
//     F' = F + L
//     E'_{ij} = E_{ij} - L_{ij}  for (i, j) in Omega
//     E'_{ij} = 0                for (i, j) not in Omega
//   Reverse / Uncrystallize L:
//     F' = F - L
//     E'_{ij} = E_{ij} + L_{ij}  for (i, j) in Omega
//   Both transforms preserve P_Omega(F' + E') == P_Omega(F + E) with 0 drift.
//
// Zero dense [16][16] array anywhere in Cap_Model.
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// Live donor: credit/src (crd_clamp) — genuinely consumed on every update.
// ============================================================================

CAP_N          :: 16
CAP_MAX_E      :: 256
CAP_MAX_F      :: 8
CAP_SEEDS      :: 16
CAP_FAC_PACK_B :: 10 // u_bits(2) + v_bits(2) + u_mask(2) + v_mask(2) + scale(2)
CAP_ENT_PACK_B :: 3  // idx(1) + val(2)
CAP_OMG_PACK_B :: 32 // [16]u16 literal observation mask

CAP_MAGIC_VERSION :: u32(0x4341_5003) // "CAP\x03"

Cap_Factor_State :: enum u8 {
	FREE      = 0,
	ACTIVE    = 1,
	SHELTERED = 2,
}

Cap_Arm :: enum u8 {
	DIRECT_SPARSE    = 0,
	JOINT_LR_SPARSE  = 1,
	BATCH_L1_CRYST   = 2,
	ONLINE_MDL_CRYST = 3,
	ONLINE_CAP_FULL  = 4,
}

CAP_NUM_ARMS :: 5

Cap_Scenario :: enum u8 {
	S1_SHARED_LAW_EXC       = 0,
	S2_PURE_NOISE_REFUSE    = 1,
	S3_OVERLAPPING_RANK3    = 2,
	S4_MIGRATING_EXCEPTIONS = 3,
	S5_FACTOR_CHANGE_REV    = 4,
	S6_RECURRING_LAW_WAKE   = 5,
}

CAP_NUM_SCENARIOS :: 6

// Physically packed ternary-support rank-1 integer factor:
//   L(a, b) = scale * u(a) * v(b)
//   where u(a) = 0 if u_mask bit a == 0, else (+1 if u_bits bit a == 1 else -1).
Cap_Factor :: struct {
	u_bits: u16, // 0
	v_bits: u16, // 2
	u_mask: u16, // 4
	v_mask: u16, // 6
	scale:  i16, // 8 (positive magnitude)
	state:  u8,  // 10 (Cap_Factor_State)
	flags:  u8,  // 11
	id:     u16, // 12
	born_t: u16, // 14
	last_t: u16, // 16
	hits:   u16, // 18
	misses: u16, // 20
	// Rolling contradiction window (16 most recent relevant ticks: 1 = hurt, 0 = helped)
	miss_win: u16, // 22
	win_fill: u8,  // 24
	pad0:     u8,  // 25
} // 26 B exact

#assert(size_of(Cap_Factor) == 26)

// Physically packed SoA sparse residual E (ZERO hidden dense [16][16] array!).
Cap_Sparse_E :: struct {
	idx:   [CAP_MAX_E]u8,  // (row << 4) | col
	val:   [CAP_MAX_E]i16, // nonzero residual value
	count: u16,            // live entries in [0, count)
} // 770 B exact

#assert(size_of(Cap_Sparse_E) == 770)

// Literal observation mask Omega (16 rows x 16 bits = 32 B exact).
Cap_Omega :: struct {
	rows: [CAP_N]u16,
}

#assert(size_of(Cap_Omega) == 32)

// Baseline-only general integer low-rank state for competent JOINT_LR_SPARSE arm.
CAP_JLR_RANK :: 3
Cap_Joint_LR :: struct {
	dq: [CAP_JLR_RANK][CAP_N]i16, // 96 B
	dk: [CAP_JLR_RANK][CAP_N]i16, // 96 B
} // 192 B exact

#assert(size_of(Cap_Joint_LR) == 192)

// Full CAP model state (no hidden dense matrix anywhere!).
Cap_Model :: struct {
	factors:         [CAP_MAX_F]Cap_Factor, // 208 B
	e:               Cap_Sparse_E,          // 770 B
	omega:           Cap_Omega,             // 32 B
	tick:            u16,                   // 2 B
	next_fac_id:     u16,                   // 2 B
	// Telemetry counters
	births:          u32,
	reversals:       u32,
	wakes:           u32,
	refused:         u32,
	conserve_checks: u32,
	conserve_drifts: u32,
}

// 64-byte cache-line-aligned receipt with bijective origin chaining.
Cap_Receipt_64 :: struct #align(64) {
	magic_ver:    u32, // 0
	scenario_id:  u8,  // 4
	arm_id:       u8,  // 5
	active_f:     u8,  // 6
	sheltered_f:  u8,  // 7
	n_e:          u32, // 8
	packed_bytes: u32, // 12
	unseen_sum:   u64, // 16
	train_sum:    u64, // 24
	exc_sum:      u64, // 32
	drifts:       u32, // 40
	reversals:    u32, // 44
	wakes:        u32, // 48
	births:       u32, // 52
	origin_root:  u64, // 56
}

#assert(size_of(Cap_Receipt_64) == 64 && align_of(Cap_Receipt_64) == 64)

Cap_Bytes :: struct {
	packed_payload: u32, // active F * 10 + n_E * 3 + 32 (used by Byte-MDL gate)
	active_res:     u32, // active F * size_of(Cap_Factor) + n_E * 3 + 32 + 4
	total_struct:   u32, // literal size_of(Cap_Model) or Joint_LR + E + Omega
	n_active_f:     u32,
	n_sheltered_f:  u32,
	n_e:            u32,
	n_omega:        u32,
}

// Exact per-(scenario, arm) aggregated telemetry across ALL 16 paired seeds.
Cap_Agg_Report :: struct {
	scenario:        Cap_Scenario,
	arm:             Cap_Arm,
	seeds:           u32,
	tr_sum:          u64,
	tr_n:            u64,
	un_sum:          u64,
	un_n:            u64,
	ex_sum:          u64,
	ex_n:            u64,
	// Phase-specific held-out/live tracking (for S4/S5/S6)
	p1_un_sum:       u64,
	p1_un_n:         u64,
	p2_un_sum:       u64,
	p2_un_n:         u64,
	p3_un_sum:       u64,
	p3_un_n:         u64,
	packed_b_sum:    u64,
	resident_b_sum:  u64,
	struct_b:        u32,
	n_e_sum:         u64,
	active_f_sum:    u64,
	sheltered_f_sum: u64,
	births_sum:      u64,
	reversals_sum:   u64,
	wakes_sum:       u64,
	refused_sum:     u64,
	checks_sum:      u64,
	drifts_sum:      u64,
	receipt:         Cap_Receipt_64,
}

// Deterministic SplitMix64 PRNG (zero floats, zero div/mod).
cap_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

cap_chain_root :: #force_inline proc "contextless" (prev: u64, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

cap_popcount16 :: #force_inline proc "contextless" (x: u16) -> u32 {
	v := u32(x)
	v -= (v >> 1) & 0x5555
	v = (v & 0x3333) + ((v >> 2) & 0x3333)
	v = (v + (v >> 4)) & 0x0F0F
	v += v >> 8
	return v & 0x1F
}

cap_abs_i64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	return -x if x < 0 else x
}

cap_omega_has :: #force_inline proc "contextless" (omg: ^Cap_Omega, a, b: int) -> bool {
	return (omg.rows[a] & (u16(1) << u16(b))) != 0
}

cap_omega_set :: #force_inline proc "contextless" (omg: ^Cap_Omega, a, b: int) {
	omg.rows[a] |= u16(1) << u16(b)
}

cap_omega_count :: proc "contextless" (omg: ^Cap_Omega) -> u32 {
	s: u32 = 0
	for a in 0..<CAP_N { s += cap_popcount16(omg.rows[a]) }
	return s
}

// Non-checkerboard deterministic split of (a, b) into {0, 1} for in-Omega prequential MDL.
// Zero test leakage: operates strictly on observed pairs in Omega.
cap_split_half :: #force_inline proc "contextless" (a, b: int) -> u64 {
	x := u64((a << 4) | b) ~ 0xA5
	x = (x ~ (x >> 3)) * 0x9E37_79B9_7F4A_7C15
	return (x >> 63) & 1
}
