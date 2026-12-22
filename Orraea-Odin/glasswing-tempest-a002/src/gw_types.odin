package glasswing_tempest_a002

// Glasswing Tempest (v3 + v4) in pure integer Odin.
// Follows Seeker Jingleton / MALLABOR-a002 conventions:
//   - Zero floats, zero heap allocation inside learners, zero edits to frozen roots.
//   - Exact #assert on ABI sizes, alignments, and field offsets.
//   - Exact C++17 arithmetic parity for xorshift32, combinatoric indices, and integer divisions.
//   - Scientific passing gate: NONE. Authority: proposed / HOLD (ai_only_self_audit).

import "core:crypto/sha2"
import "core:math/bits"

GW_POLICY_ID  :: u32(0x4757_0001)
GW_D          :: 24
GW_N          :: 12
GW_L          :: 10
GW_S          :: 24
GW_PAIRS      :: GW_D * (GW_D - 1) / 2                         // 276
GW_TRIPLES    :: GW_D * (GW_D - 1) * (GW_D - 2) / 6            // 2024
GW_QUADS      :: GW_D * (GW_D - 1) * (GW_D - 2) * (GW_D - 3) / 24 // 10626
GW_TOP_F      :: 8
GW_SHORT_T    :: GW_TOP_F * (GW_TOP_F - 1) * (GW_TOP_F - 2) / 6 // 56

// Seeker-style 64-byte Mother Constitutional Anchor (immutable across Cold-H).
GW_Mother_Constitutional_State :: struct #align(64) {
	policy_id:           u32,    // 0..4
	mother_baseline_cfg: u32,    // 4..8 (packed version/budget flags)
	constitutional_salt: u64,    // 8..16
	zero_float_locked:   u8,     // 16
	belnap_non_cancel:   u8,     // 17
	cold_h_integrity:    u8,     // 18
	mother_immutable:    u8,     // 19
	reserved:            [44]u8, // 20..64
}
#assert(size_of(GW_Mother_Constitutional_State) == 64 && align_of(GW_Mother_Constitutional_State) == 64)

// Seeker-style 64-byte Cold-H Capsule for Glasswing lineage continuity.
GW_Capsule_64 :: struct #align(64) {
	knob_packed:      u32,   // 0..4 (policy knobs: bal_init, use_fb, use_shelter, use_second, smith_active, ...)
	skill_slots:      [4]u8, // 4..8 (active operator class IDs cached in shelter)
	skill_cap:        u8,    // 8
	skill_cnt:        u8,    // 9
	faculty_flags:    u16,   // 10..12
	incarnation:      u32,   // 12..16
	policy_id:        u32,   // 16..20
	shifts:           u32,   // 20..24
	ticks_trained:    u32,   // 24..28
	etho_events:      u32,   // 28..32
	lineage_tag:      u64,   // 32..40
	seq:              u32,   // 40..44
	shelter_count:    u32,   // 44..48
	env_history_mask: u64,   // 48..56
	reserved:         [8]u8, // 56..64
}
#assert(size_of(GW_Capsule_64) == 64 && align_of(GW_Capsule_64) == 64)

// 32-byte replayable ethogram event record (matches MALLABOR-a002 ML2_Event_32 layout).
GW_Event_32 :: struct #align(32) {
	tick:         u32, // 0..4
	actor_id:     u8,  // 4
	arena_id:     u8,  // 5
	action_kind:  u8,  // 6
	prov_kind:    u8,  // 7
	obs_hash:     u16, // 8..10
	mark_val:     i16, // 10..12
	cost_delta:   u16, // 12..14
	flags:        u16, // 14..16
	mem_used:     u16, // 16..18
	pad_u16:      u16, // 18..20
	extra:        u32, // 20..24
	state_digest: u64, // 24..32
}
#assert(size_of(GW_Event_32) == 32 && align_of(GW_Event_32) == 32)

// Bit ops mapped directly to Odin intrinsics via math/bits (SWAR-equivalent, zero float).
gw_pop32 :: #force_inline proc "contextless" (x: u32) -> int {
	return int(bits.count_ones(x))
}

