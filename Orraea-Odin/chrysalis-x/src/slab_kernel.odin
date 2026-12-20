package chrysalis_x

import "base:intrinsics"
import "core:math/bits"
import "core:simd"

MAX_QUERY_SCALARS :: 32
SLAB_CAP          :: 64
MAX_RADIUS        :: 2

Policy :: enum u8 {
	Levenshtein = 0,
	Osa         = 1,
}

Scalar_Width :: enum u8 {
	U8  = 0, // ASCII / Latin-1 (1 B/scalar)
	U16 = 1, // BMP Unicode     (2 B/scalar)
	U32 = 2, // Full Unicode    (4 B/scalar)
}

// Compile-time 128-byte LUT mapping [A-Za-z0-9_-] cleanly to all 64 distinct bits 0..=63.
@(rodata)
ASCII_HASH_BIT := [128]u8{
	// 0..31 control chars -> Fibonacci mix
	0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
	16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31,
	// 32..47: space..'/' ('-'=45 -> 63)
	32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 63, 46, 47,
	// 48..57: '0'..'9' -> 52..61
	52, 53, 54, 55, 56, 57, 58, 59, 60, 61,
	// 58..64: ':'..'@'
	48, 49, 50, 51, 12, 13, 14,
	// 65..90: 'A'..'Z' -> 0..25
	0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
	16, 17, 18, 19, 20, 21, 22, 23, 24, 25,
	// 91..96: '['..'`' ('_'=95 -> 62)
	17, 18, 19, 20, 62, 22,
	// 97..122: 'a'..'z' -> 26..51
	26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41,
	42, 43, 44, 45, 46, 47, 48, 49, 50, 51,
	// 123..127
	53, 54, 55, 56, 57,
}

scalar_hash_bit :: #force_inline proc "contextless" (r: rune) -> u64 {
	u := u32(r)
	if u < 128 {
		return u64(1) << u64(ASCII_HASH_BIT[u])
	}
	return u64(1) << u64((u * u32(0x9E37_79B1)) >> 26)
}

compute_runes_mask :: proc "contextless" (rs: []rune) -> u64 {
	m := u64(0)
	for r in rs {
		m |= scalar_hash_bit(r)
	}
	return m
}

min_scalar_width_for_runes :: proc "contextless" (rs: []rune) -> Scalar_Width {
	w := Scalar_Width.U8
	for r in rs {
		u := u32(r)
		if u > 0xFFFF {
			return .U32
		}
		if u > 0xFF {
			w = .U16
		}
	}
	return w
}

// 2,048 B fixed header (32 exact cache lines) + arena-owned packed suffix payload.
Slab_64 :: struct #align(64) {
	planes:       [64]u64,      // 512 B: Transposed 64x64 FULL-KEY hash bit-planes
	row_masks:    [64]u64,      // 512 B: Row-wise FULL-KEY hash masks
	values:       [64]u64,      // 512 B: Map u64 payload (or Set ID)
	offsets:      [64]u32,      // 256 B: Start scalar offset inside `scalars`
	lens:         [64]u16,      // 128 B: Total key length in Unicode scalars
	sorted_order: [64]u8,       //  64 B: Logical sorted slot order (used by 1+3 ART leaves)

	// 64 B metadata tail (1 cache line, mirrors ART internal summary fields).
	char_mask_or:  u64,          // Bitwise OR of row_masks[0..<count]
	created_epoch: u64,          // Writer tx_epoch for in-place uncommitted mutation
	scalars:       []u8,         // Arena-backed packed suffix scalars (u8/u16/u32 LE)
	used_scalars:  u32,
	prefix_len:    u16,          // 0 in standalone #1/#2; ART depth in #3 leaves
	min_len:       u16,
	max_len:       u16,
	count:         u8,           // Live slots in 0..=64
	width:         Scalar_Width,
}

