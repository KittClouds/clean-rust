package aeon_c1

// ── Project ÆON C1-00..C1-04 · Canonical Experiment-Program Struct ABI ──────
// Zero floating-point types or arithmetic anywhere in aeon_c1.
// Zero specialist bright-Ocelli imports.

Aeon_Verdict :: enum u8 {
	Allow_Touch_Gated_Cross       = 0,
	Safe_Retreat                  = 1,
	Refuse_Uncertified_Instrument = 2,
	Dismiss_To_Dormant            = 3,
	Reactivate_From_Dormant       = 4,
}

AUTH_FLAT_UNANCHORED    :: u8(0)
AUTH_TOUCH_GATED_FILTER :: u8(1)
AUTH_CERTIFIED_CONTAINED :: u8(2) // Never minted from finite empirical calibration alone!

SLOT_GAMMA :: u8(1 << 0)
SLOT_PI    :: u8(1 << 1)
SLOT_D     :: u8(1 << 2)
SLOT_V     :: u8(1 << 3)
SLOT_R     :: u8(1 << 4)
SLOT_GVR   :: u8(SLOT_GAMMA | SLOT_V | SLOT_R)

CONTAIN_WAIT    :: u8(1 << 0)
CONTAIN_FRAGILE :: u8(1 << 1)

SIDE_FX_WINDOW_MISS  :: u8(1 << 0)
SIDE_FX_FRAGILE_BRK  :: u8(1 << 1)

// 32 B exact: physically separates competence, coverage, and authority (Law I!).
Eye_Card_32 :: struct #align(32) {
	dep_sig_64:          u64, // 0..8
	competence_ok:       u16, // 8..10
	competence_err:      u16, // 10..12
	consec_rej:          u16, // 12..14
	foregone_di:         u16, // 14..16
	clean_run:           u16, // 16..18
	cost_unit:           u16, // 18..20
	audit_cadence:       u16, // 20..22
	gen_epoch:           u16, // 22..24
	coverage_phase_mask: u8,  // 24 (enforced in code!)
	coverage_cliff_hits: u8,  // 25
	authority_tier:      u8,  // 26 (AUTH_*)
	side_fx_flags:       u8,  // 27
	dormant:             u8,  // 28
	_pad:                [3]u8, // 29..32
}

#assert(size_of(Eye_Card_32) == 32)
#assert(align_of(Eye_Card_32) == 32)

// 64 B exact: Experiment Program F = (Gamma, Pi, D, V, R).
Experiment_Program_Hdr_64 :: struct #align(64) {
	cold_m5_handle:     u64, // 0..8
	obstruction_digest: u64, // 8..16
	pi_t_breakeven_num: i64, // 16..24
	pi_t_breakeven_den: i64, // 24..32
	bytes_gvr:          u16, // 32..34
	bytes_d:            u16, // 34..36
	bytes_pi:           u16, // 36..38
	dep_group_id:       u16, // 38..40
	slot_flags:         u8,  // 40
	gvr_pinned:         u8,  // 41
	contain_flags:      u8,  // 42
	stationarity:       u8,  // 43 (0=unknown, 1=verified_stationary, 2=drifted)
	prog_id:            u32, // 44..48
	gen_epoch:          u32, // 48..52
	recal_cost:         u16, // 52..54
	resynth_cost:       u16, // 54..56
	page_cost:          u16, // 56..58
	dormant_state:      u8,  // 58
	_pad:               u8,  // 59
	flags:              u32, // 60..64
}

#assert(size_of(Experiment_Program_Hdr_64) == 64)
#assert(align_of(Experiment_Program_Hdr_64) == 64)

Aeon_Core_State :: struct #align(64) {
	incarnation:      u32,
	warp_gen:         u32,
	pi_t_x8:          i64,
	eyes:             [8]Eye_Card_32,
	programs:         [8]Experiment_Program_Hdr_64,
	eye_count:        u32,
	prog_count:       u32,
	total_deaths:     u64,
	total_audits:     u64,
}

#assert(size_of(Aeon_Core_State) <= 16384)
#assert(align_of(Aeon_Core_State) == 64)

@(private)
ae_rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x = x ~ (x >> 12)
	x = x ~ (x << 25)
	x = x ~ (x >> 27)
	s^ = x
	return x * 2685821657736338717
}

@(private)
ae_gcd :: proc "contextless" (a, b: int) -> int {
	x := a if a >= 0 else -a
	y := b if b >= 0 else -b
	for y != 0 {
		x, y = y, x % y
	}
	return x
}

@(private)
ae_lcm :: proc "contextless" (a, b: int) -> int {
	if a == 0 || b == 0 do return 0
	return (a / ae_gcd(a, b)) * b
}

@(private)
ae_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	for i in 0..<4 do dst[off + i] = u8(v >> uint(i * 8))
}
@(private)
ae_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> (v: u32) {
	for i in 0..<4 do v |= u32(src[off + i]) << uint(i * 8)
	return v
}
@(private)
ae_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 do dst[off + i] = u8(v >> uint(i * 8))
}
@(private)
ae_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> (v: u64) {
	for i in 0..<8 do v |= u64(src[off + i]) << uint(i * 8)
	return v
}
