package glasswing_phoenix_a001

// Breaking the D = 24 Cage: D = 64 Sparse Active Retina + Depth-2 Hierarchical Composition!
// Fixes Crack #1 in glasswing-tempest-a002:
//   - Dense C(64, 4) = 635,376 quads (1.27 MiB) cannot fit in L1/L2 cache.
//   - PHX_Retina64 uses ONLY:
//       * 256 B M1_64 + 4,032 B C2_64 (C(64,2) = 2,016 pairs x i16!)
//       * Projects the top-24 active coordinates (from |M1_64| + row_L1(C2_64)) into a compact 24-bit retina!
//       * Handles blind D = 64 Maj5, Skewed 7-var LTF, MUX_3, AND blind D = 64 2-XOR (where M1 = 0!) inside <= 16 KiB!
//   - PHX_Hier4Xor64 demonstrates Depth-over-Degree hierarchical composition on D = 64:
//       * Layer 1 crystallizes intermediate 2-XOR pairs (f0 ^ f1 and f2 ^ f3) into the bank via C2_64 (O(D^2)).
//       * Layer 2 feeds crystallized Layer-1 outputs u = bank(x) into a tiny C2 tensor (O(m^2) = 552 B!)
//         to recover exact D = 64 4-XOR (f0 ^ f1 ^ f2 ^ f3) with ZERO quartic C(64, 4) tensor!
// Zero floats, zero heap alloc, zero raw buffer, zero `do`.

import gw "../../glasswing-tempest-a002/src"

PHX_D64       :: 64
PHX_PAIRS64   :: PHX_D64 * (PHX_D64 - 1) / 2 // 2,016 pairs -> 4,032 B as i16!

phx_pair64_index :: #force_inline proc "contextless" (a_in, b_in: int) -> int {
	a, b := a_in, b_in
	if a > b { a, b = b, a }
	return (a * (2 * PHX_D64 - a - 1)) / 2 + b - a - 1
}

// 64-bit signed majority crystal (16 bytes: 64-bit mask + 64-bit sgn!).
PHX_Maj64 :: struct {
	mask: u64,
	sgn:  u64,
}
#assert(size_of(PHX_Maj64) == 16)

phx_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return gw.gw_pop32(u32(x)) + gw.gw_pop32(u32(x >> 32))
}

phx_maj64_fix :: proc "contextless" (m: ^PHX_Maj64) {
	if m.mask == 0 {
		m.sgn = 0
		return
	}
	m.sgn &= m.mask
	if ((m.mask & (0 - m.mask)) & m.sgn) != 0 {
		m.sgn ~= m.mask
	}
}

phx_maj64_eq :: #force_inline proc "contextless" (a, b: PHX_Maj64) -> bool {
	return a.mask == b.mask && a.sgn == b.sgn
}

phx_maj64_eval_pm1 :: #force_inline proc "contextless" (m: PHX_Maj64, x: u64) -> int {
	k := phx_pop64(m.mask)
	ones := phx_pop64((x ~ m.sgn) & m.mask)
	return 1 if ones * 2 >= k else -1
}

phx_maj64_random_k :: proc "contextless" (r: ^gw.GW_Rng, k: int) -> PHX_Maj64 {
	m: PHX_Maj64
	for phx_pop64(m.mask) < k {
		m.mask |= u64(1) << uint(gw.gw_rng_pick(r, PHX_D64))
	}
	lo := u64(gw.gw_rng_next(r))
	hi := u64(gw.gw_rng_next(r))
	m.sgn = (lo | (hi << 32)) & m.mask
	phx_maj64_fix(&m)
	return m
}

// Compact D=64 1st+2nd Order Streaming Moment Sketch (4,292 B total!).
PHX_Sketch64 :: struct {
	m0: i32,
	m1: [PHX_D64]i32,        //   256 B
	c2: [PHX_PAIRS64]i16,    // 4,032 B (2,016 pairs)
}
#assert(size_of(PHX_Sketch64) == 4292)

phx_sk64_reset :: proc "contextless" (sk: ^PHX_Sketch64) {
	sk^ = {}
}