Hyyro_State :: struct {
	vp:      u64, // Init: ~u64(0)
	vn:      u64, // Init: 0
	d0_prev: u64, // Init: ~u64(0)
	pm_prev: u64, // Init: 0
	score:   u64, // Init: u64(q_len)
}

Query_Compiled :: struct {
	len:         u16,
	radius:      u8,
	policy:      Policy,
	unique_cnt:  u8,
	ext_cnt:     u8,
	mask:        u64,
	top_bit:     u64,                     // Valid when len > 0
	top_shift:   u64,                     // Valid when len > 0
	ascii_peq:    [128]u32,                // O(1) ASCII fast path (valid for len <= 32)
	unique_runes: [MAX_QUERY_SCALARS]rune, // All distinct scalars in q (for ART lb==k frontier)
	ext_scalars:  [MAX_QUERY_SCALARS]rune, // Non-ASCII unique scalars in q
	ext_peq:      [MAX_QUERY_SCALARS]u32,
}

Slab_Match :: struct {
	slot:  u8,
	dist:  u8,
	value: u64,
}

query_compile :: proc "contextless" (q: []rune, radius: u8, policy: Policy) -> (Query_Compiled, bool) {
	if len(q) > MAX_QUERY_SCALARS || radius > MAX_RADIUS {
		return {}, false
	}
	res: Query_Compiled
	res.len = u16(len(q))
	res.radius = radius
	res.policy = policy
	if len(q) > 0 {
		res.top_shift = u64(len(q) - 1)
		res.top_bit = u64(1) << res.top_shift
	}
	for r, idx in q {
		res.mask |= scalar_hash_bit(r)
		bit := u32(1) << uint(idx)
		u := u32(r)
		if u < 128 {
			if res.ascii_peq[u] == 0 {
				res.unique_runes[res.unique_cnt] = r
				res.unique_cnt += 1
			}
			res.ascii_peq[u] |= bit
		} else {
			found := false
			for j in 0..<int(res.ext_cnt) {
				if res.ext_scalars[j] == r {
					res.ext_peq[j] |= bit
					found = true
					break
				}
			}
			if !found {
				ei := int(res.ext_cnt)
				res.ext_scalars[ei] = r
				res.ext_peq[ei] = bit
				res.ext_cnt += 1
				res.unique_runes[res.unique_cnt] = r
				res.unique_cnt += 1
			}
		}
	}
	return res, true
}

query_peq :: #force_inline proc "contextless" (q: ^Query_Compiled, r: rune) -> u64 {
	u := u32(r)
	if u < 128 {
		return u64(q.ascii_peq[u])
	}
	for i in 0..<int(q.ext_cnt) {
		if q.ext_scalars[i] == r {
			return u64(q.ext_peq[i])
		}
	}
	return 0
}

hyyro_init :: #force_inline proc "contextless" (q_len: u16) -> Hyyro_State {
	return Hyyro_State{
		vp      = ~u64(0),
		vn      = 0,
		d0_prev = ~u64(0),
		pm_prev = 0,
		score   = u64(q_len),
	}
}

hyyro_step :: #force_inline proc "contextless" (st: ^Hyyro_State, q: ^Query_Compiled, r: rune) {
	if q.len == 0 {
		st.score += 1
		return
	}
	pm := query_peq(q, r)
	pm_e := pm
	if q.policy == .Osa {
		trans := ((~st.d0_prev & pm) << 1) & st.pm_prev
		pm_e |= trans
	}
	d0 := (((pm_e & st.vp) + st.vp) ~ st.vp) | pm_e | st.vn
	hp := st.vn | ~(d0 | st.vp)
	hn := d0 & st.vp

	st.score += ((hp >> q.top_shift) & 1) - ((hn >> q.top_shift) & 1)

	hp_s := (hp << 1) | 1
	hn_s := hn << 1
	st.vp = hn_s | ~(d0 | hp_s)
	st.vn = d0 & hp_s
	st.d0_prev = d0
	st.pm_prev = pm
}

