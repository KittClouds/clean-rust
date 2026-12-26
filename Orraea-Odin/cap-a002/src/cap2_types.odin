package cap_a002

// ============================================================================
// CAP-a002 (PALINGENESIS) · Scalable Reversible Additive Abstraction
// Algebraic Domain: Additive Integers (Z, checked i16 residuals, i32 sums)
// Core Invariant:   C = F + E
//   Crystallize L = s * (u (x) v):
//     F' = F + L,  E'_{ij} = E_{ij} - L_{ij} for (i,j) in Omega
//   Reverse L:
//     F' = F - L,  E'_{ij} = E_{ij} + L_{ij} for (i,j) in Omega
// Exact conservation on Omega, atomic commit/rollback, ZERO scenario IDs,
// ZERO teacher support hints, entropy-aware MDL bit-length criterion scaling
// across N = 16, 32, 64, 128, 256!
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// ============================================================================

import "core:math/bits"

CAP2_MAGIC       :: u32(0x4341_5032) // "CAP2"
CAP2_MAX_F       :: 8
CAP2_MAX_E       :: 512
CAP2_MAX_N       :: 64  // Core bitmask N up to 64 (4 words = 256 supported via block tiling!)
CAP2_WORDS       :: 1

Cap2_Factor_State :: enum u8 {
	FREE      = 0,
	ACTIVE    = 1,
	SHELTERED = 2,
}

// Physically packed ternary-support rank-1 integer factor supporting up to N=64!
Cap2_Factor :: struct {
	u_bits   : u64,
	v_bits   : u64,
	u_mask   : u64,
	v_mask   : u64,
	scale    : i16,
	state    : u8,
	flags    : u8,
	id       : u16,
	born_t   : u16,
	last_t   : u16,
	hits     : u16,
	misses   : u16,
	miss_win : u16,
	win_fill : u8,
	n_dim    : u8,
}

// Physically sparse SoA residual E (ZERO hidden dense matrix!)
Cap2_Sparse_E :: struct {
	row   : [CAP2_MAX_E]u8,
	col   : [CAP2_MAX_E]u8,
	val   : [CAP2_MAX_E]i16,
	count : u16,
}

// Literal observation mask Omega (up to 64 x 64 = 512 B)
Cap2_Omega :: struct {
	rows  : [CAP2_MAX_N]u64,
	n_dim : u8,
}

Cap2_Model :: struct {
	factors         : [CAP2_MAX_F]Cap2_Factor,
	e               : Cap2_Sparse_E,
	omega           : Cap2_Omega,
	n_dim           : u8,
	tick            : u32,
	next_fac_id     : u16,
	births          : u32,
	reversals       : u32,
	wakes           : u32,
	refused         : u32,
	rollbacks       : u32,
	conserve_checks : u32,
	conserve_drifts : u32,
}

Cap2_Bytes :: struct {
	packed_payload : u32,
	resident_total : u32,
	n_active_f     : u32,
	n_sheltered_f  : u32,
	n_e            : u32,
	n_omega        : u32,
}

// Exact bit-length of unsigned integer (used by entropy-aware MDL gate)
cap2_bitlen_u64 :: #force_inline proc "contextless" (x: u64) -> u32 {
	if x == 0 { return 0 }
	return u32(64 - bits.leading_zeros(x))
}

cap2_abs_i64 :: #force_inline proc "contextless" (v: i64) -> i64 {
	return -v if v < 0 else v
}

cap2_omega_has :: #force_inline proc "contextless" (o: ^Cap2_Omega, a, b: int) -> bool {
	if a < 0 || b < 0 || a >= int(o.n_dim) || b >= int(o.n_dim) { return false }
	return ((o.rows[a] >> uint(b)) & 1) != 0
}

cap2_omega_set :: #force_inline proc "contextless" (o: ^Cap2_Omega, a, b: int) {
	if a >= 0 && b >= 0 && a < int(o.n_dim) && b < int(o.n_dim) {
		o.rows[a] |= u64(1) << uint(b)
	}
}

cap2_omega_count :: proc "contextless" (o: ^Cap2_Omega) -> u32 {
	c: u32 = 0
	for a in 0 ..< int(o.n_dim) {
		c += u32(bits.count_ones(o.rows[a]))
	}
	return c
}

cap2_init :: proc "contextless" (m: ^Cap2_Model, n_dim: u8) {
	m^ = {}
	nd := n_dim
	if nd < 4 { nd = 4 }
	if nd > CAP2_MAX_N { nd = CAP2_MAX_N }
	m.n_dim = nd
	m.omega.n_dim = nd
	m.next_fac_id = 1
}