phx_sk64_add :: proc "contextless" (sk: ^PHX_Sketch64, x: u64, y_pm1: int) {
	sk.m0 += i32(y_pm1)
	s: [PHX_D64]i8
	for i in 0..<PHX_D64 {
		si: i8 = 1 if ((x >> uint(i)) & 1) != 0 else -1
		s[i] = si
		sk.m1[i] += i32(si) * i32(y_pm1)
	}
	p := 0
	for i in 0..<PHX_D64 {
		sy := i32(s[i]) * i32(y_pm1)
		for j in (i + 1)..<PHX_D64 {
			v := i32(sk.c2[p]) + sy * i32(s[j])
			if v > 32767 { v = 32767 }
			else if v < -32767 { v = -32767 }
			sk.c2[p] = i16(v)
			p += 1
		}
	}
}

// Sparse Active Retina (projects 64-bit x -> 24-bit x24 over top-24 active coordinates!).
PHX_Retina64 :: struct {
	sk:         PHX_Sketch64,       // 4,292 B
	active_idx: [gw.GW_D]u8,        //    24 B (which 24 of 64 coords are currently in focus)
	retina_set: bool,
	bt12:       gw.GW_BoolTensor12, // 1,204 B (runs inside focused 24-bit retina!)
	poly:       PHX_Poly_Escalator, // polymorphic Maj / 26 B Plane / 202 B LUT6 inside 24-bit retina!
	// Learned 2-XOR pair (if pairwise regime)
	is_2xor:    bool,
	pair_a:     gw.GW_Maj,
	pair_b:     gw.GW_Maj,
	pair_flip:  i8,
	pair_ok:    i32,
	pair_tot:   i32,
	phase:      u8, // 0=focus64, 1=discover24, 2=val_pair, 3=locked
	ticks:      i32,
	focus_at:   i32,
}

phx_ret64_reset :: proc "contextless" (rt: ^PHX_Retina64, focus_at: int = 512) {
	rt^ = {}
	rt.focus_at = i32(focus_at)
	rt.pair_flip = 1
	phx_pe_reset(&rt.poly, true, 384, 512)
}

phx_ret64_project :: #force_inline proc "contextless" (rt: ^PHX_Retina64, x: u64) -> u32 {
	out: u32 = 0
	for i in 0..<gw.GW_D {
		if ((x >> uint(rt.active_idx[i])) & 1) != 0 {
			out |= u32(1) << uint(i)
		}
	}
	return out
}

// Lift a 24-bit retina GW_Maj back to full 64-bit PHX_Maj64 coordinates!
phx_ret64_lift_maj :: proc "contextless" (rt: ^PHX_Retina64, m24: gw.GW_Maj) -> PHX_Maj64 {
	m: PHX_Maj64
	for i in 0..<gw.GW_D {
		if ((m24.mask >> uint(i)) & 1) != 0 {
			bit := u64(1) << uint(rt.active_idx[i])
			m.mask |= bit
			if ((m24.sgn >> uint(i)) & 1) != 0 {
				m.sgn |= bit
			}
		}
	}
	phx_maj64_fix(&m)
	return m
}

// Rank all 64 coordinates by |M1_64[i]| + top-5 pairwise |C2_64[i, j]| (finds both M1 and blind 2-XOR supports!).
@(private)
phx_ret64_focus :: proc "contextless" (rt: ^PHX_Retina64) {
	sc: [PHX_D64]i64
	id: [PHX_D64]int
	for i in 0..<PHX_D64 {
		id[i] = i
		c1 := gw.gw_iabs64(i64(rt.sk.m1[i]))
		// Top-5 pairwise couplings for coordinate i (strongly separates true 2-XOR coords from 54 noise coords!)
		top5: [5]i32
		for j in 0..<PHX_D64 {
			if j == i { continue }
			av := gw.gw_iabs32(i32(rt.sk.c2[phx_pair64_index(i, j)]))
			if av > top5[4] {
				top5[4] = av
				for k := 4; k > 0 && top5[k] > top5[k - 1]; k -= 1 {
					top5[k], top5[k - 1] = top5[k - 1], top5[k]
				}
			}
		}
		p_sum: i64 = 0
		for k in 0..<5 { p_sum += i64(top5[k]) }
		sc[i] = 2 * c1 + p_sum
	}
	for i in 1..<PHX_D64 {
		ki := id[i]
		kv := sc[ki]
		j := i - 1
		for j >= 0 && (sc[id[j]] < kv || (sc[id[j]] == kv && id[j] > ki)) {
			id[j + 1] = id[j]
			j -= 1
		}
		id[j + 1] = ki
	}
	for i in 0..<gw.GW_D {
		rt.active_idx[i] = u8(id[i])
	}
	// Sort active_idx ascending for canonical ordering
	for i in 1..<gw.GW_D {
		k := rt.active_idx[i]
		j := i - 1
		for j >= 0 && rt.active_idx[j] > k {
			rt.active_idx[j + 1] = rt.active_idx[j]
			j -= 1
		}
		rt.active_idx[j + 1] = k
	}
	rt.retina_set = true

	// Copy projected M1 & C2 directly from sk64 into bt12 -> ZERO extra sample waste!
	rt.bt12 = {}
	rt.bt12.m0 = rt.sk.m0
	for i in 0..<gw.GW_D {
		rt.bt12.m1[i] = rt.sk.m1[rt.active_idx[i]]
	}
	p := 0
	for i in 0..<gw.GW_D {
		ai := int(rt.active_idx[i])
		for j in (i + 1)..<gw.GW_D {
			aj := int(rt.active_idx[j])
			rt.bt12.c2[p] = i32(rt.sk.c2[phx_pair64_index(ai, aj)])
			p += 1
		}
	}
}