hyyro_col_min :: #force_inline proc "contextless" (st: Hyyro_State, depth: u16, q_len: u16) -> u16 {
	if q_len == 0 {
		return depth
	}
	cur := int(depth)
	best := cur
	vp, vn := st.vp, st.vn
	for _ in 0..<int(q_len) {
		cur += int(vp & 1) - int(vn & 1)
		if cur < best { best = cur }
		vp >>= 1
		vn >>= 1
	}
	return u16(max(best, 0))
}

slab_scalar_at :: #force_inline proc "contextless" (scalars: []u8, width: Scalar_Width, idx: int) -> rune {
	switch width {
	case .U8:  return rune(scalars[idx])
	case .U16: return rune(bits.from_le_u16(intrinsics.unaligned_load((^u16)(raw_data(scalars[idx * 2:])))))
	case .U32: return rune(bits.from_le_u32(intrinsics.unaligned_load((^u32)(raw_data(scalars[idx * 4:])))))
	}
	return 0
}

slab_write_scalars :: proc "contextless" (dst: []u8, width: Scalar_Width, start_scalar: u32, rs: []rune) {
	switch width {
	case .U8:
		off := int(start_scalar)
		for r, i in rs { dst[off + i] = u8(r) }
	case .U16:
		off := int(start_scalar) * 2
		for r, i in rs {
			v := u16(r)
			dst[off + i * 2]     = u8(v)
			dst[off + i * 2 + 1] = u8(v >> 8)
		}
	case .U32:
		off := int(start_scalar) * 4
		for r, i in rs {
			v := u32(r)
			dst[off + i * 4]     = u8(v)
			dst[off + i * 4 + 1] = u8(v >> 8)
			dst[off + i * 4 + 2] = u8(v >> 16)
			dst[off + i * 4 + 3] = u8(v >> 24)
		}
	}
}

hyyro_batch4_u8 :: proc "contextless" (
	q:          ^Query_Compiled,
	init:       Hyyro_State,
	scalars:    []u8,
	offsets:    [4]u32,
	suffix_len: int,
) -> [4]u8 {
	if q.len == 0 {
		sc := u8(min(u64(255), init.score + u64(suffix_len)))
		return [4]u8{sc, sc, sc, sc}
	}
	vp      := #simd[4]u64{init.vp,      init.vp,      init.vp,      init.vp}
	vn      := #simd[4]u64{init.vn,      init.vn,      init.vn,      init.vn}
	d0_prev := #simd[4]u64{init.d0_prev, init.d0_prev, init.d0_prev, init.d0_prev}
	pm_prev := #simd[4]u64{init.pm_prev, init.pm_prev, init.pm_prev, init.pm_prev}
	score   := #simd[4]u64{init.score,   init.score,   init.score,   init.score}

	ones      := #simd[4]u64{1, 1, 1, 1}
	top_shift := #simd[4]u64{q.top_shift, q.top_shift, q.top_shift, q.top_shift}
	is_osa    := q.policy == .Osa

	o0, o1, o2, o3 := int(offsets[0]), int(offsets[1]), int(offsets[2]), int(offsets[3])
	for step in 0..<suffix_len {
		pm := #simd[4]u64{
			u64(q.ascii_peq[scalars[o0 + step]]),
			u64(q.ascii_peq[scalars[o1 + step]]),
			u64(q.ascii_peq[scalars[o2 + step]]),
			u64(q.ascii_peq[scalars[o3 + step]]),
		}
		pm_e := pm
		if is_osa {
			trans := simd.shl(~d0_prev & pm, ones) & pm_prev
			pm_e = pm | trans
		}
		d0 := (((pm_e & vp) + vp) ~ vp) | pm_e | vn
		hp := vn | ~(d0 | vp)
		hn := d0 & vp

		score += (simd.shr(hp, top_shift) & ones) - (simd.shr(hn, top_shift) & ones)

		hp_s := simd.shl(hp, ones) | ones
		hn_s := simd.shl(hn, ones)
		vp = hn_s | ~(d0 | hp_s)
		vn = d0 & hp_s
		d0_prev = d0
		pm_prev = pm
	}
	return [4]u8{
		u8(simd.extract(score, 0)),
		u8(simd.extract(score, 1)),
		u8(simd.extract(score, 2)),
		u8(simd.extract(score, 3)),
	}
}

