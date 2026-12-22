package prism

// ============================================================================
// PRISM · The Developmental Accessibility Observatory (Tag: Tempest)
// Strictly a read-only measuring instrument:
//   - Zero floating-point types or math (float_hits == 0).
//   - Zero `do` keyword in src/ (do_hits == 0).
//   - Zero bright-Eye imports (bright_eye_hits == 0).
//   - Zero heap allocations during steady-state chamber sweeps (0 warm allocs).
//   - Zero mutations to any observed organism (pre/post SHA-256 identical).
//   - Authority: proposed / Qualification: HOLD (ai_only_self_audit).
// ============================================================================

import "core:crypto/sha2"
import "core:math/bits"

PRISM_POLICY_ID  :: u32(0x5052_0001)
PRISM_MAGIC      :: u32(0x5052_0001)

// Chamber IDs
PRISM_CH_P0      :: u8(0)
PRISM_CH_P1      :: u8(1)
PRISM_CH_P2      :: u8(2)
PRISM_CH_P3      :: u8(3)
PRISM_CH_P4      :: u8(4)
PRISM_CH_P5      :: u8(5)
PRISM_CH_P6      :: u8(6)
PRISM_CH_LIVE_GW :: u8(7)
PRISM_CH_LIVE_FG :: u8(8)

// Specimen kinds
PRISM_SK_FIXED_BASIS   :: u8(0)
PRISM_SK_REV_LENS      :: u8(1)
PRISM_SK_SPARE_FRAME   :: u8(2)
PRISM_SK_CHARGED_FRAME :: u8(3)
PRISM_SK_GW_ONLY       :: u8(4)
PRISM_SK_GW_ECHO       :: u8(5)
PRISM_SK_GW_CS         :: u8(6)
PRISM_SK_COLD_H_BANK   :: u8(7)

// Mode flags for PRISM_Thermo_Step_32
PRISM_MF_IN_PLACE_COMP   :: u16(1 << 0)
PRISM_MF_COLD_H_BANK     :: u16(1 << 1)
PRISM_MF_RENEWAL_EVENT   :: u16(1 << 2)
PRISM_MF_HYSTERESIS_PAIR :: u16(1 << 3)

// One cache-line summary of an organism state S (64 B exact, #align(64), zero padding).
PRISM_Profile_Receipt_64 :: struct #align(64) {
	magic_ver:        u32, // 0..4   (0x5052_0001)
	chamber_id:       u8,  // 4
	specimen_kind:    u8,  // 5
	dim_n:            u8,  // 6
	belnap_status:    u8,  // 7      (0=Unknown, 1=Verified, 2=Refuted, 3=Contested)
	pop_total:        u32, // 8..12
	finite_reachable: u32, // 12..16
	vol_b_low:        u32, // 16..20
	vol_b_high:       u32, // 20..24
	total_rep_cost:   u64, // 24..32
	total_dev_cost:   u64, // 32..40
	total_real_cost:  u64, // 40..48
	irrev_tax_max:    u16, // 48..50
	horizon_align:    i16, // 50..52
	dev_pressure:     u32, // 52..56
	custody_digest:   u64, // 56..64
}
#assert(size_of(PRISM_Profile_Receipt_64) == 64 && align_of(PRISM_Profile_Receipt_64) == 64)
#assert(offset_of(PRISM_Profile_Receipt_64, magic_ver) == 0)
#assert(offset_of(PRISM_Profile_Receipt_64, chamber_id) == 4)
#assert(offset_of(PRISM_Profile_Receipt_64, specimen_kind) == 5)
#assert(offset_of(PRISM_Profile_Receipt_64, dim_n) == 6)
#assert(offset_of(PRISM_Profile_Receipt_64, belnap_status) == 7)
#assert(offset_of(PRISM_Profile_Receipt_64, pop_total) == 8)
#assert(offset_of(PRISM_Profile_Receipt_64, finite_reachable) == 12)
#assert(offset_of(PRISM_Profile_Receipt_64, vol_b_low) == 16)
#assert(offset_of(PRISM_Profile_Receipt_64, vol_b_high) == 20)
#assert(offset_of(PRISM_Profile_Receipt_64, total_rep_cost) == 24)
#assert(offset_of(PRISM_Profile_Receipt_64, total_dev_cost) == 32)
#assert(offset_of(PRISM_Profile_Receipt_64, total_real_cost) == 40)
#assert(offset_of(PRISM_Profile_Receipt_64, irrev_tax_max) == 48)
#assert(offset_of(PRISM_Profile_Receipt_64, horizon_align) == 50)
#assert(offset_of(PRISM_Profile_Receipt_64, dev_pressure) == 52)
#assert(offset_of(PRISM_Profile_Receipt_64, custody_digest) == 56)