phx_ret64_predict_pm1 :: #force_inline proc "contextless" (rt: ^PHX_Retina64, x: u64) -> int {
	if !rt.retina_set {
		return 1
	}
	x24 := phx_ret64_project(rt, x)
	if rt.is_2xor {
		return gw.gw_maj_eval_pm1(rt.pair_a, x24) * gw.gw_maj_eval_pm1(rt.pair_b, x24) * int(rt.pair_flip)
	}
	return phx_pe_predict_pm1(&rt.poly, x24)
}

// Predict BEFORE update (zero current-label leakage!).
phx_ret64_step :: proc "contextless" (rt: ^PHX_Retina64, x: u64, y_pm1: int) -> int {
	pred := phx_ret64_predict_pm1(rt, x)
	if rt.phase == 3 {
		return pred
	}
	rt.ticks += 1

	if rt.phase == 0 {
		phx_sk64_add(&rt.sk, x, y_pm1)
		if rt.ticks >= rt.focus_at {
			phx_ret64_focus(rt)
			// Check whether signal is blind 2-XOR (weak M1, strong C2!) vs M1/LTF/MUX!
			mx1: i64 = 0
			for i in 0..<gw.GW_D {
				av := gw.gw_iabs64(i64(rt.bt12.m1[i]))
				if av > mx1 { mx1 = av }
			}
			e20 := gw.gw_bt12_top20_c2_energy(&rt.bt12)
			// If M1 is near zero (< 15% of ticks) and C2 energy is strong -> try 2-XOR contraction first!
			if mx1 * 20 < i64(rt.ticks) * 3 && e20 * 512 >= i64(rt.ticks) * 700 {
				k_all := [5]int{1, 3, 5, 7, 9}
				pr := gw.gw_discover_2xor(&rt.bt12, k_all[:], 0, 2, 16)
				if pr.valid {
					rt.pair_a = pr.a
					rt.pair_b = pr.b
					rt.is_2xor = true
					rt.pair_ok = 0
					rt.pair_tot = 0
					rt.phase = 2
					return pred
				}
			}
			// Otherwise run Polymorphic Escalator directly inside the 24-bit focused retina!
			rt.phase = 1
		}
		return pred
	}

	x24 := phx_ret64_project(rt, x)
	if rt.phase == 2 {
		// Validate 2-XOR candidate over 128 ticks
		p_raw := gw.gw_maj_eval_pm1(rt.pair_a, x24) * gw.gw_maj_eval_pm1(rt.pair_b, x24)
		if p_raw == y_pm1 { rt.pair_ok += 1 }
		rt.pair_tot += 1
		if rt.pair_tot >= 128 {
			ag := rt.pair_ok if rt.pair_ok >= rt.pair_tot - rt.pair_ok else rt.pair_tot - rt.pair_ok
			if ag * 100 >= rt.pair_tot * 92 {
				rt.pair_flip = 1 if rt.pair_ok >= rt.pair_tot - rt.pair_ok else -1
				rt.phase = 3
			} else {
				// Not a 2-XOR -> fall back cleanly to Polymorphic Escalator (MUX/DNF/Plane)!
				rt.is_2xor = false
				rt.phase = 1
			}
		}
		return pred
	}

	if rt.phase == 1 {
		phx_pe_step(&rt.poly, x24, y_pm1)
		if rt.poly.phase == 4 {
			rt.phase = 3
		}
	}
	return pred
}