hyyro_batch4_u16 :: proc "contextless" (
	q:          ^Query_Compiled,
	init:       Hyyro_State,
	scalars:    []u8,
	offsets:    [4]u32,
	suffix_len: int,
) -> [4]u8 {
	if q.len == 0 {
		sc := u8(min(u64(255), init.score + u64(suffix_len)))
		return [4]u8{sc, sc, sc, sc}
	}
	vp      := #simd[4]u64{init.vp,      init.vp,      init.vp,      init.vp}
	vn      := #simd[4]u64{init.vn,      init.vn,      init.vn,      init.vn}
	d0_prev := #simd[4]u64{init.d0_prev, init.d0_prev, init.d0_prev, init.d0_prev}
	pm_prev := #simd[4]u64{init.pm_prev, init.pm_prev, init.pm_prev, init.pm_prev}
	score   := #simd[4]u64{init.score,   init.score,   init.score,   init.score}

	ones      := #simd[4]u64{1, 1, 1, 1}
	top_shift := #simd[4]u64{q.top_shift, q.top_shift, q.top_shift, q.top_shift}
	is_osa    := q.policy == .Osa

	o0, o1, o2, o3 := int(offsets[0]), int(offsets[1]), int(offsets[2]), int(offsets[3])
	for step in 0..<suffix_len {
		pm := #simd[4]u64{
			query_peq(q, slab_scalar_at(scalars, .U16, o0 + step)),
			query_peq(q, slab_scalar_at(scalars, .U16, o1 + step)),
			query_peq(q, slab_scalar_at(scalars, .U16, o2 + step)),
			query_peq(q, slab_scalar_at(scalars, .U16, o3 + step)),
		}
		pm_e := pm
		if is_osa {
			trans := simd.shl(~d0_prev & pm, ones) & pm_prev
			pm_e = pm | trans
		}
		d0 := (((pm_e & vp) + vp) ~ vp) | pm_e | vn
		hp := vn | ~(d0 | vp)
		hn := d0 & vp

		score += (simd.shr(hp, top_shift) & ones) - (simd.shr(hn, top_shift) & ones)

		hp_s := simd.shl(hp, ones) | ones
		hn_s := simd.shl(hn, ones)
		vp = hn_s | ~(d0 | hp_s)
		vn = d0 & hp_s
		d0_prev = d0
		pm_prev = pm
	}
	return [4]u8{
		u8(simd.extract(score, 0)),
		u8(simd.extract(score, 1)),
		u8(simd.extract(score, 2)),
		u8(simd.extract(score, 3)),
	}
}