// One row of a P6 Developmental Thermodynamics Atlas (32 B exact, #align(16), zero padding).
PRISM_Thermo_Step_32 :: struct #align(16) {
	stage_idx:      u16, // 0..2
	regime_id:      u16, // 2..4
	mode_flags:     u16, // 4..6
	irrev_tax_step: u16, // 6..8
	irrev_tax_cum:  u16, // 8..10
	irrev_tax_sum:  u16, // 10..12
	dev_debt:       u16, // 12..14
	hysteresis_l1:  u16, // 14..16
	dev_pressure:   u32, // 16..20
	vol_at_half_n:  u32, // 20..24
	total_cost:     u32, // 24..28
	atlas_crc:      u32, // 28..32
}
#assert(size_of(PRISM_Thermo_Step_32) == 32 && align_of(PRISM_Thermo_Step_32) == 16)
#assert(offset_of(PRISM_Thermo_Step_32, stage_idx) == 0)
#assert(offset_of(PRISM_Thermo_Step_32, regime_id) == 2)
#assert(offset_of(PRISM_Thermo_Step_32, mode_flags) == 4)
#assert(offset_of(PRISM_Thermo_Step_32, irrev_tax_step) == 6)
#assert(offset_of(PRISM_Thermo_Step_32, irrev_tax_cum) == 8)
#assert(offset_of(PRISM_Thermo_Step_32, irrev_tax_sum) == 10)
#assert(offset_of(PRISM_Thermo_Step_32, dev_debt) == 12)
#assert(offset_of(PRISM_Thermo_Step_32, hysteresis_l1) == 14)
#assert(offset_of(PRISM_Thermo_Step_32, dev_pressure) == 16)
#assert(offset_of(PRISM_Thermo_Step_32, vol_at_half_n) == 20)
#assert(offset_of(PRISM_Thermo_Step_32, total_cost) == 24)
#assert(offset_of(PRISM_Thermo_Step_32, atlas_crc) == 28)

// 64 B Mother Constitutional Anchor (immutable across Cold-H)
PRISM_Mother_Constitutional_State :: struct #align(64) {
	policy_id:           u32,    // 0..4
	mother_baseline_cfg: u32,    // 4..8
	constitutional_salt: u64,    // 8..16
	zero_float_locked:   u8,     // 16
	read_only_observer:  u8,     // 17
	cold_h_integrity:    u8,     // 18
	mother_immutable:    u8,     // 19
	exact_rational:      u8,     // 20
	belnap_non_cancel:   u8,     // 21
	pad_u16:             u16,    // 22..24
	reserved:            [40]u8, // 24..64
}
#assert(size_of(PRISM_Mother_Constitutional_State) == 64 && align_of(PRISM_Mother_Constitutional_State) == 64)

// 64 B Cold-H Capsule
PRISM_Capsule_64 :: struct #align(64) {
	policy_id:         u32, // 0..4
	incarnation:       u32, // 4..8
	chambers_verified: u32, // 8..12
	profiles_emitted:  u32, // 12..16
	lineage_tag:       u64, // 16..24
	digest_lo:         u64, // 24..32
	digest_hi:         u64, // 32..40
	p4_distinct:       u32, // 40..44
	p6_triangle_runs:  u32, // 44..48
	live_mutations:    u32, // 48..52 (MUST remain 0!)
	pad_u32:           u32, // 52..56
	sweep_count:       u64, // 56..64
}
#assert(size_of(PRISM_Capsule_64) == 64 && align_of(PRISM_Capsule_64) == 64)

// Exact reduced rational in i128 (zero floats!)
Rational_I128 :: struct {
	num: i128,
	den: i128, // always > 0
}

// Compact Observatory Core (<= 32 KiB exact budget!)
PRISM_Observatory_Core :: struct #align(64) {
	mother_hash:  [32]u8,
	profiles:     [24]PRISM_Profile_Receipt_64, // 1,536 B
	n_profiles:   u32,
	n_thermo:     u32,
	thermo_steps: [32]PRISM_Thermo_Step_32,     // 1,024 B
	sweep_count:  u64,
	// Scratch buffers for P0..P6 (zero heap allocs during sweeps!)
	hist_fixed:   [16]u32,
	hist_lens:    [16]u32,
	hist_frame:   [16]u32,
	p4_sigs:      [256]u64,                     // 2,048 B
	p4_nxt:       [256]u8,
	p4_out:       [256]u8,
	p4_tier:      [256]u8,
	p6_prof_a:    [64]u8,
	p6_prof_b:    [64]u8,
	p6_prof_c:    [64]u8,
	p6_prof_d:    [64]u8,
	p6_lens_pool: [4][64]u8,
	pad_end:      [64]u8,
}
#assert(size_of(PRISM_Observatory_Core) <= 32768)