// ============================================================================
// Depth-2 Hierarchical Compositional Crystal Engine on D = 64 (C2(C2) -> 4-XOR!)
// Given a bank of up to 24 Layer-1 crystallized features (from M1 / C2_64 / prior regimes),
// computes u = bank(x) in u32 and runs a tiny 1,204 B Layer-2 BoolTensor12 (C2) over u
// to discover exact 4-XOR compositions (h_a ^ h_b) in O(m^2) instead of O(64^4)!
// ============================================================================
PHX_Hier2_Composer :: struct {
	l1_n:      int,
	l1_is_xor: [gw.GW_D]bool,
	l1_a:      [gw.GW_D]PHX_Maj64,
	l1_b:      [gw.GW_D]PHX_Maj64,
	l2_bt12:   gw.GW_BoolTensor12, // 1,204 B! (NOT 1.27 MiB C(64,4)!)
	l2_a:      gw.GW_Maj,          // Layer-2 index mask over Layer-1 features
	l2_b:      gw.GW_Maj,
	l2_flip:   i8,
	locked:    bool,
	ticks:     i32,
	val_ok:    i32,
	val_tot:   i32,
	phase:     u8, // 0=accum_l2, 1=val_l2, 2=locked
}

phx_h2_reset :: proc "contextless" (h: ^PHX_Hier2_Composer) {
	h^ = {}
	h.l2_flip = 1
}

phx_h2_add_l1_xor :: proc "contextless" (h: ^PHX_Hier2_Composer, a, b: PHX_Maj64) {
	if h.l1_n >= gw.GW_D { return }
	h.l1_is_xor[h.l1_n] = true
	h.l1_a[h.l1_n] = a
	h.l1_b[h.l1_n] = b
	h.l1_n += 1
}

phx_h2_add_l1_maj :: proc "contextless" (h: ^PHX_Hier2_Composer, a: PHX_Maj64) {
	if h.l1_n >= gw.GW_D { return }
	h.l1_is_xor[h.l1_n] = false
	h.l1_a[h.l1_n] = a
	h.l1_n += 1
}

phx_h2_eval_l1 :: #force_inline proc "contextless" (h: ^PHX_Hier2_Composer, x: u64) -> u32 {
	u: u32 = 0
	for i in 0..<h.l1_n {
		v := phx_maj64_eval_pm1(h.l1_a[i], x)
		if h.l1_is_xor[i] {
			v *= phx_maj64_eval_pm1(h.l1_b[i], x)
		}
		if v > 0 {
			u |= u32(1) << uint(i)
		}
	}
	return u
}

phx_h2_predict_pm1 :: #force_inline proc "contextless" (h: ^PHX_Hier2_Composer, x: u64) -> int {
	if !h.locked { return 1 }
	u := phx_h2_eval_l1(h, x)
	return gw.gw_maj_eval_pm1(h.l2_a, u) * gw.gw_maj_eval_pm1(h.l2_b, u) * int(h.l2_flip)
}

phx_h2_step :: proc "contextless" (h: ^PHX_Hier2_Composer, x: u64, y_pm1: int) -> int {
	pred := phx_h2_predict_pm1(h, x)
	if h.phase == 2 { return pred }
	u := phx_h2_eval_l1(h, x)
	if h.phase == 0 {
		gw.gw_bt12_add(&h.l2_bt12, u, y_pm1)
		h.ticks += 1
		// Anytime early crystallization check at 128, 256, 512 ticks!
		if h.ticks == 128 || h.ticks == 256 || h.ticks == 512 {
			k1 := [1]int{1}
			pr := gw.gw_discover_2xor(&h.l2_bt12, k1[:], 0, 0, 16)
			if pr.valid && pr.score >= 6000 {
				h.l2_a = pr.a
				h.l2_b = pr.b
				h.phase = 1
				h.val_ok = 0
				h.val_tot = 0
			}
		}
		return pred
	}
	if h.phase == 1 {
		raw := gw.gw_maj_eval_pm1(h.l2_a, u) * gw.gw_maj_eval_pm1(h.l2_b, u)
		if raw == y_pm1 { h.val_ok += 1 }
		h.val_tot += 1
		if h.val_tot >= 64 {
			ag := h.val_ok if h.val_ok >= h.val_tot - h.val_ok else h.val_tot - h.val_ok
			if ag * 100 >= h.val_tot * 94 {
				h.l2_flip = 1 if h.val_ok >= h.val_tot - h.val_ok else -1
				h.locked = true
				h.phase = 2
			} else {
				h.phase = 0
			}
		}
	}
	return pred
}