hyyro_batch4_u32 :: proc "contextless" (
	q:          ^Query_Compiled,
	init:       Hyyro_State,
	scalars:    []u8,
	offsets:    [4]u32,
	suffix_len: int,
) -> [4]u8 {
	if q.len == 0 {
		sc := u8(min(u64(255), init.score + u64(suffix_len)))
		return [4]u8{sc, sc, sc, sc}
	}
	vp      := #simd[4]u64{init.vp,      init.vp,      init.vp,      init.vp}
	vn      := #simd[4]u64{init.vn,      init.vn,      init.vn,      init.vn}
	d0_prev := #simd[4]u64{init.d0_prev, init.d0_prev, init.d0_prev, init.d0_prev}
	pm_prev := #simd[4]u64{init.pm_prev, init.pm_prev, init.pm_prev, init.pm_prev}
	score   := #simd[4]u64{init.score,   init.score,   init.score,   init.score}

	ones      := #simd[4]u64{1, 1, 1, 1}
	top_shift := #simd[4]u64{q.top_shift, q.top_shift, q.top_shift, q.top_shift}
	is_osa    := q.policy == .Osa

	o0, o1, o2, o3 := int(offsets[0]), int(offsets[1]), int(offsets[2]), int(offsets[3])
	for step in 0..<suffix_len {
		pm := #simd[4]u64{
			query_peq(q, slab_scalar_at(scalars, .U32, o0 + step)),
			query_peq(q, slab_scalar_at(scalars, .U32, o1 + step)),
			query_peq(q, slab_scalar_at(scalars, .U32, o2 + step)),
			query_peq(q, slab_scalar_at(scalars, .U32, o3 + step)),
		}
		pm_e := pm
		if is_osa {
			trans := simd.shl(~d0_prev & pm, ones) & pm_prev
			pm_e = pm | trans
		}
		d0 := (((pm_e & vp) + vp) ~ vp) | pm_e | vn
		hp := vn | ~(d0 | vp)
		hn := d0 & vp

		score += (simd.shr(hp, top_shift) & ones) - (simd.shr(hn, top_shift) & ones)

		hp_s := simd.shl(hp, ones) | ones
		hn_s := simd.shl(hn, ones)
		vp = hn_s | ~(d0 | hp_s)
		vn = d0 & hp_s
		d0_prev = d0
		pm_prev = pm
	}
	return [4]u8{
		u8(simd.extract(score, 0)),
		u8(simd.extract(score, 1)),
		u8(simd.extract(score, 2)),
		u8(simd.extract(score, 3)),
	}
}

slab_prefilter_64 :: proc "contextless" (slab: ^Slab_64, q: ^Query_Compiled) -> u64 {
	if slab.count == 0 { return 0 }
	k := int(q.radius)
	q_len := int(q.len)

	if int(slab.max_len) + k < q_len || int(slab.min_len) > q_len + k {
		return 0
	}

	live_mask := ~u64(0) if slab.count == 64 else (u64(1) << slab.count) - 1

	// Guard q_len == 0 cleanly
	if q_len == 0 {
		filtered := u64(0)
		for i in 0..<int(slab.count) {
			if int(slab.lens[i]) <= k {
				filtered |= u64(1) << uint(i)
			}
		}
		return filtered
	}

	min_growth := max(0, int(slab.min_len) - q_len)
	k_fwd := k - min_growth
	if k_fwd < 0 { return 0 }

	survivors := live_mask
	switch k_fwd {
	case 0:
		for m := q.mask; m != 0; m &= m - 1 {
			survivors &= slab.planes[bits.trailing_zeros(m)]
			if survivors == 0 { return 0 }
		}
	case 1:
		ge1, ge2: u64 = 0, 0
		for m := q.mask; m != 0; m &= m - 1 {
			miss := ~slab.planes[bits.trailing_zeros(m)]
			ge2 |= ge1 & miss
			ge1 |= miss
			if (live_mask &~ ge2) == 0 { return 0 }
		}
		survivors = live_mask &~ ge2
	case: // k_fwd == 2
		ge1, ge2, ge3: u64 = 0, 0, 0
		for m := q.mask; m != 0; m &= m - 1 {
			miss := ~slab.planes[bits.trailing_zeros(m)]
			ge3 |= ge2 & miss
			ge2 |= ge1 & miss
			ge1 |= miss
			if (live_mask &~ ge3) == 0 { return 0 }
		}
		survivors = live_mask &~ ge3
	}

	filtered := survivors
	for s := survivors; s != 0; s &= s - 1 {
		slot := bits.trailing_zeros(s)
		key_len := int(slab.lens[slot])
		diff := key_len - q_len
		if diff > k || diff < -k {
			filtered &~= u64(1) << slot
			continue
		}
		k_rev := k - max(0, -diff)
		if int(bits.count_ones(slab.row_masks[slot] &~ q.mask)) > k_rev {
			filtered &~= u64(1) << slot
			continue
		}
		if key_len > int(slab.min_len) {
			k_fwd_exact := k - max(0, diff)
			if int(bits.count_ones(q.mask &~ slab.row_masks[slot])) > k_fwd_exact {
				filtered &~= u64(1) << slot
			}
		}
	}
	return filtered
}