gw_ctz32 :: #force_inline proc "contextless" (x: u32) -> int {
	return int(bits.trailing_zeros(x))
}

gw_iabs32 :: #force_inline proc "contextless" (x: i32) -> i32 {
	return -x if x < 0 else x
}

gw_iabs64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	return -x if x < 0 else x
}

gw_put_u16 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u16) {
	dst[off]     = u8(v)
	dst[off + 1] = u8(v >> 8)
}

gw_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off]     = u8(v)
	dst[off + 1] = u8(v >> 8)
	dst[off + 2] = u8(v >> 16)
	dst[off + 3] = u8(v >> 24)
}

gw_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 {
		dst[off + i] = u8(v >> uint(i * 8))
	}
}

gw_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off + 1]) << 8) | (u32(src[off + 2]) << 16) | (u32(src[off + 3]) << 24)
}

gw_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0..<8 {
		v |= u64(src[off + i]) << uint(i * 8)
	}
	return v
}

gw_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

gw_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 {
		sha2.update(&ctx, data)
	}
	sha2.final(&ctx, out[:])
	return out
}

gw_make_mother :: proc "contextless" () -> GW_Mother_Constitutional_State {
	return GW_Mother_Constitutional_State{
		policy_id           = GW_POLICY_ID,
		mother_baseline_cfg = 0x0001_000F,
		constitutional_salt = 0x5EED_4757_CA11_2026,
		zero_float_locked   = 1,
		belnap_non_cancel   = 1,
		cold_h_integrity    = 1,
		mother_immutable    = 1,
	}
}

gw_mother_sha256 :: proc(m: ^GW_Mother_Constitutional_State) -> [32]u8 {
	raw := ([^]u8)(m)[:size_of(GW_Mother_Constitutional_State)]
	return gw_sha256_bytes(raw)
}

gw_capsule_digest :: proc(c: ^GW_Capsule_64) -> [32]u8 {
	raw := ([^]u8)(c)[:size_of(GW_Capsule_64)]
	return gw_sha256_bytes(raw)
}

gw_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}

// Combinatorial indexers (exact lexicographic order, verified by exhaustive tests).
gw_pair_index :: #force_inline proc "contextless" (a_in, b_in: int) -> int {
	a, b := a_in, b_in
	if a > b { a, b = b, a }
	return (a * (2 * GW_D - a - 1)) / 2 + b - a - 1
}

gw_triple_index :: #force_inline proc "contextless" (a_in, b_in, c_in: int) -> int {
	a, b, c := a_in, b_in, c_in
	if a > b { a, b = b, a }
	if b > c { b, c = c, b }
	if a > b { a, b = b, a }
	r0 := GW_D - 1 - a
	r1 := GW_D - 1 - b
	r2 := GW_D - 1 - c
	c3 := (r0 * (r0 - 1) * (r0 - 2)) / 6 if r0 >= 3 else 0
	c2 := (r1 * (r1 - 1)) / 2 if r1 >= 2 else 0
	return (GW_TRIPLES - 1) - (c3 + c2 + r2)
}

gw_quad_index :: #force_inline proc "contextless" (a_in, b_in, c_in, d_in: int) -> int {
	a, b, c, d := a_in, b_in, c_in, d_in
	if a > b { a, b = b, a }
	if c > d { c, d = d, c }
	if a > c { a, c = c, a }
	if b > d { b, d = d, b }
	if b > c { b, c = c, b }
	r0 := GW_D - 1 - a
	r1 := GW_D - 1 - b
	r2 := GW_D - 1 - c
	r3 := GW_D - 1 - d
	c4 := (r0 * (r0 - 1) * (r0 - 2) * (r0 - 3)) / 24 if r0 >= 4 else 0
	c3 := (r1 * (r1 - 1) * (r1 - 2)) / 6 if r1 >= 3 else 0
	c2 := (r2 * (r2 - 1)) / 2 if r2 >= 2 else 0
	return (GW_QUADS - 1) - (c4 + c3 + c2 + r3)
}