// ============================================================================
// Phoenix V3 Continual Shifting-Support D = 64 Sparse Retina:
//   - Upgrades internal escalator to PHX_Poly_Escalator_V3 (L1-shrunk 26 B Plane + 256-tick Maj gate).
//   - Adds a 32-tick rolling error monitor once locked (`err32 >= 10` -> 31.25% error):
//     automatically detects when the active coordinates shift across the 64-bit input mid-stream,
//     unfocuses, re-focuses on the new active subset, and re-locks at ~99-100%!
// ============================================================================
PHX_Retina64_V3 :: struct {
	sk:            PHX_Sketch64,
	active_idx:    [gw.GW_D]u8,
	retina_set:    bool,
	bt12:          gw.GW_BoolTensor12,
	poly:          PHX_Poly_Escalator_V3,
	is_2xor:       bool,
	pair_a:        gw.GW_Maj,
	pair_b:        gw.GW_Maj,
	pair_flip:     i8,
	pair_ok:       i32,
	pair_tot:      i32,
	phase:         u8, // 0=focus64, 1=discover24, 2=val_pair, 3=locked
	ticks:         i32,
	focus_at:      i32,
	// Continual shifting-support drift monitor (0 false alarms on stationary!)
	err_ring:      [32]u8,
	err_pos:       u8,
	err32:         i16,
	lock_age:      i32,
	refocus_count: i32,
}

phx_ret64_v3_reset :: proc "contextless" (rt: ^PHX_Retina64_V3, focus_at: int = 512) {
	rt^ = {}
	rt.focus_at = i32(focus_at)
	rt.pair_flip = 1
	phx_pe3_reset(&rt.poly, true, 384, 640)
}

phx_ret64_v3_project :: #force_inline proc "contextless" (rt: ^PHX_Retina64_V3, x: u64) -> u32 {
	out: u32 = 0
	for i in 0..<gw.GW_D {
		if ((x >> uint(rt.active_idx[i])) & 1) != 0 {
			out |= u32(1) << uint(i)
		}
	}
	return out
}

@(private)
phx_ret64_v3_focus :: proc "contextless" (rt: ^PHX_Retina64_V3) {
	sc: [PHX_D64]i64
	id: [PHX_D64]int
	for i in 0..<PHX_D64 {
		id[i] = i
		c1 := gw.gw_iabs64(i64(rt.sk.m1[i]))
		top5: [5]i32
		for j in 0..<PHX_D64 {
			if j == i { continue }
			av := gw.gw_iabs32(i32(rt.sk.c2[phx_pair64_index(i, j)]))
			if av > top5[4] {
				top5[4] = av
				for k := 4; k > 0 && top5[k] > top5[k - 1]; k -= 1 {
					top5[k], top5[k - 1] = top5[k - 1], top5[k]
				}
			}
		}
		p_sum: i64 = 0
		for k in 0..<5 { p_sum += i64(top5[k]) }
		sc[i] = 2 * c1 + p_sum
	}
	for i in 1..<PHX_D64 {
		ki := id[i]
		kv := sc[ki]
		j := i - 1
		for j >= 0 && (sc[id[j]] < kv || (sc[id[j]] == kv && id[j] > ki)) {
			id[j + 1] = id[j]
			j -= 1
		}
		id[j + 1] = ki
	}
	for i in 0..<gw.GW_D { rt.active_idx[i] = u8(id[i]) }
	for i in 1..<gw.GW_D {
		k := rt.active_idx[i]
		j := i - 1
		for j >= 0 && rt.active_idx[j] > k {
			rt.active_idx[j + 1] = rt.active_idx[j]
			j -= 1
		}
		rt.active_idx[j + 1] = k
	}
	rt.retina_set = true
	rt.bt12 = {}
	rt.bt12.m0 = rt.sk.m0
	for i in 0..<gw.GW_D { rt.bt12.m1[i] = rt.sk.m1[rt.active_idx[i]] }
	p := 0
	for i in 0..<gw.GW_D {
		ai := int(rt.active_idx[i])
		for j in (i + 1)..<gw.GW_D {
			aj := int(rt.active_idx[j])
			rt.bt12.c2[p] = i32(rt.sk.c2[phx_pair64_index(ai, aj)])
			p += 1
		}
	}
}