slab_recompute_summary :: proc "contextless" (slab: ^Slab_64) {
	if slab.count == 0 {
		slab.min_len = 0
		slab.max_len = 0
		slab.char_mask_or = 0
		return
	}
	min_l := slab.lens[0]
	max_l := slab.lens[0]
	mor := slab.row_masks[0]
	for i in 1..<int(slab.count) {
		l := slab.lens[i]
		if l < min_l { min_l = l }
		if l > max_l { max_l = l }
		mor |= slab.row_masks[i]
	}
	slab.min_len = min_l
	slab.max_len = max_l
	slab.char_mask_or = mor
}

slab_set_slot_plane :: proc "contextless" (slab: ^Slab_64, slot: u8, new_mask: u64) {
	old_m := slab.row_masks[slot]
	bit := u64(1) << slot
	for m := old_m &~ new_mask; m != 0; m &= m - 1 {
		slab.planes[bits.trailing_zeros(m)] &~= bit
	}
	for m := new_mask &~ old_m; m != 0; m &= m - 1 {
		slab.planes[bits.trailing_zeros(m)] |= bit
	}
	slab.row_masks[slot] = new_mask
}

// Incremental O(popcnt) plane swap-remove for unordered #1/#2 slabs (no sorted_order sync).
slab_swap_remove_planes :: proc "contextless" (slab: ^Slab_64, idx: u8) {
	last := slab.count - 1
	old_m  := slab.row_masks[idx]
	last_m := slab.row_masks[last]
	last_bit := u64(1) << last

	for m := last_m; m != 0; m &= m - 1 {
		slab.planes[bits.trailing_zeros(m)] &~= last_bit
	}
	if idx != last {
		idx_bit := u64(1) << idx
		for m := old_m &~ last_m; m != 0; m &= m - 1 {
			slab.planes[bits.trailing_zeros(m)] &~= idx_bit
		}
		for m := last_m &~ old_m; m != 0; m &= m - 1 {
			slab.planes[bits.trailing_zeros(m)] |= idx_bit
		}
		slab.row_masks[idx] = last_m
		slab.values[idx] = slab.values[last]
		slab.offsets[idx] = slab.offsets[last]
		slab.lens[idx] = slab.lens[last]
	}
	slab.row_masks[last] = 0
	slab.values[last] = 0
	slab.offsets[last] = 0
	slab.lens[last] = 0
	slab.count = last
	slab_recompute_summary(slab)
}

// Exact lexicographical suffix comparison between slot i in `slab` and candidate `suffix` runes.
slab_cmp_slot_suffix :: proc "contextless" (slab: ^Slab_64, slot: u8, suffix: []rune) -> int {
	a_len := int(slab.lens[slot]) - int(slab.prefix_len)
	a_off := int(slab.offsets[slot])
	b_len := len(suffix)
	n := min(a_len, b_len)
	w := slab.width
	for i in 0..<n {
		ra := slab_scalar_at(slab.scalars, w, a_off + i)
		rb := suffix[i]
		if ra < rb { return -1 }
		if ra > rb { return 1 }
	}
	if a_len < b_len { return -1 }
	if a_len > b_len { return 1 }
	return 0
}