// Exact xorshift32 PRNG matching C++17 Rng / V2RandGlobal bit-for-bit.
GW_Rng :: struct {
	x: u32,
}

gw_rng_next :: #force_inline proc "contextless" (r: ^GW_Rng) -> u32 {
	r.x ~= r.x << 13
	r.x ~= r.x >> 17
	r.x ~= r.x << 5
	return r.x
}

gw_rng_pick :: #force_inline proc "contextless" (r: ^GW_Rng, k: int) -> int {
	return int(gw_rng_next(r) % u32(k))
}

gw_rng_shuffle_int :: proc "contextless" (r: ^GW_Rng, p: []int) {
	for i := len(p) - 1; i > 0; i -= 1 {
		j := gw_rng_pick(r, i + 1)
		p[i], p[j] = p[j], p[i]
	}
}

gw_rng_shuffle_u8 :: proc "contextless" (r: ^GW_Rng, p: []u8) {
	for i := len(p) - 1; i > 0; i -= 1 {
		j := gw_rng_pick(r, i + 1)
		p[i], p[j] = p[j], p[i]
	}
}

// V2-style shuffle (matches run_v2.cpp's exact shuffle order for Tempest seeds 301..316).
gw_rng_shuffle_v2_int :: proc "contextless" (r: ^GW_Rng, p: []int) {
	n := len(p)
	for n > 1 {
		k := gw_rng_pick(r, n)
		n -= 1
		p[k], p[n] = p[n], p[k]
	}
}

gw_rng_shuffle_v2_u8 :: proc "contextless" (r: ^GW_Rng, p: []u8) {
	n := len(p)
	for n > 1 {
		k := gw_rng_pick(r, n)
		n -= 1
		p[k], p[n] = p[n], p[k]
	}
}

// Signed majority over subset of D=24 variables (exact match to tempest_core.hpp Maj).
GW_Maj :: struct {
	mask: u32,
	sgn:  u32,
}

gw_maj_eq :: #force_inline proc "contextless" (a, b: GW_Maj) -> bool {
	return a.mask == b.mask && a.sgn == b.sgn
}

gw_maj_lt :: #force_inline proc "contextless" (a, b: GW_Maj) -> bool {
	if a.mask != b.mask {
		return a.mask < b.mask
	}
	return a.sgn < b.sgn
}

gw_maj_fix :: proc "contextless" (m: ^GW_Maj) {
	if m.mask == 0 {
		m.sgn = 0
		return
	}
	m.sgn &= m.mask
	if ((m.mask & (0 - m.mask)) & m.sgn) != 0 {
		m.sgn ~= m.mask
	}
}

gw_maj_eval_bit :: #force_inline proc "contextless" (m: GW_Maj, x: u32) -> int {
	k := gw_pop32(m.mask)
	ones := gw_pop32((x ~ m.sgn) & m.mask)
	return 1 if ones * 2 >= k else 0
}

gw_maj_eval_pm1 :: #force_inline proc "contextless" (m: GW_Maj, x: u32) -> int {
	return 1 if gw_maj_eval_bit(m, x) != 0 else -1
}

gw_maj_random_k :: proc "contextless" (r: ^GW_Rng, k: int) -> GW_Maj {
	m: GW_Maj
	for gw_pop32(m.mask) < k {
		m.mask |= u32(1) << uint(gw_rng_pick(r, GW_D))
	}
	m.sgn = gw_rng_next(r) & m.mask
	gw_maj_fix(&m)
	return m
}

gw_maj_to_vec :: proc "contextless" (m: GW_Maj, v: ^[GW_D]i8) {
	for i in 0..<GW_D {
		if ((m.mask >> uint(i)) & 1) != 0 {
			v[i] = -1 if ((m.sgn >> uint(i)) & 1) != 0 else 1
		} else {
			v[i] = 0
		}
	}
}