// ---- Bit / integer / rational / hash helpers ----

pr_pop16 :: #force_inline proc "contextless" (x: u16) -> int {
	return int(bits.count_ones(x))
}

pr_ctz16 :: #force_inline proc "contextless" (x: u16) -> int {
	return int(bits.trailing_zeros(x))
}

pr_iabs128 :: #force_inline proc "contextless" (x: i128) -> i128 {
	return -x if x < 0 else x
}

pr_gcd_i128 :: proc "contextless" (a_in, b_in: i128) -> i128 {
	a := pr_iabs128(a_in)
	b := pr_iabs128(b_in)
	for b != 0 {
		t := a % b
		a = b
		b = t
	}
	return a if a > 0 else 1
}

pr_rat_make :: proc "contextless" (num, den: i128) -> Rational_I128 {
	if den == 0 { return Rational_I128{0, 1} }
	n, d := num, den
	if d < 0 { n = -n; d = -d }
	g := pr_gcd_i128(n, d)
	return Rational_I128{n / g, d / g}
}

pr_rat_add :: proc "contextless" (a, b: Rational_I128) -> Rational_I128 {
	g := pr_gcd_i128(a.den, b.den)
	return pr_rat_make(a.num * (b.den / g) + b.num * (a.den / g), (a.den / g) * b.den)
}

pr_rat_sub :: proc "contextless" (a, b: Rational_I128) -> Rational_I128 {
	return pr_rat_add(a, Rational_I128{-b.num, b.den})
}

pr_rat_mul :: proc "contextless" (a, b: Rational_I128) -> Rational_I128 {
	g1 := pr_gcd_i128(a.num, b.den)
	g2 := pr_gcd_i128(b.num, a.den)
	return pr_rat_make((a.num / g1) * (b.num / g2), (a.den / g2) * (b.den / g1))
}

pr_rat_div :: proc "contextless" (a, b: Rational_I128) -> Rational_I128 {
	return pr_rat_mul(a, Rational_I128{b.den, b.num})
}

pr_rat_eq :: #force_inline proc "contextless" (a, b: Rational_I128) -> bool {
	return a.num == b.num && a.den == b.den
}

// Compute floor(num * 10000 / den) for deterministic basis-point display (zero floats).
pr_rat_to_bps :: #force_inline proc "contextless" (r: Rational_I128) -> i64 {
	return i64((r.num * 10000) / r.den)
}

pr_comb :: proc "contextless" (n, k: int) -> i64 {
	if k < 0 || k > n { return 0 }
	kk := k
	if kk > n - kk { kk = n - kk }
	res: i64 = 1
	for i in 1..=kk {
		res = (res * i64(n - kk + i)) / i64(i)
	}
	return res
}

pr_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off]     = u8(v)
	dst[off + 1] = u8(v >> 8)
	dst[off + 2] = u8(v >> 16)
	dst[off + 3] = u8(v >> 24)
}

pr_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 { dst[off + i] = u8(v >> uint(i * 8)) }
}

pr_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off + 1]) << 8) | (u32(src[off + 2]) << 16) | (u32(src[off + 3]) << 24)
}

pr_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0..<8 { v |= u64(src[off + i]) << uint(i * 8) }
	return v
}

pr_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

pr_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

pr_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}

pr_make_mother :: proc "contextless" () -> PRISM_Mother_Constitutional_State {
	return PRISM_Mother_Constitutional_State{
		policy_id           = PRISM_POLICY_ID,
		mother_baseline_cfg = 0x0001_003F,
		constitutional_salt = 0x5EED_5052_CA11_2026,
		zero_float_locked   = 1,
		read_only_observer  = 1,
		cold_h_integrity    = 1,
		mother_immutable    = 1,
		exact_rational      = 1,
		belnap_non_cancel   = 1,
	}
}

pr_mother_sha256 :: proc(m: ^PRISM_Mother_Constitutional_State) -> [32]u8 {
	raw := ([^]u8)(m)[:size_of(PRISM_Mother_Constitutional_State)]
	return pr_sha256_bytes(raw)
}

pr_capsule_sha256 :: proc(c: ^PRISM_Capsule_64) -> [32]u8 {
	raw := ([^]u8)(c)[:size_of(PRISM_Capsule_64)]
	return pr_sha256_bytes(raw)
}

PRISM_Rng :: struct {
	s: u64,
}

pr_rng_seed :: #force_inline proc "contextless" (seed: u64) -> PRISM_Rng {
	return PRISM_Rng{s = seed * 0x9e37_79b9_7f4a_7c15 + 0xbf58_476d_1ce4_e5b9}
}

pr_rng_u64 :: #force_inline proc "contextless" (r: ^PRISM_Rng) -> u64 {
	r.s += 0x9e37_79b9_7f4a_7c15
	z := r.s
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