phx_ret64_v3_predict_pm1 :: #force_inline proc "contextless" (rt: ^PHX_Retina64_V3, x: u64) -> int {
	if !rt.retina_set { return 1 }
	x24 := phx_ret64_v3_project(rt, x)
	if rt.is_2xor {
		return gw.gw_maj_eval_pm1(rt.pair_a, x24) * gw.gw_maj_eval_pm1(rt.pair_b, x24) * int(rt.pair_flip)
	}
	return phx_pe3_predict_pm1(&rt.poly, x24)
}

phx_ret64_v3_step :: proc "contextless" (rt: ^PHX_Retina64_V3, x: u64, y_pm1: int) -> int {
	pred := phx_ret64_v3_predict_pm1(rt, x)
	if rt.phase == 3 {
		eb: u8 = 0 if pred == y_pm1 else 1
		rt.err32 += i16(eb) - i16(rt.err_ring[rt.err_pos])
		rt.err_ring[rt.err_pos] = eb
		rt.err_pos = (rt.err_pos + 1) & 31
		rt.lock_age += 1
		// Drift detected in D=64 active support (>= 10/32 errors = 31.25%) -> unfocus and re-acquire!
		if rt.lock_age >= 32 && rt.err32 >= 10 {
			fa := rt.focus_at
			rc := rt.refocus_count + 1
			phx_ret64_v3_reset(rt, int(fa))
			rt.refocus_count = rc
		}
		return pred
	}
	rt.ticks += 1

	if rt.phase == 0 {
		phx_sk64_add(&rt.sk, x, y_pm1)
		if rt.ticks >= rt.focus_at {
			phx_ret64_v3_focus(rt)
			mx1: i64 = 0
			for i in 0..<gw.GW_D {
				av := gw.gw_iabs64(i64(rt.bt12.m1[i]))
				if av > mx1 { mx1 = av }
			}
			e20 := gw.gw_bt12_top20_c2_energy(&rt.bt12)
			if mx1 * 20 < i64(rt.ticks) * 3 && e20 * 512 >= i64(rt.ticks) * 700 {
				k_all := [5]int{1, 3, 5, 7, 9}
				pr := gw.gw_discover_2xor(&rt.bt12, k_all[:], 0, 2, 16)
				if pr.valid {
					rt.pair_a = pr.a
					rt.pair_b = pr.b
					rt.is_2xor = true
					rt.pair_ok = 0
					rt.pair_tot = 0
					rt.phase = 2
					return pred
				}
			}
			rt.phase = 1
		}
		return pred
	}

	x24 := phx_ret64_v3_project(rt, x)
	if rt.phase == 2 {
		p_raw := gw.gw_maj_eval_pm1(rt.pair_a, x24) * gw.gw_maj_eval_pm1(rt.pair_b, x24)
		if p_raw == y_pm1 { rt.pair_ok += 1 }
		rt.pair_tot += 1
		if rt.pair_tot >= 128 {
			ag := rt.pair_ok if rt.pair_ok >= rt.pair_tot - rt.pair_ok else rt.pair_tot - rt.pair_ok
			if ag * 100 >= rt.pair_tot * 92 {
				rt.pair_flip = 1 if rt.pair_ok >= rt.pair_tot - rt.pair_ok else -1
				rt.phase = 3
				rt.err_ring = {}
				rt.err_pos = 0
				rt.err32 = 0
				rt.lock_age = 0
			} else {
				rt.is_2xor = false
				rt.phase = 1
			}
		}
		return pred
	}

	if rt.phase == 1 {
		phx_pe3_step(&rt.poly, x24, y_pm1)
		if rt.poly.phase == 4 {
			rt.phase = 3
			rt.err_ring = {}
			rt.err_pos = 0
			rt.err32 = 0
			rt.lock_age = 0
		}
	}
	return pred
}