// Evaluates all matching slots in `slab` resuming from `init` (4-way SIMD batched by uniform suffix_len).
slab_eval_matches :: proc(
	slab:    ^Slab_64,
	q:       ^Query_Compiled,
	init:    Hyyro_State,
	out:     ^[dynamic]Slab_Match,
) {
	surv := slab_prefilter_64(slab, q)
	if surv == 0 { return }

	k := u8(q.radius)
	if q.len == 0 {
		for s := surv; s != 0; s &= s - 1 {
			slot := u8(bits.trailing_zeros(s))
			dist := u8(init.score + u64(slab.lens[slot] - slab.prefix_len))
			if dist <= k {
				append(out, Slab_Match{slot = slot, dist = dist, value = slab.values[slot]})
			}
		}
		return
	}

	// Uniform-length fast path (100% of #1 slabs and uniform ART leaves): zero length-bucketing loop
	if slab.min_len == slab.max_len {
		suf_len := int(slab.min_len - slab.prefix_len)
		batch_slots: [4]u8
		batch_offs:  [4]u32
		bi := 0
		w := slab.width

		for s := surv; s != 0; s &= s - 1 {
			slot := u8(bits.trailing_zeros(s))
			batch_slots[bi] = slot
			batch_offs[bi] = slab.offsets[slot]
			bi += 1
			if bi == 4 {
				scores: [4]u8
				switch w {
				case .U8:  scores = hyyro_batch4_u8(q, init, slab.scalars, batch_offs, suf_len)
				case .U16: scores = hyyro_batch4_u16(q, init, slab.scalars, batch_offs, suf_len)
				case .U32: scores = hyyro_batch4_u32(q, init, slab.scalars, batch_offs, suf_len)
				}
				for j in 0..<4 {
					if scores[j] <= k {
						append(out, Slab_Match{slot = batch_slots[j], dist = scores[j], value = slab.values[batch_slots[j]]})
					}
				}
				bi = 0
			}
		}
		for j in 0..<bi {
			slot := batch_slots[j]
			off := int(batch_offs[j])
			st := init
			for step in 0..<suf_len {
				hyyro_step(&st, q, slab_scalar_at(slab.scalars, w, off + step))
			}
			if st.score <= u64(k) {
				append(out, Slab_Match{slot = slot, dist = u8(st.score), value = slab.values[slot]})
			}
		}
		return
	}

	// Mixed-length leaf path (from #3 ART): bucket survivors by suffix_len for branchless 4-way SIMD!
	slots_buf: [64]u8
	scnt := 0
	for s := surv; s != 0; s &= s - 1 {
		slots_buf[scnt] = u8(bits.trailing_zeros(s))
		scnt += 1
	}
	handled: u64 = 0
	w := slab.width
	for i in 0..<scnt {
		if (handled & (u64(1) << uint(i))) != 0 { continue }
		target_suf := int(slab.lens[slots_buf[i]] - slab.prefix_len)
		batch_slots: [4]u8
		batch_offs:  [4]u32
		bi := 0
		for j in i..<scnt {
			if (handled & (u64(1) << uint(j))) != 0 { continue }
			slot := slots_buf[j]
			if int(slab.lens[slot] - slab.prefix_len) != target_suf { continue }
			handled |= u64(1) << uint(j)
			batch_slots[bi] = slot
			batch_offs[bi] = slab.offsets[slot]
			bi += 1
			if bi == 4 {
				scores: [4]u8
				switch w {
				case .U8:  scores = hyyro_batch4_u8(q, init, slab.scalars, batch_offs, target_suf)
				case .U16: scores = hyyro_batch4_u16(q, init, slab.scalars, batch_offs, target_suf)
				case .U32: scores = hyyro_batch4_u32(q, init, slab.scalars, batch_offs, target_suf)
				}
				for t in 0..<4 {
					if scores[t] <= k {
						append(out, Slab_Match{slot = batch_slots[t], dist = scores[t], value = slab.values[batch_slots[t]]})
					}
				}
				bi = 0
			}
		}
		for t in 0..<bi {
			slot := batch_slots[t]
			off := int(batch_offs[t])
			st := init
			for step in 0..<target_suf {
				hyyro_step(&st, q, slab_scalar_at(slab.scalars, w, off + step))
			}
			if st.score <= u64(k) {
				append(out, Slab_Match{slot = slot, dist = u8(st.score), value = slab.values[slot]})
			}
		}
	}
}