// ---- Exact GF(2) Matrix Operations (up to n = 12, row-packed u16!) ----
PRISM_GF2_Mat :: struct {
	rows: [12]u16,
	n:    int,
}

pr_gf2_eye :: proc "contextless" (n: int) -> PRISM_GF2_Mat {
	m: PRISM_GF2_Mat
	m.n = n
	for i in 0..<n { m.rows[i] = u16(1) << uint(i) }
	return m
}

pr_gf2_eq :: proc "contextless" (a, b: PRISM_GF2_Mat) -> bool {
	if a.n != b.n { return false }
	for i in 0..<a.n {
		if a.rows[i] != b.rows[i] { return false }
	}
	return true
}

pr_gf2_mul :: proc "contextless" (a, b: PRISM_GF2_Mat) -> PRISM_GF2_Mat {
	c: PRISM_GF2_Mat
	c.n = a.n
	for i in 0..<a.n {
		row: u16 = 0
		ai := a.rows[i]
		for k in 0..<a.n {
			if ((ai >> uint(k)) & 1) != 0 {
				row ~= b.rows[k]
			}
		}
		c.rows[i] = row
	}
	return c
}

pr_gf2_transpose :: proc "contextless" (a: PRISM_GF2_Mat) -> PRISM_GF2_Mat {
	t: PRISM_GF2_Mat
	t.n = a.n
	for i in 0..<a.n {
		for j in 0..<a.n {
			if ((a.rows[i] >> uint(j)) & 1) != 0 {
				t.rows[j] |= u16(1) << uint(i)
			}
		}
	}
	return t
}

pr_gf2_apply_vec :: #force_inline proc "contextless" (m: PRISM_GF2_Mat, a: u16) -> u16 {
	out: u16 = 0
	for i in 0..<m.n {
		if (pr_pop16(m.rows[i] & a) & 1) != 0 {
			out |= u16(1) << uint(i)
		}
	}
	return out
}

pr_gf2_inv :: proc "contextless" (g: PRISM_GF2_Mat) -> (inv: PRISM_GF2_Mat, ok: bool) {
	n := g.n
	lhs := g.rows
	rhs: [12]u16
	for i in 0..<n { rhs[i] = u16(1) << uint(i) }
	for col in 0..<n {
		piv := -1
		for r in col..<n {
			if ((lhs[r] >> uint(col)) & 1) != 0 { piv = r; break }
		}
		if piv < 0 { return inv, false }
		lhs[col], lhs[piv] = lhs[piv], lhs[col]
		rhs[col], rhs[piv] = rhs[piv], rhs[col]
		for r in 0..<n {
			if r != col && ((lhs[r] >> uint(col)) & 1) != 0 {
				lhs[r] ~= lhs[col]
				rhs[r] ~= rhs[col]
			}
		}
	}
	inv.n = n
	inv.rows = rhs
	return inv, true
}

pr_gf2_make_row_inv :: proc "contextless" (a_mask: u16, n: int) -> PRISM_GF2_Mat {
	m := pr_gf2_eye(n)
	if a_mask == 0 { return m }
	p := pr_ctz16(a_mask)
	m.rows[p] = a_mask
	return m
}

pr_gf2_order :: proc "contextless" (g: PRISM_GF2_Mat, max_ord: int = 64) -> int {
	eye := pr_gf2_eye(g.n)
	cur := g
	for ord in 1..=max_ord {
		if pr_gf2_eq(cur, eye) { return ord }
		cur = pr_gf2_mul(cur, g)
	}
	return -1
}

pr_gf2_rand_invertible :: proc "contextless" (r: ^PRISM_Rng, n: int) -> PRISM_GF2_Mat {
	mask := u16((1 << uint(n)) - 1)
	for {
		m: PRISM_GF2_Mat
		m.n = n
		for i in 0..<n { m.rows[i] = u16(pr_rng_u64(r)) & mask }
		if _, ok := pr_gf2_inv(m); ok { return m }
	}
}

pr_core_reset :: proc "contextless" (core: ^PRISM_Observatory_Core, m_hash: [32]u8) {
	core^ = {}
	core.mother_hash = m_hash
}

pr_emit_profile :: proc "contextless" (core: ^PRISM_Observatory_Core, rec: PRISM_Profile_Receipt_64) {
	if int(core.n_profiles) < len(core.profiles) {
		core.profiles[core.n_profiles] = rec
		core.n_profiles += 1
	}
}

pr_emit_thermo :: proc "contextless" (core: ^PRISM_Observatory_Core, st: PRISM_Thermo_Step_32) {
	if int(core.n_thermo) < len(core.thermo_steps) {
		core.thermo_steps[core.n_thermo] = st
		core.n_thermo += 1
	}
}