gw_vec_nnz :: #force_inline proc "contextless" (v: ^[GW_D]i8) -> int {
	c := 0
	for i in 0..<GW_D {
		if v[i] != 0 { c += 1 }
	}
	return c
}

gw_sort_i64_desc :: proc "contextless" (a: []i64) {
	for i in 1..<len(a) {
		key := a[i]
		j := i - 1
		for j >= 0 && a[j] < key {
			a[j + 1] = a[j]
			j -= 1
		}
		a[j + 1] = key
	}
}

// Pure-integer Cauchy-Schwarz matched-filter peak score:
// Phi(k) = floor(10000 * (sum_{r=1..k} |g_(r)|)^2 / (k * sum_i g_i^2)) - mdl_pen * k
gw_mf_score_k :: proc "contextless" (g: ^[GW_D]i64, k: int, mdl_pen: int = 0) -> int {
	a: [GW_D]i64
	norm2: i64 = 0
	for i in 0..<GW_D {
		av := gw_iabs64(g[i])
		a[i] = av
		norm2 += av * av
	}
	if norm2 == 0 {
		return -1_000_000
	}
	gw_sort_i64_desc(a[:])
	ts: i64 = 0
	lim := k if k < GW_D else GW_D
	for i in 0..<lim {
		ts += a[i]
	}
	num := ts
	den := norm2
	for num > 30_000_000 {
		num >>= 1
		den >>= 2
	}
	if den <= 0 { den = 1 }
	return int((i64(10000) * num * num) / (i64(k) * den) - i64(mdl_pen) * i64(k))
}

gw_infer_width_mf :: proc "contextless" (g: ^[GW_D]i64, widths: []int, mdl_pen: int) -> (best_k: int, best_sc: int) {
	a: [GW_D]i64
	norm2: i64 = 0
	for i in 0..<GW_D {
		av := gw_iabs64(g[i])
		a[i] = av
		norm2 += av * av
	}
	if norm2 == 0 {
		return widths[0], 0
	}
	gw_sort_i64_desc(a[:])
	best_k = widths[0]
	best_sc = -1_000_000_000
	for k in widths {
		ts: i64 = 0
		lim := k if k < GW_D else GW_D
		for i in 0..<lim {
			ts += a[i]
		}
		num := ts
		den := norm2
		for num > 30_000_000 {
			num >>= 1
			den >>= 2
		}
		if den <= 0 { den = 1 }
		sc := int((i64(10000) * num * num) / (i64(k) * den)) - mdl_pen * k
		if sc > best_sc {
			best_sc = sc
			best_k = k
		}
	}
	return best_k, best_sc
}

gw_top_k_maj :: proc "contextless" (g: ^[GW_D]i64, k: int, out_v: ^[GW_D]i8) -> GW_Maj {
	idx: [GW_D]int
	for i in 0..<GW_D { idx[i] = i }
	// Stable descending sort by |g[i]|, tie-break by index ascending.
	for i in 1..<GW_D {
		ki := idx[i]
		kv := gw_iabs64(g[ki])
		j := i - 1
		for j >= 0 {
			jv := gw_iabs64(g[idx[j]])
			if jv < kv || (jv == kv && idx[j] > ki) {
				idx[j + 1] = idx[j]
				j -= 1
			} else {
				break
			}
		}
		idx[j + 1] = ki
	}
	m: GW_Maj
	lim := k if k < GW_D else GW_D
	for r in 0..<lim {
		i := idx[r]
		if g[i] == 0 { continue }
		m.mask |= u32(1) << uint(i)
		if g[i] < 0 {
			m.sgn |= u32(1) << uint(i)
		}
	}
	gw_maj_fix(&m)
	gw_maj_to_vec(m, out_v)
	return m
}

// Pure-integer Smith's Rule comparison (exact cross-multiplication, zero floats).
gw_smith_better :: #force_inline proc "contextless" (w_a, n_a, c_a, w_b, n_b, c_b: int) -> bool {
	lhs := i64(w_a + 1) * i64(n_b + 2) * i64(c_b)
	rhs := i64(w_b + 1) * i64(n_a + 2) * i64(c_a)
	if lhs != rhs {
		return lhs > rhs
	}
	return c_a < c_b
}

// Synthetic generator types (evaluator only — never imported by learners!).
GW_Pool :: struct {
	f: [GW_N]GW_Maj,
}

gw_pool_init :: proc "contextless" (p: ^GW_Pool, r: ^GW_Rng, k: int = 5) {
	for i in 0..<GW_N {
		p.f[i] = gw_maj_random_k(r, k)
	}
}

GW_Gate :: struct {
	a, b, c: u8,
	tab:     [8]u8,
}

gw_gate_eval :: #force_inline proc "contextless" (g: ^GW_Gate, h: u32) -> int {
	idx := ((h >> uint(g.a)) & 1) | (((h >> uint(g.b)) & 1) << 1) | (((h >> uint(g.c)) & 1) << 2)
	return int(g.tab[idx])
}

GW_Program :: struct {
	g: [GW_L]GW_Gate,
}

gw_program_init :: proc "contextless" (pr: ^GW_Program, r: ^GW_Rng, arbitrary: bool, table_kind: int = 0) {
	perm: [GW_N]int
	for i in 0..<GW_N { perm[i] = i }
	gw_rng_shuffle_int(r, perm[:])
	for j in 0..<GW_L {
		if arbitrary {
			gw_rng_shuffle_int(r, perm[:])
		}
		k := 0 if arbitrary else j
		t := &pr.g[j]
		t.a = u8(perm[k])
		t.b = u8(perm[k + 1])
		t.c = u8(perm[k + 2])
		switch table_kind {
		case 0: // balanced
			for z in 0..<8 { t.tab[z] = u8(z & 3) }
			gw_rng_shuffle_u8(r, t.tab[:])
		case 1: // unbalanced random
			for z in 0..<8 { t.tab[z] = u8(gw_rng_pick(r, 4)) }
		case 2: // skewed (4,2,1,1)
			sk := [8]u8{0, 0, 0, 0, 1, 1, 2, 3}
			gw_rng_shuffle_u8(r, sk[:])
			t.tab = sk
		case 3: // pure 3-XOR on both output bits
			p0 := u8(gw_rng_pick(r, 2))
			p1 := u8(gw_rng_pick(r, 2))
			for z in 0..<8 {
				par := u8(((z >> 0) ~ (z >> 1) ~ (z >> 2)) & 1)
				t.tab[z] = (par ~ p0) | ((par ~ p1) << 1)
			}
		case 4: // even XOR
			p4 := [4]u8{0, 1, 2, 3}
			gw_rng_shuffle_u8(r, p4[:])
			for z in 0..<8 { t.tab[z] = p4[(z ~ (z >> 1)) & 3] }
		case: // constant
			cv := u8(gw_rng_pick(r, 4))
			for z in 0..<8 { t.tab[z] = cv }
		}
	}
}

gw_program_label :: proc "contextless" (pr: ^GW_Program, x: u32, a, b: ^GW_Pool, mix: u32) -> u32 {
	h: u32 = 0
	y: u32 = 0
	for i in 0..<GW_N {
		src := b if ((mix >> uint(i)) & 1) != 0 else a
		h |= u32(gw_maj_eval_bit(src.f[i], x)) << uint(i)
	}
	for i in 0..<GW_L {
		y |= u32(gw_gate_eval(&pr.g[i], h)) << uint(2 * i)
	}
	return y
}

gw_eval_maj_k_pm1 :: proc "contextless" (x: u32, fs: []GW_Maj) -> int {
	y := 1
	for m in fs {
		y *= gw_maj_eval_pm1(m, x)
	}
	return y
}

gw_sort_maj_slice :: proc "contextless" (a: []GW_Maj) {
	for i in 1..<len(a) {
		key := a[i]
		j := i - 1
		for j >= 0 && gw_maj_lt(key, a[j]) {
			a[j + 1] = a[j]
			j -= 1
		}
		a[j + 1] = key
	}
}
